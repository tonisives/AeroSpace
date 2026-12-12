import Common

private let focusedWindowBorderParser: [String: any ParserProtocol<FocusedWindowBorderConfig>] = [
    "on": Parser(\.on, parseBool),
    "color": Parser(\.color, parseString),
    "width": Parser(\.width, parseInt),
    "opacity": Parser(\.opacity, parseInt),
    "radius": Parser(\.radius, parseInt),
    "inset": Parser(\.inset, parseInt),
    "exclude": Parser(\.exclude, parseBorderExclusions),
]

func parseFocusedWindowBorder(_ raw: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> FocusedWindowBorderConfig {
    parseNonEmptyTable(raw, FocusedWindowBorderConfig(), focusedWindowBorderParser, backtrace, &c)
}

private func parseBorderExclusions(_ raw: OrderedJson, _ backtrace: ConfigBacktrace, _ c: inout ConfigParserContext) -> [String: [String]] {
    guard let entries = raw.asDictOrNil else {
        c.errors.append(expectedActualTypeDiagnostic(expected: .table, actual: raw.tomlType, backtrace))
        return [:]
    }
    var result: [String: [String]] = [:]
    for (appId, value) in entries {
        result[appId] = parseArrayOfStrings(value, backtrace + .key(appId)).getOrNil(appendErrorTo: &c.errors)
    }
    return result
}
