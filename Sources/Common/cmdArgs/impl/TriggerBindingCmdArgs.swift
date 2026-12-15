public struct TriggerBindingCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public init() {}
    public static let parser: CmdParser<Self> = .init(
        kind: .triggerBinding,
        help: trigger_binding_help_generated,
        flags: [
            "--mode": singleValueSubArgParser(\._mode, "<mode-id>", Result.success),
        ],
        posArgs: [
            doubleDashArg(mandatory: false),
            newMandatoryPosArgParser(\.binding, consumeStrCliArg, placeholder: "<binding>"),
        ],
    )
    public typealias ExitCodeType = Int32ExitCode

    public var _mode: String? = nil
    public var binding: Lateinit<String> = .uninitialized
}

extension TriggerBindingCmdArgs {
    public var mode: String { _mode.orDie() }
}

func parseTriggerBindingCmdArgs(_ args: StrArrSlice) -> ParsedCmd<TriggerBindingCmdArgs> {
    parseSpecificCmdArgs(TriggerBindingCmdArgs(), args)
        .filter("--mode flag is mandatory") { $0._mode != nil }
}
