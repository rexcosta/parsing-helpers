import XCTest
import MermaidCore
import MermaidFlowchart
import ParserCore

final class MermaidFlowchartTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = FlowchartParser()

    private func parse(_ source: String) -> (FlowchartDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Direction Parsing

    func test_directionTB() {
        let (diagram, diag) = parse("flowchart TB\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .TB)
        XCTAssertFalse(diag.hasErrors)
    }

    func test_directionTD() {
        let (diagram, _) = parse("flowchart TD\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .TD)
    }

    func test_directionBT() {
        let (diagram, _) = parse("flowchart BT\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .BT)
    }

    func test_directionRL() {
        let (diagram, _) = parse("flowchart RL\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .RL)
    }

    func test_directionLR() {
        let (diagram, _) = parse("flowchart LR\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .LR)
    }

    func test_defaultDirectionWhenMissing() {
        let (diagram, _) = parse("flowchart\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .TB)
    }

    func test_unknownDirectionDefaultsToTB() {
        let (diagram, _) = parse("flowchart XX\n  A --> B")
        // XX is not a valid direction, should default to TB
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .TB)
    }

    func test_graphKeyword() {
        let (diagram, diag) = parse("graph LR\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .LR)
        XCTAssertFalse(diag.hasErrors)
    }

    // MARK: - Node Shape Parsing

    func test_rectangleNode() {
        let (diagram, _) = parse("flowchart LR\n  A[Hello]")
        XCTAssertNotNil(diagram)
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .rectangle)
        XCTAssertEqual(nodeA?.label, "Hello")
    }

    func test_roundedRectNode() {
        let (diagram, _) = parse("flowchart LR\n  A(Hello)")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .roundedRect)
        XCTAssertEqual(nodeA?.label, "Hello")
    }

    func test_diamondNode() {
        let (diagram, _) = parse("flowchart LR\n  A{Decision}")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .rhombus)
        XCTAssertEqual(nodeA?.label, "Decision")
    }

    func test_circleNode() {
        let (diagram, _) = parse("flowchart LR\n  A((Circle))")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .circle)
        XCTAssertEqual(nodeA?.label, "Circle")
    }

    func test_stadiumNode() {
        let (diagram, _) = parse("flowchart LR\n  A([Stadium])")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .stadium)
        XCTAssertEqual(nodeA?.label, "Stadium")
    }

    func test_subroutineNode() {
        let (diagram, _) = parse("flowchart LR\n  A[[Subroutine]]")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .subroutine)
        XCTAssertEqual(nodeA?.label, "Subroutine")
    }

    func test_cylinderNode() {
        let (diagram, _) = parse("flowchart LR\n  A[(Database)]")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .cylinder)
        XCTAssertEqual(nodeA?.label, "Database")
    }

    func test_hexagonNode() {
        let (diagram, _) = parse("flowchart LR\n  A{{Hexagon}}")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .hexagon)
        XCTAssertEqual(nodeA?.label, "Hexagon")
    }

    func test_asymmetricNode() {
        let (diagram, _) = parse("flowchart LR\n  A>Flag]")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .asymmetric)
        XCTAssertEqual(nodeA?.label, "Flag")
    }

    func test_defaultShapeNodeFromEdge() {
        let (diagram, _) = parse("flowchart LR\n  A --> B")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        let nodeB = diagram?.nodes.first { $0.id == "B" }
        XCTAssertNotNil(nodeA)
        XCTAssertNotNil(nodeB)
        XCTAssertEqual(nodeA?.shape, .default)
        XCTAssertEqual(nodeB?.shape, .default)
    }

    func test_doubleCircleNode() {
        let (diagram, _) = parse("flowchart LR\n  A(((DoubleCircle)))")
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(nodeA)
        XCTAssertEqual(nodeA?.shape, .doubleCircle)
        XCTAssertEqual(nodeA?.label, "DoubleCircle")
    }

    // MARK: - Edge Parsing

    func test_solidEdge() {
        let (diagram, _) = parse("flowchart LR\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        let edge = diagram?.edges.first
        XCTAssertEqual(edge?.from, "A")
        XCTAssertEqual(edge?.to, "B")
        XCTAssertEqual(edge?.style, .solid)
        XCTAssertNil(edge?.label)
    }

    func test_dottedEdge() {
        let (diagram, _) = parse("flowchart LR\n  A -.-> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.style, .dotted)
    }

    func test_thickEdge() {
        let (diagram, _) = parse("flowchart LR\n  A ==> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.style, .thick)
    }

    func test_edgeWithPipeLabel() {
        let (diagram, _) = parse("flowchart LR\n  A -->|Yes| B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        let edge = diagram?.edges.first
        XCTAssertEqual(edge?.label, "Yes")
        XCTAssertEqual(edge?.style, .solid)
    }

    func test_edgeWithoutLabel() {
        let (diagram, _) = parse("flowchart LR\n  A --> B")
        let edge = diagram?.edges.first
        XCTAssertNil(edge?.label)
    }

    func test_invisibleEdge() {
        let (diagram, _) = parse("flowchart LR\n  A ~~~ B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.style, .invisible)
    }

    // MARK: - Chaining

    func test_chainingTwoEdges() {
        let (diagram, _) = parse("flowchart LR\n  A --> B --> C")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 2)
        XCTAssertEqual(diagram?.edges[0].from, "A")
        XCTAssertEqual(diagram?.edges[0].to, "B")
        XCTAssertEqual(diagram?.edges[1].from, "B")
        XCTAssertEqual(diagram?.edges[1].to, "C")
    }

    func test_chainingThreeEdges() {
        let (diagram, _) = parse("flowchart LR\n  A --> B --> C --> D")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 3)
        XCTAssertEqual(diagram?.edges[0].from, "A")
        XCTAssertEqual(diagram?.edges[0].to, "B")
        XCTAssertEqual(diagram?.edges[1].from, "B")
        XCTAssertEqual(diagram?.edges[1].to, "C")
        XCTAssertEqual(diagram?.edges[2].from, "C")
        XCTAssertEqual(diagram?.edges[2].to, "D")
    }

    // MARK: - Subgraphs

    func test_basicSubgraph() {
        let source = """
        flowchart TB
          subgraph sub1
            A --> B
          end
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        XCTAssertEqual(diagram?.subgraphs.first?.id, "sub1")
    }

    func test_subgraphWithTitle() {
        let source = """
        flowchart TB
          subgraph sub1 [My Subgraph]
            A --> B
          end
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.id, "sub1")
        XCTAssertEqual(sg?.label, "My Subgraph")
    }

    func test_nestedSubgraphs() {
        let source = """
        flowchart TB
          subgraph outer
            subgraph inner
              A --> B
            end
          end
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        let outer = diagram?.subgraphs.first
        XCTAssertEqual(outer?.id, "outer")
        XCTAssertEqual(outer?.subgraphs.count, 1)
        XCTAssertEqual(outer?.subgraphs.first?.id, "inner")
    }

    func test_subgraphEdges() {
        let source = """
        flowchart TB
          subgraph sub1
            A --> B
          end
        """
        let (diagram, _) = parse(source)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.edges.count, 1)
        XCTAssertEqual(sg?.edges.first?.from, "A")
        XCTAssertEqual(sg?.edges.first?.to, "B")
    }

    // MARK: - Empty Flowchart

    func test_emptyFlowchart() {
        let (diagram, _) = parse("flowchart LR\n")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .LR)
        XCTAssertEqual(diagram?.nodes.count, 0)
        XCTAssertEqual(diagram?.edges.count, 0)
    }

    // MARK: - Multiple Statements

    func test_multipleEdgesOnSeparateLines() {
        let source = """
        flowchart LR
          A --> B
          B --> C
          C --> D
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 3)
        XCTAssertEqual(diagram?.nodes.count, 4)
    }

    // MARK: - Node Definition Before Edge

    func test_nodeDefinedThenUsedInEdge() {
        let source = """
        flowchart LR
          A[Start]
          B[End]
          A --> B
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertEqual(nodeA?.shape, .rectangle)
        XCTAssertEqual(nodeA?.label, "Start")
        XCTAssertEqual(diagram?.edges.count, 1)
    }

    // MARK: - Error Recovery

    func test_errorRecoverySkipsUnrecognizedLine() {
        let source = """
        flowchart LR
          !!!invalid!!!
          A --> B
        """
        let (diagram, _) = parse(source)
        // Parser should recover and still parse A --> B
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
    }

    func test_missingDiagramKeyword() {
        let (diagram, diag) = parse("something else\n  A --> B")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    func test_selfReferencingEdge() {
        let (diagram, _) = parse("flowchart LR\n  A --> A")
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "A")
        XCTAssertEqual(diagram?.edges.first?.to, "A")
    }

    // MARK: - Mixed Arrow Types

    func test_mixedArrowTypesInChain() {
        let (diagram, _) = parse("flowchart LR\n  A --> B -.-> C ==> D")
        XCTAssertEqual(diagram?.edges.count, 3)
        XCTAssertEqual(diagram?.edges[0].style, .solid)
        XCTAssertEqual(diagram?.edges[1].style, .dotted)
        XCTAssertEqual(diagram?.edges[2].style, .thick)
    }

    // MARK: - Edge with shaped nodes

    func test_edgeBetweenShapedNodes() {
        let source = """
        flowchart LR
          A[Start] --> B{Decision}
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.edges.count, 1)
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        let nodeB = diagram?.nodes.first { $0.id == "B" }
        XCTAssertEqual(nodeA?.shape, .rectangle)
        XCTAssertEqual(nodeB?.shape, .rhombus)
    }

    // MARK: - Sendable Conformance

    func test_parserIsSendable() {
        let p: any Sendable = FlowchartParser()
        XCTAssertNotNil(p)
    }
}
