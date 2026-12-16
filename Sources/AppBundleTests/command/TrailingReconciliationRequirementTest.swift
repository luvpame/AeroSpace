@testable import AppBundle
import Common
import Testing

@MainActor
@Suite(.serializedGlobally)
struct TrailingReconciliationRequirementTest {
    init() { setUpWorkspacesForTests() }

    private static let readOnlyListCommands = [
        "list-windows --all",
        "list-workspaces --all",
        "list-apps",
        "list-monitors",
        "list-modes",
        "list-exec-env-vars",
    ]

    // Commands that mutate state, evaluate arbitrary subcommands, or trigger bindings:
    // they must keep the conservative default.
    private static let conservativeCommands = [
        "focus left",
        "workspace next",
        "eval 'workspace 1'",
        "trigger-binding foo --mode main",
        "close",
        "move left",
    ]

    private static func parseSingleCommand(_ raw: String) -> (any Command)? {
        guard case .cmd(.cmd(let command)) = parseCommand(raw) else { return nil }
        return command
    }

    @Test func readOnlyListCommandsDoNotRequireTrailingReconciliation() {
        for raw in Self.readOnlyListCommands {
            let command = Self.parseSingleCommand(raw)
            #expect(command != nil)
            #expect(command?.trailingReconciliation == .notRequired)
        }
    }

    @Test func mutatingCommandsKeepConservativeDefault() {
        for raw in Self.conservativeCommands {
            let command = Self.parseSingleCommand(raw)
            #expect(command != nil)
            #expect(command?.trailingReconciliation == .required)
        }
    }

    private static func parseShell(_ raw: String) -> Shell<any Command>? {
        guard case .cmd(let shell) = parseCommand(raw) else { return nil }
        return shell
    }

    @Test func readOnlyShellsDeriveReadOnly() {
        for raw in [
            "list-windows --all",
            "list-workspaces --all && list-monitors",
            "list-windows --all | list-apps",
            "list-workspaces --all; list-modes",
        ] {
            let shell = Self.parseShell(raw)
            #expect(shell != nil)
            #expect(shell?.isReadOnlyQuery == true)
        }
    }

    @Test func shellsWithAMutatingMemberAreNotReadOnly() {
        for raw in [
            "list-windows --all && workspace next",
            "workspace next || list-workspaces --all",
            "list-workspaces --all; close",
            "list-apps | move left",
        ] {
            let shell = Self.parseShell(raw)
            #expect(shell != nil)
            #expect(shell?.isReadOnlyQuery == false)
        }
    }

    @Test func evalOfReadOnlyShellIsReadOnly() {
        let command = Self.parseSingleCommand("eval 'list-windows --all && list-workspaces --all'")
        #expect(command != nil)
        #expect(command?.trailingReconciliation == .notRequired)
    }

    @Test func evalWithAnyMutatingMemberStaysConservative() {
        for raw in [
            "eval 'workspace 1'",
            "eval 'list-windows --all && workspace 1'",
        ] {
            let command = Self.parseSingleCommand(raw)
            #expect(command != nil)
            #expect(command?.trailingReconciliation == .required)
        }
    }
}
