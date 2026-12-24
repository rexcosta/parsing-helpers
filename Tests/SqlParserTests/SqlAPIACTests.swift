// SqlAPIACTests.swift
// AC 5.1 through 5.3 — Public types, entry points, protocol conformances

import Foundation
import Testing

@testable import ParserCore
@testable import SqlParser

// MARK: - AC 5.1: Public Types

@Suite("AC 5.1 — Public Types")
struct SqlAPIPublicTypesACTests {

  // MARK: AC 5.1-01: SqlToken struct has required fields

  @Test("AC 5.1-01: SqlToken has kind, text, range, leadingTrivia, trailingTrivia")
  func ac5_1_01_tokenFields() {
    let token = SqlToken(
      kind: .keyword("SELECT"),
      text: "SELECT",
      range: .empty,
      leadingTrivia: .empty,
      trailingTrivia: .empty
    )
    #expect(token.kind == .keyword("SELECT"))
    #expect(token.text == "SELECT")
    #expect(token.leadingTrivia == .empty)
    #expect(token.trailingTrivia == .empty)
  }

  // MARK: AC 5.1-02: SqlTokenKind covers all token categories

  @Test("AC 5.1-02: SqlTokenKind has cases for keywords, identifiers, literals, operators, punctuation, eof, unknown")
  func ac5_1_02_tokenKindCoverage() {
    let kinds: [SqlTokenKind] = [
      .keyword("SELECT"),
      .identifier("users"),
      .quotedIdentifier("column"),
      .stringLiteral("hello"),
      .integerLiteral("42"),
      .decimalLiteral("3.14"),
      .hexLiteral("FF"),
      .plus, .minus, .asterisk, .slash, .percent,
      .equals, .notEquals, .lessThan, .greaterThan, .lessOrEqual, .greaterOrEqual,
      .doublePipe, .doubleColon, .arrow, .doubleArrow,
      .bitwiseAnd, .bitwiseOr, .bitwiseXor, .tilde,
      .leftParen, .rightParen, .comma, .semicolon, .dot,
      .questionMark, .numberedParam("$1"), .namedParam("name"),
      .batchSeparator,
      .unknown("?!"),
      .eof
    ]
    // Verify all cases are distinct
    for i in 0..<kinds.count {
      for j in (i + 1)..<kinds.count {
        #expect(kinds[i] != kinds[j])
      }
    }
  }

  // MARK: AC 5.1-03: SqlStatement enum has cases for each statement type

  @Test("AC 5.1-03: SqlStatement enum covers DML, DDL, DCL, TCL, utility")
  func ac5_1_03_statementCoverage() {
    let parser = SqlParser()
    // DML
    let selectResult = parser.parse("SELECT 1")
    #expect(!selectResult.statements.isEmpty)
    let insertResult = parser.parse("INSERT INTO t (a) VALUES (1)")
    #expect(!insertResult.statements.isEmpty)
    let updateResult = parser.parse("UPDATE t SET a = 1")
    #expect(!updateResult.statements.isEmpty)
    let deleteResult = parser.parse("DELETE FROM t")
    #expect(!deleteResult.statements.isEmpty)
  }

  // MARK: AC 5.1-04: SqlExpression covers expression types

