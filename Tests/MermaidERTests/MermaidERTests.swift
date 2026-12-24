import XCTest
import MermaidCore
import MermaidER
import ParserCore

final class MermaidERTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = ERDiagramParser()

    private func parse(_ source: String) -> (ERDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("erDiagram\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 0)
        XCTAssertEqual(diagram?.relationships.count, 0)
    }

    // MARK: - Entity with Attributes

    func test_entityWithAttributes() {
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

        let product = diagram?.entities.first
        XCTAssertEqual(product?.id, "PRODUCT")
        XCTAssertEqual(product?.attributes.count, 4)

        // name: string, PK, "Product name"
        let nameAttr = product?.attributes[0]
        XCTAssertEqual(nameAttr?.type, "string")
        XCTAssertEqual(nameAttr?.name, "name")
        XCTAssertEqual(nameAttr?.keys, [.primaryKey])
        XCTAssertEqual(nameAttr?.comment, "Product name")

        // price: int, no keys, no comment
        let priceAttr = product?.attributes[1]
        XCTAssertEqual(priceAttr?.type, "int")
        XCTAssertEqual(priceAttr?.name, "price")
        XCTAssertEqual(priceAttr?.keys, [])
        XCTAssertNil(priceAttr?.comment)

        // category: string, FK
        let catAttr = product?.attributes[2]
        XCTAssertEqual(catAttr?.type, "string")
        XCTAssertEqual(catAttr?.name, "category")
        XCTAssertEqual(catAttr?.keys, [.foreignKey])

        // sku: string, PK,UK, "Stock keeping unit"
        let skuAttr = product?.attributes[3]
        XCTAssertEqual(skuAttr?.type, "string")
        XCTAssertEqual(skuAttr?.name, "sku")
        XCTAssertEqual(skuAttr?.keys, [.primaryKey, .uniqueKey])
        XCTAssertEqual(skuAttr?.comment, "Stock keeping unit")
    }

    // MARK: - PK, FK, UK Keys

    func test_attributeKeys() {
        let (diagram, diag) = parse("""
        erDiagram
            T {
                int id PK
                int ref FK
                string code UK
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let attrs = diagram?.entities.first?.attributes ?? []
        XCTAssertEqual(attrs.count, 3)
        XCTAssertEqual(attrs[0].keys, [.primaryKey])
        XCTAssertEqual(attrs[1].keys, [.foreignKey])
        XCTAssertEqual(attrs[2].keys, [.uniqueKey])
    }

    func test_combinedKeys() {
        let (diagram, diag) = parse("""
        erDiagram
            T {
                string id PK,FK,UK "Combined"
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let attr = diagram?.entities.first?.attributes.first
        XCTAssertEqual(attr?.keys, [.primaryKey, .foreignKey, .uniqueKey])
        XCTAssertEqual(attr?.comment, "Combined")
    }

    // MARK: - Relationships

    func test_simpleRelationship() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 1)

        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.from, "CUSTOMER")
        XCTAssertEqual(rel?.fromCardinality, .exactlyOne)
        XCTAssertEqual(rel?.to, "ORDER")
        XCTAssertEqual(rel?.toCardinality, .zeroOrMore)
        XCTAssertEqual(rel?.identification, .identifying)
        XCTAssertEqual(rel?.label, "places")

        // Both entities auto-created
        let ids = diagram?.entities.map(\.id) ?? []
        XCTAssertTrue(ids.contains("CUSTOMER"))
        XCTAssertTrue(ids.contains("ORDER"))
    }

    // MARK: - All Cardinality Combinations

    func test_allCardinalityCombinations() {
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

        let r0 = diagram?.relationships[0]
        XCTAssertEqual(r0?.fromCardinality, .exactlyOne)
        XCTAssertEqual(r0?.toCardinality, .exactlyOne)

        let r1 = diagram?.relationships[1]
        XCTAssertEqual(r1?.fromCardinality, .exactlyOne)
        XCTAssertEqual(r1?.toCardinality, .zeroOrMore)

        let r2 = diagram?.relationships[2]
        XCTAssertEqual(r2?.fromCardinality, .zeroOrOne)
        XCTAssertEqual(r2?.toCardinality, .zeroOrMore)

        let r3 = diagram?.relationships[3]
        XCTAssertEqual(r3?.fromCardinality, .oneOrMore)
        XCTAssertEqual(r3?.toCardinality, .oneOrMore)
    }

    // MARK: - Relationship Labels

    func test_quotedRelationshipLabel() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : "has many"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.label, "has many")
    }

    func test_unquotedRelationshipLabel() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.label, "places")
    }

    // MARK: - Identifying vs Non-Identifying

    func test_identifyingRelationship() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B : "identifying"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.identification, .identifying)
    }

    func test_nonIdentifyingRelationship() {
        let (diagram, diag) = parse("""
        erDiagram
            C ||..o{ D : "non-identifying"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.first?.identification, .nonIdentifying)
    }

    // MARK: - Auto-Created Entities

    func test_autoCreatedEntities() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
            ORDER ||--|{ LINE_ITEM : contains
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // All 3 entities should be auto-created
        let ids = Set(diagram?.entities.map(\.id) ?? [])
        XCTAssertEqual(ids.count, 3)
        XCTAssertTrue(ids.contains("CUSTOMER"))
        XCTAssertTrue(ids.contains("ORDER"))
        XCTAssertTrue(ids.contains("LINE_ITEM"))
    }

    func test_entityDefinedThenReferencedInRelationship() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER {
                string name PK
            }
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // CUSTOMER already defined with attributes, should not be duplicated
        let customers = diagram?.entities.filter { $0.id == "CUSTOMER" } ?? []
        XCTAssertEqual(customers.count, 1)
        XCTAssertEqual(customers.first?.attributes.count, 1)

        // ORDER auto-created
        let orders = diagram?.entities.filter { $0.id == "ORDER" } ?? []
        XCTAssertEqual(orders.count, 1)
        XCTAssertEqual(orders.first?.attributes.count, 0)
    }

    // MARK: - Self-Referencing Entity

    func test_selfReferencingEntity() {
        let (diagram, diag) = parse("""
        erDiagram
            EMPLOYEE ||--o{ EMPLOYEE : manages
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.from, "EMPLOYEE")
        XCTAssertEqual(rel?.to, "EMPLOYEE")
    }

    // MARK: - Entity with No Attributes

    func test_entityWithNoAttributes() {
        let (diagram, diag) = parse("""
        erDiagram
            SIMPLE_ENTITY {
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 1)
        XCTAssertEqual(diagram?.entities.first?.id, "SIMPLE_ENTITY")
        XCTAssertEqual(diagram?.entities.first?.attributes.count, 0)
    }

    // MARK: - Bare Entity Reference

    func test_bareEntityReference() {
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

    // MARK: - Multiple Relationships

    func test_multipleRelationships() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER ||--o{ ORDER : places
            ORDER ||--|{ LINE_ITEM : contains
            LINE_ITEM }o--|| PRODUCT : "refers to"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 3)

        let r2 = diagram?.relationships[2]
        XCTAssertEqual(r2?.from, "LINE_ITEM")
        XCTAssertEqual(r2?.fromCardinality, .zeroOrMore)
        XCTAssertEqual(r2?.to, "PRODUCT")
        XCTAssertEqual(r2?.toCardinality, .exactlyOne)
    }

    // MARK: - Error Recovery

    func test_errorRecoverySkipsInvalidLine() {
        let (diagram, _) = parse("""
        erDiagram
            INVALID_LINE ??? bad
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)

        // The valid relationship should be parsed
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.from, "CUSTOMER")
    }

    // MARK: - Missing Relationship Label

    func test_missingRelationshipLabel() {
        let (diagram, diag) = parse("""
        erDiagram
            A ||--o{ B :
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.relationships.first?.label, "")
        XCTAssertTrue(diag.hasWarnings)
    }

    // MARK: - Combined Entities and Relationships

    func test_combinedEntitiesAndRelationships() {
        let (diagram, diag) = parse("""
        erDiagram
            CUSTOMER {
                string name PK "Customer name"
                string email UK
            }
            ORDER {
                int id PK
                date orderDate
            }
            CUSTOMER ||--o{ ORDER : places
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.entities.count, 2)
        XCTAssertEqual(diagram?.relationships.count, 1)

        let customer = diagram?.entities.first { $0.id == "CUSTOMER" }
        XCTAssertEqual(customer?.attributes.count, 2)

        let order = diagram?.entities.first { $0.id == "ORDER" }
        XCTAssertEqual(order?.attributes.count, 2)
    }

    // MARK: - No erDiagram Keyword

    func test_missingKeyword() {
        let (diagram, diag) = parse("flowchart LR\n  A --> B")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }
}
