@testable import JsonParser
import ParserCore
import ParserTestUtilities
import Testing

/// What is left of a text with mistakes: one mistake gives one message, and what stands around it stays.
struct JsonRecoveryTests {
  /// The tree in one line: `{a:1 <"b" 2>}` is an object with a member and an error node.
  private func outline(_ node: JsonASTNode, in source: String) -> String {
    let children = node.children.map { outline($0, in: source) }.joined(separator: " ")
    return switch node.kind {
    case .object: "{\(children)}"
    case .array: "[\(children)]"
    case .member(let key): "\(key):\(children)"
    case .error: "<\(node.range.substring(from: source))>"
    default: node.range.substring(from: source)
    }
  }

  /// The value in the form of the outline, so without error nodes
  private func outline(_ value: JsonValue) -> String {
    switch value {
    case .object(let members): "{\(members.map { "\($0.key):\(outline($0.value))" }.joined(separator: " "))}"
    case .array(let elements): "[\(elements.map(outline).joined(separator: " "))]"
    case .string(let text): "\"\(text)\""
    case .number(let number): number == number.rounded() ? "\(Int(number))" : "\(number)"
    case .bool(let flag): "\(flag)"
    case .null: "null"
    }
  }

  private func messages(_ diagnostics: some Sequence<Diagnostic>) -> [String] {
    diagnostics.map { "\($0.range.start.line + 1):\($0.range.start.column + 1) \($0.message)" }
  }

