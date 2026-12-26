import Testing
import ParserCore
import YamlParser

/// Texts behind `|` and `>`.
@Suite("YAML block texts")
struct YamlBlockTextTests {
  private func value(_ source: String, sourceLocation: SourceLocation = #_sourceLocation) -> YamlValue? {
    let result = YamlParser().parse(source)
    #expect(result.diagnostics.all == [], sourceLocation: sourceLocation)
    #expect(result.value?.count == 1, sourceLocation: sourceLocation)
    return result.value?.first?.value
  }
  /// The texts of a list or a mapping, or the one text.
  private func texts(_ source: String, sourceLocation: SourceLocation = #_sourceLocation) -> [String?] {
    func text(_ value: YamlValue) -> String? { if case .scalar(let text, _) = value { text } else { nil } }
    switch value(source, sourceLocation: sourceLocation) {
    case .sequence(let items)?: return items.map(text)
    case .mapping(let pairs)?: return pairs.map { text($0.value) }
    case let value?: return [text(value)]
    case nil: return []
    }
  }

  // MARK: - The end

  @Test("L-36: without a sign one line break stays at the end, with - none, with + all")
  func lineBreaksAtTheEnd() {
    #expect(texts("a: |\n  x\nb: |-\n  x\nc: |+\n  x\nd: >\n  x\ne: >-\n  x\nf: >+\n  x\n") == ["x\n", "x", "x\n", "x\n", "x", "x\n"])
    #expect(texts("a: |\n  x\n\n \nb: |-\n  x\n\n \nc: |+\n  x\n\n \nd: >+\n  x\n\n \n") == ["x\n", "x", "x\n\n\n", "x\n\n\n"])
    #expect(texts("- |\n\n- |-\n\n- |+\n\n- |+\n") == ["", "", "\n", ""])
  }

  @Test("L-36: a text at the end of the file has the line breaks that are there")
  func endOfTheFile() {
    #expect(texts("- |\n x\n- |+\n x") == ["x\n", "x"])
    #expect(texts("|\n x\n   ") == ["x\n  "])
    #expect(texts("|+\n x\n ") == ["x\n"])
    #expect(texts("a: |") == [""])
    #expect(texts("a: >- # note") == [""])
  }

