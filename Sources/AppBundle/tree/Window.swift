import AppKit
import Common

open class Window: TreeNode, Hashable {
    let windowId: OpaqueWindowId
    let app: any AbstractApp
    var lastFloatingSize: CGSize?
    var isFullscreen: Bool = false
    var noOuterGapsInFullscreen: Bool = false
    var layoutReason: LayoutReason = .standard
    var lifeStatus: WindowLifeStatus = .alive
    @MainActor private var cachedTitleForOutput: String?
    @MainActor private var cachedTitleForOutputGeneration: UInt64 = 0

    @MainActor
    init(id: OpaqueWindowId, _ app: any AbstractApp, lastFloatingSize: CGSize?, parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) {
        self.windowId = id
        self.app = app
        self.lastFloatingSize = lastFloatingSize
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor static func get(byId windowId: OpaqueWindowId) -> Window? { // todo make non optional
        isUnitTest
            ? Workspace.all.flatMap { $0.allLeafWindowsRecursive }.first(where: { $0.windowId == windowId })
            : MacWindow.allWindowsMap[windowId]
    }

    @MainActor static func get(byNativeId nativeWindowId: UInt32, pid: pid_t) -> Window? {
        MacApp.allAppsMap[pid]?.opaqueWindowId(of: nativeWindowId).flatMap { get(byId: $0) }
    }

    @MainActor
    func closeAxWindow() { die("Not implemented") }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(windowId)
    }

    func getAxSize(_ cm: CancellationMode) async throws -> CGSize? { die("Not implemented") }
    func getTitleResult(_ cm: CancellationMode) async throws -> AxResult<String> { die("Not implemented") }
    func getTitle(_ cm: CancellationMode) async throws -> String { try await getTitleResult(cm).valueOrNil ?? "" }

    /// Output titles are eventually consistent. A memo hit avoids AX traffic; a miss refreshes only this window.
    /// Failed reads return an empty title for compatibility but are not memoized.
    /// Correctness-sensitive callers, such as on-window-detected matching, must use the live `getTitle` instead.
    @MainActor
    func getTitleForOutput(_ cm: CancellationMode) async throws -> String {
        if let cachedTitleForOutput { return cachedTitleForOutput }
        let generation = cachedTitleForOutputGeneration
        let titleResult = try await getTitleResult(cm)
        if generation == cachedTitleForOutputGeneration, case .succ(let title) = titleResult {
            cachedTitleForOutput = title
        }
        return titleResult.valueOrNil ?? ""
    }

    @MainActor
    func updateCachedTitleForOutput(_ title: String) {
        cachedTitleForOutputGeneration += 1
        cachedTitleForOutput = title
    }

    @MainActor
    func invalidateCachedTitleForOutput() {
        cachedTitleForOutputGeneration += 1
        cachedTitleForOutput = nil
    }

    func isMacosFullscreen(_ cm: CancellationMode) async throws -> Bool { false }
    func isMacosMinimized(_ cm: CancellationMode) async throws -> Bool { false }
    func getMacosWindowNativeState(_ cm: CancellationMode) async throws -> MacosWindowNativeState {
        if try await isMacosFullscreen(cm) { return .nativeFullscreen }
        if try await isMacosMinimized(cm) { return .nativeMinimized }
        return .normal
    }

    var isHiddenInCorner: Bool { die("Not implemented") }
    @MainActor func nativeFocus() { die("Not implemented") }
    func getAxRect(_ cm: CancellationMode) async throws -> Rect? { die("Not implemented") }
    func getCenter(_ cm: CancellationMode) async throws -> Point? { try await getAxRect(cm)?.center }

    func setAxFrame(_ topLeft: Point?, _ size: CGSize?) { die("Not implemented") }
}

enum MacosWindowNativeState: Sendable {
    case normal
    case nativeMinimized
    case nativeFullscreen
}

enum LayoutReason: Equatable {
    case standard
    /// Reason for the cur temp layout is macOS native fullscreen, minimize, or hide
    case macos(prevParentKind: WindowParentCases.Kind)
}

extension Window {
    var isFloating: Bool { // todo drop. It will be a source of bugs when sticky is introduced
        switch windowParentCases {
            case .floatingWindowsContainer: true
            case .macosFullscreenWindowsContainer: false
            case .macosHiddenAppsWindowsContainer: false
            case .macosMinimizedWindowsContainer: false
            case .macosPopupWindowsContainer: false
            case .tilingContainer: false
            case nil: false
        }
    }

    @discardableResult
    @MainActor
    func bindAsFloatingWindow(to workspace: Workspace) -> BindingData? {
        bind(to: workspace.floatingWindowsContainer, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
    }

    func asMacWindow() -> MacWindow { self as! MacWindow }
}
