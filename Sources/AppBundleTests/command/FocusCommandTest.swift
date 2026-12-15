@testable import AppBundle
import Common
import Testing

// todo write tests
//
// test 1
//     horizontal
//         window1
//         vertical
//             vertical
//                 window2 <-- focused
//             vertical
//                 window5
//                 horizontal
//                     window3
//                     window4
// pre-condition: focus_wrapping force_workspace
// action: focus up
// expected: mru(window3, window4) is focused

@MainActor
@Suite(.serializedGlobally)
struct FocusCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        #expect(parseCommand("focus --boundaries left").errorOrNil?.contains("Possible values") == true)
        var expected = FocusCmdArgs(rawArgs: [], cardinalOrDfsDirection: .direction(.left))
        expected.rawBoundaries = .workspace
        testParseSingleCommandSucc("focus --boundaries workspace left", expected)

        assertParseError("focus --boundaries workspace --boundaries workspace left", "ERROR: Duplicated flag '--boundaries'")
        assertParseError("focus --window-id 42 --ignore-floating", "--window-id is incompatible with other options")
        assertParseError("focus --boundaries all-monitors-outer-frame dfs-next", "(dfs-next|dfs-prev) only supports --boundaries workspace")

        assertParseError("focus --window-id 42 --wrap-around", "--window-id is incompatible with other options")
        assertParseError("focus left --boundaries-action wrap-around-the-workspace --wrap-around", "ERROR: Conflicting flags: --boundaries-action, --wrap-around")
        assertParseError("focus dfs-next --fail-if-fullscreen", "--fail-if-fullscreen/--fail-if-macos-native-fullscreen require using (left|down|up|right) argument")
        assertParseError("focus --fail-if-macos-native-fullscreen --window-id 42", "--window-id is incompatible with other options")
        assertNil(parseCommand("focus --fail-if-fullscreen --fail-if-macos-native-fullscreen left").errorOrNil)
    }

    @Test func testFailIfFullscreen() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            let window = TestWindow.new(id: 1, parent: $0)
            assertEquals(window.focusWindow(), true)
            window.isFullscreen = true
            TestWindow.new(id: 2, parent: $0)
        }

        let result = await parseCommand("focus --fail-if-fullscreen right").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 1)
    }

    @Test func testFailIfMacosNativeFullscreen() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            let window = TestWindow.new(id: 1, parent: $0)
            assertEquals(window.focusWindow(), true)
            window.isMacosFullscreenForTest = true

            TestWindow.new(id: 2, parent: $0)
        }

        let result = await parseCommand("focus --fail-if-macos-native-fullscreen right").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 1)
    }

    @Test func testFailIfFullscreenAllowsRegularWindows() async {
        makeFocusedRootWindows([1, 2], focus: 1)

        let result = await parseCommand("focus --fail-if-fullscreen --fail-if-macos-native-fullscreen right").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.windowOrNil?.windowId, 2)
    }

    @Test func testFocus() {
        assertEquals(globalFocus.windowOrNil, nil)
        makeFocusedRootWindows([1, 2, 3], focus: 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 2)
    }

    @Test func testFocusOverFloatingWindows() async {
        assertEquals(globalFocus.windowOrNil, nil)
        Workspace.get(byName: name).floatingWindowsContainer.apply {
            TestWindow.new(id: 1, parent: $0, rect: Rect(topLeftX: 0, topLeftY: 0, width: 100, height: 100))
            assertEquals(TestWindow.new(id: 2, parent: $0, rect: Rect(topLeftX: 10, topLeftY: 10, width: 100, height: 100)).focusWindow(), true)
            TestWindow.new(id: 3, parent: $0, rect: Rect(topLeftX: 20, topLeftY: 20, width: 100, height: 100))
        }

        assertEquals(globalFocus.windowOrNil?.windowId, 2)
        await assertFocusedWindowAfter("focus right", expected: 3)
    }

    @Test func testFocusAlongTheContainerOrientation() async {
        makeFocusedRootWindows([1, 2], focus: 1)

        assertEquals(globalFocus.windowOrNil?.windowId, 1)
        await assertFocusedWindowAfter("focus right", expected: 2)
    }

    @Test func testFocusAcrossTheContainerOrientation() async {
        Workspace.get(byName: name).apply {
            TestWindow.new(id: 1, parent: $0.rootTilingContainer)
            TestWindow.new(id: 2, parent: $0.rootTilingContainer)
            assertEquals($0.focusWorkspace(), true)
        }

        assertEquals(globalFocus.windowOrNil?.windowId, 2)
        await assertFocusedWindowAfter("focus up", expected: 2)
        await assertFocusedWindowAfter("focus down", expected: 2)
    }

    @Test func testFocusNoWrapping() async {
        makeFocusedRootWindows([1, 2], focus: 1)

        assertEquals(globalFocus.windowOrNil?.windowId, 1)
        await assertFocusedWindowAfter("focus left", expected: 1)
    }

    @Test func testFocusWrapping() async {
        makeFocusedRootWindows([1, 2], focus: 1)

        assertEquals(globalFocus.windowOrNil?.windowId, 1)
        await assertFocusedWindowAfter("focus --boundaries workspace --boundaries-action wrap-around-the-workspace left", expected: 2)
    }

    @Test func testFocusFindMruLeaf() async {
        let workspace = Workspace.get(byName: name)
        var startWindow: Window!
        var window2: Window!
        var window3: Window!
        var unrelatedWindow: Window!
        workspace.rootTilingContainer.apply {
            startWindow = TestWindow.new(id: 1, parent: $0)
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TilingContainer.newHTiles(parent: $0, adaptiveWeight: 1).apply {
                    window2 = TestWindow.new(id: 2, parent: $0)
                    unrelatedWindow = TestWindow.new(id: 5, parent: $0)
                }
                window3 = TestWindow.new(id: 3, parent: $0)
            }
        }

        assertEquals(workspace.mostRecentWindowRecursive?.windowId, 3) // The latest bound
        _ = startWindow.focusWindow()
        await assertFocusedWindowAfter("focus right", expected: 3)

        window2.markAsMostRecentChild()
        _ = startWindow.focusWindow()
        await assertFocusedWindowAfter("focus right", expected: 2)

        window3.markAsMostRecentChild()
        unrelatedWindow.markAsMostRecentChild()
        _ = startWindow.focusWindow()
        await assertFocusedWindowAfter("focus right", expected: 2)
    }

    @Test func testFocusOutsideOfTheContainer() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 2, parent: $0).focusWindow(), true)
            }
        }

        await assertFocusedWindowAfter("focus left", expected: 1)
    }

    @Test func testFocusOutsideOfTheContainer2() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            TestWindow.new(id: 1, parent: $0)
            TilingContainer.newHTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 2, parent: $0).focusWindow(), true)
            }
        }

        await assertFocusedWindowAfter("focus left", expected: 1)
    }

    @Test func testFocusDfsRelative() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
                TilingContainer.newHTiles(parent: $0, adaptiveWeight: 1).apply {
                    TestWindow.new(id: 2, parent: $0)
                    TestWindow.new(id: 3, parent: $0)
                }
            }
            TestWindow.new(id: 4, parent: $0)
        }

        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        await assertFocusedWindowAfter("focus dfs-next", expected: 2)
        await assertFocusedWindowAfter("focus dfs-next", expected: 3)
        await assertFocusedWindowAfter("focus dfs-next", expected: 4)

        await assertFocusedWindowAfter("focus dfs-prev", expected: 3)
        await assertFocusedWindowAfter("focus dfs-prev", expected: 2)
        await assertFocusedWindowAfter("focus dfs-prev", expected: 1)
    }

    @Test func testFocusSkipsTombstones() async {
        Workspace.get(byName: name).rootTilingContainer.apply {
            assertEquals(TestWindow.new(id: 1, parent: $0).focusWindow(), true)
            TestWindow.new(id: 2, parent: $0).lifeStatus = .dead
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 3, parent: $0).lifeStatus = .invisible
                $0.lifeStatus = .deadOrInvisible
            }
            TilingContainer.newVTiles(parent: $0, adaptiveWeight: 1).apply {
                TestWindow.new(id: 4, parent: $0).lifeStatus = .invisible
                TestWindow.new(id: 5, parent: $0)
                TestWindow.new(id: 6, parent: $0).lifeStatus = .dead
            }
            TestWindow.new(id: 7, parent: $0)
        }

        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        // Directional
        await assertFocusedWindowAfter("focus right", expected: 5)
        await assertFocusedWindowAfter("focus down", expected: 5)
        await assertFocusedWindowAfter("focus up", expected: 5)
        await assertFocusedWindowAfter("focus right", expected: 7)
        await assertFocusedWindowAfter("focus left", expected: 5)
        await assertFocusedWindowAfter("focus left", expected: 1)
        await assertFocusedWindowAfter("focus --boundaries-action wrap-around-the-workspace left", expected: 7)
        await assertFocusedWindowAfter("focus --boundaries-action wrap-around-the-workspace right", expected: 1)

        // DFS relative
        await assertFocusedWindowAfter("focus dfs-next", expected: 5)
        await assertFocusedWindowAfter("focus dfs-next", expected: 7)
        await assertFocusedWindowAfter("focus --boundaries-action wrap-around-the-workspace dfs-next", expected: 1)
        await assertFocusedWindowAfter("focus --boundaries-action wrap-around-the-workspace dfs-prev", expected: 7)
        await assertFocusedWindowAfter("focus dfs-prev", expected: 5)

        // DFS index
        await assertFocusedWindowAfter("focus --dfs-index 0", expected: 1)
        await assertFocusedWindowAfter("focus --dfs-index 1", expected: 5)
        await assertFocusedWindowAfter("focus --dfs-index 2", expected: 7)
        assertEquals(await parseCommand("focus --dfs-index 3").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 7)

        // --window-id still focuses tombstones
        await assertFocusedWindowAfter("focus --window-id 2", expected: 2)
    }

    @Test func testFocusDfsRelativeWrapping() async {
        makeFocusedRootWindows([1, 2], focus: 1)

        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        assertEquals(await parseCommand("focus --boundaries-action stop dfs-prev").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 0)
        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        assertEquals(await parseCommand("focus --boundaries-action fail dfs-prev").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 1)

        assertEquals(await parseCommand("focus --boundaries-action wrap-around-the-workspace dfs-prev").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 0)
        assertEquals(globalFocus.windowOrNil?.windowId, 2)

        assertEquals(await parseCommand("focus --boundaries-action stop dfs-next").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 0)
        assertEquals(globalFocus.windowOrNil?.windowId, 2)

        assertEquals(await parseCommand("focus --boundaries-action fail dfs-next").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 2)
        assertEquals(globalFocus.windowOrNil?.windowId, 2)

        assertEquals(await parseCommand("focus --boundaries-action wrap-around-the-workspace dfs-next").cmdOrDie.run(.defaultEnv, .emptyStdin).exitCode.rawValue, 0)
        assertEquals(globalFocus.windowOrNil?.windowId, 1)
    }
}
