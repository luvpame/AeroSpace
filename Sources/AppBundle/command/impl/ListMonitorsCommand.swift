import AppKit
import Common

struct ListMonitorsCommand: Command {
    let args: ListMonitorsCmdArgs
    /*conforms*/ let trailingReconciliation: TrailingReconciliationRequirement = .notRequired

    func run(_ env: CmdEnv, _ io: CmdIo) -> BinaryExitCode {
        let focus = globalFocus
        var result = globalSortedMonitorInfos
        // visibleWorkspaceOrNil: this command is read-only, so it must not rearrange the
        // monitor tree or materialize a stub workspace the way `visibleWorkspace` does.
        // An unreconciled monitor has no visible workspace to report until the next scan.
        if let focused = args.focused {
            result = result.filter { (monitor) in (monitor.visibleWorkspaceOrNil == focus.workspace) == focused }
        }
        if let mouse = args.mouse {
            // Compare monitor identity directly. In the reconciled state, comparing visible
            // workspaces is equivalent (a workspace is visible on at most one monitor), and
            // the identity comparison doesn't depend on the monitor tree being reconciled.
            let mouseMonitor = mouseLocation.monitorApproximation
            result = result.filter { (monitor) in (monitor.rect.topLeftCorner == mouseMonitor.rect.topLeftCorner) == mouse }
        }

        lazy var list = result.map(AeroObj.monitor)
        return formatAeroObjListOutput(args, count: result.count, list: list, io: io)
    }
}
