public struct BalanceSizesCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public static let parser: CmdParser<Self> = .init(
        kind: .balanceSizes,
        help: balance_sizes_help_generated,
        flags: [
            "--workspace": workspaceSubArgParser(),
        ],
        posArgs: [],
    )
}