  @Test("DM-05, RQ-4, E2E-06: what cannot be read becomes an error node, and all around it stays", arguments: [
    // The key, the colon or the value
    (#"{"a": tru, "b": 2}"#, #"{<"a": tru> b:2}"#, ["1:7 Invalid literal 'tru'"]),
    (#"{"a" [1, {"c": 2}], "b": 3}"#, #"{<"a" [1, {"c": 2}]> b:3}"#, ["1:6 Expected ':' after object key"]),
    (#"{"a" 1, "b" 2, "c": 3}"#, #"{<"a" 1> <"b" 2> c:3}"#, ["1:6 Expected ':' after object key", "1:13 Expected ':' after object key"]),
    (#"{"a":, "b": 2}"#, #"{<"a":> b:2}"#, ["1:6 Expected value after ':'"]),
    (#"{"a": }"#, #"{<"a":>}"#, ["1:7 Expected value after ':'"]),
    (#"{"a"}"#, #"{<"a">}"#, ["1:5 Expected ':' after object key"]),
    (#"{1: "x", "b": 2}"#, #"{<1: "x"> b:2}"#, ["1:2 Object key must be a string, found '1'"]),
    ("{true: 1, false: 2, null: 3}", "{<true: 1> <false: 2> <null: 3>}", [
      "1:2 Object key must be a string, found 'true'", "1:11 Object key must be a string, found 'false'", "1:21 Object key must be a string, found 'null'",
    ]),
    (#"{[1, 2]: 3, "b": 2}"#, #"{<[1, 2]: 3> b:2}"#, ["1:2 Expected string key in object"]),
    (#"{a: 1, "b": 2}"#, #"{<a: 1> b:2}"#, ["1:2 Invalid literal 'a'"]),
    (#"{"a": 1, b}"#, "{a:1 <b>}", ["1:10 Invalid literal 'b'"]),
    (#"{"a": {"b": 1, "c"}, "d": 2}"#, #"{a:{b:1 <"c">} d:2}"#, ["1:19 Expected ':' after object key"]),
    ("[1, tru, 2]", "[1 <tru> 2]", ["1:5 Invalid literal 'tru'"]),
    ("[tru]", "[<tru>]", ["1:2 Invalid literal 'tru'"]),
    ("[1, tru]", "[1 <tru>]", ["1:5 Invalid literal 'tru'"]),
    ("[+5, 1]", "[<+5> 1]", ["1:2 Leading plus sign not permitted in JSON numbers"]),
    ("[-, 3e, 1]", "[<-> <3e> 1]", ["1:2 Expected digit after minus sign", "1:6 Expected digit in exponent"]),
    // The commas
    (#"{"a": 1,, "b": 2}"#, #"{a:1 <,> b:2}"#, ["1:9 Expected string key in object"]),
    ("[1,, 2]", "[1 <,> 2]", ["1:4 Expected value in array"]),
    ("[, 1]", "[<,> 1]", ["1:2 Expected value in array"]),
    ("[1 2, 3]", "[1 2 3]", ["1:4 Expected ',' or ']' after array element"]),
    (#"{"a": 1 "b": 2, "c": 3}"#, "{a:1 b:2 c:3}", ["1:9 Expected ',' or '}' after object member"]),
    (#"{"a": 1 2, "c": 3}"#, "{a:1 <2> c:3}", ["1:9 Expected ',' or '}' after object member"]),
    (#"["a": 1, "b": 2]"#, #"["a" <: 1> "b" <: 2>]"#, ["1:5 Expected ',' or ']' after array element", "1:13 Expected ',' or ']' after array element"]),
    // The brackets
    ("[1, 2}", "[1 2]", ["1:6 Expected ']' to close array"]),
    ("[1, }", "[1]", ["1:5 Expected ']' to close array"]),
    ("[[{}, 1}, 2]", "[[{} 1] 2]", ["1:8 Expected ']' to close array"]),
    (#"{"a": {"b": 1], "c": 2}"#, "{a:{b:1} c:2}", ["1:14 Expected '}' to close object"]),
    (#"{"a": [1, 2}"#, "{a:[1 2]}", ["1:12 Expected ']' to close array"]),
    (#"[{"a": [[1, 2}, 3]"#, "[{a:[[1 2]]} 3]", ["1:14 Expected ']' to close array"]),
    (#"{"a": [1, "b": 3}"#, #"{a:[1 "b" <: 3>]}"#, ["1:14 Expected ',' or ']' after array element", "1:17 Expected ']' to close array"]),
    ("[1, 2]]", "[1 2]", ["1:7 Unexpected content after top-level value"]),
    ("[[[[", "[[[[]]]]", ["1:5 Expected ']' to close array"]),
    ("[1,", "[1]", ["1:4 Expected ']' to close array"]),
    (#"{"a": 1, "b""#, #"{a:1 <"b">}"#, ["1:13 Expected ':' after object key"]),
    (#"{"a": 1, "b": "#, #"{a:1 <"b":>}"#, ["1:15 Expected value after ':'"]),
    (#"{"a": tr"#, #"{<"a": tr>}"#, ["1:7 Invalid literal 'tr'", "1:9 Expected '}' to close object"]),
    // Signs that stand beside an item
    ("[1, @ 2]", "[1 2]", ["1:5 Unexpected character '@'"]),
    ("[1 @ 2, 3]", "[1 2 3]", ["1:4 Unexpected character '@'"]),
    ("[1 @]", "[1]", ["1:4 Unexpected character '@'"]),
    (#"{"a" @: 1}"#, "{a:1}", ["1:6 Unexpected character '@'"]),
    (#"{"a" @ 1}"#, #"{<"a" @ 1>}"#, ["1:6 Unexpected character '@'"]),
    ("// b\n{\"a\": 1}", "{a:1}", ["1:1 Unexpected character '/'", "1:2 Unexpected character '/'", "1:4 Invalid literal 'b'"]),
    ("{\"a\": 1 /\n, \"b\": 2}", "{a:1 b:2}", ["1:9 Unexpected character '/'"]),
    ("[1] /", "[1]", ["1:5 Unexpected character '/'"]),
    ("[1] / 2", "[1]", ["1:5 Unexpected character '/'"]),
  ])
  func recovery(source: String, tree: String, expected: [String]) throws {
    let result = JsonParser().parse(source), node = try #require(result.ast), value = try #require(result.value)
    #expect(outline(node, in: source) == tree)
    #expect(outline(value) == tree.replacing(#/ ?<[^>]*>/#, with: "").replacing(#/([{\[]) /#) { $0.1 })
    #expect(messages(result.diagnostics) == expected)
    #expect(result.diagnostics.allSatisfy { $0.code != nil && $0.severity == .error })
  }

  @Test("PR-07: a text without any value has one message", arguments: [
    ("tru", "1:1 Invalid literal 'tru'"), ("-", "1:1 Expected digit after minus sign"), ("@", "1:1 Unexpected character '@'"),
    (", 1", "1:1 Unexpected token ','"), ("", "1:1 Empty input"), (" \n", "2:1 Empty input"),
  ])
  func noValue(source: String, message: String) {
    let result = JsonParser().parse(source)
    #expect(result.value == nil && result.ast == nil)
    #expect(messages(result.diagnostics) == [message])
  }

  @Test("PE-04, PF-06: what lies too deep is left out, and the rest is read")
  func tooDeep() throws {
    let levels = JsonParser.maxDepth, open = String(repeating: "[", count: levels - 1), close = String(repeating: "]", count: levels - 1)
    let source = "[\(open){\"a\": [1, [2]]}, 3, []\(close), 4]", result = JsonParser().parse(source)
    #expect(messages(result.diagnostics) == ["1:513 Exceeded maximum nesting depth of 512", "1:533 Exceeded maximum nesting depth of 512"])
    var node = try #require(result.ast), value = try #require(result.value)
    #expect(node.children.count == 2 && node.range.end.offset == source.utf8.count)
    for _ in 1..<levels {
      node = node.children[0]
      if case .array(let elements) = value { value = elements[0] }
    }
    #expect(outline(node, in: source) == #"[<{"a": [1, [2]]}> 3 <[]>]"#)
    #expect(value == .array([.number(3)]))
  }

  @Test("P-06: of several members with the same key, the last one counts that could be read")
  func repeatedKeys() throws {
    let source = #"{"c" 4, "a": 1, "b": 2, "a": 3, "c": 5, "a": [6], "a": tru}"#, result = JsonParser().parse(source)
    #expect(outline(try #require(result.ast), in: source) == #"{<"c" 4> b:2 c:5 a:[6] <"a": tru>}"#)
    #expect(outline(try #require(result.value)) == "{b:2 c:5 a:[6]}")
    #expect(messages(result.diagnostics.filter { $0.severity == .warning }) == ["1:25 Duplicate key 'a'", "1:41 Duplicate key 'a'"])
  }

  @Test("P-18, PR-02, PR-14: what is read, but may not be meant", arguments: [
    ("[1, ]", ["1:3 Trailing comma in array"]), (#"{"a": 1,}"#, ["1:8 Trailing comma in object"]),
    ("1e400", ["1:1 Number '1e400' loses precision when stored as Double (overflow)"]),
    ("-0.01E-400", ["1:1 Number '-0.01E-400' loses precision when stored as Double (underflow)"]), ("0e5", []), ("-0.0E1", []),
  ])
  func hints(source: String, expected: [String]) {
    let result = JsonParser().parse(source)
    #expect(messages(result.diagnostics) == expected)
    #expect(result.diagnostics.allSatisfy { $0.severity != .error })
  }

  @Test("PF-05: the time for an object grows with the number of its keys only", arguments: [1, 2])
  func manyKeys(rounds: Int) throws {
    let count = 50_000, members = (0..<count).map { "\"key \($0)\":\($0)" }.joined(separator: ",")
    let source = "{" + Array(repeating: members, count: rounds).joined(separator: ",") + "}"
    var result = JsonParser().parse("")
    let time = computingTime { result = JsonParser().parse(source) }
    guard case .object(let read) = try #require(result.value) else { Issue.record("no object"); return }
    #expect(read.count == count && read.first?.key == "key 0" && read.last?.key == "key \(count - 1)")
    #expect(result.diagnostics.all.count == (rounds - 1) * count)
    #expect(time < .seconds(2 * rounds))
  }

  @Test("PF-05: wrong brackets in many open ones take no longer than others", arguments: [("[", "},["), ("{\"a\":", "],\"b\":{\"a\":")])
  func wrongBrackets(open: String, wrong: String) {
    let count = 20_000, source = String(repeating: open, count: 500) + String(repeating: wrong, count: count)
    var result = JsonParser().parse("")
    let time = computingTime { result = JsonParser().parse(source) }
    #expect(result.diagnostics.errors.count == count + 1)
    #expect(time < .seconds(1))
  }

  // MARK: - Words and Numbers

  @Test("LR-06, LR-15: a word or number that JSON does not have is one token", arguments: [
    "undefined", "True", "NaN", "-Infinity", "hello_1", "_", "0x1F", "10px", "1.2.3", "192.168.0.1", ".5", "-.5", "-e5", "...", "1e5x", "00f",
  ])
  func words(word: String) {
    let source = "[\(word), 1]", result = JsonParser().parse(source)
    #expect(result.tokens.map(\.literal) == ["[", word, ",", "1", "]", ""])
    #expect(result.tokens[1].kind == .unknown)
    #expect(result.value == .array([.number(1)]))
    #expect(messages(result.diagnostics).last == "1:2 Invalid literal '\(word)'")
  }

  @Test("LR-04: a sign that cannot be seen is named by its number", arguments: ["\u{A0}", "\u{FEFF}", "\u{200B}", "\u{2028}", "\u{1}", "\u{7F}"])
  func invisibleSigns(sign: String) throws {
    let result = JsonParser().parse("[1,\(sign)2]"), number = String(try #require(sign.unicodeScalars.first).value, radix: 16, uppercase: true)
    #expect(result.value == .array([.number(1), .number(2)]))
    #expect(messages(result.diagnostics) == ["1:4 Unexpected character 'U+\(String(repeating: "0", count: 4 - number.count))\(number)'"])
  }

  @Test("LR-03, LR-09: a number with a mistake keeps its value, if it has one", arguments: [("007", 7.0), ("3.", 3), ("3.e1", 30), ("-01.5", -1.5)])
  func brokenNumbers(source: String, number: Double) {
    let result = JsonParser().parse(source)
    #expect(result.value == .number(number))
    #expect(result.diagnostics.count == 1)
  }

  // MARK: - Texts

  @Test("LR-02, LR-07, LR-08: escapes that mean nothing", arguments: [
    (#""\x""#, "x", [#"1:2 Invalid escape sequence '\x'"#]),
    (#""a\é\😀b""#, "aé😀b", [#"1:3 Invalid escape sequence '\é'"#, #"1:6 Invalid escape sequence '\😀'"#]),
    ("\"\\\t\"", "\t", [#"1:2 Invalid escape sequence '\U+0009'"#]),
    ("\"a\r\nb\nc\"", "a\r\nb\nc", ["1:3 Control character U+000D must be escaped in strings", "2:2 Control character U+000A must be escaped in strings"]),
    (#""\ud83d\ud83d\ude00""#, "\u{FFFD}😀", ["1:2 Lone surrogate U+D83D in string"]),
    (#""\ud83d\u0041""#, "\u{FFFD}A", ["1:2 Lone surrogate U+D83D in string"]),
    (#""\u0041\ude00""#, "A\u{FFFD}", ["1:8 Lone surrogate U+DE00 in string"]),
    (#""\ude00\ud83dx""#, "\u{FFFD}\u{FFFD}x", ["1:2 Lone surrogate U+DE00 in string", "1:8 Lone surrogate U+D83D in string"]),
    (#""\ud83d\ndc00""#, "\u{FFFD}\ndc00", ["1:2 Lone surrogate U+D83D in string"]),
    (#""\ud83dxude00""#, "\u{FFFD}xude00", ["1:2 Lone surrogate U+D83D in string"]),
    (#""\ud83d\u12""#, "\u{FFFD}", ["1:2 Lone surrogate U+D83D in string", "1:8 Invalid Unicode escape sequence"]),
  ])
  func escapes(source: String, text: String, expected: [String]) {
    let result = JsonParser().parse(source)
    #expect(result.value == .string(text))
    #expect(messages(result.diagnostics) == expected)
    #expect(result.diagnostics.allSatisfy { !$0.range.substring(from: source).isEmpty })
  }

  @Test("L-18: a line break behind a backslash is a line break", arguments: ["\n", "\r\n", "\r"])
  func escapedLineBreak(lineBreak: String) {
    let source = "[\"a\\\(lineBreak)b\", 1]", result = JsonParser().parse(source)
    #expect(result.value == .array([.string("a\(lineBreak)b"), .number(1)]))
    #expect(result.tokens[3].range.start == SourcePosition(offset: source.utf8.count - 2, line: 1, column: 4))
    #expect(messages(result.diagnostics) == ["1:4 Invalid escape sequence '\\U+000\(lineBreak == "\n" ? "A" : "D")'"])
  }
}
