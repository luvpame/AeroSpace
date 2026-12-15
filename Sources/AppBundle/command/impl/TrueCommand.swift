import AppKit
import Common

struct TrueCommand: Command {
    let args: TrueCmdArgs

    func run(_ env: CmdEnv, _ io: CmdIo) async -> ConditionalExitCode { ._true }

    static let instance = TrueCommand(args: TrueCmdArgs())
}
