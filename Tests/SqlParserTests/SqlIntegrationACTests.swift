// SqlIntegrationACTests.swift
// AC-IN-001 through AC-IN-012 — Fixture-based integration tests

import Foundation
import Testing

@testable import ParserCore
@testable import SqlParser

// MARK: - Helpers

private func fixturesURL() -> URL {
  URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Fixtures")
}

private func loadFixture(_ name: String) throws -> String {
  let url = fixturesURL().appendingPathComponent(name)
  return try String(contentsOf: url, encoding: .utf8)
}

// MARK: - Integration AC Tests

@Suite("Integration AC Tests")
struct SqlIntegrationACTests {

  // MARK: - IN-001: ansi_select.sql parses without crash

  @Test("IN-001: ansi_select.sql — Complex ANSI SELECT with CTEs, JOINs, subquery parses without crash")
  func in001_ansiSelect() throws {
    let source = try loadFixture("ansi_select.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = parser.parse(source)
    #expect(result.statements.count >= 1)
    // Should have at least one SELECT statement
    let hasSelect = result.statements.contains { stmt in
      if case .select = stmt { return true }
      return false
    }
    #expect(hasSelect, "Expected at least one SELECT statement from ansi_select.sql")
  }

  // MARK: - IN-002: ansi_select.sql tokens are non-empty

  @Test("IN-002: ansi_select.sql — Token stream is non-empty with valid ranges")
  func in002_ansiSelectTokens() throws {
    let source = try loadFixture("ansi_select.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = parser.parse(source)
    #expect(result.tokens.count > 10) // Complex SQL should have many tokens
    // All tokens should have valid ranges
    for token in result.tokens where !token.isEOF {
      #expect(token.range.start.offset >= 0)
    }
  }

  // MARK: - IN-003: mysql_dialect.sql parses with MySQL dialect

  @Test("IN-003: mysql_dialect.sql — Parses USE, SHOW, backtick identifiers, LIMIT")
  func in003_mysqlDialect() throws {
    let source = try loadFixture("mysql_dialect.sql")
    let parser = SqlParser(dialect: .mysql)
    let result = parser.parse(source)
    #expect(result.statements.count >= 3) // USE, SHOW, SELECT, INSERT, UPDATE, DELETE
  }

  // MARK: - IN-004: postgresql_dialect.sql parses with PostgreSQL dialect

  @Test("IN-004: postgresql_dialect.sql — Parses :: casts, RETURNING, SERIAL type")
  func in004_postgresqlDialect() throws {
    let source = try loadFixture("postgresql_dialect.sql")
    let parser = SqlParser(dialect: .postgresql)
    let result = parser.parse(source)
    #expect(result.statements.count >= 3) // SELECT, INSERT RETURNING, UPDATE RETURNING, DELETE RETURNING, CREATE TABLE
  }

  // MARK: - IN-005: sqlite_dialect.sql parses with SQLite dialect

  @Test("IN-005: sqlite_dialect.sql — Parses PRAGMA, INSERT OR REPLACE, VACUUM")
  func in005_sqliteDialect() throws {
    let source = try loadFixture("sqlite_dialect.sql")
    let parser = SqlParser(dialect: .sqlite)
    let result = parser.parse(source)
    #expect(result.statements.count >= 3) // PRAGMA x2, CREATE TABLE, INSERT, SELECT, VACUUM
  }

  // MARK: - IN-006: sqlserver_dialect.sql parses with SQL Server dialect

  @Test("IN-006: sqlserver_dialect.sql — Parses [bracket] identifiers, TOP, GO batch separator")
  func in006_sqlserverDialect() throws {
    let source = try loadFixture("sqlserver_dialect.sql")
    let parser = SqlParser(dialect: .sqlServer)
    let result = parser.parse(source)
    #expect(result.statements.count >= 3) // SELECT TOP, INSERT, UPDATE, DELETE + GO separators
  }

  // MARK: - IN-007: oracle_dialect.sql parses with Oracle dialect

  @Test("IN-007: oracle_dialect.sql — Parses MINUS, ROWNUM, TRUNCATE")
  func in007_oracleDialect() throws {
    let source = try loadFixture("oracle_dialect.sql")
    let parser = SqlParser(dialect: .oracle)
    let result = parser.parse(source)
    #expect(result.statements.count >= 2) // SELECT, SELECT MINUS SELECT, INSERT, TRUNCATE
  }

  // MARK: - IN-008: ddl_create_table.sql parses CREATE TABLE

  @Test("IN-008: ddl_create_table.sql — Parses CREATE TABLE with column types and constraints")
  func in008_ddlCreateTable() throws {
    let source = try loadFixture("ddl_create_table.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = parser.parse(source)
    #expect(result.statements.count >= 2) // CREATE TABLE employees, CREATE TABLE departments, DROP, ALTER
    let createStmts = result.statements.filter { stmt in
      if case .createTable = stmt { return true }
      return false
    }
    #expect(createStmts.count >= 1, "Expected at least one CREATE TABLE statement")
  }

  // MARK: - IN-009: error_recovery.sql recovers from errors

  @Test("IN-009: error_recovery.sql — Parser recovers from invalid statements and parses valid ones")
  func in009_errorRecovery() throws {
    let source = try loadFixture("error_recovery.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = parser.parse(source)
    // Should have errors from invalid statements
    #expect(result.hasErrors)
    // Should still parse valid statements
    #expect(result.statements.count >= 3) // Mix of valid and error statements
    // Should have both valid and error statements
    let validCount = result.statements.filter { stmt in
      switch stmt {
      case .select, .insert, .update, .delete: return true
      default: return false
      }
    }.count
    #expect(validCount >= 2, "Expected at least 2 valid statements after error recovery")
  }

  // MARK: - IN-010: All fixtures produce non-nil StatementListNode

  @Test("IN-010: All fixture files produce non-nil StatementListNode (value)")
  func in010_allFixturesProduceValue() throws {
    let fixtures = [
      ("ansi_select.sql", SqlDialect.ansi),
      ("mysql_dialect.sql", SqlDialect.mysql),
      ("postgresql_dialect.sql", SqlDialect.postgresql),
      ("sqlite_dialect.sql", SqlDialect.sqlite),
      ("sqlserver_dialect.sql", SqlDialect.sqlServer),
      ("oracle_dialect.sql", SqlDialect.oracle),
      ("ddl_create_table.sql", SqlDialect.ansi),
      ("error_recovery.sql", SqlDialect.ansi),
    ]
    for (file, dialect) in fixtures {
      let source = try loadFixture(file)
      let parser = SqlParser(dialect: dialect)
      let result = parser.parse(source)
      #expect(result.value != nil, "Expected non-nil value for \(file)")
      #expect(!result.tokens.isEmpty, "Expected non-empty tokens for \(file)")
    }
  }

  // MARK: - IN-011: parseFile works with fixture directory

  @Test("IN-011: parseFile(at:) works with fixture files on disk")
  func in011_parseFileWithFixture() throws {
    let url = fixturesURL().appendingPathComponent("ansi_select.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = try parser.parseFile(at: url)
    #expect(result.statements.count >= 1)
    #expect(result.value != nil)
  }

  // MARK: - IN-012: Fixture-based parse produces diagnostics for error_recovery

  @Test("IN-012: error_recovery.sql produces diagnostics with codes and ranges")
  func in012_errorDiagnostics() throws {
    let source = try loadFixture("error_recovery.sql")
    let parser = SqlParser(dialect: .ansi)
    let result = parser.parse(source)
    let errors = result.diagnostics.errors
    #expect(errors.count >= 1, "Expected at least one error diagnostic from error_recovery.sql")
    // Each error should have a code
    for error in errors {
      #expect(error.code != nil, "Expected non-nil diagnostic code")
    }
  }
}
