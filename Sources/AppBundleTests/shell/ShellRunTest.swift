@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ShellRunTest {
    init() { setUpWorkspacesForTests() }

    @Test func testOrFirstSucceeds_shortCircuits() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("true || workspace b").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "a")
    }

    @Test func testOrFirstFails_runsNext() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("false || workspace b").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testOrAllFail_returnsLastExitCode() async {
        let result = await parseCommand("false || false || false").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 1)
    }

    @Test func testOrChainStopsOnFirstSuccess() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("false || workspace b || workspace c").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testAndFirstFails_shortCircuits() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("false && workspace b").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 1)
        assertEquals(globalFocus.workspace.name, "a")
    }

    @Test func testAndAllSucceed_returnsZero() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("true && workspace b").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testAndChainStopsOnFirstFailure() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("workspace b && false && workspace c").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 1)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testAndReturnsLastSuccessExitCode() async {
        let result = await parseCommand("true && true && true").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
    }

    @Test func testSeqRunsAllRegardlessOfExitCode() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("false; workspace b").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testSeqReturnsLastCommandExitCode() async {
        let succThenFail = await parseCommand("true; false").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(succThenFail.exitCode.rawValue, 1)

        let failThenSucc = await parseCommand("false; true").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(failThenSucc.exitCode.rawValue, 0)
    }

    @Test func testSeqConcatenatesStdout() async {
        await assertCommand("echo -- foo; echo -- bar; echo -- baz", exitCode: 0, stdout: ["foo", "bar", "baz"])
    }

    @Test func testPipeForwardsStdoutAsStdin() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("echo -- a b c | workspace --stdin next").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(result.exitCode.rawValue, 0)
        assertEquals(globalFocus.workspace.name, "b")
    }

    @Test func testPipeReturnsOnlyLastStdout() async {
        await assertCommand("echo -- foo | echo -- bar", exitCode: 0, stdout: ["bar"])
    }

    @Test func testPipeForwardsIntermediateStderr() async {
        await assertCommand("echo --stderr -- err1 | echo -- out2", exitCode: 0, stdout: ["out2"], stderr: ["err1"])
    }

    @Test func testPipePipefailReturnsRightmostNonZero() async {
        let leftFails = await parseCommand("false | true").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(leftFails.exitCode.rawValue, 1)

        let rightFails = await parseCommand("true | false").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(rightFails.exitCode.rawValue, 1)

        let allSucceed = await parseCommand("true | true").cmdOrDie.run(.defaultEnv, .emptyStdin)
        assertEquals(allSucceed.exitCode.rawValue, 0)
    }

    @Test func testPipeForwardsOriginalStdin() async {
        assertTrue(Workspace.get(byName: "a").focusWorkspace())

        let result = await parseCommand("workspace --stdin next | echo -- done")
            .cmdOrDie.run(.defaultEnv, CmdStdin("a\nb\nc\n"))
        assertCmdResult(result, exitCode: 0, stdout: ["done"])
        assertEquals(globalFocus.workspace.name, "b")
    }
}
