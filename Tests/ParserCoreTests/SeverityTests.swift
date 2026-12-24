import XCTest
import ParserCore

final class SeverityTests: XCTestCase {

    func test_SEV001_cases() {
        let cases: [Severity] = [.info, .warning, .error]
        XCTAssertEqual(cases.count, 3)
    }

    func test_SEV002_equatable() {
        XCTAssertEqual(Severity.error, Severity.error)
        XCTAssertNotEqual(Severity.error, Severity.warning)
    }

    func test_SEV002_hashable() {
        var set = Set<Severity>()
        set.insert(.error)
        set.insert(.error)
        XCTAssertEqual(set.count, 1)
    }

    func test_SEV003_ordering() {
        XCTAssertTrue(Severity.error > Severity.warning)
        XCTAssertTrue(Severity.warning > Severity.info)
        XCTAssertTrue(Severity.error > Severity.info)
    }

    func test_SEV003_sorted() {
        let sorted = [Severity.error, Severity.info, Severity.warning].sorted()
        XCTAssertEqual(sorted, [.info, .warning, .error])
    }

    func test_codableRoundTrip() throws {
        for severity in [Severity.info, .warning, .error] {
            let data = try JSONEncoder().encode(severity)
            let decoded = try JSONDecoder().decode(Severity.self, from: data)
            XCTAssertEqual(severity, decoded)
        }
    }
}
