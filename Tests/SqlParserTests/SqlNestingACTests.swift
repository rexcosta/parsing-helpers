// SqlNestingACTests.swift
// AC 6.2 and AC-EDG-007 — Nesting depth
// Swift Testing runs these on `Task` threads, which have about 512 KB of stack.

import Testing
import ParserCore
import ParserTestUtilities
import SqlParser

@Suite("Nesting depth")
struct SqlNestingACTests {

  /// What comes first, what nests, the innermost part, and what closes a level.
  static let constructs = [
    ("SELECT ", "(", "1", ")"),
    ("SELECT ", "(SELECT ", "1", ")"),
    ("SELECT ", "f(", "1", ")"),
    ("SELECT ", "CAST(", "1", " AS INT)"),
    ("SELECT ", "CASE ", "1", " WHEN 1 THEN 1 END"),
    ("SELECT ", "CASE WHEN ", "1", " THEN 1 END"),
    ("SELECT ", "CASE WHEN 1 THEN ", "1", " END"),
    ("SELECT ", "CASE WHEN 1 THEN 1 ELSE ", "1", " END"),
    ("SELECT ", "NOT ", "1", ""),
    ("SELECT ", "- ", "1", ""),
    ("SELECT 1", " + 1", "", ""),
    ("SELECT 1", " IS NULL", "", ""),
    ("SELECT 1", "::int", "", ""),
    ("SELECT a", "[1]", "", ""),
    ("SELECT (a)", ".b", "", ""),
    ("SELECT ", "a := ", "1", ""),
    ("SELECT ", "PRIOR ", "a", ""),
    ("SELECT ", "(1, ", "1", ")"),
    ("SELECT ", "ROW(", "1", ")"),
    ("SELECT ", "ARRAY[", "1", "]"),
    ("SELECT ", "[", "1", "]"),
    ("SELECT ", "a[", "1", "]"),
    ("SELECT ", "INTERVAL (", "1", ") DAY"),
    ("SELECT ", "EXTRACT(DAY FROM ", "1", ")"),
    ("SELECT ", "ARRAY(SELECT ", "1", ")"),
    ("SELECT ", "f(1 ORDER BY ", "1", ")"),
    ("SELECT ", "f(1) FILTER (WHERE ", "1", ")"),
    ("SELECT ", "f(1) OVER (ORDER BY ", "1", ")"),
    ("SELECT * FROM ", "(SELECT * FROM ", "t", ") x"),
    ("SELECT * FROM ", "(", "t", ")"),
    ("SELECT * FROM ", "(t JOIN ", "t", " ON 1)"),
    ("SELECT * FROM t", " JOIN (t", "", ") ON 1"),
    ("SELECT * FROM t", " JOIN t", "", " ON 1"),
    ("SELECT * FROM ", "LATERAL f((SELECT * FROM ", "t", "))"),
    ("SELECT 1 WHERE ", "a IN (SELECT a FROM t WHERE ", "1", ")"),
    ("SELECT 1 WHERE ", "EXISTS (SELECT 1 WHERE ", "1", ")"),
    ("SELECT 1", " UNION SELECT 1", "", ""),
    ("SELECT 1 UNION ", "(SELECT 1 UNION ", "SELECT 1", ")"),
    ("", "(", "SELECT 1", ")"),
    ("", "WITH a AS (", "SELECT 1", ") SELECT 1"),
    ("SELECT 1 LIMIT ", "(SELECT 1 LIMIT ", "1", ")"),
    ("SELECT 1 FOR UPDATE WAIT ", "(SELECT 1 FOR UPDATE WAIT ", "1", ")"),
    ("", "EXPLAIN ", "SELECT 1", ""),
  ]

  private func rep(_ text: String, _ count: Int) -> String {
    String(repeating: text, count: count)
  }

  private func firstSelect(_ result: SqlParseResult) -> SelectNode? {
    if case .select(let node)? = result.value?.statements.first { node } else { nil }
  }

  /// The number in the first column of a SELECT.
  private func firstLiteral(_ statement: SqlStatement) -> String? {
    guard case .select(let node) = statement,
      case .expr(.integerLiteral(let value, _), _)? = node.columns.first
    else { return nil }
    return value
  }

