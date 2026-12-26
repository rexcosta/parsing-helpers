import Testing
import ParserCore
import YamlParser

/// What a text in YAML says, whatever way it is written in.
@Suite("YAML texts")
struct YamlScalarTests {
  private func value(_ source: String, sourceLocation: SourceLocation = #_sourceLocation) -> YamlValue? {
    let result = YamlParser().parse(source)
    #expect(result.diagnostics.all == [], sourceLocation: sourceLocation)
    #expect(result.value?.count == 1, sourceLocation: sourceLocation)
    return result.value?.first?.value
  }

  // MARK: - Characters

  @Test("L-19: characters outside of ASCII stay as they are")
  func unicode() {
    #expect(value("café: Zoë 👍 中文 # é") == .mapping([("café", .scalar("Zoë 👍 中文", .plain))]))
    #expect(value("- 'l''été'\n- \"Zoë \\\"👍\\\"\"\n- |-\n  naïve\n  中文\n- [é, {ü: ß}]") == .sequence([
      .scalar("l'été", .singleQuoted), .scalar("Zoë \"👍\"", .doubleQuoted), .scalar("naïve\n中文", .literal),
      .sequence([.scalar("é", .plain), .mapping([("ü", .scalar("ß", .plain))])]),
    ]))
    #expect(value("- &é x\n- *é") == .sequence([.scalar("x", .plain), .alias(name: "é", resolved: .scalar("x", .plain))]))
  }

  @Test("L-19: a token has its text of the source, and columns count bytes")
  func literals() {
    let source = "é: 'ü' # ö\n- &ä \"\\u00e9\" *ß"
    let tokens = YamlParser().tokenize(source)
    #expect(tokens.map(\.literal).joined() == source)
    #expect(tokens.map(\.literal) == ["é", ":", " ", "'ü'", " ", "# ö", "\n", "-", " ", "&ä", " ", "\"\\u00e9\"", " ", "*ß", ""])
    let quoted = tokens[3].range
    #expect(quoted == SourceRange(start: SourcePosition(offset: 4, line: 0, column: 4), end: SourcePosition(offset: 8, line: 0, column: 8)))
  }

  @Test("L-27: escapes", arguments: [
    (#"\0"#, "\0"), (#"\a"#, "\u{7}"), (#"\b"#, "\u{8}"), (#"\t"#, "\t"), ("\\\t", "\t"), (#"\n"#, "\n"), (#"\v"#, "\u{B}"), (#"\f"#, "\u{C}"),
    (#"\r"#, "\r"), (#"\e"#, "\u{1B}"), (#"\ "#, " "), (#"\""#, "\""), (#"\/"#, "/"), (#"\\"#, "\\"), (#"\N"#, "\u{85}"), (#"\_"#, "\u{A0}"),
    (#"\L"#, "\u{2028}"), (#"\P"#, "\u{2029}"), (#"\x41"#, "A"), (#"\xe9"#, "é"), (#"\u00E9"#, "é"), (#"\U0001F600"#, "😀"),
    (#"\ud83d\uDE00"#, "😀"),  // as in JSON
  ])
  func escapes(escape: String, character: String) {
    #expect(value("\"a\(escape)b\"") == .scalar("a\(character)b", .doubleQuoted))
  }

  @Test("L-28: what is no escape stays as it is, with an error", arguments: [
    #"\q"#, #"\é"#, #"\x4"#, #"\xg1"#, #"\u00e"#, #"\u+123"#, #"\U00110000"#, #"\ud83d"#, #"\ud83dx"#, #"\ud83d\u0041"#, #"\ude00"#,
  ])
  func unknownEscapes(escape: String) {
    let result = YamlParser().parse("a: \"é\(escape)-\"")
    let rest = escape.hasSuffix(#"\u0041"#) ? #"\ud83dA"# : escape
    #expect(result.value?.first?.value == .mapping([("a", .scalar("é\(rest)-", .doubleQuoted))]))
    #expect(result.diagnostics.map(\.code) == [YamlDiagnosticCode.invalidEscapeSequence.rawValue])
    #expect(result.diagnostics.map(\.severity) == [.error])
    #expect(result.diagnostics.all.first?.range.start.column == 6)
  }

  @Test("L-28: codes that only look like two halves of a character", arguments: [#"\ud83dxude00"#, #"\ud83d\Ude00"#, #"\U0040D7C0\uDC00"#])
  func halves(escapes: String) {
    let result = YamlParser().parse("\"\(escapes)-\"")
    #expect(result.value?.first?.value == .scalar("\(escapes)-", .doubleQuoted))
    #expect(Set(result.diagnostics.map(\.code)) == [YamlDiagnosticCode.invalidEscapeSequence.rawValue])
  }

  @Test("L-28: the message has the whole character")
  func messagesOfEscapes() {
    #expect(YamlParser().parse(#""\q \é \👍 \x4""#).diagnostics.map(\.message) == [#"\q"#, #"\é"#, #"\👍"#, #"\x"#].map { "Invalid escape sequence '\($0)'" })
  }

  @Test("L-24, L-26: only double quotes have escapes, and only single quotes are doubled")
  func quotes() {
    #expect(value(#"'C:\new'"#) == .scalar(#"C:\new"#, .singleQuoted))
    #expect(YamlParser().parse(#"a: "b""c""#).diagnostics.map(\.code) == [YamlDiagnosticCode.unexpectedToken.rawValue])
  }

  @Test("LR-02: a text can end anywhere, also inside of an escape", arguments: ["\\", #"\x"#, #"\u12"#, #"\ud83d"#, #"\ud83d\"#, #"\ud83d\u"#])
  func endInAnEscape(end: String) {
    let result = YamlParser().parse("\"a\(end)")
    #expect(result.value?.first?.value == .scalar("a\(end)", .doubleQuoted))
    #expect(result.diagnostics.map(\.code).last == YamlDiagnosticCode.unterminatedString.rawValue)
  }

  // MARK: - Several lines

  private func text(_ source: String, sourceLocation: SourceLocation = #_sourceLocation) -> String? {
    guard case .scalar(let text, _)? = value(source, sourceLocation: sourceLocation) else { return nil }
    return text
  }
  private func texts(_ source: String) -> [String] { YamlParser().tokenize(source).compactMap(\.stringValue) }

  @Test("L-29: a line break is a blank, and more of them are one line break less")
  func folding() {
    #expect(value("a: one\n  two\n   three\nb: 1") == .mapping([("a", .scalar("one two three", .plain)), ("b", .scalar("1", .plain))]))
    #expect(text("one\n\n  two \n \t\n\n three\nfour") == "one\ntwo\n\nthree four")
    #expect(text("'one\n\n  two \n \t\n\n three\nfour'") == "one\ntwo\n\nthree four")
    #expect(text("\"one\n\n  two \n \t\n\n three\nfour\"") == "one\ntwo\n\nthree four")
    #expect(value("[one\n two, three\n\nfour\n]") == .sequence([.scalar("one two", .plain), .scalar("three\nfour", .plain)]))
  }

  @Test("L-29: the examples of the specification")
  func foldingExamples() {
    #expect(text("\"folded \nto a space,\t\n \nto a line feed, or \t\\\n \\ \tnon-content\"") == "folded to a space,\nto a line feed, or \t \tnon-content")
    #expect(text("\" 1st non-empty\n\n 2nd non-empty \n\t3rd non-empty \"") == " 1st non-empty\n2nd non-empty 3rd non-empty ")
    #expect(text("' 1st non-empty\n\n 2nd non-empty \n\t3rd non-empty '") == " 1st non-empty\n2nd non-empty 3rd non-empty ")
    #expect(text("1st non-empty\n\n 2nd non-empty \n\t3rd non-empty") == "1st non-empty\n2nd non-empty 3rd non-empty")
  }

  @Test("L-27: a backslash at the end of a line joins it with the next one")
  func escapedLineBreak() {
    #expect(text("\"one\\\n  two\"") == "onetwo")
    #expect(text("\"one \\\n  two\"") == "one two")
    #expect(text("\"one\\\r\n\r\n  \\ two\"") == "one\n two")
    #expect(text("\"one\\n\n two\\t\n three\"") == "one\n two\t three")
  }

  @Test("L-29: a plain text goes on as long as the lines are farther to the right than its collection")
  func whereATextEnds() {
    #expect(texts("a:\n  one\n two\nb: 1") == ["a", "one two", "b", "1"])
    #expect(texts("- one\n two\n- three\nfour") == ["one two", "three", "four"])
    #expect(texts("a:\n- one\n two\nb: 1") == ["a", "one two", "b", "1"])
    #expect(texts("a:\n  b: one\n two") == ["a", "b", "one", "two"])
    #expect(texts("- a: one\n   two\n  three") == ["a", "one two", "three"])
    #expect(texts("  a: one\n   two\nb\nc") == ["a", "one two", "b c"])
    #expect(texts("&x a: one\n two") == ["x", "a", "one two"])
    #expect(texts("- &x a: one\n   two\n  three") == ["x", "a", "one two", "three"])
    #expect(texts("'a' : one\n two\n*b : one\n two") == ["a", "one two", "b", "one two"])
    #expect(texts("a: [b,\nc\nd]\ne: one\n two") == ["a", "b", "c d", "e", "one two"])
    #expect(texts("a:\n  - one\n# note\nb: one\n  two") == ["a", "one", "b", "one two"])
  }

  @Test("L-29: what a next line may look like", arguments: ["- two", "'two'", "\"two\"", "{two}", "[two", "& two", "* two", "| two", "> two", "--- two", "a:two", "two#three", "? two", "! two", "%two"])
  func looksLikeSomethingElse(line: String) {
    #expect(value("- one\n  \(line)\n- b") == .sequence([.scalar("one \(line)", .plain), .scalar("b", .plain)]))
  }

  @Test("L-29: comments, keys and document markers end a plain text")
  func whatEndsAText() {
    #expect(value("- one\n  # two\n- one # two\n- one\n#two") == .sequence([.scalar("one", .plain), .scalar("one", .plain), .scalar("one", .plain)]))
    #expect(texts("- one\n  two: three") == ["one", "two", "three"])
    #expect(texts("- one\n  'two' : three") == ["one", "two", "three"])
    #expect(texts("- one\n  two:") == ["one", "two"])
    #expect(texts("{a: one\n two: three}") == ["a", "one", "two", "three"])
    #expect(YamlParser().parse("one\n---\ntwo\n...").value?.map(\.value) == [.scalar("one", .plain), .scalar("two", .plain)])
    #expect(value("aaa\n+++") == .scalar("aaa +++", .plain))
  }

  @Test("L-04, L-23: in brackets, their signs end a plain text, and a colon before one of them is no part of it")
  func plainTextInBrackets() {
    #expect(YamlParser().tokenize("[a[0], b{c}]").map(\.literal) == ["[", "a", "[", "0", "]", ",", " ", "b", "{", "c", "}", "]", ""])
    #expect(value("{a:[1], b:{c: 2}, d:, e:}") == .mapping([
      ("a", .sequence([.scalar("1", .plain)])), ("b", .mapping([("c", .scalar("2", .plain))])), ("d", .null), ("e", .null),
    ]))
    #expect(value("a[0]: b{c}, d") == .mapping([("a[0]", .scalar("b{c}, d", .plain))]))
  }

  @Test("L-05: in brackets, a colon with a text behind it belongs to the text, but not behind quotes or brackets")
  func colonInBrackets() {
    #expect(value("[:a, b:c, {d: :e}]") == .sequence([.scalar(":a", .plain), .scalar("b:c", .plain), .mapping([("d", .scalar(":e", .plain))])]))
    #expect(value("{\"a\"\n:1, 'b' # note\n  :2, \"c\": 3}") ==
      .mapping([("a", .scalar("1", .plain)), ("b", .scalar("2", .plain)), ("c", .scalar("3", .plain))]))
    #expect(value("{\"a\":1, 'b' :2, \"c\": 3}") == .mapping([("a", .scalar("1", .plain)), ("b", .scalar("2", .plain)), ("c", .scalar("3", .plain))]))
    #expect(YamlParser().tokenize("{[a]:b, {c}:d, e: 'f', :g}").filter { $0.kind == .mappingValue }.map(\.range.start.column) == [4, 11, 16])
  }

  @Test("LR-01, LR-02: a document marker ends a quoted text that is not closed")
  func unterminatedText() {
    for quote in ["'", "\""] {
      let result = YamlParser().parse("a: \(quote)one\n  two\n\n---\nb")
      #expect(result.value?.map(\.value) == [.mapping([("a", .scalar("one two", quote == "'" ? .singleQuoted : .doubleQuoted))]), .scalar("b", .plain)])
      #expect(result.diagnostics.map(\.code) == [YamlDiagnosticCode.unterminatedString.rawValue])
      #expect(YamlParser().parse("\(quote)one\n  two \n ").value?.first?.value == .scalar("one two", quote == "'" ? .singleQuoted : .doubleQuoted))
      #expect(value("\(quote)one\n  ---\n ...\(quote)") == .scalar("one --- ...", quote == "'" ? .singleQuoted : .doubleQuoted))
    }
  }

  @Test("L-12, L-13: a token ends with its text, and has the place that SourceLineIndex gives")
  func places() {
    let source = "é: one  \r\n\r\n  two \t\n# c\rb:\r  'x\r  y' \r\n- z"
    let tokens = YamlParser().tokenize(source), index = SourceLineIndex(source)
    #expect(tokens.map(\.literal) == [
      "é", ":", " ", "one  \r\n\r\n  two", " \t", "\n", "# c", "\r", "b", ":", "\r", "  ", "'x\r  y'", " ", "\r\n", "-", " ", "z", "",
    ])
    #expect(tokens.compactMap(\.stringValue) == ["é", "one\ntwo", "b", "x y", "z"])
    for token in tokens {
      #expect(token.range.start == index.position(at: token.range.start.offset))
      #expect(token.range.end.offset == token.range.start.offset + token.literal.utf8.count)
    }
    #expect(value("a: 1\rb: 2\r\rc: 3\r") == .mapping([("a", .scalar("1", .plain)), ("b", .scalar("2", .plain)), ("c", .scalar("3", .plain))]))
  }
}
