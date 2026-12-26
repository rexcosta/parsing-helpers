import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlProjectTests: XCTestCase {
    private let parser = DbmlParser()

    // AC-PRJ-001
    func test_AC_PRJ_001_projectWithName() {
        // Project project_name { } parses to a ProjectDefinition with name == "project_name" and empty settings
        let result = parser.parse("Project project_name { }")
        XCTAssertNotNil(result.schema)
        XCTAssertNotNil(result.schema?.project)
        XCTAssertEqual(result.schema?.project?.name, "project_name")
        XCTAssertEqual(result.schema?.project?.settings.count, 0)
    }

    // AC-PRJ-002
    func test_AC_PRJ_002_projectWithDatabaseTypeSetting() {
        // Project with database_type setting parses with value "PostgreSQL"
        let source = """
        Project project_name {
          database_type: 'PostgreSQL'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.project?.settings.count, 1)
        XCTAssertEqual(result.schema?.project?.settings.first?.key, "database_type")
        if case .string(let v) = result.schema?.project?.settings.first?.value {
            XCTAssertEqual(v, "PostgreSQL")
        } else {
            XCTFail("Expected string value for database_type setting")
        }
    }

    // AC-PRJ-003
    func test_AC_PRJ_003_projectWithNote() {
        // Project with Note: 'description' parses with note content "description"
        let source = """
        Project project_name {
          Note: 'description'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.project?.note?.text, "description")
    }

    // AC-PRJ-004
    func test_AC_PRJ_004_projectWithBlockNote() {
        // Project with Note { 'multi-line note' } (block note form) parses the note correctly
        let source = """
        Project project_name {
          Note {
            'multi-line note'
          }
        }
        """
        let result = parser.parse(source)
        XCTAssertNotNil(result.schema?.project?.note)
        XCTAssertEqual(result.schema?.project?.note?.text, "multi-line note")
    }

    // AC-PRJ-005
    func test_AC_PRJ_005_projectMultipleSettingsAndNote() {
        // Project with multiple settings separated by newlines
        let source = """
        Project project_name {
          database_type: 'PostgreSQL'
          Note: 'desc'
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.project?.settings.first?.key, "database_type")
        if case .string(let v) = result.schema?.project?.settings.first?.value {
            XCTAssertEqual(v, "PostgreSQL")
        } else {
            XCTFail("Expected string value")
        }
        XCTAssertEqual(result.schema?.project?.note?.text, "desc")
    }

    // AC-PRJ-006
    func test_AC_PRJ_006_unnamedProject() {
        // Project { } (unnamed project) parses with name == nil
        let result = parser.parse("Project { }")
        XCTAssertNotNil(result.schema?.project)
        XCTAssertNil(result.schema?.project?.name)
    }

    // AC-PRJ-007
    func test_AC_PRJ_007_sourceRangeSpansFullBlock() {
        // The AST range spans from the Project keyword through the closing }
        let source = "Project project_name { }"
        let result = parser.parse(source)
        let range = result.schema?.project?.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.start.offset, 0)
        XCTAssertEqual(range?.end.offset, source.utf8.count)
    }

    // AC-PRJ-008
    func test_AC_PRJ_008_multiLineStringNote() {
        // Multi-line string notes with '''...''' in project definitions are parsed with indentation stripping
        let source = """
        Project project_name {
          Note: '''
            line1
            line2
          '''
        }
        """
        let result = parser.parse(source)
        let noteText = result.schema?.project?.note?.text ?? ""
        XCTAssertTrue(noteText.contains("line1"))
        XCTAssertTrue(noteText.contains("line2"))
    }

    // AC-PRJ-009
    func test_AC_PRJ_009_duplicateProjectBlocks() {
        // Multiple Project blocks produce a duplicateDefinition warning; the last definition wins
        let source = """
        Project first { }
        Project second { }
        """
        let result = parser.parse(source)
        let warnings = result.diagnostics.warnings
        XCTAssertTrue(warnings.contains(where: {
            $0.code == DbmlDiagnosticCode.duplicateDefinition.rawValue
        }))
        // The last definition should win
        XCTAssertEqual(result.schema?.project?.name, "second")
    }

    // AC-PRJ-010
    func test_AC_PRJ_010_namesOfSettings() {
        // The names of settings are in small letters in the model, and a text can have every kind of quote
        let source = """
        Project p {
          Database_Type: "PostgreSQL"
          version: 1.5
          offset: -1
          about: '''
            text
          '''
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(result.schema?.project?.settings.map(\.key), ["database_type", "version", "offset", "about"])
        XCTAssertEqual(result.schema?.project?.settings.map(\.value), [.string("PostgreSQL"), .number(1.5), .number(-1), .string("text")])
    }
}
