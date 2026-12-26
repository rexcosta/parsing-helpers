import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlEnumTests: XCTestCase {
    private let parser = DbmlParser()

    // AC-ENM-001
    func test_AC_ENM_001_enumWithThreeValues() {
        // enum status { draft\n published\n archived } parses with three EnumValue entries
        let source = """
        Enum status {
          draft
          published
          archived
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.count, 1)
        XCTAssertEqual(result.schema?.enums.first?.name, "status")
        XCTAssertEqual(result.schema?.enums.first?.values.count, 3)
        XCTAssertEqual(result.schema?.enums.first?.values[0].name, "draft")
        XCTAssertEqual(result.schema?.enums.first?.values[1].name, "published")
        XCTAssertEqual(result.schema?.enums.first?.values[2].name, "archived")
    }

    // AC-ENM-002
    func test_AC_ENM_002_schemaQualifiedEnum() {
        // enum schema1.status { draft } parses with schema == "schema1" and name == "status"
        let source = """
        Enum schema1.status {
          draft
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.schema, "schema1")
        XCTAssertEqual(result.schema?.enums.first?.name, "status")
    }

    // AC-ENM-003
    func test_AC_ENM_003_enumValueWithNote() {
        // Enum value with note: draft [note: 'initial state'] parses with .note(...) setting
        let source = """
        Enum status {
          draft [note: 'initial state']
        }
        """
        let result = parser.parse(source)
        let enumVal = result.schema?.enums.first?.values.first
        XCTAssertNotNil(enumVal)
        if case .note(let n) = enumVal?.settings.first {
            XCTAssertEqual(n.text, "initial state")
        } else {
            XCTFail("Expected note setting on enum value")
        }
    }

    // AC-ENM-004
    func test_AC_ENM_004_quotedEnumValue() {
        // Enum value with spaces in double quotes parses with name == "work in progress"
        let source = """
        Enum status {
          "work in progress"
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.first?.values.first?.name, "work in progress")
    }

    // AC-ENM-005
    func test_AC_ENM_005_emptyEnum() {
        // Empty enum status { } parses with zero values
        let result = parser.parse("Enum status { }")
        XCTAssertEqual(result.schema?.enums.first?.values.count, 0)
    }

    // AC-ENM-006
    func test_AC_ENM_006_enumSourceRange() {
        // The AST range spans from the enum keyword through the closing }
        let source = "Enum status { draft }"
        let result = parser.parse(source)
        let range = result.schema?.enums.first?.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.start.offset, 0)
        XCTAssertEqual(range?.end.offset, source.utf8.count)
    }

    // AC-ENM-007
    func test_AC_ENM_007_multipleEnums() {
        // Multiple enum definitions in a file parse as separate EnumDefinition entries
        let source = """
        Enum status {
          draft
        }
        Enum priority {
          low
          high
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.enums.count, 2)
    }

    // AC-ENM-008
    func test_AC_ENM_008_enumValuesSeparatedByNewlines() {
        // Enum values separated by newlines (no explicit separators) parse correctly
        let source = """
        Enum status {
          draft
          published
          archived
        }
        """
        let result = parser.parse(source)
        let values = result.schema?.enums.first?.values ?? []
        XCTAssertEqual(values.count, 3)
        XCTAssertEqual(values[0].name, "draft")
        XCTAssertEqual(values[1].name, "published")
        XCTAssertEqual(values[2].name, "archived")
    }

    // AC-ENM-009
    func test_AC_ENM_009_alias() {
        // enum v2.job_status as JobStatus { created } parses with alias == "JobStatus"
        let result = parser.parse("enum v2.job_status as JobStatus { created }\nenum status { created }")
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(result.schema?.enums.map(\.name), ["job_status", "status"])
        XCTAssertEqual(result.schema?.enums.map(\.schema), ["v2", nil])
        XCTAssertEqual(result.schema?.enums.map(\.alias), ["JobStatus", nil])
        XCTAssertEqual(result.schema?.enums.map(\.values.count), [1, 1])
    }
}
