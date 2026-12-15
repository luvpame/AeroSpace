import AppKit
import Common

@MainActor var currentlyManipulatedWithMouseWindowId: OpaqueWindowId? = nil
var isLeftMouseButtonDown: Bool { NSEvent.pressedMouseButtons == 1 }

@MainActor
final class MouseManipulationTask {
    var value: Task<(), any Error>? = nil
}

func mouseManipulationObs(
    ax: AXUIElement,
    notif: CFString,
    task: MouseManipulationTask,
    operation: @escaping @MainActor (Window) async throws -> Void,
) {
    let nativeWindowId = ax.containingNativeWindowId().valueOrNil
    let notif = notif as String
    let pid = axTaskLocalAppThreadToken.orDie().pid
    Task.startUnstructured { @MainActor in
        guard let token: RunSessionGuard = .isServerEnabled else { return }
        guard let nativeWindowId,
              let window = Window.get(byNativeId: nativeWindowId, pid: pid),
              try await isManipulatedWithMouse(window)
        else {
            scheduleCancellableCompleteRefreshSession(.ax(notif))
            return
        }
        task.value?.cancel()
        task.value = Task.startUnstructured {
            try checkCancellation(.cancellable)
            try await runLightSession(.ax(notif), token) {
                try await operation(window)
            }
        }
    }
}

@MainActor
func isManipulatedWithMouse(_ window: Window) async throws -> Bool {
    try await (!window.isHiddenInCorner && // Don't allow to resize/move windows of hidden workspaces
        isLeftMouseButtonDown &&
        (currentlyManipulatedWithMouseWindowId == nil || window.windowId == currentlyManipulatedWithMouseWindowId))
        .andAsync { @Sendable @MainActor in try await getNativeFocusedWindow(.cancellable) == window }
}

/// Same motivation as in monitorFrameNormalized
var mouseLocation: Point { NSEvent.mouseLocation.asMyPoint.withYAxisFlipped }
