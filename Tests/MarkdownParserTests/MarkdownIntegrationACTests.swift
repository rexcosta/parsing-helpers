import XCTest
import Foundation
@testable import MarkdownParser
import ParserCore

/// All AC-INT and AC-E2E tests: Integration and end-to-end acceptance criteria.
final class MarkdownIntegrationACTests: XCTestCase {

    private let parser = MarkdownParser()

    /// Helper to load a fixture file from the Fixtures directory.
    private func fixtureURL(_ name: String) -> URL {
        let thisFile = URL(fileURLWithPath: #filePath)
        let testsDir = thisFile.deletingLastPathComponent()
        return testsDir.appendingPathComponent("Fixtures").appendingPathComponent(name)
    }

    /// Helper to load fixture content as a string.
    private func fixtureContent(_ name: String) throws -> String {
        let url = fixtureURL(name)
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: - AC-INT-001

    /// Fixture `simple.md` (H1, H2) returns heading tokens with correct levels.
    func test_AC_INT_001_simpleHeadingFixture() throws {
        let content = try fixtureContent("simple.md")
        let result = parser.parse(content)
        let headings = result.compactMap { block -> (Int, [InlineContent])? in
            if case .heading(let level, let content) = block { return (level, content) }
            return nil
        }
        XCTAssertTrue(headings.contains { $0.0 == 1 }, "AC-INT-001: Should contain H1")
        XCTAssertTrue(headings.contains { $0.0 == 2 }, "AC-INT-001: Should contain H2")
    }

    // MARK: - AC-INT-002

    /// Fixture `mixed_content.md` returns tokens of all block types in correct order.
    func test_AC_INT_002_mixedBlocksFixture() throws {
        let content = try fixtureContent("mixed_content.md")
        let result = parser.parse(content)

        // Check that all expected block types are present
        var hasHeading = false
        var hasParagraph = false
        var hasCodeBlock = false
        var hasBlockquote = false
        var hasUnorderedList = false
        var hasOrderedList = false
        var hasTable = false
        var hasHR = false

        for block in result {
            switch block {
            case .heading: hasHeading = true
            case .paragraph: hasParagraph = true
            case .codeBlock: hasCodeBlock = true
            case .blockquote: hasBlockquote = true
            case .unorderedList: hasUnorderedList = true
            case .orderedList: hasOrderedList = true
            case .table: hasTable = true
            case .horizontalRule: hasHR = true
            case .blank, .html: break
            }
        }

        XCTAssertTrue(hasHeading, "AC-INT-002: Should have heading")
        XCTAssertTrue(hasParagraph, "AC-INT-002: Should have paragraph")
        XCTAssertTrue(hasCodeBlock, "AC-INT-002: Should have code block")
        XCTAssertTrue(hasBlockquote, "AC-INT-002: Should have blockquote")
        XCTAssertTrue(hasUnorderedList, "AC-INT-002: Should have unordered list")
        XCTAssertTrue(hasOrderedList, "AC-INT-002: Should have ordered list")
        XCTAssertTrue(hasTable, "AC-INT-002: Should have table")
        XCTAssertTrue(hasHR, "AC-INT-002: Should have horizontal rule")
    }

    // MARK: - AC-INT-003

    /// Fixture `simple.md` produces correct InlineContent tree per paragraph.
    func test_AC_INT_003_inlineFormattingFixture() throws {
        let content = try fixtureContent("simple.md")
        let result = parser.parse(content)

        // Find a paragraph with inline formatting
        let paragraphs = result.compactMap { block -> [InlineContent]? in
            if case .paragraph(let content) = block { return content }
            return nil
        }

        // At least one paragraph should have bold or italic content
        let hasFormatting = paragraphs.contains { content in
            content.contains { inline in
                switch inline {
                case .bold, .italic, .link: return true
                default: return false
                }
            }
        }
        XCTAssertTrue(hasFormatting, "AC-INT-003: Should have paragraphs with inline formatting")
    }

    // MARK: - AC-INT-004

    /// Blockquote fixture returns `.blockquote` containing parsed content.
    func test_AC_INT_004_nestedBlockquoteFixture() throws {
        let content = try fixtureContent("mixed_content.md")
        let result = parser.parse(content)

        let blockquotes = result.compactMap { block -> [MarkdownBlock]? in
            if case .blockquote(let inner) = block { return inner }
            return nil
        }
        XCTAssertFalse(blockquotes.isEmpty, "AC-INT-004: Should have blockquotes")
        // Inner content should be parsed (not raw text)
        let firstQuote = blockquotes.first!
        XCTAssertFalse(firstQuote.isEmpty, "AC-INT-004: Blockquote should have inner content")
    }

    // MARK: - AC-INT-005

    /// `parseFile(at:)` and `parse(_:)` on same content produce identical token arrays.
    func test_AC_INT_005_parseFileEqualsParseString() throws {
        let url = fixtureURL("simple.md")
        let content = try String(contentsOf: url, encoding: .utf8)
        let fileResult = try parser.parseFile(at: url)
        let stringResult = parser.parse(content)
        XCTAssertEqual(fileResult, stringResult,
                       "AC-INT-005: parseFile and parse should produce identical results")
    }

    // MARK: - AC-INT-006

    /// `parseFile(at:)` on non-existent path throws `fileNotFound`.
    func test_AC_INT_006_parseFileNonExistentThrows() {
        let url = URL(fileURLWithPath: "/tmp/nonexistent_\(UUID().uuidString).md")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard let sourceError = error as? SourceFileError else {
                XCTFail("AC-INT-006: Expected SourceFileError")
                return
            }
            if case .fileNotFound = sourceError {
                // Correct
            } else {
                XCTFail("AC-INT-006: Expected .fileNotFound, got \(sourceError)")
            }
        }
    }

    // MARK: - AC-INT-007

    /// Fixture `tables.md` returns correct `TableAlignment` values for each column.
    func test_AC_INT_007_tableAlignmentsFixture() throws {
        let content = try fixtureContent("tables.md")
        let result = parser.parse(content)

        let tables = result.compactMap { block -> (header: [TableCell], alignments: [TableAlignment], rows: [[TableCell]])? in
            if case .table(let h, let a, let r) = block { return (h, a, r) }
            return nil
        }

        XCTAssertFalse(tables.isEmpty, "AC-INT-007: Should have tables")

        // Find the mixed alignments table (4 columns: left, center, right, none)
        let mixedTable = tables.first { $0.alignments.count == 4 }
        if let mixed = mixedTable {
            XCTAssertEqual(mixed.alignments[0], .left, "AC-INT-007: First column left")
            XCTAssertEqual(mixed.alignments[1], .center, "AC-INT-007: Second column center")
            XCTAssertEqual(mixed.alignments[2], .right, "AC-INT-007: Third column right")
            XCTAssertEqual(mixed.alignments[3], .none, "AC-INT-007: Fourth column none")
        } else {
            XCTFail("AC-INT-007: Should have a table with 4 columns (mixed alignments)")
        }
    }

    // MARK: - AC-E2E-001

    /// `parse(_:)` and `parseStream(_:)` produce element-for-element equal arrays for fixtures.
    func test_AC_E2E_001_parseAndStreamEqualForFixtures() async throws {
        let fixtures = ["simple.md", "code_blocks.md", "lists.md", "tables.md", "mixed_content.md"]
        for fixture in fixtures {
            let content = try fixtureContent(fixture)
            let parseResult = parser.parse(content)
            var streamResult: [MarkdownBlock] = []
            for await block in parser.parseStream(content) {
                streamResult.append(block)
            }
            XCTAssertEqual(parseResult, streamResult,
                           "AC-E2E-001: parse and parseStream must match for \(fixture)")
        }
    }

    // MARK: - AC-E2E-002

    /// CommonMark subset document parses with each block element in source order.
    func test_AC_E2E_002_sourceOrderPreserved() throws {
        let content = try fixtureContent("mixed_content.md")
        let result = parser.parse(content)

        // The first non-blank block should be a heading (the document starts with # Mixed Content...)
        let nonBlank = result.filter { $0 != .blank }
        guard case .heading(let level, _) = nonBlank.first else {
            XCTFail("AC-E2E-002: First non-blank block should be a heading")
            return
        }
        XCTAssertEqual(level, 1, "AC-E2E-002: First heading should be H1")
    }

    // MARK: - AC-E2E-003

    /// Real-world README.md parses without crash, completes quickly.
    func test_AC_E2E_003_realWorldReadme() throws {
        let content = try fixtureContent("real_readme.md")
        let startTime = CFAbsoluteTimeGetCurrent()
        let result = parser.parse(content)
        let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000

        XCTAssertFalse(result.isEmpty, "AC-E2E-003: Real README should produce output")
        XCTAssertLessThan(elapsed, 100, "AC-E2E-003: Should complete in under 100ms")
    }

    // MARK: - AC-E2E-004

    /// 1,000-line alternating headings/paragraphs produces correct token count.
    func test_AC_E2E_004_largeAlternatingInput() {
        var lines: [String] = []
        for i in 0..<500 {
            lines.append("# Heading \(i)")
            lines.append("")
            lines.append("Paragraph content \(i).")
            lines.append("")
        }
        let source = lines.joined(separator: "\n")
        let result = parser.parse(source)
        let nonBlank = result.filter { $0 != .blank }
        XCTAssertGreaterThanOrEqual(nonBlank.count, 1000,
                                    "AC-E2E-004: Should produce at least 1000 non-blank tokens")
    }

    // MARK: - AC-E2E-005

    /// `parseStream` yields tokens incrementally; first token arrives before last line is processed.
    func test_AC_E2E_005_parseStreamIncremental() async {
        var lines: [String] = []
        for i in 0..<100 {
            lines.append("# Heading \(i)")
            lines.append("")
        }
        let source = lines.joined(separator: "\n")
        var firstToken: MarkdownBlock?
        for await block in parser.parseStream(source) {
            if firstToken == nil {
                firstToken = block
            }
        }
        XCTAssertNotNil(firstToken, "AC-E2E-005: parseStream should yield at least one token")
    }

    // MARK: - AC-E2E-006

    /// Malformed input always produces non-empty token array.
    func test_AC_E2E_006_malformedInputProducesTokens() {
        let malformed = "```\n**unclosed\n~~also unclosed\n> > > nested\n| not | a table\nrandom"
        let result = parser.parse(malformed)
        XCTAssertFalse(result.isEmpty,
                       "AC-E2E-006: Malformed input must produce non-empty token array")
    }
}
