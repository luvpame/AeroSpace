public struct RunCallbackCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public init() {}
    public static let parser: CmdParser<Self> = .init(
        kind: .runCallback,
        help: run_callback_help_generated,
        flags: [
            "--for-every-window": trueBoolFlag(\.forEveryWindow),
            "--window-id": windowIdSubArgParser(),
        ],
        posArgs: [
            newMandatoryPosArgParser(\.callback, parseEnumPosArg, placeholder: "<callback>"),
        ],
        conflictingFlags: [
            ["--for-every-window", "--window-id"],
        ],
    )

    /*conforms*/ public typealias ExitCodeType = Int32ExitCode
    public var forEveryWindow: Bool = false
    public var callback: Lateinit<CallbackKind> = .uninitialized

    public enum CallbackKind: String, CaseIterable, Equatable, Sendable {
        case onWindowDetected = "on-window-detected"
        case onFocusChanged = "on-focus-changed"
        case onFocusedMonitorChanged = "on-focused-monitor-changed"
    }
}

public func parseRunCallbackCmdArgs(_ args: StrArrSlice) -> ParsedCmd<RunCallbackCmdArgs> {
    parseSpecificCmdArgs(RunCallbackCmdArgs(), args)
        .filter("--for-every-window is only allowed with 'on-window-detected'") {
            $0.forEveryWindow.implies($0.callback.val == .onWindowDetected)
        }
        .filter("--window-id is only allowed with 'on-window-detected'") {
            ($0.windowId != nil).implies($0.callback.val == .onWindowDetected)
        }
}
