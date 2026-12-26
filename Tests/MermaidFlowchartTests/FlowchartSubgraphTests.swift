import MermaidCore
import ParserCore
import XCTest

/// Subgraphs: their names and titles, their nodes, and the arrows that go to them.
final class FlowchartSubgraphTests: XCTestCase {

    // MARK: - Arrows to a subgraph

    /// FP-43: The end of the arrow is the subgraph, wherever the subgraph stands in the text.
    func test_FP43_arrowToASubgraphAddsNoNode() {
        let subgraph = "subgraph sub [Title]\nX --> Y\nend"
        for statements in ["A --> sub --> B\n\(subgraph)", "\(subgraph)\nA --> sub --> B"] {
            let diagram = parseFlowchart(statements).diagram
            XCTAssertEqual(diagram?.nodes.map(\.id).sorted(), ["A", "B", "X", "Y"], statements)
            XCTAssertEqual(arrows(statements), ["A none solid arrow sub", "sub none solid arrow B"], statements)
            XCTAssertEqual(diagram?.subgraphs.map(\.nodeIds), [["X", "Y"]], statements)
        }
    }

    func test_FP43_arrowBetweenSubgraphs() {
        let diagram = parseFlowchart("""
        subgraph outer
          subgraph inner
            A
          end
          B --> inner
          other --> inner
        end
        subgraph other
          C --> outer
        end
        """).diagram
        XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C"])
        XCTAssertEqual(diagram?.subgraphs.map(\.nodeIds), [["B"], ["C"]])
        XCTAssertEqual(diagram?.subgraphs.first?.edges.map(\.from), ["B", "other"])
        XCTAssertEqual(diagram?.subgraphs.first?.subgraphs.map(\.nodeIds), [["A"]])
    }

    /// FP-53: If a node and a subgraph have the same name, the subgraph counts.
    func test_FP53_nodeWithTheNameOfASubgraph() {
        XCTAssertEqual(nodes("A[Node] --> B\nsubgraph A\nX\nend"), ["B", "X"])
        XCTAssertEqual(arrows("A[Node] --> B\nsubgraph A\nX\nend"), ["A none solid arrow B"])
    }

    func test_FP60_classOfASubgraph() {
        let applications = parseFlowchart("A --> sub:::red\nsubgraph sub\nX:::blue\nend").diagram?.classApplications
        XCTAssertEqual(applications?.map(\.nodeIds), [["sub"]])
        XCTAssertEqual(applications?.map(\.className), ["red"])
    }

    // MARK: - Names and titles

    func test_FP45_FP46_namesAndTitles() {
        let headers: [(text: String, id: String, label: String?)] = [
            ("one", "one", nil), ("My own title", "My own title", nil), ("a-1", "a-1", nil), ("1.2 / x", "1.2 / x", nil),
            ("Backend (Go)", "Backend (Go)", nil), ("end", "end", nil), ("graph", "graph", nil),
            ("id [My title]", "id", "My title"), ("id[Title]", "id", "Title"), ("id [\"A [b]\"]", "id", "\"A [b]\""),
            ("id [a (b)]", "id", "a (b)"), ("1 [One]", "1", "One"), ("id [\"`**Bold**`\"]", "id", "\"`**Bold**`\""),
            ("\"In quotes\"", "In quotes", "In quotes"), ("\"`**Bold**`\"", "**Bold**", "\"`**Bold**`\""),
        ]
        for (text, id, label) in headers {
            let (diagram, diagnostics) = parseFlowchart("subgraph \(text)\nA --> B\nend\nC")
            XCTAssertEqual(diagram?.subgraphs.map(\.id), [id], text)
            XCTAssertEqual(diagram?.subgraphs.map(\.label), [label], text)
            XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C"], text)
            XCTAssertTrue(diagnostics.isEmpty, text)
        }
    }

    /// Only quotes around the whole name go away.
    func test_FP45_quotesInAName() {
        for name in ["say \"yes\"", "\"yes\" or no", "`yes` or \"no\""] {
            let subgraphs = parseFlowchart("subgraph \(name)\nA\nend").diagram?.subgraphs
            XCTAssertEqual(subgraphs?.map(\.id), [name])
            XCTAssertEqual(subgraphs?.map(\.label), [nil], name)
        }
    }

    func test_FP44_endOfTheHeader() {
        for text in ["subgraph one; A --> B; B --> C; end", "subgraph one %% text\nA --> B\nB --> C\nend"] {
            let (diagram, diagnostics) = parseFlowchart("\(text)\nD")
            XCTAssertEqual(diagram?.subgraphs.map(\.id), ["one"], text)
            XCTAssertEqual(diagram?.subgraphs.map(\.label), [nil], text)
            XCTAssertEqual(diagram?.subgraphs.map(\.nodeIds), [["A", "B", "C"]], text)
            XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B", "C", "D"], text)
            XCTAssertTrue(diagnostics.isEmpty, text)
        }
        XCTAssertEqual(parseFlowchart("subgraph one").diagram?.subgraphs.map(\.id), ["one"])
        XCTAssertEqual(parseFlowchart("subgraph one").diagnostics.map(\.code), [MermaidDiagnosticCode.unclosedBlock.rawValue])
    }

    /// Without a name there is nothing to show as a title.
    func test_subgraphWithoutAName() {
        let subgraphs = parseFlowchart("subgraph\nA\nend\nsubgraph\nB\nend").diagram?.subgraphs ?? []
        XCTAssertEqual(subgraphs.map(\.label), ["", ""])
        XCTAssertNotEqual(subgraphs.first?.id, subgraphs.last?.id)
    }

    /// FP-47: The direction can stand anywhere in the subgraph.
    func test_FP47_directionBehindOtherStatements() {
        let subgraph = parseFlowchart("subgraph one\nA --> B\ndirection BT\nsubgraph two\ndirection RL\nC\nend\nend").diagram?.subgraphs.first
        XCTAssertEqual(subgraph?.direction, .BT)
        XCTAssertEqual(subgraph?.subgraphs.first?.direction, .RL)
        XCTAssertEqual(subgraph?.nodeIds, ["A", "B"])
    }

    // MARK: - Title and description for screen readers

    func test_GP42_GP43_titleAndDescription() {
        let (diagram, diagnostics) = parseFlowchart("accTitle: My title; it's long\naccDescr : A --> B\nX --> Y")
        XCTAssertEqual(diagram?.accessibilityTitle, "My title; it's long")
        XCTAssertEqual(diagram?.accessibilityDescription, "A --> B")
        XCTAssertEqual(diagram?.nodes.map(\.id), ["X", "Y"])
        XCTAssertTrue(diagnostics.isEmpty)
    }

    /// GP-44: The lines between the braces are text. They add no nodes, and the statements after them are read.
    func test_GP44_descriptionOverSeveralLines() {
        for (block, text) in [
            ("accDescr {\n  one --> two\n\n  three \"3}\n}", "one --> two\nthree \"3"), ("accDescr { one }", "one"),
            ("accDescr {\n  {{a}}\n", "{{a"), ("accDescr {\n}", ""),
        ] {
            let diagram = parseFlowchart("A --> B\n\(block)\nB --> C").diagram
            XCTAssertEqual(diagram?.accessibilityDescription, text, block)
            XCTAssertEqual(diagram?.edges.count, 2, block)
        }
    }

    func test_descriptionThatNeverEnds() {
        let diagram = parseFlowchart("A --> B\naccDescr {\none\ntwo").diagram
        XCTAssertEqual(diagram?.accessibilityDescription, "one\ntwo")
        XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B"])
    }
}
