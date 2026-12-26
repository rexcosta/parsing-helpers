import MermaidCore
import MermaidFlowchart
import ParserCore
import XCTest

/// The name and the shape of a node, and what stands between a node and its arrow.
final class FlowchartNodeTests: XCTestCase {

    // MARK: - Names

    /// A name reaches up to a blank, a bracket or an arrow.
    func test_FP71_namesWithDigitsAndSigns() {
        for name in ["1", "1a", "2.5", "a.b", "a.1", "src/main.c", "C++", "C#", "a#1", "50%", "a:b", "std::string", "R&D", "it's", "x=1", "a.end", "1-a", "ä1", "default", "graph", "timeline"] {
            XCTAssertEqual(arrows("\(name) --> Z"), ["\(name) none solid arrow Z"], name)
            XCTAssertEqual(arrows("Z-->\(name)"), ["Z none solid arrow \(name)"], name)
            XCTAssertEqual(nodes("\(name)[Text]"), ["\(name) rectangle: Text"], name)
            XCTAssertTrue(parseFlowchart("\(name) --> Z").diagnostics.isEmpty, name)
        }
    }

    func test_FP71_namesInOtherStatements() {
        let diagram = parseFlowchart("""
        1 --> a.b
        class 1,a.b 1st
        classDef 1st fill:#fff
        classDef default fill:#000
        click 1 "https://example.com"
        """).diagram
        XCTAssertEqual(diagram?.classApplications.first?.nodeIds, ["1", "a.b"])
        XCTAssertEqual(diagram?.classApplications.first?.className, "1st")
        XCTAssertEqual(diagram?.styleDefinitions.map(\.name), ["1st", "default"])
        XCTAssertEqual(diagram?.clickActions.first?.nodeId, "1")
    }

    /// Nodes stand in the order of their first use, also if their text comes later.
    func test_FP10_orderOfFirstUse() {
        XCTAssertEqual(nodes("A --> B\nB --> C\nA[Start]\nB{Ready?}"), ["A rectangle: Start", "B rhombus: Ready?", "C"])
    }

    // MARK: - Shapes

    func test_FP04_trapezoids() {
        XCTAssertEqual(nodes("A[/a\\] --> B[\\b/]"), ["A trapezoid: a", "B trapezoidAlt: b"])
        XCTAssertEqual(nodes("A[/a/] --> B[\\b\\]"), ["A parallelogram: a", "B parallelogramAlt: b"])
        XCTAssertEqual(arrows("A[/a\\] --> B[\\b/]"), ["A none solid arrow B"])
    }

    /// The lexer reads `)]` or `/]` as one token, also where only the `]` closes the label.
    func test_FP72_bracketsAtTheEndOfALabel() {
        let shapes = [
            "[src/]": "rectangle: src/", "[a\\]": "rectangle: a\\", "[f (x)]": "rectangle: f (x)", "[a[0]]": "rectangle: a[0]",
            ">src/]": "asymmetric: src/", "(f(x))": "roundedRect: f(x)", "(a [b])": "roundedRect: a [b]",
            "{a {b}}": "rhombus: a {b}", "((a (b)))": "circle: a (b)", "([a [b]])": "stadium: a [b]", "[(a (b))]": "cylinder: a (b)",
            "[/a/b/]": "parallelogram: a/b", "(-a.-)": "ellipse: a.", "(-a--)": "ellipse: a-", "[]": "rectangle: ",
        ]
        for (text, shape) in shapes {
            XCTAssertEqual(nodes("A\(text) --> B"), ["A \(shape)", "B"], text)
            XCTAssertEqual(arrows("A\(text) --> B").count, 1, text)
        }
    }

    /// FP-22: Pairs of brackets inside of a label belong to it.
    func test_FP22_pairsOfBracketsInALabel() {
        let shapes = [
            "[text [with] brackets]": "rectangle: text [with] brackets", "(call (x) now)": "roundedRect: call (x) now",
            "{is {x} ok}": "rhombus: is {x} ok", "[[a[0] b]]": "subroutine: a[0] b", "((a (b) c))": "circle: a (b) c",
            "[/a [b] c\\]": "trapezoid: a [b] c", "[\"a [b\"]": "rectangle: \"a [b\"", "[a [b] [c] \"]\" d]": "rectangle: a [b] [c] \"]\" d",
        ]
        for (text, shape) in shapes {
            XCTAssertEqual(nodes("A\(text) --> B"), ["A \(shape)", "B"], text)
            XCTAssertEqual(arrows("A\(text) --> B").count, 1, text)
        }
    }

