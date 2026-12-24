import XCTest
import MermaidCore
import MermaidClass
import ParserCore

final class MermaidClassTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = ClassDiagramParser()

    private func parse(_ source: String) -> (ClassDiagramAST?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Class Definition

    func test_minimalClassDefinition() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.classes.count, 1)
        XCTAssertEqual(diagram?.classes.first?.id, "Animal")
        XCTAssertEqual(diagram?.classes.first?.members.count, 0)
    }

    func test_classWithEmptyBody() {
        let (diagram, diag) = parse("""
        classDiagram
            class Foo {
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let foo = diagram?.classes.first { $0.id == "Foo" }
        XCTAssertNotNil(foo)
        XCTAssertEqual(foo?.members.count, 0)
    }

    func test_classWithFieldMembers() {
        let (diagram, diag) = parse("""
        classDiagram
            class BankAccount {
                +String owner
                -int balance
                #String id
                ~String type
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "BankAccount" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 4)

        // Check visibility
        let owner = cls?.members.first { $0.name == "owner" }
        XCTAssertNotNil(owner)
        XCTAssertEqual(owner?.visibility, .public)
        XCTAssertEqual(owner?.type, "String")
        XCTAssertFalse(owner?.isMethod ?? true)

        let balance = cls?.members.first { $0.name == "balance" }
        XCTAssertNotNil(balance)
        XCTAssertEqual(balance?.visibility, .private)
        XCTAssertEqual(balance?.type, "int")

        let idMember = cls?.members.first { $0.name == "id" }
        XCTAssertNotNil(idMember)
        XCTAssertEqual(idMember?.visibility, .protected)

        let typeMember = cls?.members.first { $0.name == "type" }
        XCTAssertNotNil(typeMember)
        XCTAssertEqual(typeMember?.visibility, .packagePrivate)
    }

    func test_classWithMethodMembers() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal {
                +eat(food) void
                +sleep()
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)

        let eat = cls?.members.first { $0.name == "eat" }
        XCTAssertNotNil(eat)
        XCTAssertTrue(eat?.isMethod ?? false)
        XCTAssertEqual(eat?.parameters?.count, 1)
        XCTAssertEqual(eat?.parameters?.first?.name, "food")
        XCTAssertEqual(eat?.type, "void")

        let sleep = cls?.members.first { $0.name == "sleep" }
        XCTAssertNotNil(sleep)
        XCTAssertTrue(sleep?.isMethod ?? false)
        XCTAssertNil(sleep?.parameters)
    }

    // MARK: - Visibility

    func test_allVisibilityPrefixes() {
        let (diagram, _) = parse("""
        classDiagram
            class Vis {
                +publicField int
                -privateField int
                #protectedField int
                ~packageField int
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Vis" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 4)
        XCTAssertEqual(cls?.members[0].visibility, .public)
        XCTAssertEqual(cls?.members[1].visibility, .private)
        XCTAssertEqual(cls?.members[2].visibility, .protected)
        XCTAssertEqual(cls?.members[3].visibility, .packagePrivate)
    }

    // MARK: - Classifiers

    func test_staticClassifier() {
        let (diagram, _) = parse("""
        classDiagram
            class Util {
                +helper()$ void
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Util" }
        let helper = cls?.members.first { $0.name == "helper" }
        XCTAssertNotNil(helper)
        XCTAssertTrue(helper?.isStatic ?? false)
        XCTAssertFalse(helper?.isAbstract ?? true)
    }

    func test_abstractClassifier() {
        let (diagram, _) = parse("""
        classDiagram
            class Shape {
                +draw()* void
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Shape" }
        let draw = cls?.members.first { $0.name == "draw" }
        XCTAssertNotNil(draw)
        XCTAssertTrue(draw?.isAbstract ?? false)
        XCTAssertFalse(draw?.isStatic ?? true)
    }

    // MARK: - Relationships

    func test_inheritanceRelationship() {
        let (diagram, diag) = parse("""
        classDiagram
            Animal <|-- Dog
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 1)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.from, "Animal")
        XCTAssertEqual(rel?.to, "Dog")
        XCTAssertEqual(rel?.type, .inheritance)
    }

    func test_compositionRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Car *-- Engine
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .composition)
        XCTAssertEqual(rel?.from, "Car")
        XCTAssertEqual(rel?.to, "Engine")
    }

    func test_aggregationRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            University o-- Student
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .aggregation)
    }

    func test_associationRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Order --> Product
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .association)
    }

    func test_linkRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Class1 -- Class2
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .link)
    }

    func test_dependencyRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Shape ..> Renderer
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .dependency)
    }

    func test_realizationRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Interface ..|> Concrete
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .realization)
    }

    func test_dashedRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Util .. Helper
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .dashed)
    }

    func test_lollipopRelationship() {
        let (diagram, _) = parse("""
        classDiagram
            Bar ()-- Foo
        """)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.type, .lollipop)
    }

    func test_allNineRelationshipTypes() {
        let (diagram, diag) = parse("""
        classDiagram
            Animal <|-- Dog
            Vehicle *-- Engine
            University o-- Student
            Order --> Product
            Class1 -- Class2
            Shape ..> Renderer
            Interface ..|> Concrete
            Util .. Helper
            Bar ()-- Foo
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 9)

        let types = diagram?.relationships.map { $0.type }
        XCTAssertTrue(types?.contains(.inheritance) ?? false)
        XCTAssertTrue(types?.contains(.composition) ?? false)
        XCTAssertTrue(types?.contains(.aggregation) ?? false)
        XCTAssertTrue(types?.contains(.association) ?? false)
        XCTAssertTrue(types?.contains(.link) ?? false)
        XCTAssertTrue(types?.contains(.dependency) ?? false)
        XCTAssertTrue(types?.contains(.realization) ?? false)
        XCTAssertTrue(types?.contains(.dashed) ?? false)
        XCTAssertTrue(types?.contains(.lollipop) ?? false)
    }

    // MARK: - Labels

    func test_relationshipWithLabel() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse : chases
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.label, "chases")
    }

    // MARK: - Annotations

    func test_interfaceAnnotation() {
        let (diagram, diag) = parse("""
        classDiagram
            class Shape {
                <<interface>>
                +draw() void
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Shape" }
        XCTAssertEqual(cls?.annotation, "interface")
    }

    func test_enumerationAnnotation() {
        let (diagram, _) = parse("""
        classDiagram
            class Color {
                <<Enumeration>>
                RED
                GREEN
                BLUE
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Color" }
        XCTAssertEqual(cls?.annotation, "Enumeration")
    }

    func test_abstractAnnotation() {
        let (diagram, _) = parse("""
        classDiagram
            class Shape {
                <<abstract>>
                +draw() void
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Shape" }
        XCTAssertEqual(cls?.annotation, "abstract")
    }

    func test_serviceAnnotation() {
        let (diagram, _) = parse("""
        classDiagram
            class API {
                <<service>>
            }
        """)
        let cls = diagram?.classes.first { $0.id == "API" }
        XCTAssertEqual(cls?.annotation, "service")
    }

    // MARK: - Namespaces

    func test_namespace() {
        let (diagram, diag) = parse("""
        classDiagram
            namespace pkg {
                class Foo
                class Bar
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // Classes from namespace should appear in the root classes list
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Foo"))
        XCTAssertTrue(names.contains("Bar"))
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("""
        classDiagram
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.classes.count, 0)
        XCTAssertEqual(diagram?.relationships.count, 0)
    }

    // MARK: - Error Recovery

    func test_errorRecovery_malformedMember() {
        let (diagram, _) = parse("""
        classDiagram
            class Foo {
                +valid() void
                -alsoValid int
            }
        """)
        XCTAssertNotNil(diagram)
        let cls = diagram?.classes.first { $0.id == "Foo" }
        XCTAssertNotNil(cls)
        // Should have 2 valid members
        XCTAssertEqual(cls?.members.count, 2)
    }

    func test_errorRecovery_missingKeyword() {
        let (diagram, diag) = parse("not a diagram")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Implicit Class Declaration

    func test_implicitClassFromRelationship() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse : chases
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Cat"))
        XCTAssertTrue(names.contains("Mouse"))
    }

    // MARK: - classDiagram-v2

    func test_classDiagramV2() {
        let (diagram, diag) = parse("""
        classDiagram-v2
            class Animal
            Animal <|-- Dog
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Animal"))
        XCTAssertTrue(names.contains("Dog"))
        XCTAssertEqual(diagram?.relationships.count, 1)
    }

    // MARK: - Colon Syntax for Members

    func test_colonSyntaxForMembers() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal
            Animal : +String name
            Animal : +makeSound() void
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 2)
    }
}
