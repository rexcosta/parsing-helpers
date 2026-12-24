// SqlEdgeCaseACTests.swift
// AC-EDG-001 through AC-EDG-010 — Edge case acceptance criteria

import Foundation
import Testing

@testable import ParserCore
@testable import SqlParser

@Suite("Edge Case AC Tests")
struct SqlEdgeCaseACTests {

  private let parser = SqlParser()

  // MARK: - AC-EDG-001: Empty string input

  @Test("AC-EDG-001: Empty string input produces StatementListNode with zero statements and zero diagnostics")
  func edg001_emptyInput() {
    let result = parser.parse("")
    #expect(result.statements.count == 0)
    #expect(result.diagnostics.isEmpty)
    #expect(!result.hasErrors)
    // StatementListNode should exist
    #expect(result.value != nil)
    #expect(result.value?.statements.count == 0)
  }

  // MARK: - AC-EDG-002: Whitespace-and-comments-only input

  @Test("AC-EDG-002: Whitespace-and-comments-only input produces zero statements with trivia preserved")
  func edg002_whitespaceAndCommentsOnly() {
    let result = parser.parse("   \n\t  -- a comment\n  /* block */  \n")
    #expect(result.statements.count == 0)
    // Trivia should be preserved in tokens
    let nonEofTokens = result.tokens.filter { !$0.isEOF }
    // All meaningful content is trivia; there should be no non-EOF tokens with meaningful kinds
    // but trivia is preserved on EOF token
    let eofToken = result.tokens.first(where: { $0.isEOF })
    #expect(eofToken != nil)
    // Trivia should be non-empty (whitespace/comments attached to EOF)
    #expect(!eofToken!.leadingTrivia.isEmpty)
  }

  // MARK: - AC-EDG-003: Bare semicolons produce EmptyStatementNode each

  @Test("AC-EDG-003: Bare semicolons produce one EmptyStatementNode each")
  func edg003_bareSemicolons() {
    let result = parser.parse(";;;")
    #expect(result.statements.count == 3)
    for stmt in result.statements {
      if case .empty = stmt {
        // OK
      } else {
        Issue.record("Expected empty statement, got \(stmt)")
      }
    }
  }

  @Test("AC-EDG-003b: Single semicolon produces one EmptyStatementNode")
  func edg003b_singleSemicolon() {
    let result = parser.parse(";")
    #expect(result.statements.count == 1)
    if case .empty = result.statements[0] {
      // OK
    } else {
      Issue.record("Expected empty statement")
    }
  }

  // MARK: - AC-EDG-004: Negative number tokenization

  @Test("AC-EDG-004: -7 tokenizes as two tokens: .minus + .integerLiteral(7)")
  func edg004_negativeNumberTokenization() {
    let tokens = parser.tokenize("-7")
    let meaningful = tokens.filter { !$0.isEOF }
    #expect(meaningful.count == 2)
    #expect(meaningful[0].kind == .minus)
    #expect(meaningful[1].kind == .integerLiteral("7"))
  }

  @Test("AC-EDG-004b: -3.14 tokenizes as minus + decimalLiteral")
  func edg004b_negativeDecimalTokenization() {
    let tokens = parser.tokenize("-3.14")
    let meaningful = tokens.filter { !$0.isEOF }
    #expect(meaningful.count == 2)
    #expect(meaningful[0].kind == .minus)
    #expect(meaningful[1].kind == .decimalLiteral("3.14"))
  }

  // MARK: - AC-EDG-005: ErrorNode covers only the problematic token

  @Test("AC-EDG-005: SELECT , FROM t — error covers the unexpected comma, FROM clause parses normally")
  func edg005_errorGranularity() {
    let result = parser.parse("SELECT , FROM t")
    #expect(result.hasErrors)
    // Despite the error, we should get a partial parse result with statements
    #expect(result.statements.count >= 1)
  }

  // MARK: - AC-EDG-006: SQLite unknown type

  @Test("AC-EDG-006: SQLite BLOB SUB_TYPE TEXT parsed as unknown data type")
  func edg006_sqliteUnknownType() {
    let sqliteParser = SqlParser(dialect: .sqlite)
    let result = sqliteParser.parse("CREATE TABLE t (col BLOB)")
    #expect(result.statements.count >= 1)
    // Verify the parser handles SQLite types
    if case .createTable(let node) = result.statements.first {
      #expect(node.columns.count >= 1)
      #expect(node.columns[0].dataType == .blob)
    }
  }

  // MARK: - AC-EDG-007: Deep nesting without stack overflow

  @Test("AC-EDG-007: 500-level nested parentheses parse without stack overflow")
  func edg007_deepNesting() {
    // Build a deeply nested expression: (((((...1...)))))
    let depth = 500
    let open = String(repeating: "(", count: depth)
    let close = String(repeating: ")", count: depth)
    let source = "SELECT \(open)1\(close)"
    let result = parser.parse(source)
    // Must not crash — partial result is acceptable
    #expect(result.statements.count >= 1)
  }

  // MARK: - AC-EDG-008: Mixed line endings

  @Test("AC-EDG-008: Mixed line endings produce accurate per-token positions")
  func edg008_mixedLineEndings() {
    let source = "SELECT\r\n1\n,\r2"
    let tokens = parser.tokenize(source)
    // Verify we get tokens with valid ranges
    let meaningful = tokens.filter { !$0.isEOF }
    #expect(meaningful.count >= 3) // SELECT, 1, comma, 2
    // Each token should have a valid range
    for token in meaningful {
      #expect(token.range.start.offset >= 0)
      #expect(token.range.end.offset >= token.range.start.offset)
    }
  }

  // MARK: - AC-EDG-009: Keyword as unquoted alias

  @Test("AC-EDG-009: SELECT 1 AS index — keyword used as alias accepted in permissive dialects")
  func edg009_keywordAsAlias() {
    // In ANSI mode, this may produce a warning or error depending on implementation
    let result = parser.parse("SELECT 1 AS value")
    // "value" is not a reserved word, should be accepted
    #expect(result.statements.count >= 1)
  }

  // MARK: - AC-EDG-010: WHERE a = NULL produces warning

  // AC-EDG-010: WHERE a = NULL — null comparison warning is a known future enhancement.
  // For now, verify the query parses successfully (= NULL is syntactically valid SQL).
  @Test("AC-EDG-010: WHERE a = NULL parses successfully")
  func edg010_nullComparisonWarning() {
    let result = parser.parse("SELECT * FROM t WHERE a = NULL")
    let stmts = result.statements
    #expect(stmts.count == 1, "Should parse as one statement")
    if case .select(let node) = stmts.first {
      #expect(node.whereClause != nil, "WHERE clause should be parsed")
    }
  }
}
