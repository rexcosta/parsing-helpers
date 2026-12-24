import MermaidCore
import ParserCore
import XCTest

/// Each class is listed once, in the order of the text, with everything that the text says about it.
final class ClassListTests: XCTestCase {

    // MARK: - CP-65 One entry for each class

    func test_CP65_orderOfTheText() {
        let names = (0..<40).map { "C\($0 * 17 % 40)" }
        let statements = stride(from: 0, to: 40, by: 2).map { "\(names[$0]) --> \(names[$0 + 1])" }.joined(separator: "\n")
        XCTAssertEqual(classes(statements), names)
        XCTAssertEqual(namespaces("namespace N {\n\(statements)\n}"), ["N [\(names.joined(separator: "; "))]"])
    }

    func test_CP65_usedFirstAndDescribedLater() {
        XCTAssertEqual(classes("A --> B\nclass B {\n+x\n}\nB : +y\nclass B[\"text\"]\nclass A~T~"), ["A<T>", "B \"text\" {+x; +y}"])
        XCTAssertEqual(parseClassDiagram("A --> B\nclass B\nB : +y").diagram?.classes.map(\.range.start.line), [1, 2])
    }

    // MARK: - CP-46, CP-47, CP-62 Namespaces

    func test_CP47_classesOfANamespace() {
        let statements = "A --> B\nnamespace N {\nclass B\nclass C\nC --> D\n}\nC : +x\nnamespace N {\nclass E\n}"
        XCTAssertEqual(namespaces(statements), ["N [B; C {+x}; D; E]"])
        XCTAssertEqual(classes(statements), ["A", "B", "C {+x}", "D", "E"])
    }

    func test_CP62_namespaceInANamespace() {
        XCTAssertEqual(namespaces("namespace N {\nclass A\nnamespace M {\nclass B\n}\nclass C\n}"), ["M [B]", "N [A; B; C]"])
    }

    func test_CP46_namespaceOnOneLine() {
        for body in ["class A", "class A { x }", "class A:::red", "A --> A", "A : +x\n", "direction LR"] {
            let (diagram, diagnostics) = parseClassDiagram("namespace N { \(body) }\nclass B")
            XCTAssertEqual(diagram?.namespaces.map { $0.classes.map(\.id) }, [body == "direction LR" ? [] : ["A"]], body)
            XCTAssertEqual(diagram?.classes.last?.id, "B", body)
            XCTAssertTrue(diagnostics.isEmpty, body)
        }
    }

    // MARK: - CP-64 Names

    func test_CP64_namesWithDigitsAndSigns() {
        for name in ["1", "a.b", "a-b", "1a", "2.5", "a.b.c", "end", "note", "click", "class", "ä1", "_a"] {
            XCTAssertEqual(classes("class \(name) {\n+x\n}"), ["\(name) {+x}"], name)
            XCTAssertEqual(relations("Z --> \(name)"), ["Z --> \(name)"], name)
            if name != "class" { XCTAssertEqual(classes("<<interface>> \(name)"), ["\(name) <<interface>>"], name) }
            XCTAssertEqual(parseClassDiagram("note for \(name) \"text\"").diagram?.notes.map(\.forClass), [name], name)
        }
        for name in ["1", "a.b", "a-b", "1a", "ä1"] {
            XCTAssertEqual(relations("\(name) --> Z\n\(name)--Z"), ["\(name) --> Z", "\(name) -- Z"], name)
            XCTAssertEqual(classes("\(name) : +x"), ["\(name) {+x}"], name)
        }
    }

    func test_CP64_namesInBackticks() {
        let statements = "class `A class!`\n`A class!` --> `B`\n`A class!` : +x\nclass `C~x`~T~[\"text\"]\nnote for `D : e` \"text\""
        XCTAssertEqual(classes(statements), ["A class! {+x}", "B", "C~x<T> \"text\"", "D : e"])
        XCTAssertEqual(relations(statements), ["A class! --> B"])
        XCTAssertTrue(parseClassDiagram(statements).diagnostics.isEmpty)
    }

    // MARK: - CP-18, CP-21, CP-24, CP-25 Members

    /// `#d` looks like a colour.
    func test_CP18_protectedMembers() {
        XCTAssertEqual(
            classes("class A {\n#deposit(int a)\n#balance\n#1st\n#id\n#fff\n}\nA : #count"),
            ["A {#deposit(int a); #balance; #1st; #id; #fff; #count}"]
        )
        XCTAssertEqual(parseClassDiagram("A : #count").diagram?.classes.first?.members.first?.visibility, .protected)
    }

