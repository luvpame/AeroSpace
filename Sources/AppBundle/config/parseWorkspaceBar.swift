private let workspaceBarParserTable: [String: any ParserProtocol<WorkspaceBarConfig>] = [
    "enable": Parser(\.enable, parseBool),
    "position": Parser(\.position, parseWorkspaceBarPosition),
    "height": Parser(\.height, parseInt),
    "show-app-icons": Parser(\.showAppIcons, parseBool),
    "margin-left": Parser(\.marginLeft, parseInt),
    "margin-right": Parser(\.marginRight, parseInt),
    "hide-in-native-fullscreen": Parser(\.hideInNativeFullscreen, parseBool),
]

func parseWorkspaceBar(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> WorkspaceBarConfig {
    parseNonEmptyTable(rawConfig, WorkspaceBarConfig(), workspaceBarParserTable, backtrace, &c)
}

private func parseWorkspaceBarPosition(_ raw: OrderedJson, _ backtrace: ConfigBacktrace) -> ResOrConfigParseDiagnostic<WorkspaceBarPosition> {
    parseString(raw, backtrace).flatMap {
        WorkspaceBarPosition(rawValue: $0)
            .toResult(.init(backtrace, "Can't parse workspace-bar position '\($0)'. Possible values: top, bottom, left, right"))
    }
}