  @Test("L-34: a text ends before a line that is indented less than its first one")
  func whereATextEnds() {
    #expect(value("a:\n  b: |\n  c: 1") == .mapping([("a", .mapping([("b", .scalar("", .literal)), ("c", .scalar("1", .plain))]))]))
    #expect(value("a:\n  b: |\n   x\n  c: 1") == .mapping([("a", .mapping([("b", .scalar("x\n", .literal)), ("c", .scalar("1", .plain))]))]))
    #expect(texts("a: >\n    x\n    y\n# note\n    # note\nb: |\n  x\n") == ["x y\n", "x\n"])
    #expect(value("- - |\n   x\n  - >-\n   y\n- |\n x\n") == .sequence([
      .sequence([.scalar("x\n", .literal), .scalar("y", .folded)]), .scalar("x\n", .literal),
    ]))
    #expect(texts("a:\n- |\n x\nb: |\n x\n") == [nil, "x\n"])
    #expect(YamlParser().parse("|\nx\n--- >\ny\nz\n...\n").value?.map(\.value) == [.scalar("x\n", .literal), .scalar("y z\n", .folded)])
  }

  @Test("L-13: also in a block text, the tokens are the whole source")
  func literals() {
    for source in ["- a: |\n    x\n  b: 1\n", "- >+ # note\n  x\n\n \n - y\n", "| : a\n|x: 1", "a: |2 x\n  y"] {
      #expect(YamlParser().tokenize(source).map(\.literal).joined() == source)
    }
    #expect(YamlParser().tokenize("| : a").compactMap(\.stringValue) == ["|", "a"]) // not a block text
  }

  // MARK: - The lines

  @Test("L-32: > joins lines, but not those that begin with a blank")
  func foldedLines() {
    #expect(texts(">\n a\n b\n\n c\n\n\n d\n") == ["a b\nc\n\nd\n"])
    #expect(texts(">\n a\n  b\n  c\n d\n") == ["a\n b\n c\nd\n"])
    #expect(texts(">\n a\n\n  b\n\n c\n") == ["a\n\n b\n\nc\n"])
    #expect(texts(">\n a\n \tb\n c \n d\n") == ["a\n\tb\nc  d\n"])
    #expect(texts(">\n\n\n a\n b\n") == ["\n\na b\n"])
  }

  @Test("L-31, L-35: | keeps line breaks, empty lines and blanks")
  func literalLines() {
    #expect(texts("|\n\n a \n   b\n\n   \n c\n") == ["\na \n  b\n\n  \nc\n"])
    #expect(texts("a: |\r\n  é: \"x\" # y\r\n\r\n  \\n 'z'\r\n") == ["é: \"x\" # y\n\n\\n 'z'\n"])
  }

  @Test("L-33: a number says how far the text is indented, more than its mapping or list")
  func indentation() {
    #expect(texts("a: |2\n    x\n   y\nb: |2-\n   x\nc: >-1\n  x\n  y\n") == ["  x\n y\n", " x", " x\n y"])
    #expect(value("a:\n  - |1\n    x\n") == .mapping([("a", .sequence([.scalar(" x\n", .literal)]))]))
    #expect(value("- a: |1\n    x\n") == .sequence([.mapping([("a", .scalar(" x\n", .literal))])]))
    #expect(texts("|1\n  x\n") == [" x\n"])
    #expect(texts("|2\n\n   x\n") == ["\n x\n"])
  }

  // MARK: - The specification

  @Test("Examples 8.1 to 8.12 of the specification, without 8.3")
  func examples() {
    #expect(texts("- | # Empty header\n literal\n- >1 # Indentation indicator\n  folded\n- |+ # Chomping indicator\n keep\n\n- >1- # Both indicators\n  strip\n")
      == ["literal\n", " folded\n", "keep\n\n", " strip"])
    #expect(texts("- |\n detected\n- >\n \n  \n  # detected\n- |1\n  explicit\n- >\n \t\n detected\n") == ["detected\n", "\n\n# detected\n", " explicit\n", "\t\ndetected\n"])
    #expect(texts("strip: |-\n  text\nclip: |\n  text\nkeep: |+\n  text\n") == ["text", "text\n", "text\n"])
    #expect(texts(" # Strip\n  # Comments:\nstrip: |-\n  # text\n  \n # Clip\n  # comments:\n\nclip: |\n  # text\n \n # Keep\n  # comments:\n\nkeep: |+\n  # text\n\n # Trail\n  # comments.\n")
      == ["# text", "# text\n", "# text\n\n"])
    #expect(texts("strip: >-\n\nclip: >\n\nkeep: |+\n\n") == ["", "", "\n"])
    #expect(texts("|\n literal\n \ttext\n\n\n") == ["literal\n\ttext\n"])
    #expect(texts("|\n \n  \n  literal\n   \n  \n  text\n\n # Comment\n") == ["\n\nliteral\n \n\ntext\n"])
    #expect(texts(">\n folded\n text\n\n\n") == ["folded text\n"])
    #expect(texts(">\n\n folded\n line\n\n next\n line\n   * bullet\n\n   * list\n   * lines\n\n last\n line\n\n# Comment\n")
      == ["\nfolded line\nnext line\n  * bullet\n\n  * list\n  * lines\n\nlast line\n"])
  }

  // MARK: - The token

  @Test("L-30: the token has all lines of the text, and the next one begins behind them")
  func token() {
    let source = "a: |-  # note\n  x\n\n  y\n \nb: >\n  z"
    let tokens = YamlParser().tokenize(source)
    #expect(tokens.map(\.literal) == ["a", ":", " ", "|-  # note\n  x\n\n  y\n \n", "b", ":", " ", ">\n  z", ""])
    #expect(tokens.map(\.literal).joined() == source)
    #expect(tokens[4].range.start == SourcePosition(offset: 25, line: 5, column: 0))
    #expect(YamlParser().tokenize("- a: |\n    x\n  b: y").map(\.literal) == ["-", " ", "a", ":", " ", "|\n    x\n", "  ", "b", ":", " ", "y", ""])
  }

  // MARK: - Mistakes

  @Test("PR-09: what cannot begin a text is read as it stands, with an error", arguments: [
    "|x", "|0", "|10", "|--", "|1-1", ">=1.2", "> x", "|- x", "@x", "`x`", ",x", "%x", "* x", "& x", "*", "&", "&#x",
  ])
  func reservedCharacters(text: String) {
    let result = YamlParser().parse("- a\n- \(text)\n  y\n- b")
    #expect(result.value?.map(\.value) == [.sequence([.scalar("a", .plain), .scalar("\(text) y", .plain), .scalar("b", .plain)])])
    #expect(result.diagnostics.map(\.code) == [YamlDiagnosticCode.unexpectedCharacter.rawValue])
    #expect(result.diagnostics.map(\.severity) == [.error])
    #expect(result.diagnostics.all.first?.range == SourceRange(start: SourcePosition(offset: 6, line: 1, column: 2), end: SourcePosition(offset: 7, line: 1, column: 3)))
  }

  @Test("PR-09: there are no block texts and no lists with - in brackets")
  func inBrackets() {
    let result = YamlParser().parse("[|, >\n  x, |-\n, - y, -, -1, &]")
    #expect(result.value?.map(\.value) == [.sequence(["|", "> x", "|-", "- y", "-", "-1", "&"].map { .scalar($0, .plain) })])
    #expect(result.diagnostics.map(\.code) == Array(repeating: YamlDiagnosticCode.unexpectedCharacter.rawValue, count: 5))
  }

  @Test("PR-09: signs that may begin a text if something stands right behind them, and % at the beginning of a line inside of a document")
  func allowedSigns() {
    #expect(texts("- -[x]\n- -,\n- -x\n- :x\n- ?x\n- x|\n- x, y\n- [-x, -1]") == ["-[x]", "-,", "-x", ":x", "?x", "x|", "x, y", nil])
    #expect(value("---\n%x") == .scalar("%x", .plain))
  }

  @Test("Example 8.3 of the specification: an empty line that is too long, a line that is indented less, and one less than the number says")
  func wrongIndentation() {
    let result = YamlParser().parse("- |\n  \n text\n- >\n  text\n text\n- |2\n text\n")
    #expect(result.value?.map(\.value) == [.sequence([.scalar("\ntext\n", .literal), .scalar("text\n", .folded), .scalar("", .literal)])])
    #expect(result.diagnostics.map(\.code) == Array(repeating: YamlDiagnosticCode.invalidIndentation.rawValue, count: 3))
    #expect(result.diagnostics.map(\.range.start.line) == [1, 5, 7])
  }

  @Test("LR-03: an empty line before a text may not be longer than the indentation of the text")
  func longEmptyLine() {
    let result = YamlParser().parse("a: |\n \n    \n   \n  x\n    y\nb: 1")
    #expect(result.value?.map(\.value) == [.mapping([("a", .scalar("\n\n\nx\n  y\n", .literal)), ("b", .scalar("1", .plain))])])
    #expect(result.diagnostics.map(\.code) == [YamlDiagnosticCode.invalidIndentation.rawValue])
    #expect(result.diagnostics.map(\.severity) == [.error])
    #expect(result.diagnostics.all.first?.range == SourceRange(start: SourcePosition(offset: 7, line: 2, column: 0), end: SourcePosition(offset: 11, line: 2, column: 4)))
  }
}
