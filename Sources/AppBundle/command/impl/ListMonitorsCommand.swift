import AppKit
import Common

struct ListMonitorsCommand: Command {
    let args: ListMonitorsCmdArgs
    /*conforms*/ let trailingReconciliation: TrailingReconciliationRequirement = .notRequired

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        let focus = globalFocus
        var result = globalSortedMonitorInfos
        if let focused = args.focused {
            result = result.filter { (monitor) in (monitor.visibleWorkspace == focus.workspace) == focused }
        }
        if let mouse = args.mouse {
            let mouseWorkspace = mouseLocation.monitorApproximation.visibleWorkspace
            result = result.filter { (monitor) in (monitor.visibleWorkspace == mouseWorkspace) == mouse }
        }

        lazy var list = result.map(AeroObj.monitor)
        return formatAeroObjListOutput(args, count: result.count, list: list, io: io)
    }
}