    /// A bracket without its partner does not hide the rest of the line.
    func test_FP22_singleBracketInALabel() {
        XCTAssertEqual(nodes("A[a [b] --> B[c]"), ["A rectangle: a [b", "B rectangle: c"])
        XCTAssertEqual(nodes("A(a (b) & B(c); C"), ["A roundedRect: a (b", "B roundedRect: c", "C"])
        XCTAssertEqual(nodes("A(a (b); B(c)"), ["A roundedRect: a (b", "B roundedRect: c"])
        XCTAssertEqual(nodes("A(a (b)"), ["A roundedRect: a (b"])
        XCTAssertEqual(nodes("A(a ( b (c) d) --> B"), ["A roundedRect: a ( b (c) d", "B"])
        XCTAssertEqual(parseFlowchart("A(a (b):::red --> B").diagram?.nodes.map(\.styleClasses), [["red"], []])
        // The label of the next node does not close this one
        for separator in ["-->", "&", ";"] {
            XCTAssertEqual(nodes("A(sad :() \(separator) B[happy :)]"), ["A roundedRect: sad :(", "B rectangle: happy :)"], separator)
        }
        XCTAssertEqual(nodes("A[(a)]b] --> B"), ["A cylinder: a"])
        XCTAssertEqual(nodes("A(\"`a (`\") b)"), ["A roundedRect: \"`a (`\""])
    }

    func test_FP22_quotesInALabel() {
        for label in ["say \"yes\"", "\"no\" way", "\"`\"One\" two`\"", "\"a\"\t"] {
            XCTAssertEqual(nodes("A[\(label)] --> B"), ["A rectangle: \(label)", "B"], label)
        }
    }

    /// A `"` for inches, or one too many, takes no other line with it.
    func test_FP72_quoteWithoutAPartner() {
        for label in ["5\"", "5'6\" tall", "\"5\"\"", "a \"b\" 5\""] {
            let (diagram, diagnostics) = parseFlowchart("A[\(label)] --> B\nB -- 7\" --> C\nZ[6\"]\nD[\"/api\"]")
            XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C", "Z", "D"], label)
            XCTAssertEqual(diagram?.nodes.map(\.label), [label, nil, nil, "6\"", "\"/api\""], label)
            XCTAssertEqual(diagram?.edges.map(\.label), [nil, "7\""], label)
            XCTAssertTrue(diagnostics.isEmpty, label)
        }
        XCTAssertEqual(parseFlowchart("A\"b\" --> C").diagnostics.map(\.message), ["Unrecognized text '\"b\" --> C' is left out of the diagram"])
    }

    func test_FP72_labelOverSeveralLines() {
        let (diagram, diagnostics) = parseFlowchart("A[\"`One\n  **two**`\"] --> B(\"one\n  two\")\nB --> C")
        XCTAssertEqual(diagram?.nodes.map(\.label), ["\"`One\n  **two**`\"", "\"one\n  two\"", nil])
        XCTAssertEqual(diagram?.edges.map(\.range.start.line), [1, 4])
        XCTAssertTrue(diagnostics.isEmpty)
        for lineBreak in ["\r", "\r\n", "\n"] {
            XCTAssertEqual(parseFlowchart("A[\"one\(lineBreak)two\"\t]\nB").diagram?.nodes.map(\.range.start.line), [1, 3], lineBreak.debugDescription)
        }
    }

