import MermaidCore
import MermaidER
import ParserCore
import XCTest

/// Entities with their attributes, and the lines between them. Each is compared as text.
final class ERStatementTests: XCTestCase {

    private func parse(_ statements: String, declaration: String = "erDiagram") -> (diagram: ERDiagram?, diagnostics: DiagnosticCollection) {
        let source = "\(declaration)\n\(statements)"
        let result = ERDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
        return (result.0, result.1)
    }

    /// The entities, each in one line: `A "alias" {int id PK FK "text"; string name}`.
    private func entities(_ statements: String) -> [String] {
        (parse(statements).diagram?.entities ?? []).map { entity in
            let attributes = entity.attributes.map { attribute in
                ([attribute.type, attribute.name] + attribute.keys.map(\.rawValue) + [attribute.comment.map { "\"\($0)\"" }].compactMap(\.self))
                    .joined(separator: " ")
            }
            return entity.id + (entity.alias.map { " \"\($0)\"" } ?? "") + (attributes.isEmpty ? "" : " {\(attributes.joined(separator: "; "))}")
        }
    }

    /// The relationships, each written as Mermaid would: `A ||--o{ B : text`.
    private func relationships(_ statements: String) -> [String] {
        let marks: [ERCardinality: (left: String, right: String)] = [
            .exactlyOne: ("||", "||"), .zeroOrOne: ("|o", "o|"), .zeroOrMore: ("}o", "o{"), .oneOrMore: ("}|", "|{"),
        ]
        return (parse(statements).diagram?.relationships ?? []).map { relationship in
            let line = relationship.identification == .identifying ? "--" : ".."
            return "\(relationship.from) \(marks[relationship.fromCardinality]!.left)\(line)\(marks[relationship.toCardinality]!.right) "
                + "\(relationship.to) : \(relationship.label)"
        }
    }

    // MARK: - EP-06 to EP-09 Entities

    func test_EP08_aliasWithAndWithoutQuotes() {
        XCTAssertEqual(entities("p[Person] {\nstring name\n}\na[\"Customer Account\"]"), ["p \"Person\" {string name}", "a \"Customer Account\""])
        XCTAssertEqual(entities("p[Person] ||--|| a[ \"Big box\" ] : has\nb[Big box]"), ["p \"Person\"", "a \"Big box\"", "b \"Big box\""])
        XCTAssertTrue(parse("p[Person] ||--|| a[ \"Big box\" ] : has\nb[Big box]").diagnostics.isEmpty)
    }

    func test_EP06_names() {
        for name in ["1", "2.5", "a.b", "a-b", "end", "title", "class", "direction1", "ä1", "\"A b\""] {
            let id = name.replacing("\"", with: "")
            XCTAssertEqual(relationships("\(name) ||--|| Z : x\nZ ||--|| \(name) : y"), ["\(id) ||--|| Z : x", "Z ||--|| \(id) : y"], name)
            XCTAssertEqual(entities("\(name) {\nint x\n}\n\(name)"), ["\(id) {int x}"], name)
        }
        XCTAssertEqual(relationships("A||--o{B:x"), ["A ||--o{ B : x"])
    }

    func test_EP09_usedFirstAndDescribedLater() {
        XCTAssertEqual(entities("B ||--|| A : x\nA {\nint y\n}\nA[Text] {\nint z\n}\nC"), ["B", "A \"Text\" {int y; int z}", "C"])
        XCTAssertEqual(parse("B ||--|| A : x\nA {\nint y\n}\nA").diagram?.entities.map(\.range.start.line), [1, 2])
        XCTAssertEqual(parse("B ||--|| A : x\nA\nA { }").diagram?.entities.map(\.range.start.line), [1, 2])
    }

    /// EP-03: A range has no blanks at its end.
    func test_EP03_ranges() {
        func columns(_ range: SourceRange) -> [Int] { [range.start.column, range.end.column] }
        let diagram = parse("  B  ||--||  A[a]  : x  ; C {\n  int x PK  \n  int y \"c\"\n  int z  \n }  ").diagram
        XCTAssertEqual(diagram?.relationships.map(\.range).map(columns), [[2, 22]])
        XCTAssertEqual(diagram?.entities.map(\.range).map(columns), [[2, 3], [13, 17], [26, 2]])
        XCTAssertEqual(diagram?.entities.last?.attributes.map(\.range).map(columns), [[2, 10], [2, 11], [2, 7]])
    }

    // MARK: - EP-10 to EP-19, EP-41 Attributes