  /// How many `.parenthesized` expressions sit inside each other in the first column.
  private func parenthesisDepth(_ result: SqlParseResult) -> Int {
    guard case .expr(var expression, _)? = firstSelect(result)?.columns.first else { return -1 }
    var depth = 0
    while case .parenthesized(let inner, _) = expression {
      depth += 1
      expression = inner
    }
    return depth
  }

  /// How many set operations follow each other after the first SELECT.
  private func chainLength(_ result: SqlParseResult) -> Int {
    var node = firstSelect(result)
    var length = 0
    while let operation = node?.setOperation {
      length += 1
      node = operation.value.right.value
    }
    return length
  }

  /// How many subqueries inside each other still parse without an error after `prefix`.
  private func deepestSubqueries(after prefix: String) -> Int {
    (0...).first { depth in
      let source = prefix + rep("(SELECT ", depth + 1) + "1" + rep(")", depth + 1)
      return SqlParser().parse(source).diagnostics.hasErrors
    }!
  }

  // MARK: - Depth

  @Test("15 levels parse completely, also in a debug build", arguments: constructs)
  func ordinaryDepth(head: String, open: String, inner: String, close: String) {
    #expect(SqlParser().parse(head + rep(open, 15) + inner + rep(close, 15)).diagnostics.errors.isEmpty)
  }

  @Test("AC-EDG-007: nesting that does not fit gives one error, and every statement after it parses", arguments: constructs)
  func edg007_tooDeep(head: String, open: String, inner: String, close: String) {
    let result = SqlParser().parse(head + rep(open, 5_000) + inner + rep(close, 5_000) + "; SELECT 2; SELECT 3")
    #expect(result.diagnostics.errors.map(\.code) == [SqlDiagnosticCode.depthLimitExceeded.rawValue])
    #expect(result.value?.statements.dropFirst().map(firstLiteral) == ["2", "3"])
  }

  @Test("AC-EDG-007: the levels around an over-deep group, which do not fit either, belong to the same report")
  func edg007_reportedOnce() {
    let subqueries = deepestSubqueries(after: "SELECT ") * 3 / 4
    let groups = rep("(SELECT ", subqueries) + rep("(", 900) + "1" + rep(" + 1)", 900) + rep(")", subqueries)
    let result = SqlParser().parse("SELECT " + groups + "; SELECT 2")
    #expect(result.diagnostics.errors.map(\.code) == [SqlDiagnosticCode.depthLimitExceeded.rawValue])
    #expect(result.value?.statements.last.flatMap(firstLiteral) == "2")
  }

  @Test("AC-EDG-007: a second over-deep group gets a report of its own")
  func edg007_secondGroup() {
    let group = rep("(SELECT ", 5_000) + "1" + rep(")", 5_000)
    let code = SqlDiagnosticCode.depthLimitExceeded.rawValue
    #expect(SqlParser().parse("SELECT \(group), \(group)").diagnostics.errors.map(\.code) == [code, code])
    #expect(SqlParser().parse("SELECT \(group); SELECT \(group)").diagnostics.errors.map(\.code) == [code, code])
  }

  @Test("AC-EDG-007: an expression has a report of its own, whatever stands before it or in it")
  func edg007_otherMessages() {
    let chain = rep(" + 1", 5_000), code = SqlDiagnosticCode.depthLimitExceeded.rawValue
    #expect(SqlParser().parse("SELECT f(1\(chain)), f(1\(chain))").diagnostics.errors.map(\.code) == [code, code])
    #expect(SqlParser().parse("SELECT f(a = NULL)\(chain)").diagnostics.errors.map(\.code) == [code])
  }

  @Test("AC 6.2: 1,000 nested parentheses parse completely")
  func ac62_parentheses() {
    let result = SqlParser().parse("SELECT " + rep("(", 1_000) + "1" + rep(")", 1_000))
    #expect(result.diagnostics.errors.isEmpty)
    #expect(parenthesisDepth(result) == 1_000)
  }

  @Test("AC 6.2: a chain of 1,000 set operations parses completely")
  func ac62_setOperationChain() {
    let result = SqlParser().parse("SELECT 1" + rep(" UNION ALL SELECT 1", 1_000))
    #expect(result.diagnostics.errors.isEmpty)
    #expect(chainLength(result) == 1_000)
  }

