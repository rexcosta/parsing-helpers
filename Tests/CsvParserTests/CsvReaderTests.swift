import CsvParser
import ParserCore
import Testing

/// How a text becomes records and fields, beyond the simple cases.
struct CsvReaderTests {
  /// The texts of all fields, read without a header.
  private func fields(_ text: String, delimiter: Character? = ",", quote: Character = "\"") -> [[String]] {
    CsvParser(configuration: CsvConfiguration(delimiter: delimiter, quoteCharacter: quote, hasHeaderRow: false))
      .parse(text).rows.map { $0.fields.map(\.value) }
  }

  @Test("AC-FLD-002: an empty field before a quoted one, also if the delimiter is a tab or a blank", arguments: ["\t", " "] as [Character])
  func emptyFieldBeforeQuote(delimiter: Character) {
    let text = "a\(delimiter)\(delimiter)\"x\"\(delimiter)y\n\(delimiter)\"z\"\(delimiter)\(delimiter)"
    #expect(fields(text, delimiter: delimiter) == [["a", "", "x", "y"], ["", "z", "", ""]])
  }

  @Test("AC-FLD-001, AC-QUO-013: any character can be the delimiter or the quote", arguments: ["§", "é", "😀", "🇵🇹", "e\u{301}"] as [Character])
  func anyCharacter(sign: Character) {
    #expect(fields("a\(sign)\"b\(sign)c\"\(sign)\(sign)d\n\(sign)", delimiter: sign) == [["a", "b\(sign)c", "", "d"], ["", "", "", ""]])
    #expect(fields("\(sign)a,b\(sign),c\n\(sign)d\(sign)\(sign)e\(sign),f", quote: sign) == [["a,b", "c"], ["d\(sign)e", "f"]])
  }

  @Test("AC-CFG-001: a line break cannot be the delimiter or the quote", arguments: ["\n", "\r", "\r\n"] as [Character])
  func lineBreakAsSign(sign: Character) async {
    for configuration in [CsvConfiguration(delimiter: sign), CsvConfiguration(quoteCharacter: sign)] {
      let parser = CsvParser(configuration: configuration), document = parser.parse("a,b\n1,2")
      #expect(document.rows.isEmpty)
      #expect(document.diagnostics.map(\.code) == [CsvDiagnosticCode.invalidConfiguration.rawValue])
      // A stream has no place for this message, so one can ask for it.
      #expect(configuration.problem == document.diagnostics.first { _ in true })
      for await row in parser.parseStream("a,b\n1,2") { Issue.record("There is a row: \(row)") }
    }
    #expect(CsvConfiguration().problem == nil)
  }

  @Test("AC-E2E-002: the line of a row below a field with line breaks", arguments: ["\n", "\r\n", "\r"])
  func lineBelowQuotedLineBreaks(lineBreak: String) {
    let above = ["a,b", "\"x", "y", "\",1", ""].joined(separator: lineBreak)
    let rows = CsvParser().parse(above + "z,2").rows
    #expect(rows.map(\.sourceLineNumber) == [1, 4])
    #expect(rows.last?.range.start == SourcePosition(offset: above.utf8.count, line: 4, column: 0))
    #expect(rows.first?.fields.first?.value == "x\(lineBreak)y\(lineBreak)")
  }

  @Test("AC-QUO-016: a quoted field without an end stops at the end of its line", arguments: ["\n", "\r\n", "\r"])
  func quoteWithoutEnd(lineBreak: String) {
    let lines = ["1,a", "2,\"it says \"\"b\"\", c", "3,d", "4,\"\""]
    let document = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false)).parse(lines.joined(separator: lineBreak))
    #expect(document.rows.map { $0.fields.map(\.value) } == [["1", "a"], ["2", "it says \"b\", c"], ["3", "d"], ["4", ""]])
    #expect(document.rows.map(\.sourceLineNumber) == [0, 1, 2, 3])
    #expect(document.rows[1].fields[1].wasQuoted)
    #expect(document.diagnostics.map(\.code) == [CsvDiagnosticCode.unterminatedQuotedField.rawValue])
    #expect(document.diagnostics.first { _ in true }?.range == document.rows[1].fields[1].range)
    #expect(document.rows[1].fields[1].range.end.column == lines[1].utf8.count)
  }

  @Test("AC-CFG-001: a text that is longer than allowed is cut, and this is said. The limit counts characters", arguments: [
    (3, "Größe", "Grö"), (5, "Größe", nil), (1, "👨‍👩‍👧", nil), (0, "ab", ""), (-1, "ab", ""), (nil, "ab", nil),
  ] as [(Int?, String, String?)])
  func maxFieldSize(limit: Int?, text: String, cut: String?) throws {
    let configuration = CsvConfiguration(hasHeaderRow: false, maxFieldSize: limit), document = CsvParser(configuration: configuration).parse(",\(text)")
    let field = try #require(document.rows.first?.fields.last)
    #expect(field.value == cut ?? text)
    #expect(field.range.substring(from: ",\(text)") == text)
    #expect(document.diagnostics.map(\.code) == (cut == nil ? [] : [CsvDiagnosticCode.fieldSizeLimitExceeded.rawValue]))
  }

  @Test("AC-ENC-002: the ranges in a text with a byte order mark count it")
  func rangesBehindByteOrderMark() throws {
    let text = "\u{FEFF}# a\nb;c\n1;2", document = CsvParser().parse(text), index = SourceLineIndex(text)
    #expect(document.columnNames == ["b", "c"])
    let ranges = document.diagnostics.map(\.range) + document.rows.flatMap { $0.fields.map(\.range) }
    #expect(ranges.map { $0.substring(from: text) } == ["# a", "1", "2"])
    for range in ranges { #expect(index.position(at: range.start.offset) == range.start) }
  }

  @Test("AC-DLM-002, AC-DLM-009: the delimiter stands equally often in most lines. Empty lines and comments do not count", arguments: [
    (String(repeating: "\n", count: 20) + "a;b\n1;2", 10), ("# a,b,c\n# d,e,f\na;b\n", 10), ("a;b,c,d,e\n1;2\n3;4", 10), ("a;b;c,d\n1,2,3\n4,5,6", 1), ("a;b", 0),
  ])
  func detectedDelimiter(text: String, sampleSize: Int) {
    #expect(CsvParser(configuration: CsvConfiguration(autoDetectSampleSize: sampleSize)).parse(text).delimiter == ";")
  }

  @Test("AC-FLD-007, AC-EDG-022: blanks around a value in quotes stay, but not those around the name of a column")
  func trimmedBlanks() {
    let document = CsvParser(configuration: CsvConfiguration(trimWhitespace: true)).parse(" a ,\" b \"\n x ,\" y \"")
    #expect(document.columnNames == ["a", "b"])
    #expect(document.rows.first?.fields.map(\.value) == ["x", " y "])
  }

  @Test("AC-LEX-007: the range of a comment ends with its line")
  func rangeOfComment() {
    let comment = CsvParser().parse("a,b\r\n#é\r\n1,2").diagnostics.first { $0.severity == .info }
    #expect(comment?.range == SourceRange(start: SourcePosition(offset: 5, line: 1, column: 0), end: SourcePosition(offset: 8, line: 1, column: 3)))
  }
}
