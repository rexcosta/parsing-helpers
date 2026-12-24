import XCTest
import Foundation
@testable import MarkdownParser

/// All AC-BLK tests: Block-level parsing acceptance criteria.
final class MarkdownBlockACTests: XCTestCase {

    private let parser = MarkdownParser()

    // MARK: - 2.1 Headings

    /// AC-BLK-001: `# text` is parsed as a heading with level 1.
    func test_AC_BLK_001_headingLevel1() {
        let result = parser.parse("# Hello")
        XCTAssertEqual(result, [.heading(level: 1, content: [.text("Hello")])])
    }

    /// AC-BLK-002: `## text` is parsed as a heading with level 2.
    func test_AC_BLK_002_headingLevel2() {
        let result = parser.parse("## Hello")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Hello")])])
    }

    /// AC-BLK-003: `### text` is parsed as a heading with level 3.
    func test_AC_BLK_003_headingLevel3() {
        let result = parser.parse("### Hello")
        XCTAssertEqual(result, [.heading(level: 3, content: [.text("Hello")])])
    }

    /// AC-BLK-004: `#### text` is parsed as a heading with level 4.
    func test_AC_BLK_004_headingLevel4() {
        let result = parser.parse("#### Hello")
        XCTAssertEqual(result, [.heading(level: 4, content: [.text("Hello")])])
    }

    /// AC-BLK-005: `##### text` is parsed as a heading with level 5.
    func test_AC_BLK_005_headingLevel5() {
        let result = parser.parse("##### Hello")
        XCTAssertEqual(result, [.heading(level: 5, content: [.text("Hello")])])
    }

    /// AC-BLK-006: `###### text` is parsed as a heading with level 6.
    func test_AC_BLK_006_headingLevel6() {
        let result = parser.parse("###### Hello")
        XCTAssertEqual(result, [.heading(level: 6, content: [.text("Hello")])])
    }

    /// AC-BLK-007: Heading content is parsed for inline formatting.
    func test_AC_BLK_007_headingInlineFormatting() {
        let result = parser.parse("# **Bold** and *italic*")
        XCTAssertEqual(result, [
            .heading(level: 1, content: [
                .bold([.text("Bold")]),
                .text(" and "),
                .italic([.text("italic")])
            ])
        ])
    }

    /// AC-BLK-008: Leading/trailing whitespace after `#` is trimmed. Trailing `#` characters are stripped.
    func test_AC_BLK_008_headingWhitespaceTrimAndTrailingHash() {
        let result = parser.parse("##  Title  ##")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Title")])])
    }

    /// AC-BLK-009: More than 6 `#` characters is not parsed as a heading.
    func test_AC_BLK_009_moreThanSixHashes() {
        let result = parser.parse("####### Not a heading")
        // Should be a paragraph, not a heading
        guard case .paragraph = result.first else {
            XCTFail("AC-BLK-009: 7+ hashes should not produce a heading")
            return
        }
    }

    /// AC-BLK-010: `#` alone produces `.heading(level: 1, content: [])`.
    func test_AC_BLK_010_hashAloneEmptyHeading() {
        let result = parser.parse("#")
        XCTAssertEqual(result, [.heading(level: 1, content: [])])
    }

    /// AC-BLK-061: Empty heading variants.
    func test_AC_BLK_061_emptyHeadingVariants() {
        let result1 = parser.parse("#")
        XCTAssertEqual(result1, [.heading(level: 1, content: [])],
                       "AC-BLK-061: # alone produces empty heading level 1")

        let result2 = parser.parse("## ")
        XCTAssertEqual(result2, [.heading(level: 2, content: [])],
                       "AC-BLK-061: ## (space) produces empty heading level 2")
    }

    /// AC-BLK-062: Trailing hash stripping.
    func test_AC_BLK_062_trailingHashStripping() {
        let result = parser.parse("## Title ##")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Title")])])

        let result2 = parser.parse("### Heading ###")
        XCTAssertEqual(result2, [.heading(level: 3, content: [.text("Heading")])])
    }

    // MARK: - 2.2 Paragraphs

