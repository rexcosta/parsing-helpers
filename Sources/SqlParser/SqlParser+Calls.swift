import ParserCore

/// Reads `a`, `a.b`, `a.b.c` or `a.*`. If a `(` follows, it is the name of a function, for `parseCall`.
func parseName(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position
  var table = "", name = state.readColumnName() ?? ""
  while state.skip(.dot) {
    table += (table.isEmpty ? "" : ".") + quotedPart(name)
    if state.skip(.asterisk) { return .qualifiedStar(table, state.range(from: first)) }
    name = state.readNameBehindDot(of: table)
  }
  let range = state.range(from: first)
  let column = table.isEmpty ? SqlExpression.identifier(name, range) : .qualifiedIdentifier(table, name, range)
  guard state.currentKind == .leftParen, state.kind(at: 1) == .plus, state.kind(at: 2) == .rightParen else { return column }
  state.warn(.deprecatedSyntax, at: state.position) { _ in "'(+)' is deprecated; use 'LEFT OUTER JOIN'" } // `a.b(+)` in Oracle
  state.advance(by: 3)
  return .unary("(+)", column, state.range(from: first))
}

// MARK: - Calls

private let aggregates: Set = ["COUNT", "SUM", "AVG", "MIN", "MAX"]
/// Functions besides `CAST` where the word behind `AS` is a type and not a name.
private let castingFunctions: Set = ["TRY_CAST", "SAFE_CAST", "XMLCAST", "TREAT", "PARSE", "TRY_PARSE"]
/// Words that stand before the first argument, or between two of them in the place of a comma.
private let firstWords: Set = ["BOTH", "LEADING", "TRAILING", "VARIADIC", "BULK"], separators: Set = ["FROM", "FOR", "PLACING", "USING"]
private let optionWords: Set = ["ORDER", "SEPARATOR", "IGNORE", "RESPECT", "WITHIN", "FILTER", "OVER"]
/// Words before a query. The parentheses behind them are its own, and so is all in them.
private let queryWords: Set = ["ALL", "ANY", "ARRAY", "CURSOR", "JSON_ARRAY", "MULTISET", "SOME", "TABLE", "THE", "UNIQUE"]

/// A call that is read up to somewhere in its parentheses.
private struct OpenCall {
  /// Where its name begins.
  let first: Int
  let name: String
  let group: Int?
  let isDistinct: Bool
  var arguments: [SqlExpression] = []
}

/// Reads the arguments of the function whose name begins at `first`, and all that belongs to the call behind them. The steps are
/// functions of their own, because this one is on the stack once per nesting level.
func parseCall(_ state: inout SqlParserState, _ first: Int) -> SqlExpression {
  var call = openCall(&state, first)
  if state.currentKind != .rightParen { parseArguments(&state, of: &call) }
  return closeCall(&state, call)
}

@inline(never) // or what it needs is in the stack frame of `parseCall`
private func openCall(_ state: inout SqlParserState, _ first: Int) -> OpenCall {
  let name = state.functionName(from: first), group = state.openGroup(), isDistinct = state.skipWord("DISTINCT")
  _ = state.skipWord("ALL")
  return OpenCall(first: first, name: name, group: group, isDistinct: isDistinct)
}

private func parseArguments(_ state: inout SqlParserState, of call: inout OpenCall) {
  repeat {
    call.arguments.append(parseArgument(&state, of: call.name))
    if state.isWord("AS") { readArgumentName(&state, of: &call) }
    while isSeparator(state, in: call) { call.arguments.append(parsePrefix(&state, state.word, .assignment)) } // `EXTRACT(YEAR FROM a)`
  } while state.skip(.comma)
}

/// In `SELECT f(a FROM t`, the `)` is missing.
private func isSeparator(_ state: SqlParserState, in call: OpenCall) -> Bool {
  separators.contains(state.word) && call.group.map { state.isClosed($0) } == true
}

func parseArgument(_ state: inout SqlParserState, of name: String = "") -> SqlExpression {
  if state.currentKind == .asterisk { return .star(state.advance().range) }
  if state.kind(at: 1) == .doubleArrowRight && state.nameText != nil { return parseNamedArgument(&state) }
  if isQuery(state, name) { return parseQueryArgument(&state, of: name) }
  return firstWords.contains(state.word) && state.isPrefix ? parsePrefix(&state, state.word, .assignment) : parseExpression(&state)
}

