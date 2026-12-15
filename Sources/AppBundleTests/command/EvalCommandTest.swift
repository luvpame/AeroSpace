@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct EvalCommandTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParse() {
        testParseSingleCommandSucc("eval 'workspace foo'", EvalCmdArgs().with(\.shellExpr, .initialized("workspace foo")))
        assertEquals(parseCommand("eval").errorOrNil, "ERROR: Argument '<aerospace-shell-expr>' is mandatory")
    }

    @Test func testParseDoubleDash() {
        testParseSingleCommandSucc(
            "eval -- '--anything'",
            EvalCmdArgs().with(\.shellExpr, .initialized("--anything")),
        )
        assertEquals(parseCommand("eval --").errorOrNil, "ERROR: Argument '<aerospace-shell-expr>' is mandatory")
    }

    @Test func testRunSimpleCommand() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        await assertCommand("eval 'workspace b'", exitCode: 0, stdout: [], stderr: [])
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testRunForwardsStdout() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        await assertCommand("eval 'echo -- hello'", exitCode: 0, stdout: ["hello"], stderr: [])
    }

    @Test func testRunShellComposition() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("eval 'workspace a && workspace b'").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testRunEmptyShellExpr() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        await assertCommand("eval ''", exitCode: 0, stdout: [], stderr: [])
    }

    @Test func testRunUnrecognizedSubcommand() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        await assertCommand("eval 'no-such-command'", exitCode: 2, stdout: [], stderr: ["Unrecognized subcommand 'no-such-command'"])
    }

    @Test func testRunInnerParseFailureForwardsErrorAndExitCode() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        await assertCommand("eval 'workspace'", exitCode: 2, stdout: [], stderr: ["ERROR: Argument '(<workspace-name>|next|prev)' is mandatory"])
    }

    @Test func testRunRejectsInnerHelp() async {
        assertTrue(Workspace.get(byName: name).focusWorkspace())

        await assertCommand("eval 'workspace --help'", exitCode: 2, stdout: [], stderr: ["--help is not supported inside eval command"])
    }

    @Test func testRunNestedEval() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        await assertCommand("eval 'eval \"workspace b\"'", exitCode: 2, stderr: ["Illegal eval (Tip: nested evals are forbidden)"])
        assertEquals(globalFocus.workspace.name, "a")
    }
}
