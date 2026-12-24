import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities

final class JsonParserTests: XCTestCase {

    private let parser = JsonParser()

    // MARK: - Helpers

    private func parse(_ source: String) -> JsonParseResult {
        parser.parse(source)
    }

    // MARK: - P-01: Empty Object

    func test_P01_emptyObject() {
        let result = parse("{}")
        XCTAssertEqual(result.value, .object([]))
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .object)
        XCTAssertEqual(result.ast?.children.count, 0)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-02: Empty Array

    func test_P02_emptyArray() {
        let result = parse("[]")
        XCTAssertEqual(result.value, .array([]))
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .array)
        XCTAssertEqual(result.ast?.children.count, 0)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-03: Simple Object

    func test_P03_simpleObject() {
        let result = parse(#"{"key": "value"}"#)
        XCTAssertEqual(result.value, .object([(key: "key", value: .string("value"))]))
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .object)
        XCTAssertEqual(result.ast?.children.count, 1)
        XCTAssertEqual(result.ast?.children.first?.kind, .member(key: "key"))
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-04: Multi-Key Object

    func test_P04_multiKeyObject() {
        let result = parse(#"{"a": 1, "b": 2, "c": 3}"#)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(pairs.count, 3)
        XCTAssertEqual(pairs[0].key, "a")
        XCTAssertEqual(pairs[0].value, .number(1))
        XCTAssertEqual(pairs[1].key, "b")
        XCTAssertEqual(pairs[1].value, .number(2))
        XCTAssertEqual(pairs[2].key, "c")
        XCTAssertEqual(pairs[2].value, .number(3))
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-05: Nested Structure

    func test_P05_nestedStructure() {
        let result = parse(#"{"outer": {"inner": [1, 2, 3]}}"#)
        guard case .object(let outer) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(outer.count, 1)
        XCTAssertEqual(outer[0].key, "outer")
        guard case .object(let inner) = outer[0].value else {
            XCTFail("Expected nested object"); return
        }
        XCTAssertEqual(inner[0].key, "inner")
        XCTAssertEqual(inner[0].value, .array([.number(1), .number(2), .number(3)]))
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-06: Duplicate Keys (Last-Wins + Warning)

    func test_P06_duplicateKeys() {
        let result = parse(#"{"a": 1, "a": 2}"#)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        // Last-wins: should have single entry with value 2
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].key, "a")
        XCTAssertEqual(pairs[0].value, .number(2))
        // Should have duplicate key warning
        assertDiagnostic(result.diagnostics, severity: .warning, code: JsonDiagnosticCode.duplicateKey.rawValue, messageContaining: "Duplicate key")
    }

    // MARK: - P-07: Arrays

    func test_P07_arrays() {
        let result = parse("[1, 2, 3]")
        XCTAssertEqual(result.value, .array([.number(1), .number(2), .number(3)]))
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .array)
        XCTAssertEqual(result.ast?.children.count, 3)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-08: All Value Types

    func test_P08_allValueTypes() {
        let result = parse(#"{"s": "hello", "n": 42, "b": true, "f": false, "nil": null, "a": [1], "o": {}}"#)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(pairs.count, 7)
        XCTAssertEqual(pairs[0].value, .string("hello"))
        XCTAssertEqual(pairs[1].value, .number(42))
        XCTAssertEqual(pairs[2].value, .bool(true))
        XCTAssertEqual(pairs[3].value, .bool(false))
        XCTAssertEqual(pairs[4].value, .null)
        XCTAssertEqual(pairs[5].value, .array([.number(1)]))
        XCTAssertEqual(pairs[6].value, .object([]))
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-09: Nested Arrays

    func test_P09_nestedArrays() {
        let result = parse("[[1, 2], [3, 4]]")
        XCTAssertEqual(result.value, .array([
            .array([.number(1), .number(2)]),
            .array([.number(3), .number(4)])
        ]))
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-10: Standalone String Value

    func test_P10_standaloneString() {
        let result = parse(#""hello""#)
        XCTAssertEqual(result.value, .string("hello"))
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .string)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-11: Standalone Integer

    func test_P11_standaloneInteger() {
        let result = parse("42")
        XCTAssertEqual(result.value, .number(42))
        XCTAssertEqual(result.ast?.kind, .number)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-12: Standalone Decimal

    func test_P12_standaloneDecimal() {
        let result = parse("3.14")
        XCTAssertEqual(result.value, .number(3.14))
        XCTAssertEqual(result.ast?.kind, .number)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-13: Standalone Bool True

    func test_P13_standaloneBoolTrue() {
        let result = parse("true")
        XCTAssertEqual(result.value, .bool(true))
        XCTAssertEqual(result.ast?.kind, .bool)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-14: Standalone Bool False

    func test_P14_standaloneBoolFalse() {
        let result = parse("false")
        XCTAssertEqual(result.value, .bool(false))
        XCTAssertEqual(result.ast?.kind, .bool)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-15: Standalone Null

    func test_P15_standaloneNull() {
        let result = parse("null")
        XCTAssertEqual(result.value, .null)
        XCTAssertEqual(result.ast?.kind, .null)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - P-16: AST Ranges

    func test_P16_astRanges() {
        let source = #"{"key": 42}"#
        let result = parse(source)
        XCTAssertNotNil(result.ast)

        // Object range should span entire input
        XCTAssertEqual(result.ast?.range.start.offset, 0)
        XCTAssertEqual(result.ast?.range.end.offset, source.utf8.count)

        // Member child
        let member = result.ast?.children.first
        XCTAssertNotNil(member)
        XCTAssertEqual(member?.kind, .member(key: "key"))

        // Value node inside member
        let valueNode = member?.children.first
        XCTAssertNotNil(valueNode)
        XCTAssertEqual(valueNode?.kind, .number)
        // Number "42" at offset 8..10
        XCTAssertEqual(valueNode?.range.start.offset, 8)
        XCTAssertEqual(valueNode?.range.end.offset, 10)
    }

    // MARK: - P-17: Object Preserves Key Order

    func test_P17_objectPreservesKeyOrder() {
        let result = parse(#"{"z": 1, "a": 2, "m": 3}"#)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(pairs.map(\.key), ["z", "a", "m"])
    }

    // MARK: - P-18: Precision Loss

    func test_P18_precisionLossOverflow() {
        // Very large number that overflows to infinity
        let result = parse("1e999")
        XCTAssertNotNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .info, code: JsonDiagnosticCode.precisionLoss.rawValue, messageContaining: "precision")
    }

    func test_P18_precisionLossUnderflow() {
        // Very small number that underflows to 0
        let result = parse("1e-999")
        XCTAssertNotNil(result.value)
        if case .number(let v) = result.value {
            XCTAssertEqual(v, 0.0)
        }
        assertDiagnostic(result.diagnostics, severity: .info, code: JsonDiagnosticCode.precisionLoss.rawValue, messageContaining: "precision")
    }

    func test_P18_noPrecisionLossForZero() {
        // Actual zero should not trigger precision loss
        let result = parse("0")
        XCTAssertEqual(result.value, .number(0))
        XCTAssertFalse(result.diagnostics.all.contains { $0.code == JsonDiagnosticCode.precisionLoss.rawValue })
    }

    func test_P18_noPrecisionLossForNegativeZero() {
        let result = parse("-0")
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.diagnostics.all.contains { $0.code == JsonDiagnosticCode.precisionLoss.rawValue })
    }

    func test_P18_noPrecisionLossForZeroPointZero() {
        let result = parse("0.0")
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.diagnostics.all.contains { $0.code == JsonDiagnosticCode.precisionLoss.rawValue })
    }

    // MARK: - PE-01: Empty Input

    func test_PE01_emptyInput() {
        let result = parse("")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.emptyInput.rawValue, messageContaining: "Empty")
    }

    // MARK: - PE-02: Whitespace Only

    func test_PE02_whitespaceOnly() {
        let result = parse("   \t  \n  ")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.emptyInput.rawValue, messageContaining: "Empty")
    }

    // MARK: - PE-03: 100-Level Nesting Succeeds

    func test_PE03_100LevelNesting() {
        let open = String(repeating: "[", count: 100)
        let close = String(repeating: "]", count: 100)
        let result = parse(open + close)
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.diagnostics.hasErrors)
    }

    // MARK: - PE-04: 513-Level Nesting Fails

    func test_PE04_513LevelNesting() {
        let open = String(repeating: "[", count: 513)
        let close = String(repeating: "]", count: 513)
        let result = parse(open + close)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.depthLimitExceeded.rawValue, messageContaining: "nesting depth")
    }

    // MARK: - PE-05: 1000-Element Array

    func test_PE05_1000ElementArray() {
        let elements = (0..<1000).map { String($0) }.joined(separator: ",")
        let result = parse("[\(elements)]")
        XCTAssertNotNil(result.value)
        guard case .array(let arr) = result.value else {
            XCTFail("Expected array"); return
        }
        XCTAssertEqual(arr.count, 1000)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - PE-06: Nested Objects (100 levels)

    func test_PE06_nestedObjects100() {
        var source = ""
        for i in 0..<100 {
            source += "{\"k\(i)\":"
        }
        source += "null"
        for _ in 0..<100 {
            source += "}"
        }
        let result = parse(source)
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.diagnostics.hasErrors)
    }

    // MARK: - PE-07: Unicode Keys

    func test_PE07_unicodeKeys() {
        let result = parse(#"{"\u00e9": 1, "\u00fc": 2}"#)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(pairs.count, 2)
        XCTAssertEqual(pairs[0].key, "\u{00e9}")
        XCTAssertEqual(pairs[1].key, "\u{00fc}")
        assertNoErrors(result.diagnostics)
    }

    // MARK: - PE-08: Standalone Null

    func test_PE08_standaloneNull() {
        let result = parse("null")
        XCTAssertEqual(result.value, .null)
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.ast?.kind, .null)
        assertNoErrors(result.diagnostics)
    }

    // MARK: - PE-09: Tokens Populated

    func test_PE09_tokensPopulated() {
        let result = parse(#"{"key": "value"}"#)
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertTrue(result.tokens.last?.isEOF == true)
    }

    // MARK: - PR-01: Trailing Content

    func test_PR01_trailingContent() {
        let result = parse("{} []")
        XCTAssertNotNil(result.value)
        XCTAssertEqual(result.value, .object([]))
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.trailingContent.rawValue, messageContaining: "content")
    }

    // MARK: - PR-02: Trailing Comma in Object

    func test_PR02_trailingCommaObject() {
        let result = parse(#"{"a": 1,}"#)
        XCTAssertNotNil(result.value)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object"); return
        }
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(pairs[0].key, "a")
        XCTAssertEqual(pairs[0].value, .number(1))
        assertDiagnostic(result.diagnostics, severity: .warning, code: JsonDiagnosticCode.trailingComma.rawValue, messageContaining: "Trailing comma")
    }

    // MARK: - PR-03: Trailing Comma in Array

    func test_PR03_trailingCommaArray() {
        let result = parse("[1, 2, 3,]")
        XCTAssertNotNil(result.value)
        XCTAssertEqual(result.value, .array([.number(1), .number(2), .number(3)]))
        assertDiagnostic(result.diagnostics, severity: .warning, code: JsonDiagnosticCode.trailingComma.rawValue, messageContaining: "Trailing comma")
    }

    // MARK: - PR-04: Missing Colon

    func test_PR04_missingColon() {
        let result = parse(#"{"a" 1}"#)
        XCTAssertNotNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedColon.rawValue, messageContaining: ":")
    }

    // MARK: - PR-05: Missing Value After Colon

    func test_PR05_missingValue() {
        let result = parse(#"{"a":,"b": 2}"#)
        XCTAssertNotNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedValue.rawValue, messageContaining: "value")
    }

    // MARK: - PR-06: Multiple Missing Colons

    func test_PR06_multipleMissingColons() {
        let result = parse(#"{"a" 1, "b" 2}"#)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedColon.rawValue, messageContaining: ":")
    }

    // MARK: - PR-07: Unexpected First Token (Right Brace)

    func test_PR07_unexpectedFirstTokenRightBrace() {
        let result = parse("}")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.diagnostics.hasErrors)
    }

    // MARK: - PR-08: Unexpected First Token (Comma)

    func test_PR08_unexpectedFirstTokenComma() {
        let result = parse(",")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.diagnostics.hasErrors)
    }

    // MARK: - PR-09: Unexpected First Token (Colon)

    func test_PR09_unexpectedFirstTokenColon() {
        let result = parse(":")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.diagnostics.hasErrors)
    }

    // MARK: - PR-10: Unclosed Object

    func test_PR10_unclosedObject() {
        let result = parse(#"{"a": 1"#)
        XCTAssertNotNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedClosingBrace.rawValue, messageContaining: "}")
    }

    // MARK: - PR-11: Unclosed Array

    func test_PR11_unclosedArray() {
        let result = parse("[1, 2")
        XCTAssertNotNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedClosingBracket.rawValue, messageContaining: "]")
    }

    // MARK: - PR-12: Error Position Accuracy

    func test_PR12_errorPositionAccuracy() {
        let result = parse(#"{"a" 1}"#)
        let colonErrors = result.diagnostics.errors.filter { $0.code == JsonDiagnosticCode.expectedColon.rawValue }
        XCTAssertFalse(colonErrors.isEmpty, "Should have expectedColon error")
        // The error should point at the token after "a" which is "1"
        if let err = colonErrors.first {
            XCTAssertGreaterThan(err.range.start.offset, 0)
        }
    }

    // MARK: - PR-13: Trailing Comma Severity

    func test_PR13_trailingCommaSeverity() {
        let result = parse("[1,]")
        let trailingCommaWarnings = result.diagnostics.all.filter {
            $0.code == JsonDiagnosticCode.trailingComma.rawValue
        }
        XCTAssertFalse(trailingCommaWarnings.isEmpty)
        for diag in trailingCommaWarnings {
            XCTAssertEqual(diag.severity, .warning, "Trailing comma should be a warning, not error")
        }
    }

    // MARK: - PR-14: Missing Value in Array

    func test_PR14_missingValueInArray() {
        let result = parse("[1,,2]")
        XCTAssertNotNil(result.value)
        XCTAssertEqual(result.value, .array([.number(1), .number(2)]))
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.expectedValue.rawValue, messageContaining: "value")
    }

    // MARK: - PR-15: Non-String Key

    func test_PR15_nonStringKey() {
        let result = parse(#"{1: "value"}"#)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.nonStringKey.rawValue, messageContaining: "key")
    }

    // MARK: - PR-16: Right Bracket as First Token

    func test_PR16_unexpectedFirstTokenRightBracket() {
        let result = parse("]")
        XCTAssertNil(result.value)
        XCTAssertNil(result.ast)
        XCTAssertTrue(result.diagnostics.hasErrors)
    }

    // MARK: - AS-01: Parse Returns ParseResult

    func test_AS01_parseReturnsParseResult() {
        let result: JsonParseResult = parser.parse("{}")
        // Verify it conforms to ParseResultProtocol
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.tokens.isEmpty)
        _ = result.diagnostics
    }

    // MARK: - AS-02: Tokenize Returns Tokens

    func test_AS02_tokenizeReturnsTokens() {
        let tokens = parser.tokenize("{}")
        XCTAssertFalse(tokens.isEmpty)
        XCTAssertEqual(tokens.first?.kind, .leftBrace)
        XCTAssertTrue(tokens.last?.isEOF == true)
    }

    // MARK: - AS-03: ParseFile Throws on Missing File

    func test_AS03_parseFileThrows() {
        let url = URL(fileURLWithPath: "/nonexistent/path/file.json")
        XCTAssertThrowsError(try parser.parseFile(at: url))
    }

    // MARK: - AS-04: Default Init

    func test_AS04_defaultInit() {
        let p = JsonParser()
        let result = p.parse("{}")
        XCTAssertNotNil(result.value)
    }

    // MARK: - AS-05: Stateless

    func test_AS05_stateless() {
        let result1 = parser.parse(#"{"a": 1}"#)
        let result2 = parser.parse("[1, 2, 3]")
        // Each call is independent
        XCTAssertNotNil(result1.value)
        XCTAssertNotNil(result2.value)
        guard case .object = result1.value else {
            XCTFail("Expected object from first parse"); return
        }
        guard case .array = result2.value else {
            XCTFail("Expected array from second parse"); return
        }
    }

    // MARK: - AS-06: Never Throws

    func test_AS06_neverThrows() {
        // These should all return results without throwing, even for garbage input
        let inputs = [
            "",
            "!!!",
            "{invalid}",
            "[,,,]",
            "}",
            ":",
            ","
        ]
        for input in inputs {
            let result = parser.parse(input)
            // Should have diagnostics, not throw
            _ = result.diagnostics
        }
    }

    // MARK: - AS-07: HasErrors Aggregation

    func test_AS07_hasErrorsAggregation() {
        let goodResult = parser.parse("{}")
        XCTAssertFalse(goodResult.hasErrors)

        let badResult = parser.parse("")
        XCTAssertTrue(badResult.hasErrors)
    }

    // MARK: - AS-08: Tokens Always Populated

    func test_AS08_tokensAlwaysPopulated() {
        let result1 = parser.parse("{}")
        XCTAssertFalse(result1.tokens.isEmpty)

        let result2 = parser.parse("")
        XCTAssertFalse(result2.tokens.isEmpty)

        let result3 = parser.parse("invalid")
        XCTAssertFalse(result3.tokens.isEmpty)
    }

    // MARK: - AS-09: Sendable

    func test_AS09_sendable() {
        // JsonParser conforms to Sendable - test by using from different context
        let p: any Sendable = parser
        XCTAssertNotNil(p)
    }
}