/// Reads `a => 1`. Nothing but an argument can have such a name.
private func parseNamedArgument(_ state: inout SqlParserState) -> SqlExpression {
  let first = state.position, name = SqlExpression.identifier(state.readColumnName() ?? "", state.range(from: first))
  state.advance()
  let value = parseExpression(&state)
  return .binary(name, "=>", value, state.range(from: first))
}

/// Whether the argument here is a query. In `ARRAY_AGG((SELECT a) ORDER BY b)`, the order is that of the call, and
/// `SUBSTRING((SELECT a) FOR share)` has no lock. `f(VALUES(a))` has a function of MySQL.
private func isQuery(_ state: SqlParserState, _ name: String) -> Bool {
  state.isQuery()
    && (queryWords.contains(name) || !["FOR", "ORDER"].contains(state.word(at: state.groupLength(at: 0))) && !state.isWord("VALUES"))
}

/// Reads a query without parentheses of its own: `ARRAY(SELECT a)`. In `WHERE a (SELECT b)`, there is an `IN` missing.
private func parseQueryArgument(_ state: inout SqlParserState, of name: String) -> SqlExpression {
  if state.currentKind != .leftParen && !queryWords.contains(name) { state.reportMissing("an expression") }
  let first = state.position, query = parseQuery(&state)
  return .subquery(query, state.range(from: first))
}

/// Reads `AS name` behind the last argument, or a type in functions such as `TRY_CAST`.
private func readArgumentName(_ state: inout SqlParserState, of call: inout OpenCall) {
  let value = call.arguments.removeLast()
  state.advance()
  if castingFunctions.contains(call.name) {
    call.arguments.append(.cast(value, state.readType(), state.range(with: value)))
  } else {
    call.arguments.append(.aliased(value, state.readColumnName("a name") ?? "", state.range(with: value)))
  }
}

/// Reads the end of the call.
private func closeCall(_ state: inout SqlParserState, _ call: OpenCall) -> SqlExpression {
  // Most calls have no options. Without this check, reading them would take stack for each level of nested calls.
  let hasOptions = optionWords.contains(state.word) || call.group.map { optionWords.contains(state.wordBehindGroup($0)) } == true
  if hasOptions { return parseCallOptions(&state, call) }
  state.closeGroup(call.group)
  return expression(call, state.range(from: call.first))
}

private func expression(_ call: OpenCall, _ range: SourceRange) -> SqlExpression {
  let name = call.name, arguments = call.arguments
  guard aggregates.contains(name), arguments.count < 2 else { return .functionCall(name, arguments, call.isDistinct, range) }
  if case .star = arguments.first { return .aggregate(name, nil, call.isDistinct, range) }
  return .aggregate(name, arguments.first, call.isDistinct, range)
}

/// Reads what a call has besides its arguments, from the last one on. If there is nothing, one of the words is an alias.
private func parseCallOptions(_ state: inout SqlParserState, _ call: OpenCall) -> SqlExpression {
  var options = SqlCallOptions()
  if state.skipWord("ORDER") { options.orderBy = parseOrder(&state) }
  if state.skipWord("SEPARATOR") { options.separator = parseExpression(&state) }
  options.ignoresNulls = readNulls(&state)
  state.closeGroup(call.group)
  let function = expression(call, state.range(from: call.first))
  if state.isWord("WITHIN") && state.isWord("GROUP", at: 1) {
    state.advance(by: 2)
    let group = state.openGroup()
    state.expectWord("ORDER")
    options.withinGroup = parseOrder(&state)
    state.closeGroup(group)
  }
  if state.isWord("FILTER") && state.kind(at: 1) == .leftParen {
    state.advance()
    let group = state.openGroup()
    state.expectWord("WHERE")
    options.filter = parseExpression(&state)
    state.closeGroup(group)
  }
  options.ignoresNulls = options.ignoresNulls ?? readNulls(&state)
  if state.isWord("OVER") && (state.kind(at: 1) == .leftParen || state.isAlias(at: 1)) {
    state.advance()
    options.window = parseWindow(&state)
  }
  state.height += 1
  return options == SqlCallOptions() ? function : .call(function, options, state.range(from: call.first))
}

