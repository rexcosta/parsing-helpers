import XCTest
import Foundation
import ParserCore
@testable import MarkdownParser

/// AC-API-001 through AC-API-006: Public API behavior tests.
final class MarkdownAPIACTests: XCTestCase {

    private let parser = MarkdownParser()

    // MARK: - AC-API-001

    /// `parse(_ source:)` accepts a `String` and returns `[MarkdownBlock]` synchronously.
    func test_AC_API_001_parseAcceptsStringReturnsBlocks() {
        let result: [MarkdownBlock] = parser.parse("Hello world")
        XCTAssertFalse(result.isEmpty, "AC-API-001: parse(_:) must return a non-empty array for non-empty input")
        XCTAssertEqual(result, [.paragraph([.text("Hello world")])])
    }

    // MARK: - AC-API-002

    /// `parseStream(_ source:)` accepts a `String` and returns an `AsyncStream<MarkdownBlock>`.
    func test_AC_API_002_parseStreamReturnsAsyncStream() async {
        let source = "# Title\n\nHello"
        var blocks: [MarkdownBlock] = []
        for await block in parser.parseStream(source) {
            blocks.append(block)
        }
        XCTAssertFalse(blocks.isEmpty, "AC-API-002: parseStream(_:) must yield at least one block")
    }

    // MARK: - AC-API-003

    /// Both `parse()` and `parseStream()` produce the same sequence of tokens for identical input.
    func test_AC_API_003_parseAndStreamProduceSameSequence() async {
        let source = "# Title\n\nA paragraph.\n\n- Item 1\n- Item 2\n\n> Quote\n\n---"
        let parseResult = parser.parse(source)
        var streamResult: [MarkdownBlock] = []
        for await block in parser.parseStream(source) {
            streamResult.append(block)
        }
        XCTAssertEqual(parseResult, streamResult,
                       "AC-API-003: parse() and parseStream() must produce identical sequences")
    }

    // MARK: - AC-API-004

    /// `parseStream()` yields each token individually as it is parsed, then finishes the stream.
    func test_AC_API_004_parseStreamYieldsIndividually() async {
        let source = "# Title\n\nParagraph\n\n- Item"
        var count = 0
        for await _ in parser.parseStream(source) {
            count += 1
        }
        XCTAssertGreaterThan(count, 1,
                             "AC-API-004: parseStream must yield multiple tokens for multi-block input")
    }

    // MARK: - AC-API-005

    /// `MarkdownParser` can be instantiated with no arguments via `init()`.
    func test_AC_API_005_initNoArguments() {
        let p = MarkdownParser()
        let result = p.parse("test")
        XCTAssertFalse(result.isEmpty, "AC-API-005: Parser created with init() must be functional")
    }

    // MARK: - AC-API-006

    /// `parseInline(_ text:)` is publicly accessible and returns `[InlineContent]` for a given string.
    func test_AC_API_006_parseInlinePubliclyAccessible() {
        let result: [InlineContent] = parser.parseInline("**bold** text")
        XCTAssertEqual(result, [.bold([.text("bold")]), .text(" text")],
                       "AC-API-006: parseInline must parse inline formatting")
    }

    // MARK: - Protocol conformance

    func test_markdownParser_conformsToStreamableParserProtocol() async {
        let source = "# Title\n\nBody"
        let blocks = await collect(MarkdownParser(), source)
        XCTAssertEqual(blocks, MarkdownParser().parse(source))
        let empty = await collect(MarkdownParser(), "")
        XCTAssertEqual(empty, MarkdownParser().parse(""))
    }
}

private func collect<P: StreamableParserProtocol>(_ parser: P, _ source: String) async -> [P.StreamElement] {
  var elements: [P.StreamElement] = []
  for await element in parser.parseStream(source) { elements.append(element) }
  return elements
}