    func test_EP12_typesWithBrackets() {
        for attribute in [
            "string[] parts", "string[1, 2] parts", "string(99) firstName \"Only 99\"", "decimal(10,2) price", "decimal(10, 2) price", "enum('a', 'b') x", "enum(\"a\", \"b\") x",
            "List~int~ y", "Map~K, List~V~~ z PK", "string *id PK", "string a-b", "string a--b", "int 1a", "a.b c", "a#lt;b c",
        ] {
            XCTAssertEqual(entities("A {\n\(attribute)\nint last\n}\nB"), ["A {\(attribute); int last}", "B"], attribute)
            XCTAssertTrue(parse("A {\n\(attribute)\n}").diagnostics.isEmpty, attribute)
        }
    }

    func test_EP14_keys() {
        for keys in ["PK,FK", "PK, FK", "PK , FK", "pk,fk"] {
            XCTAssertEqual(entities("A {\nint id \(keys) \"text\"\nint uk UK\n}"), ["A {int id PK FK \"text\"; int uk UK}"], keys)
        }
    }

    func test_EP20_quotesInAComment() {
        XCTAssertEqual(entities(#"A { string name PK "He said \"hi\"" }"#), [#"A {string name PK "He said \"hi\""}"#])
    }

    func test_EP41_attributesOnOneLine() {
        XCTAssertEqual(entities("A { int x }\nB ||--|| C : y"), ["A {int x}", "B", "C"])
        XCTAssertEqual(entities("A { int x PK string y \"text\" int z; int z2 }\nB"), ["A {int x PK; string y \"text\"; int z; int z2}", "B"])
        XCTAssertTrue(parse("A { int x string y }").diagnostics.isEmpty)
        XCTAssertEqual(entities("A { }\nB {}"), ["A", "B"])
        XCTAssertEqual(entities("A {\nint x%% note\nint y %% note\n}"), ["A {int x; int y}"])
    }

    /// An error takes its own line with it, not the next one and not the `}`.
    func test_EH11_attributeWithoutAName() {
        for line in ["int", "\"text\"", "int \"text\"", "int, x", "foo(int x", "a~b c"] {
            let (diagram, diagnostics) = parse("A {\n  \(line)\n  int y\n}\nB")
            XCTAssertEqual(diagram?.entities.map { $0.attributes.map(\.name) }, [["y"], []], line)
            XCTAssertEqual(diagnostics.map(\.severity), [.error], line)
            XCTAssertEqual(diagnostics.map { [$0.range.start.line, $0.range.start.column, $0.range.end.column] }, [[2, 2, 2 + line.count]], line)
        }
        XCTAssertEqual(entities("A { int }\nB"), ["A", "B"])
        XCTAssertEqual(parse("A {\nint x now\n}").diagnostics.map(\.severity), [.error])
    }

    func test_EH37_entityWithoutAnEnd() {
        let (diagram, diagnostics) = parse("A\nB {\nint x")
        XCTAssertEqual(diagram?.entities.last?.attributes.map(\.name), ["x"])
        XCTAssertEqual(diagnostics.map(\.code), [MermaidDiagnosticCode.unclosedBlock.rawValue])
        XCTAssertEqual(diagnostics.map(\.message), ["Unclosed body of entity 'B' started at line 3; insert '}' to close it"])
        XCTAssertEqual(parse("A {\nint").diagnostics.map(\.code), [MermaidDiagnosticCode.expectedToken.rawValue, MermaidDiagnosticCode.unclosedBlock.rawValue])
    }

    // MARK: - EP-23 to EP-35 Relationships

    func test_EP27_wordsForACardinality() {
        let words = [
            "one or more": "}|", "one or many": "}|", "many(1)": "}|", "1+": "}|", "zero or more": "}o", "zero or many": "}o", "many(0)": "}o", "0+": "}o",
            "many": "}o", "one or zero": "|o", "zero or one": "|o", "only one": "||", "one": "||", "1": "||", "Only  One": "||",
        ]
        for (left, mark) in words {
            XCTAssertEqual(relationships("A \(left) to one B : x"), ["A \(mark)--|| B : x"], left)
            XCTAssertEqual(relationships("A one optionally to \(left) B : x").first?.hasSuffix("\(String(mark.reversed()).replacing("}", with: "{")) B : x"), true, left)
            XCTAssertTrue(parse("A \(left) to \(left) B : x").diagnostics.isEmpty, left)
        }
    }

    func test_EP30_EP38_relationshipsWithErrors() {
        for (line, message) in [
            ("A || to one B : x", "Expected '--' or '..' in relationship"), ("A one -- || B : x", "Expected 'to' or 'optionally to' in relationship"),
            ("A one", "Expected 'to' or 'optionally to' in relationship"), ("A ||--one B : x", "Invalid cardinality marker"),
            ("A |{--}| B : x", "Invalid cardinality marker"), ("A ||-- B : x", "Invalid cardinality marker"), ("A one to B : x", "Invalid cardinality marker"),
            ("A -- B : x", "Invalid cardinality marker"), ("A ||--||", "Expected entity name after cardinality"),
            ("A:::red ||--|| : x", "Expected entity name after cardinality"), ("||--|| B : x", "Expected entity name before cardinality"),
        ] {
            let (diagram, diagnostics) = parse("  \(line)\n  C ||--|| D : y")
            XCTAssertEqual(diagram?.entities.map(\.id), ["C", "D"], line)
            XCTAssertEqual(diagnostics.map(\.message), [message], line)
            XCTAssertEqual(diagnostics.map(\.code), [MermaidDiagnosticCode.syntaxError.rawValue], line)
            XCTAssertEqual(diagnostics.map { [$0.range.start.column, $0.range.end.column] }, [[2, 2 + line.count]], line)
        }
    }

    func test_EP32_EP35_labels() {
        XCTAssertEqual(relationships("A || -- o{ B : has many %% c\nA ||--|| B : \"a : b\"\nA ||--|| B : \"\""), ["A ||--o{ B : has many %% c", "A ||--|| B : a : b", "A ||--|| B : "])
        XCTAssertTrue(parse("A ||--|| B : \"\"").diagnostics.isEmpty)
        XCTAssertEqual(parse("A ||--|| B\nA ||--|| B :").diagnostics.map(\.severity), [.warning, .warning])
    }

    // MARK: - GP-08, GP-42 to GP-44, EP-42, EH-11 Other statements

    func test_GP08_semicolons() {
        let statements = "A ||--|| B : x #lt; y; C ||--|| D : \"y;z\"; E; F { int x }; G { } H"
        XCTAssertEqual(relationships(statements), ["A ||--|| B : x #lt; y", "C ||--|| D : y;z"])
        XCTAssertEqual(entities(statements), ["A", "B", "C", "D", "E", "F {int x}", "G", "H"])
        XCTAssertTrue(parse(statements).diagnostics.isEmpty)
    }

    /// LX-65: The statements begin on the next line.
    func test_EH11_textBehindTheKeyword() {
        let (diagram, diagnostics) = parse("B", declaration: "erDiagram A")
        XCTAssertEqual(diagram?.entities.map(\.id), ["B"])
        XCTAssertEqual(diagnostics.map(\.message), ["Unrecognized text 'A' is left out of the diagram"])
    }

    func test_GP42_GP44_titleAndDescription() {
        let (diagram, diagnostics) = parse("accTitle: My title\naccDescr {\none two\nthree\n}\nA")
        XCTAssertEqual(diagram?.accessibilityTitle, "My title")
        XCTAssertEqual(diagram?.accessibilityDescription, "one two\nthree")
        XCTAssertEqual(diagram?.entities.map(\.id), ["A"])
        XCTAssertTrue(diagnostics.isEmpty)
    }

    func test_EP42_direction() {
        for (text, direction) in [("LR", MermaidDirection.leftToRight), ("RL", .rightToLeft), ("TB", .topToBottom), ("TD", .topToBottom), ("bt", .bottomToTop)] {
            let (diagram, diagnostics) = parse("direction \(text)\nA")
            XCTAssertEqual(diagram?.direction, direction, text)
            XCTAssertEqual(diagram?.entities.map(\.id), ["A"], text)
            XCTAssertTrue(diagnostics.isEmpty, text)
        }
    }

    func test_EH11_unrecognizedText() {
        for (line, text) in [
            ("style A fill:#f00", "style A fill:#f00"), ("class A red", "class A red"), ("classDef red fill:#f00", "classDef red fill:#f00"),
            ("C D E", "C D E"), ("?? what", "?? what"), ("direction UP", "direction UP"), ("direction LR now", "now"), ("C[x", "C[x"),
            ("C[x; A[y]", "C[x"), ("\"\" ||--|| B : x", "\"\" ||--|| B : x"),
            ("A ||--|| B : \"x\" now", "now"), ("A:::red ||--|| B : x", ":::red"), ("A ||--|| B:::red : x", ":::red"), ("A:::red", ":::red"),
            ("A[a]:::red,blue { }", ":::red,blue"), ("direction to B", "direction to B"), ("accTitle a", "accTitle a"),
        ] {
            let (diagram, diagnostics) = parse("A ||--|| B : x\n\(line)\nZ")
            XCTAssertEqual(diagram?.entities.map(\.id), ["A", "B", "Z"], line)
            XCTAssertEqual(diagnostics.map(\.severity), [.warning], line)
            XCTAssertEqual(diagnostics.all.first?.message.contains("'\(text)'"), true, line)
        }
        XCTAssertEqual(relationships("A:::red ||--|| B:::red : x"), ["A ||--|| B : x"])
        XCTAssertEqual(entities("C[x\nD[y]"), ["D \"y\""])
        XCTAssertEqual(entities("direction ||--|| B : x"), ["direction", "B"])
        XCTAssertEqual(entities("A\n}\nB"), ["A", "B"])
        XCTAssertEqual(parse("A\n}\nB").diagnostics.map(\.severity), [.error])
    }
}
