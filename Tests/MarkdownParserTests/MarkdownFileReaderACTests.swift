import XCTest
import Foundation
@testable import MarkdownParser
import ParserCore

/// All AC-FR tests: File reader acceptance criteria.
final class MarkdownFileReaderACTests: XCTestCase {

    private let parser = MarkdownParser()
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownFileReaderACTests_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func writeTemp(_ name: String, data: Data) -> URL {
        let url = tempDir.appendingPathComponent(name)
        try! data.write(to: url)
        return url
    }

    private func writeTemp(_ name: String, content: String) -> URL {
        writeTemp(name, data: Data(content.utf8))
    }

    // MARK: - AC-FR-001

    /// `parseFile(at:)` reads a file and returns parsed blocks.
    func test_AC_FR_001_parseFileReturnsBlocks() throws {
        let url = writeTemp("test.md", content: "# Hello\n\nWorld")
        let result = try parser.parseFile(at: url)
        XCTAssertFalse(result.isEmpty, "AC-FR-001: parseFile should return parsed blocks")
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Hello")])))
    }

    // MARK: - AC-FR-002

    /// Non-existent file path throws `fileNotFound` error.
    func test_AC_FR_002_nonExistentFileThrowsFileNotFound() {
        let url = tempDir.appendingPathComponent("nonexistent.md")
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard let sourceError = error as? SourceFileError else {
                XCTFail("AC-FR-002: Expected SourceFileError")
                return
            }
            if case .fileNotFound = sourceError {
                // Correct
            } else {
                XCTFail("AC-FR-002: Expected .fileNotFound, got \(sourceError)")
            }
        }
    }

    /// A folder is there but cannot be read, so it throws `readFailed`.
    func test_AC_FR_002_folderThrowsReadFailed() {
        XCTAssertThrowsError(try parser.parseFile(at: tempDir)) { error in
            XCTAssertEqual(error as? SourceFileError, .readFailed(tempDir))
        }
    }

    // MARK: - AC-FR-003

    /// Valid UTF-8 file content is passed to `parse(_:)` after BOM stripping.
    func test_AC_FR_003_validUTF8Parsed() throws {
        let url = writeTemp("utf8.md", content: "# Valid UTF-8\n\nParagraph text.")
        let result = try parser.parseFile(at: url)
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Valid UTF-8")])),
                      "AC-FR-003: Valid UTF-8 content parsed correctly")
    }

    // MARK: - AC-FR-004

    /// UTF-8 BOM is silently stripped; no BOM-containing `.text` token produced.
    func test_AC_FR_004_utf8BOMStripped() throws {
        let bom = Data([0xEF, 0xBB, 0xBF])
        let content = "# Title".data(using: .utf8)!
        let url = writeTemp("bom.md", data: bom + content)
        let result = try parser.parseFile(at: url)

        // Check that no text contains BOM characters
        for block in result {
            if case .heading(_, let inlineContent) = block {
                for inline in inlineContent {
                    if case .text(let text) = inline {
                        XCTAssertFalse(text.contains("\u{FEFF}"),
                                       "AC-FR-004: BOM character should not appear in text")
                    }
                }
            }
        }
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Title")])),
                      "AC-FR-004: Content after BOM parsed correctly")
    }

    // MARK: - AC-FR-005

    /// CRLF line endings are normalized to `\n` before parsing.
    func test_AC_FR_005_crlfNormalized() throws {
        let url = writeTemp("crlf.md", content: "# Title\r\n\r\nParagraph")
        let result = try parser.parseFile(at: url)
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Title")])),
                      "AC-FR-005: CRLF should be normalized, heading parsed")
        let paragraphs = result.filter { if case .paragraph = $0 { return true } else { return false } }
        XCTAssertFalse(paragraphs.isEmpty, "AC-FR-005: Paragraph after CRLF-separated heading")
    }

    // MARK: - AC-FR-006

    /// CR-only line endings are normalized to `\n` before parsing.
    func test_AC_FR_006_crOnlyNormalized() throws {
        let url = writeTemp("cr.md", content: "# Title\r\rParagraph")
        let result = try parser.parseFile(at: url)
        XCTAssertTrue(result.contains(.heading(level: 1, content: [.text("Title")])),
                      "AC-FR-006: CR-only should be normalized, heading parsed")
    }

    // MARK: - AC-FR-007

    /// Invalid UTF-8 bytes throw `invalidEncoding` error.
    func test_AC_FR_007_invalidUTF8ThrowsInvalidEncoding() {
        // Construct bytes that are not valid UTF-8
        let invalidData = Data([0x80, 0x81, 0x82, 0x83, 0x84, 0x85])
        let url = writeTemp("invalid.md", data: invalidData)
        XCTAssertThrowsError(try parser.parseFile(at: url)) { error in
            guard let sourceError = error as? SourceFileError else {
                XCTFail("AC-FR-007: Expected SourceFileError")
                return
            }
            if case .invalidEncoding = sourceError {
                // Correct
            } else {
                XCTFail("AC-FR-007: Expected .invalidEncoding, got \(sourceError)")
            }
        }
    }

    // MARK: - AC-FR-008

    /// Empty (zero-byte) file returns empty token array `[]`.
    func test_AC_FR_008_emptyFileReturnsEmptyArray() throws {
        let url = writeTemp("empty.md", data: Data())
        let result = try parser.parseFile(at: url)
        XCTAssertEqual(result, [], "AC-FR-008: Empty file should return empty array")
    }
}
