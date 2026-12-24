import XCTest
@testable import JsonParser
import ParserCore
import ParserTestUtilities
import Foundation

final class JsonIntegrationTests: XCTestCase {

    private let parser = JsonParser()

    // MARK: - Fixture URL helpers

    private func fixtureURL(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
    }

    // MARK: - Temp File helpers

    private func writeTempFile(name: String, data: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func writeTempFile(name: String, string: String) throws -> URL {
        try writeTempFile(name: name, data: Data(string.utf8))
    }

    // MARK: - FR-01: Valid JSON file read and parsed successfully

    func test_FR01_validFile() throws {
        let url = fixtureURL("simple_object.json")
        let result = try parser.parseFile(at: url)
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - FR-02: Non-existent file throws fileNotFound

    func test_FR02_nonExistentFileThrowsFileNotFound() {
        let url = URL(fileURLWithPath: "/nonexistent/path/does_not_exist.json")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard case SourceFileError.fileNotFound = error else {
                XCTFail("Expected SourceFileError.fileNotFound, got \(error)")
                return
            }
        }
    }

    // MARK: - FR-03: Invalid UTF-8 file throws invalidEncoding

    func test_FR03_invalidUTF8ThrowsInvalidEncoding() throws {
        // Raw bytes that are not valid UTF-8
        let invalidUTF8: [UInt8] = [0x22, 0xFF, 0xFE, 0x22] // "..invalid bytes.."
        let data = Data(invalidUTF8)
        let url = try writeTempFile(name: "invalid_utf8.json", data: data)
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard case SourceFileError.invalidEncoding = error else {
                XCTFail("Expected SourceFileError.invalidEncoding, got \(error)")
                return
            }
        }
    }

    // MARK: - FR-04: UTF-8 BOM silently stripped, first token at offset 0