  @Test("AC 6.2: groups next to each other do not add up")
  func ac62_neighbours() {
    let parentheses = rep("(", 700) + "1" + rep(")", 700)
    let chain = "(SELECT 1" + rep(" UNION ALL SELECT 1", 700) + ")"
    for group in [parentheses, chain] {
      #expect(SqlParser().parse("SELECT \(group), \(group) + \(group)").diagnostics.errors.isEmpty)
    }
    #expect(SqlParser().parse("SELECT * FROM (a JOIN b)" + rep(", (a JOIN b)", 3_000)).diagnostics.errors.isEmpty)
  }

  @Test("AC 6.2: a long chain leaves less room for other nesting, because freeing the chain needs stack too")
  func ac62_chainReservesStack() {
    let chain = "SELECT 1" + rep(" UNION ALL SELECT 1", 999) + " UNION ALL SELECT "
    #expect(deepestSubqueries(after: chain) < deepestSubqueries(after: "SELECT ") * 3 / 4)
  }

  /// Before the chain reserved stack, a release build crashed here when it freed the result.
  @Test("AC 6.2: a long chain with deep nesting at its end can be freed", arguments: constructs.filter { $0.0.hasPrefix("SELECT ") })
  func ac62_nestingAfterAChain(head: String, open: String, inner: String, close: String) {
    for chain in [rep("SELECT 1 UNION ALL ", 999) + head, rep("SELECT 1 UNION ALL ", 500) + "SELECT " + rep("(", 499)] {
      var result: SqlParseResult? = SqlParser().parse(chain + rep(open, 5_000) + inner + rep(close, 5_000))
      #expect(result?.diagnostics.hasErrors == true)
      result = nil
    }
  }

  /// Before the set operations counted as levels, this crashed when it freed the result.
  @Test("AC 6.2: a long chain of operators behind a long chain of set operations can be freed")
  func ac62_operatorsBehindAChain() {
    var result: SqlParseResult? = SqlParser().parse("SELECT (SELECT 1" + rep(" UNION SELECT 1", 990) + ")" + rep(" + 1", 1_400) + "; SELECT 2")
    #expect(result?.diagnostics.errors.map(\.code) == [SqlDiagnosticCode.depthLimitExceeded.rawValue])
    #expect(result?.value?.statements.last.flatMap(firstLiteral) == "2")
    result = nil
  }

  @Test("A result parsed on the main thread can be freed on a small stack", arguments: ["(", "(SELECT ", "f("])
  @MainActor func freedOnASmallStack(open: String) {
    let source = "SELECT " + rep(open, 5_000) + "1" + rep(")", 5_000)
    nonisolated(unsafe) var result: SqlParseResult? = SqlParser().parse(source)
    let isFreed = onSmallStack {
      result = nil
      return result == nil
    }
    #expect(isFreed)
  }

  // MARK: - Chains

  /// The operands of `expression`, in the order of the text, and how many levels it has.
  private func operands(of expression: SqlExpression, _ name: String) -> (count: Int, depth: Int) {
    var open = [(expression, 1)], count = 0, depth = 0
    while let (next, level) = open.popLast() {
      depth = max(depth, level)
      if case .binary(let left, name, let right, _) = next { open += [(right, level + 1), (left, level + 1)] } else { count += 1 }
    }
    return (count, depth)
  }

  @Test("AC 6.2: a chain of AND, OR or || can have any length", arguments: ["AND", "OR", "||"])
  func ac62_longChain(name: String) {
    let source = "SELECT a" + rep(" \(name) a", 50_000) + ", b"
    nonisolated(unsafe) var result: SqlParseResult? = SqlParser().parse(source)
    #expect(result?.diagnostics.isEmpty == true)
    #expect(result.flatMap(firstSelect)?.columns.count == 2)
    if case .expr(let chain, _)? = result.flatMap(firstSelect)?.columns.first {
      let (count, depth) = operands(of: chain, name)
      #expect(count == 50_001 && depth < 20)
      #expect(chain.range.start.offset == 7 && chain.range.end.offset == source.utf8.count - 3)
    }
    let isFreed = onSmallStack {
      result = nil
      return result == nil
    }
    #expect(isFreed)
  }

  @Test("AC 6.2: up to 100 operands, a chain goes from left to right as any other operator")
  func ac62_shortChain() {
    for (count, expected) in [(2, 2), (100, 100), (101, 8)] {
      guard let chain = SqlParser().parseExpression("a" + rep(" OR a", count - 1)).expression else { continue }
      #expect(operands(of: chain, "OR") == (count, expected))
    }
    #expect(read("SELECT a OR b OR c AND d AND e OR f") == "SELECT {{{a OR b} OR {{c AND d} AND e}} OR f}")
  }

