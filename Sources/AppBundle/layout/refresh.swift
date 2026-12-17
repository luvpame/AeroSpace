import AppKit
import Common

@MainActor
private var activeRefreshTask: Task<(), any Error>? = nil

@MainActor
private var reconciliationEpochs = ReconciliationEpochs()

@MainActor
func scheduleCancellableCompleteRefreshSession(
    _ event: RefreshSessionEvent,
    optimisticallyPreLayoutWorkspaces: Bool = false,
) {
    activeRefreshTask?.cancel()
    let epoch = reconciliationEpochs.scheduleScan()
    let prev = activeRefreshTask
    activeRefreshTask = Task.startUnstructured { @MainActor in
        _ = await prev?.result
        try checkCancellation(.cancellable)
        await runHeavyCompleteRefreshSession(
            event,
            assumeCancellable: true,
            optimisticallyPreLayoutWorkspaces: optimisticallyPreLayoutWorkspaces,
            scanEpoch: epoch,
        )
    }
}

@MainActor
func runHeavyCompleteRefreshSession(
    _ event: RefreshSessionEvent,
    assumeCancellable: Bool,
    layoutWorkspaces shouldLayoutWorkspaces: Bool = true,
    optimisticallyPreLayoutWorkspaces: Bool = false,
    scanEpoch: Int? = nil,
) async {
    let state = signposter.beginInterval(#function, "event: \(event) axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken?.idForDebug)")
    defer { signposter.endInterval(#function, state) }
    if !TrayMenuModel.shared.isEnabled {
        // Scanning is disabled, so nothing was or will be reconciled for this scan.
        // Complete the epoch rather than leaving it permanently pending; when the server is
        // enabled again, startup/enable scheduling allocates a fresh epoch.
        if let scanEpoch { reconciliationEpochs.markScanCompleted(epoch: scanEpoch) }
        return
    }
    let res = await Result {
        try await $refreshSessionEvent.withValue(event) {
            let nativeFocused = try await getNativeFocusedWindow(.cancellable)
            if let nativeFocused { try await debugWindowsIfRecording(nativeFocused, .cancellable) }
            updateFocusCache(nativeFocused)

            if shouldLayoutWorkspaces && optimisticallyPreLayoutWorkspaces { try await layoutWorkspaces() }

            await refreshModel_nonCancellable()
            try await refresh()
            gcMonitors()

            updateTrayText()
            SecureInputPanel.shared.refresh()
            await FocusBorderController.shared.refresh()
            WorkspaceBarController.shared.refresh()
            try await normalizeLayoutReason()
            if shouldLayoutWorkspaces { try await layoutWorkspaces() }
        }
    }
    switch res {
        case .success(()):
            // Only a successfully completed scan may complete its epoch. A canceled scan reconciled
            // nothing, so its epoch stays pending and forces a replacement scan to be scheduled.
            if let scanEpoch { reconciliationEpochs.markScanCompleted(epoch: scanEpoch) }
        case .failure(let err as CancellationError): check(assumeCancellable, "Non cancellable refresh session was canceled: \(err) (\(type(of: err)))")
        case .failure(let err): die("Illegal error: \(err)")
    }
}

@MainActor
func runLightSession<T>(
    _ event: RefreshSessionEvent,
    _: RunSessionGuard,
    trailingReconciliation: TrailingReconciliationRequirement = .required,
    body: @MainActor () async throws -> T,
) async throws -> T {
    let state = signposter.beginInterval(#function, "event: \(event) axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken?.idForDebug)")
    defer { signposter.endInterval(#function, state) }
    // Capture pending state before canceling: canceling activeRefreshTask cancels a scan that
    // may still owe us reconciliation, and that pending scan must never be silently dropped.
    let reconciliationWasPending = reconciliationEpochs.scanIsPending
    let focusCallbacksRunCountAtStart = focusChangeUserCallbacksRunCount
    var sessionWroteNativeFocus = false
    activeRefreshTask?.cancel() // Give priority to runSession
    defer {
        // Defer, so that even a throwing command body doesn't skip the replacement scan.
        // The counter covers callback execution anywhere inside this session's span, including
        // inside opaque command bodies (Shell.run invokes refreshModel per command).
        let focusUserCallbacksRanInSession = focusChangeUserCallbacksRunCount != focusCallbacksRunCountAtStart
        if shouldScheduleTrailingReconciliation(
            isFocusFollowsMouse: event.isFocusFollowsMouse,
            trailingReconciliation: trailingReconciliation,
            reconciliationWasPending: reconciliationWasPending,
            sessionRequiresTrailingReconciliation: sessionWroteNativeFocus || focusUserCallbacksRanInSession,
        ) {
            scheduleCancellableCompleteRefreshSession(event)
        }
    }
    return try await $refreshSessionEvent.withValue(event) {
        let nativeFocused = try await getNativeFocusedWindow(.cancellable)
        if let nativeFocused { try await debugWindowsIfRecording(nativeFocused, .cancellable) }
        updateFocusCache(nativeFocused)
        let focusBefore = globalFocus.windowOrNil

        await refreshModel_nonCancellable()
        let result = try await body()
        await refreshModel_nonCancellable()

        let focusAfter = globalFocus.windowOrNil

        updateTrayText()
        SecureInputPanel.shared.refresh()
        await FocusBorderController.shared.refresh()
        WorkspaceBarController.shared.refresh()
        if !event.isFocusFollowsMouse { try await layoutWorkspaces() }
        if focusBefore != focusAfter {
            // A real nativeFocus write: the session changed the world, so it needs reconciliation.
            sessionWroteNativeFocus = true
            focusAfter?.nativeFocus() // syncFocusToMacOs
        }
        return result
    }
}

/// Read-only query fast path. Unlike runLightSession it skips everything a pure query
/// cannot observe or affect: the native focus read, the native focus write-back, the UI
/// refresh (tray, secure input panel, focus border, workspace bar), layoutWorkspaces,
/// and the scheduling of a trailing reconciliation scan.
///
/// Accepted tradeoff: because the synchronous native focus read is skipped, focus-relative
/// output (`list-windows --focused`, `list-monitors --focused`, `%{workspace-focused}`) reads
/// the focus cache as of the last completed scan. If a native focus-change AX notification
/// is delayed or lost, focus-relative output can be stale until the event/scan pipeline
/// reconciles the model. Mutation commands (and any session that runs focus-change user
/// callbacks) remain the explicit reconciliation path: they run in runLightSession, which
/// samples native focus synchronously and schedules a trailing reconciliation scan.
///
/// It also never cancels an in-flight heavy scan: the scan is legitimate reconciliation
/// work scheduled on behalf of mutation sessions, and a query doesn't change what the
/// scan must converge to, so canceling it would only force the work to be restarted.
///
/// Eligibility is the contract on Command.trailingReconciliation: the body must not
/// mutate the tree, window state, focus, config, or UI-visible state.
///
/// What is kept, and why:
/// - refreshModel_nonCancellable before the body, for output parity with runLightSession.
///   Query commands observe the same normalized/garbage-collected model they would have
///   seen through the slow path. This is cheap in-memory work (no AX traffic).
/// - A trailing scan when focus-changed user callbacks ran inside the session. Those
///   callbacks execute arbitrary user commands, so the session can no longer claim to be
///   read-only. The scan is the explicit reconciliation path for that case.
@MainActor
func runQuerySession<T>(
    _ event: RefreshSessionEvent,
    _: RunSessionGuard,
    body: @MainActor () async throws -> T,
) async throws -> T {
    let state = signposter.beginInterval(#function, "event: \(event) axTaskLocalAppThreadToken: \(axTaskLocalAppThreadToken?.idForDebug)")
    defer { signposter.endInterval(#function, state) }
    let focusCallbacksRunCountAtStart = focusChangeUserCallbacksRunCount
    defer {
        // Defer, so that even a throwing query body doesn't skip the fallback scan.
        if focusChangeUserCallbacksRunCount != focusCallbacksRunCountAtStart {
            // User callbacks ran arbitrary commands inside this session. The query fast path
            // no longer applies; fall back to the explicit reconciliation scan.
            scheduleCancellableCompleteRefreshSession(event)
        }
    }
    return try await $refreshSessionEvent.withValue(event) {
        await refreshModel_nonCancellable()
        return try await body()
    }
}

enum RunSessionGuard: Sendable {
    case forceRun

    @MainActor
    static var isServerEnabled: Self? { TrayMenuModel.shared.isEnabled ? forceRun : nil }
    @MainActor
    static func isServerEnabled(orIsEnableCommand command: (any Command)?) -> Self? {
        command is EnableCommand ? .forceRun : .isServerEnabled
    }
    @MainActor
    static func checkServerIsEnabledOrDie(fileId: MyFileId = #myFileId) -> Self {
        .isServerEnabled ?? dieT("server is disabled", fileId: fileId)
    }
}

@MainActor
@discardableResult
func refreshModel_nonCancellable() async -> Bool {
    if refreshSessionEvent?.isFocusFollowsMouse == true {
        return await checkOnFocusChangedCallbacks_nonCancellable()
    } else {
        Workspace.garbageCollectUnusedWorkspaces()
        Workspace.forceAssignWorkspaces()
        let callbacksRan = await checkOnFocusChangedCallbacks_nonCancellable()
        normalizeContainers()
        return callbacksRan
    }
}

/// Pure decision procedure for whether a light session must schedule a trailing heavy
/// reconciliation scan. Extracted for testing.
func shouldScheduleTrailingReconciliation(
    isFocusFollowsMouse: Bool,
    trailingReconciliation: TrailingReconciliationRequirement,
    reconciliationWasPending: Bool,
    sessionRequiresTrailingReconciliation: Bool,
) -> Bool {
    !isFocusFollowsMouse &&
        (trailingReconciliation == .required || reconciliationWasPending || sessionRequiresTrailingReconciliation)
}

@MainActor
private func refresh() async throws {
    // Garbage collect terminated apps and windows before working with all windows
    let mapping: [MacApp: ResOrTimeout<[OpaqueWindowId: WindowLifeStatus]>] = try await MacApp
        .refreshAllAndGetAliveWindowIds(frontmostAppBundleId: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    let aliveWindowIds = mapping.values.compactMap(\.valueOrNilIfTimeout).flatMap(\.keys).toSet()
    let timedOutApps = mapping.filter { $0.value == .timeout }.keys.toSet()

    for window in MacWindow.allWindows {
        if !aliveWindowIds.contains(window.windowId) && !timedOutApps.contains(window.macApp) {
            window.lifeStatus = .dead
            window.garbageCollect(skipClosedWindowsCache: false)
        }
    }
    for (app, windows) in mapping {
        for (windowId, lifeStatus) in windows.valueOrNilIfTimeout ?? [:] {
            try await MacWindow.getOrRegister(windowId: windowId, macApp: app)?.lifeStatus = lifeStatus
        }
    }

    // Garbage collect workspaces after apps, because workspaces contain apps.
    Workspace.garbageCollectUnusedWorkspaces()
}

func refreshObs(_: AXObserver, _: AXUIElement, notif: CFString, _: UnsafeMutableRawPointer?) {
    let notif = notif as String
    Task.startUnstructured { @MainActor in
        if !TrayMenuModel.shared.isEnabled { return }
        scheduleCancellableCompleteRefreshSession(.ax(notif))
    }
}

enum OptimalHideCorner {
    case bottomLeftCorner, bottomRightCorner
}

@MainActor
private func layoutWorkspaces() async throws {
    let frameWrites = LayoutFrameWriteBatch()
    if !TrayMenuModel.shared.isEnabled {
        for workspace in Workspace.all {
            workspace.allLeafWindowsRecursive.forEach { ($0 as! MacWindow).unhideFromCorner(frameWrites: frameWrites) } // todo as!
            try await workspace.layoutWorkspace(frameWrites: frameWrites) // Unhide tiling windows from corner
        }
        frameWrites.flush()
        return
    }
    let monitors = globalUnsortedMonitorInfos
    var monitorToOptimalHideCorner: [Point: OptimalHideCorner] = [:]
    for monitor in monitors {
        let xOff = monitor.width * 0.1
        let yOff = monitor.height * 0.1
        // brc = bottomRightCorner
        let brc1 = monitor.rect.bottomRightCorner + Point(x: 2, y: -yOff)
        let brc2 = monitor.rect.bottomRightCorner + Point(x: -xOff, y: 2)
        let brc3 = monitor.rect.bottomRightCorner + Point(x: 2, y: 2)

        // blc = bottomLeftCorner
        let blc1 = monitor.rect.bottomLeftCorner + Point(x: -2, y: -yOff)
        let blc2 = monitor.rect.bottomLeftCorner + Point(x: xOff, y: 2)
        let blc3 = monitor.rect.bottomLeftCorner + Point(x: -2, y: 2)

        func contains(_ monitor: MonitorInfo, _ point: Point) -> Int { monitor.rect.contains(point) ? 1 : 0 }
        let important = 10

        let corner: OptimalHideCorner =
            monitors.sumOfInt { contains($0, blc1) + contains($0, blc2) + important * contains($0, blc3) } <
            monitors.sumOfInt { contains($0, brc1) + contains($0, brc2) + important * contains($0, brc3) }
            ? .bottomLeftCorner
            : .bottomRightCorner
        monitorToOptimalHideCorner[monitor.rect.topLeftCorner] = corner
    }

    // to reduce flicker, first unhide visible workspaces, then hide invisible ones
    for monitor in monitors {
        let workspace = monitor.visibleWorkspace
        workspace.allLeafWindowsRecursive.forEach { ($0 as! MacWindow).unhideFromCorner(frameWrites: frameWrites) } // todo as!
        try await workspace.layoutWorkspace(frameWrites: frameWrites)
    }
    for workspace in Workspace.all where !workspace.isVisible {

        // hotfix: A concurrent refresh session may garbage collect the workspace while this loop is suspended
        // todo: drop this hotfix after we linearize all sessions
        guard let monitorInfo = workspace.nodeMonitorInfo else { continue }

        let corner = monitorToOptimalHideCorner[monitorInfo.rect.topLeftCorner] ?? .bottomRightCorner
        let windows = workspace.allLeafWindowsRecursive
        let prefetchWindows = windows.filter { !$0.isHiddenInCorner || corner == .bottomLeftCorner }
        let rects = try await getAxRects(prefetchWindows, .cancellable)
        for window in windows {
            try await (window as! MacWindow).hideInCorner(corner, prefetchedRect: rects[window.windowId], frameWrites: frameWrites) // todo as!
        }
    }
    frameWrites.flush()
}

@MainActor
private func normalizeContainers() {
    // Can't do it only for visible workspace because most of the commands support --window-id and --workspace flags
    for workspace in Workspace.all {
        workspace.normalizeContainers()
    }
}