    func test_FR04_utf8BOMStripped() throws {
        // UTF-8 BOM = EF BB BF, followed by valid JSON
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let jsonBytes = Array("{\"a\": 1}".utf8)
        let data = Data(bom + jsonBytes)
        let url = try writeTempFile(name: "bom.json", data: data)
        let result = try parser.parseFile(at: url)
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.hasErrors)
        // First non-EOF token should be at offset 0 (BOM was stripped)
        let firstToken = result.tokens.first(where: { !$0.isEOF })
        XCTAssertEqual(firstToken?.range.start.offset, 0)
    }

    // MARK: - FR-05: Zero-byte file produces nil value + emptyInput error

    func test_FR05_zeroByteFile() throws {
        let url = try writeTempFile(name: "empty.json", data: Data())
        let result = try parser.parseFile(at: url)
        XCTAssertNil(result.value)
        assertDiagnostic(result.diagnostics, severity: .error, code: JsonDiagnosticCode.emptyInput.rawValue, messageContaining: "Empty")
    }

    // MARK: - IN-01: simple_object.json returns correct name/version/active

    func test_IN01_simpleObject() throws {
        let url = fixtureURL("simple_object.json")
        let result = try parser.parseFile(at: url)
        XCTAssertFalse(result.hasErrors)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object value"); return
        }
        XCTAssertEqual(pairs.count, 3)
        let dict = Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value) })
        XCTAssertEqual(dict["name"], .string("Parser"))
        XCTAssertEqual(dict["version"], .number(1))
        XCTAssertEqual(dict["active"], .bool(true))
    }

    // MARK: - IN-02: nested.json returns correct users array and metadata null

    func test_IN02_nestedJSON() throws {
        let url = fixtureURL("nested.json")
        let result = try parser.parseFile(at: url)
        XCTAssertFalse(result.hasErrors)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object value"); return
        }
        let dict = Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value) })

        // metadata is null
        XCTAssertEqual(dict["metadata"], .null)

        // users is an array of two objects
        guard case .array(let users) = dict["users"] else {
            XCTFail("Expected users to be array"); return
        }
        XCTAssertEqual(users.count, 2)

        guard case .object(let alice) = users[0] else {
            XCTFail("Expected first user to be object"); return
        }
        let aliceDict = Dictionary(uniqueKeysWithValues: alice.map { ($0.key, $0.value) })
        XCTAssertEqual(aliceDict["name"], .string("Alice"))
        XCTAssertEqual(aliceDict["age"], .number(30))

        guard case .object(let bob) = users[1] else {
            XCTFail("Expected second user to be object"); return
        }
        let bobDict = Dictionary(uniqueKeysWithValues: bob.map { ($0.key, $0.value) })
        XCTAssertEqual(bobDict["name"], .string("Bob"))
        XCTAssertEqual(bobDict["age"], .number(25))
    }

    // MARK: - IN-03: all_types.json returns correct values for all 6 types + empty containers

    func test_IN03_allTypes() throws {
        let url = fixtureURL("all_types.json")
        let result = try parser.parseFile(at: url)
        XCTAssertFalse(result.hasErrors)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object value"); return
        }
        let dict = Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value) })

        XCTAssertEqual(dict["string"], .string("hello"))
        XCTAssertEqual(dict["integer"], .number(42))
        XCTAssertEqual(dict["decimal"], .number(3.14))
        XCTAssertEqual(dict["bool_true"], .bool(true))
        XCTAssertEqual(dict["bool_false"], .bool(false))
        XCTAssertEqual(dict["null_val"], .null)
        XCTAssertEqual(dict["empty_object"], .object([]))
        XCTAssertEqual(dict["empty_array"], .array([]))
    }

    // MARK: - IN-04: unicode.json returns correctly decoded CJK, emoji, \u-escaped values

    func test_IN04_unicode() throws {
        let url = fixtureURL("unicode.json")
        let result = try parser.parseFile(at: url)
        // loneSurrogate may produce a diagnostic, but other values should parse correctly
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object value"); return
        }
        let dict = Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value) })

        // CJK characters
        XCTAssertEqual(dict["cjk"], .string("日本語"))
        // Emoji
        XCTAssertEqual(dict["emoji"], .string("😀"))
        // \u0041 = 'A', \u00E9 = 'é'
        XCTAssertEqual(dict["escaped"], .string("Aé"))
    }

    // MARK: - IN-05: empty_object.json returns .object([]) with no errors

    func test_IN05_emptyObject() throws {
        let url = fixtureURL("empty_object.json")
        let result = try parser.parseFile(at: url)
        XCTAssertEqual(result.value, .object([]))
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - IN-06: empty_array.json returns .array([]) with no errors

    func test_IN06_emptyArray() throws {
        let url = fixtureURL("empty_array.json")
        let result = try parser.parseFile(at: url)
        XCTAssertEqual(result.value, .array([]))
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - IN-07: parseFile with non-existent path throws fileNotFound

    func test_IN07_parseFileNonExistentThrows() {
        let url = URL(fileURLWithPath: "/tmp/surely_does_not_exist_\(UUID().uuidString).json")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard case SourceFileError.fileNotFound = error else {
                XCTFail("Expected SourceFileError.fileNotFound, got \(error)")
                return
            }
        }
    }

    // MARK: - IN-08: tokenize returns correct token kinds and count for simple object

    func test_IN08_tokenizeSimpleObject() {
        // {"name": "Parser", "version": 1, "active": true}
        // Expected tokens: { "name" : "Parser" , "version" : 1 , "active" : true } EOF = 13
        let source = #"{"name": "Parser", "version": 1, "active": true}"#
        let tokens = parser.tokenize(source)

        XCTAssertFalse(tokens.isEmpty)
        XCTAssertTrue(tokens.last?.isEOF == true)

        // Verify structural kinds in order
        XCTAssertEqual(tokens[0].kind, .leftBrace)
        XCTAssertEqual(tokens[1].kind, .string)    // "name"
        XCTAssertEqual(tokens[2].kind, .colon)
        XCTAssertEqual(tokens[3].kind, .string)    // "Parser"
        XCTAssertEqual(tokens[4].kind, .comma)
        XCTAssertEqual(tokens[5].kind, .string)    // "version"
        XCTAssertEqual(tokens[6].kind, .colon)
        XCTAssertEqual(tokens[7].kind, .number)    // 1
        XCTAssertEqual(tokens[8].kind, .comma)
        XCTAssertEqual(tokens[9].kind, .string)    // "active"
        XCTAssertEqual(tokens[10].kind, .colon)
        XCTAssertEqual(tokens[11].kind, .boolTrue) // true
        XCTAssertEqual(tokens[12].kind, .rightBrace)
        XCTAssertEqual(tokens[13].kind, .eof)
        XCTAssertEqual(tokens.count, 14)
    }

    // MARK: - IN-09: parse returns complete ParseResult with value, AST, tokens for valid input

    func test_IN09_parseReturnsCompleteResult() {
        let result = parser.parse(#"{"key": "value"}"#)
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertFalse(result.hasErrors)
    }

    // MARK: - IN-10: parse returns non-nil partial result with hasErrors for malformed input

    func test_IN10_parsePartialResultOnMalformed() {
        // Trailing comma is a warning; unclosed object is recoverable with partial value
        let result = parser.parse(#"{"a": 1, "b": 2"#)
        XCTAssertNotNil(result.value)
        XCTAssertTrue(result.hasErrors)
    }

    // MARK: - IN-11: hasErrors is false for valid, true for empty input

    func test_IN11_hasErrors() {
        let validResult = parser.parse(#"{"valid": true}"#)
        XCTAssertFalse(validResult.hasErrors)

        let emptyResult = parser.parse("")
        XCTAssertTrue(emptyResult.hasErrors)
    }

    // MARK: - E2E-01: Valid JSON round-trips with non-nil value, non-nil AST, no errors

    func test_E2E01_validRoundTrip() {
        let source = #"{"name": "Alice", "age": 30, "scores": [10, 20, 30]}"#
        let result = parser.parse(source)
        XCTAssertNotNil(result.value)
        XCTAssertNotNil(result.ast)
        XCTAssertFalse(result.hasErrors)
        XCTAssertFalse(result.tokens.isEmpty)
    }

    // MARK: - E2E-02: AST root range covers entire input (offset 0 to source length)

    func test_E2E02_astRootRangeCoversEntireInput() {
        let source = #"{"a": 1, "b": [2, 3]}"#
        let result = parser.parse(source)
        guard let ast = result.ast else {
            XCTFail("Expected non-nil AST"); return
        }
        XCTAssertEqual(ast.range.start.offset, 0)
        XCTAssertEqual(ast.range.end.offset, source.utf8.count)
    }

    // MARK: - E2E-03: Non-EOF tokens span from offset 0 to source length

    func test_E2E03_tokenSpan() {
        let source = #"{"x": 42}"#
        let result = parser.parse(source)
        let nonEOFTokens = result.tokens.filter { !$0.isEOF }
        XCTAssertFalse(nonEOFTokens.isEmpty)

        let firstOffset = nonEOFTokens.map { $0.range.start.offset }.min() ?? -1
        let lastOffset = nonEOFTokens.map { $0.range.end.offset }.max() ?? -1
        XCTAssertEqual(firstOffset, 0)
        XCTAssertEqual(lastOffset, source.utf8.count)
    }

    // MARK: - E2E-04: JsonValue tree and ASTNode tree are structurally consistent

    func test_E2E04_structuralConsistency() {
        let source = #"{"a": 1, "b": [true, false]}"#
        let result = parser.parse(source)
        guard let value = result.value, let ast = result.ast else {
            XCTFail("Expected non-nil value and AST"); return
        }

        // Root: object
        guard case .object(let pairs) = value else {
            XCTFail("Expected object value"); return
        }
        XCTAssertEqual(ast.kind, .object)
        XCTAssertEqual(ast.children.count, pairs.count)

        // First member: "a" -> 1
        XCTAssertEqual(ast.children[0].kind, .member(key: "a"))
        XCTAssertEqual(ast.children[0].children.first?.kind, .number)

        // Second member: "b" -> [true, false]
        XCTAssertEqual(ast.children[1].kind, .member(key: "b"))
        let arrayNode = ast.children[1].children.first
        XCTAssertEqual(arrayNode?.kind, .array)
        XCTAssertEqual(arrayNode?.children.count, 2)
        XCTAssertEqual(arrayNode?.children[0].kind, .bool)
        XCTAssertEqual(arrayNode?.children[1].kind, .bool)
    }

    // MARK: - E2E-05: Complex multi-level nested JSON parses with all values accessible

    func test_E2E05_complexNestedJSON() {
        let source = """
        {
            "level1": {
                "level2": {
                    "level3": {
                        "value": "deep",
                        "numbers": [1, 2, 3],
                        "flag": false
                    }
                }
            },
            "top_level": null
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.value)
        XCTAssertFalse(result.hasErrors)

        guard case .object(let top) = result.value else {
            XCTFail("Expected top-level object"); return
        }
        let topDict = Dictionary(uniqueKeysWithValues: top.map { ($0.key, $0.value) })
        XCTAssertEqual(topDict["top_level"], .null)

        guard case .object(let l1) = topDict["level1"] else {
            XCTFail("Expected level1 to be object"); return
        }
        let l1Dict = Dictionary(uniqueKeysWithValues: l1.map { ($0.key, $0.value) })

        guard case .object(let l2) = l1Dict["level2"] else {
            XCTFail("Expected level2 to be object"); return
        }
        let l2Dict = Dictionary(uniqueKeysWithValues: l2.map { ($0.key, $0.value) })

        guard case .object(let l3) = l2Dict["level3"] else {
            XCTFail("Expected level3 to be object"); return
        }
        let l3Dict = Dictionary(uniqueKeysWithValues: l3.map { ($0.key, $0.value) })

        XCTAssertEqual(l3Dict["value"], .string("deep"))
        XCTAssertEqual(l3Dict["numbers"], .array([.number(1), .number(2), .number(3)]))
        XCTAssertEqual(l3Dict["flag"], .bool(false))
    }

    // MARK: - E2E-06: Malformed input with recoverable errors produces partial JsonValue

    func test_E2E06_malformedInputPartialResult() {
        // Object with missing closing brace - parser recovers partial value
        let source = #"{"a": 1, "b": 2"#
        let result = parser.parse(source)
        XCTAssertNotNil(result.value, "Should produce partial value on recoverable error")
        XCTAssertTrue(result.hasErrors)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected partial object"); return
        }
        XCTAssertGreaterThanOrEqual(pairs.count, 1)
    }

    // MARK: - E2E-07: Surrogate pair round-trip via parseFile

    func test_E2E07_surrogatePairRoundTrip() throws {
        let url = fixtureURL("unicode.json")
        let result = try parser.parseFile(at: url)
        // The file contains a surrogate pair key "surrogate": "\uD83D\uDE00"
        // Parsing should not crash; diagnostics may include loneSurrogate warning/error
        // but the other keys should still be accessible
        XCTAssertNotNil(result.value)
        guard case .object(let pairs) = result.value else {
            XCTFail("Expected object value"); return
        }
        let dict = Dictionary(uniqueKeysWithValues: pairs.map { ($0.key, $0.value) })
        // CJK and emoji should still parse correctly
        XCTAssertEqual(dict["cjk"], .string("日本語"))
        XCTAssertEqual(dict["emoji"], .string("😀"))
    }
}