    /// AC-BLK-011: Plain text lines are parsed as a paragraph.
    func test_AC_BLK_011_plainTextParagraph() {
        let result = parser.parse("Just some text.")
        XCTAssertEqual(result, [.paragraph([.text("Just some text.")])])
    }

    /// AC-BLK-012: Consecutive non-blank lines are merged into a single paragraph.
    func test_AC_BLK_012_consecutiveLinesMerged() {
        let result = parser.parse("Line one\nLine two\nLine three")
        XCTAssertEqual(result, [.paragraph([.text("Line one Line two Line three")])])
    }

    /// AC-BLK-013: Paragraph content is parsed for inline formatting.
    func test_AC_BLK_013_paragraphInlineFormatting() {
        let result = parser.parse("Some **bold** text")
        XCTAssertEqual(result, [.paragraph([
            .text("Some "),
            .bold([.text("bold")]),
            .text(" text")
        ])])
    }

    /// AC-BLK-014: A paragraph ends when a blank line is encountered.
    func test_AC_BLK_014_paragraphEndsAtBlankLine() {
        let result = parser.parse("First paragraph\n\nSecond paragraph")
        let paragraphs = result.filter { if case .paragraph = $0 { return true } else { return false } }
        XCTAssertEqual(paragraphs.count, 2, "AC-BLK-014: Blank line separates paragraphs")
    }

