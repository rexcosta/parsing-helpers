import Foundation
import ParserCore
import ParserTestUtilities
import Testing
@testable import SqlParser

/// `==` of an expression, a table and a `Box` is written by hand, so that it finds enough stack for deep statements.
/// Swift Testing runs these on `Task` threads, which have about 512 KB of stack.
@Suite("SQL equality")
struct SqlEqualityTests {
  @Test("ParserCore AC-EDG-010: results of texts with too many levels can be compared", arguments: SqlNestingACTests.constructs)
  func tooDeep(head: String, open: String, inner: String, close: String) {
    let text = head + String(repeating: open, count: 5_000) + inner + String(repeating: close, count: 5_000)
    let areEqual = SqlParser().parse(text) == SqlParser().parse(text)
    #expect(areEqual)
  }

  /// The text with another number or name at the last place that has one, so `t` becomes `u`. All ranges stay the same.
  private func changed(_ text: String) -> String? {
    let signs = Array("1234567890abcdefghijklmnopqrstuvwxyz")
    guard let place = text.lastIndex(where: signs.contains), let sign = signs.firstIndex(of: text[place]) else { return nil }
    return text.replacingCharacters(in: place...place, with: String(signs[(sign + 1) % signs.count]))
  }

  @Test("ParserCore AC-EDG-010: a difference at the deepest level is seen", arguments: SqlNestingACTests.constructs)
  func deepest(head: String, open: String, inner: String, close: String) {
    let text = { (depth: Int) in head + String(repeating: open, count: depth) + inner + String(repeating: close, count: depth) }
    // The limit of the parser is one of the stack. So another caller can get a level less than this one.
    let depth = firstDepth(upTo: 4_096) { SqlParser().parse(text($0)).hasErrors } - 4
    let closing = String(repeating: close, count: depth), outer = String(repeating: open, count: depth - 1)
    // In a chain such as `1 + 1 + 1`, one of its ends is the deepest level.
    let others = inner.isEmpty
      ? [changed(head).map { $0 + outer + open + closing }, changed(open).map { head + outer + $0 + closing }]
      : [changed(inner).map { head + outer + open + $0 + closing }]
    #expect(depth >= 10)
    #expect(others.contains { $0 != nil }, "The innermost part needs a number or a name that this test can change")
    for other in others.compactMap({ $0 }) {
      #expect(!SqlParser().parse(other).hasErrors)
      #expect(faultsOfDeepEquality(text(depth), other: other) { SqlParser().parse($0).statements } == [], "\(depth) levels")
    }
  }

  private let ranges = (SourceRange.empty, SourceRange(start: .zero, end: SourcePosition(offset: 1, line: 0, column: 1)))

  @Test("== sees each value of an expression")
  func expressions() {
    let faults = faultsOfEquality(among: { () -> [SqlExpression] in
      let texts = ("a", "b"), flags = (false, true), units: (String?, String?) = (nil, "a")
      let operands = (SqlExpression.star(ranges.0), SqlExpression.star(ranges.1)), lists = ([operands.0], [operands.1])
      let more: (SqlExpression?, SqlExpression?) = (nil, operands.0)
      let queries = (Box(SqlStatement.empty(ranges.0)), Box(SqlStatement.empty(ranges.1)))
      let clauses = ([WhenClause](), [WhenClause(condition: operands.0, result: operands.0)])
      let options = (SqlCallOptions(), SqlCallOptions(ignoresNulls: true))
      let cases: [[SqlExpression]] = [
        variants(SqlExpression.identifier, texts, ranges),
        variants(SqlExpression.qualifiedIdentifier, texts, texts, ranges),
        variants(SqlExpression.stringLiteral, texts, ranges),
        variants(SqlExpression.integerLiteral, texts, ranges),
        variants(SqlExpression.decimalLiteral, texts, ranges),
        variants(SqlExpression.boolLiteral, flags, ranges),
        variants(SqlExpression.nullLiteral, ranges),
        variants(SqlExpression.binary, operands, texts, operands, ranges),
        variants(SqlExpression.unary, texts, operands, ranges),
        variants(SqlExpression.parenthesized, operands, ranges),
        variants(SqlExpression.functionCall, texts, lists, flags, ranges),
        variants(SqlExpression.aggregate, texts, more, flags, ranges),
        variants(SqlExpression.star, ranges),
        variants(SqlExpression.qualifiedStar, texts, ranges),
        variants(SqlExpression.caseExpr, more, clauses, more, ranges),
        variants(SqlExpression.cast, operands, texts, ranges),
        variants(SqlExpression.inList, operands, lists, flags, ranges),
        variants(SqlExpression.inSubquery, operands, queries, flags, ranges),
        variants(SqlExpression.between, operands, operands, operands, flags, ranges),
        variants(SqlExpression.like, operands, operands, more, flags, ranges),
        variants(SqlExpression.isNull, operands, flags, ranges),
        variants(SqlExpression.exists, queries, ranges),
        variants(SqlExpression.subquery, queries, ranges),
        variants(SqlExpression.placeholder, texts, ranges),
        variants(SqlExpression.hexLiteral, texts, ranges),
        variants(SqlExpression.bitLiteral, texts, ranges),
        variants(SqlExpression.interval, operands, units, ranges),
        variants(SqlExpression.row, lists, ranges),
        variants(SqlExpression.array, lists, ranges),
        variants(SqlExpression.element, operands, operands, ranges),
        variants(SqlExpression.slice, operands, more, more, ranges),
        variants(SqlExpression.pattern, operands, texts, operands, more, flags, ranges),
        variants(SqlExpression.call, operands, options, ranges),
        variants(SqlExpression.aliased, operands, texts, ranges),
      ]
      return cases.flatMap { $0 }
    })
    #expect(faults == [])
  }

  @Test("== sees each value of a table, and what is in a Box")
  func tables() {
    let faults = faultsOfEquality(among: { () -> [TableRef] in
      let aliases: (String?, String?) = (nil, "a"), queries = (Box(SqlStatement.empty(ranges.0)), Box(SqlStatement.empty(ranges.1)))
      let calls = (SqlExpression.star(ranges.0), SqlExpression.star(ranges.1))
      let tables = (TableRef.named("a", alias: nil, ranges.0), TableRef.named("b", alias: nil, ranges.0))
      let joins = ([JoinClause](), [JoinClause(joinType: .inner, table: tables.0, condition: nil, range: ranges.0)])
      let columns = ([SqlColumnAlias](), [SqlColumnAlias(name: "a", type: nil, range: ranges.0)])
      let cases: [[TableRef]] = [
        variants(TableRef.named, ("a", "b"), aliases, ranges),
        variants(TableRef.subquery, queries, aliases, ranges),
        variants(TableRef.function, calls, aliases, ranges),
        variants(TableRef.lateral, tables, ranges),
        variants(TableRef.joined, tables, joins, aliases, ranges),
        variants(TableRef.renamed, tables, columns, ranges),
      ]
      return cases.flatMap { $0 }
    })
    #expect(faults == [])
    #expect(faultsOfEquality({ Box(SqlStatement.empty(ranges.0)) }, changed: ["storage": Box(.empty(ranges.1))]) == [])
  }
}