  @Test("AC 6.2: a chain that is too long does not hide what stands behind its group")
  func ac62_chainInAGroup() {
    let result = SqlParser().parse("SELECT f(1" + rep(" + 1", 5_000) + ") + 1 + 2 AS a, b FROM t")
    #expect(result.diagnostics.errors.map(\.code) == [SqlDiagnosticCode.depthLimitExceeded.rawValue])
    #expect(result.statements.map(SqlText.statement) == ["SELECT {{F() + 1} + 2} AS a, b FROM t"])
    let source = "SELECT f(1" + rep(" + 1", 5_000) + ")"
    guard case .expr(let chain, _)? = firstSelect(SqlParser().parse(source + rep(" + 1", 500)))?.columns.first,
      case .expr(.functionCall("F", let arguments, _, _), _)? = firstSelect(SqlParser().parse(source))?.columns.first
    else { Issue.record("wrong tree"); return }
    #expect(operands(of: chain, "+").count == 501)
    #expect(arguments.map { [$0.range.start.offset, $0.range.end.offset] } == [[9, source.utf8.count - 1]])
  }

  /// The longest chain of ` + 1` behind `source` that parses without an error.
  private func longestChain(behind source: String) -> Int {
    var fitting = 0, tooLong = 4_000
    while tooLong - fitting > 1 {
      let count = (fitting + tooLong) / 2
      if SqlParser().parse("SELECT " + source + rep(" + 1", count)).diagnostics.hasErrors { tooLong = count } else { fitting = count }
    }
    return fitting
  }

  /// The tree has the levels of both, and freeing it takes stack for each of them.
  @Test("AC 6.2: a chain of 1,000 operators parses completely, but the levels in its first operand count too", arguments: [
    ("(", ")", 1), ("f(", ")", 1), ("f(", ", 2)", 1), ("f(1 ORDER BY ", ")", 2),
  ])
  func ac62_levelsBeforeAChain(open: String, close: String, levels: Int) {
    let chain = longestChain(behind: "1")
    #expect(chain >= 1_000)
    #expect(longestChain(behind: rep(open, 20) + "1" + rep(close, 20)) <= chain - 20 * levels)
  }

  @Test("AC 6.2: a chain of OR counts as 99 levels with 100 operands, but as 9 with 200")
  func ac62_levelsOfAChain() {
    let chain = longestChain(behind: "(1)")
    #expect(chain - longestChain(behind: "(1" + rep(" OR 1", 99) + ")") == 99)
    #expect(chain - longestChain(behind: "(1" + rep(" OR 1", 199) + ")") == 9)
  }

  @Test("AC 6.2: a long chain of AND, OR or || counts as few levels")
  func ac62_nestedLongChains() {
    let source = (0..<40).reduce("1") { inner, _ in "(" + inner + rep(" OR 1", 100) + ")" }
    #expect(SqlParser().parse("SELECT " + source).diagnostics.errors.isEmpty)
  }

  /// Both take little stack to read, but the tree has as many levels as both together.
  @Test("AC 6.2: a chain around deep nesting can be freed", arguments: constructs.filter { $0.0.hasPrefix("SELECT ") && $0.1 != " UNION SELECT 1" })
  func ac62_chainAroundNesting(head: String, open: String, inner: String, close: String) {
    for count in [200, 400, 800] {
      nonisolated(unsafe) var result: SqlParseResult? = SqlParser().parse(
        head + rep("(", 200) + rep(open, count) + inner + rep(close, count) + rep(" + 1", 2_000) + rep(") + 1", 200) + rep(" + 1", 2_000))
      let isFreed = onSmallStack {
        result = nil
        return result == nil
      }
      #expect(isFreed)
    }
  }

  // MARK: - Grouping

  @Test("Operators between closing parentheses bind as before")
  func grouping() {
    guard case .binary(let left, "*", .integerLiteral("3", _), _) = SqlParser().parseExpression("((1) + 2) * 3").expression,
      case .parenthesized(.binary(.parenthesized(.integerLiteral("1", _), _), "+", .integerLiteral("2", _), _), let range) = left
    else {
      Issue.record("wrong tree")
      return
    }
    #expect(range.start.offset == 0 && range.end.offset == 9)
  }
}
