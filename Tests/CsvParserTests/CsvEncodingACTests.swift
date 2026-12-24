import XCTest
import ParserCore
@testable import CsvParser

/// AC-ENC-001 through AC-ENC-010: Encoding and BOM handling acceptance criteria.
final class CsvEncodingACTests: XCTestCase {

    // MARK: - AC-ENC-001
    /// UTF-8 input without BOM is parsed correctly (default encoding).
    func test_AC_ENC_001_utf8WithoutBOM() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,b,c\n1,2,3\n")
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-002
    /// UTF-8 BOM (`EF BB BF`) at the start of the file is stripped and does not appear in the first field.
    func test_AC_ENC_002_utf8BOMStripped() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // UTF-8 BOM: U+FEFF encoded as EF BB BF in UTF-8
        let bom = "\u{FEFF}"
        let doc = parser.parse(bom + "a,b\n1,2\n")
        XCTAssertEqual(doc.rows[0].fields[0].value, "a", "UTF-8 BOM should be stripped from first field")
        XCTAssertFalse(doc.rows[0].fields[0].value.hasPrefix("\u{FEFF}"))
    }

    // MARK: - AC-ENC-003
    /// UTF-16 LE BOM is detected and the file content is transcoded (file-based APIs only).
    /// This test creates a temp file with UTF-16 LE BOM + content and parses via parseFile.
    func test_AC_ENC_003_utf16LEBOM() throws {
        let content = "a,b\n1,2\n"
        let data = Data([0xFF, 0xFE]) + (content.data(using: .utf16LittleEndian) ?? Data())
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_003_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = try parser.parseFile(at: tempURL)
        XCTAssertGreaterThan(doc.rowCount, 0)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-004
    /// UTF-16 BE BOM is detected and the file content is transcoded (file-based APIs only).
    func test_AC_ENC_004_utf16BEBOM() throws {
        let content = "a,b\n1,2\n"
        let data = Data([0xFE, 0xFF]) + (content.data(using: .utf16BigEndian) ?? Data())
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_004_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = try parser.parseFile(at: tempURL)
        XCTAssertGreaterThan(doc.rowCount, 0)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-005
    /// UTF-32 LE BOM is detected and the file content is transcoded.
    func test_AC_ENC_005_utf32LEBOM() throws {
        let content = "a,b\n1,2\n"
        let data = Data([0xFF, 0xFE, 0x00, 0x00]) + (content.data(using: .utf32LittleEndian) ?? Data())
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_005_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = try parser.parseFile(at: tempURL)
        XCTAssertGreaterThan(doc.rowCount, 0)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-006
    /// UTF-32 BE BOM is detected and the file content is transcoded.
    func test_AC_ENC_006_utf32BEBOM() throws {
        let content = "a,b\n1,2\n"
        let data = Data([0x00, 0x00, 0xFE, 0xFF]) + (content.data(using: .utf32BigEndian) ?? Data())
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_006_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = try parser.parseFile(at: tempURL)
        XCTAssertGreaterThan(doc.rowCount, 0)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-007
    /// A BOM appearing mid-file (not at byte offset 0) is treated as regular content, not stripped.
    func test_AC_ENC_007_midFileBOMTreatedAsContent() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let input = "a,b\n\u{FEFF}c,d\n"
        let doc = parser.parse(input)
        // The BOM in the second row should be preserved as content
        XCTAssertTrue(doc.rows[1].fields[0].value.contains("\u{FEFF}"),
                       "BOM mid-file should be treated as regular content")
    }

    // MARK: - AC-ENC-008
    /// Invalid byte sequences in the input cause the file reader to throw `invalidEncoding`.
    func test_AC_ENC_008_invalidByteSequences() throws {
        // Create a file with invalid UTF-8 byte sequence
        var data = Data("a,b\n".utf8)
        data.append(contentsOf: [0xFF, 0xFE])  // Invalid UTF-8 bytes
        data.append(contentsOf: ",d\n".utf8)
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_008_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        // SourceFileReader detects 0xFF 0xFE as a UTF-16 LE BOM and attempts
        // UTF-16 LE decoding of the remaining bytes, which fails → invalidEncoding.
        XCTAssertThrowsError(try parser.parseFile(at: tempURL)) { error in
            guard let csvError = error as? SourceFileError else {
                XCTFail("Expected SourceFileError, got \(type(of: error))")
                return
            }
            if case .invalidEncoding = csvError {
                // expected
            } else {
                XCTFail("Expected invalidEncoding, got \(csvError)")
            }
        }
    }

    // MARK: - AC-ENC-009
    /// A configurable encoding override forces a specific decoding, bypassing BOM detection.
    func test_AC_ENC_009_encodingOverride() throws {
        let content = "a,b\n1,2\n"
        let data = content.data(using: .utf8)!
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("ac_enc_009_\(UUID().uuidString).csv")
        try data.write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false, encoding: .utf8))
        let doc = try parser.parseFile(at: tempURL)
        XCTAssertEqual(doc.rowCount, 2)
        XCTAssertEqual(doc.rows[0].fields[0].value, "a")
    }

    // MARK: - AC-ENC-010
    /// A file containing only a BOM and no data produces an empty document with zero rows.
    func test_AC_ENC_010_bomOnlyProducesEmptyDocument() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let bom = "\u{FEFF}"
        let doc = parser.parse(bom)
        XCTAssertEqual(doc.rowCount, 0, "BOM-only input should produce zero rows")
    }
}
