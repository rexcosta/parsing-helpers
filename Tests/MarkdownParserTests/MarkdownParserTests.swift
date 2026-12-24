import XCTest
import Foundation
@testable import MarkdownParser
import ParserCore

final class MarkdownParserTests: XCTestCase {

    private let parser = MarkdownParser()

    // MARK: - API Behavior (AC-API)

    func test_API001_parseReturnsBlocks() {
        let result = parser.parse("Hello")
        XCTAssertEqual(result, [.paragraph([.text("Hello")])])
    }

    func test_API002_parseStreamReturnsAsyncStream() async {
        let source = "# Title\n\nHello"
        var blocks: [MarkdownBlock] = []
        for await block in parser.parseStream(source) {
            blocks.append(block)
        }
        XCTAssertFalse(blocks.isEmpty)
    }

    func test_API003_parseAndParseStreamProduceSameResult() async {
        let source = "# Title\n\nHello world\n\n- Item 1\n- Item 2"
        let parseResult = parser.parse(source)
        var streamResult: [MarkdownBlock] = []
        for await block in parser.parseStream(source) {
            streamResult.append(block)
        }
        XCTAssertEqual(parseResult, streamResult)
    }

    func test_API004_parseStreamYieldsIndividually() async {
        let source = "# Title\n\nParagraph"
        var count = 0
        for await _ in parser.parseStream(source) {
            count += 1
        }
        XCTAssertGreaterThan(count, 1)
    }

    func test_API005_initNoArguments() {
        _ = MarkdownParser()
    }

    func test_API006_parseInlinePubliclyAccessible() {
        let result = parser.parseInline("**bold** text")
        XCTAssertEqual(result, [.bold([.text("bold")]), .text(" text")])
    }

    // MARK: - Headings (AC-BLK-001 through AC-BLK-010, AC-BLK-061, AC-BLK-062)

    func test_BLK001_heading1() {
        let result = parser.parse("# Title")
        XCTAssertEqual(result, [.heading(level: 1, content: [.text("Title")])])
    }

    func test_BLK002_heading2() {
        let result = parser.parse("## Title")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Title")])])
    }

    func test_BLK003_heading3() {
        let result = parser.parse("### Title")
        XCTAssertEqual(result, [.heading(level: 3, content: [.text("Title")])])
    }

    func test_BLK004_heading4() {
        let result = parser.parse("#### Title")
        XCTAssertEqual(result, [.heading(level: 4, content: [.text("Title")])])
    }

    func test_BLK005_heading5() {
        let result = parser.parse("##### Title")
        XCTAssertEqual(result, [.heading(level: 5, content: [.text("Title")])])
    }

    func test_BLK006_heading6() {
        let result = parser.parse("###### Title")
        XCTAssertEqual(result, [.heading(level: 6, content: [.text("Title")])])
    }

    func test_BLK007_headingWithInlineFormatting() {
        let result = parser.parse("# Hello **world**")
        XCTAssertEqual(result, [.heading(level: 1, content: [.text("Hello "), .bold([.text("world")])])])
    }

    func test_BLK008_trailingHashStripping() {
        let result = parser.parse("## Title ##")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Title")])])
    }

    func test_BLK009_sevenHashesNotHeading() {
        let result = parser.parse("####### Not a heading")
        XCTAssertEqual(result, [.paragraph([.text("####### Not a heading")])])
    }

    func test_BLK010_emptyHeading() {
        let result = parser.parse("#")
        XCTAssertEqual(result, [.heading(level: 1, content: [])])
    }

    func test_BLK061_emptyHeadingLevel2() {
        let result = parser.parse("## ")
        XCTAssertEqual(result, [.heading(level: 2, content: [])])
    }

    func test_BLK062_trailingHashStripping() {
        let result = parser.parse("## Title ##")
        XCTAssertEqual(result, [.heading(level: 2, content: [.text("Title")])])
    }

    // MARK: - Paragraphs (AC-BLK-011 through AC-BLK-015)

    func test_BLK011_plainTextParagraph() {
        let result = parser.parse("Just some text")
        XCTAssertEqual(result, [.paragraph([.text("Just some text")])])
    }

