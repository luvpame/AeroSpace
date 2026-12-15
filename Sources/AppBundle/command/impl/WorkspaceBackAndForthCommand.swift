import AppKit
import Common

struct WorkspaceBackAndForthCommand: Command {
    let args: WorkspaceBackAndForthCmdArgs

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        return .from(bool: prevFocusedWorkspace?.focusWorkspace() == true)
    }
}
