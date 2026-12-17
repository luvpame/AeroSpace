import Common

@MainActor
func getAxRects(_ windows: [Window], _ cm: CancellationMode) async throws -> [OpaqueWindowId: Rect] {
    var windowIdsByMacApp: [MacApp: [OpaqueWindowId]] = [:]
    var otherWindows: [Window] = []
    for window in windows {
        if let macApp = window.app as? MacApp {
            windowIdsByMacApp[macApp, default: []].append(window.windowId)
        } else {
            otherWindows.append(window)
        }
    }

    return try await withThrowingTaskGroup(of: [OpaqueWindowId: Rect].self) { group in
        for (macApp, windowIds) in windowIdsByMacApp {
            group.addTask { @Sendable @MainActor in
                try await macApp.getAxRects(windowIds, cm)
            }
        }
        for window in otherWindows {
            group.addTask { @Sendable @MainActor in
                if let rect = try await window.getAxRect(cm) {
                    [window.windowId: rect]
                } else {
                    [:]
                }
            }
        }

        var result: [OpaqueWindowId: Rect] = [:]
        for try await rects in group {
            result.merge(rects) { _, new in new }
        }
        try checkCancellation(cm)
        return result
    }
}
