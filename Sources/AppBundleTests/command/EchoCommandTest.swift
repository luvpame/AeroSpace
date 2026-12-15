@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct EchoCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        testParseSingleCommandSucc(
            "echo -- foo",
            EchoCmdArgs().with(\.args, .initialized([[.literal("foo")]])),
        )
        testParseSingleCommandSucc(
            "echo -- foo bar",
            EchoCmdArgs().with(\.args, .initialized([[.literal("foo")], [.literal("bar")]])),
        )
        testParseSingleCommandSucc(
            "echo --stderr -- foo",
            EchoCmdArgs()
                .with(\.args, .initialized([[.literal("foo")]]))
                .with(\.isStderr, true),
        )
        testParseSingleCommandSucc(
            "echo -- '%{window-id}'",
            EchoCmdArgs().with(\.args, .initialized([[.interVar(.formatVar(.window(.windowId)))]])),
        )
        testParseSingleCommandSucc(
            "echo -- 'id: %{window-id}'",
            EchoCmdArgs().with(\.args, .initialized([[.literal("id: "), .interVar(.formatVar(.window(.windowId)))]])),
        )
        testParseSingleCommandSucc(
            "echo -- --stderr",
            EchoCmdArgs().with(\.args, .initialized([[.literal("--stderr")]])),
        )
        testParseSingleCommandSucc(
            "echo -- -h",
            EchoCmdArgs().with(\.args, .initialized([[.literal("-h")]])),
        )

        testParseCommandFail("echo", msg: "ERROR: Argument '--' is mandatory\nERROR: Argument '<string>' is mandatory", exitCode: 2)
        testParseCommandFail("echo --", msg: "ERROR: Argument '<string>' is mandatory", exitCode: 2)
        testParseCommandFail("echo foo", msg: "ERROR: Expected: --. Got: 'foo'", exitCode: 2)
        testParseCommandFail("echo --stderr foo", msg: "ERROR: Expected: --. Got: 'foo'", exitCode: 2)
        testParseCommandFail("echo -- %{foo}", msg: "ERROR: Can't parse 'foo'.\n       Possible values: (window-id|window-id-native|window-is-fullscreen|window-title|window-layout|window-parent-container-layout|workspace|workspace-is-focused|workspace-is-visible|workspace-root-container-layout|app-bundle-id|app-name|app-pid|app-exec-path|app-bundle-path|monitor-id|monitor-appkit-nsscreen-screens-id|monitor-name|monitor-is-main|right-padding|newline|tab)", exitCode: 2)

        testParseCommandHelp("echo -h")
        testParseCommandHelp("echo --help")
    }

    @Test func testRunPlainNoWindow() async {
        assertEquals(Workspace.get(byName: name).focusWorkspace(), true)
        await assertCommand("echo -- foo", exitCode: 0, stdout: ["foo"], stderr: [])
    }

    @Test func testRunMultipleArgs() async {
        assertEquals(Workspace.get(byName: name).focusWorkspace(), true)
        await assertCommand("echo -- foo bar baz", exitCode: 0, stdout: ["foo", "bar", "baz"], stderr: [])
    }

    @Test func testRunStderr() async {
        assertEquals(Workspace.get(byName: name).focusWorkspace(), true)
        await assertCommand("echo --stderr -- foo", exitCode: 0, stdout: [], stderr: ["foo"])
    }

    @Test func testRunWindowInterpolation() async {
        makeFocusedRootWindows([1], focus: 1)
        await assertCommand("echo -- '%{window-id}'", exitCode: 0, stdout: ["1"], stderr: [])
    }

    @Test func testRunWindowInterpolationNoWindow() async {
        assertEquals(Workspace.get(byName: name).focusWorkspace(), true)
        await assertCommand("echo -- '%{window-id}'", exitCode: 2, stdout: [], stderr: [noWindowIsFocused])
    }

    @Test func testRunWorkspaceInterpolation() async {
        assertEquals(Workspace.get(byName: name).focusWorkspace(), true)
        await assertCommand("echo -- '%{workspace}'", exitCode: 0, stdout: [name], stderr: [])
    }

    @Test func testRunMixedLiteralAndInterpolation() async {
        makeFocusedRootWindows([42], focus: 42)
        await assertCommand("echo -- 'id: %{window-id}'", exitCode: 0, stdout: ["id: 42"], stderr: [])
    }

    @Test func testRunStderrWithInterpolation() async {
        makeFocusedRootWindows([5], focus: 5)
        await assertCommand("echo --stderr -- '%{window-id}'", exitCode: 0, stdout: [], stderr: ["5"])
    }
}
