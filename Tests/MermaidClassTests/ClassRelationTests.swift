import MermaidCore
import ParserCore
import XCTest

/// Relations between classes, with what they have at their ends.
final class ClassRelationTests: XCTestCase {

    // MARK: - CP-32, CP-63 Heads

    func test_CP32_CP63_anyHeadAtEachEnd() {
        for start in ClassRelationshipMarker.all {
            for end in ClassRelationshipMarker.all {
                for line in ["--", ".."] {
                    let relation = "A \(start.symbol(atEnd: false))\(line)\(end.symbol(atEnd: true)) B"
                    XCTAssertEqual(relations(relation), [relation])
                    XCTAssertEqual(classes(relation), ["A", "B"], relation)
                    XCTAssertTrue(parseClassDiagram(relation).diagnostics.isEmpty, relation)
                }
            }
        }
    }

    /// The type follows from the most telling head, and the direction from the end that has it.
    func test_CP63_typeAndDirection() {
        let expected: [(String, ClassRelationshipType, RelationshipDirection)] = [
            ("<--", .association, .rightToLeft), ("-->", .association, .leftToRight), ("<-->", .association, .bidirectional),
            ("<..", .dependency, .rightToLeft), ("..>", .dependency, .leftToRight), ("<..>", .dependency, .bidirectional),
            ("<|--", .inheritance, .rightToLeft), ("<|--|>", .inheritance, .bidirectional), ("--|>", .inheritance, .leftToRight),
            ("<|..", .realization, .rightToLeft), ("<|..|>", .realization, .bidirectional), ("<|--*", .inheritance, .rightToLeft),
            ("--*", .composition, .leftToRight), ("*-->", .composition, .rightToLeft), ("o--*", .composition, .leftToRight),
            ("--o", .aggregation, .leftToRight), ("o..", .aggregation, .rightToLeft), ("o--o", .aggregation, .bidirectional),
            ("()--", .lollipop, .rightToLeft), ("..()", .lollipop, .leftToRight), ("()-->", .lollipop, .rightToLeft),
            ("--", .link, .leftToRight), ("..", .dashed, .leftToRight),
        ]
        for (arrow, type, direction) in expected {
            let relation = parseClassDiagram("A \(arrow) B").diagram?.relationships.first
            XCTAssertEqual(relation?.type, type, arrow)
            XCTAssertEqual(relation?.direction, direction, arrow)
        }
    }

    /// The `o` of a name is not a head.
    func test_CP63_namesWithO() {
        XCTAssertEqual(
            relations("A --order\nA --o order\nfoo--bar\no --> x\nA o--o o\nA..other\nA \"1\"--o\"2\" B"),
            ["A -- order", "A --o order", "foo -- bar", "o --> x", "A o--o o", "A .. other", "A \"1\" --o \"2\" B"]
        )
        XCTAssertEqual(parseClassDiagram("A --order\nA..other").diagram?.relationships.map(\.type), [.link, .dashed])
    }

    func test_CP32_arrowsWithoutBlanks() {
        for arrow in ["-->", "--|>", "--*", "--()", "..>", "..|>", "..*", "..()", "<|--", "*--", "--"] {
            XCTAssertEqual(relations("A\(arrow)B"), ["A \(arrow) B"], arrow)
            XCTAssertEqual(parseClassDiagram("A\(arrow)B").diagram?.relationships.map(\.type), parseClassDiagram("A \(arrow) B").diagram?.relationships.map(\.type), arrow)
        }
    }

    // MARK: - CP-36, CP-37, CP-60, CP-64 What stands beside the names

    func test_CP36_CP37_textAndNumbers() {
        XCTAssertEqual(relations("A \"1\" *--> \"0..*\" B : has -- one"), ["A \"1\" *--> \"0..*\" B : has -- one"])
        XCTAssertEqual(relations("A<|--B:text"), ["A <|-- B : text"])
    }

    func test_CP12_CP60_genericTypesAndStyleClasses() {
        let statements = "List~int~ <|-- B:::red : text\nA:::blue --> List~int~"
        XCTAssertEqual(relations(statements), ["List <|-- B : text", "A --> List"])
        XCTAssertEqual(classes(statements), ["List<int>", "B :red", "A :blue"])
        XCTAssertTrue(parseClassDiagram(statements).diagnostics.isEmpty)
        XCTAssertEqual(classes("A:::red : +x\nA:::red --> A:::blue"), ["A :red :blue {+x}"])
    }

    // MARK: - CP-45, EH-11 Relations without a class

    func test_CP45_aClassIsMissing() {
        for relation in ["A -->", "A --> : text", "--> B", "-->", "A \"1\" --> \"2\"", "A ---> B"] {
            let (diagram, diagnostics) = parseClassDiagram("  \(relation)\n  C --> D")
            XCTAssertEqual(diagram?.classes.map(\.id), ["C", "D"], relation)
            XCTAssertEqual(diagnostics.map(\.code), [MermaidDiagnosticCode.syntaxError.rawValue], relation)
            XCTAssertEqual(diagnostics.map(\.severity), [.error], relation)
            XCTAssertEqual(diagnostics.map { [$0.range.start.column, $0.range.end.column] }, [[2, 2 + relation.count]], relation)
        }
    }
}
