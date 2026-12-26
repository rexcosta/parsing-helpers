import Testing
import ParserCore
import ParserTestUtilities
import YamlParser

/// Which value belongs to which key and list, and what happens to the lines that fit nowhere.
@Suite("YAML structure")
struct YamlStructureTests {
  /// A value in one line, as in `{a: [1, null], b: *x=1}`.
  private func line(_ value: YamlValue) -> String {
    switch value {
    case .null: "null"
    case .scalar(let text, _): text
    case .sequence(let items): "[" + items.map(line).joined(separator: ", ") + "]"
    case .mapping(let pairs): "{" + pairs.map { "\($0.key): \(line($0.value))" }.joined(separator: ", ") + "}"
    case .alias(let name, let resolved): "*\(name)=\(line(resolved))"
    }
  }
  private func read(_ source: String) -> String { (YamlParser().parse(source).value ?? []).map { line($0.value) }.joined(separator: " --- ") }
  private func mistakes(_ source: String) -> [String] {
    YamlParser().parse(source).diagnostics.all.map { "\($0.range.start.line):\($0.range.start.column) \($0.code ?? "")" }
  }

  private func messages(_ source: String) -> [String] { YamlParser().parse(source).diagnostics.map(\.message) }

  // MARK: - What fits

  @Test("P-16, P-17: a value stands farther to the right than its key or list, or it is null", arguments: [
    ("a:\nb: 2", "{a: null, b: 2}"),
    ("-\n- b", "[null, b]"),
    ("a:\n- x\n- y\nb: 1", "{a: [x, y], b: 1}"),
    ("a:\n-\n- y\n-\nb:", "{a: [null, y, null], b: null}"),
    ("a:\n  b:\nc: 1", "{a: {b: null}, c: 1}"),
    ("a:\n  b:\n  c: 1\nd: 1", "{a: {b: null, c: 1}, d: 1}"),
    ("- a:\n- b:\n  c: 1\n-\n  d: 1", "[{a: null}, {b: null, c: 1}, {d: 1}]"),
    ("a:\n  # note\n\n  b: 1 # note\n# note\n\nc: 1", "{a: {b: 1}, c: 1}"),
    ("a:\n  - b:\n    - c\n    -\n      - d\n  -\n    e\nf: 1", "{a: [{b: [c, [d]]}, e], f: 1}"),
    ("- - a\n  - b\n- - - c\n-   - d\n    - e", "[[a, b], [[c]], [d, e]]"),
    ("a:\n-\n - b\nc: 1", "{a: [[b]], c: 1}"),
    ("  a: 1\n  b: 2\n", "{a: 1, b: 2}"),
    ("a:\n   'b'\nc:\n d", "{a: b, c: d}"),
    ("a: [\n1,\n2\n]\nb: {c: 1,\nd: 2\n}\n", "{a: [1, 2], b: {c: 1, d: 2}}"),
    ("a: |\n  x\nb:\n  - >-\n   x\n  - y", "{a: x\n, b: [x, y]}"),
  ])
  func values(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("P-40 to P-44: anchors before a value and before a key, aliases as a value and as a key", arguments: [
    ("a: &x\nb: *x", "{a: null, b: *x=null}"),
    ("- &x\n- *x", "[null, *x=null]"),
    ("a: &x\n- 1\nb: *x", "{a: [1], b: *x=[1]}"),
    ("a: &x\n  c: 1\nb: *x", "{a: {c: 1}, b: *x={c: 1}}"),
    ("a:\n  &x\n  c: 1\nb: *x", "{a: {c: 1}, b: *x={c: 1}}"),
    ("&x a: 1\nb: *x", "{a: 1, b: *x=a}"),
    ("- &x a: 1\n  &y b: 2\n- *x\n- *y", "[{a: 1, b: 2}, *x=a, *y=b]"),
    ("- &x &y\n  &z\n  a: 1\n- *x\n- *z", "[{a: 1}, *x={a: 1}, *z={a: 1}]"),
    ("- &x a\n- *x : 1\n- {*x : 2}\n- [*x : 3]", "[a, {a: 1}, {a: 2}, [{a: 3}]]"),
    ("- &x[a]\n- *x\n- {b: *x, c: &y{d: e}}", "[[a], *x=[a], {b: *x=[a], c: {d: e}}]"),
    ("[&x a, *x , {&y b: &z c, d: *y , e: *z }, &v , *v ]", "[a, *x=a, {b: c, d: *y=b, e: *z=c}, null, *v=null]"),
  ])
  func anchors(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("P-20 to P-26: brackets", arguments: [
    ("[a, [b, {c: d}], {}, []]", "[a, [b, {c: d}], {}, []]"),
    ("[a: 1, b: [2], 'c':3, d: ]", "[{a: 1}, {b: [2]}, {c: 3}, {d: null}]"),
    ("{a, b: , c: {d: 1}, 'e':[2], &f g, h: *f , }", "{a: null, b: null, c: {d: 1}, e: [2], g: null, h: *f=g}"),
    ("{\n  \"a\" # note\n  :\n  1,\n\n  b:\n  c\n  ,\n}", "{a: 1, b: c}"),
    ("- -: a\n  b: 1\n- {-: 1, a: -}\n- [-, -\n]", "[{-: a, b: 1}, {-: 1, a: -}, [-, -]]"),
    ("{&x\na: 1,\n&y\n&z\nb: *x }", "{a: 1, b: *x=a}"),
  ])
  func brackets(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("P-30 to P-34: documents", arguments: [
    ("---\n---\na", "null --- a"),
    ("a\n---\n", "a --- null"),
    ("a\n...\nb\n...\n...\n--- c", "a --- b --- c"),
    ("--- # note\na: 1\n...\n# note", "{a: 1}"),
    ("---\n...\n---\nb", "null --- b"),
    ("--- |\n  x\n--- [a]\n--- 'b'\n--- &x\nc: 1", "x\n --- [a] --- b --- {c: 1}"),
    ("- a: 1\n---\nb\nc", "[{a: 1}] --- b c"),
    ("...\n", ""),
  ])
  func documents(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("P-34: a text without a document gives an empty list", arguments: ["# note", "...", "# a\n...\n# b\n"])
  func noDocument(source: String) {
    #expect(YamlParser().parse(source).value == [])
    #expect(mistakes(source) == [])
  }

  @Test("P-35: the range of a document goes from its first to its last token")
  func ranges() {
    let documents = YamlParser().parse("# note\n\na:\n  - b \n\n---\n--- 'c' # note").value ?? []
    #expect(documents.map(\.range.start) == [SourcePosition(offset: 8, line: 2, column: 0), SourcePosition(offset: 22, line: 5, column: 3), SourcePosition(offset: 27, line: 6, column: 4)])
    #expect(documents.map(\.range.end) == [SourcePosition(offset: 16, line: 3, column: 5), SourcePosition(offset: 22, line: 5, column: 3), SourcePosition(offset: 30, line: 6, column: 7)])
  }

  // MARK: - Directives

  @Test("P-36: directives before a document are no part of it", arguments: [
    ("%YAML 1.2\n---\na: 1\n", "{a: 1}"),
    ("%YAML 1.1\n--- a", "a"),
    ("%YAML 0.9\n--- a", "a"), // only a version above 1.2 gives a message
    ("# note\n\n%YAML 1.2 # note\n%TAG !e! tag:example.com,2000:app/ \n%TAG !! !x\n\n  # note\n--- # note\n- a\n", "[a]"),
    ("%YAML 1.2\r\n---\r\na: 1\r\n", "{a: 1}"),
    ("%YAML\t1.2\t# note\n%TAG\t!e! \ttag:e,2000:\n--- a", "a"),
    ("a\n...\n%YAML 1.2\n---\nb\n... # note\n%TAG ! !x\n--- c", "a --- b --- c"),
    ("a\n...\n...\n%YAML 1.2\n---\n...\n", "a --- null"),
    ("%YAML 1.2\n---\n%YAML 1.2\nb\n", "%YAML 1.2 b"),
    // The examples 9.5 and 9.6 of the specification
    ("%YAML 1.2\n--- |\n%!PS-Adobe-2.0\n...\n---\n# Empty\n...\n", "%!PS-Adobe-2.0\n --- null"),
    ("Document\n---\n# Empty\n...\n%YAML 1.2\n---\nmatches %: 20\n", "Document --- null --- {matches %: 20}"),
  ])
  func directives(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("PR-09, P-36: inside of a document, a line that begins with % is text", arguments: [
    ("a\n%b\n...", "a %b"),
    ("--- a\n%YAML 1.2\n---\nb", "a %YAML 1.2 --- b"),
    ("a: 1\n%b: 2\n...\n--- c", "{a: 1, %b: 2} --- c"),
    ("'a\n%b\n'\n---\n\"\n%c\"\n---\n%d", "a %b  ---  %c --- %d"),
    ("a: [b,\n%c, {\n% : d}]", "{a: [b, %c, {%: d}]}"),
    ("--- >\n%a\n%b\n", "%a %b\n"),
    ("---\n# note\n%a: 1\n", "{%a: 1}"),
  ])
  func percentInADocument(source: String, value: String) {
    #expect(read(source) == value)
    #expect(mistakes(source) == [])
  }

  @Test("PR-10: directives that are wrong or unknown. The document behind them is read in any case", arguments: [
    ("%FOO  bar baz # note\n--- a", ["0:0 warning unsupportedDirective"]), // example 6.13 of the specification
    ("%YAML 1.3 # note\n--- a", ["0:0 warning unsupportedDirective"]), // example 6.14
    ("%YAML 2.0\n--- a", ["0:0 error unsupportedDirective"]),
    ("%YAML 99999999999999999999.99999999999999999999\n--- a", ["0:0 error unsupportedDirective"]),
    ("%YAML 1.99999999999999999999\n--- a", ["0:0 warning unsupportedDirective"]),
    ("%YAML 1.2\n%YAML 1.1\n--- a", ["1:0 error invalidDirective"]), // example 6.15
    ("%TAG ! !foo\n%TAG !e! !foo\n%TAG ! !foo\n--- a", ["2:0 error invalidDirective"]), // example 6.17
    ("%YAML\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1.\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1.2.3\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1.²\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1.2 foo\n--- a", ["0:0 error invalidDirective"]),
    ("%YAML 1.2#foo\n--- a", ["0:0 error invalidDirective"]), // A comment has a blank before it.
    ("%TAG !e!\n--- a", ["0:0 error invalidDirective"]),
    ("%TAG e! !foo\n--- a", ["0:0 error invalidDirective"]),
    ("%TAG !e !foo\n--- a", ["0:0 error invalidDirective"]),
    ("%TAG !e! !foo bar\n--- a", ["0:0 error invalidDirective"]),
    ("%\n--- a", ["0:0 error invalidDirective"]),
    ("% YAML 1.2\n--- a", ["0:0 error invalidDirective"]),
    ("%FOO\n\n \t\n# note\n  # note\n\r\n--- a", ["0:0 warning unsupportedDirective"]),
    ("%yaml 1.2\n%YAML1.2\n%a: b\n--- a", ["0:0 warning unsupportedDirective", "1:0 warning unsupportedDirective", "2:0 warning unsupportedDirective"]),
  ])
  func wrongDirectives(source: String, expected: [String]) {
    #expect(read(source) == "a")
    #expect(YamlParser().parse(source).diagnostics.all.map { "\($0.range.start.line):\($0.range.start.column) \($0.severity) \($0.code ?? "")" } == expected)
  }

  @Test("PR-10: directives without a --- behind them", arguments: [
    ("%YAML 1.2\na: 1\n", "{a: 1}", ["1:0 unexpectedToken"]),
    ("%YAML 1.2\n  a\n---\nb", "a --- b", ["1:2 unexpectedToken"]),
    ("%YAML\t1.2\na", "a", ["1:0 unexpectedToken"]),
    ("%TAG ! !foo # note\n\n", "", ["2:0 unexpectedToken"]),
    ("%YAML 1.2\n...\n---\na\n", "a", ["1:0 unexpectedToken"]),
    ("a\n...\n%YAML 1.2", "a", ["2:9 unexpectedToken"]),
    // Another one is the beginning of a text.
    ("%a\n", "%a", ["0:0 unexpectedCharacter"]),
    ("  %a\n", "%a", ["0:2 unexpectedCharacter"]),
    ("# note\n\n%a: 1\nb: 2\n---\nc", "{%a: 1, b: 2} --- c", ["2:0 unexpectedCharacter"]),
    ("a\n...\n%b c\n%d\n...\n--- e", "a --- %b c %d --- e", ["2:0 unexpectedCharacter"]),
    ("%YAML 1.2\n%a\nb: 1", "%a --- {b: 1}", ["1:0 unexpectedToken", "2:0 unexpectedToken"]),
  ])
  func directivesWithoutADocument(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
    #expect(YamlParser().parse(source).diagnostics.errors.count == errors.count)
  }

  @Test("P-35, P-36: the range of a document begins behind its directives")
  func rangeBehindDirectives() {
    let documents = YamlParser().parse("%YAML 1.2\n---\na\n...\n%YAML 1.2\n--- b").value ?? []
    #expect(documents.map(\.range.start) == [SourcePosition(offset: 14, line: 2, column: 0), SourcePosition(offset: 34, line: 5, column: 4)])
  }

  @Test("The time for many directives grows with their number", arguments: ["%YAML 1.2\n%a b\n", "%a\n\n# note\n", "...\n%a\n"])
  func manyDirectives(part: String) {
    func time(_ count: Int) -> Duration {
      let source = String(repeating: part, count: count) + "---\nb"
      return (0..<3).map { _ in computingTime { _ = YamlParser().parse(source) } }.min()!
    }
    #expect(time(4_000) < time(400) * 40)
  }

  // MARK: - What does not fit

  @Test("PR-06, PR-07: lines that do not fit give one error, and the others are still read", arguments: [
    // Too far to the right
    ("a: 1\n  b: 2\nc: 3", "{a: 1, c: 3}", ["1:2 invalidIndentation"]),
    ("a: 1\n  b: 2\n - d\n    e\nc: 3", "{a: 1, c: 3}", ["1:2 invalidIndentation"]),
    ("a:\n    b: 1\n  c: 2\nd: 3", "{a: {b: 1}, d: 3}", ["2:2 invalidIndentation"]),
    ("- 'a'\n  b: 1\n- c", "[a, c]", ["1:2 invalidIndentation"]),
    ("a:\n- 'x'\n  y: 1\n- z\nb: 2", "{a: [x, z], b: 2}", ["2:2 invalidIndentation"]),
    ("- a: 1\n b: 2\n- c", "[{a: 1}, c]", ["1:1 invalidIndentation"]),
    // The wrong kind
    ("a: 1\n- x\n- y\n  - z\nb: 2", "{a: 1, b: 2}", ["1:0 unexpectedToken"]),
    ("- a\nb: 1\nc: 2\n- d", "[a, d]", ["1:0 unexpectedToken"]),
    ("a: 1\n: 2\nb: 3", "{a: 1, b: 3}", ["1:0 unexpectedToken"]),
    ("a: 1\n[b,\nc: 1]\n&x\nd: 2", "{a: 1, d: 2}", ["1:0 unexpectedToken"]),
    // A key without a colon
    ("a: 1\nb\nc: 3", "{a: 1, b: null, c: 3}", ["1:0 expectedMappingValue"]),
    ("a: 1\n'b'\n  c: 3", "{a: 1, b: {c: 3}}", ["1:0 expectedMappingValue"]),
    ("a: 1\n'b' 'c'\nd: 3", "{a: 1, b: c, d: 3}", ["1:0 expectedMappingValue"]),
    ("a: 1\nb\n: 2\nc: 3", "{a: 1, b: 2, c: 3}", ["1:0 expectedMappingValue"]),
    // Anchors
    ("a: &x\n&y\nb: 1", "{a: null, b: 1}", ["1:0 unexpectedToken"]),
    ("&x\n  a: 1\n  b", "{a: 1, b: null}", ["2:2 expectedMappingValue"]),
    ("a: 1\n\"b\n c\": 2", "{a: 1, b c: 2}", ["1:0 expectedMappingValue"]),
  ])
  func linesThatDoNotFit(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
  }

  @Test("PR-05: what does not fit in a line", arguments: [
    ("a: b: c\nd: 1", "{a: {b: c}, d: 1}", ["0:3 unexpectedToken"]),
    ("a: - b\n   - c\nd: 1", "{a: [b, c], d: 1}", ["0:3 unexpectedToken"]),
    ("- &x - a", "[[a]]", ["0:5 unexpectedToken"]),
    ("--- a: 1\n", "{a: 1}", ["0:4 unexpectedToken"]),
    ("a: \"x\" y: z\nb: 1", "{a: x, b: 1}", ["0:7 unexpectedToken"]),
    ("a: {b: 1}: c\nd: [1]]\ne: 1", "{a: {b: 1}, d: [1], e: 1}", ["0:9 unexpectedToken", "1:6 unexpectedToken"]),
    ("a: ]\nb: 1", "{a: null, b: 1}", ["0:3 unexpectedToken"]),
    ("a: 'x' , y\nb: 1", "{a: x, b: 1}", ["0:7 unexpectedToken"]),
    ("a: 'x' y\n  z\nb: 1", "{a: x, b: 1}", ["0:7 unexpectedToken"]),
    ("a: {b: 1} y\n  z\nb: 1", "{a: {b: 1}, b: 1}", ["0:10 unexpectedToken"]),
    ("- 'a\n  b' : c\n d\n- e", "[a b, e]", ["1:5 unexpectedToken"]), // A key has to end in its line.
    ("@a: |b", "{@a: |b}", ["0:0 unexpectedCharacter", "0:4 unexpectedCharacter"]),
  ])
  func restOfALine(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
  }

  @Test("PR-08: a further value without --- is a document of its own, with an error", arguments: [
    ("'a'\nb: 1", "a --- {b: 1}", ["1:0 unexpectedToken"]),
    ("  a: 1\nb: 2\nc: 3", "{a: 1} --- {b: 2, c: 3}", ["1:0 unexpectedToken"]),
    ("'a' 'b'\n---\nc", "a --- c", ["0:4 unexpectedToken"]),
    ("'a'\n: b", "a", ["1:0 unexpectedToken"]),
    ("}\na", "null --- a", ["0:0 unexpectedToken", "1:0 unexpectedToken"]),
    ("'a'\n]\n}\nb\nc", "a --- b c", ["1:0 unexpectedToken"]),
    ("a\n... b: 1\n...\nc", "a --- c", ["1:4 unexpectedToken"]),
    ("'a'\n'b'\n'c'\n---\n'd'\n'e'\n'f'", "a --- b --- c --- d --- e --- f", ["1:0 unexpectedToken", "5:0 unexpectedToken"]),
  ])
  func furtherDocuments(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
  }

  @Test("PR-03: the first mistake in brackets gives an error, and the other entries are still read", arguments: [
    ("a: [1, 2", "{a: [1, 2]}", ["0:8 unexpectedToken"]),
    ("a: {b: 1, c", "{a: {b: 1, c: null}}", ["0:11 unexpectedToken"]),
    ("[a\n---\n- b", "[a] --- [b]", ["1:0 unexpectedToken"]),
    ("['a' 'b', c]", "[a, b, c]", ["0:5 unexpectedToken"]),
    ("{a: 1\n b: 2}", "{a: 1, b: 2}", ["1:1 unexpectedToken"]),
    ("{a: b: c, d: 1}", "{a: b, d: 1}", ["0:5 unexpectedToken"]),
    ("[a,, b,]", "[a, b]", ["0:3 unexpectedToken"]),
    ("[[,], {,}]", "[[], {}]", ["0:2 unexpectedToken", "0:7 unexpectedToken"]),
    ("[a}, b]", "[a, b]", ["0:2 unexpectedToken"]),
    ("a: [{b: 1]\nc: 2", "{a: [{b: 1}], c: 2}", ["0:9 unexpectedToken"]),
    ("{[a]: b, c: 1}", "{c: 1}", ["0:1 unexpectedToken"]),
    ("{a: 1, : 2, b: 3}", "{a: 1, b: 3}", ["0:7 unexpectedToken"]),
    ("[a, : , b, : , c]", "[a, b, c]", ["0:4 unexpectedToken"]),
    ("[a\n: 1, {b\n: 1}, {'c\n d': 1}, ['e\n f': 1]]", "[a, {b: 1}, {c d: 1}, [e f]]", ["1:0 unexpectedToken", "4:3 unexpectedToken"]),
  ])
  func mistakesInBrackets(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
  }

  @Test("P-42, P-44: an alias without an anchor, and one that cannot be a key", arguments: [
    ("a: *x\nb: 1", "{a: null, b: 1}", ["0:3 undefinedAlias"]),
    ("*x : 1\nb: 1", "{*x: 1, b: 1}", ["0:0 undefinedAlias"]),
    ("- &x [1]\n- *x : 1", "[[1], {*x: 1}]", ["1:2 unexpectedToken"]),
    ("&x a\n---\n*x", "a --- null", ["2:0 undefinedAlias"]), // Anchors belong to their document.
  ])
  func aliases(source: String, value: String, errors: [String]) {
    #expect(read(source) == value)
    #expect(mistakes(source) == errors)
  }

  @Test("PR-02: more than 64 levels of lists and mappings")
  func depth() {
    #expect(mistakes(String(repeating: "- ", count: 63) + "x") == [])
    #expect(mistakes(String(repeating: "- ", count: 64)) == []) // nothing stands behind the last one
    #expect(mistakes(String(repeating: "{a: ", count: 64) + ", b: " + String(repeating: "}", count: 64)) == [])
    let lists = String(repeating: "- ", count: 64) + "- x\n  - y\n- b"
    #expect(mistakes(lists) == ["0:128 depthLimitExceeded"])
    #expect(read(lists).hasSuffix("[null]" + String(repeating: "]", count: 61) + ", y], b]"))
    let mappings = (0..<100).map { String(repeating: " ", count: $0) + "a:\n" }.joined() + "b: 1"
    #expect(mistakes(mappings) == ["64:64 depthLimitExceeded"])
    #expect(read(mappings).hasSuffix("{a: null}" + String(repeating: "}", count: 62) + ", b: 1}"))
    let listsInKeys = (0..<64).map { String(repeating: " ", count: $0) + "a:\n" }.joined() + String(repeating: " ", count: 63) + "- x\n" + String(repeating: " ", count: 63) + "- y\nb: 1"
    #expect(mistakes(listsInKeys) == ["64:63 depthLimitExceeded"])
  }

  @Test("PR-02: in a list in brackets, a pair is a level of its own")
  func depthOfPairs() {
    func pairs(_ count: Int) -> String { String(repeating: "[a: ", count: count) + "b" + String(repeating: "]", count: count) }
    #expect(mistakes(pairs(31)) == [])
    #expect(mistakes(pairs(32)) == ["0:128 depthLimitExceeded"])
    #expect(mistakes("[" + String(repeating: "a: 1, ", count: 100) + "[b]]") == [])
  }

  @Test("PR-04: the deepest alias of a value counts, wherever it stands")
  func depthOfAliases() {
    let levels = (1..<600).map { "- &a\($0) [*a\($0 - 1), *a0]\n" }
    #expect(mistakes("- &a0 []\n" + levels[..<250].joined()) == [])
    #expect(mistakes("- &a0 []\n" + levels.joined()).first?.hasSuffix("depthLimitExceeded") == true)
  }

  @Test("What the messages say", arguments: [
    ("[a", ["Unexpected end of input in flow sequence"]),
    ("{a: 1", ["Unexpected end of input in flow mapping"]),
    ("a: 1\n- b", ["Unexpected '-' in block mapping"]),
    ("a: 'b' 'c\nd'", ["Unexpected ''c' after a value"]),
    ("'a'\nb: 1", ["Unexpected 'b' after the document, expected '---'"]),
    ("%YAML 1.2\na", ["Unexpected 'a' after a directive, expected '---'"]),
    ("%YAML 1.2", ["Unexpected end of input after a directive, expected '---'"]),
    ("%a", ["A document cannot begin with '%' without a '---' before it"]),
    ("%FOO bar\n--- a", ["Unknown directive '%FOO' is left out"]),
    ("%YAML 1.3\n--- a", ["YAML 1.3 is read like YAML 1.2"]),
    ("%YAML 2.0\n--- a", ["YAML 2.0 is not supported, so it is read like YAML 1.2"]),
    ("%YAML x\n--- a", ["Expected a version behind '%YAML', such as 1.2"]),
    ("%TAG x\n--- a", ["Expected a handle and a prefix behind '%TAG', such as !e! tag:example.com,2000:"]),
    ("%\n--- a", ["Expected the name of a directive behind '%'"]),
    ("%YAML 1.2\n%YAML 1.2\n--- a", ["'%YAML' can stand only once before a document"]),
    ("%TAG !e! x\n%TAG !e! y\n--- a", ["'%TAG !e!' can stand only once before a document"]),
    ("a: \(String(repeating: "x", count: 40)): 1", ["Unexpected '\(String(repeating: "x", count: 30))' here, expected it on a line of its own"]),
  ])
  func texts(source: String, expected: [String]) {
    #expect(messages(source) == expected)
  }

  @Test("PR-02: 64 levels need no more than a small stack", arguments: ["- ", "- a: ", "[", "[a: ", "{a: "])
  func smallStack(level: String) {
    let source = String(repeating: level, count: 200)
    #expect(onSmallStack { YamlParser().parse(source).diagnostics.errors.contains { $0.code == YamlDiagnosticCode.depthLimitExceeded.rawValue } })
  }

  @Test("Long texts take a time that grows with their length only", arguments: [
    "- a\n", "a: b\n", "- a\n  b\n\n  c\n", "- 'a\n\n  b'\n", "- |\n  a\n\n  b\n", "- [a, {b: c}, 'd']\n", "&a ", "&a\n", "[", "[}", "}", "'", "\"\\q", "- >\n   \n", "a: b: c\n", "a\n\n\n", "a: 1\n - b\n",
    "a          ", "a: |2   x\n", "- a # b\n\n", "- {a\n b\n", ": ", "\n#",
  ])
  func longTexts(part: String) {
    func time(_ count: Int) -> Duration {
      let source = String(repeating: part, count: count)
      return (0..<3).map { _ in computingTime { _ = YamlParser().parse(source) } }.min()!
    }
    // Ten times the text may take 40 times as long. If the time grew with the square of the length, it would be 100 times.
    #expect(time(4_000) < time(400) * 40)
  }
}
