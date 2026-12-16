@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ListMonitorsTest {
    init() { setUpWorkspacesForTests() }

    @Test func testParseListMonitorsCommand() {
        testParseSingleCommandSucc("list-monitors", ListMonitorsCmdArgs())
        testParseSingleCommandSucc("list-monitors --focused", ListMonitorsCmdArgs().with(\.focused, true))
        testParseSingleCommandSucc("list-monitors --count", ListMonitorsCmdArgs().with(\.outputOnlyCount, true))
        assertEquals(parseCommand("list-monitors --format %{monitor-id} --count").errorOrNil, "ERROR: Conflicting flags: --count, --format")
    }

    @Test func testVisibleWorkspaceOrNilMatchesReconciledState() {
        #expect(mainMonitorInfo.visibleWorkspaceOrNil === mainMonitorInfo.visibleWorkspace)
        #expect(mainMonitorInfo.visibleWorkspaceOrNil === globalFocus.workspace)
    }

    @Test func testVisibleWorkspaceOrNilDoesNotCreateWorkspace() async {
        // Simulate an unreconciled container: no workspace is marked visible.
        let monitor = mainMonitorInfo.toMonitorOrRearrangeMonitors()
        let container = monitor.getWorkspacesContainerOrCreate()
        container.visibleWorkspaceNameOrStale = nil
        #expect(container.visibleWorkspaceOrNil == nil)
        #expect(mainMonitorInfo.visibleWorkspaceOrNil == nil)

        // The read-only lookup must not materialize a stub workspace the way
        // getVisibleWorkspaceOrCreate would.
        let workspacesBefore = Workspace.all.count
        await assertCommand("list-monitors --focused --count", exitCode: 0, stdout: ["0"])
        #expect(Workspace.all.count == workspacesBefore)
    }
}
