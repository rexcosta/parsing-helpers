import XCTest
import ParserCore

final class SourceFileReaderTests: XCTestCase {

    let reader = SourceFileReader()

    func createTempFile(name: String, bytes: [UInt8]) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try Data(bytes).write(to: url)
        return url
    }

    func test_FIL002_readValidFile() throws {
        let url = try createTempFile(name: "test.txt", bytes: Array("hello world".utf8))
        let content = try reader.read(at: url)
        XCTAssertEqual(content, "hello world")
    }

    func test_FIL003_fileNotFound() {
        let url = URL(fileURLWithPath: "/nonexistent/path/file.txt")
        XCTAssertThrowsError(try reader.read(at: url)) { error in
            guard let fileError = error as? SourceFileError else {
                XCTFail("Expected SourceFileError, got \(error)")
                return
            }
            if case .fileNotFound(let errorURL) = fileError {
                XCTAssertEqual(errorURL, url)
            } else {
                XCTFail("Expected fileNotFound, got \(fileError)")
            }
        }
    }

    func test_FIL004_invalidEncoding() throws {
        let url = try createTempFile(name: "bad.txt", bytes: [0x80, 0x81, 0x82, 0x83])
        XCTAssertThrowsError(try reader.read(at: url)) { error in
            guard let fileError = error as? SourceFileError else {
                XCTFail("Expected SourceFileError, got \(error)")
                return
            }
            if case .invalidEncoding = fileError {
                // Expected
            } else {
                XCTFail("Expected invalidEncoding, got \(fileError)")
            }
        }
    }

    func test_FIL005_bomStripped() throws {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let content = Array("hello".utf8)
        let url = try createTempFile(name: "bom.txt", bytes: bom + content)
        let result = try reader.read(at: url)
        XCTAssertEqual(result, "hello")
    }

    func test_FIL008_emptyFile() throws {
        let url = try createTempFile(name: "empty.txt", bytes: [])
        let content = try reader.read(at: url)
        XCTAssertEqual(content, "")
    }

    func test_FIL009_bomOnlyFile() throws {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let url = try createTempFile(name: "bom_only.txt", bytes: bom)
        let content = try reader.read(at: url)
        XCTAssertEqual(content, "")
    }

    func test_FIL006_errorConformance() {
        let url = URL(fileURLWithPath: "/test.txt")
        let a = SourceFileError.fileNotFound(url)
        let b = SourceFileError.fileNotFound(url)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(SourceFileError.fileNotFound(url), SourceFileError.invalidEncoding(url))
    }

    func test_FIL010_readerIsSendable() {
        let r: any Sendable = reader
        XCTAssertNotNil(r)
    }
}
