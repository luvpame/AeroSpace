import AppKit
import Common

struct ListAppsCommand: Command {
    let args: ListAppsCmdArgs
    /*conforms*/ let trailingReconciliation: TrailingReconciliationRequirement = .notRequired

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        var result = Array(MacApp.allAppsMap.values)
        if let hidden = args.macosHidden {
            result = result.filter { $0.nsApp.isHidden == hidden }
        }

        lazy var list = result.map(AeroObj.app)
        return formatAeroObjListOutput(args, count: result.count, list: list, io: io)
    }
}
