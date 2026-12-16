import AppKit
import Common

protocol Command: AeroAny, Equatable, Sendable {
    associatedtype T: CmdArgs

    var args: T { get }
    @MainActor
    func run(_ env: CmdEnv, _ io: CmdIo) async -> T.ExitCodeType

    /// We should reset closedWindowsCache when the command can potentially change the tree
    var shouldResetClosedWindowsCache: Bool { get }

    /// Whether the command must be followed by a trailing heavy refresh scan that reconciles
    /// the model with the AX world. Read-only query commands can opt out because they don't
    /// mutate the tree or the window state. Opting out never drops a scan that was already
    /// pending; it only avoids scheduling a *new* one.
    ///
    /// Opting in is a contract: the command must not mutate the window tree, window state,
    /// focus, config, or any UI-visible state, no matter what arguments it is invoked with.
    /// Pure AX reads are fine. Commands that satisfy this contract are eligible for the
    /// read-only query fast path (runQuerySession), which additionally skips the native focus
    /// read, UI refresh, and layout passes of runLightSession.
    var trailingReconciliation: TrailingReconciliationRequirement { get }
}

enum TrailingReconciliationRequirement {
    /// Conservative default: the command may mutate state, so a trailing reconciliation scan is needed.
    case required
    /// The command is a read-only query; no trailing scan is needed on its behalf.
    case notRequired
}

extension Command {
    /// Whether the command is a pure read-only query. Such commands are eligible for
    /// runQuerySession, which skips focus reconciliation, UI refresh, and layout.
    /// See the contract on `trailingReconciliation`.
    var isReadOnlyQuery: Bool { trailingReconciliation == .notRequired }
}

extension Command {
    var shouldResetClosedWindowsCache: Bool { false }
    var trailingReconciliation: TrailingReconciliationRequirement { .required }
}

extension Command {
    static func == (lhs: Self, rhs: Self) -> Bool {
        return lhs.args.equals(rhs.args)
    }

    nonisolated func equals(_ other: any Command) -> Bool {
        (other as? Self).flatMap { self == $0 } ?? false
    }
}

extension Command {
    var info: CmdStaticInfo { T.info }
}

extension Command {
    @MainActor
    @discardableResult
    func run(_ env: CmdEnv, _ stdin: consuming CmdStdin) async -> CmdResult {
        return await Shell.cmd(self).run(env, stdin)
    }
}