    func test_CP24_CP25_genericTypesInGenericTypes() {
        for (text, expected) in [
            ("List~List~int~~ x", "List<List<int>> x"), ("x() List~List~List~int~~~", "x() List<List<List<int>>>"),
            ("x(Map~K, List~V~~ a, List~int~ b) Set~K~", "x(Map<K, List<V>> a, List<int> b) Set<K>"),
            ("a~b", "a~b"), ("List~int~~ x", "List<int>~ x"), ("A~B~C", "A<B>C"), ("Map~K,V~ x", "Map<K,V> x"),
        ] {
            XCTAssertEqual(classes("class A {\n+\(text)\n}"), ["A {+\(expected)}"], text)
        }
        XCTAssertEqual(classes("class A~List~int~~\nclass B~Map~K, V~~ {\nx\n}\nclass C~T~:::red"), ["A<List<int>>", "B<Map<K, V>> {x}", "C<T> :red"])
    }

    /// The blank inside of a generic type does not end the type.
    func test_CP25_typeAndName() {
        let members = parseClassDiagram("class A {\n+Map~K, V~ x\n+y(Map~K, V~ a, int b)\n+Map~K, V~\n}").diagram?.classes.first?.members
        XCTAssertEqual(members?.map(\.type), ["Map<K, V>", nil, nil])
        XCTAssertEqual(members?.map(\.name), ["x", "y", "Map<K, V>"])
        XCTAssertEqual(members?[1].parameters?.map(\.type), ["Map<K, V>", "int"])
        XCTAssertEqual(members?[1].parameters?.map(\.name), ["a", "b"])
    }

    func test_CP22_CP23_classifiers() {
        XCTAssertEqual(
            classes("class A {\n+x$\n+y *\n$z\n+a()$ int\n+b() int*\n+c()$*\n+d(int* e)\n+int* f\n}"),
            ["A {+x$; +y*; z$; +a() int$; +b() int*; +c()$*; +d(int* e); +int* f}"]
        )
    }

    func test_EH37_bodyWithoutAnEnd() {
        let (diagram, diagnostics) = parseClassDiagram("class A\nclass B {\n+x")
        XCTAssertEqual(diagram?.classes.last?.members.map(\.name), ["x"])
        XCTAssertEqual(diagnostics.map(\.code), [MermaidDiagnosticCode.unclosedBlock.rawValue])
        XCTAssertEqual(diagnostics.map(\.message), ["Unclosed body of class 'B' started at line 3; insert '}' to close it"])
    }

    /// The `;` of an entity code ends nothing. The `#` of `#x` is a sign, and starts no code.
    func test_GP40_entityCodes() {
        let statements = "A --> B : a #lt; b; C : +less#lt;int#gt;() bool; D : #x; note for A \"x #amp; y\""
        XCTAssertEqual(relations(statements), ["A --> B : a #lt; b"])
        XCTAssertEqual(classes(statements), ["A", "B", "C {+less#lt;int#gt;() bool}", "D {#x}"])
        XCTAssertEqual(parseClassDiagram(statements).diagram?.notes.map(\.text), ["x #amp; y"])
        XCTAssertTrue(parseClassDiagram(statements).diagnostics.isEmpty)
    }

    /// CP-03: A range has no blanks at its end.
    func test_CP03_ranges() {
        func columns(_ range: SourceRange) -> [Int] { [range.start.column, range.end.column] }
        let diagram = parseClassDiagram("  A  -->  B~T~  : x  ; C : +int x  ; note for A \"n\"  \n  class D {\n  +int y  \n }  \n  classDef red fill:red  ").diagram
        XCTAssertEqual(diagram?.relationships.map(\.range).map(columns), [[2, 19]])
        XCTAssertEqual(diagram?.classes.map(\.range).map(columns), [[2, 3], [10, 14], [23, 24], [2, 2]])
        XCTAssertEqual(diagram?.classes.flatMap(\.members).map(\.range).map(columns), [[27, 33], [2, 8]])
        XCTAssertEqual(diagram?.notes.map(\.range).map(columns), [[37, 51]])
        XCTAssertEqual(diagram?.styleDefinitions.map(\.range).map(columns), [[2, 23]])
        // The `;` of an entity code belongs to the label
        XCTAssertEqual(parseClassDiagram("A --> B : x #lt;  ").diagram?.relationships.map(\.range).map(columns), [[0, 16]])
    }

    func test_GP33_click() {
        for (text, action) in [("href \"u\"", ClickActionType.url("u")), ("\"u\"", .url("u")), ("go", .callback("go")), ("call go()", .callback("go"))] {
            let (diagram, diagnostics) = parseClassDiagram("click A \(text) \"a tip\"")
            XCTAssertEqual(diagram?.clickActions.map(\.action), [action], text)
            XCTAssertEqual(diagram?.clickActions.map(\.tooltip), ["a tip"], text)
            XCTAssertTrue(diagnostics.isEmpty, text)
        }
    }

    func test_EH11_leftoversOfStylesAndClicks() {
        for (line, text) in [
            ("classDef", "classDef"), ("classDef red", "classDef red"), ("style", "style"), ("style A", "style A"),
            ("click", "click"), ("click A", "click A"), ("click A \"u\" \"a tip\" _blank", "_blank"),
        ] {
            XCTAssertEqual(classes("\(line)\nX"), [], line)
            XCTAssertEqual(parseClassDiagram(line).diagnostics.map(\.message), ["Unrecognized text '\(text)' is left out of the diagram"], line)
        }
    }

