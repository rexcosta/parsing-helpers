import Testing
@testable import YamlParser
import ParserCore

@Suite("YamlLexer")
struct YamlLexerTests {

  private func tokenize(_ source: String) -> [YamlToken] {
    YamlParser().tokenize(source)
  }

  private func kinds(_ source: String) -> [YamlTokenKind] {
    tokenize(source).map(\.kind)
  }

  // MARK: - Structural Markers

  @Test("Tokenizes document start marker ---")
  func documentStart() {
    let tokens = tokenize("---\n")
    #expect(tokens.map(\.kind).contains(.documentStart))
    #expect(tokens.first { $0.kind == .documentStart }?.literal == "---")
  }

  @Test("Tokenizes document end marker ...")
  func documentEnd() {
    let tokens = tokenize("...\n")
    #expect(tokens.map(\.kind).contains(.documentEnd))
    #expect(tokens.first { $0.kind == .documentEnd }?.literal == "...")
  }

  @Test("Tokenizes mapping value indicator :")
  func mappingValue() {
    let tokens = tokenize("key: value\n")
    #expect(tokens.map(\.kind).contains(.mappingValue))
    #expect(tokens.first { $0.kind == .mappingValue }?.literal == ":")
  }

  @Test("Tokenizes sequence entry indicator -")
  func sequenceEntry() {
    let tokens = tokenize("- item\n")
    #expect(tokens.first?.kind == .sequenceEntry)
    #expect(tokens.first?.literal == "-")
  }

  @Test("L-14: a directive goes up to the blanks and the comment behind it")
  func directive() {
    let source = "# note\n%TAG !e!  tag:e,2000:#x \t# note\n%FOO: [a]\r\n---\n%b\n...\n%YAML 1.2"
    let tokens = tokenize(source)
    #expect(tokens.map(\.literal).joined() == source)
    let directives = tokens.filter { $0.kind == .directive }
    #expect(directives.map(\.literal) == ["%TAG !e!  tag:e,2000:#x", "%FOO: [a]", "%YAML 1.2"])
    #expect(directives.map(\.stringValue) == ["TAG !e!  tag:e,2000:#x", "FOO: [a]", "YAML 1.2"])
    #expect(directives.map(\.range.start.line) == [1, 2, 6])
    #expect(tokens.filter { $0.kind == .plainScalar }.map(\.literal) == ["%b"])
    #expect(tokens.filter { $0.kind == .comment }.map(\.literal) == ["# note", "# note"])
  }

  // MARK: - Flow Indicators

  @Test("Tokenizes flow mapping braces { }")
  func flowMapping() {
    let k = kinds("{a: 1}")
    #expect(k.contains(.flowMappingStart))
    #expect(k.contains(.flowMappingEnd))
  }

  @Test("Tokenizes flow sequence brackets [ ]")
  func flowSequence() {
    let k = kinds("[1, 2]")
    #expect(k.contains(.flowSequenceStart))
    #expect(k.contains(.flowSequenceEnd))
  }

  @Test("Tokenizes comma in flow context")
  func commaInFlow() {
    let k = kinds("[a, b]")
    #expect(k.contains(.comma))
  }

  // MARK: - Scalars

  @Test("Tokenizes plain scalar")
  func plainScalar() {
    let tokens = tokenize("hello\n")
    let scalars = tokens.filter { $0.kind == .plainScalar }
    #expect(scalars.count == 1)
    #expect(scalars.first?.stringValue == "hello")
  }

  @Test("Tokenizes single-quoted string with escape")
  func singleQuotedScalar() {
    let tokens = tokenize("'it''s here'\n")
    let scalars = tokens.filter { $0.kind == .singleQuotedScalar }
    #expect(scalars.count == 1)
    #expect(scalars.first?.stringValue == "it's here")
  }

  @Test("Tokenizes double-quoted string with escapes")
  func doubleQuotedScalar() {
    let tokens = tokenize("\"hello\\nworld\"\n")
    let scalars = tokens.filter { $0.kind == .doubleQuotedScalar }
    #expect(scalars.count == 1)
    #expect(scalars.first?.stringValue == "hello\nworld")
  }

  @Test("Tokenizes double-quoted string with escaped quote")
  func doubleQuotedEscapedQuote() {
    let tokens = tokenize("\"she said \\\"hi\\\"\"\n")
    let scalars = tokens.filter { $0.kind == .doubleQuotedScalar }
    #expect(scalars.count == 1)
    #expect(scalars.first?.stringValue == "she said \"hi\"")
  }

  // MARK: - Block Scalars

  @Test("Tokenizes literal block scalar |")
  func literalBlockScalar() {
    let source = "|\n  line1\n  line2\n"
    let tokens = tokenize(source)
    let blocks = tokens.filter { $0.kind == .literalBlockScalar }
    #expect(blocks.count == 1)
    #expect(blocks.first?.stringValue?.contains("line1") == true)
  }

  @Test("Tokenizes folded block scalar >")
  func foldedBlockScalar() {
    let source = ">\n  line1\n  line2\n"
    let tokens = tokenize(source)
    let blocks = tokens.filter { $0.kind == .foldedBlockScalar }
    #expect(blocks.count == 1)
    #expect(blocks.first?.stringValue?.contains("line1") == true)
  }

  // MARK: - Anchors and Aliases

  @Test("Tokenizes anchor &name")
  func anchor() {
    let tokens = tokenize("&myanchor value\n")
    let anchors = tokens.filter { $0.kind == .anchor }
    #expect(anchors.count == 1)
    #expect(anchors.first?.stringValue == "myanchor")
    #expect(anchors.first?.literal == "&myanchor")
  }

  @Test("Tokenizes alias *name")
  func alias() {
    let tokens = tokenize("*myanchor\n")
    let aliases = tokens.filter { $0.kind == .alias }
    #expect(aliases.count == 1)
    #expect(aliases.first?.stringValue == "myanchor")
    #expect(aliases.first?.literal == "*myanchor")
  }

  // MARK: - Comments

  @Test("Tokenizes comments")
  func comment() {
    let tokens = tokenize("# this is a comment\n")
    let comments = tokens.filter { $0.kind == .comment }
    #expect(comments.count == 1)
    #expect(comments.first?.literal.contains("this is a comment") == true)
  }

  // MARK: - EOF

  @Test("Last token is always EOF")
  func eofAtEnd() {
    let tokens = tokenize("hello: world\n")
    #expect(tokens.last?.kind == .eof)
    #expect(tokens.last?.isEOF == true)
  }

  // MARK: - Document Start Position

  @Test("--- recognized as document start only at column 0")
  func documentStartOnlyAtColumnZero() {
    // When --- appears after whitespace, it should NOT be documentStart
    let tokens = tokenize("key: ---\n")
    let docStarts = tokens.filter { $0.kind == .documentStart }
    #expect(docStarts.isEmpty, "--- after a colon should not be a document start marker")
  }
}