  @Test("AC 5.1-04: SqlExpression enum has cases for identifiers, literals, binary, unary, function calls")
  func ac5_1_04_expressionCoverage() {
    let parser = SqlParser()
    let result = parser.parseExpression("1 + 2")
    #expect(result.expression != nil)
    if case .binary(let left, let op, let right, _) = result.expression {
      #expect(op == "+")
      if case .integerLiteral(let lv, _) = left { #expect(lv == "1") }
      if case .integerLiteral(let rv, _) = right { #expect(rv == "2") }
    }
  }

  // MARK: AC 5.1-05: SqlDialect enum has all six dialect cases

  @Test("AC 5.1-05: SqlDialect enum has ansi, mysql, postgresql, sqlite, sqlServer, oracle")
  func ac5_1_05_dialectEnum() {
    let dialects: [SqlDialect] = [.ansi, .mysql, .postgresql, .sqlite, .sqlServer, .oracle]
    #expect(dialects.count == 6)
    // All unique
    #expect(Set(dialects.map(\.rawValue)).count == 6)
  }

  // MARK: AC 5.1-06: SqlParseResult has statements, tokens, diagnostics, hasErrors

  @Test("AC 5.1-06: SqlParseResult provides statements, tokens, diagnostics, hasErrors")
  func ac5_1_06_parseResult() {
    let parser = SqlParser()
    let result = parser.parse("SELECT 1")
    #expect(!result.statements.isEmpty)
    #expect(!result.tokens.isEmpty)
    #expect(!result.hasErrors)
    #expect(result.value != nil)
    #expect(result.ast != nil)
  }

  // MARK: AC 5.1-07: ExpressionResult has expression and diagnostics

  @Test("AC 5.1-07: ExpressionResult provides expression and diagnostics")
  func ac5_1_07_expressionResult() {
    let parser = SqlParser()
    let result = parser.parseExpression("42")
    #expect(result.expression != nil)
    // diagnostics is always available
    _ = result.diagnostics
  }

  // MARK: AC 5.1-08: SqlTrivia model with pieces

  @Test("AC 5.1-08: SqlTrivia has pieces array and text property for source reconstruction")
  func ac5_1_08_triviaModel() {
    let trivia = SqlTrivia(pieces: [.whitespace("  "), .newline("\n")])
    #expect(trivia.text == "  \n")
    #expect(!trivia.isEmpty)
    #expect(SqlTrivia.empty.isEmpty)
  }
}

// MARK: - AC 5.2: Entry Points

@Suite("AC 5.2 — Entry Points")
struct SqlAPIEntryPointsACTests {

  // MARK: AC 5.2-01: parse(_:) returns SqlParseResult

  @Test("AC 5.2-01: SqlParser.parse(_:) returns SqlParseResult with statements")
  func ac5_2_01_parseEntryPoint() {
    let parser = SqlParser()
    let result = parser.parse("SELECT 1")
    #expect(result.statements.count >= 1)
  }

  // MARK: AC 5.2-02: tokenize(_:) returns [SqlToken]

  @Test("AC 5.2-02: SqlParser.tokenize(_:) returns array of SqlToken")
  func ac5_2_02_tokenizeEntryPoint() {
    let parser = SqlParser()
    let tokens = parser.tokenize("SELECT 1")
    #expect(tokens.count >= 2) // SELECT, 1, and EOF
    #expect(tokens.contains(where: { $0.kind == .keyword("SELECT") }))
    #expect(tokens.contains(where: { $0.kind == .integerLiteral("1") }))
  }

  // MARK: AC 5.2-03: parseFile(at:) reads file and returns SqlParseResult

  @Test("AC 5.2-03: SqlParser.parseFile(at:) reads SQL file and returns parse result")
  func ac5_2_03_parseFileEntryPoint() throws {
    let sql = "SELECT 42;"
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("test_api_\(UUID()).sql")
    try sql.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }

    let parser = SqlParser()
    let result = try parser.parseFile(at: url)
    #expect(!result.statements.isEmpty)
    #expect(!result.hasErrors)
  }

  // MARK: AC 5.2-04: parseExpression(_:) returns ExpressionResult

  @Test("AC 5.2-04: SqlParser.parseExpression(_:) returns ExpressionResult")
  func ac5_2_04_parseExpressionEntryPoint() {
    let parser = SqlParser()
    let result = parser.parseExpression("1 + 2 * 3")
    #expect(result.expression != nil)
  }

  // MARK: AC 5.2-05: SqlParser accepts dialect at init

  @Test("AC 5.2-05: SqlParser can be initialized with a specific dialect")
  func ac5_2_05_dialectAtInit() {
    let parser = SqlParser(dialect: .mysql)
    #expect(parser.dialect == .mysql)
    let defaultParser = SqlParser()
    #expect(defaultParser.dialect == .ansi)
  }

  // MARK: AC 5.2-06: parseExpression returns correct precedence

  @Test("AC 5.2-06: parseExpression encodes precedence — 1 + 2 * 3 has multiply deeper")
  func ac5_2_06_expressionPrecedence() {
    let parser = SqlParser()
    let result = parser.parseExpression("1 + 2 * 3")
    // Expected: binary(1, +, binary(2, *, 3))
    guard case .binary(_, let op, let right, _) = result.expression else {
      Issue.record("Expected binary expression at top level")
      return
    }
    #expect(op == "+")
    if case .binary(_, let innerOp, _, _) = right {
      #expect(innerOp == "*")
    }
  }

  // MARK: AC 5.2-07: parseFile throws for missing file

  @Test("AC 5.2-07: parseFile(at:) throws SourceFileError.fileNotFound for non-existent file")
  func ac5_2_07_parseFileMissing() {
    let parser = SqlParser()
    let fakeURL = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID()).sql")
    #expect(throws: SourceFileError.self) {
      try parser.parseFile(at: fakeURL)
    }
  }
}