    func test_BLK012_mergedLines() {
        let result = parser.parse("Line one\nLine two")
        XCTAssertEqual(result, [.paragraph([.text("Line one Line two")])])
    }

    func test_BLK013_paragraphWithInline() {
        let result = parser.parse("Hello **world**")
        XCTAssertEqual(result, [.paragraph([.text("Hello "), .bold([.text("world")])])])
    }

    func test_BLK014_blankLineSeparation() {
        let result = parser.parse("First\n\nSecond")
        XCTAssertEqual(result, [
            .paragraph([.text("First")]),
            .blank,
            .paragraph([.text("Second")])
        ])
    }

    func test_BLK015_paragraphInterruptedByBlock() {
        let result = parser.parse("Text\n# Heading")
        XCTAssertEqual(result, [
            .paragraph([.text("Text")]),
            .heading(level: 1, content: [.text("Heading")])
        ])
    }

    // MARK: - Fenced Code Blocks (AC-BLK-016 through AC-BLK-024, AC-BLK-065)

    func test_BLK016_backtickFence() {
        let result = parser.parse("```\ncode\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\n")])
    }

    func test_BLK016_tildeFence() {
        let result = parser.parse("~~~\ncode\n~~~")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\n")])
    }

    func test_BLK016_backtickNotClosedByTilde() {
        let result = parser.parse("```\ncode\n~~~")
        // The ~~~ is not a closing fence for ```, so code consumes to EOF
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\n~~~\n")])
    }

    func test_BLK017_languageIdentifier() {
        let result = parser.parse("```swift\nlet x = 1\n```")
        XCTAssertEqual(result, [.codeBlock(language: "swift", code: "let x = 1\n")])
    }

    func test_BLK018_noLanguage() {
        let result = parser.parse("```\ncode\n```")
        if case .codeBlock(let lang, _) = result.first {
            XCTAssertNil(lang)
        } else {
            XCTFail("Expected code block")
        }
    }

    func test_BLK019_rawCodeContent() {
        let result = parser.parse("```\nline1\nline2\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "line1\nline2\n")])
    }

    func test_BLK020_preserveOriginalContent() {
        let result = parser.parse("```\n  indented\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "  indented\n")])
    }

    func test_BLK021_linesJoinedWithNewline() {
        let result = parser.parse("```\na\nb\nc\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "a\nb\nc\n")])
    }

    func test_BLK023_unclosedCodeBlock() {
        let result = parser.parse("```\ncode\nmore code")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\nmore code\n")])
    }

    func test_BLK024_noInlineInsideCodeBlock() {
        let result = parser.parse("```\n**not bold**\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "**not bold**\n")])
    }

    func test_BLK065_trailingNewline() {
        let result = parser.parse("```\nhello\n```")
        if case .codeBlock(_, let code) = result.first {
            XCTAssertTrue(code.hasSuffix("\n"))
        } else {
            XCTFail("Expected code block")
        }
    }

    // MARK: - Blockquotes (AC-BLK-025 through AC-BLK-029)

    func test_BLK025_basicBlockquote() {
        let result = parser.parse("> Hello")
        XCTAssertEqual(result, [.blockquote([.paragraph([.text("Hello")])])])
    }

    func test_BLK026_stripsPrefix() {
        let result = parser.parse("> Content here")
        XCTAssertEqual(result, [.blockquote([.paragraph([.text("Content here")])])])
    }

    func test_BLK027_consecutiveLines() {
        let result = parser.parse("> Line 1\n> Line 2")
        XCTAssertEqual(result, [.blockquote([.paragraph([.text("Line 1 Line 2")])])])
    }

    func test_BLK028_recursiveParsing() {
        let result = parser.parse("> # Heading inside quote")
        XCTAssertEqual(result, [.blockquote([.heading(level: 1, content: [.text("Heading inside quote")])])])
    }

    func test_BLK029_blockquoteEnds() {
        let result = parser.parse("> Quote\nNot quote")
        XCTAssertEqual(result.count, 2)
        if case .blockquote = result[0] {} else { XCTFail("Expected blockquote") }
        if case .paragraph = result[1] {} else { XCTFail("Expected paragraph") }
    }

    // MARK: - Unordered Lists (AC-BLK-030 through AC-BLK-036)

    func test_BLK030_dashMarker() {
        let result = parser.parse("- Item")
        XCTAssertEqual(result, [.unorderedList([ListItem(content: [.text("Item")])])])
    }

    func test_BLK031_asteriskMarker() {
        let result = parser.parse("* Item")
        XCTAssertEqual(result, [.unorderedList([ListItem(content: [.text("Item")])])])
    }

    func test_BLK032_plusMarker() {
        let result = parser.parse("+ Item")
        XCTAssertEqual(result, [.unorderedList([ListItem(content: [.text("Item")])])])
    }

    func test_BLK033_groupedItems() {
        let result = parser.parse("- A\n- B\n- C")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items.count, 3)
        } else {
            XCTFail("Expected unordered list")
        }
    }

    func test_BLK034_markerStripped() {
        let result = parser.parse("- Hello world")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items[0].content, [.text("Hello world")])
        } else {
            XCTFail("Expected unordered list")
        }
    }

    func test_BLK035_inlineInListItems() {
        let result = parser.parse("- **bold** item")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items[0].content, [.bold([.text("bold")]), .text(" item")])
        } else {
            XCTFail("Expected unordered list")
        }
    }

    func test_BLK036_listEndsAtNonItem() {
        let result = parser.parse("- Item\nNot a list")
        XCTAssertEqual(result.count, 2)
    }

    // MARK: - Ordered Lists (AC-BLK-037 through AC-BLK-041)

    func test_BLK037_orderedItems() {
        let result = parser.parse("1. First")
        XCTAssertEqual(result, [.orderedList([ListItem(content: [.text("First")], startNumber: 1)])])
    }

    func test_BLK038_groupedOrderedItems() {
        let result = parser.parse("1. A\n2. B\n3. C")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items.count, 3)
        } else {
            XCTFail("Expected ordered list")
        }
    }

    func test_BLK039_numberStripped() {
        let result = parser.parse("1. Hello")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items[0].content, [.text("Hello")])
        } else {
            XCTFail("Expected ordered list")
        }
    }

    func test_BLK040_inlineInOrderedItems() {
        let result = parser.parse("1. **bold** item")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items[0].content, [.bold([.text("bold")]), .text(" item")])
        } else {
            XCTFail("Expected ordered list")
        }
    }

    func test_BLK041_orderedListEnds() {
        let result = parser.parse("1. Item\nNot a list")
        XCTAssertEqual(result.count, 2)
    }

    func test_orderedList_startNumber() {
        let result = parser.parse("5. Fifth\n6. Sixth")
        if case .orderedList(let items) = result.first {
            XCTAssertEqual(items[0].startNumber, 5)
            XCTAssertEqual(items[1].startNumber, 6)
        } else {
            XCTFail("Expected ordered list")
        }
    }

    // MARK: - Tables (AC-BLK-042 through AC-BLK-053, AC-BLK-063, AC-BLK-064)

    func test_BLK042_tableDetection() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let result = parser.parse(source)
        if case .table(let header, _, let rows) = result.first {
            XCTAssertEqual(header.count, 2)
            XCTAssertEqual(rows.count, 1)
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK043_headerCells() {
        let source = "| Name | Age |\n| --- | --- |"
        let result = parser.parse(source)
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header[0].content, [.text("Name")])
            XCTAssertEqual(header[1].content, [.text("Age")])
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK044_045_046_047_048_alignments() {
        let source = "| L | C | R | N |\n| :--- | :---: | ---: | --- |"
        let result = parser.parse(source)
        if case .table(_, let alignments, _) = result.first {
            XCTAssertEqual(alignments, [.left, .center, .right, .none])
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK049_bodyRows() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |"
        let result = parser.parse(source)
        if case .table(_, _, let rows) = result.first {
            XCTAssertEqual(rows.count, 2)
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK050_tableEndsAtNonPipeLine() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |\nNot a table"
        let result = parser.parse(source)
        XCTAssertEqual(result.count, 2)
    }

    func test_BLK051_cellTrimmed() {
        let source = "|  A  |  B  |\n| --- | --- |"
        let result = parser.parse(source)
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header[0].content, [.text("A")])
            XCTAssertEqual(header[1].content, [.text("B")])
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK053_cellInlineFormatting() {
        let source = "| **Bold** | *Italic* |\n| --- | --- |"
        let result = parser.parse(source)
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header[0].content, [.bold([.text("Bold")])])
            XCTAssertEqual(header[1].content, [.italic([.text("Italic")])])
        } else {
            XCTFail("Expected table")
        }
    }

    func test_BLK063_singlePipeNotTable() {
        let result = parser.parse("The | operator")
        // Single pipe should not trigger table parsing
        XCTAssertEqual(result, [.paragraph([.text("The | operator")])])
    }

    func test_BLK064_emptyCell() {
        let source = "| a | | c |\n| --- | --- | --- |\n| 1 | 2 | 3 |"
        let result = parser.parse(source)
        if case .table(let header, _, _) = result.first {
            XCTAssertEqual(header.count, 3)
            XCTAssertEqual(header[0].content, [.text("a")])
            XCTAssertEqual(header[1].content, [])
            XCTAssertEqual(header[2].content, [.text("c")])
        } else {
            XCTFail("Expected table")
        }
    }

    // MARK: - Horizontal Rules (AC-BLK-054 through AC-BLK-058)

    func test_BLK054_dashRule() {
        let result = parser.parse("---")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_BLK055_asteriskRule() {
        let result = parser.parse("***")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_BLK056_underscoreRule() {
        let result = parser.parse("___")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_BLK057_spacesInRule() {
        let result = parser.parse("- - -")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_BLK057_spacesInAsteriskRule() {
        let result = parser.parse("* * *")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_BLK058_tooFewChars() {
        let result = parser.parse("--")
        XCTAssertEqual(result, [.paragraph([.text("--")])])
    }

    // MARK: - Blank Lines (AC-BLK-059)

    func test_BLK059_blankLine() {
        let result = parser.parse("\n")
        XCTAssertEqual(result, [.blank])
    }

    func test_BLK059_whitespaceOnlyBlank() {
        let result = parser.parse("   ")
        XCTAssertEqual(result, [.blank])
    }

    // MARK: - Inline: Plain Text (AC-INL-001)

    func test_INL001_plainText() {
        let result = parser.parseInline("Hello world")
        XCTAssertEqual(result, [.text("Hello world")])
    }

    // MARK: - Inline: Bold (AC-INL-002 through AC-INL-004)

    func test_INL002_bold() {
        let result = parser.parseInline("**bold**")
        XCTAssertEqual(result, [.bold([.text("bold")])])
    }

    func test_INL003_boldRecursive() {
        let result = parser.parseInline("**bold *italic* bold**")
        XCTAssertEqual(result, [.bold([.text("bold "), .italic([.text("italic")]), .text(" bold")])])
    }

    func test_INL004_unclosedBold() {
        let result = parser.parseInline("**unclosed")
        XCTAssertEqual(result, [.text("**unclosed")])
    }

    // MARK: - Inline: Italic (AC-INL-005 through AC-INL-007)

    func test_INL005_italic() {
        let result = parser.parseInline("*italic*")
        XCTAssertEqual(result, [.italic([.text("italic")])])
    }

    func test_INL006_italicRecursive() {
        let result = parser.parseInline("*italic **bold** italic*")
        XCTAssertEqual(result, [.italic([.text("italic "), .bold([.text("bold")]), .text(" italic")])])
    }

    func test_INL007_unclosedItalic() {
        let result = parser.parseInline("*unclosed")
        XCTAssertEqual(result, [.text("*unclosed")])
    }

    // MARK: - Inline: Bold+Italic (AC-INL-008, AC-INL-009)

    func test_INL008_boldItalic() {
        let result = parser.parseInline("***bolditalic***")
        XCTAssertEqual(result, [.bold([.italic([.text("bolditalic")])])])
    }

    func test_INL009_boldItalicRecursive() {
        let result = parser.parseInline("***bold and italic***")
        XCTAssertEqual(result, [.bold([.italic([.text("bold and italic")])])])
    }

    // MARK: - Inline: Strikethrough (AC-INL-010 through AC-INL-012)

    func test_INL010_strikethrough() {
        let result = parser.parseInline("~~struck~~")
        XCTAssertEqual(result, [.strikethrough([.text("struck")])])
    }

    func test_INL011_strikethroughRecursive() {
        let result = parser.parseInline("~~struck **bold** struck~~")
        XCTAssertEqual(result, [.strikethrough([.text("struck "), .bold([.text("bold")]), .text(" struck")])])
    }

    func test_INL012_unclosedStrikethrough() {
        let result = parser.parseInline("~~unclosed")
        XCTAssertEqual(result, [.text("~~unclosed")])
    }

    // MARK: - Inline: Code Spans (AC-INL-013 through AC-INL-016)

    func test_INL013_codeSpan() {
        let result = parser.parseInline("`code`")
        XCTAssertEqual(result, [.code("code")])
    }

    func test_INL014_multiBacktickCode() {
        let result = parser.parseInline("``code with ` inside``")
        XCTAssertEqual(result, [.code("code with ` inside")])
    }

    func test_INL015_codeNoInlineParsing() {
        let result = parser.parseInline("`**not bold**`")
        XCTAssertEqual(result, [.code("**not bold**")])
    }

    func test_INL016_unclosedCode() {
        let result = parser.parseInline("`unclosed")
        XCTAssertEqual(result, [.text("`unclosed")])
    }

    // MARK: - Inline: Links (AC-INL-017 through AC-INL-021)

    func test_INL017_link() {
        let result = parser.parseInline("[Click](https://example.com)")
        XCTAssertEqual(result, [.link(text: [.text("Click")], url: "https://example.com")])
    }

    func test_INL018_linkRecursiveText() {
        let result = parser.parseInline("[**bold** link](https://example.com)")
        XCTAssertEqual(result, [.link(text: [.bold([.text("bold")]), .text(" link")], url: "https://example.com")])
    }

    func test_INL019_missingCloseBracket() {
        let result = parser.parseInline("[unclosed")
        XCTAssertEqual(result, [.text("[unclosed")])
    }

    func test_INL020_noParen() {
        let result = parser.parseInline("[text] no paren")
        XCTAssertEqual(result, [.text("[text] no paren")])
    }

    func test_INL021_missingCloseParen() {
        let result = parser.parseInline("[text](url")
        XCTAssertEqual(result, [.text("[text](url")])
    }

    // MARK: - Inline: Images (AC-INL-022 through AC-INL-024)

    func test_INL022_image() {
        let result = parser.parseInline("![Alt](https://img.png)")
        XCTAssertEqual(result, [.image(alt: [.text("Alt")], url: "https://img.png")])
    }

    func test_INL023_imageRecursiveAlt() {
        let result = parser.parseInline("![**bold** alt](https://img.png)")
        XCTAssertEqual(result, [.image(alt: [.bold([.text("bold")]), .text(" alt")], url: "https://img.png")])
    }

    func test_INL024_malformedImage() {
        let result = parser.parseInline("![bad image")
        XCTAssertEqual(result, [.text("![bad image")])
    }

    // MARK: - Inline: Escapes (AC-INL-025 through AC-INL-028)

    func test_INL025_escapeAsterisk() {
        let result = parser.parseInline("\\*not italic\\*")
        XCTAssertEqual(result, [.text("*not italic*")])
    }

    func test_INL026_escapeStar() {
        let result = parser.parseInline("\\*")
        XCTAssertEqual(result, [.text("*")])
    }

    func test_INL027_escapeBackslash() {
        let result = parser.parseInline("\\\\")
        XCTAssertEqual(result, [.text("\\")])
    }

    func test_INL028_trailingBackslash() {
        let result = parser.parseInline("text\\")
        XCTAssertEqual(result, [.text("text\\")])
    }

    func test_INL025_nonPunctuationBackslash() {
        let result = parser.parseInline("\\n")
        XCTAssertEqual(result, [.text("\\n")])
    }

    // MARK: - Inline: Hard Line Breaks (AC-INL-029, AC-INL-030)

    func test_INL029_trailingSpacesHardBreak() {
        let result = parser.parseInline("line1  \nline2")
        XCTAssertEqual(result, [.text("line1"), .hardBreak, .text("line2")])
    }

    func test_INL030_backslashHardBreak() {
        let result = parser.parseInline("line1\\\nline2")
        XCTAssertEqual(result, [.text("line1"), .hardBreak, .text("line2")])
    }

    // MARK: - Edge Cases (AC-EDG)

    func test_EDG001_emptyInput() {
        let result = parser.parse("")
        XCTAssertEqual(result, [])
    }

    func test_EDG002_onlyBlankLines() {
        let result = parser.parse("\n\n\n")
        XCTAssertTrue(result.allSatisfy { $0 == .blank })
    }

    func test_EDG003_nestedBoldInsideItalic() {
        let result = parser.parseInline("*text **bold** text*")
        XCTAssertEqual(result, [.italic([.text("text "), .bold([.text("bold")]), .text(" text")])])
    }

    func test_EDG004_nestedItalicInsideBold() {
        let result = parser.parseInline("**text *italic* text**")
        XCTAssertEqual(result, [.bold([.text("text "), .italic([.text("italic")]), .text(" text")])])
    }

    func test_EDG005_unclosedCodeFence() {
        let result = parser.parse("```\ncode\nmore code")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\nmore code\n")])
    }

    func test_EDG006_nestedBlockquote() {
        let result = parser.parse("> > nested")
        if case .blockquote(let outer) = result.first {
            if case .blockquote(let inner) = outer.first {
                XCTAssertEqual(inner, [.paragraph([.text("nested")])])
            } else {
                XCTFail("Expected inner blockquote")
            }
        } else {
            XCTFail("Expected outer blockquote")
        }
    }

    func test_EDG007_codeSpanPreventsFormatting() {
        let result = parser.parseInline("`**not bold**`")
        XCTAssertEqual(result, [.code("**not bold**")])
    }

    func test_EDG008_hashOnlyHeading() {
        let result = parser.parse("#")
        XCTAssertEqual(result, [.heading(level: 1, content: [])])
    }

    func test_EDG009_ruleInsideCodeBlock() {
        let result = parser.parse("```\n---\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "---\n")])
    }

    func test_EDG010_unevenTableColumns() {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 | 3 |"
        // Should not crash
        let result = parser.parse(source)
        XCTAssertFalse(result.isEmpty)
    }

    func test_EDG011_mixedListMarkers() {
        let result = parser.parse("- A\n* B\n+ C")
        if case .unorderedList(let items) = result.first {
            XCTAssertEqual(items.count, 3)
        } else {
            XCTFail("Expected unordered list")
        }
    }

    func test_EDG012_longInput() {
        let longSource = (0..<1000).map { "Line \($0)" }.joined(separator: "\n")
        let result = parser.parse(longSource)
        XCTAssertFalse(result.isEmpty)
    }

    func test_EDG013_whitespaceOnlyBlank() {
        let result = parser.parse("   \n\t")
        XCTAssertTrue(result.allSatisfy { $0 == .blank })
    }

    func test_EDG014_paragraphMergingWhitespace() {
        let result = parser.parse("  Hello  \n  World  ")
        XCTAssertEqual(result, [.paragraph([.text("Hello World")])])
    }

    func test_EDG016_setextAmbiguity() {
        // text followed by --- should be paragraph + horizontal rule (not setext heading)
        let result = parser.parse("text\n---")
        XCTAssertEqual(result, [.paragraph([.text("text")]), .horizontalRule])
    }

    func test_EDG018_mixedHorizontalRuleChars() {
        // Mixed characters should NOT produce a horizontal rule
        let result = parser.parse("- * -")
        // This should be an unordered list or paragraph, not a horizontal rule
        XCTAssertNotEqual(result, [.horizontalRule])
    }

    func test_EDG019_overlappingEmphasis() {
        let result = parser.parseInline("*text **bold** text*")
        XCTAssertEqual(result, [.italic([.text("text "), .bold([.text("bold")]), .text(" text")])])
    }

    // MARK: - File Parsing

    func test_parseFile_success() throws {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("test_markdown_\(UUID().uuidString).md")
        try "# Hello\n\nWorld".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let result = try parser.parseFile(at: fileURL)
        XCTAssertEqual(result, [
            .heading(level: 1, content: [.text("Hello")]),
            .blank,
            .paragraph([.text("World")])
        ])
    }

    func test_parseFile_missingFile() {
        let badURL = URL(fileURLWithPath: "/nonexistent/file.md")
        XCTAssertThrowsError(try parser.parseFile(at: badURL)) { error in
            XCTAssertTrue(error is SourceFileError)
        }
    }

    // MARK: - Streaming

    func test_streaming_matchesParse() async {
        let source = """
        # Title

        Paragraph with **bold** text.

        - Item 1
        - Item 2

        ```swift
        let x = 1
        ```

        > A quote

        ---
        """
        let parseResult = parser.parse(source)
        var streamResult: [MarkdownBlock] = []
        for await block in parser.parseStream(source) {
            streamResult.append(block)
        }
        XCTAssertEqual(parseResult, streamResult)
    }

    // MARK: - Additional Coverage

    func test_multipleBlocks() {
        let source = """
        # Heading

        Paragraph one.

        Paragraph two.

        - List item

        ```
        code
        ```
        """
        let result = parser.parse(source)
        XCTAssertGreaterThan(result.count, 5)
    }

    func test_codeFenceFourBackticks() {
        let result = parser.parse("````\ncode\n````")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "code\n")])
    }

    func test_headingNoSpaceNotHeading() {
        // #tag should not be a heading (no space after #)
        let result = parser.parse("#tag")
        XCTAssertEqual(result, [.paragraph([.text("#tag")])])
    }

    func test_unorderedListNilStartNumber() {
        let result = parser.parse("- Item")
        if case .unorderedList(let items) = result.first {
            XCTAssertNil(items[0].startNumber)
        } else {
            XCTFail("Expected unordered list")
        }
    }

    func test_complexInline() {
        let result = parser.parseInline("**bold** and *italic* and `code` and [link](url)")
        XCTAssertEqual(result, [
            .bold([.text("bold")]),
            .text(" and "),
            .italic([.text("italic")]),
            .text(" and "),
            .code("code"),
            .text(" and "),
            .link(text: [.text("link")], url: "url")
        ])
    }

    func test_blockquoteWithList() {
        let result = parser.parse("> - Item 1\n> - Item 2")
        if case .blockquote(let blocks) = result.first {
            if case .unorderedList(let items) = blocks.first {
                XCTAssertEqual(items.count, 2)
            } else {
                XCTFail("Expected unordered list inside blockquote")
            }
        } else {
            XCTFail("Expected blockquote")
        }
    }

    func test_tableNoBody() {
        let source = "| A | B |\n| --- | --- |"
        let result = parser.parse(source)
        if case .table(let header, let alignments, let rows) = result.first {
            XCTAssertEqual(header.count, 2)
            XCTAssertEqual(alignments.count, 2)
            XCTAssertEqual(rows.count, 0)
        } else {
            XCTFail("Expected table")
        }
    }

    func test_horizontalRuleLong() {
        let result = parser.parse("----------")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_horizontalRuleUnderscoresWithSpaces() {
        let result = parser.parse("_ _ _")
        XCTAssertEqual(result, [.horizontalRule])
    }

    func test_codeFenceWithLanguageAndSpaces() {
        let result = parser.parse("```  python  \nprint('hi')\n```")
        if case .codeBlock(let lang, _) = result.first {
            XCTAssertEqual(lang, "python")
        } else {
            XCTFail("Expected code block")
        }
    }

    func test_emptyCodeBlock() {
        let result = parser.parse("```\n```")
        XCTAssertEqual(result, [.codeBlock(language: nil, code: "\n")])
    }

    func test_inlineImageAndLink() {
        let result = parser.parseInline("[![alt](img)](url)")
        // Outer link with inner image as text
        if case .link(let text, let url) = result.first {
            XCTAssertEqual(url, "url")
            if case .image(let alt, let imgUrl) = text.first {
                XCTAssertEqual(alt, [.text("alt")])
                XCTAssertEqual(imgUrl, "img")
            } else {
                XCTFail("Expected image inside link text")
            }
        } else {
            XCTFail("Expected link")
        }
    }
}
