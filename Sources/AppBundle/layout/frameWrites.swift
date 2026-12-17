import Common
import CoreGraphics

struct AxFrameWrite: Sendable {
    let windowId: OpaqueWindowId
    let topLeft: Point?
    let size: CGSize?
}

@MainActor
final class LayoutFrameWriteBatch {
    private var writesByApp: [MacApp: [AxFrameWrite]] = [:]
    private var writeIndexesByApp: [MacApp: [OpaqueWindowId: Int]] = [:]

    func setFrame(_ window: Window, _ topLeft: Point?, _ size: CGSize?) {
        guard let macWindow = window as? MacWindow else {
            window.setAxFrame(topLeft, size)
            return
        }
        let write = AxFrameWrite(windowId: window.windowId, topLeft: topLeft, size: size)
        let macApp = macWindow.macApp
        if let index = writeIndexesByApp[macApp]?[window.windowId] {
            writesByApp[macApp]?[index] = write
        } else {
            writeIndexesByApp[macApp, default: [:]][window.windowId] = writesByApp[macApp, default: []].count
            writesByApp[macApp, default: []].append(write)
        }
    }

    func rectByApplyingPlannedWrite(to rect: Rect?, window: Window) -> Rect? {
        guard let rect,
              let macWindow = window as? MacWindow,
              let writeIndex = writeIndexesByApp[macWindow.macApp]?[window.windowId],
              let write = writesByApp[macWindow.macApp]?[writeIndex]
        else { return rect }
        let topLeft = write.topLeft ?? rect.topLeftCorner
        let size = write.size ?? rect.size
        return Rect(topLeftX: topLeft.x, topLeftY: topLeft.y, width: size.width, height: size.height)
    }

    func flush() {
        for (macApp, writes) in writesByApp {
            macApp.setAxFrames(writes)
        }
        writesByApp = [:]
        writeIndexesByApp = [:]
    }
}
