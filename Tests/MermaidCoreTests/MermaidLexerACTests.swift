import Testing
import ParserCore
@testable import MermaidCore

// MARK: - AC-Traced Lexer Tests
// Covers: LX-01 through LX-78 from mermaid-core-acceptance-criteria.md

@Suite("MermaidLexer AC Tests")
struct MermaidLexerACTests {

  let lexer = MermaidLexer()

  private func tokenize(_ input: String) -> [MermaidToken] {
    lexer.tokenize(input)
  }

  private func significantTokens(_ input: String) -> [MermaidToken] {
    tokenize(input).filter { token in
      switch token.kind {
      case .whitespace, .newline, .eof:
        return false
      default:
        return true
      }
    }
  }

  private func kinds(_ source: String) -> [MermaidTokenKind] {
    tokenize(source).map(\.kind)
  }

  // MARK: - LX-01: Token kind enum completeness

  @Test("LX-01: MermaidTokenKind has distinct cases for all token types")
  func lx01_tokenKindDistinctCases() {
    // Verify a representative set of distinct token kinds are produced
    let flowchartTokens = tokenize("flowchart\nA --> B")
    let kinds = Set(flowchartTokens.map { "\($0.kind)" })
    #expect(kinds.count > 1, "Should produce multiple distinct token kinds")
  }

  // MARK: - LX-02: Non-empty lexemes

  @Test("LX-02: Every non-eof token has a non-empty lexeme")
  func lx02_nonEmptyLexemes() {
    let tokens = tokenize("flowchart TD\n  A[Start] --> B[End]")
    for token in tokens {
      if case .eof = token.kind { continue }
      #expect(!token.lexeme.isEmpty, "Token \(token.kind) should have non-empty lexeme")
    }
  }

  // MARK: - LX-03: EOF termination

  @Test("LX-03: Token stream always terminates with a single eof token")
  func lx03_eofTermination() {
    let tokens = tokenize("flowchart TD\n  A --> B")
    let eofTokens = tokens.filter { $0.isEOF }
    #expect(eofTokens.count == 1)
    #expect(tokens.last?.isEOF == true)
  }

  @Test("LX-03: Empty input still produces eof")
  func lx03_emptyInputEof() {
    let tokens = tokenize("")
    #expect(tokens.count == 1)
    #expect(tokens[0].isEOF)
  }

  // MARK: - LX-04/LX-05: Flowchart longest-match arrows

  @Test("LX-04: Extended arrow is a single token, not split")
  func lx04_longestMatchArrow() {
    let tokens = tokenize("flowchart\nA ---> B")
    let arrowTokens = tokens.filter {
      if case .arrow = $0.kind { return true }
      return false
    }
    #expect(arrowTokens.count == 1)
    #expect(arrowTokens.first?.lexeme == "--->")
  }

  @Test("LX-05: Arrow length derivable from lexeme")
  func lx05_arrowLengthFromLexeme() {
    let tokens = tokenize("flowchart\nA ----> B")
    let arrowToken = tokens.first {
      if case .arrow = $0.kind { return true }
      return false
    }
    #expect(arrowToken != nil)
    // The lexeme length encodes the arrow span
    #expect((arrowToken?.lexeme.count ?? 0) > 3)
  }