    /// AC-BLK-015: A paragraph ends when a block-level element is encountered.
    func test_AC_BLK_015_paragraphEndsAtBlock() {
        let result = parser.parse("Paragraph text\n# Heading")
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Heading")])),
                      "AC-BLK-015: Heading interrupts paragraph")
    }

    // MARK: - 2.3 Fenced Code Blocks

    /// AC-BLK-016: Backtick and tilde fences open code blocks.
    func test_AC_BLK_016_fencedCodeBlockOpening() {
        let backtickResult = parser.parse("```\ncode\n```")
        guard case .codeBlock = backtickResult.first else {
            XCTFail("AC-BLK-016: Backtick fence should produce code block")
            return
        }

        let tildeResult = parser.parse("~~~\ncode\n~~~")
        guard case .codeBlock = tildeResult.first else {
            XCTFail("AC-BLK-016: Tilde fence should produce code block")
            return
        }
    }

    /// AC-BLK-017: Text after opening fence is captured as language identifier.
    func test_AC_BLK_017_languageIdentifier() {
        let result = parser.parse("```swift\nlet x = 1\n```")
        if case .codeBlock(let language, _) = result.first {
            XCTAssertEqual(language, "swift")
        } else {
            XCTFail("AC-BLK-017: Expected code block with language")
        }
    }

    /// AC-BLK-018: No language specified results in nil.
    func test_AC_BLK_018_noLanguageIsNil() {
        let result = parser.parse("```\ncode\n```")
        if case .codeBlock(let language, _) = result.first {
            XCTAssertNil(language, "AC-BLK-018: No language should be nil")
        } else {
            XCTFail("AC-BLK-018: Expected code block")
        }
    }

    /// AC-BLK-019: All lines between fences are captured as raw code content.
    func test_AC_BLK_019_codeContentCapture() {
        let result = parser.parse("```\nline1\nline2\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.contains("line1"), "AC-BLK-019: Code should contain line1")
            XCTAssertTrue(code.contains("line2"), "AC-BLK-019: Code should contain line2")
        } else {
            XCTFail("AC-BLK-019: Expected code block")
        }
    }

    /// AC-BLK-020: Code block content preserves original line content.
    func test_AC_BLK_020_codePreservesContent() {
        let result = parser.parse("```\n  indented\n    more indented\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.contains("  indented"), "AC-BLK-020: Indentation preserved")
            XCTAssertTrue(code.contains("    more indented"), "AC-BLK-020: Deeper indentation preserved")
        } else {
            XCTFail("AC-BLK-020: Expected code block")
        }
    }

    /// AC-BLK-021: Code block lines are joined with `\n` separators.
    func test_AC_BLK_021_codeLinesJoinedWithNewlines() {
        let result = parser.parse("```\nline1\nline2\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.contains("line1\nline2"), "AC-BLK-021: Lines joined with \\n")
        } else {
            XCTFail("AC-BLK-021: Expected code block")
        }
    }

    /// AC-BLK-022: Closing fence terminates the code block.
    func test_AC_BLK_022_closingFenceTerminates() {
        let result = parser.parse("```\ncode\n```\nParagraph after")
        XCTAssertTrue(result.count >= 2, "AC-BLK-022: Closing fence should end code block, allowing next block")
    }

    /// AC-BLK-023: Unclosed code block consumes all remaining lines.
    func test_AC_BLK_023_unclosedCodeBlockConsumesAll() {
        let result = parser.parse("```\nline1\nline2\nline3")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.contains("line1"), "AC-BLK-023: Unclosed fence consumes all lines")
            XCTAssertTrue(code.contains("line3"), "AC-BLK-023: Unclosed fence consumes to end")
        } else {
            XCTFail("AC-BLK-023: Expected code block for unclosed fence")
        }
    }

    /// AC-BLK-024: Inline formatting is not applied inside code blocks.
    func test_AC_BLK_024_noInlineInCodeBlocks() {
        let result = parser.parse("```\n**not bold**\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.contains("**not bold**"), "AC-BLK-024: Bold markers preserved in code")
        } else {
            XCTFail("AC-BLK-024: Expected code block")
        }
    }

    /// AC-BLK-065: Code block `code` string includes trailing `\n`.
    func test_AC_BLK_065_codeBlockTrailingNewline() {
        let result = parser.parse("```\ncode\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.hasSuffix("\n"), "AC-BLK-065: Code should end with trailing \\n")
        } else {
            XCTFail("AC-BLK-065: Expected code block")
        }
    }

    // MARK: - 2.4 Blockquotes

    /// AC-BLK-025: Lines starting with `>` are parsed as blockquote.
    func test_AC_BLK_025_blockquoteParsing() {
        let result = parser.parse("> Hello")
        guard case .blockquote = result.first else {
            XCTFail("AC-BLK-025: > prefix should produce blockquote")
            return
        }
    }

    /// AC-BLK-026: `>` prefix and leading whitespace after it are stripped.
    func test_AC_BLK_026_blockquotePrefixStripped() {
        let result = parser.parse("> Hello world")
        if case .blockquote(let inner) = result.first {
            XCTAssertEqual(inner.first, .paragraph([.text("Hello world")]),
                          "AC-BLK-026: > prefix stripped from content")
        } else {
            XCTFail("AC-BLK-026: Expected blockquote")
        }
    }

    /// AC-BLK-027: Consecutive `>` lines are grouped into a single blockquote.
    func test_AC_BLK_027_consecutiveBlockquoteLines() {
        let result = parser.parse("> Line one\n> Line two")
        let blockquotes = result.filter { if case .blockquote = $0 { return true } else { return false } }
        XCTAssertEqual(blockquotes.count, 1, "AC-BLK-027: Consecutive > lines produce single blockquote")
    }

    /// AC-BLK-028: Blockquote content is recursively parsed for nested block elements.
    func test_AC_BLK_028_blockquoteRecursiveParsing() {
        let result = parser.parse("> # Heading inside")
        if case .blockquote(let inner) = result.first {
            guard case .heading(let level, _) = inner.first else {
                XCTFail("AC-BLK-028: Blockquote should contain parsed heading")
                return
            }
            XCTAssertEqual(level, 1)
        } else {
            XCTFail("AC-BLK-028: Expected blockquote")
        }
    }

    /// AC-BLK-029: A blockquote ends when a line without `>` prefix is encountered.
    func test_AC_BLK_029_blockquoteEndsWithoutPrefix() {
        let result = parser.parse("> Quote\nNot a quote")
        let blockquotes = result.filter { if case .blockquote = $0 { return true } else { return false } }
        let paragraphs = result.filter { if case .paragraph = $0 { return true } else { return false } }
        XCTAssertEqual(blockquotes.count, 1, "AC-BLK-029: One blockquote")
        XCTAssertEqual(paragraphs.count, 1, "AC-BLK-029: Paragraph after blockquote")
    }

    // MARK: - 2.5 Unordered Lists

    /// AC-BLK-030: Lines starting with `- ` are parsed as unordered list items.
    func test_AC_BLK_030_dashUnorderedList() {
        let result = parser.parse("- Item")
        guard case .unorderedList(let items) = result.first else {
            XCTFail("AC-BLK-030: - should produce unordered list")
            return
        }
        XCTAssertEqual(items.count, 1)
    }

    /// AC-BLK-031: Lines starting with `* ` are parsed as unordered list items.
    func test_AC_BLK_031_asteriskUnorderedList() {
        let result = parser.parse("* Item")
        guard case .unorderedList(let items) = result.first else {
            XCTFail("AC-BLK-031: * should produce unordered list")
            return
        }
        XCTAssertEqual(items.count, 1)
    }

    /// AC-BLK-032: Lines starting with `+ ` are parsed as unordered list items.
    func test_AC_BLK_032_plusUnorderedList() {
        let result = parser.parse("+ Item")
        guard case .unorderedList(let items) = result.first else {
            XCTFail("AC-BLK-032: + should produce unordered list")
            return
        }
        XCTAssertEqual(items.count, 1)
    }

    /// AC-BLK-033: Consecutive unordered list items are grouped into a single unorderedList.
    func test_AC_BLK_033_consecutiveItemsGrouped() {
        let result = parser.parse("- One\n- Two\n- Three")
        guard case .unorderedList(let items) = result.first else {
            XCTFail("AC-BLK-033: Consecutive items should be single list")
            return
        }
        XCTAssertEqual(items.count, 3)
    }

    /// AC-BLK-034: Marker and following space are stripped.
    func test_AC_BLK_034_markerStripped() {
        let result = parser.parse("- Hello world")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items.first?.content, [.text("Hello world")])
        } else {
            XCTFail("AC-BLK-034: Expected unordered list")
        }
    }

    /// AC-BLK-035: List item content is parsed for inline formatting.
    func test_AC_BLK_035_listItemInlineFormatting() {
        let result = parser.parse("- **Bold item**")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items.first?.content, [.bold([.text("Bold item")])])
        } else {
            XCTFail("AC-BLK-035: Expected unordered list with inline formatting")
        }
    }

    /// AC-BLK-036: Unordered list ends when a line is not a valid unordered item.
    func test_AC_BLK_036_listEndsAtNonItem() {
        let result = parser.parse("- Item\nNot a list item")
        let lists = result.filter { if case .unorderedList = $0 { return true } else { return false } }
        XCTAssertEqual(lists.count, 1, "AC-BLK-036: List ends at non-item line")
    }

    // MARK: - 2.6 Ordered Lists

    /// AC-BLK-037: Lines matching `<number>. <text>` are parsed as ordered list items.
    func test_AC_BLK_037_orderedListParsing() {
        let result = parser.parse("1. First")
        guard case .orderedList(let items) = result.first else {
            XCTFail("AC-BLK-037: Numbered line should produce ordered list")
            return
        }
        XCTAssertEqual(items.count, 1)
    }

    /// AC-BLK-037: Only ASCII digits that fit an `Int` start a list item. Any other number stays text.
    func test_AC_BLK_037_otherNumbersAreText() {
        for line in ["١. الأول", "१. पहला", "①. a", "12345678901234567890. shipped"] {
            XCTAssertEqual(parser.parse(line), [.paragraph([.text(line)])])
        }
    }

    /// AC-BLK-038: Consecutive ordered list items are grouped into a single orderedList.
    func test_AC_BLK_038_consecutiveOrderedItemsGrouped() {
        let result = parser.parse("1. First\n2. Second\n3. Third")
        guard case .orderedList(let items) = result.first else {
            XCTFail("AC-BLK-038: Consecutive ordered items should be single list")
            return
        }
        XCTAssertEqual(items.count, 3)
    }

    /// AC-BLK-039: Number and `. ` prefix are stripped.
    func test_AC_BLK_039_numberPrefixStripped() {
        let result = parser.parse("1. Hello world")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items.first?.content, [.text("Hello world")])
        } else {
            XCTFail("AC-BLK-039: Expected ordered list")
        }
    }

    /// AC-BLK-040: List item content is parsed for inline formatting.
    func test_AC_BLK_040_orderedListInlineFormatting() {
        let result = parser.parse("1. **Bold item**")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items.first?.content, [.bold([.text("Bold item")])])
        } else {
            XCTFail("AC-BLK-040: Expected ordered list with inline formatting")
        }
    }

    /// AC-BLK-041: Ordered list ends when a line is not a valid ordered item.
    func test_AC_BLK_041_orderedListEndsAtNonItem() {
        let result = parser.parse("1. Item\nNot a list item")
        let lists = result.filter { if case .orderedList = $0 { return true } else { return false } }
        XCTAssertEqual(lists.count, 1, "AC-BLK-041: Ordered list ends at non-item line")
    }

    // MARK: - 2.7 Tables

    /// AC-BLK-042: Header row followed by alignment row starts a table.
    func test_AC_BLK_042_tableDetection() {
        let result = parser.parse("| A | B |\n|---|---|\n| 1 | 2 |")
        guard case .table = result.first else {
            XCTFail("AC-BLK-042: Should detect table")
            return
        }
    }

    /// AC-BLK-043: First row is parsed as table header cells.
    func test_AC_BLK_043_tableHeaderCells() {
        let result = parser.parse("| Name | Age |\n|------|-----|\n| Alice | 30 |")
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.count, 2, "AC-BLK-043: Two header cells expected")
        } else {
            XCTFail("AC-BLK-043: Expected table")
        }
    }

    /// AC-BLK-044: Second row determines column alignments.
    func test_AC_BLK_044_alignmentRow() {
        let result = parser.parse("| A | B |\n|:--|--:|\n| 1 | 2 |")
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments.count, 2, "AC-BLK-044: Two alignment values expected")
        } else {
            XCTFail("AC-BLK-044: Expected table")
        }
    }

    /// AC-BLK-045: `:---` indicates left alignment.
    func test_AC_BLK_045_leftAlignment() {
        let result = parser.parse("| A |\n|:--|\n| 1 |")
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments.first, .left, "AC-BLK-045: :--- is left alignment")
        } else {
            XCTFail("AC-BLK-045: Expected table")
        }
    }

    /// AC-BLK-046: `:---:` indicates center alignment.
    func test_AC_BLK_046_centerAlignment() {
        let result = parser.parse("| A |\n|:--:|\n| 1 |")
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments.first, .center, "AC-BLK-046: :---: is center alignment")
        } else {
            XCTFail("AC-BLK-046: Expected table")
        }
    }

    /// AC-BLK-047: `---:` indicates right alignment.
    func test_AC_BLK_047_rightAlignment() {
        let result = parser.parse("| A |\n|--:|\n| 1 |")
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments.first, .right, "AC-BLK-047: ---: is right alignment")
        } else {
            XCTFail("AC-BLK-047: Expected table")
        }
    }

    /// AC-BLK-048: `---` (no colons) indicates `.none` alignment.
    func test_AC_BLK_048_noneAlignment() {
        let result = parser.parse("| A |\n|---|\n| 1 |")
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments.first, TableAlignment.none, "AC-BLK-048: --- is .none alignment")
        } else {
            XCTFail("AC-BLK-048: Expected table")
        }
    }

    /// AC-BLK-049: Subsequent rows containing `|` are parsed as body rows.
    func test_AC_BLK_049_bodyRows() {
        let result = parser.parse("| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |")
        if case .table(_, _, let rows) = result.first {
            XCTAssertEqual(rows.count, 2, "AC-BLK-049: Two body rows expected")
        } else {
            XCTFail("AC-BLK-049: Expected table")
        }
    }

    /// AC-BLK-050: Table parsing ends when a line without `|` is encountered.
    func test_AC_BLK_050_tableEndsWithoutPipe() {
        let result = parser.parse("| A |\n|---|\n| 1 |\nParagraph")
        let tables = result.filter { if case .table = $0 { return true } else { return false } }
        let paragraphs = result.filter { if case .paragraph = $0 { return true } else { return false } }
        XCTAssertEqual(tables.count, 1, "AC-BLK-050: One table")
        XCTAssertEqual(paragraphs.count, 1, "AC-BLK-050: Paragraph after table")
    }

    /// AC-BLK-051: Cell content is trimmed of whitespace.
    func test_AC_BLK_051_cellContentTrimmed() {
        let result = parser.parse("|  A  |  B  |\n|-----|-----|\n|  1  |  2  |")
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.first?.content, [.text("A")],
                          "AC-BLK-051: Cell content should be trimmed")
        } else {
            XCTFail("AC-BLK-051: Expected table")
        }
    }

    /// AC-BLK-052: Empty cells from leading/trailing `|` are filtered out.
    func test_AC_BLK_052_outerEmptyCellsFiltered() {
        let result = parser.parse("| A | B |\n|---|---|\n| 1 | 2 |")
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.count, 2, "AC-BLK-052: Leading/trailing pipe empty cells filtered")
        } else {
            XCTFail("AC-BLK-052: Expected table")
        }
    }

    /// AC-BLK-053: Cell content is parsed for inline formatting.
    func test_AC_BLK_053_cellInlineFormatting() {
        let result = parser.parse("| **Bold** |\n|-----------|\n| *italic* |")
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.first?.content, [.bold([.text("Bold")])],
                          "AC-BLK-053: Cell content parsed for inline formatting")
        } else {
            XCTFail("AC-BLK-053: Expected table")
        }
    }

    /// AC-BLK-063: Table detection requires at least two `|` characters.
    func test_AC_BLK_063_singlePipeNotTable() {
        let result = parser.parse("The | operator")
        guard case .paragraph = result.first else {
            XCTFail("AC-BLK-063: Single pipe in text should not trigger table parsing")
            return
        }
    }

    /// AC-BLK-064: Table with intentional empty cell.
    func test_AC_BLK_064_intentionalEmptyCell() {
        let result = parser.parse("| a | | c |\n|---|---|---|\n| 1 | 2 | 3 |")
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.count, 3, "AC-BLK-064: Three cells including empty one")
            XCTAssertEqual(header[1].content, [], "AC-BLK-064: Middle cell should be empty")
        } else {
            XCTFail("AC-BLK-064: Expected table")
        }
    }

    // MARK: - 2.8 Horizontal Rules

    /// AC-BLK-054: 3+ dashes parsed as horizontal rule.
    func test_AC_BLK_054_dashHorizontalRule() {
        let result = parser.parse("---")
        XCTAssertEqual(result, [.horizontalRule])
    }

    /// AC-BLK-055: 3+ asterisks parsed as horizontal rule.
    func test_AC_BLK_055_asteriskHorizontalRule() {
        let result = parser.parse("***")
        XCTAssertEqual(result, [.horizontalRule])
    }

    /// AC-BLK-056: 3+ underscores parsed as horizontal rule.
    func test_AC_BLK_056_underscoreHorizontalRule() {
        let result = parser.parse("___")
        XCTAssertEqual(result, [.horizontalRule])
    }

    /// AC-BLK-057: Spaces between rule characters are allowed.
    func test_AC_BLK_057_spacesInHorizontalRule() {
        let result = parser.parse("- - -")
        XCTAssertEqual(result, [.horizontalRule])
    }

    /// AC-BLK-058: Fewer than 3 characters do not produce horizontal rule.
    func test_AC_BLK_058_fewerThanThreeNotRule() {
        let result = parser.parse("--")
        guard case .paragraph = result.first else {
            XCTFail("AC-BLK-058: Two dashes should not produce horizontal rule")
            return
        }
    }

    // MARK: - 2.9 Blank Lines

    /// AC-BLK-059: Empty or whitespace-only lines are parsed as `.blank`.
    func test_AC_BLK_059_blankLines() {
        let result = parser.parse("\n\n")
        let blanks = result.filter { $0 == .blank }
        XCTAssertFalse(blanks.isEmpty, "AC-BLK-059: Empty lines should produce .blank tokens")
    }
}