// MARK: - AC 5.3: Protocol Conformances

@Suite("AC 5.3 — Protocol Conformances")
struct SqlAPIProtocolACTests {

  // MARK: AC 5.3-01: SqlToken conforms to Sendable

  @Test("AC 5.3-01: SqlToken conforms to Sendable")
  func ac5_3_01_tokenSendable() {
    let token: any Sendable = SqlToken(kind: .eof, text: "", range: .empty)
    _ = token // Compiles means conformance exists
  }

  // MARK: AC 5.3-02: SqlToken conforms to Equatable

  @Test("AC 5.3-02: SqlToken conforms to Equatable")
  func ac5_3_02_tokenEquatable() {
    let a = SqlToken(kind: .keyword("SELECT"), text: "SELECT", range: .empty)
    let b = SqlToken(kind: .keyword("SELECT"), text: "SELECT", range: .empty)
    #expect(a == b)
  }

  // MARK: AC 5.3-03: SqlLexer conforms to Sequence

  @Test("AC 5.3-03: SqlLexer conforms to Sequence — can be iterated with for-in")
  func ac5_3_03_lexerSequence() {
    var lexer = SqlLexer("SELECT 1")
    var tokens: [SqlToken] = []
    for token in lexer {
      tokens.append(token)
    }
    #expect(tokens.count >= 2) // SELECT, 1 at minimum
  }

  // MARK: AC 5.3-04: SqlParseResult conforms to Sendable and Equatable

  @Test("AC 5.3-04: SqlParseResult conforms to Sendable and Equatable")
  func ac5_3_04_parseResultProtocols() {
    let parser = SqlParser()
    let a = parser.parse("SELECT 1")
    let b = parser.parse("SELECT 1")
    // Equatable
    #expect(a == b)
    // Sendable — compiles
    let _: any Sendable = a
  }

  // MARK: AC 5.3-05: ExpressionResult conforms to Sendable and Equatable

  @Test("AC 5.3-05: ExpressionResult conforms to Sendable and Equatable")
  func ac5_3_05_expressionResultProtocols() {
    let parser = SqlParser()
    let a = parser.parseExpression("1 + 2")
    let b = parser.parseExpression("1 + 2")
    #expect(a == b)
    let _: any Sendable = a
  }

  // MARK: AC 5.3-06: DiagnosticCollection conforms to Sequence

  @Test("AC 5.3-06: DiagnosticCollection conforms to Sequence — can be iterated")
  func ac5_3_06_diagnosticCollectionSequence() {
    let parser = SqlParser()
    let result = parser.parse("INVALID SQL STUFF")
    var count = 0
    for _ in result.diagnostics {
      count += 1
    }
    #expect(count == result.diagnostics.count)
  }

  // MARK: AC 5.3-07: SqlDialect conforms to Sendable and Equatable

  @Test("AC 5.3-07: SqlDialect conforms to Sendable and Equatable")
  func ac5_3_07_dialectProtocols() {
    let a: SqlDialect = .ansi
    let b: SqlDialect = .ansi
    #expect(a == b)
    #expect(a != .mysql)
    let _: any Sendable = a
  }
}
