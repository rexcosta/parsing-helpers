import XCTest
import Foundation
import ParserTestUtilities
@testable import MarkdownParser

/// All AC-ERR tests: Error handling / graceful degradation acceptance criteria.
final class MarkdownErrorACTests: XCTestCase {

    private let parser = MarkdownParser()

    // MARK: - AC-ERR-001

    /// `parse(_:)` and `parseStream(_:)` never throw and never return nil.
    func test_AC_ERR_001_parseNeverThrowsOrReturnsNil() async {
        // parse(_:) returns [MarkdownBlock], which is non-optional and non-throwing
        let result1: [MarkdownBlock] = parser.parse("anything")
        XCTAssertNotNil(result1, "AC-ERR-001: parse must never return nil")

        let result2: [MarkdownBlock] = parser.parse("")
        XCTAssertNotNil(result2, "AC-ERR-001: parse must never return nil for empty input")

        let result3: [MarkdownBlock] = parser.parse("```\n\n---\n> **\n~~")
        XCTAssertNotNil(result3, "AC-ERR-001: parse must never return nil for messy input")

        // parseStream also produces results without throwing
        var streamResult: [MarkdownBlock] = []
        for await block in parser.parseStream("```\n---\n**bold") {
            streamResult.append(block)
        }
        XCTAssertNotNil(streamResult, "AC-ERR-001: parseStream must never return nil")
    }

    // MARK: - AC-ERR-002

    /// Unclosed inline delimiter produces `.text` containing raw delimiter characters.
    func test_AC_ERR_002_unclosedDelimiterProducesText() {
        let boldResult = parser.parseInline("**unclosed")
        XCTAssertEqual(boldResult, [.text("**unclosed")],
                       "AC-ERR-002: Unclosed ** should produce text")

        let italicResult = parser.parseInline("*unclosed")
        XCTAssertEqual(italicResult, [.text("*unclosed")],
                       "AC-ERR-002: Unclosed * should produce text")

        let strikeResult = parser.parseInline("~~unclosed")
        XCTAssertEqual(strikeResult, [.text("~~unclosed")],
                       "AC-ERR-002: Unclosed ~~ should produce text")

        let codeResult = parser.parseInline("`unclosed")
        XCTAssertEqual(codeResult, [.text("`unclosed")],
                       "AC-ERR-002: Unclosed ` should produce text")
    }

    // MARK: - AC-ERR-003

    /// Any unmatched line becomes a paragraph line; no line is silently discarded.
    func test_AC_ERR_003_unmatchedLineBecomesParagraph() {
        let result = parser.parse("just some random text\nanother random line")
        guard case .paragraph = result.first else {
            XCTFail("AC-ERR-003: Unmatched lines should become a paragraph")
            return
        }
    }

    // MARK: - AC-ERR-004

    /// A fence opened with N backticks is not closed by fewer than N backticks.
    func test_AC_ERR_004_fenceRequiresMatchingBackticks() {
        let result = parser.parse("````\ncode\n```\nmore code\n````")
        guard case .codeBlock(_, let code) = result.first else {
            XCTFail("AC-ERR-004: Should produce code block")
            return
        }
        // The ``` inside the block should be treated as raw code content, not as a closing fence
        XCTAssertTrue(code.contains("```"),
                      "AC-ERR-004: Shorter fence inside block should be raw content")
    }

    // MARK: - AC-ERR-005

    /// Unclosed code fence consumes all remaining lines to EOF.
    func test_AC_ERR_005_unclosedFenceConsumesToEOF() {
        let result = parser.parse("```python\nprint('hello')\nprint('world')")
        guard case .codeBlock(let lang, let code) = result.first else {
            XCTFail("AC-ERR-005: Unclosed fence should produce code block")
            return
        }
        XCTAssertEqual(lang, "python")
        XCTAssertTrue(code.contains("print('hello')"), "AC-ERR-005: All lines captured")
        XCTAssertTrue(code.contains("print('world')"), "AC-ERR-005: All lines captured to EOF")
    }

