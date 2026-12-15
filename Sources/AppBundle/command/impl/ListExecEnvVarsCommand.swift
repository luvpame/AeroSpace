import AppKit
import Common

struct ListExecEnvVarsCommand: Command {
    let args: ListExecEnvVarsCmdArgs
    /*conforms*/ let trailingReconciliation: TrailingReconciliationRequirement = .notRequired

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        for (key, value) in config.execConfig.envVariables {
            io.out("\(key)=\(value)")
        }
        return .succ
    }
}
