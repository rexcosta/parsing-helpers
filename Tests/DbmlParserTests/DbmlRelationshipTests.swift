import XCTest
import ParserCore
@testable import DbmlParser

final class DbmlRelationshipTests: XCTestCase {
    private let parser = DbmlParser()

    // AC-REL-001
    func test_AC_REL_001_longFormBlock() {
        // Long form block: Ref name_fk { users.id < posts.user_id } parses as longBlock form
        let source = """
        Ref name_fk {
          users.id < posts.user_id
        }
        """
        let result = parser.parse(source)
        XCTAssertEqual(result.schema?.relationships.count, 1)
        let ref = result.schema?.relationships.first
        XCTAssertEqual(ref?.form, .longBlock)
        XCTAssertEqual(ref?.name, "name_fk")
        XCTAssertEqual(ref?.operator, .oneToMany)
        XCTAssertEqual(ref?.leftEndpoint.table, "users")
        XCTAssertEqual(ref?.leftEndpoint.columns, ["id"])
        XCTAssertEqual(ref?.rightEndpoint.table, "posts")
        XCTAssertEqual(ref?.rightEndpoint.columns, ["user_id"])
    }

    // AC-REL-002
    func test_AC_REL_002_shortFormLine() {
        // Short form: Ref: users.id < posts.user_id parses as shortLine form
        let result = parser.parse("Ref: users.id < posts.user_id")
        let ref = result.schema?.relationships.first
        XCTAssertEqual(ref?.form, .shortLine)
        XCTAssertEqual(ref?.operator, .oneToMany)
    }

    // AC-REL-003
    func test_AC_REL_003_inlineForm() {
        // Inline form: user_id integer [ref: > users.id] parses with form == .inline
        let source = """
        Table posts {
          user_id integer [ref: > users.id]
        }
        """
        let result = parser.parse(source)
        let inlineRefs = result.schema?.relationships.filter { $0.form == .inline } ?? []
        XCTAssertGreaterThanOrEqual(inlineRefs.count, 1)
        let ref = inlineRefs.first
        XCTAssertEqual(ref?.operator, .manyToOne)
    }

    // AC-REL-004
    func test_AC_REL_004_oneToManyOperator() {
        // Operator < produces .oneToMany
        let result = parser.parse("Ref: users.id < posts.user_id")
        XCTAssertEqual(result.schema?.relationships.first?.operator, .oneToMany)
    }

    // AC-REL-005
    func test_AC_REL_005_manyToOneOperator() {
        // Operator > produces .manyToOne
        let result = parser.parse("Ref: posts.user_id > users.id")
        XCTAssertEqual(result.schema?.relationships.first?.operator, .manyToOne)
    }

    // AC-REL-006
    func test_AC_REL_006_oneToOneOperator() {
        // Operator - produces .oneToOne
        let result = parser.parse("Ref: users.id - profiles.user_id")
        XCTAssertEqual(result.schema?.relationships.first?.operator, .oneToOne)
    }

    // AC-REL-007
    func test_AC_REL_007_manyToManyOperator() {
        // Operator <> produces .manyToMany
        let result = parser.parse("Ref: students.id <> courses.id")
        XCTAssertEqual(result.schema?.relationships.first?.operator, .manyToMany)
    }

    // AC-REL-008
    func test_AC_REL_008_compositeKeyReference() {
        // Composite key reference parses with columns == ["col1", "col2"] on each endpoint
        let result = parser.parse("Ref: table_a.(col1, col2) > table_b.(col1, col2)")
        let ref = result.schema?.relationships.first
        XCTAssertEqual(ref?.leftEndpoint.columns, ["col1", "col2"])
        XCTAssertEqual(ref?.rightEndpoint.columns, ["col1", "col2"])
    }

    // AC-REL-009
    func test_AC_REL_009_schemaQualifiedReference() {
        // Schema-qualified reference parses with correct schemas on each endpoint
        let result = parser.parse("Ref: schema1.users.id < schema2.posts.user_id")
        let ref = result.schema?.relationships.first
        XCTAssertEqual(ref?.leftEndpoint.schema, "schema1")
        XCTAssertEqual(ref?.leftEndpoint.table, "users")
        XCTAssertEqual(ref?.rightEndpoint.schema, "schema2")
        XCTAssertEqual(ref?.rightEndpoint.table, "posts")
    }