    func test_CP30_signsWithoutAName() {
        for (statements, sign) in [("class A {\n+\n}", "+"), ("class A {\n*\n}", "*"), ("A : - $", "- $")] {
            XCTAssertEqual(classes(statements), ["A"], sign)
            XCTAssertEqual(parseClassDiagram(statements).diagnostics.map(\.message), ["Unrecognized text '\(sign)' is left out of the diagram"])
        }
        XCTAssertEqual(classes("A :"), ["A"])
    }

    func test_CP21_returnTypeAfterAColon() {
        XCTAssertEqual(classes("class A {\n+x(int a): String\n+y() : int\n+z() int\n}"), ["A {+x(int a) String; +y() int; +z() int}"])
    }

    // MARK: - CP-50, CP-54 Annotations

    func test_CP54_annotations() {
        for statements in [
            "class A\n<<interface>> A", "<<interface>> A", "<<interface>>\nclass A", "A : <<interface>>", "class A {\n<<interface>>\n}",
            "<<interface>>\n\n%% text\nclass A {\n}", "<< interface >>\nclass A",
        ] {
            let (diagram, diagnostics) = parseClassDiagram(statements)
            XCTAssertEqual(classes(statements), ["A <<interface>>"], statements)
            XCTAssertEqual(diagram?.annotations.map { [$0.className, $0.annotation] }, [["A", "interface"]], statements)
            XCTAssertEqual(diagram?.annotations.first?.range.start.line, statements.hasPrefix("class A") ? 2 : 1, statements)
            XCTAssertTrue(diagnostics.isEmpty, statements)
        }
    }

    func test_CP54a_annotationWithoutAClass() {
        for statements in ["<<interface>>\nA --> B\nclass A", "A --> B\n<<interface>>", "<<interface>>\n<<interface>> B\nA --> B"] {
            let (diagram, diagnostics) = parseClassDiagram(statements)
            XCTAssertEqual(diagram?.classes.first { $0.id == "A" }?.annotation, nil, statements)
            XCTAssertEqual(diagram?.annotations.filter { $0.className != "B" }.count, 0, statements)
            XCTAssertEqual(diagnostics.map(\.severity), [.warning], statements)
        }
    }

    // MARK: - GP-08, GP-42 to GP-44, EH-11 Statements

    func test_GP08_semicolons() {
        let statements = "A --> B; B --> C : go; class D; D : +x; note for D \"a;b\"; D --> A\nclass E {\n+y;\n}"
        XCTAssertEqual(relations(statements), ["A --> B", "B --> C : go", "D --> A"])
        XCTAssertEqual(classes(statements), ["A", "B", "C", "D {+x}", "E {+y;}"])
        XCTAssertEqual(parseClassDiagram(statements).diagram?.notes.map(\.text), ["a;b"])
        XCTAssertTrue(parseClassDiagram(statements).diagnostics.isEmpty)
    }

    func test_GP42_GP44_titleAndDescription() {
        let (diagram, diagnostics) = parseClassDiagram("accTitle: My title\naccDescr {\nA --> B\nclass C\n}\nclass D")
        XCTAssertEqual(diagram?.accessibilityTitle, "My title")
        XCTAssertEqual(diagram?.accessibilityDescription, "A --> B\nclass C")
        XCTAssertEqual(diagram?.classes.map(\.id), ["D"])
        XCTAssertTrue(diagnostics.isEmpty)
    }

    func test_EH11_unrecognizedText() {
        for (line, text) in [
            ("cssClass \"A\" red", "cssClass \"A\" red"), ("link A \"https://x.org\"", "link A \"https://x.org\""), ("?? what", "?? what"),
            ("A is this", "A is this"), ("D", "D"), ("D:::red", "D:::red"), ("A --> B now", "now"), ("class A now", "now"), ("class A[x]", "[x]"),
            ("direction LR now", "now"), ("<<interface>> A now", "now"), ("note \"text\" now", "now"), ("note", "note"), ("note for D", "note for D"),
        ] {
            let (diagram, diagnostics) = parseClassDiagram("A --> B\n\(line)\nB --> C")
            XCTAssertEqual(diagram?.classes.map(\.id), ["A", "B", "C"], line)
            XCTAssertEqual(diagnostics.map(\.severity), [.warning], line)
            XCTAssertEqual(diagnostics.all.first?.message.contains("'\(text)'"), true, line)
        }
        XCTAssertEqual(parseClassDiagram("A --> B\n}\nB --> C").diagnostics.map(\.severity), [.error])
        XCTAssertEqual(classes("A --> B\n}\nB --> C"), ["A", "B", "C"])
    }
}
