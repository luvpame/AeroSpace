@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct SplitCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testSplit() async {
        let root = makeFocusedRootWindows([1, 2], focus: 1)

        await assertLayoutAfter("split vertical", node: root, expected: .h_tiles([
            .v_tiles([
                .window(1),
            ]),
            .window(2),
        ]))
    }

    @Test func testSplit_onlyTombstoneSiblings_changesOrientationInstead() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0).lifeStatus = .dead
        }

        await assertLayoutAfter("split vertical", node: root, expected: .v_tiles([.window(1), .window(2)]))
    }

    @Test func testSplitOppositeOrientation() async {
        let root = makeFocusedRootWindows([1, 2], focus: 1)

        await assertLayoutAfter("split opposite", node: root, expected: .h_tiles([
            .v_tiles([
                .window(1),
            ]),
            .window(2),
        ]))
    }

    @Test func testChangeOrientation() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            }
            TestWindow.new(id: 2, parent: $0)
        }

        await assertLayoutAfter("split horizontal", node: root, expected: .h_tiles([
            .h_tiles([
                .window(1),
            ]),
            .window(2),
        ]))
    }

    @Test func testToggleOrientation() async {
        let root = Workspace.get(byName: name).rootTilingContainer.apply {
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            }
            TestWindow.new(id: 2, parent: $0)
        }

        await assertLayoutAfter("split opposite", node: root, expected: .h_tiles([
            .h_tiles([
                .window(1),
            ]),
            .window(2),
        ]))
    }
}
