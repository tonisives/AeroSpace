private let focusedWindowBorderParser: [String: any ParserProtocol<FocusedWindowBorderConfig>] = [
    "on": Parser(\.on, parseBool),
    "color": Parser(\.color, parseString),
    "width": Parser(\.width, parseInt),
    "opacity": Parser(\.opacity, parseInt),
    "radius": Parser(\.radius, parseInt),
    "inset": Parser(\.inset, parseInt),
]

func parseFocusedWindowBorder(_ raw: Json, _ backtrace: ConfigBacktrace, _ errors: inout [ConfigParseError]) -> FocusedWindowBorderConfig {
    parseTable(raw, FocusedWindowBorderConfig(), focusedWindowBorderParser, backtrace, &errors)
}
