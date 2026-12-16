public struct TestNotCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public init() {}
    public static let parser: CmdParser<Self> = .init(
        kind: .testNot,
        help: test_not_help_generated,
        flags: [:],
        posArgs: [],
    )
    public typealias ExitCodeType = ConditionalExitCode

    public var testArgs = TestCmdArgs()
}

func parseTestNotCmdArgs(_ args: StrArrSlice) -> ParsedCmd<TestNotCmdArgs> {
    parseSpecificCmdArgs(TestCmdArgs(), args).map {
        TestNotCmdArgs().with(\.testArgs, $0)
    }
}
