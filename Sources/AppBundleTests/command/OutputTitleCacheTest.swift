@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct OutputTitleCacheTest {
    init() { setUpWorkspacesForTests() }

    @Test func outputTitleMemoizesAndInvalidates() async throws {
        let window = TestWindow.new(id: 101, parent: Workspace.get(byName: name).rootTilingContainer)
        window.liveTitleForTest = "live-1"

        let first = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(first.title, "live-1")
        assertEquals(window.liveTitleReadCountForTest, 1)

        window.liveTitleForTest = "live-2"
        let second = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(second.title, "live-1")
        assertEquals(window.liveTitleReadCountForTest, 1)

        window.invalidateCachedTitleForOutput()
        let third = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(third.title, "live-2")
        assertEquals(window.liveTitleReadCountForTest, 2)
    }

    @Test func updateCachedTitleChangesOutputWithoutLiveRead() async throws {
        let window = TestWindow.new(id: 102, parent: Workspace.get(byName: name).rootTilingContainer)
        window.liveTitleForTest = "live-title"

        window.updateCachedTitleForOutput("observer-title")
        let output = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(output.title, "observer-title")
        assertEquals(window.liveTitleReadCountForTest, 0)
    }

    @Test func liveTitleReadDoesNotUseOutputMemo() async throws {
        let window = TestWindow.new(id: 103, parent: Workspace.get(byName: name).rootTilingContainer)
        window.liveTitleForTest = "live-1"

        let output = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(output.title, "live-1")
        assertEquals(window.liveTitleReadCountForTest, 1)

        window.liveTitleForTest = "live-2"
        let live = try await window.getTitle(.nonCancellable)
        assertEquals(live, "live-2")
        assertEquals(window.liveTitleReadCountForTest, 2)

        let memoizedOutput = try await WindowWithPrefetchedTitle.resolveWindow(window, for: .window(.windowTitle), .nonCancellable)
        assertEquals(memoizedOutput.title, "live-1")
        assertEquals(window.liveTitleReadCountForTest, 2)
    }
}
