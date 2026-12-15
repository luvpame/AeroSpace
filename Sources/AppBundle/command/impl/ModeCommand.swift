import AppKit
import Common

struct ModeCommand: Command {
    let args: ModeCmdArgs

    func run(_ env: CmdEnv, _ io: CmdIo) async -> BinaryExitCode {
        await activateMode_nonCancellable(args.targetMode.val)
        return .succ
    }
}