    // MARK: - AC-ERR-006

    /// Malformed link `[text]` not followed by `(url)` produces `.text` nodes.
    func test_AC_ERR_006_malformedLinkProducesText() {
        let result = parser.parseInline("[text] not a link")
        let texts = result.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        let joined = texts.joined()
        XCTAssertTrue(joined.contains("[text]"),
                      "AC-ERR-006: Malformed link should produce text with raw brackets")
    }

    // MARK: - AC-ERR-007

    /// Malformed image `![alt]` not followed by `(url)` produces `.text` nodes.
    func test_AC_ERR_007_malformedImageProducesText() {
        let result = parser.parseInline("![alt] not an image")
        let texts = result.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        let joined = texts.joined()
        XCTAssertTrue(joined.contains("!") && joined.contains("[alt]"),
                      "AC-ERR-007: Malformed image should produce text with ! and brackets")
    }

    // MARK: - AC-ERR-008

    /// Trailing backslash at EOF is silently ignored; no crash or extra token.
    func test_AC_ERR_008_trailingBackslashNoCrash() {
        let result = parser.parseInline("text\\")
        XCTAssertFalse(result.isEmpty, "AC-ERR-008: Trailing backslash should not crash")
        // Check that no crash occurred and some text was produced
        let texts = result.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        XCTAssertFalse(texts.isEmpty, "AC-ERR-008: Should produce text content")
    }

    // MARK: - AC-ERR-009

    /// Table row with more cells than header does not crash.
    func test_AC_ERR_009_tableExtraCellsNoCrash() {
        let result = parser.parse("| A | B |\n|---|---|\n| 1 | 2 | 3 | 4 |")
        guard case .table = result.first else {
            XCTFail("AC-ERR-009: Should still produce a table")
            return
        }
        // Simply verifying no crash occurred
    }

    // MARK: - AC-ERR-010

    /// Deeply nested blockquotes (8+ levels) do not cause stack overflow.
    func test_AC_ERR_010_deeplyNestedBlockquotes() {
        let deepQuote = (0..<10).map { _ in ">" }.joined(separator: " ") + " deep content"
        let result = parser.parse(deepQuote)
        XCTAssertFalse(result.isEmpty, "AC-ERR-010: Deeply nested blockquotes should not crash")
        guard case .blockquote = result.first else {
            XCTFail("AC-ERR-010: Should produce blockquote at outermost level")
            return
        }
    }

    /// Quotes nested too deeply for the stack become plain text, and no character is lost.
    func test_AC_ERR_010_overlyDeepQuotesBecomeText() {
        var blocks = onSmallStack { MarkdownParser().parse(String(repeating: "> ", count: 5_000) + "a") }
        var depth = 0
        while case .blockquote(let inner)? = blocks.first {
            depth += 1
            blocks = inner
        }
        guard case .paragraph(let content)? = blocks.first, case .text(let rest)? = content.first else {
            return XCTFail("AC-ERR-010: the innermost quote should hold the rest as text")
        }
        XCTAssertGreaterThan(depth, 50)
        XCTAssertEqual(depth + rest.filter { $0 == ">" }.count, 5_000)
    }

    /// Links nested too deeply for the stack become plain text, and no character is lost.
    func test_AC_ERR_010_overlyDeepLinksBecomeText() {
        let source = String(repeating: "[", count: 5_000) + "a" + String(repeating: "](u)", count: 5_000)
        var content = onSmallStack { MarkdownParser().parseInline(source) }
        var depth = 0
        while case .link(let inner, _)? = content.first {
            depth += 1
            content = inner
        }
        guard case .text(let rest)? = content.first else {
            return XCTFail("AC-ERR-010: the innermost link should hold the rest as text")
        }
        XCTAssertGreaterThan(depth, 20)
        XCTAssertEqual(depth + rest.filter { $0 == "[" }.count, 5_000)
    }
}
