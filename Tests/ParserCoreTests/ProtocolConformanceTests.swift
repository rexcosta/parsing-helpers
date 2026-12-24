import XCTest
import ParserCore

struct MockToken: TokenProtocol, Codable {
    let range: SourceRange
    let literal: String
    let isEOF: Bool
}

struct MockASTNode: ASTNodeProtocol, Codable {
    let range: SourceRange
}

struct MockParseResult: ParseResultProtocol {
    typealias Value = String
    typealias Token = MockToken
    typealias ASTNode = MockASTNode

    let value: String?
    let ast: MockASTNode?
    let tokens: [MockToken]
    let diagnostics: DiagnosticCollection
}

struct MockParser: ParserProtocol {
    typealias Result = MockParseResult

    func parse(_ source: String) -> MockParseResult {
        let eof = MockToken(range: .empty, literal: "", isEOF: true)
        return MockParseResult(
            value: source.isEmpty ? nil : source,
            ast: source.isEmpty ? nil : MockASTNode(range: .empty),
            tokens: [eof],
            diagnostics: DiagnosticCollection()
        )
    }

    func tokenize(_ source: String) -> [MockToken] {
        [MockToken(range: .empty, literal: "", isEOF: true)]
    }
}

/// Streamable but deliberately not a `ParserProtocol`: the streaming contract stands alone.
struct MockStreamer: StreamableParserProtocol {
    func parseStream(_ source: String) -> AsyncStream<String> {
        AsyncStream { continuation in
            for character in source { continuation.yield(String(character)) }
            continuation.finish()
        }
    }
}

final class ProtocolConformanceTests: XCTestCase {

    func test_TOK_tokenProtocol() {
        let token = MockToken(range: .empty, literal: "test", isEOF: false)
        XCTAssertEqual(token.range, SourceRange.empty)
        XCTAssertEqual(token.literal, "test")
        XCTAssertFalse(token.isEOF)
        let token2 = MockToken(range: .empty, literal: "test", isEOF: false)
        XCTAssertEqual(token, token2)
    }

    func test_AST_astNodeProtocol() {
        let node = MockASTNode(range: .empty)
        XCTAssertEqual(node.range, SourceRange.empty)
        let node2 = MockASTNode(range: .empty)
        XCTAssertEqual(node, node2)
    }

    func test_RES_parseResultProtocol() {
        let eof = MockToken(range: .empty, literal: "", isEOF: true)
        let result = MockParseResult(
            value: "hello",
            ast: MockASTNode(range: .empty),
            tokens: [eof],
            diagnostics: DiagnosticCollection()
        )
        XCTAssertEqual(result.value, "hello")
        XCTAssertNotNil(result.ast)
        XCTAssertEqual(result.tokens.count, 1)
        XCTAssertFalse(result.hasErrors)
    }

    func test_RES006_hasErrorsDelegation() {
        let eof = MockToken(range: .empty, literal: "", isEOF: true)
        var diags = DiagnosticCollection()
        diags.append(Diagnostic.error("test", at: .empty))
        let result = MockParseResult(value: nil, ast: nil, tokens: [eof], diagnostics: diags)
        XCTAssertTrue(result.hasErrors)
    }

    func test_RES011_tokensAlwaysHasEOF() {
        let parser = MockParser()
        let result = parser.parse("")
        XCTAssertFalse(result.tokens.isEmpty)
        XCTAssertTrue(result.tokens.last!.isEOF)
    }

    func test_PAR_parserProtocol() {
        let parser = MockParser()
        let result = parser.parse("hello")
        XCTAssertEqual(result.value, "hello")
        XCTAssertFalse(result.hasErrors)
    }

    func test_PAR005_defaultInit() {
        let parser = MockParser()
        XCTAssertNotNil(parser)
    }

    func test_PAR006_stateless() {
        let parser = MockParser()
        let r1 = parser.parse("hello")
        let r2 = parser.parse("hello")
        XCTAssertEqual(r1.value, r2.value)
        XCTAssertEqual(r1.tokens, r2.tokens)
    }

    func test_PAR007_parseNeverThrows() {
        let parser = MockParser()
        let result = parser.parse("test")
        XCTAssertNotNil(result)
    }

    func test_STR_streamableParser_doesNotRequireParserProtocol() async {
        var elements: [String] = []
        for await element in MockStreamer().parseStream("ab") { elements.append(element) }
        XCTAssertEqual(elements, ["a", "b"])
    }
}
