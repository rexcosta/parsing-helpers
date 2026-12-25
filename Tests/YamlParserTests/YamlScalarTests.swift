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
}
