import XCTest
import Foundation
@testable import MarkdownParser

/// All AC-EDG tests: Edge case acceptance criteria.
final class MarkdownEdgeCaseACTests: XCTestCase {

    private let parser = MarkdownParser()

    // MARK: - AC-EDG-001

    /// An empty string `""` input returns an empty array `[]`.
    func test_AC_EDG_001_emptyStringReturnsEmpty() {
        let result = parser.parse("")
        XCTAssertEqual(result, [], "AC-EDG-001: Empty string should produce empty array")
    }

    // MARK: - AC-EDG-002

    /// Input with only blank lines returns only `.blank` tokens.
    func test_AC_EDG_002_onlyBlankLinesReturnBlanks() {
        let result = parser.parse("\n\n\n")
        for block in result {
            XCTAssertEqual(block, .blank, "AC-EDG-002: All tokens should be .blank")
        }
        XCTAssertFalse(result.isEmpty, "AC-EDG-002: Should have at least one .blank token")
    }

    // MARK: - AC-EDG-003

    /// Nested bold inside italic is correctly parsed.
    func test_AC_EDG_003_nestedBoldInsideItalic() {
        let result = parser.parseInline("*text **bold** text*")
        XCTAssertEqual(result, [.italic([
            .text("text "),
            .bold([.text("bold")]),
            .text(" text")
        ])], "AC-EDG-003: Bold nested inside italic")
    }

    // MARK: - AC-EDG-004

    /// Nested italic inside bold is correctly parsed.
    func test_AC_EDG_004_nestedItalicInsideBold() {
        let result = parser.parseInline("**text *italic* text**")
        XCTAssertEqual(result, [.bold([
            .text("text "),
            .italic([.text("italic")]),
            .text(" text")
        ])], "AC-EDG-004: Italic nested inside bold")
    }

    // MARK: - AC-EDG-005

    /// A code fence without a closing fence consumes all remaining lines.
    func test_AC_EDG_005_unclosedCodeFenceConsumesAll() {
        let result = parser.parse("```\nline1\nline2\nline3")
        guard case .codeBlock(_, let code) = result.first else {
            XCTFail("AC-EDG-005: Unclosed fence should produce code block")
            return
        }
        XCTAssertTrue(code.contains("line1") && code.contains("line3"),
                      "AC-EDG-005: Unclosed fence consumes all lines to EOF")
    }

    // MARK: - AC-EDG-006

    /// A blockquote containing another blockquote is handled via recursive parsing.
    func test_AC_EDG_006_nestedBlockquote() {
        let result = parser.parse("> > nested quote")
        guard case .blockquote(let outer) = result.first else {
            XCTFail("AC-EDG-006: Should produce outer blockquote")
            return
        }
        // The inner content should have a nested blockquote
        let hasInnerBlockquote = outer.contains { block in
            if case .blockquote = block { return true }
            return false
        }
        XCTAssertTrue(hasInnerBlockquote, "AC-EDG-006: Nested blockquote via recursive parsing")
    }

    // MARK: - AC-EDG-007

    /// Inline code spans prevent interpretation of formatting markers inside them.
    func test_AC_EDG_007_codeSpanPreventsFormatting() {
        let result = parser.parseInline("`**not bold**`")
        XCTAssertEqual(result, [.code("**not bold**")],
                       "AC-EDG-007: Code span should not interpret bold markers")
    }

    // MARK: - AC-EDG-008

    /// A single `#` with no following text IS a valid heading producing empty content.
    func test_AC_EDG_008_singleHashEmptyHeading() {
        let result = parser.parse("#")
        XCTAssertEqual(result, [.heading(level: 1, content: [])],
                       "AC-EDG-008: # alone is a valid empty heading")
    }

    // MARK: - AC-EDG-009

    /// A horizontal rule pattern inside a code block is not treated as a horizontal rule.
    func test_AC_EDG_009_hrInCodeBlockIgnored() {
        let result = parser.parse("```\n---\n```")
        guard case .codeBlock(_, let code) = result.first else {
            XCTFail("AC-EDG-009: Should be a code block, not a horizontal rule")
            return
        }
        XCTAssertTrue(code.contains("---"), "AC-EDG-009: --- preserved in code block")
        // Ensure no horizontal rule was produced
        let hrCount = result.filter { $0 == .horizontalRule }.count
        XCTAssertEqual(hrCount, 0, "AC-EDG-009: No horizontal rule should be produced from code block content")
    }

    // MARK: - AC-EDG-010

