public struct FlattenWorkspaceTreeCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public static let parser: CmdParser<Self> = .init(
        kind: .flattenWorkspaceTree,
        help: flatten_workspace_tree_help_generated,
        flags: [
            "--workspace": workspaceSubArgParser(),
        ],
        posArgs: [],
    )
}
