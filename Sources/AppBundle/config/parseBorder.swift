private let borderParserTable: [String: any ParserProtocol<BorderConfig>] = [
    "enable": Parser(\.enable, parseBool),
    "width": Parser(\.width, parseInt),
    "color": Parser(\.color, parseString),
    "corner-radius": Parser(\.cornerRadius, parseInt),
]

func parseBorder(_ rawConfig: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> BorderConfig {
    parseNonEmptyTable(rawConfig, BorderConfig(), borderParserTable, backtrace, &c)
}