/// Reads `BY a, b`.
private func parseOrder(_ state: inout SqlParserState) -> [OrderByItem] {
  state.expectWord("BY")
  return parseOrderByList(&state)
}

/// Reads `IGNORE NULLS` as true and `RESPECT NULLS` as false.
private func readNulls(_ state: inout SqlParserState) -> Bool? {
  let isIgnored = state.isWord("IGNORE")
  guard isIgnored || state.isWord("RESPECT"), state.isWord("NULLS", at: 1) else { return nil }
  state.advance(by: 2)
  return isIgnored
}

// MARK: - Windows

/// Reads `WINDOW w AS (…), v AS (…)`.
func parseNamedWindows(_ state: inout SqlParserState) -> [SqlNamedWindow] {
  var windows: [SqlNamedWindow] = []
  state.advance()
  repeat {
    let first = state.position, name = state.readColumnName("a name") ?? ""
    state.expectWord("AS")
    windows.append(SqlNamedWindow(name: name, window: parseWindow(&state), range: state.range(from: first)))
  } while state.skip(.comma)
  return windows
}

/// Reads `w` or `(w PARTITION BY a ORDER BY b ROWS …)`.
private func parseWindow(_ state: inout SqlParserState) -> SqlWindow {
  let first = state.position
  var window = SqlWindow(range: state.range(from: first))
  let group = state.currentKind == .leftParen ? state.openGroup() : nil
  let isPart = ["PARTITION", "ROWS", "RANGE", "GROUPS"].contains(state.word) && state.kind(at: 1) != .rightParen
  if state.isName && !isPart { window.name = state.readColumnName() }
  if group != nil {
    if state.skipWord("PARTITION") {
      state.expectWord("BY")
      window.partitionBy = parseExpressionList(&state)
    }
    if state.skipWord("ORDER") { window.orderBy = parseOrder(&state) }
    window.frame = parseFrame(&state)
    state.closeGroup(group)
  }
  window.range = state.range(from: first)
  return window
}

/// Reads `ROWS BETWEEN 1 PRECEDING AND CURRENT ROW EXCLUDE TIES`. Nil if there is no frame.
private func parseFrame(_ state: inout SqlParserState) -> SqlWindowFrame? {
  guard let unit = SqlFrameUnit(rawValue: state.word) else { return nil }
  let first = state.position
  state.advance()
  let hasEnd = state.skipWord("BETWEEN"), start = parseBound(&state)
  var end: SqlFrameBound?
  if hasEnd {
    state.expectWord("AND")
    end = state.currentKind == .rightParen ? .currentRow : parseBound(&state)
  }
  var exclusion: SqlFrameExclusion?
  if state.skipWord("EXCLUDE") {
    exclusion = SqlFrameExclusion(rawValue: state.word) ?? SqlFrameExclusion(rawValue: "\(state.word) \(state.word(at: 1))")
    if let exclusion {
      state.advance(by: exclusion == .group || exclusion == .ties ? 1 : 2)
    } else {
      state.reportMissing("'CURRENT ROW', 'GROUP', 'TIES' or 'NO OTHERS'")
    }
  }
  return SqlWindowFrame(unit: unit, start: start, end: end, exclusion: exclusion, range: state.range(from: first))
}

private func parseBound(_ state: inout SqlParserState) -> SqlFrameBound {
  let bound: SqlFrameBound? = switch (state.word, state.word(at: 1)) {
  case ("CURRENT", "ROW"): .currentRow
  case ("UNBOUNDED", "PRECEDING"): .unboundedPreceding
  case ("UNBOUNDED", "FOLLOWING"): .unboundedFollowing
  default: nil
  }
  if let bound {
    state.advance(by: 2)
    return bound
  }
  let distance = parseValue(&state)
  if state.skipWord("FOLLOWING") { return .following(distance) }
  state.expectWord("PRECEDING")
  return .preceding(distance)
}
