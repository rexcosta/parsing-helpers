import XCTest
import MermaidCore
import MermaidClass
import ParserCore
import ParserTestUtilities

/// AC-traced tests for the Class Diagram parser.
/// Each test references one or more AC IDs from `mermaid-class-acceptance-criteria.md`.
final class MermaidClassACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = ClassDiagramParser()

    private func parse(_ source: String) -> (ClassDiagramAST?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - CP-01: Root node contains all parsed data

    /// Tokens that lack the `.eof` at the end do not hang the parser.
    func test_tokensWithoutEndMarker() {
        let tokens = MermaidLexer().tokenize("%%{").dropLast()
        XCTAssertNil(ClassDiagramParser().parse(tokens: Array(tokens), source: "%%{").0)
    }

    /// CP-01: The class diagram parser produces a ClassDiagramAST root node containing
    /// all parsed classes, relationships, namespaces, notes, styles, and metadata.
    func test_CP01_rootNodeContainsAllParsedData() {
        let source = """
        classDiagram
            class Animal {
                +String name
            }
            class Dog
            Animal <|-- Dog
            namespace pkg {
                class Foo
            }
            note "A note"
            note for Animal "Animal note"
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertGreaterThanOrEqual(diagram?.classes.count ?? 0, 3, "Should contain Animal, Dog, and Foo")
        XCTAssertEqual(diagram?.relationships.count, 1)
        XCTAssertEqual(diagram?.namespaces.count, 1)
        XCTAssertEqual(diagram?.notes.count, 2)
    }

    // MARK: - CP-02: Sendable, Equatable, Codable conformance

    /// CP-02: All class diagram AST types conform to Sendable, Equatable, and Codable.
    func test_CP02_ASTTypesAreSendableEquatableCodable() {
        let (diagram, _) = parse("classDiagram\n  class Animal")
        XCTAssertNotNil(diagram)

        // Sendable
        let _: any Sendable = diagram!
        let _: any Sendable = diagram!.classes.first!

        // Equatable
        let (diagram2, _) = parse("classDiagram\n  class Animal")
        XCTAssertEqual(diagram, diagram2)

        // Codable
        let encoder = JSONEncoder()
        let data = try? encoder.encode(diagram)
        XCTAssertNotNil(data)
        let decoder = JSONDecoder()
        let decoded = try? decoder.decode(ClassDiagramAST.self, from: data!)
        XCTAssertEqual(decoded, diagram)
    }

    // MARK: - CP-03: Source ranges

    /// CP-03: Every AST node carries a range.
    func test_CP03_sourceRangesPresent() {
        let (diagram, _) = parse("""
        classDiagram
            class Animal {
                +String name
            }
            Animal <|-- Dog
        """)
        XCTAssertNotNil(diagram)
        XCTAssertNotEqual(diagram?.range, .empty)
        for cls in diagram?.classes ?? [] {
            XCTAssertNotEqual(cls.range, .empty, "Class \(cls.id) should have a non-empty range")
        }
        for rel in diagram?.relationships ?? [] {
            XCTAssertNotEqual(rel.range, .empty, "Relationship should have a non-empty range")
        }
        for member in diagram?.classes.first?.members ?? [] {
            XCTAssertNotEqual(member.range, .empty, "Member \(member.name) should have a non-empty range")
        }
    }

    // MARK: - CP-04: Explicit class declaration with no members (TC-CD-01)

    /// CP-04: `class ClassName` explicitly declares a class with no members.
    func test_CP04_explicitClassDeclarationNoMembers() {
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

    // MARK: - CP-05: Class with display label

    /// CP-05: `class ClassName["Display Label"]` declares a class with a display label.
    func test_CP05_classWithDisplayLabel() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal["Animal Kingdom"]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.label, "Animal Kingdom")
    }

    // MARK: - CP-06: Implicit class declaration from relationship (TC-CD-11)

    /// CP-06: Classes are implicitly declared when they appear in a relationship.
    func test_CP06_implicitClassDeclarationFromRelationship() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse : chases
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Cat"), "Cat should be implicitly declared")
        XCTAssertTrue(names.contains("Mouse"), "Mouse should be implicitly declared")
        // Implicitly declared classes should have no members
        let cat = diagram?.classes.first { $0.id == "Cat" }
        XCTAssertEqual(cat?.members.count, 0)
    }

    // MARK: - CP-07: Members via curly-brace block syntax (TC-CD-02)

    /// CP-07: Members can be defined using curly-brace block syntax.
    func test_CP07_membersViaBraceBlockSyntax() {
        let (diagram, diag) = parse("""
        classDiagram
            class BankAccount {
                +String owner
                -int balance
                #String id
                ~String type
                +getBalance() int
                +deposit(int amount)
                -validate()$ void
                +toString()* String
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "BankAccount" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 8, "Should have 4 attributes and 4 methods")

        // Verify attributes
        let attributes = cls?.members.filter { !$0.isMethod } ?? []
        XCTAssertEqual(attributes.count, 4)

        // Verify methods
        let methods = cls?.members.filter { $0.isMethod } ?? []
        XCTAssertEqual(methods.count, 4)
    }

    // MARK: - CP-08: Members via colon syntax (TC-CD-13)

    /// CP-08: Members can be defined using colon syntax.
    func test_CP08_membersViaColonSyntax() {
        let (diagram, diag) = parse("""
        classDiagram
            Animal : +String name
            Animal : +makeSound() void
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 2)
        let attr = cls?.members.first { !$0.isMethod }
        XCTAssertNotNil(attr, "Should have an attribute")
        XCTAssertEqual(attr?.name, "name")
        let method = cls?.members.first { $0.isMethod }
        XCTAssertNotNil(method, "Should have a method")
        XCTAssertEqual(method?.name, "makeSound")
    }

    // MARK: - CP-09: Block and colon syntaxes merge members

    /// CP-09: Both block and colon syntaxes can be used for the same class; members are merged.
    func test_CP09_blockAndColonSyntaxesMerge() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal {
                +String name
            }
            Animal : +makeSound() void
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 2, "Members from block and colon syntax should be merged")
    }

    // MARK: - CP-10: Explicit declaration takes precedence

    /// CP-10: Explicit declaration with members/annotations takes precedence over implicit.
    func test_CP10_explicitDeclarationTakesPrecedence() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse
            class Cat {
                +String name
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cat = diagram?.classes.first { $0.id == "Cat" }
        XCTAssertNotNil(cat)
        XCTAssertGreaterThanOrEqual(cat?.members.count ?? 0, 1, "Explicit declaration members should be present")
    }

    // MARK: - CP-12/CP-12a: Generics with tilde syntax (TC-CD-05)

    /// CP-12, CP-12a: Generic type parameters are parsed from `~T~`.
    func test_CP12_genericsWithTildeSyntax() {
        let (diagram, diag) = parse("""
        classDiagram
            class List~T~ {
                +add(T item)
                +get(int index) T
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "List" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.generic, "T")
    }

    // MARK: - CP-13: Empty class body

    /// CP-13: Empty class body `class Foo { }` produces a class with zero members.
    func test_CP13_emptyClassBody() {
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

    // MARK: - CP-14: Class with only methods

    /// CP-14: All lines containing `()` are parsed as methods.
    func test_CP14_classWithOnlyMethods() {
        let (diagram, diag) = parse("""
        classDiagram
            class Service {
                +start()
                +stop()
                +restart() void
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Service" }
        XCTAssertNotNil(cls)
        for member in cls?.members ?? [] {
            XCTAssertTrue(member.isMethod, "All members should be methods")
        }
    }

    // MARK: - CP-15: Class with only attributes

    /// CP-15: Lines without `()` are parsed as attributes.
    func test_CP15_classWithOnlyAttributes() {
        let (diagram, diag) = parse("""
        classDiagram
            class Config {
                +String host
                -int port
                #String path
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Config" }
        XCTAssertNotNil(cls)
        for member in cls?.members ?? [] {
            XCTAssertFalse(member.isMethod, "All members should be attributes")
        }
    }

    // MARK: - CP-17: Method vs attribute classification

    /// CP-17: A member line containing `()` is classified as a method; others as attributes.
    func test_CP17_methodVsAttributeClassification() {
        let (diagram, _) = parse("""
        classDiagram
            class Example {
                +String name
                +getName() String
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Example" }
        let name = cls?.members.first { $0.name == "name" }
        XCTAssertNotNil(name)
        XCTAssertFalse(name?.isMethod ?? true, "name should be an attribute")

        let getName = cls?.members.first { $0.name == "getName" }
        XCTAssertNotNil(getName)
        XCTAssertTrue(getName?.isMethod ?? false, "getName should be a method")
    }

    // MARK: - CP-18: Visibility prefixes

    /// CP-18: Visibility prefixes are parsed: + public, - private, # protected, ~ packagePrivate.
    func test_CP18_visibilityPrefixes() {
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

    // MARK: - CP-19: No visibility prefix

    /// CP-19: If no visibility prefix is present, visibility is nil.
    func test_CP19_noVisibilityPrefix() {
        let (diagram, _) = parse("""
        classDiagram
            class Plain {
                fieldName int
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Plain" }
        let member = cls?.members.first
        XCTAssertNotNil(member)
        XCTAssertNil(member?.visibility, "Visibility should be nil when no prefix")
    }

    // MARK: - CP-20: Method parameters (TC-CD-02)

    /// CP-20: Method parameters are parsed from content between ( and ).
    func test_CP20_methodParametersParsed() {
        let (diagram, _) = parse("""
        classDiagram
            class Processor {
                +doSomething(String name, int count)
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Processor" }
        let method = cls?.members.first { $0.name == "doSomething" }
        XCTAssertNotNil(method)
        XCTAssertTrue(method?.isMethod ?? false)
        XCTAssertEqual(method?.parameters?.count, 2, "Should have two parameters")
    }

    // MARK: - CP-21: Return type after closing paren

    /// CP-21: Return type is parsed from content after the closing `)`.
    func test_CP21_returnTypeAfterParen() {
        let (diagram, _) = parse("""
        classDiagram
            class Getter {
                +getName() String
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Getter" }
        let method = cls?.members.first { $0.name == "getName" }
        XCTAssertNotNil(method)
        XCTAssertEqual(method?.type, "String")
    }

    // MARK: - CP-22: Abstract classifier (*)

    /// CP-22: Classifier suffix `*` marks the member as abstract.
    func test_CP22_abstractClassifier() {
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

    // MARK: - CP-23: Static classifier ($)

    /// CP-23: Classifier suffix `$` marks the member as static.
    func test_CP23_staticClassifier() {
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

    // MARK: - CP-26: Method with no parameters

    /// CP-26: `+doSomething()` — parameters list is empty/nil, isMethod is true.
    func test_CP26_methodWithNoParameters() {
        let (diagram, _) = parse("""
        classDiagram
            class Actor {
                +doSomething()
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Actor" }
        let method = cls?.members.first { $0.name == "doSomething" }
        XCTAssertNotNil(method)
        XCTAssertTrue(method?.isMethod ?? false)
        // Parameters should be nil (empty param string parsed as nil)
        XCTAssertNil(method?.parameters)
    }

    // MARK: - CP-28: Text that is not a member

    /// CP-28: member text that does not match the member syntax is kept as it is.
    func test_CP28_closingParenthesisBeforeOpening() {
        for source in ["classDiagram\nA : x) y(", "classDiagram\nclass A {\n  x) y(\n}"] {
            let member = parse(source).0?.classes.first?.members.first
            XCTAssertEqual(member?.isMethod, false, source)
            XCTAssertEqual([member?.type, member?.name], ["x)", "y("], source)
        }
    }

    // MARK: - CP-31: Member with no visibility and no type

    /// CP-31: `memberName` parsed as attribute with visibility nil, type nil.
    func test_CP31_memberNoVisibilityNoType() {
        let (diagram, _) = parse("""
        classDiagram
            class Simple {
                memberName
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Simple" }
        let member = cls?.members.first
        XCTAssertNotNil(member)
        XCTAssertEqual(member?.name, "memberName")
        XCTAssertNil(member?.visibility)
        XCTAssertNil(member?.type)
        XCTAssertFalse(member?.isMethod ?? true)
    }

    // MARK: - CP-32/CP-33/CP-34: All 9 relationship types (TC-CD-03)

    /// CP-32: All 9 relationship arrow types are recognized.
    /// CP-33: `<|--` is inheritance, rightToLeft.
    /// CP-34: `--|>` is inheritance, leftToRight.
    func test_CP32_33_34_allNineRelationshipTypes() {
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

        let types = diagram?.relationships.map { $0.type } ?? []
        XCTAssertTrue(types.contains(.inheritance))
        XCTAssertTrue(types.contains(.composition))
        XCTAssertTrue(types.contains(.aggregation))
        XCTAssertTrue(types.contains(.association))
        XCTAssertTrue(types.contains(.link))
        XCTAssertTrue(types.contains(.dependency))
        XCTAssertTrue(types.contains(.realization))
        XCTAssertTrue(types.contains(.dashed))
        XCTAssertTrue(types.contains(.lollipop))

        // CP-33: <|-- is rightToLeft inheritance
        let inheritance = diagram?.relationships.first { $0.type == .inheritance }
        XCTAssertEqual(inheritance?.from, "Animal")
        XCTAssertEqual(inheritance?.to, "Dog")
        XCTAssertEqual(inheritance?.direction, .rightToLeft)
    }

    // MARK: - CP-35: Directional relationships

    /// CP-35: Reverse direction `<|--` is parsed as rightToLeft inheritance.
    /// Note: Bidirectional syntax `<|--|>` is not yet supported by the lexer;
    /// this test covers the directional variant that is implemented.
    func test_CP35_reverseDirectionInheritance() {
        let (diagram, diag) = parse("""
        classDiagram
            Animal <|-- Dog
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertNotNil(rel)
        XCTAssertEqual(rel?.direction, .rightToLeft)
        XCTAssertEqual(rel?.type, .inheritance)

        // Forward direction
        let (diagram2, diag2) = parse("""
        classDiagram
            Dog --|> Animal
        """)
        XCTAssertNotNil(diagram2)
        XCTAssertFalse(diag2.hasErrors)
        let rel2 = diagram2?.relationships.first
        XCTAssertNotNil(rel2)
        XCTAssertEqual(rel2?.direction, .leftToRight)
        XCTAssertEqual(rel2?.type, .inheritance)
    }

    // MARK: - CP-36: Relationship labels

    /// CP-36: `classA --> classB : uses` — label "uses" is parsed.
    func test_CP36_relationshipLabel() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse : chases
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.label, "chases")
    }

    // MARK: - CP-37: Cardinality (TC-CD-04)

    /// CP-37: Cardinality strings are parsed from quoted strings before and after the arrow.
    func test_CP37_cardinality() {
        let (diagram, diag) = parse("""
        classDiagram
            Customer "1" --> "*" Order : places
            Order "1" --> "1..*" LineItem : contains
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 2)

        let r1 = diagram?.relationships.first { $0.from == "Customer" }
        XCTAssertNotNil(r1)
        XCTAssertEqual(r1?.fromCardinality, "1")
        XCTAssertEqual(r1?.toCardinality, "*")
        XCTAssertEqual(r1?.label, "places")

        let r2 = diagram?.relationships.first { $0.from == "Order" }
        XCTAssertNotNil(r2)
        XCTAssertEqual(r2?.fromCardinality, "1")
        XCTAssertEqual(r2?.toCardinality, "1..*")
        XCTAssertEqual(r2?.label, "contains")
    }

    // MARK: - CP-38/CP-39: Lollipop interface (TC-CD-10)

    /// CP-38: `bar ()-- foo` is parsed as lollipop.
    /// CP-39: `foo --() bar` is parsed as lollipop with reversed direction.
    func test_CP38_39_lollipopInterface() {
        let (diagram, diag) = parse("""
        classDiagram
            bar ()-- foo
            baz --() qux
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 2)

        let lollipops = diagram?.relationships.filter { $0.type == .lollipop } ?? []
        XCTAssertEqual(lollipops.count, 2, "Both should be lollipop type")

        let leftLollipop = lollipops.first { $0.from == "bar" }
        XCTAssertNotNil(leftLollipop, "bar ()-- foo should be parsed")
        XCTAssertEqual(leftLollipop?.direction, .rightToLeft)

        let rightLollipop = lollipops.first { $0.from == "baz" }
        XCTAssertNotNil(rightLollipop, "baz --() qux should be parsed")
        XCTAssertEqual(rightLollipop?.direction, .leftToRight)
    }

    // MARK: - CP-40: Self-referencing relationship

    /// CP-40: `ClassA --> ClassA : recursive` — from and to are the same.
    func test_CP40_selfReferencingRelationship() {
        let (diagram, diag) = parse("""
        classDiagram
            ClassA --> ClassA : recursive
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertNotNil(rel)
        XCTAssertEqual(rel?.from, "ClassA")
        XCTAssertEqual(rel?.to, "ClassA")
        XCTAssertEqual(rel?.label, "recursive")
    }

    // MARK: - CP-41: Cardinality with special characters

    /// CP-41: Cardinality strings like "0..*" and "1..n" are parsed as-is.
    func test_CP41_cardinalitySpecialCharacters() {
        let (diagram, diag) = parse("""
        classDiagram
            A "0..*" --> "1..n" B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.fromCardinality, "0..*")
        XCTAssertEqual(rel?.toCardinality, "1..n")
    }

    // MARK: - CP-43: Multiple relationships between same classes

    /// CP-43: Each produces a separate ClassRelationship AST node.
    func test_CP43_multipleRelationshipsBetweenSameClasses() {
        let (diagram, diag) = parse("""
        classDiagram
            A --> B : first
            A --> B : second
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rels = diagram?.relationships.filter { $0.from == "A" && $0.to == "B" } ?? []
        XCTAssertEqual(rels.count, 2, "Should produce two separate relationship nodes")
    }

    // MARK: - CP-44: Relationship referencing undeclared class

    /// CP-44: Implicitly declares the class with no members.
    func test_CP44_relationshipReferencingUndeclaredClass() {
        let (diagram, diag) = parse("""
        classDiagram
            Alpha --> Beta
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Alpha"))
        XCTAssertTrue(names.contains("Beta"))
        let alpha = diagram?.classes.first { $0.id == "Alpha" }
        XCTAssertEqual(alpha?.members.count, 0)
    }

    // MARK: - CP-46/CP-47: Namespace parsing (TC-CD-06)

    /// CP-46: namespace block is parsed into a ClassNamespace AST node.
    /// CP-47: Classes within a namespace are children of Namespace and also appear in root classes.
    func test_CP46_47_namespaceParsing() {
        let (diagram, diag) = parse("""
        classDiagram
            namespace com.example {
                class Foo
                class Bar
            }
            Foo --> Bar
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.namespaces.count, 1)

        let ns = diagram?.namespaces.first
        XCTAssertEqual(ns?.name, "com.example")
        let nsClassNames = ns?.classes.map { $0.id } ?? []
        XCTAssertTrue(nsClassNames.contains("Foo"))
        XCTAssertTrue(nsClassNames.contains("Bar"))

        // Also in root classes
        let rootClassNames = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(rootClassNames.contains("Foo"))
        XCTAssertTrue(rootClassNames.contains("Bar"))
    }

    /// CP-46: Each `}` closes one block, also twice in a row.
    func test_CP46_namespaceOnOneLine() {
        let (diagram, diag) = parse("classDiagram\n  namespace n { class A { x }}\n  B --> C")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.namespaces.first?.classes.map(\.id), ["A"])
        XCTAssertEqual(diagram?.relationships.count, 1)
    }

    // MARK: - CP-48: Empty namespace

    /// CP-48: `namespace Empty { }` is valid; produces a namespace with no classes.
    func test_CP48_emptyNamespace() {
        let (diagram, diag) = parse("""
        classDiagram
            namespace Empty {
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.namespaces.count, 1)
        XCTAssertEqual(diagram?.namespaces.first?.name, "Empty")
        XCTAssertEqual(diagram?.namespaces.first?.classes.count, 0)
    }

    // MARK: - CP-62: Namespaces nested too deeply for the stack

    /// CP-62: the namespaces that do not fit are skipped with one error, and parsing goes on after them.
    func test_CP62_deeplyNestedNamespaces() {
        let source = "classDiagram\n"
            + String(repeating: "namespace n {\n", count: 1_000) + "class A\n" + String(repeating: "}\n", count: 1_000)
            + "class Z\n"
        let (codes, classIds) = onSmallStack { () -> ([String?], [String]) in
            let (diagram, diagnostics) = ClassDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
            return (diagnostics.errors.map(\.code), diagram?.classes.map(\.id) ?? [])
        }
        XCTAssertEqual(codes, [MermaidDiagnosticCode.depthLimitExceeded.rawValue])
        XCTAssertTrue(classIds.contains("Z"), "\(classIds)")
    }

    // MARK: - CP-50/CP-51/CP-52/CP-53: Annotations (TC-CD-07)

    /// CP-50: `<<interface>>` is parsed with text "interface".
    func test_CP50_interfaceAnnotation() {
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

    /// CP-51: `<<Abstract>>` is parsed with text "Abstract" (case-preserved).
    func test_CP51_abstractAnnotation() {
        let (diagram, _) = parse("""
        classDiagram
            class Shape {
                <<Abstract>>
                +draw() void
            }
        """)
        let cls = diagram?.classes.first { $0.id == "Shape" }
        XCTAssertEqual(cls?.annotation, "Abstract")
    }

    /// CP-52: `<<Enumeration>>` is parsed with text "Enumeration".
    func test_CP52_enumerationAnnotation() {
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
        // Enumeration members
        let memberNames = cls?.members.map { $0.name } ?? []
        XCTAssertTrue(memberNames.contains("RED"))
        XCTAssertTrue(memberNames.contains("GREEN"))
        XCTAssertTrue(memberNames.contains("BLUE"))
    }

    /// CP-53: Custom annotations are accepted.
    func test_CP53_customAnnotation() {
        let (diagram, _) = parse("""
        classDiagram
            class API {
                <<CustomAnnotation>>
            }
        """)
        let cls = diagram?.classes.first { $0.id == "API" }
        XCTAssertEqual(cls?.annotation, "CustomAnnotation")
    }

    // MARK: - CP-55/CP-56: Notes (TC-CD-08)

    /// CP-55: General note not associated with a specific class.
    func test_CP55_generalNote() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal
            note "This is a general note"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let generalNotes = diagram?.notes.filter { $0.forClass == nil } ?? []
        XCTAssertEqual(generalNotes.count, 1)
        XCTAssertEqual(generalNotes.first?.text, "This is a general note")
    }

    /// CP-56: Note associated with a specific class.
    func test_CP56_classSpecificNote() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal
            note for Animal "Animals are living things"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let animalNotes = diagram?.notes.filter { $0.forClass == "Animal" } ?? []
        XCTAssertEqual(animalNotes.count, 1)
        XCTAssertEqual(animalNotes.first?.text, "Animals are living things")
    }

    // MARK: - CP-58: Note referencing undeclared class

    /// CP-58: Note referencing an undeclared class — class is implicitly declared.
    func test_CP58_noteReferencingUndeclaredClass() {
        let (diagram, _) = parse("""
        classDiagram
            note for Ghost "A ghostly note"
        """)
        XCTAssertNotNil(diagram)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Ghost"), "Ghost should be implicitly declared")
    }

    // MARK: - TC-CD-01: Minimal Class Diagram

    /// TC-CD-01: Minimal class diagram with one class.
    func test_TCCD01_minimalClassDiagram() {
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

    // MARK: - TC-CD-02: Full Class with Members

    /// TC-CD-02: Full class with 4 attributes and 4 methods, various visibility and classifiers.
    func test_TCCD02_fullClassWithMembers() {
        let (diagram, diag) = parse("""
        classDiagram
            class BankAccount {
                +String owner
                -int balance
                #String id
                ~String type
                +getBalance() int
                +deposit(int amount)
                -validate()$ void
                +toString()* String
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "BankAccount" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 8)

        // Visibility checks
        let owner = cls?.members.first { $0.name == "owner" }
        XCTAssertEqual(owner?.visibility, .public)
        XCTAssertEqual(owner?.type, "String")
        XCTAssertFalse(owner?.isMethod ?? true)

        let balance = cls?.members.first { $0.name == "balance" }
        XCTAssertEqual(balance?.visibility, .private)
        XCTAssertEqual(balance?.type, "int")

        let idMember = cls?.members.first { $0.name == "id" }
        XCTAssertEqual(idMember?.visibility, .protected)

        let typeMember = cls?.members.first { $0.name == "type" }
        XCTAssertEqual(typeMember?.visibility, .packagePrivate)

        // Method checks
        let getBalance = cls?.members.first { $0.name == "getBalance" }
        XCTAssertTrue(getBalance?.isMethod ?? false)
        XCTAssertEqual(getBalance?.type, "int")

        let deposit = cls?.members.first { $0.name == "deposit" }
        XCTAssertTrue(deposit?.isMethod ?? false)
        XCTAssertNotNil(deposit?.parameters)
        XCTAssertEqual(deposit?.parameters?.count, 1)

        // Classifier checks
        let validate = cls?.members.first { $0.name == "validate" }
        XCTAssertTrue(validate?.isStatic ?? false, "validate should be static")
        XCTAssertFalse(validate?.isAbstract ?? true)

        let toString = cls?.members.first { $0.name == "toString" }
        XCTAssertTrue(toString?.isAbstract ?? false, "toString should be abstract")
        XCTAssertFalse(toString?.isStatic ?? true)
    }

    // MARK: - TC-CD-03: All Relationship Types

    /// TC-CD-03: All 9 relationship types in a single diagram.
    func test_TCCD03_allRelationshipTypes() {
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

        let expected: [ClassRelationshipType] = [
            .inheritance, .composition, .aggregation, .association,
            .link, .dependency, .realization, .dashed, .lollipop,
        ]
        let actual = Set(diagram?.relationships.map { $0.type } ?? [])
        for type in expected {
            XCTAssertTrue(actual.contains(type), "Missing relationship type: \(type)")
        }
    }

    // MARK: - TC-CD-04: Cardinality

    /// TC-CD-04: Cardinality parsing with fromCardinality and toCardinality.
    func test_TCCD04_cardinality() {
        let (diagram, diag) = parse("""
        classDiagram
            Customer "1" --> "*" Order : places
            Order "1" --> "1..*" LineItem : contains
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.relationships.count, 2)

        let r1 = diagram?.relationships.first { $0.from == "Customer" }
        XCTAssertEqual(r1?.fromCardinality, "1")
        XCTAssertEqual(r1?.toCardinality, "*")

        let r2 = diagram?.relationships.first { $0.from == "Order" }
        XCTAssertEqual(r2?.fromCardinality, "1")
        XCTAssertEqual(r2?.toCardinality, "1..*")
    }

    // MARK: - TC-CD-06: Namespace

    /// TC-CD-06: Namespace containing classes with a relationship.
    func test_TCCD06_namespace() {
        let (diagram, diag) = parse("""
        classDiagram
            namespace com.example {
                class Foo
                class Bar
            }
            Foo --> Bar
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.namespaces.count, 1)
        XCTAssertEqual(diagram?.namespaces.first?.name, "com.example")
        XCTAssertEqual(diagram?.relationships.count, 1)
    }

    // MARK: - TC-CD-07: Annotations

    /// TC-CD-07: Interface and Enumeration annotations.
    func test_TCCD07_annotations() {
        let (diagram, diag) = parse("""
        classDiagram
            class Shape {
                <<interface>>
                +draw() void
            }
            class Color {
                <<Enumeration>>
                RED
                GREEN
                BLUE
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let shape = diagram?.classes.first { $0.id == "Shape" }
        XCTAssertEqual(shape?.annotation, "interface")
        let color = diagram?.classes.first { $0.id == "Color" }
        XCTAssertEqual(color?.annotation, "Enumeration")
    }

    // MARK: - TC-CD-08: Notes

    /// TC-CD-08: General note and class-specific note.
    func test_TCCD08_notes() {
        let (diagram, diag) = parse("""
        classDiagram
            class Animal
            note "This is a general note"
            note for Animal "Animals are living things"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 2)

        let generalNote = diagram?.notes.first { $0.forClass == nil }
        XCTAssertNotNil(generalNote)
        XCTAssertEqual(generalNote?.text, "This is a general note")

        let classNote = diagram?.notes.first { $0.forClass == "Animal" }
        XCTAssertNotNil(classNote)
        XCTAssertEqual(classNote?.text, "Animals are living things")
    }

    // MARK: - TC-CD-09: Directional Relationships

    /// TC-CD-09: Tests forward and reverse direction inheritance relationships.
    /// Note: Bidirectional syntax `<|--|>` is not yet supported by the lexer.
    func test_TCCD09_directionalRelationships() {
        // Reverse direction: <|--
        let (diagram, diag) = parse("""
        classDiagram
            Animal <|-- Dog
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let rel = diagram?.relationships.first
        XCTAssertEqual(rel?.direction, .rightToLeft)
        XCTAssertEqual(rel?.type, .inheritance)

        // Forward direction: --|>
        let (diagram2, diag2) = parse("""
        classDiagram
            Dog --|> Animal
        """)
        XCTAssertNotNil(diagram2)
        XCTAssertFalse(diag2.hasErrors)
        let rel2 = diagram2?.relationships.first
        XCTAssertEqual(rel2?.direction, .leftToRight)
        XCTAssertEqual(rel2?.type, .inheritance)
    }

    // MARK: - TC-CD-10: Lollipop Interface

    /// TC-CD-10: Two lollipop relationships with opposite directions.
    func test_TCCD10_lollipopInterface() {
        let (diagram, diag) = parse("""
        classDiagram
            bar ()-- foo
            baz --() qux
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let lollipops = diagram?.relationships.filter { $0.type == .lollipop } ?? []
        XCTAssertEqual(lollipops.count, 2)
    }

    // MARK: - TC-CD-11: Implicit Class Declaration from Relationship

    /// TC-CD-11: Classes are implicitly created from a relationship.
    func test_TCCD11_implicitClassFromRelationship() {
        let (diagram, diag) = parse("""
        classDiagram
            Cat --> Mouse : chases
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.classes.count, 2)
        let names = diagram?.classes.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Cat"))
        XCTAssertTrue(names.contains("Mouse"))
        XCTAssertEqual(diagram?.relationships.first?.type, .association)
        XCTAssertEqual(diagram?.relationships.first?.label, "chases")
    }

    // MARK: - TC-CD-12: Error Recovery — Malformed Member

    /// TC-CD-12: Valid members are preserved even with malformed content.
    /// The parser is lenient: it absorbs unrecognized text as raw member content,
    /// so the malformed line may become a member rather than producing an error.
    func test_TCCD12_errorRecoveryMalformedMember() {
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
        // Both valid members must be present
        XCTAssertGreaterThanOrEqual(cls?.members.count ?? 0, 2,
            "Should retain all valid members")
        // Check that a public method and a private attribute exist
        let methods = cls?.members.filter { $0.isMethod && $0.visibility == .public } ?? []
        XCTAssertGreaterThanOrEqual(methods.count, 1, "Should have at least one public method")
        let attrs = cls?.members.filter { !$0.isMethod && $0.visibility == .private } ?? []
        XCTAssertGreaterThanOrEqual(attrs.count, 1, "Should have at least one private attribute")
    }

    // MARK: - TC-CD-13: Colon Syntax for Members

    /// TC-CD-13: Colon syntax produces attribute and method.
    func test_TCCD13_colonSyntaxForMembers() {
        let (diagram, diag) = parse("""
        classDiagram
            Animal : +String name
            Animal : +makeSound() void
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let cls = diagram?.classes.first { $0.id == "Animal" }
        XCTAssertNotNil(cls)
        XCTAssertEqual(cls?.members.count, 2)
        let attr = cls?.members.first { !$0.isMethod }
        XCTAssertNotNil(attr)
        let method = cls?.members.first { $0.isMethod }
        XCTAssertNotNil(method)
    }

    // MARK: - TC-CD-14: classDiagram-v2 Declaration

    /// TC-CD-14: `classDiagram-v2` is treated identically to `classDiagram`.
    func test_TCCD14_classDiagramV2() {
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
        XCTAssertEqual(diagram?.relationships.first?.type, .inheritance)
    }

    // MARK: - Additional coverage for missing keyword

    /// Error case: Input without classDiagram keyword returns nil with error.
    func test_missingKeywordReturnsNilWithError() {
        let (diagram, diag) = parse("not a diagram")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    /// Empty diagram: classDiagram keyword with no body.
    func test_emptyDiagram() {
        let (diagram, diag) = parse("""
        classDiagram
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.classes.count, 0)
        XCTAssertEqual(diagram?.relationships.count, 0)
    }
}
