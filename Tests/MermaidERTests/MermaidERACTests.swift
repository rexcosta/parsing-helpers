import XCTest
import MermaidCore
import MermaidER
import ParserCore

/// AC-traced tests for the ER Diagram parser.
///
/// Each test references one or more acceptance criteria IDs from
/// `AcceptanceCriteria/mermaid-er-acceptance-criteria.md`.
final class MermaidERACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = ERDiagramParser()

    private func parse(_ source: String) -> (ERDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - EP-01, EP-02, EP-03: Root AST node, conformances, range

    /// Tokens that lack the `.eof` at the end do not hang the parser.
    func test_tokensWithoutEndMarker() {
        let tokens = MermaidLexer().tokenize("%%{").dropLast()
        XCTAssertNil(ERDiagramParser().parse(tokens: Array(tokens), source: "%%{").0)
    }

    /// EP-01: The ER parser produces an `ERDiagram` root node containing all entities, relationships, and metadata.
    /// EP-02: All ER diagram AST types conform to `Sendable`, `Equatable`, and `Codable`.
    /// EP-03: Every AST node carries a `range`.
    func test_EP01_EP02_EP03_rootNodeConformancesAndSourceRange() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertFalse(diagram!.range.isEmpty)
        XCTAssertEqual(diagram?.entities.count, 2)
        XCTAssertEqual(diagram?.relationships.count, 1)

        // EP-02: Verify Equatable conformance
        let range = SourceRange.empty
        let d1 = ERDiagram(entities: [], relationships: [], range: range)
        let d2 = ERDiagram(entities: [], relationships: [], range: range)
        XCTAssertEqual(d1, d2)

        // EP-02: Verify Codable conformance
        let encoder = JSONEncoder()
        let data = try! encoder.encode(d1)
        let decoder = JSONDecoder()
        let decoded = try! decoder.decode(ERDiagram.self, from: data)
        XCTAssertEqual(d1, decoded)

        // EP-03: Every entity has range
        for entity in diagram!.entities {
            XCTAssertFalse(entity.range.isEmpty)
        }

        // EP-03: Every relationship has range
        for rel in diagram!.relationships {
            XCTAssertFalse(rel.range.isEmpty)
        }
    }

    // MARK: - EP-04: Implicit entity declaration

    /// EP-04: An entity is implicitly declared when it appears in a relationship statement.
    func test_EP04_implicitEntityDeclaration() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let ids = Set(diagram!.entities.map(\.id))
        XCTAssertTrue(ids.contains("CUSTOMER"))
        XCTAssertTrue(ids.contains("ORDER"))
        // Both entities have no attributes since they were implicitly declared
        for entity in diagram!.entities {
            XCTAssertEqual(entity.attributes.count, 0)
        }
    }

    // MARK: - EP-05: Explicit entity declaration

    /// EP-05: An entity is explicitly declared by its name on its own line (no relationship or attribute).
    func test_EP05_explicitBareEntityDeclaration() {
        let (diagram, diag) = parse("""
        erDiagram
            SIMPLE_ENTITY
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 1)
        XCTAssertEqual(diagram?.entities.first?.id, "SIMPLE_ENTITY")
        XCTAssertEqual(diagram?.entities.first?.attributes.count, 0)
    }

    // MARK: - EP-06: Entity names accept alphanumeric, hyphens, underscores

    /// EP-06: Entity names accept alphanumeric characters, hyphens, and underscores.
    func test_EP06_entityNameCharacters() {
        let (diagram, diag) = parse("""
        erDiagram
            Order_Item
            my_entity_2
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let ids = diagram!.entities.map(\.id)
        XCTAssertTrue(ids.contains("Order_Item"))
        XCTAssertTrue(ids.contains("my_entity_2"))
    }

    // MARK: - EP-07: Quoted entity names with spaces

    /// EP-07: Entity names containing spaces must be enclosed in double quotes: `"Order Item"`.
    func test_EP07_quotedEntityNameWithSpaces() {
        let (diagram, diag) = parse("""
        erDiagram
            "Order Item" ||--|| "Order" : "belongs to"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let ids = Set(diagram!.entities.map(\.id))
        XCTAssertTrue(ids.contains("Order Item"))
        XCTAssertTrue(ids.contains("Order"))
        XCTAssertEqual(diagram?.relationships.first?.from, "Order Item")
        XCTAssertEqual(diagram?.relationships.first?.to, "Order")
        XCTAssertEqual(diagram?.relationships.first?.label, "belongs to")
    }

    // MARK: - EP-08: Entity display alias

    /// EP-08: Entity display alias uses square brackets: `EntityName["Display Name"]`;
    ///        the alias is stored in the `alias` field.
    func test_EP08_entityDisplayAlias() {
        let (diagram, diag) = parse("""
        erDiagram
            p["Product"] {
                string name PK
            }
            c["Customer"] ||--o{ p : buys
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let pEntity = diagram?.entities.first { $0.id == "p" }
        XCTAssertNotNil(pEntity)
        XCTAssertEqual(pEntity?.alias, "Product")
        XCTAssertEqual(pEntity?.attributes.count, 1)

        let cEntity = diagram?.entities.first { $0.id == "c" }
        XCTAssertNotNil(cEntity)
        XCTAssertEqual(cEntity?.alias, "Customer")
    }

    // MARK: - EP-10 through EP-16: Attribute parsing

    /// EP-10: Attributes defined within entity block.
    /// EP-11: Each attribute line has form: `type name [KEY[,KEY]] ["comment"]`.
    /// EP-12: `type` is first word, `name` is second.
    /// EP-13: Key designations follow name: PK, FK, UK.
    /// EP-14: Multiple key designations comma-separated.
    /// EP-15: Optional comment follows keys in double quotes.
    /// EP-16: Attributes with no keys and no comment are valid.
    func test_EP10_through_EP16_attributeParsing() {
        let (diagram, diag) = parse("""
        erDiagram
            PRODUCT {
                string name PK "Product name"
                int price
                string category FK
                string sku PK,UK "Stock keeping unit"
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 1)

        let product = diagram!.entities.first!
        XCTAssertEqual(product.id, "PRODUCT")
        XCTAssertEqual(product.attributes.count, 4)

        // EP-12, EP-13, EP-15: type=string, name=name, key=PK, comment="Product name"
        let nameAttr = product.attributes[0]
        XCTAssertEqual(nameAttr.type, "string")
        XCTAssertEqual(nameAttr.name, "name")
        XCTAssertEqual(nameAttr.keys, [.primaryKey])
        XCTAssertEqual(nameAttr.comment, "Product name")

        // EP-16: No keys, no comment
        let priceAttr = product.attributes[1]
        XCTAssertEqual(priceAttr.type, "int")
        XCTAssertEqual(priceAttr.name, "price")
        XCTAssertEqual(priceAttr.keys, [])
        XCTAssertNil(priceAttr.comment)

        // EP-13: FK key
        let catAttr = product.attributes[2]
        XCTAssertEqual(catAttr.keys, [.foreignKey])

        // EP-14: Multiple comma-separated keys
        let skuAttr = product.attributes[3]
        XCTAssertEqual(skuAttr.keys, [.primaryKey, .uniqueKey])
        XCTAssertEqual(skuAttr.comment, "Stock keeping unit")
    }

    // MARK: - EP-19: Multiple key designations

    /// EP-19: Attribute with multiple keys: `string id PK,FK,UK` -- all three designations parsed.
    func test_EP19_threeKeyDesignations() {
        let (diagram, diag) = parse("""
        erDiagram
            T {
                string id PK,FK,UK "All keys"
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let attr = diagram?.entities.first?.attributes.first
        XCTAssertEqual(attr?.keys, [.primaryKey, .foreignKey, .uniqueKey])
        XCTAssertEqual(attr?.comment, "All keys")
    }

    // MARK: - EP-22: Entity with no attributes

    /// EP-22: Entity with no attributes: `EntityName { }` is valid.
    func test_EP22_entityWithEmptyBraces() {
        let (diagram, diag) = parse("""
        erDiagram
            SIMPLE_ENTITY {
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 1)
        XCTAssertEqual(diagram?.entities.first?.attributes.count, 0)
    }

    // MARK: - EP-23, EP-24: Relationship statement pattern

    /// EP-23: Relationship pattern `EntityA <cardinality><identification><cardinality> EntityB : label`.
    /// EP-24: Left cardinality, relationship line, and right cardinality parsed as composite expression.
    func test_EP23_EP24_relationshipPattern() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.from, "CUSTOMER")
        XCTAssertEqual(rel.fromCardinality, .exactlyOne)
        XCTAssertEqual(rel.identification, .identifying)
        XCTAssertEqual(rel.toCardinality, .zeroOrMore)
        XCTAssertEqual(rel.to, "ORDER")
        XCTAssertEqual(rel.label, "places")
    }

    // MARK: - EP-25: All four cardinality types from both sides

    /// EP-25: All four cardinality types recognized from both left-side and right-side marker syntax.
    func test_EP25_allFourCardinalitiesLeftAndRight() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--|| B : "exactlyOne-exactlyOne"
            C |o--o| D : "zeroOrOne-zeroOrOne"
            E }o--o{ F : "zeroOrMore-zeroOrMore"
            G }|--|{ H : "oneOrMore-oneOrMore"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 4)

        let r0 = diagram!.relationships[0]
        XCTAssertEqual(r0.fromCardinality, .exactlyOne)
        XCTAssertEqual(r0.toCardinality, .exactlyOne)

        let r1 = diagram!.relationships[1]
        XCTAssertEqual(r1.fromCardinality, .zeroOrOne)
        XCTAssertEqual(r1.toCardinality, .zeroOrOne)

        let r2 = diagram!.relationships[2]
        XCTAssertEqual(r2.fromCardinality, .zeroOrMore)
        XCTAssertEqual(r2.toCardinality, .zeroOrMore)

        let r3 = diagram!.relationships[3]
        XCTAssertEqual(r3.fromCardinality, .oneOrMore)
        XCTAssertEqual(r3.toCardinality, .oneOrMore)
    }

    // MARK: - EP-26: Identifying vs non-identifying

    /// EP-26: `--` is `.identifying`, `..` is `.nonIdentifying`.
    func test_EP26_identifyingVsNonIdentifying() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : "identifying"
            C ||..o{ D : "non-identifying"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships[0].identification, .identifying)
        XCTAssertEqual(diagram?.relationships[1].identification, .nonIdentifying)
    }

    // MARK: - EP-27, EP-28, EP-29: Text alias cardinality

    /// EP-27: Text aliases for cardinality are recognized.
    /// EP-28: `to` maps to `.identifying`, `optionally to` maps to `.nonIdentifying`.
    /// EP-29: Text aliases require multi-token lookahead.
    func test_EP27_EP28_EP29_textAliasCardinality() {
        let (diagram, diag) = parse("""
        erDiagram
            A only one to one or more B : "text alias"
            C zero or more optionally to zero or one D : "text alias 2"
            E one or more to only one F : "text alias 3"
            G zero or one to zero or more H : "text alias 4"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 4)

        // A only one to one or more B
        let r0 = diagram!.relationships[0]
        XCTAssertEqual(r0.from, "A")
        XCTAssertEqual(r0.fromCardinality, .exactlyOne)
        XCTAssertEqual(r0.identification, .identifying)
        XCTAssertEqual(r0.toCardinality, .oneOrMore)
        XCTAssertEqual(r0.to, "B")

        // C zero or more optionally to zero or one D
        let r1 = diagram!.relationships[1]
        XCTAssertEqual(r1.from, "C")
        XCTAssertEqual(r1.fromCardinality, .zeroOrMore)
        XCTAssertEqual(r1.identification, .nonIdentifying)
        XCTAssertEqual(r1.toCardinality, .zeroOrOne)
        XCTAssertEqual(r1.to, "D")

        // E one or more to only one F
        let r2 = diagram!.relationships[2]
        XCTAssertEqual(r2.from, "E")
        XCTAssertEqual(r2.fromCardinality, .oneOrMore)
        XCTAssertEqual(r2.identification, .identifying)
        XCTAssertEqual(r2.toCardinality, .exactlyOne)
        XCTAssertEqual(r2.to, "F")

        // G zero or one to zero or more H
        let r3 = diagram!.relationships[3]
        XCTAssertEqual(r3.from, "G")
        XCTAssertEqual(r3.fromCardinality, .zeroOrOne)
        XCTAssertEqual(r3.identification, .identifying)
        XCTAssertEqual(r3.toCardinality, .zeroOrMore)
        XCTAssertEqual(r3.to, "H")
    }

    // MARK: - EP-31: Complete relationship example

    /// EP-31: `Customer ||--o{ Order : places` produces expected fields.
    func test_EP31_completeRelationshipExample() {
        let (diagram, diag) = parse("""
        erDiagram
            Customer ||--o{ Order : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.from, "Customer")
        XCTAssertEqual(rel.fromCardinality, .exactlyOne)
        XCTAssertEqual(rel.identification, .identifying)
        XCTAssertEqual(rel.toCardinality, .zeroOrMore)
        XCTAssertEqual(rel.to, "Order")
        XCTAssertEqual(rel.label, "places")
    }

    // MARK: - EP-32: Missing label produces warning

    /// EP-32: Missing label stores empty string and emits a warning diagnostic.
    func test_EP32_missingLabelWarning() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B :
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.label, "")
        XCTAssertTrue(diag.hasWarnings)
    }

    // MARK: - EP-33: Self-referencing entity

    /// EP-33: Self-referencing entity: `Employee ||--o{ Employee : "manages"` is valid.
    func test_EP33_selfReferencingEntity() {
        let (diagram, diag) = parse("""
        erDiagram
            EMPLOYEE ||--o{ EMPLOYEE : manages
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.from, "EMPLOYEE")
        XCTAssertEqual(rel.to, "EMPLOYEE")
        XCTAssertEqual(rel.label, "manages")
    }

    // MARK: - EP-34: All 16 cardinality combinations

    /// EP-34: All 16 cardinality combinations (4 left x 4 right) are parsed correctly.
    func test_EP34_all16CardinalityCombinations() {
        let (diagram, diag) = parse("""
        erDiagram
            A1 ||--|| B1 : "exactlyOne-exactlyOne"
            A2 ||--|{ B2 : "exactlyOne-oneOrMore"
            A3 ||--o| B3 : "exactlyOne-zeroOrOne"
            A4 ||--o{ B4 : "exactlyOne-zeroOrMore"
            A5 |o--|| B5 : "zeroOrOne-exactlyOne"
            A6 |o--|{ B6 : "zeroOrOne-oneOrMore"
            A7 |o--o| B7 : "zeroOrOne-zeroOrOne"
            A8 |o--o{ B8 : "zeroOrOne-zeroOrMore"
            A9 }|--|| B9 : "oneOrMore-exactlyOne"
            A10 }|--|{ B10 : "oneOrMore-oneOrMore"
            A11 }|--o| B11 : "oneOrMore-zeroOrOne"
            A12 }|--o{ B12 : "oneOrMore-zeroOrMore"
            A13 }o--|| B13 : "zeroOrMore-exactlyOne"
            A14 }o--|{ B14 : "zeroOrMore-oneOrMore"
            A15 }o--o| B15 : "zeroOrMore-zeroOrOne"
            A16 }o--o{ B16 : "zeroOrMore-zeroOrMore"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 16)

        let expected: [(ERCardinality, ERCardinality)] = [
            (.exactlyOne, .exactlyOne),
            (.exactlyOne, .oneOrMore),
            (.exactlyOne, .zeroOrOne),
            (.exactlyOne, .zeroOrMore),
            (.zeroOrOne, .exactlyOne),
            (.zeroOrOne, .oneOrMore),
            (.zeroOrOne, .zeroOrOne),
            (.zeroOrOne, .zeroOrMore),
            (.oneOrMore, .exactlyOne),
            (.oneOrMore, .oneOrMore),
            (.oneOrMore, .zeroOrOne),
            (.oneOrMore, .zeroOrMore),
            (.zeroOrMore, .exactlyOne),
            (.zeroOrMore, .oneOrMore),
            (.zeroOrMore, .zeroOrOne),
            (.zeroOrMore, .zeroOrMore),
        ]

        for (i, (fromCard, toCard)) in expected.enumerated() {
            let rel = diagram!.relationships[i]
            XCTAssertEqual(rel.fromCardinality, fromCard, "Row \(i+1) fromCardinality mismatch")
            XCTAssertEqual(rel.toCardinality, toCard, "Row \(i+1) toCardinality mismatch")
        }
    }

    // MARK: - EP-35: Relationship with empty label

    /// EP-35: Relationship with empty label `""`: valid; label is empty string.
    func test_EP35_emptyQuotedLabel() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : ""
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.label, "")
    }

    // MARK: - EP-36: Quoted entity names in relationships

    /// EP-36: Entity names with spaces in relationships.
    func test_EP36_quotedEntityNamesInRelationships() {
        let (diagram, diag) = parse("""
        erDiagram
            "Order Item" ||--o{ "Line Detail" : contains
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.from, "Order Item")
        XCTAssertEqual(rel.to, "Line Detail")
    }

    // MARK: - EP-37: Undeclared entity implicit creation

    /// EP-37: Relationship referencing undeclared entity: the entity is implicitly declared with no attributes.
    func test_EP37_undeclaredEntityImplicitCreation() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : relates
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        for entity in diagram!.entities {
            XCTAssertEqual(entity.attributes.count, 0)
        }
    }

    // MARK: - EP-38: Malformed cardinality error

    /// EP-38: Malformed cardinality marker produces a `syntaxError` diagnostic; the parser skips the line.
    func test_EP38_malformedCardinalityError() {
        let (diagram, diag) = parse("""
        erDiagram
            A |{--}| B : invalid
            C ||--o{ D : valid
        """)
        XCTAssertNotNil(diagram)
        // The valid relationship should parse
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.from, "C")
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - TC-ER-01: Minimal ER Diagram

    /// TC-ER-01: Minimal ER diagram with one relationship.
    func test_TC_ER_01_minimalERDiagram() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 2)
        XCTAssertEqual(diagram?.relationships.count, 1)

        let ids = Set(diagram!.entities.map(\.id))
        XCTAssertTrue(ids.contains("CUSTOMER"))
        XCTAssertTrue(ids.contains("ORDER"))

        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.fromCardinality, .exactlyOne)
        XCTAssertEqual(rel.identification, .identifying)
        XCTAssertEqual(rel.toCardinality, .zeroOrMore)
        XCTAssertEqual(rel.label, "places")
    }

    // MARK: - TC-ER-02: All Cardinality Combinations

    /// TC-ER-02: Four relationships demonstrating cardinality pairs.
    func test_TC_ER_02_allCardinalityCombinations() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--|| B : "one-to-one"
            C ||--o{ D : "one-to-many"
            E |o--o{ F : "zero-one-to-zero-many"
            G }|--|{ H : "many-to-many"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 4)

        XCTAssertEqual(diagram!.relationships[0].fromCardinality, .exactlyOne)
        XCTAssertEqual(diagram!.relationships[0].toCardinality, .exactlyOne)

        XCTAssertEqual(diagram!.relationships[1].fromCardinality, .exactlyOne)
        XCTAssertEqual(diagram!.relationships[1].toCardinality, .zeroOrMore)

        XCTAssertEqual(diagram!.relationships[2].fromCardinality, .zeroOrOne)
        XCTAssertEqual(diagram!.relationships[2].toCardinality, .zeroOrMore)

        XCTAssertEqual(diagram!.relationships[3].fromCardinality, .oneOrMore)
        XCTAssertEqual(diagram!.relationships[3].toCardinality, .oneOrMore)
    }

    // MARK: - TC-ER-03: Entity with Attributes

    /// TC-ER-03: Entity with 4 attributes including keys and comments.
    func test_TC_ER_03_entityWithAttributes() {
        let (diagram, diag) = parse("""
        erDiagram
            PRODUCT {
                string name PK "Product name"
                int price
                string category FK
                string sku PK,UK "Stock keeping unit"
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let product = diagram!.entities.first!
        XCTAssertEqual(product.id, "PRODUCT")
        XCTAssertEqual(product.attributes.count, 4)

        XCTAssertEqual(product.attributes[0].type, "string")
        XCTAssertEqual(product.attributes[0].name, "name")
        XCTAssertEqual(product.attributes[0].keys, [.primaryKey])
        XCTAssertEqual(product.attributes[0].comment, "Product name")

        XCTAssertEqual(product.attributes[3].name, "sku")
        XCTAssertEqual(product.attributes[3].keys, [.primaryKey, .uniqueKey])
    }

    // MARK: - TC-ER-04: Identifying vs Non-Identifying

    /// TC-ER-04: Identifying (`--`) vs non-identifying (`..`) relationship lines.
    func test_TC_ER_04_identifyingVsNonIdentifying() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : "identifying"
            C ||..o{ D : "non-identifying"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships[0].identification, .identifying)
        XCTAssertEqual(diagram?.relationships[1].identification, .nonIdentifying)
    }

    // MARK: - TC-ER-05: Text Alias Cardinality

    /// TC-ER-05: Text alias cardinality with multi-word sequences.
    func test_TC_ER_05_textAliasCardinality() {
        let (diagram, diag) = parse("""
        erDiagram
            A only one to one or more B : "text alias"
            C zero or more optionally to zero or one D : "text alias 2"
            E one or more to only one F : "text alias 3"
            G zero or one to zero or more H : "text alias 4"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 4)

        // (exactlyOne, oneOrMore, .identifying)
        XCTAssertEqual(diagram!.relationships[0].fromCardinality, .exactlyOne)
        XCTAssertEqual(diagram!.relationships[0].toCardinality, .oneOrMore)
        XCTAssertEqual(diagram!.relationships[0].identification, .identifying)

        // (zeroOrMore, zeroOrOne, .nonIdentifying)
        XCTAssertEqual(diagram!.relationships[1].fromCardinality, .zeroOrMore)
        XCTAssertEqual(diagram!.relationships[1].toCardinality, .zeroOrOne)
        XCTAssertEqual(diagram!.relationships[1].identification, .nonIdentifying)

        // (oneOrMore, exactlyOne, .identifying)
        XCTAssertEqual(diagram!.relationships[2].fromCardinality, .oneOrMore)
        XCTAssertEqual(diagram!.relationships[2].toCardinality, .exactlyOne)
        XCTAssertEqual(diagram!.relationships[2].identification, .identifying)

        // (zeroOrOne, zeroOrMore, .identifying)
        XCTAssertEqual(diagram!.relationships[3].fromCardinality, .zeroOrOne)
        XCTAssertEqual(diagram!.relationships[3].toCardinality, .zeroOrMore)
        XCTAssertEqual(diagram!.relationships[3].identification, .identifying)
    }

    // MARK: - TC-ER-06: Entity Display Alias

    /// TC-ER-06: Entity display alias using square bracket syntax.
    func test_TC_ER_06_entityDisplayAlias() {
        let (diagram, diag) = parse("""
        erDiagram
            p["Product"] {
                string name PK
            }
            c["Customer"] ||--o{ p : buys
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let pEntity = diagram?.entities.first { $0.id == "p" }
        XCTAssertNotNil(pEntity)
        XCTAssertEqual(pEntity?.alias, "Product")

        let cEntity = diagram?.entities.first { $0.id == "c" }
        XCTAssertNotNil(cEntity)
        XCTAssertEqual(cEntity?.alias, "Customer")
    }

    // MARK: - TC-ER-07: Unicode Entity Names

    /// TC-ER-07: Unicode entity names in relationships.
    func test_TC_ER_07_unicodeEntityNames() {
        let (diagram, diag) = parse("""
        erDiagram
            "\u{6CE8}\u{6587}" ||--o{ "\u{5546}\u{54C1}" : contains
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let ids = Set(diagram!.entities.map(\.id))
        XCTAssertTrue(ids.contains("\u{6CE8}\u{6587}"))
        XCTAssertTrue(ids.contains("\u{5546}\u{54C1}"))
    }

    // MARK: - TC-ER-08: Entity with Quoted Name (Spaces)

    /// TC-ER-08: Quoted entity names with spaces.
    func test_TC_ER_08_quotedEntityNameSpaces() {
        let (diagram, diag) = parse("""
        erDiagram
            "Order Item" ||--|| "Order" : "belongs to"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let ids = Set(diagram!.entities.map(\.id))
        XCTAssertTrue(ids.contains("Order Item"))
        XCTAssertTrue(ids.contains("Order"))
        XCTAssertEqual(diagram?.relationships.first?.label, "belongs to")
    }

    // MARK: - TC-ER-09: Self-Referencing Entity

    /// TC-ER-09: Self-referencing entity relationship.
    func test_TC_ER_09_selfReferencingEntity() {
        let (diagram, diag) = parse("""
        erDiagram
            EMPLOYEE ||--o{ EMPLOYEE : manages
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let rel = diagram!.relationships.first!
        XCTAssertEqual(rel.from, "EMPLOYEE")
        XCTAssertEqual(rel.to, "EMPLOYEE")
    }

    // MARK: - TC-ER-10: Error Recovery -- Malformed Cardinality

    /// TC-ER-10: Malformed cardinality on first line, valid second line.
    func test_TC_ER_10_errorRecoveryMalformedCardinality() {
        let (diagram, diag) = parse("""
        erDiagram
            A |{--}| B : invalid
            C ||--o{ D : valid
        """)
        XCTAssertNotNil(diagram)

        // Second line parsed
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.from, "C")

        // Error reported
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - TC-ER-11: Entity with No Attributes (bare)

    /// TC-ER-11: Bare entity declaration on its own line.
    func test_TC_ER_11_bareEntity() {
        let (diagram, diag) = parse("""
        erDiagram
            SIMPLE_ENTITY
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 1)
        XCTAssertEqual(diagram?.entities.first?.id, "SIMPLE_ENTITY")
        XCTAssertEqual(diagram?.entities.first?.attributes.count, 0)
    }

    // MARK: - TC-ER-12: Empty ER Diagram

    /// TC-ER-12: Empty ER diagram with no content.
    func test_TC_ER_12_emptyERDiagram() {
        let (diagram, diag) = parse("erDiagram\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 0)
        XCTAssertEqual(diagram?.relationships.count, 0)
    }

    // MARK: - TC-ER-13: Missing Relationship Label

    /// TC-ER-13: Missing relationship label emits warning.
    func test_TC_ER_13_missingRelationshipLabel() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B :
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.label, "")
        XCTAssertTrue(diag.hasWarnings)
    }

    // MARK: - Additional EP-27 text alias variants

    /// EP-27: Additional text alias variants: "one or many", "zero or many".
    func test_EP27_textAliasVariants_manyAliases() {
        let (diagram, diag) = parse("""
        erDiagram
            A only one to one or many B : "one-or-many"
            C zero or many optionally to only one D : "zero-or-many"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 2)

        // "one or many" = oneOrMore
        XCTAssertEqual(diagram!.relationships[0].toCardinality, .oneOrMore)

        // "zero or many" = zeroOrMore
        XCTAssertEqual(diagram!.relationships[1].fromCardinality, .zeroOrMore)
    }

    // MARK: - Non-identifying with text alias

    /// EP-28: `optionally to` maps to `.nonIdentifying`.
    func test_EP28_optionallyToNonIdentifying() {
        let (diagram, diag) = parse("""
        erDiagram
            A only one optionally to one or more B : "non-id"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.identification, .nonIdentifying)
    }

    // MARK: - All 16 combinations with non-identifying

    /// EP-34 extended: All 16 combinations also work with non-identifying (`..`).
    func test_EP34_all16NonIdentifying() {
        let (diagram, diag) = parse("""
        erDiagram
            A1 ||..|| B1 : "r1"
            A2 ||..|{ B2 : "r2"
            A3 ||..o| B3 : "r3"
            A4 ||..o{ B4 : "r4"
            A5 |o..|| B5 : "r5"
            A6 |o..|{ B6 : "r6"
            A7 |o..o| B7 : "r7"
            A8 |o..o{ B8 : "r8"
            A9 }|..|| B9 : "r9"
            A10 }|..|{ B10 : "r10"
            A11 }|..o| B11 : "r11"
            A12 }|..o{ B12 : "r12"
            A13 }o..|| B13 : "r13"
            A14 }o..|{ B14 : "r14"
            A15 }o..o| B15 : "r15"
            A16 }o..o{ B16 : "r16"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 16)

        // All should be non-identifying
        for rel in diagram!.relationships {
            XCTAssertEqual(rel.identification, .nonIdentifying)
        }

        let expected: [(ERCardinality, ERCardinality)] = [
            (.exactlyOne, .exactlyOne),
            (.exactlyOne, .oneOrMore),
            (.exactlyOne, .zeroOrOne),
            (.exactlyOne, .zeroOrMore),
            (.zeroOrOne, .exactlyOne),
            (.zeroOrOne, .oneOrMore),
            (.zeroOrOne, .zeroOrOne),
            (.zeroOrOne, .zeroOrMore),
            (.oneOrMore, .exactlyOne),
            (.oneOrMore, .oneOrMore),
            (.oneOrMore, .zeroOrOne),
            (.oneOrMore, .zeroOrMore),
            (.zeroOrMore, .exactlyOne),
            (.zeroOrMore, .oneOrMore),
            (.zeroOrMore, .zeroOrOne),
            (.zeroOrMore, .zeroOrMore),
        ]

        for (i, (fromCard, toCard)) in expected.enumerated() {
            let rel = diagram!.relationships[i]
            XCTAssertEqual(rel.fromCardinality, fromCard, "Row \(i+1) fromCardinality mismatch")
            XCTAssertEqual(rel.toCardinality, toCard, "Row \(i+1) toCardinality mismatch")
        }
    }

    // MARK: - Entity alias without attributes

    /// EP-08: Entity display alias on a bare entity (no attribute block).
    func test_EP08_entityDisplayAliasNoAttributes() {
        let (diagram, diag) = parse("""
        erDiagram
            p["Product"]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let entity = diagram?.entities.first
        XCTAssertEqual(entity?.id, "p")
        XCTAssertEqual(entity?.alias, "Product")
        XCTAssertEqual(entity?.attributes.count, 0)
    }

    // MARK: - Codable round-trip for all types

    /// EP-02: All ER diagram AST types round-trip through Codable.
    func test_EP02_codableRoundTrip() {
        let range = SourceRange.empty
        let attr = ERAttribute(type: "string", name: "id", keys: [.primaryKey, .foreignKey], comment: "test", range: range)
        let entity = EREntity(id: "Test", alias: "TestAlias", attributes: [attr], range: range)
        let rel = ERRelationship(from: "A", fromCardinality: .exactlyOne, to: "B", toCardinality: .zeroOrMore, identification: .identifying, label: "has", range: range)
        let diagram = ERDiagram(entities: [entity], relationships: [rel], range: range)

        let encoder = JSONEncoder()
        let data = try! encoder.encode(diagram)
        let decoder = JSONDecoder()
        let decoded = try! decoder.decode(ERDiagram.self, from: data)

        XCTAssertEqual(diagram, decoded)
        XCTAssertEqual(decoded.entities.first?.alias, "TestAlias")
        XCTAssertEqual(decoded.relationships.first?.identification, .identifying)
    }
}