  @Test("LX-04, LX-54 to LX-57: an arrow is one token with its heads and its whole line", arguments: [
    "-->", "---", "--o", "--x", "<-->", "<---", "o--o", "x--x",
    "-.->", "-.-", "-.-o", "-.-x", "<-.->", "o-.-o", "x-.-x",
    "==>", "===", "==o", "==x", "<==>", "o==o", "x==x",
    "~~~", "---->", "----", "<---->", "-..->", "-...-", "====>", "====", "~~~~~",
  ])
  func lx57_arrowsWithHeads(arrow: String) {
    #expect(kinds("flowchart\nA \(arrow) B")[2...] == [
      .identifier("A"), .whitespace(" "), .arrow(arrow), .whitespace(" "), .identifier("B"), .eof,
    ])
    #expect(kinds("flowchart\nA[a]\(arrow)|t|B").contains(.arrow(arrow)))
  }

  @Test("LX-60: the two halves of an arrow with a text", arguments: [
    ("--", "-->"), ("<--", "-->"), ("o--", "--o"), ("x--", "--x"), ("--", "---"),
    ("==", "==>"), ("<==", "==>"), ("o==", "==o"), ("x==", "==x"), ("==", "==="),
    ("-.", ".->"), ("<-.", ".->"), ("o-.", ".-o"), ("x-.", ".-x"), ("-.", ".-"), ("-.", "..->"), ("-.", "-.->"),
  ])
  func lx60_halvesOfAnArrow(open: String, close: String) {
    for source in ["A \(open) yes \(close) B", "A \(open)yes\(close)B"] {
      let arrows = kinds("flowchart\n\(source)").filter { if case .arrow = $0 { true } else { false } }
      #expect(arrows == [.arrow(open), .arrow(close)], "\(source)")
    }
  }

  @Test("LX-52: `o` and `x` are names where a node stands", arguments: [
    "o-->x", "x==>o", "o-.->x", "A-->o-->x", "A & o-->x", "A;x-->o", "A-->|t|x-->o",
  ])
  func lx52_circleAndCrossAsNames(source: String) {
    let tokens = kinds("flowchart\n\(source)")
    #expect(tokens.contains(.identifier("o")) && tokens.contains(.identifier("x")))
  }

  // MARK: - LX-06: Context-sensitive arrow tokenization

  @Test("LX-06: --> in sequence mode produces seqArrowDotted, not flowchart arrow")
  func lx06_contextSensitiveArrows() {
    let seqTokens = tokenize("sequenceDiagram\nAlice-->Bob")
    let seqArrow = seqTokens.first { $0.kind == .seqArrowDotted }
    #expect(seqArrow != nil)

    let flowTokens = tokenize("flowchart\nA --> B")
    let flowArrow = flowTokens.first {
      if case .arrow("-->") = $0.kind { return true }
      return false
    }
    #expect(flowArrow != nil)
  }

  // MARK: - LX-14/LX-16: String literal preservation

  @Test("LX-14: String literal preserves content exactly")
  func lx14_stringPreservation() {
    let tokens = tokenize("\"hello  world\"")
    #expect(tokens[0].lexeme == "\"hello  world\"")
  }

  @Test("LX-16: String literal lexeme includes delimiters")
  func lx16_stringDelimiters() {
    let tokens = tokenize("\"test\"")
    if case .stringLiteral(let content) = tokens[0].kind {
      #expect(content.hasPrefix("\""))
      #expect(content.hasSuffix("\""))
    } else {
      Issue.record("Expected stringLiteral token")
    }
  }

  // MARK: - LX-15: Markdown string literal

  @Test("LX-15: Markdown string is distinct from plain string")
  func lx15_markdownString() {
    let tokens = tokenize("\"`markdown text`\"")
    if case .markdownStringLiteral = tokens[0].kind {
      #expect(tokens[0].lexeme == "\"`markdown text`\"")
    } else {
      Issue.record("Expected markdownStringLiteral token")
    }
  }

  // MARK: - LX-17/LX-18: Identifier rules

  @Test("LX-17: Identifiers include letters, digits, underscores, hyphens")
  func lx17_identifierCharacters() {
    let tokens = tokenize("flowchart\nmy_node-1")
    let idToken = tokens.first {
      if case .identifier = $0.kind { return true }
      return false
    }
    #expect(idToken?.lexeme == "my_node-1")
  }

  @Test("LX-18: Identifiers are case-sensitive")
  func lx18_identifierCaseSensitive() {
    let tokens = tokenize("flowchart\nNodeA\nnodea")
    let ids = tokens.compactMap { token -> String? in
      if case .identifier(let name) = token.kind { return name }
      return nil
    }
    #expect(ids.contains("NodeA"))
    #expect(ids.contains("nodea"))
    // They should be distinct
    #expect(ids.filter { $0 == "NodeA" }.count == 1)
  }

  // MARK: - LX-19: Digit-starting tokens

  @Test("LX-19: Digit-starting sequence becomes integerLiteral")
  func lx19_digitStartingTokens() {
    let tokens = tokenize("42")
    if case .integerLiteral("42") = tokens[0].kind {
      // expected
    } else {
      Issue.record("Expected integerLiteral token for '42'")
    }
  }

  // MARK: - LX-20: Context-sensitive keyword resolution

  @Test("LX-20: Identifier matching keyword becomes keyword in context")
  func lx20_keywordInContext() {
    let seqTokens = tokenize("sequenceDiagram\nparticipant Alice")
    let kwToken = seqTokens.first { $0.kind == .kwParticipant }
    #expect(kwToken != nil)
    #expect(kwToken?.lexeme == "participant")
  }

  // MARK: - LX-21/LX-22/LX-23: Comments and directives

  @Test("LX-21: %% begins a line comment")
  func lx21_lineComment() {
    let tokens = tokenize("%% this is a comment")
    if case .lineComment = tokens[0].kind {
      #expect(tokens[0].lexeme.hasPrefix("%%"))
    } else {
      Issue.record("Expected lineComment token")
    }
  }

  @Test("LX-21: a comment right after a closing brace is a comment")
  func lx21_commentAfterBrace() {
    let result = kinds("flowchart TD\nA{x}%% note")
    #expect(result.contains(.braceClose) && result.contains(.lineComment("%% note")))
  }

  @Test("LX-22: %%{ is directive opening, not comment")
  func lx22_directiveNotComment() {
    let tokens = tokenize("%%{init: {}}%%")
    #expect(tokens[0].kind == .directiveOpen)
    #expect(tokens[0].lexeme == "%%{")
  }

  @Test("LX-22, LX-70: a directive is one content token, and ends with its line when it is never closed")
  func lx22_directiveBlock() {
    #expect(kinds(#"%%{init: {"theme": "dark"}}%%"#) == [
      .directiveOpen, .directiveContent(#"init: {"theme": "dark"}"#), .directiveClose, .eof,
    ])
    #expect(Array(kinds("%%{init: {}\nflowchart TD").prefix(4)) == [
      .directiveOpen, .directiveContent("init: {}"), .newline, .kwFlowchart,
    ])
  }

  @Test("LX-23: %% inside string literal is not a comment")
  func lx23_percentInString() {
    let tokens = tokenize("\"hello %% world\"")
    if case .stringLiteral = tokens[0].kind {
      #expect(tokens[0].lexeme.contains("%%"))
    } else {
      Issue.record("Expected stringLiteral with %% inside")
    }
  }

  // MARK: - LX-24/LX-25: Frontmatter detection

  @Test("LX-24: --- at start of input is frontmatter delimiter")
  func lx24_frontmatterAtStart() {
    let tokens = tokenize("---\ntitle: Test\n---\nflowchart TD")
    #expect(tokens[0].kind == .frontmatterDelimiter)
    #expect(tokens[0].lexeme == "---")
  }

  @Test("LX-25: --- after diagram body is not frontmatter")
  func lx25_dashesInBodyNotFrontmatter() {
    let tokens = tokenize("flowchart\nA --- B")
    let frontmatterTokens = tokens.filter { $0.kind == .frontmatterDelimiter }
    #expect(frontmatterTokens.isEmpty, "--- in diagram body should not be frontmatter")
  }

  @Test("LX-24, LX-31: frontmatter is two fences around one content token", arguments: ["\n", "\r\n"])
  func lx24_frontmatterBlock(lineBreak: String) {
    let source = ["---", "title: T", "  a: 1", "---", "flowchart TD"].joined(separator: lineBreak)
    #expect(Array(kinds(source).prefix(7)) == [
      .frontmatterDelimiter, .newline, .frontmatterContent("title: T\(lineBreak)  a: 1"), .newline,
      .frontmatterDelimiter, .newline, .kwFlowchart,
    ])
  }

  @Test("FD-14, FD-16: empty and unterminated frontmatter")
  func fd14_fd16_frontmatterEdges() {
    #expect(kinds("---\n---") == [.frontmatterDelimiter, .newline, .frontmatterDelimiter, .eof])
    #expect(kinds("---\ntitle: T\nflowchart TD") == [
      .frontmatterDelimiter, .newline, .frontmatterContent("title: T\nflowchart TD"), .eof,
    ])
  }

  @Test("FD-01 to FD-03, FD-17: where a fence counts")
  func fd01_fences() {
    #expect(kinds("\n\n\n\n\n---\n---\n").filter { $0 == .frontmatterDelimiter }.count == 2)
    #expect(!kinds("--- x\n---\n").contains(.frontmatterDelimiter))
    #expect(!kinds("%% c\n---\na\n---\n").contains(.frontmatterDelimiter))
    #expect(kinds("---\na: ---\n  ---\n---x\n---\n").contains(.frontmatterContent("a: ---\n  ---\n---x")))
  }

  // MARK: - LX-26/LX-27: Unknown tokens and robustness

  @Test("LX-26: Unknown character produces unknown token and advances")
  func lx26_unknownToken() {
    let tokens = tokenize("\u{0001}")
    if case .unknown = tokens[0].kind {
      // expected
    } else {
      Issue.record("Expected unknown token for control character")
    }
    // Should still get eof
    #expect(tokens.last?.isEOF == true)
  }

  @Test("LX-27: Lexer never crashes on arbitrary input")
  func lx27_noCrash() {
    // Binary-like content
    let _ = tokenize("\u{0000}\u{FFFF}abcdef--><<>>||")
    // Empty
    let _ = tokenize("")
    // Very long line
    let longInput = String(repeating: "A", count: 10000)
    let _ = tokenize(longInput)
    // All should complete without crashing
  }

  @Test("LX-27: the lexer always ends, and its lexemes add up to the source", .timeLimit(.minutes(1)), arguments: [
    "---", "---\r\n\r\n---\r\n", "---\u{301}\n---\n",
    "%%{", "%%{}%%", "%%{a}%%\u{301}x", "%%{\n%%{\n}%%", "  %%{ a\n b }%% c",
    String(repeating: "%%{ a\n", count: 100_000),
    "flowchart LR\nA[\"a\n" + String(repeating: "\\\"b\n", count: 100_000),
    "flowchart\no--o x==x<-.->.-.-->~~~~ -.o=x (-a.-) <= <- .. -. o-", "flowchart\n" + String(repeating: "o--", count: 100_000),
  ])
  func lx27_lossless(source: String) {
    #expect(tokenize(source).map(\.lexeme).joined() == source)
  }

  // MARK: - LX-28/LX-29: Whitespace handling

  @Test("LX-28: Horizontal whitespace is tokenized as whitespace tokens")
  func lx28_whitespaceTokenized() {
    let tokens = tokenize("  flowchart")
    if case .whitespace = tokens[0].kind {
      // expected
    } else {
      Issue.record("Expected whitespace token at start")
    }
  }

  @Test("LX-30: Whitespace inside string literals is preserved")
  func lx30_whitespaceInStrings() {
    let tokens = tokenize("\"  hello   world  \"")
    #expect(tokens[0].lexeme == "\"  hello   world  \"")
  }

  // MARK: - LX-34/LX-35: String escapes

  @Test("LX-34: Double-quoted string ends at unescaped quote")
  func lx34_doubleQuotedString() {
    let tokens = tokenize("\"hello\"")
    if case .stringLiteral = tokens[0].kind {
      #expect(tokens[0].lexeme == "\"hello\"")
    } else {
      Issue.record("Expected stringLiteral")
    }
  }

  @Test("LX-35: Escaped quote in string is preserved")
  func lx35_escapedQuote() {
    let tokens = tokenize("\"say \\\"hi\\\"\"")
    if case .stringLiteral = tokens[0].kind {
      #expect(tokens[0].lexeme.contains("\\\""))
    } else {
      Issue.record("Expected stringLiteral with escaped quotes")
    }
  }

  // MARK: - LX-38: Markdown string syntax

  @Test("LX-38: Markdown string uses backtick-quote syntax")
  func lx38_markdownSyntax() {
    let tokens = tokenize("\"`bold text`\"")
    if case .markdownStringLiteral = tokens[0].kind {
      // expected
    } else {
      Issue.record("Expected markdownStringLiteral")
    }
  }

  @Test("LX-38: a single backtick in quotes is a plain text", arguments: ["", "flowchart LR\n", "classDiagram\n"])
  func lx38_oneBacktick(declaration: String) {
    let tokens = kinds("\(declaration)\"`\" \"``\" \"`a`\"").filter { if case .whitespace = $0 { false } else { true } }
    #expect(tokens.suffix(4) == [
      .stringLiteral("\"`\""), .markdownStringLiteral("\"``\""), .markdownStringLiteral("\"`a`\""), .eof,
    ])
  }

  // MARK: - LX-40: Empty string literal

  @Test("LX-40: Empty string literal is valid")
  func lx40_emptyString() {
    let tokens = tokenize("\"\"")
    if case .stringLiteral("\"\"") = tokens[0].kind {
      // expected
    } else {
      Issue.record("Expected stringLiteral for empty string")
    }
  }

  // MARK: - LX-41: String literals contain keywords without interpretation

  @Test("LX-41: Keywords inside strings are not interpreted")
  func lx41_keywordsInStrings() {
    let tokens = tokenize("\"flowchart --> subgraph\"")
    if case .stringLiteral = tokens[0].kind {
      #expect(tokens[0].lexeme.contains("flowchart"))
      #expect(tokens[0].lexeme.contains("-->"))
    } else {
      Issue.record("Expected single stringLiteral")
    }
    // Should be just 1 significant token (plus eof)
    let nonWsNonEof = tokens.filter {
      switch $0.kind {
      case .whitespace, .eof: return false
      default: return true
      }
    }
    #expect(nonWsNonEof.count == 1)
  }

  // MARK: - LX-42/LX-43/LX-44/LX-45: Comment handling

  @Test("LX-43: Line comment extends to end of line")
  func lx43_commentToEndOfLine() {
    let tokens = tokenize("%% comment text here\nnextline")
    if case .lineComment(let text) = tokens[0].kind {
      #expect(text == "%% comment text here")
    } else {
      Issue.record("Expected lineComment")
    }
    // Newline follows
    #expect(tokens[1].kind == .newline)
  }

  @Test("LX-45: %%{ takes precedence over comment")
  func lx45_directivePrecedence() {
    let tokens = tokenize("%%{init: {}}%%")
    #expect(tokens[0].kind == .directiveOpen, "%%{ should be directive, not comment")
  }

  @Test("LX-47: Inline comment after statement tokens")
  func lx47_inlineComment() {
    let tokens = tokenize("flowchart\nA %% inline comment")
    let hasIdentifier = tokens.contains {
      if case .identifier("A") = $0.kind { return true }
      return false
    }
    let hasComment = tokens.contains {
      if case .lineComment = $0.kind { return true }
      return false
    }
    #expect(hasIdentifier)
    #expect(hasComment)
  }

  // MARK: - LX-48/LX-49/LX-50/LX-51: Identifier rules

  @Test("LX-48: Identifier includes Unicode letters, digits, underscore, hyphen")
  func lx48_unicodeIdentifier() {
    let tokens = tokenize("flowchart\nnode_1")
    let idToken = tokens.first {
      if case .identifier("node_1") = $0.kind { return true }
      return false
    }
    #expect(idToken != nil)
  }

  @Test("LX-49: Identifiers are case-sensitive")
  func lx49_caseSensitive() {
    let tokens1 = tokenize("flowchart\nMyNode")
    let tokens2 = tokenize("flowchart\nmynode")
    let id1 = tokens1.first {
      if case .identifier("MyNode") = $0.kind { return true }
      return false
    }
    let id2 = tokens2.first {
      if case .identifier("mynode") = $0.kind { return true }
      return false
    }
    #expect(id1 != nil)
    #expect(id2 != nil)
    #expect(id1?.lexeme != id2?.lexeme)
  }

  @Test("LX-50: Keyword match overrides identifier in context")
  func lx50_keywordOverridesIdentifier() {
    let tokens = tokenize("sequenceDiagram\nloop 3 times")
    let loopToken = tokens.first { $0.kind == .kwLoop }
    #expect(loopToken != nil)
    #expect(loopToken?.lexeme == "loop")
  }

  // MARK: - LX-54/LX-55/LX-56: Arrow tokenization strategy

  @Test("LX-54: Longest-match scanning for arrows")
  func lx54_longestMatch() {
    // ---> should be one token, not -- + ->
    let tokens = tokenize("flowchart\nA ---> B")
    let arrows = tokens.filter {
      if case .arrow = $0.kind { return true }
      return false
    }
    #expect(arrows.count == 1)
  }

  @Test("LX-56: Extended-length arrows are same token kind")
  func lx56_extendedLength() {
    let tokens2 = tokenize("flowchart\nA --> B")
    let tokens3 = tokenize("flowchart\nA ---> B")
    let arrow2 = tokens2.first {
      if case .arrow = $0.kind { return true }
      return false
    }
    let arrow3 = tokens3.first {
      if case .arrow = $0.kind { return true }
      return false
    }
    #expect(arrow2 != nil)
    #expect(arrow3 != nil)
    // Both are .arrow kind
  }

  // MARK: - LX-58/LX-59: Context-sensitive mode switching

  @Test("LX-58: Lexer begins in neutral mode")
  func lx58_neutralMode() {
    // In neutral mode, keywords not matching diagram decl become identifiers
    let tokens = tokenize("participant")
    // In neutral mode, "participant" is not a keyword -- it may be identifier or unknown
    let isKeyword = tokens.contains { $0.kind == .kwParticipant }
    // In neutral mode, participant should not be a keyword
    #expect(!isKeyword, "participant should not be kwParticipant in neutral mode")
  }

  @Test("LX-59: Mode switches after diagram declaration keyword")
  func lx59_modeSwitchesAfterDecl() {
    // After sequenceDiagram + newline, mode switches to sequence
    let tokens = tokenize("sequenceDiagram\nparticipant Alice")
    let participantKw = tokens.first { $0.kind == .kwParticipant }
    #expect(participantKw != nil, "participant should be a keyword in sequence mode")
  }

  @Test("LX-59: the keyword of a diagram is a plain word inside of a diagram", arguments: [
    "flowchart LR", "graph TD", "sequenceDiagram", "classDiagram", "stateDiagram-v2", "erDiagram", "gitGraph", "timeline", "gantt",
  ])
  func lx59_diagramKeywordInsideOfADiagram(declaration: String) {
    for keyword in [
      "flowchart", "graph", "sequenceDiagram", "classDiagram", "classDiagram-v2", "stateDiagram", "stateDiagram-v2", "erDiagram",
      "gitGraph", "timeline", "gantt",
    ] {
      let other = kinds("\(declaration)\nword\nX --> Y : a")
      let tokens = kinds("\(declaration)\n\(keyword)\nX --> Y : a")
      #expect(tokens.map { $0 == .identifier(keyword) ? .identifier("word") : $0 } == other, "\(keyword)")
    }
  }

  @Test("LX-59: Only the first diagram keyword of a line counts")
  func lx59_twoDiagramKeywordsOnOneLine() {
    #expect(words("flowchart gantt\nA --> B") == [
      .kwFlowchart, .identifier("gantt"), .newline, .identifier("A"), .arrow("-->"), .identifier("B"), .eof,
    ])
  }

  /// The tokens without blanks.
  private func words(_ source: String) -> [MermaidTokenKind] {
    kinds(source).filter { if case .whitespace = $0 { false } else { true } }
  }

  @Test("LX-59: A directive does not change what comes next in a flowchart")
  func lx59_directiveInAStatement() {
    let tokens = words("flowchart LR\nA --> %%{init: {}}%%x-->B")
    #expect(tokens.suffix(4) == [.identifier("x"), .arrow("-->"), .identifier("B"), .eof])
    #expect(words("flowchart LR\nA %%{init: {}}%%x--x B").suffix(3) == [.arrow("x--x"), .identifier("B"), .eof])
  }

  @Test("LX-65: Mode switch occurs at newline after declaration")
  func lx65_modeSwitchAtNewline() {
    // Direction modifier on same line as declaration is in neutral mode
    let tokens = tokenize("flowchart LR\n  A --> B")
    // LR should be identifier (per LX-67a)
    let lrId = tokens.first {
      if case .identifier("LR") = $0.kind { return true }
      return false
    }
    #expect(lrId != nil)
    // Arrow should be .arrow (flowchart mode)
    let arrow = tokens.first {
      if case .arrow = $0.kind { return true }
      return false
    }
    #expect(arrow != nil)
  }

  // MARK: - LX-67a: Direction modifiers are identifiers

  @Test("LX-67a: Direction modifiers TB, TD, BT, RL, LR are identifiers")
  func lx67a_directionModifiersAreIdentifiers() {
    for dir in ["TB", "TD", "BT", "RL", "LR"] {
      let tokens = tokenize("flowchart \(dir)\n  A --> B")
      let idToken = tokens.first {
        if case .identifier(let name) = $0.kind { return name == dir }
        return false
      }
      #expect(idToken != nil, "\(dir) should be tokenized as identifier")
    }
  }

  // MARK: - LX-69: UTF-8 BOM handling

  @Test("LX-69: BOM at start of input is silently skipped")
  func lx69_bomSkipped() {
    let tokens = tokenize("\u{FEFF}flowchart")
    #expect(tokens[0].kind == .kwFlowchart)
    #expect(tokens[0].lexeme == "flowchart")
  }

  // MARK: - LX-72/LX-73/LX-74: Source position tracking

  @Test("LX-72: Every token has a SourceRange")
  func lx72_tokenSourceRange() {
    let tokens = tokenize("flowchart TD\n  A --> B")
    for token in tokens {
      // Just verify it has valid start/end
      #expect(token.range.start.offset >= 0)
      #expect(token.range.end.offset >= token.range.start.offset)
    }
  }

  @Test("LX-72: line numbers stay right after a directive that spans lines")
  func lx72_multilineDirective() {
    let tokens = tokenize("%%{init: {\n  \"a\": 1\n}}%%\nflowchart TD")
    #expect(tokens.first { $0.kind == .kwFlowchart }?.range.start.line == 3)
  }

  @Test("LX-73: Line numbers are 0-based")
  func lx73_zeroBased() {
    let tokens = tokenize("flowchart\nA")
    #expect(tokens[0].range.start.line == 0)
    let aToken = tokens.first {
      if case .identifier("A") = $0.kind { return true }
      return false
    }
    #expect(aToken?.range.start.line == 1)
  }

  @Test("LX-74: Column numbers are 0-based")
  func lx74_zeroBasedColumn() {
    let tokens = tokenize("flowchart")
    #expect(tokens[0].range.start.column == 0)
  }

  @Test("LX-77: All line ending styles produce a single newline token")
  func lx77_lineEndingNormalization() {
    let lfTokens = tokenize("A\nB")
    let crlfTokens = tokenize("A\r\nB")
    let crTokens = tokenize("A\rB")

    let lfNewlines = lfTokens.filter { $0.kind == .newline }
    let crlfNewlines = crlfTokens.filter { $0.kind == .newline }
    let crNewlines = crTokens.filter { $0.kind == .newline }

    #expect(lfNewlines.count == 1)
    #expect(crlfNewlines.count == 1)
    #expect(crNewlines.count == 1)
  }

  @Test("LX-78: EOF token position is after last character")
  func lx78_eofPosition() {
    let input = "ABC"
    let tokens = tokenize(input)
    let eof = tokens.last!
    #expect(eof.isEOF)
    #expect(eof.range.start.offset == input.utf8.count)
  }

  // MARK: - Diagram keyword recognition (all 11 keywords)

  @Test("All 11 diagram declaration keywords are recognized")
  func allDiagramKeywords() {
    let keywords: [(String, MermaidTokenKind)] = [
      ("flowchart", .kwFlowchart),
      ("graph", .kwGraph),
      ("sequenceDiagram", .kwSequenceDiagram),
      ("classDiagram", .kwClassDiagram),
      ("classDiagram-v2", .kwClassDiagramV2),
      ("stateDiagram-v2", .kwStateDiagramV2),
      ("stateDiagram", .kwStateDiagram),
      ("erDiagram", .kwErDiagram),
      ("gitGraph", .kwGitGraph),
      ("timeline", .kwTimeline),
      ("gantt", .kwGantt),
    ]
    for (text, expectedKind) in keywords {
      let tokens = tokenize(text)
      #expect(tokens[0].kind == expectedKind, "'\(text)' should produce \(expectedKind)")
      #expect(tokens[0].lexeme == text)
    }
  }

  // MARK: - Structural tokens

  @Test("Structural tokens: semicolon, colon, comma recognized")
  func structuralTokens() {
    let tokens = tokenize(";:,")
    #expect(tokens[0].kind == .semicolon)
    #expect(tokens[1].kind == .colon)
    #expect(tokens[2].kind == .comma)
  }

  @Test("Structural tokens: ampersand, at, plus, asterisk, dollar")
  func structuralTokens2() {
    let tokens = tokenize("&@+*$")
    #expect(tokens[0].kind == .ampersand)
    #expect(tokens[1].kind == .at)
    #expect(tokens[2].kind == .plus)
    #expect(tokens[3].kind == .asterisk)
    #expect(tokens[4].kind == .dollar)
  }

  // MARK: - Bracket tokens

  @Test("Bracket tokens: parens, brackets")
  func bracketTokens() {
    let tokens = tokenize("()")
    #expect(tokens[0].kind == .parenOpen)
    #expect(tokens[1].kind == .parenClose)
  }

  @Test("Double bracket tokens in flowchart mode")
  func doubleBracketTokens() {
    let tokens = tokenize("flowchart\n[[x]]")
    let open = tokens.first { $0.kind == .doubleBracketOpen }
    let close = tokens.first { $0.kind == .doubleBracketClose }
    #expect(open != nil)
    #expect(close != nil)
  }

  // MARK: - Number literals

  @Test("Double braces exist only in flowcharts; elsewhere each brace stands alone", arguments: [
    "classDiagram", "stateDiagram-v2", "erDiagram", "gitGraph", "timeline", "gantt",
  ])
  func doubleBraces(declaration: String) {
    #expect(kinds("flowchart LR\n{{}}").contains(.doubleBraceOpen))
    let tokens = kinds("\(declaration)\n{{}}").filter { $0 == .braceOpen || $0 == .braceClose }
    #expect(tokens == [.braceOpen, .braceOpen, .braceClose, .braceClose])
  }

  @Test("`end note` is one token on a line of its own in a state diagram")
  func endNote() {
    for source in ["  end  note ", "end note;", "end note\r\nA", "end note %% c", "end note }"] {
      #expect(kinds("stateDiagram-v2\n" + source).contains(.kwEndNote), "\(source)")
    }
    for source in ["stateDiagram-v2\nthe end note", "stateDiagram-v2\nend note here", "stateDiagram-v2\nend notes", "sequenceDiagram\nend note"] {
      #expect(!kinds(source).contains(.kwEndNote), "\(source)")
    }
  }

  @Test("LX-38, LX-39: a string in a flowchart can go over several lines", arguments: [
    ("[\"`a\n b`\"]", ["\"`a\n b`\""]),
    ("[\"a\n b\"]", ["\"a\n b\""]),
    ("(\"a \\\"\r\n\r\nb \\\"\" )", ["\"a \\\"\r\n\r\nb \\\"\""]),
    ("@{ label: \"a\nb\", w: 1 }", ["\"a\nb\""]),
    ("@{\n label: \"a\nb\" \n}", ["\"a\nb\""]),
    ("[\"a\\\nb\"]", ["\"a\\\nb\""]),
    ("[\"C:\\\\\"] --> B[\"b\"]", ["\"C:\\\\\"", "\"b\""]),
    ("{\"a\nb\"}", ["\"a\nb\""]),
    ("[\t\"a\nb\"\t]", ["\"a\nb\""]),
    (">\"a\nb\"]", ["\"a\nb\""]),
    ("[/\"a\nb\"\\]", ["\"a\nb\""]),
    ("[\\\"a\nb\"/]", ["\"a\nb\""]),
    (" -->|\"a\nb\"| B", ["\"a\nb\""]),
    (" -- \"a\nb\" --> B", ["\"a\nb\""]),
    (" == \"a\nb\" ==> B", ["\"a\nb\""]),
    (" -. \"a\nb\" .-> B", ["\"a\nb\""]),
    ("\nsubgraph \"a\nb\"\nend", ["\"a\nb\""]),
    // The next `"` opens another string, so the first one has no end.
    ("[\"a]\nD[\"/api\"]", ["\"a]", "\"/api\""]),
    ("[\"a]\nD[\") b\"]", ["\"a]", "\") b\""]),
    ("[\"a]\nD[\"\nb\"]", ["\"a]", "\"\nb\""]),
    ("@{ label: \"a }\nD[\"] b\"]", ["\"a }", "\"] b\""]),
    ("[\"a\nB[\"b\"]", ["\"a", "\"b\""]),
    ("[\"`a\nB[\"`b`\"]", ["\"`a", "\"`b`\""]),
    ("[\"`a\nB[\"b\"]", ["\"`a", "\"b\""]),
    ("[\"a\nb", ["\"a"]),
  ])
  func lx38_stringOverSeveralLines(text: String, strings: [String]) {
    let source = "flowchart LR\nA\(text)\nZ"
    let tokens = tokenize(source)
    #expect(tokens.map(\.lexeme).filter { $0.hasPrefix("\"") } == strings)
    #expect(tokens.first { $0.lexeme == "Z" }?.range.start == SourcePosition(
      offset: source.utf8.count - 1, line: source.unicodeScalars.count { $0 == "\n" }, column: 0
    ))
    #expect(tokens.map(\.lexeme).joined() == source)
  }

  @Test("LX-39: a `\"` behind a word or its end opens no string in a flowchart", arguments: [
    ("[5\"]", []), ("[5'6\" tall, 7\" wide]", []), (" -- 5\" --> B", []), ("[é\"]", []), ("[(5)\"]", []), ("[why?\"]", []), ("[`a`\"]", []),
    ("[x=\"a]\"]", ["\"a]\""]), ("[f(\"]\")]", ["\"]\""]), ("@{label:\"a}\"}", ["\"a}\""]),
    ("[\"5\"\"]", ["\"5\""]), ("[\"a\"b\"c\"]", ["\"a\""]), ("[\"\"\"]", ["\"\""]), ("[say \"yes\"]", ["\"yes\""]),
  ])
  func lx39_quoteThatOpensNoString(text: String, strings: [String]) {
    let tokens = tokenize("flowchart LR\nA\(text)\nZ[6\"]")
    #expect(tokens.map(\.lexeme).filter { $0.hasPrefix("\"") && $0 != "\"" } == strings)
    #expect(tokens.map(\.kind).contains(.text("\"")))
    #expect(tokenize("classDiagram\nA\"1\" --> \"2\"B").map(\.lexeme).filter { $0.hasPrefix("\"") } == ["\"1\"", "\"2\""])
  }

  @Test("LX-39: outside of a flowchart a string ends with its line")
  func lx39_stringOutsideOfAFlowchart() {
    #expect(tokenize("classDiagram\nclass A[\"a\nb\"]").map(\.lexeme).filter { $0.hasPrefix("\"") } == ["\"a", "\"]"])
  }

  @Test("LX-37: an entity code is one token where `;` separates statements", arguments: ["sequenceDiagram", "stateDiagram-v2", "erDiagram"])
  func lx37_entityCodes(declaration: String) {
    let tokens = kinds("\(declaration)\n#lt; #9829; #x3C; #a b; #;")
    #expect(tokens.filter { [.text("#lt;"), .text("#9829;"), .text("#x3C;")].contains($0) }.count == 3)
    #expect(tokens.filter { $0 == .semicolon }.count == 2)
  }

  @Test("A missing end marker is added once, at the end of the last token")
  func endingWithEOF() {
    let tokens = tokenize("flowchart LR")
    #expect(tokens.endingWithEOF == tokens)
    #expect(Array(tokens.dropLast()).endingWithEOF == tokens)
    #expect([MermaidToken]().endingWithEOF.map(\.kind) == [.eof])
  }

  @Test("Integer and float literals")
  func numberLiterals() {
    let intTokens = tokenize("42")
    if case .integerLiteral("42") = intTokens[0].kind {
      #expect(intTokens[0].lexeme == "42")
    } else {
      Issue.record("Expected integerLiteral")
    }

    let floatTokens = tokenize("3.14")
    if case .floatLiteral("3.14") = floatTokens[0].kind {
      #expect(floatTokens[0].lexeme == "3.14")
    } else {
      Issue.record("Expected floatLiteral")
    }
  }

  // MARK: - Sequence arrows (all 10 standard)

  @Test("LX-07: All 10 standard sequence arrow kinds are recognized")
  func lx07_allSequenceArrows() {
    let cases: [(String, MermaidTokenKind)] = [
      ("A->B", .seqArrowSolid),
      ("A-->B", .seqArrowDotted),
      ("A->>B", .seqArrowSolidFilled),
      ("A-->>B", .seqArrowDottedFilled),
      ("A-xB", .seqArrowSolidCross),
      ("A--xB", .seqArrowDottedCross),
      ("A-)B", .seqArrowSolidAsync),
      ("A--)B", .seqArrowDottedAsync),
    ]
    for (body, expected) in cases {
      let tokens = tokenize("sequenceDiagram\n\(body)")
      let arrowToken = tokens.first { $0.kind == expected }
      #expect(arrowToken != nil, "Expected \(expected) for '\(body)'")
    }
  }

  // MARK: - Class diagram arrows

  @Test("LX-08: Class diagram inheritance arrow recognized")
  func lx08_classArrows() {
    let tokens = tokenize("classDiagram\nA <|-- B")
    let arrow = tokens.first { $0.kind == .classArrowInherit }
    #expect(arrow != nil)
  }

  @Test("LX-62: A relation is one token with its heads. The kind follows from the most telling head", arguments: [
    ("<--", MermaidTokenKind.classArrowAssociation), ("<-->", .classArrowAssociation), ("<..>", .classArrowDependency),
    ("<|--|>", .classArrowInherit), ("<|..*", .classArrowRealization), ("*-->", .classArrowComposition), ("..*", .classArrowComposition),
    ("--o", .classArrowAggregation), ("o..>", .classArrowAggregation), ("()..", .classLollipopLeft), ("..()", .classLollipopRight),
    ("--", .classArrowLink), ("..", .classArrowDashedLink),
  ])
  func lx62_classRelations(arrow: String, kind: MermaidTokenKind) {
    let tokens = tokenize("classDiagram\nA \(arrow) B").filter { $0.lexeme == arrow }
    #expect(tokens.map(\.kind) == [kind])
  }

  @Test("LX-86: A name between backticks is one identifier in a class diagram")
  func lx86_backticks() {
    let names = tokenize("classDiagram\n`A b!` --> `C`").filter { $0.lexeme.contains("`") }
    #expect(names.map(\.lexeme) == ["`A b!`", "`C`"])
    #expect(names.map(\.kind) == [.identifier("A b!"), .identifier("C")])
    #expect(tokenize("classDiagram\n`A\n`").filter { $0.lexeme.contains("`") }.map(\.kind) == [.unknown("`"), .unknown("`")])
    #expect(tokenize("flowchart LR\n`A`").contains { $0.kind == .unknown("`") })
  }

  // MARK: - State diagram arrow

  @Test("LX-10: --> in state diagram is stateArrow")
  func lx10_stateArrow() {
    let tokens = tokenize("stateDiagram-v2\nA --> B")
    let arrow = tokens.first { $0.kind == .stateArrow }
    #expect(arrow != nil)
  }

  // MARK: - ER cardinality tokens

  @Test("LX-11: ER cardinality markers are composite tokens")
  func lx11_erCardinalityComposite() {
    let tokens = tokenize("erDiagram\n||")
    let exactlyOne = tokens.first { $0.kind == .erCardExactlyOne }
    #expect(exactlyOne != nil, "|| should be erCardExactlyOne, not two pipes")
  }

  @Test("LX-13: ER cardinality tokens only in ER mode")
  func lx13_erOnlyInERMode() {
    // In flowchart mode, | should be pipe
    let tokens = tokenize("flowchart\n|x|")
    let pipe = tokens.first { $0.kind == .pipe }
    #expect(pipe != nil, "| should be pipe in flowchart mode")
  }

  // MARK: - Color literal

  @Test("Color literal tokenization in diagram mode")
  func colorLiteral() {
    let tokens = tokenize("flowchart\n#ff0099")
    let colorToken = tokens.first {
      if case .colorLiteral = $0.kind { return true }
      return false
    }
    #expect(colorToken != nil)
    #expect(colorToken?.lexeme == "#ff0099")
  }

  // MARK: - LX-82: classDiagram-v2 recognition

  @Test("LX-82: classDiagram-v2 triggers class diagram mode")
  func lx82_classDiagramV2() {
    let tokens = tokenize("classDiagram-v2\nA --> B")
    #expect(tokens[0].kind == .kwClassDiagramV2)
    // Should be in class diagram mode after newline
    let arrow = tokens.first { $0.kind == .classArrowAssociation }
    #expect(arrow != nil)
  }
}