    /// A table where rows have different column counts does not crash.
    func test_AC_EDG_010_tableUnequalColumnCount() {
        let result = parser.parse("| A | B | C |\n|---|---|---|\n| 1 |\n| x | y | z | w |")
        guard case .table = result.first else {
            XCTFail("AC-EDG-010: Should still produce a table")
            return
        }
        // Just confirm it didn't crash
    }

    // MARK: - AC-EDG-011

    /// Mixed unordered list markers are grouped into the same list.
    func test_AC_EDG_011_mixedListMarkers() {
        let result = parser.parse("- Dash\n* Asterisk\n+ Plus")
        guard case .unorderedList(let items) = result.first else {
            XCTFail("AC-EDG-011: Mixed markers should produce a single unordered list")
            return
        }
        XCTAssertEqual(items.count, 3, "AC-EDG-011: All three markers grouped in one list")
    }

    // MARK: - AC-EDG-012

    /// Very long input does not cause crash or infinite loop.
    func test_AC_EDG_012_veryLongInputNoCrash() {
        let longInput = (0..<500).map { "Line \($0) with some content" }.joined(separator: "\n")
        let result = parser.parse(longInput)
        XCTAssertFalse(result.isEmpty, "AC-EDG-012: Long input should produce results without crash")
    }

    // MARK: - AC-EDG-013

    /// Lines with only whitespace are treated as blank lines.
    func test_AC_EDG_013_whitespaceOnlyLinesAreBlank() {
        let result = parser.parse("   \n\t\n  \t  ")
        for block in result {
            XCTAssertEqual(block, .blank, "AC-EDG-013: Whitespace-only lines should be .blank")
        }
    }

    // MARK: - AC-EDG-014

    /// Paragraph merging handles lines with varied whitespace.
    func test_AC_EDG_014_paragraphMergingWithWhitespace() {
        let result = parser.parse("  First line  \n  Second line  ")
        guard case .paragraph(let content) = result.first else {
            XCTFail("AC-EDG-014: Should merge into paragraph")
            return
        }
        // The merged paragraph should contain text from both lines
        let texts = content.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        let joined = texts.joined()
        XCTAssertTrue(joined.contains("First") && joined.contains("Second"),
                      "AC-EDG-014: Both lines merged into paragraph")
    }

    // MARK: - AC-EDG-015

    /// A link URL containing parentheses may be cut short at the first `)`.
    func test_AC_EDG_015_linkUrlWithParentheses() {
        let result = parser.parseInline("[link](https://example.com/path(1))")
        // Should not crash, may cut URL short at first )
        XCTAssertFalse(result.isEmpty, "AC-EDG-015: Link with parens in URL should not crash")
    }

    // MARK: - AC-EDG-016

    /// Setext heading ambiguity: `text\n---` produces paragraph then horizontal rule.
    func test_AC_EDG_016_setextHeadingAmbiguity() {
        let result = parser.parse("text\n---")
        // Per AC-GAP-005: no setext heading support, so this becomes paragraph + HR
        let hasParagraph = result.contains { if case .paragraph = $0 { return true } else { return false } }
        let hasHR = result.contains(.horizontalRule)
        XCTAssertTrue(hasParagraph, "AC-EDG-016: text before --- should be paragraph")
        XCTAssertTrue(hasHR, "AC-EDG-016: --- after text should be horizontal rule")
    }

    // MARK: - AC-EDG-017

    /// Nested bold inside bold.
    func test_AC_EDG_017_nestedBoldInsideBold() {
        let result = parser.parseInline("**outer **inner** outer**")
        // Should produce bold with nested bold, or degrade to text
        XCTAssertFalse(result.isEmpty, "AC-EDG-017: Nested bold should not crash")
    }

    // MARK: - AC-EDG-018

    /// Horizontal rule with mixed characters does NOT produce a horizontal rule.
    func test_AC_EDG_018_mixedCharHorizontalRuleRejected() {
        let result = parser.parse("- * -")
        // Should NOT be a horizontal rule; CommonMark requires single character type
        XCTAssertFalse(result.contains(.horizontalRule),
                       "AC-EDG-018: Mixed character rule should not produce horizontalRule")
    }

    // MARK: - AC-EDG-019

    /// Overlapping emphasis resolves correctly.
    func test_AC_EDG_019_overlappingEmphasis() {
        let result = parser.parseInline("*text **bold** text*")
        XCTAssertEqual(result, [.italic([
            .text("text "),
            .bold([.text("bold")]),
            .text(" text")
        ])], "AC-EDG-019: Overlapping emphasis resolves to italic wrapping bold")
    }
}
