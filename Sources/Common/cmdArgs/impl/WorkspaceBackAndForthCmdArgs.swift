public struct WorkspaceBackAndForthCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public init() {}
    public static let parser: CmdParser<Self> = .init(
        kind: .workspaceBackAndForth,
        help: workspace_back_and_forth_help_generated,
        flags: [:],
        posArgs: [],
    )
}
