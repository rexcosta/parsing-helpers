import XCTest
import ParserCore

final class DiagnosticCollectionTests: XCTestCase {

    let testRange = SourceRange(
        start: SourcePosition(offset: 0, line: 0, column: 0),
        end: SourcePosition(offset: 5, line: 0, column: 5)
    )

    func test_DCL001_initEmpty() {
        let collection = DiagnosticCollection()
        XCTAssertTrue(collection.isEmpty)
        XCTAssertEqual(collection.count, 0)
    }

    func test_DCL009_initFromArray() {
        let diags = [Diagnostic.error("e", at: testRange), Diagnostic.warning("w", at: testRange)]
        let collection = DiagnosticCollection(diags)
        XCTAssertEqual(collection.count, 2)
    }

    func test_DCL002_append() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("test", at: testRange))
        XCTAssertEqual(collection.count, 1)
    }

    func test_DCL003_hasErrors() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("e", at: testRange))
        XCTAssertTrue(collection.hasErrors)
    }

    func test_DCL004_hasWarnings() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.warning("w", at: testRange))
        XCTAssertTrue(collection.hasWarnings)
    }

    func test_DCL005_errorsFilter() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("e", at: testRange))
        collection.append(Diagnostic.warning("w", at: testRange))
        collection.append(Diagnostic.info("i", at: testRange))
        XCTAssertEqual(collection.errors.count, 1)
        XCTAssertEqual(collection.errors.first?.severity, .error)
    }

    func test_DCL006_warningsFilter() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("e", at: testRange))
        collection.append(Diagnostic.warning("w", at: testRange))
        XCTAssertEqual(collection.warnings.count, 1)
        XCTAssertEqual(collection.warnings.first?.severity, .warning)
    }

    func test_DCL007_allInsertionOrder() {
        var collection = DiagnosticCollection()
        let d1 = Diagnostic.error("first", at: testRange)
        let d2 = Diagnostic.warning("second", at: testRange)
        let d3 = Diagnostic.info("third", at: testRange)
        collection.append(d1)
        collection.append(d2)
        collection.append(d3)
        let all = collection.all
        XCTAssertEqual(all[0].message, "first")
        XCTAssertEqual(all[1].message, "second")
        XCTAssertEqual(all[2].message, "third")
    }

    func test_DCL008_sequence() {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("a", at: testRange))
        collection.append(Diagnostic.warning("b", at: testRange))
        let messages = collection.map(\.message)
        XCTAssertEqual(messages, ["a", "b"])
    }

    func test_DCL010_count() {
        var collection = DiagnosticCollection()
        XCTAssertEqual(collection.count, 0)
        collection.append(Diagnostic.error("a", at: testRange))
        XCTAssertEqual(collection.count, 1)
        collection.append(Diagnostic.error("b", at: testRange))
        XCTAssertEqual(collection.count, 2)
    }

    func test_DCL011_isEmpty() {
        let empty = DiagnosticCollection()
        XCTAssertTrue(empty.isEmpty)
        var nonEmpty = DiagnosticCollection()
        nonEmpty.append(Diagnostic.error("a", at: testRange))
        XCTAssertFalse(nonEmpty.isEmpty)
    }

    func test_EDG007_zeroDiagnostics() {
        let collection = DiagnosticCollection()
        XCTAssertFalse(collection.hasErrors)
        XCTAssertFalse(collection.hasWarnings)
    }

    func test_equatable() {
        let d1 = Diagnostic.error("a", at: testRange)
        let a = DiagnosticCollection([d1])
        let b = DiagnosticCollection([d1])
        XCTAssertEqual(a, b)
    }

    func test_codableRoundTrip() throws {
        var collection = DiagnosticCollection()
        collection.append(Diagnostic.error("e", at: testRange, code: "E001"))
        collection.append(Diagnostic.warning("w", at: testRange))
        let data = try JSONEncoder().encode(collection)
        let decoded = try JSONDecoder().decode(DiagnosticCollection.self, from: data)
        XCTAssertEqual(collection, decoded)
    }
}
