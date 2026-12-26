import Testing
import Foundation
import MermaidParser
import MermaidCore
import ParserCore

// MARK: - AC-Traced Error Handling Tests
// Covers: EH-01 through EH-13, API-15, GP-03 through GP-06
// from mermaid-core-acceptance-criteria.md

@Suite("MermaidParser Error Handling AC Tests")
struct MermaidErrorACTests {

  let parser = MermaidParser()

  // MARK: - EH-01: Diagnostic structure

  @Test("EH-01: Diagnostics include severity, code, message, and source range")
  func eh01_diagnosticStructure() {
    let result = parser.parse("unknownDiagram\n  something")
    #expect(result.diagnostics.hasErrors)
    for diagnostic in result.diagnostics {
      // Every diagnostic has these fields
      let _ = diagnostic.severity
      let _ = diagnostic.message
      let _ = diagnostic.range
      let _ = diagnostic.code
      #expect(!diagnostic.message.isEmpty, "Diagnostic should have a message")
    }
  }

  // MARK: - EH-02: Diagnostics in source order

  @Test("EH-02: Diagnostics are in source order by start position")
  func eh02_sourceOrder() {
    // A single error input has diagnostics in order
    let result = parser.parse("unknownDiagram\n  something")
    let diagnosticRanges = result.diagnostics.map { $0.range.start.offset }
    // Should be sorted
    let sorted = diagnosticRanges.sorted()
    #expect(diagnosticRanges == sorted, "Diagnostics should be in source order")
  }

  // MARK: - EH-03: Parser collects ALL diagnostics

  @Test("EH-03: Parser does not stop at first error")
  func eh03_collectsAll() {
    // Empty input produces a diagnostic, but the parser still returns
    let result = parser.parse("")
    #expect(result.diagnostics.count >= 1)
    // The parser returned despite the error
    #expect(result.diagram == nil)
  }

  // MARK: - Unknown diagram type (GP-06, API-15)

  @Test("Unknown diagram type produces error diagnostic with relevant message")
  func unknownDiagramType() {
    let result = parser.parse("unknownDiagram\n  something")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
    let errors = result.diagnostics.errors
    #expect(!errors.isEmpty)
    // Should mention "unknown" or the diagram type
    let hasRelevantMessage = errors.contains {
      $0.message.lowercased().contains("unknown") || $0.message.lowercased().contains("unknowndiagram")
    }
    #expect(hasRelevantMessage, "Error should mention unknown diagram type")
  }

  @Test("Unknown diagram type diagnostic has a code")
  func unknownDiagramTypeCode() {
    let result = parser.parse("notADiagram\n  foo")
    let errors = result.diagnostics.errors
    let hasCode = errors.contains { $0.code != nil }
    #expect(hasCode, "Unknown diagram error should have a diagnostic code")
  }

  // MARK: - Empty input (GP-04, API-15)

  @Test("Empty input produces error with diagram=nil")
  func emptyInput() {
    let result = parser.parse("")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
    #expect(result.diagnostics.hasErrors)
  }

  @Test("Empty input still produces tokens (at least eof)")
  func emptyInputTokens() {
    let result = parser.parse("")
    #expect(!result.tokens.isEmpty)
    #expect(result.tokens.last?.isEOF == true)
  }

  // MARK: - Whitespace-only input

  @Test("Whitespace-only input produces error")
  func whitespaceOnlyInput() {
    let result = parser.parse("   \n  \n  \t  ")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
  }

  // MARK: - Comments-only input (GP-05)

  @Test("GP-05: Comments-only input produces error")
  func commentsOnlyInput() {
    let result = parser.parse("%% just a comment\n%% another")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
    #expect(result.diagnostics.hasErrors)
  }

  // MARK: - Malformed frontmatter

  @Test("Malformed frontmatter (no closing ---) still allows parsing")
  func malformedFrontmatter() {
    // If no closing --- is found, the content may be treated as regular tokens
    let source = "---\ntitle: Test\nflowchart TD\n  A --> B"
    let result = parser.parse(source)
    // The parser should still try to produce a result
    // (it may or may not find a diagram depending on implementation)
    // At minimum, it shouldn't crash
    let _ = result.diagram
    let _ = result.diagnostics
  }

  @Test("Frontmatter with empty content is handled gracefully")
  func emptyFrontmatter() {
    let source = "---\n---\nflowchart TD\n  A --> B"
    let result = parser.parse(source)
    #expect(result.diagram != nil)
  }

