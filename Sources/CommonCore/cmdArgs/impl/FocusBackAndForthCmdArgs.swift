public struct FocusBackAndForthCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public static let parser: CmdParser<Self> = .init(
        kind: .focusBackAndForth,
        help: focus_back_and_forth_help_generated,
        flags: [:],
        posArgs: [],
    )
}
