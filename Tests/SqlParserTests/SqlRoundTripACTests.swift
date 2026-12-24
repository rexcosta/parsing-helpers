// SqlRoundTripACTests.swift
// AC 8.1 — Lossless round-trip source reconstruction from CST tokens

import Foundation
import Testing

@testable import ParserCore
@testable import SqlParser

@Suite("Round-Trip AC Tests (AC 8.1)")
struct SqlRoundTripACTests {

  private let parser = SqlParser()

  /// Reconstruct source from tokens using fullText (leadingTrivia + text + trailingTrivia).
  private func reconstructSource(from tokens: [SqlToken]) -> String {
    tokens.map { $0.fullText }.joined()
  }

  // MARK: - AC 8.1-01: Simple SELECT round-trip

  @Test("AC 8.1-01: Simple SELECT round-trips — token concatenation reproduces original source")
  func ac8_1_01_simpleSelectRoundTrip() {
    let source = "SELECT 1"
    let result = parser.parse(source)
    let reconstructed = reconstructSource(from: result.tokens)
    #expect(reconstructed == source)
  }

  // MARK: - AC 8.1-02: Multi-statement round-trip

  @Test("AC 8.1-02: Multi-statement SQL round-trips with semicolons and whitespace preserved")
  func ac8_1_02_multiStatementRoundTrip() {
    let source = "SELECT 1;\nSELECT 2;"
    let result = parser.parse(source)
    let reconstructed = reconstructSource(from: result.tokens)
    #expect(reconstructed == source)
  }

  // MARK: - AC 8.1-03: Comments and whitespace round-trip

  @Test("AC 8.1-03: Comments and whitespace are preserved in round-trip reconstruction")
  func ac8_1_03_commentsAndWhitespaceRoundTrip() {
    let source = "-- header comment\nSELECT /* inline */ 1"
    let result = parser.parse(source)
    let reconstructed = reconstructSource(from: result.tokens)
    #expect(reconstructed == source)
  }

  // MARK: - AC 8.1-04: Complex SELECT with JOINs round-trip

  @Test("AC 8.1-04: Complex SELECT with JOINs, WHERE, ORDER BY round-trips exactly")
  func ac8_1_04_complexSelectRoundTrip() {
    let source = "SELECT a, b FROM t1 INNER JOIN t2 ON t1.id = t2.id WHERE a > 1 ORDER BY b"
    let result = parser.parse(source)
    let reconstructed = reconstructSource(from: result.tokens)
    #expect(reconstructed == source)
  }

  // MARK: - AC 8.1-05: Fixture file round-trip

  @Test("AC 8.1-05: Fixture file (ddl_create_table.sql) round-trips — reconstructed source matches original")
  func ac8_1_05_fixtureRoundTrip() throws {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .appendingPathComponent("Fixtures")
      .appendingPathComponent("ddl_create_table.sql")
    let source = try String(contentsOf: url, encoding: .utf8)
    let result = parser.parse(source)
    let reconstructed = reconstructSource(from: result.tokens)
    #expect(reconstructed == source, "Round-trip failed: reconstructed source does not match original")
  }
}