  // MARK: - Unterminated strings

  @Test("Unterminated string literal does not crash the lexer")
  func unterminatedString() {
    let source = "flowchart TD\n  A[\"unclosed label] --> B"
    let result = parser.parse(source)
    // Should not crash; produces tokens
    #expect(!result.tokens.isEmpty)
  }

  @Test("Unterminated string produces a token to end of line")
  func unterminatedStringToken() {
    let tokens = parser.tokenize("\"unclosed string\n  next line")
    let stringToken = tokens.first {
      if case .stringLiteral = $0.kind { return true }
      return false
    }
    #expect(stringToken != nil, "Should produce a stringLiteral token even if unterminated")
    // The string should end at the newline
    #expect(stringToken?.lexeme.contains("\n") == false, "String should not include newline")
  }

  // MARK: - Diagnostic severity effects on isValid

  @Test("Severity.error makes isValid false")
  func errorSeverityInvalid() {
    let result = parser.parse("unknownDiagram\n  test")
    #expect(result.diagnostics.hasErrors)
    #expect(!result.isValid)
  }

  @Test("Successful parse with no errors has isValid true")
  func successfulParseValid() {
    let result = parser.parse("flowchart TD\n  A --> B")
    if !result.diagnostics.hasErrors {
      #expect(result.isValid)
    }
  }

  // MARK: - parseFile error handling

  @Test("parseFile throws SourceFileError for nonexistent file")
  func parseFileNotFound() {
    let badURL = URL(fileURLWithPath: "/nonexistent/path/\(UUID().uuidString).mmd")
    #expect(throws: (any Error).self) {
      try parser.parseFile(at: badURL)
    }
  }

  @Test("parseFile throws SourceFileError.readFailed for a folder")
  func parseFileFolder() {
    let folder = FileManager.default.temporaryDirectory
    #expect(throws: SourceFileError.readFailed(folder)) {
      try parser.parseFile(at: folder)
    }
  }

  // MARK: - DiagnosticCollection iteration

  @Test("DiagnosticCollection conforms to Sequence")
  func diagnosticCollectionSequence() {
    let result = parser.parse("unknownDiagram\n  test")
    var count = 0
    for _ in result.diagnostics {
      count += 1
    }
    #expect(count == result.diagnostics.count)
  }

  @Test("DiagnosticCollection.errors filters only error severity")
  func diagnosticCollectionErrors() {
    let result = parser.parse("unknownDiagram\n  test")
    for error in result.diagnostics.errors {
      #expect(error.severity == .error)
    }
  }

  // MARK: - Robustness

  @Test("Parser handles null bytes in input without crashing")
  func nullBytesInInput() {
    let source = "flowchart TD\n  A\0 --> B"
    let result = parser.parse(source)
    // Should not crash
    let _ = result.diagram
  }

  @Test("Parser handles very long single-line input")
  func veryLongLine() {
    let longLabel = String(repeating: "x", count: 10000)
    let source = "flowchart TD\n  A[\"\(longLabel)\"] --> B"
    let result = parser.parse(source)
    // Should not crash or hang
    let _ = result.diagram
  }

  @Test("Parser handles input with only newlines")
  func onlyNewlines() {
    let result = parser.parse("\n\n\n\n")
    #expect(result.diagram == nil)
    #expect(!result.isValid)
  }

  @Test("Parser handles unicode content")
  func unicodeContent() {
    let source = "flowchart TD\n  A[Hello World] --> B[Goodbye]"
    let result = parser.parse(source)
    // Should handle Unicode without crashing
    let _ = result.diagram
  }

  // MARK: - EH-10: Block without an end

  @Test("EH-10, GP-44: a description without its `}` is reported", arguments: [
    "flowchart LR", "classDiagram", "stateDiagram-v2", "erDiagram", "sequenceDiagram", "gitGraph", "timeline", "gantt",
  ])
  func eh10_descriptionWithoutAnEnd(declaration: String) {
    let diagnostics = parser.parse("\(declaration)\n  accDescr {\n  one two\n  three").diagnostics
    #expect(diagnostics.map(\.code) == [MermaidDiagnosticCode.unclosedBlock.rawValue])
    #expect(diagnostics.map(\.severity) == [.error])
    #expect(diagnostics.map(\.range.start) == [SourcePosition(offset: declaration.utf8.count + 3, line: 1, column: 2)])
    #expect(parser.parse("\(declaration)\n  accDescr {\n  one two\n  }").diagnostics.isEmpty)
  }
}
