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

    func test_AC_REL_018_rangeInFrontOfOtherText() {
        let source = "Ref: a.id > b.id // text\n\nRef: a.(id, at) > b.(id, at)\n\nRef: a.id > b.id [delete: cascade]\n\nTable t { id int }"
        let ranges = parser.parse(source).schema?.relationships.map { $0.range.substring(from: source) }
        XCTAssertEqual(ranges, ["Ref: a.id > b.id", "Ref: a.(id, at) > b.(id, at)", "Ref: a.id > b.id [delete: cascade]"])
    }

    // AC-REL-019
    func test_AC_REL_019_optionalSides() {
        // A ? in front of the operator or behind it makes the side there optional
        let operators: [(String, RelOperator)] = [("<", .oneToMany), (">", .manyToOne), ("-", .oneToOne), ("<>", .manyToMany)]
        for (sign, relOperator) in operators {
            for (left, right) in [("", ""), ("?", ""), ("", "?"), ("?", "?")] {
                let text = left + sign + right
                let result = parser.parse("Ref: a.x \(text) b.y\nRef { a.x\(text)b.y }\nTable a { x int [ref: \(text) b.y, pk] }")
                let refs = result.schema?.relationships ?? []
                XCTAssertEqual(result.diagnostics.map(\.message), [], text)
                XCTAssertEqual(refs.map(\.operator), [relOperator, relOperator, relOperator], text)
                XCTAssertEqual(refs.map(\.leftEndpoint.isOptional), Array(repeating: !left.isEmpty, count: 3), text)
                XCTAssertEqual(refs.map(\.rightEndpoint.isOptional), Array(repeating: !right.isEmpty, count: 3), text)
                XCTAssertEqual(refs.map(\.rightEndpoint.table), ["b", "b", "b"], text)
                guard case .ref(let ref) = result.schema?.tables.first?.columns.first?.settings.first else { return XCTFail(text) }
                XCTAssertEqual([ref.isOptional, ref.endpoint.isOptional], [!left.isEmpty, !right.isEmpty], text)
            }
        }
    }

    // AC-REL-020
    func test_AC_REL_020_severalLinesInABlock() {
        // Only one relationship is allowed. The others are kept, each with a message
        let source = """
        Ref name_fk {
          a.x > b.y
          a.z < c.w [delete: cascade]
          s.a.(x, z) - d.(v, w)
        }
        Table t { id int }
        """
        let result = parser.parse(source)
        let refs = result.schema?.relationships ?? []
        XCTAssertEqual(refs.map(\.rightEndpoint.table), ["b", "c", "d"])
        XCTAssertEqual(refs.map(\.name), ["name_fk", "name_fk", "name_fk"])
        XCTAssertEqual(refs.map(\.form), [.longBlock, .longBlock, .longBlock])
        XCTAssertEqual(refs.map(\.settings), [[], [.onDelete(.cascade)], []])
        XCTAssertEqual(refs.first?.range.substring(from: source).last, "}")
        XCTAssertEqual(refs.dropFirst().map { $0.range.substring(from: source) }, ["a.z < c.w [delete: cascade]", "s.a.(x, z) - d.(v, w)"])
        XCTAssertEqual(result.schema?.tables.count, 1)
        XCTAssertEqual(result.diagnostics.map(\.code), Array(repeating: DbmlDiagnosticCode.malformedRelationship.rawValue, count: 2))
        XCTAssertEqual(result.diagnostics.map(\.range), refs.dropFirst().map(\.range))
    }

    // AC-REL-021
    func test_AC_REL_021_tooManyNames() {
        // s.t.x.id is no endpoint, and no other one is made from it
        let texts = ["Ref: s.t.x.id > b.id", "Ref: b.id > s.t.x.id [delete: cascade]", "Ref { s.t.x.(id, at) - b.(id, at) }", "Table a { id int [ref: > s.t.x.id, pk] }"]
        for text in texts {
            let source = text + "\nRef: c.id > d.id"
            let result = parser.parse(source)
            XCTAssertEqual(result.diagnostics.map(\.code), [DbmlDiagnosticCode.malformedRelationship.rawValue], text)
            XCTAssertEqual(result.diagnostics.all.first?.range.substring(from: source).hasPrefix("s.t.x."), true, text)
            XCTAssertEqual(result.schema?.relationships.map(\.leftEndpoint.table), ["c"], text)
        }
        XCTAssertEqual(parser.parse(texts[3]).schema?.tables.first?.columns.first?.settings, [.primaryKey])
    }

    // AC-REL-022
    func test_AC_REL_022_columnOfTheSameTable() {
        // A ref with only one name is to a column of the table around it
        let result = parser.parse("Table core.staff {\n  id int\n  boss int [ref: > id]\n  deputy int [ref: ?-? boss, pk]\n}")
        let ends = result.schema?.relationships.map(\.rightEndpoint) ?? []
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        XCTAssertEqual(ends.map(\.schema), ["core", "core"])
        XCTAssertEqual(ends.map(\.table), ["staff", "staff"])
        XCTAssertEqual(ends.map(\.columns), [["id"], ["boss"]])
        XCTAssertEqual(ends.map(\.isOptional), [false, true])
        guard case .ref(let ref) = result.schema?.tables.first?.columns.last?.settings.first else { return XCTFail("No ref") }
        XCTAssertEqual(ref.endpoint, ends.last)
    }

    func test_AC_REL_022_columnOfTheSamePartial() {
        let result = parser.parse("TablePartial tree {\n  id int\n  parent int [ref: > id]\n}\nTable t { a int [ref: > b] }")
        XCTAssertEqual(result.diagnostics.map(\.message), [])
        guard case .ref(let ref) = result.schema?.tablePartials.first?.columns.last?.settings.first else { return XCTFail("No ref") }
        XCTAssertEqual([ref.endpoint.table] + ref.endpoint.columns, ["tree", "id"])
        XCTAssertEqual(result.schema?.relationships.map(\.rightEndpoint.table), ["t"])
    }

    func test_AC_REL_022_endpointWithoutColumn() {
        let texts: [(String, ends: [String])] = [
            ("Ref: users < posts", ["users", "posts"]), ("Ref: users.id < blog.posts.()", ["blog.posts.()"]),
            ("Ref {\n  users < posts.user_id [delete: cascade]\n}", ["users"]), ("Table t { id int }\nRef: id > t.id", ["id"]),
        ]
        for (text, ends) in texts {
            let source = text + "\nRef: c.id > d.id"
            let result = parser.parse(source)
            XCTAssertEqual(result.diagnostics.map(\.code), ends.map { _ in DbmlDiagnosticCode.malformedRelationship.rawValue }, text)
            XCTAssertEqual(result.diagnostics.map { $0.range.substring(from: source) }, ends, text)
            XCTAssertEqual(result.schema?.relationships.last?.leftEndpoint.table, "c", text)
        }
        // The rest of the relationship is kept
        let ref = parser.parse(texts[0].0).schema?.relationships.first
        XCTAssertEqual([ref?.leftEndpoint.table, ref?.rightEndpoint.table], ["users", "posts"])
        XCTAssertEqual([ref?.leftEndpoint.columns, ref?.rightEndpoint.columns], [[], []])
    }
}
