public struct ModeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public init() {}
    public static let parser: CmdParser<Self> = .init(
        kind: .mode,
        help: mode_help_generated,
        flags: [:],
        posArgs: [doubleDashArg(mandatory: false), newMandatoryPosArgParser(\.targetMode, consumeStrCliArg, placeholder: "<binding-mode>")],
    )

    public var targetMode: Lateinit<String> = .uninitialized
}

func consumeStrCliArg(i: PosArgParserInput) -> ParsedCliArgs<String> { .succ(i.arg, advanceBy: 1) }