    // AC-REL-010
    func test_AC_REL_010_deleteReferentialAction() {
        // Delete referential action: [delete: cascade] parses with .onDelete(.cascade)
        let result = parser.parse("Ref: users.id < posts.user_id [delete: cascade]")
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.cascade)))
    }

    // AC-REL-011
    func test_AC_REL_011_updateReferentialAction() {
        // Update referential action: [update: restrict] parses with .onUpdate(.restrict)
        let result = parser.parse("Ref: users.id < posts.user_id [update: restrict]")
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onUpdate(.restrict)))
    }

    // AC-REL-012
    func test_AC_REL_012_bothActions() {
        // Both actions: [delete: cascade, update: set null]
        let result = parser.parse("Ref: users.id < posts.user_id [delete: cascade, update: set null]")
        let settings = result.schema?.relationships.first?.settings ?? []
        XCTAssertTrue(settings.contains(.onDelete(.cascade)))
        XCTAssertTrue(settings.contains(.onUpdate(.setNull)))
    }

    // AC-REL-013
    func test_AC_REL_013_allFiveReferentialActions() {
        // All 5 referential actions MUST parse correctly
        let actions: [(String, ReferentialAction)] = [
            ("cascade", .cascade),
            ("restrict", .restrict),
            ("no action", .noAction),
            ("set null", .setNull),
            ("set default", .setDefault),
        ]
        for (text, expected) in actions {
            let result = parser.parse("Ref: users.id < posts.user_id [delete: \(text)]")
            let settings = result.schema?.relationships.first?.settings ?? []
            XCTAssertTrue(settings.contains(.onDelete(expected)),
                          "Expected .onDelete(.\(expected)) for '\(text)'")
        }
    }

    // AC-REL-014
    func test_AC_REL_014_namedShortFormReference() {
        // Named reference in short form: Ref name_fk: users.id < posts.user_id
        let result = parser.parse("Ref name_fk: users.id < posts.user_id")
        XCTAssertEqual(result.schema?.relationships.first?.name, "name_fk")
    }

    // AC-REL-015
    func test_AC_REL_015_unnamedReference() {
        // Unnamed reference: Ref: users.id < posts.user_id parses with name == nil
        let result = parser.parse("Ref: users.id < posts.user_id")
        XCTAssertNil(result.schema?.relationships.first?.name)
    }

    // AC-REL-016
    func test_AC_REL_016_multipleInlineRefs() {
        // Multiple inline refs on a single column produce separate RelationshipDefinition entries
        let source = """
        Table t {
          id integer [ref: > t1.id, ref: < t2.id]
        }
        """
        let result = parser.parse(source)
        let inlineRefs = result.schema?.relationships.filter { $0.form == .inline } ?? []
        XCTAssertGreaterThanOrEqual(inlineRefs.count, 2)
    }

    // AC-REL-017
    func test_AC_REL_017_longFormSourceRange() {
        // The AST range for long-form spans from the Ref keyword through the closing }
        let source = """
        Ref name_fk {
          users.id < posts.user_id
        }
        """
        let result = parser.parse(source)
        let range = result.schema?.relationships.first?.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.start.offset, 0)
        // Should end at the closing }
        let extracted = range.map { $0.substring(from: source) } ?? ""
        XCTAssertTrue(extracted.hasPrefix("Ref"))
        XCTAssertTrue(extracted.hasSuffix("}"))
    }

    // AC-REL-018
    func test_AC_REL_018_shortFormSourceRange() {
        // The AST range for short-form spans from Ref through the end of settings or last endpoint
        let source = "Ref: users.id < posts.user_id"
        let result = parser.parse(source)
        let range = result.schema?.relationships.first?.range
        XCTAssertNotNil(range)
        XCTAssertEqual(range?.start.offset, 0)
        XCTAssertEqual(range?.end.offset, source.utf8.count)
    }
}
