@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct SwapCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testSwap_swapWindows_Directional() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
                TestWindow.new(id: 2, parent: $0)
            }
            TestWindow.new(id: 3, parent: $0)
        }

        await assertLayoutAfter("swap right", node: root, expected:
            .h_tiles([.v_tiles([.window(3), .window(2)]),
                      .window(1)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap left", node: root, expected:
            .h_tiles([.v_tiles([.window(1), .window(2)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap down", node: root, expected:
            .h_tiles([.v_tiles([.window(2), .window(1)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap up", node: root, expected:
            .h_tiles([.v_tiles([.window(1), .window(2)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)
    }

    @Test func testSwap_swapWindows_DfsRelative() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
                TestWindow.new(id: 2, parent: $0)
            }
            TestWindow.new(id: 3, parent: $0)
        }

        await assertLayoutAfter("swap dfs-next", node: root, expected:
            .h_tiles([.v_tiles([.window(2), .window(1)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap dfs-next", node: root, expected:
            .h_tiles([.v_tiles([.window(2), .window(3)]),
                      .window(1)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap dfs-prev", node: root, expected:
            .h_tiles([.v_tiles([.window(2), .window(1)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap dfs-prev", node: root, expected:
            .h_tiles([.v_tiles([.window(1), .window(2)]),
                      .window(3)]))
        assertFocusedAndMostRecent(1, root: root)
    }

    @Test func testSwap_DfsRelativeSkipsTombstones() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0).lifeStatus = .dead
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 3, parent: $0).lifeStatus = .invisible
                TestWindow.new(id: 4, parent: $0)
            }
            TestWindow.new(id: 5, parent: $0)
        }

        await assertLayoutAfter("swap dfs-next", node: root, expected:
            .h_tiles([.window(4), .window(2), .v_tiles([.window(3), .window(1)]), .window(5)]))
        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        await assertLayoutAfter("swap dfs-next", node: root, expected:
            .h_tiles([.window(4), .window(2), .v_tiles([.window(3), .window(5)]), .window(1)]))

        assertEquals(await parseCommand("swap dfs-next").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 2)
        assertEquals(root.layoutDescription,
                     .h_tiles([.window(4), .window(2), .v_tiles([.window(3), .window(5)]), .window(1)]))

        await assertLayoutAfter("swap --wrap-around dfs-next", node: root, expected:
            .h_tiles([.window(1), .window(2), .v_tiles([.window(3), .window(5)]), .window(4)]))

        await assertLayoutAfter("swap --wrap-around dfs-prev", node: root, expected:
            .h_tiles([.window(4), .window(2), .v_tiles([.window(3), .window(5)]), .window(1)]))

        await assertLayoutAfter("swap dfs-prev", node: root, expected:
            .h_tiles([.window(4), .window(2), .v_tiles([.window(3), .window(1)]), .window(5)]))
        assertEquals(globalFocus.windowOrNil?.windowId, 1)
    }

    @Test func testSwap_DirectionalWrapping() async {
        let root = makeFocusedRootWindows([1, 2, 3], focus: 1)

        await assertLayoutAfter("swap --wrap-around left", node: root, expected: .h_tiles([.window(3), .window(2), .window(1)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap --wrap-around right", node: root, expected: .h_tiles([.window(1), .window(2), .window(3)]))
        assertFocusedAndMostRecent(1, root: root)
    }

    @Test func testSwap_DfsRelativeWrapping() async {
        let root = makeFocusedRootWindows([1, 2, 3], focus: 1)

        await assertLayoutAfter("swap --wrap-around dfs-prev", node: root, expected: .h_tiles([.window(3), .window(2), .window(1)]))
        assertFocusedAndMostRecent(1, root: root)

        await assertLayoutAfter("swap --wrap-around dfs-next", node: root, expected: .h_tiles([.window(1), .window(2), .window(3)]))
        assertFocusedAndMostRecent(1, root: root)
    }

    @Test func testSwap_SwapFocus() async {
        let root = makeFocusedRootWindows([1, 2, 3], focus: 2)

        await assertLayoutAfter("swap --swap-focus right", node: root, expected: .h_tiles([.window(1), .window(3), .window(2)]))
        assertFocusedAndMostRecent(3, root: root)
    }
}
