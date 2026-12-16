@testable import AppBundle
import Common
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ListWindowsTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        assertEquals(parseCommand("list-windows --pid 1").errorOrNil, "Mandatory option is not specified (--focused|--all|--monitor|--workspace)")
        assertNil(parseCommand("list-windows --workspace M --pid 1").errorOrNil)
        assertEquals(parseCommand("list-windows --pid 1 --focused").errorOrNil, "--focused conflicts with other \"filtering\" flags")
        assertEquals(parseCommand("list-windows --pid 1 --all").errorOrNil, "--all conflicts with \"filtering\" flags. Please use '--monitor all' instead of '--all' alias")
        assertNil(parseCommand("list-windows --all").errorOrNil)
        assertEquals(parseCommand("list-windows --all --workspace M").errorOrNil, "ERROR: Conflicting flags: --all, --workspace")
        assertEquals(parseCommand("list-windows --all --focused").errorOrNil, "ERROR: Conflicting flags: --all, --focused")
        assertEquals(parseCommand("list-windows --all --count --format %{window-title}").errorOrNil, "ERROR: Conflicting flags: --count, --format")
        assertParseError("list-windows --all --focused --monitor mouse", "ERROR: Conflicting flags: --all, --focused")
        assertParseError("list-windows --all --focused --monitor mouse --workspace focused", "ERROR: Conflicting flags: --all, --focused, --workspace")
        assertParseError("list-windows --all --workspace focused", "ERROR: Conflicting flags: --all, --workspace")
        assertNil(parseCommand("list-windows --monitor mouse").errorOrNil)

        // --json
        assertEquals(parseCommand("list-windows --all --count --json").errorOrNil, "ERROR: Conflicting flags: --count, --json")
        assertEquals(parseCommand("list-windows --all --format '%{right-padding}' --json").errorOrNil, "%{right-padding} interpolation variable is not allowed when --json is used")
        assertEquals(parseCommand("list-windows --all --format '%{window-title} |' --json").errorOrNil, "Only interpolation variables and spaces are allowed in \'--format\' when \'--json\' is used")
        assertNil(parseCommand("list-windows --all --format '%{window-title}' --json").errorOrNil)
    }

    @Test func testInterpolationVariablesConsistency() {
        for kind in AeroObjKind.allCases {
            switch kind {
                case .window:
                    assertTrue(FormatVar.WindowFormatVar.allCases.allSatisfy { $0.rawValue.starts(with: "window-") })
                case .app:
                    assertTrue(FormatVar.AppFormatVar.allCases.allSatisfy { $0.rawValue.starts(with: "app-") })
                case .workspace:
                    assertTrue(FormatVar.WorkspaceFormatVar.allCases.allSatisfy { $0.rawValue.starts(with: "workspace") })
                case .monitor:
                    assertTrue(FormatVar.MonitorFormatVar.allCases.allSatisfy { $0.rawValue.starts(with: "monitor-") })
            }
        }
    }

    @Test func testFormat() {
        Workspace.get(byName: name).rootTilingContainer.apply {
            let windows = [
                AeroObj.window(.init(window: TestWindow.new(id: 2, parent: $0), title: "non-empty")),
                AeroObj.window(.init(window: TestWindow.new(id: 1, parent: $0), title: "")),
            ]
            assertSucc(windows.format([.interVar(.formatVar(.window(.windowTitle)))]), ["non-empty", ""])
        }

        Workspace.get(byName: name).rootTilingContainer.apply {
            let windows = [
                AeroObj.window(.init(window: TestWindow.new(id: 2, parent: $0), title: "non-empty")),
                AeroObj.window(.init(window: TestWindow.new(id: 10, parent: $0), title: "")),
            ]
            assertSucc(windows.format([.interVar(.formatVar(.window(.windowId))), .interVar(.plainInterVar(.rightPadding)), .interVar(.formatVar(.window(.windowTitle)))]), ["2 non-empty", "10"])
        }

        Workspace.get(byName: name).rootTilingContainer.apply {
            let windows = [
                AeroObj.window(.init(window: TestWindow.new(id: 2, parent: $0), title: "title1")),
                AeroObj.window(.init(window: TestWindow.new(id: 10, parent: $0), title: "title2")),
            ]
            assertSucc(windows.format([.interVar(.formatVar(.window(.windowId))), .interVar(.plainInterVar(.rightPadding)), .literal(" | "), .interVar(.formatVar(.window(.windowTitle)))]), ["2  | title1", "10 | title2"])
        }
    }

    @Test func testRunFocusedNoWindow() async {
        await assertCommand("list-windows --focused --format '%{window-id}'", exitCode: 2, stdout: [], stderr: [noWindowIsFocused])
    }

    @Test func testRunFocusedHappy() async {
        makeFocusedRootWindows([1, 2], focus: 1)
        await assertCommand("list-windows --focused --format '%{window-id}'", exitCode: 0, stdout: ["1"], stderr: [])
    }

    @Test func testRunAll() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "b").rootTilingContainer)
        let result = await assertCommand("list-windows --all --format '%{window-id}'", exitCode: 0, stderr: [])
        assertEquals(result.stdout.sorted(), ["1", "2"])
    }

    @Test func testRunCount() async {
        let workspace = Workspace.get(byName: "a")
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        TestWindow.new(id: 2, parent: workspace.rootTilingContainer)
        TestWindow.new(id: 3, parent: Workspace.get(byName: "b").rootTilingContainer)
        await assertCommand("list-windows --all --count", exitCode: 0, stdout: ["3"])
    }

    @Test func testRunAllSkipsTombstones() async {
        let workspace = Workspace.get(byName: "a")
        TestWindow.new(id: 1, parent: workspace.rootTilingContainer)
        TestWindow.new(id: 2, parent: workspace.rootTilingContainer).lifeStatus = .dead
        TestWindow.new(id: 3, parent: workspace.rootTilingContainer).lifeStatus = .invisible
        TestWindow.new(id: 4, parent: Workspace.get(byName: "b").rootTilingContainer).lifeStatus = .invisible

        await assertCommand("list-windows --all --format '%{window-id}'", exitCode: 0, stdout: ["1"])

        await assertCommand("list-windows --all --count", exitCode: 0, stdout: ["1"])
    }

    @Test func testRunJson() async {
        TestWindow.new(id: 7, parent: Workspace.get(byName: "a").rootTilingContainer)
        let result = await parseCommand("list-windows --all --format '%{window-id}' --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        let expected = JSONEncoder.aeroSpaceDefault.encodeToString([["window-id": 7]])
        assertCmdResult(result, exitCode: 0, stdout: [expected])
    }

    @Test func testRunFilterByWorkspaceName() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "b").rootTilingContainer)
        await assertCommand("list-windows --workspace a --format '%{window-id}'", exitCode: 0, stdout: ["1"])
    }

    @Test func testRunFilterByUnknownWorkspaceNameDoesNotCreateWorkspace() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        let workspacesBefore = Workspace.all.count
        // The filter must not materialize a phantom workspace for the unknown name:
        // list-windows is read-only, and runQuerySession has no post-body refreshModel
        // to garbage-collect such a phantom.
        await assertCommand("list-windows --workspace nonexistent --format '%{window-id}'", exitCode: 0, stdout: [])
        #expect(Workspace.getExisting(byName: "nonexistent") == nil)
        #expect(Workspace.all.count == workspacesBefore)
        #expect(Workspace.getExisting(byName: "a") != nil)
    }

    @Test func testRunFilterByWorkspaceFocused() async {
        let workspaceA = Workspace.get(byName: "a")
        TestWindow.new(id: 1, parent: workspaceA.rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "b").rootTilingContainer)
        assertEquals(workspaceA.focusWorkspace(), true)
        await assertCommand("list-windows --workspace focused --format '%{window-id}'", exitCode: 0, stdout: ["1"])
    }

    @Test func testRunFilterByWorkspaceVisible() async {
        let workspaceA = Workspace.get(byName: "a")
        TestWindow.new(id: 1, parent: workspaceA.rootTilingContainer)
        TestWindow.new(id: 2, parent: Workspace.get(byName: "b").rootTilingContainer)
        assertEquals(workspaceA.focusWorkspace(), true)
        await assertCommand("list-windows --workspace visible --format '%{window-id}'", exitCode: 0, stdout: ["1"])
    }

    @Test func testRunFilterByMonitor() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        await assertCommand("list-windows --monitor focused --format '%{window-id}'", exitCode: 0, stdout: ["1"])
    }

    @Test func testRunInvalidMonitor() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        await assertCommand("list-windows --monitor 99 --format '%{window-id}'", exitCode: 2, stdout: [], stderr: ["Invalid monitor ID: 99"])
    }

    @Test func testRunFilterByPid() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        await assertCommand("list-windows --monitor all --pid 0 --format '%{window-id}'", exitCode: 0, stdout: ["1"])

        await assertCommand("list-windows --monitor all --pid 9999 --format '%{window-id}'", exitCode: 0, stdout: [])
    }

    @Test func testRunFilterByAppBundleId() async {
        TestWindow.new(id: 1, parent: Workspace.get(byName: "a").rootTilingContainer)
        await assertCommand("list-windows --monitor all --app-bundle-id bobko.AeroSpace.test-app --format '%{window-id}'", exitCode: 0, stdout: ["1"])

        await assertCommand("list-windows --monitor all --app-bundle-id com.unknown.app --format '%{window-id}'", exitCode: 0, stdout: [])
    }
}