    func test_FP72_labelThatNeverEnds() {
        for label in ["[a", "[\"a]", "((a)"] {
            let (diagram, diagnostics) = parseFlowchart("A\(label) --> B\nC --> D")
            XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "C", "D"], label)
            XCTAssertEqual(diagnostics.errors.map(\.message), ["The label of 'A' is not closed; expected '\(label.first == "[" ? "]" : "))")'"], label)
            XCTAssertEqual(diagnostics.errors.first?.range.start.line, 1, label)
        }
        let (diagram, diagnostics) = parseFlowchart("A[\"a]\nB --> C\nD[\"/api\"]")
        XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C", "D"])
        XCTAssertEqual(diagnostics.count, 1)
    }

    // MARK: - Classes and edge ids

    func test_FP60_classBehindANode() {
        let diagram = parseFlowchart("A:::red --> B[Text]:::blue & C:::a-1:::b\nA:::red\nA[Start]\nA:::green").diagram
        XCTAssertEqual(diagram?.edges.count, 2)
        XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C"])
        XCTAssertEqual(diagram?.nodes.map(\.styleClasses), [["red", "green"], ["blue"], ["a-1", "b"]])
        XCTAssertEqual(diagram?.nodes.first?.label, "Start")
    }

    func test_FP34_idOfAnEdge() {
        let edges = parseFlowchart("A e1@--> B e2@-- yes ==x --> C\nA --> C").diagram?.edges
        XCTAssertEqual(edges?.map(\.edgeId), ["e1", "e2", nil])
        XCTAssertEqual(edges?.map(\.to), ["B", "C", "C"])
        XCTAssertEqual(edges?.map(\.label), [nil, "yes ==x", nil])
        XCTAssertEqual(nodes("A e1@--> B"), ["A", "B"])
        XCTAssertEqual(parseFlowchart("A e1@B").diagnostics.map(\.message), ["Unrecognized text 'e1@B' is left out of the diagram"])
    }

    /// An id belongs to one edge, also between groups of nodes.
    func test_FP34_idBetweenGroups() {
        let edges = parseFlowchart("A & B e1@--> C & D").diagram?.edges ?? []
        XCTAssertEqual(edges.count, 4)
        XCTAssertEqual(edges.filter { $0.edgeId != nil }.map { [$0.from, $0.to] }, [["B", "C"]])
    }

    // MARK: - What is not understood

    func test_EH11_restOfAStatementIsReported() {
        for (statement, rest) in [("A --> B C --> D", "C --> D"), ("A B", "B"), ("!!! what", "!!! what"), ("A[a] b] --> C", "b] --> C")] {
            let (diagram, diagnostics) = parseFlowchart("\(statement); X --> Y")
            XCTAssertEqual(diagram?.edges.last?.from, "X", statement)
            XCTAssertEqual(diagnostics.all.map(\.message), ["Unrecognized text '\(rest)' is left out of the diagram"], statement)
            XCTAssertFalse(diagnostics.hasErrors, statement)
        }
    }

    func test_EH11_everyLeftoverIsReported() {
        for (statement, rest) in [("A@{ shape: docs } B", "B"), ("A@B", "@B"), ("A:::", ":::"), ("A::: --> B", "::: --> B"),
            ("A x~~~ B", "x~~~ B"), ("direction", "direction"), ("direction LR A --> B", "A --> B"), ("end", "end"), ("end --> B", "end --> B"), ("subgraph s [T] more\nA\nend", "more")] {
            let diagnostics = parseFlowchart("\(statement)\nX --> Y").diagnostics
            XCTAssertEqual(diagnostics.all.last?.message, "Unrecognized text '\(rest)' is left out of the diagram", statement)
            XCTAssertFalse(diagnostics.hasErrors, statement)
        }
    }

    func test_EH11_textBehindTheDirectionIsReported() {
        for header in ["flowchart LR A --> B", "graph sideways"] {
            let (diagram, diagnostics) = FlowchartParser().parse(tokens: MermaidLexer().tokenize("\(header)\nC --> D"), source: "")
            XCTAssertEqual(diagram?.edges.count, 1, header)
            XCTAssertEqual(diagnostics.count, 1, header)
            XCTAssertFalse(diagnostics.hasErrors, header)
        }
    }

    /// EH-15: one report is enough for one statement.
    func test_EH15_malformedEdgeIsReportedOnce() {
        for statement in ["A --> --> B", "A -->", "A --> [x]"] {
            let (diagram, diagnostics) = parseFlowchart("\(statement)\nC --> D")
            XCTAssertEqual(diagram?.edges.count, 1, statement)
            XCTAssertEqual(diagnostics.count, 1, statement)
            XCTAssertTrue(diagnostics.hasErrors, statement)
        }
    }
}
