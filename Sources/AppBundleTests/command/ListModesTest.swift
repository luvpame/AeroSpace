@testable import AppBundle
import Common
import Foundation
import Testing

@MainActor
@Suite(.serializedGlobally)
struct ListModesTest {
    @Test func testParseListModesCommand() {
        testParseSingleCommandSucc("list-modes", ListModesCmdArgs())
        testParseSingleCommandSucc("list-modes --current", ListModesCmdArgs().with(\.current, true))
        testParseSingleCommandSucc("list-modes --json", ListModesCmdArgs().with(\.json, true))
        testParseSingleCommandSucc("list-modes --count", ListModesCmdArgs().with(\.outputOnlyCount, true))
        testParseSingleCommandSucc("list-modes --current --json", ListModesCmdArgs().with(\.current, true).with(\.json, true))
    }

    @Test func testParseListModesCommandConflicts() {
        assertEquals(parseCommand("list-modes --json --count").errorOrNil, "ERROR: Conflicting flags: --count, --json")
        assertEquals(parseCommand("list-modes --current --count").errorOrNil, "ERROR: Conflicting flags: --count, --current")
    }

    @MainActor
    @Test func testListModesOutput() async {
        config.modes = [
            "main": Mode(bindings: [:]),
            "service": Mode(bindings: [:]),
            "resize": Mode(bindings: [:]),
        ]

        await assertCommand("list-modes", exitCode: 0, stdout: ["main", "resize", "service"], stderr: [])

        await assertCommand("list-modes --current", exitCode: 0, stdout: ["main"], stderr: [])

        await assertCommand("list-modes --count", exitCode: 0, stdout: ["3"], stderr: [])

        let jsonResult = await parseCommand("list-modes --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        let expectedJson = JSONEncoder.aeroSpaceDefault.encodeToString([
            ["mode-id": "main"],
            ["mode-id": "resize"],
            ["mode-id": "service"],
        ])
        assertCmdResult(jsonResult, exitCode: 0, stdout: [expectedJson], stderr: [])

        let currentJsonResult = await parseCommand("list-modes --current --json").cmdOrDie.run(.defaultEnv, .emptyStdin)
        let expectedCurrentJson = JSONEncoder.aeroSpaceDefault.encodeToString([
            ["mode-id": "main"],
        ])
        assertCmdResult(currentJsonResult, exitCode: 0, stdout: [expectedCurrentJson], stderr: [])
    }
}
