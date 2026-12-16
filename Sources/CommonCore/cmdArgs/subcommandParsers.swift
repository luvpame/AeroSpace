typealias SubcommandParser = @Sendable (StrArrSlice) -> ParsedCmd<any CmdArgs>

let subcommandParsers: [String: SubcommandParser] = initSubcommands()
