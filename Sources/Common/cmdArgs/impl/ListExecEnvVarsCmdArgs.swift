public struct ListExecEnvVarsCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState = .init()
    public static let parser: CmdParser<Self> = .init(
        kind: .listExecEnvVars,
        help: list_exec_env_vars_help_generated,
        flags: [:],
        posArgs: [],
    )
}
