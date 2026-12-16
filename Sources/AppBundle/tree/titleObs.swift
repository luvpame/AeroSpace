import AppKit
import Common

func titleObs(_: AXObserver, ax: AXUIElement, _: CFString, _: UnsafeMutableRawPointer?) {
    let pid = axTaskLocalAppThreadToken.orDie().pid
    let nativeWindowId = ax.containingNativeWindowId().valueOrNil
    let title = ax.getIndividual(Ax.titleAttr).valueOrNil
    Task.startUnstructured { @MainActor in
        guard let nativeWindowId,
              let window = Window.get(byNativeId: nativeWindowId, pid: pid)
        else { return }
        if let title {
            window.updateCachedTitleForOutput(title)
        } else {
            window.invalidateCachedTitleForOutput()
        }
    }
}
