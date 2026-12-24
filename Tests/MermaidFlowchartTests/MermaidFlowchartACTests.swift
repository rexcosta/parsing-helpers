import XCTest
import MermaidCore
import MermaidFlowchart
import ParserCore
import ParserTestUtilities

/// AC-traced tests for the Flowchart parser.
/// Each test references one or more AC IDs from `mermaid-flowchart-acceptance-criteria.md`.
final class MermaidFlowchartACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = FlowchartParser()

    private func parse(_ source: String) -> (FlowchartDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - FP-01: Root node contains all parsed data

    /// Tokens that lack the `.eof` at the end do not hang the parser.
    func test_tokensWithoutEndMarker() {
        let tokens = MermaidLexer().tokenize("%%{").dropLast()
        XCTAssertNil(FlowchartParser().parse(tokens: Array(tokens), source: "%%{").0)
    }

    func test_FP01_rootNodeContainsAllParsedData() {
        let source = """
        flowchart TD
            classDef red fill:#f00,stroke:#900
            A --> B
            class A,B red
            linkStyle 0 stroke:#ff0
            click A "https://example.com" "Tooltip"
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .TD)
        XCTAssertGreaterThanOrEqual(diagram?.nodes.count ?? 0, 2)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.styleDefinitions.count, 1)
        XCTAssertEqual(diagram?.classApplications.count, 1)
        XCTAssertEqual(diagram?.linkStyles.count, 1)
        XCTAssertEqual(diagram?.clickActions.count, 1)
    }

    // MARK: - FP-02: Sendable, Equatable, Codable conformance

    func test_FP02_ASTTypesAreSendableEquatableCodable() {
        let (diagram, _) = parse("flowchart TD\n  A --> B")
        XCTAssertNotNil(diagram)

        // Sendable
        let _: any Sendable = diagram!
        let _: any Sendable = diagram!.nodes.first!
        let _: any Sendable = diagram!.edges.first!

        // Equatable
        let (diagram2, _) = parse("flowchart TD\n  A --> B")
        XCTAssertEqual(diagram, diagram2)

        // Codable
        let encoder = JSONEncoder()
        let data = try? encoder.encode(diagram)
        XCTAssertNotNil(data)
        let decoder = JSONDecoder()
        let decoded = try? decoder.decode(FlowchartDiagram.self, from: data!)
        XCTAssertEqual(decoded, diagram)
    }

    // MARK: - FP-03: Source ranges

    func test_FP03_sourceRangesPresent() {
        let (diagram, _) = parse("flowchart TD\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertNotEqual(diagram?.range, .empty)
        for node in diagram?.nodes ?? [] {
            XCTAssertNotEqual(node.range, .empty)
        }
        for edge in diagram?.edges ?? [] {
            XCTAssertNotEqual(edge.range, .empty)
        }
    }

    // MARK: - FP-04: NodeShape enum covers all 15 classic shapes

    func test_FP04_allClassicNodeShapes() {
        let source = """
        flowchart LR
            A[Rectangle]
            B(Rounded)
            C([Stadium])
            D[[Subroutine]]
            E[(Cylinder)]
            F((Circle))
            G>Asymmetric]
            H{Rhombus}
            I{{Hexagon}}
            J[/Parallelogram/]
            K[\\Parallelogram Alt\\]
            L[/Trapezoid\\]
            M[\\Trapezoid Alt/]
            N(((Double Circle)))
            O(-Ellipse-)
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)

        func node(_ id: String) -> FlowchartNode? {
            diagram?.nodes.first { $0.id == id }
        }

        XCTAssertEqual(node("A")?.shape, .rectangle)
        XCTAssertEqual(node("A")?.label, "Rectangle")
        XCTAssertEqual(node("B")?.shape, .roundedRect)
        XCTAssertEqual(node("C")?.shape, .stadium)
        XCTAssertEqual(node("D")?.shape, .subroutine)
        XCTAssertEqual(node("E")?.shape, .cylinder)
        XCTAssertEqual(node("F")?.shape, .circle)
        XCTAssertEqual(node("G")?.shape, .asymmetric)
        XCTAssertEqual(node("H")?.shape, .rhombus)
        XCTAssertEqual(node("I")?.shape, .hexagon)
        XCTAssertEqual(node("J")?.shape, .parallelogram)
        XCTAssertEqual(node("N")?.shape, .doubleCircle)
        XCTAssertEqual(node("O")?.shape, .ellipse)
    }

    // MARK: - FP-08: Bare identifier declares node with ID as label, shape .rectangle

    func test_FP08_bareIdentifierDeclaresDefaultNode() {
        let (diagram, _) = parse("flowchart TD\n  MyNode")
        XCTAssertNotNil(diagram)
        let node = diagram?.nodes.first { $0.id == "MyNode" }
        XCTAssertNotNil(node)
        XCTAssertEqual(node?.shape, .default)
    }

    // MARK: - FP-09: Identifier + shape declares node with specified shape

    func test_FP09_identifierWithShapeDeclared() {
        let (diagram, _) = parse("flowchart TD\n  A[Hello World]")
        let node = diagram?.nodes.first { $0.id == "A" }
        XCTAssertEqual(node?.shape, .rectangle)
        XCTAssertEqual(node?.label, "Hello World")
    }

    // MARK: - FP-10: Node redeclaration: last label wins

    func test_FP10_nodeRedeclarationLastLabelWins() {
        let source = """
        flowchart TD
            A[First]
            A[Second]
        """
        let (diagram, _) = parse(source)
        let node = diagram?.nodes.first { $0.id == "A" }
        XCTAssertEqual(node?.label, "Second")
    }

    // MARK: - FP-11: Node redeclaration: last shape wins

    func test_FP11_nodeRedeclarationLastShapeWins() {
        let source = """
        flowchart TD
            A[Rectangle]
            A((Circle))
        """
        let (diagram, _) = parse(source)
        let node = diagram?.nodes.first { $0.id == "A" }
        XCTAssertEqual(node?.shape, .circle)
        XCTAssertEqual(node?.label, "Circle")
    }

    // MARK: - FP-13: Implicit node declaration from edges

    func test_FP13_implicitNodeDeclarationFromEdge() {
        let (diagram, _) = parse("flowchart TD\n  A --> B")
        XCTAssertNotNil(diagram)
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        let nodeB = diagram?.nodes.first { $0.id == "B" }
        XCTAssertNotNil(nodeA)
        XCTAssertNotNil(nodeB)
        XCTAssertEqual(nodeA?.shape, .default)
        XCTAssertEqual(nodeB?.shape, .default)
    }

    // MARK: - FP-25: Edge recognized by arrow token

    func test_FP25_edgeRecognizedByArrow() {
        let (diagram, _) = parse("flowchart TD\n  A --> B")
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "A")
        XCTAssertEqual(diagram?.edges.first?.to, "B")
    }

    // MARK: - FP-26: Edge style derived from arrow

    func test_FP26_edgeStyleDerivedFromArrow() {
        let source = """
        flowchart TD
            A --> B
            A -.-> C
            A ==> D
            A ~~~ E
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.edges.count, 4)
        XCTAssertEqual(diagram?.edges[0].style, .solid)
        XCTAssertEqual(diagram?.edges[1].style, .dotted)
        XCTAssertEqual(diagram?.edges[2].style, .thick)
        XCTAssertEqual(diagram?.edges[3].style, .invisible)
    }

    // MARK: - FP-27: Pipe-delimited edge label

    func test_FP27_pipeDelimitedEdgeLabel() {
        let (diagram, _) = parse("flowchart TD\n  A -->|pipe label| B")
        XCTAssertEqual(diagram?.edges.first?.label, "pipe label")
    }

    // MARK: - FP-30: Chaining produces multiple edges

    func test_FP30_chainingEdges() {
        let (diagram, _) = parse("flowchart TD\n  A --> B --> C")
        XCTAssertEqual(diagram?.edges.count, 2)
        XCTAssertEqual(diagram?.edges[0].from, "A")
        XCTAssertEqual(diagram?.edges[0].to, "B")
        XCTAssertEqual(diagram?.edges[1].from, "B")
        XCTAssertEqual(diagram?.edges[1].to, "C")
    }

    // MARK: - FP-31: Ampersand operator

    func test_FP31_ampersandOperator() {
        let (diagram, _) = parse("flowchart TD\n  A & B --> C & D")
        XCTAssertEqual(diagram?.edges.count, 4)

        let edgePairs = diagram?.edges.map { ($0.from, $0.to) } ?? []
        XCTAssertTrue(edgePairs.contains { $0.0 == "A" && $0.1 == "C" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "A" && $0.1 == "D" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "B" && $0.1 == "C" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "B" && $0.1 == "D" })
    }

    // MARK: - FP-32: Combined chaining and ampersand

    func test_FP32_combinedChainingAndAmpersand() {
        let (diagram, _) = parse("flowchart TD\n  A & B --> C --> D & E")
        XCTAssertNotNil(diagram)
        // A & B --> C produces: A->C, B->C
        // C --> D & E produces: C->D, C->E
        XCTAssertEqual(diagram?.edges.count, 4)

        let edgePairs = diagram?.edges.map { ($0.from, $0.to) } ?? []
        XCTAssertTrue(edgePairs.contains { $0.0 == "A" && $0.1 == "C" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "B" && $0.1 == "C" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "C" && $0.1 == "D" })
        XCTAssertTrue(edgePairs.contains { $0.0 == "C" && $0.1 == "E" })
    }

    // MARK: - FP-36: Self-referencing edge

    func test_FP36_selfReferencingEdge() {
        let (diagram, _) = parse("flowchart TD\n  A --> A")
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "A")
        XCTAssertEqual(diagram?.edges.first?.to, "A")
    }

    // MARK: - FP-37: Edge to nonexistent node creates implicit declaration

    func test_FP37_edgeToNonexistentNodeCreatesImplicit() {
        let (diagram, _) = parse("flowchart TD\n  A --> Z")
        let nodeZ = diagram?.nodes.first { $0.id == "Z" }
        XCTAssertNotNil(nodeZ)
        XCTAssertEqual(nodeZ?.shape, .default)
    }

    // MARK: - FP-39: Dangling arrow produces diagnostic

    func test_FP39_danglingArrowProducesDiagnostic() {
        let source = """
        flowchart TD
            A -->
            B --> C
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        // B --> C should still be parsed
        let hasBCEdge = diagram?.edges.contains { $0.from == "B" && $0.to == "C" } ?? false
        XCTAssertTrue(hasBCEdge)
    }

    // MARK: - FP-40: Multiple edges between same nodes

    func test_FP40_multipleEdgesBetweenSameNodes() {
        let source = """
        flowchart TD
            A --> B
            A --> B
        """
        let (diagram, _) = parse(source)
        let abEdges = diagram?.edges.filter { $0.from == "A" && $0.to == "B" } ?? []
        XCTAssertEqual(abEdges.count, 2)
    }

    // MARK: - FP-42: Mixed arrow types in chain

    func test_FP42_mixedArrowTypesInChain() {
        let (diagram, _) = parse("flowchart TD\n  A --> B -.-> C ==> D")
        XCTAssertEqual(diagram?.edges.count, 3)
        XCTAssertEqual(diagram?.edges[0].style, .solid)
        XCTAssertEqual(diagram?.edges[1].style, .dotted)
        XCTAssertEqual(diagram?.edges[2].style, .thick)
    }

    // MARK: - FP-44: Subgraph block

    func test_FP44_subgraphBlock() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        XCTAssertEqual(diagram?.subgraphs.first?.id, "sub1")
    }

    // MARK: - FP-45: Subgraph with title as ID

    func test_FP45_subgraphTitleAsId() {
        let source = """
        flowchart TD
            subgraph myTitle
                A --> B
            end
        """
        let (diagram, _) = parse(source)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.id, "myTitle")
    }

    // MARK: - FP-46: Subgraph with explicit ID and title

    func test_FP46_subgraphExplicitIdAndTitle() {
        let source = """
        flowchart TD
            subgraph sub1 [My Subgraph]
                A --> B
            end
        """
        let (diagram, _) = parse(source)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.id, "sub1")
        XCTAssertEqual(sg?.label, "My Subgraph")
    }

    // MARK: - FP-47: Direction override inside subgraph

    func test_FP47_subgraphDirectionOverride() {
        let source = """
        flowchart TD
            subgraph sub1 [My Subgraph]
                direction LR
                X --> Y
            end
        """
        let (diagram, _) = parse(source)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.direction, .LR)
    }

    // MARK: - FP-48: Nested subgraphs

    func test_FP48_nestedSubgraphs() {
        let source = """
        flowchart TD
            subgraph outer
                subgraph middle
                    subgraph inner
                        A --> B
                    end
                end
            end
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        let outer = diagram?.subgraphs.first
        XCTAssertEqual(outer?.id, "outer")
        XCTAssertEqual(outer?.subgraphs.count, 1)
        let middle = outer?.subgraphs.first
        XCTAssertEqual(middle?.id, "middle")
        XCTAssertEqual(middle?.subgraphs.count, 1)
        let inner = middle?.subgraphs.first
        XCTAssertEqual(inner?.id, "inner")
    }

    // MARK: - FP-49: Flat node model with subgraph nodeIds

    func test_FP49_flatNodeModelWithSubgraphNodeIds() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
            C --> A
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)

        // All nodes at root level (flat model)
        let nodeIds = diagram?.nodes.map { $0.id } ?? []
        XCTAssertTrue(nodeIds.contains("A"))
        XCTAssertTrue(nodeIds.contains("B"))
        XCTAssertTrue(nodeIds.contains("C"))

        // Subgraph tracks nodeIds
        let sg = diagram?.subgraphs.first
        XCTAssertTrue(sg?.nodeIds.contains("A") ?? false)
        XCTAssertTrue(sg?.nodeIds.contains("B") ?? false)

        // Subgraph has edges
        XCTAssertEqual(sg?.edges.count, 1)
        XCTAssertEqual(sg?.edges.first?.from, "A")
        XCTAssertEqual(sg?.edges.first?.to, "B")
    }

    // MARK: - FP-51: Unclosed subgraph

    func test_FP51_unclosedSubgraph() {
        let source = """
        flowchart TD
            subgraph missing_end
                A --> B
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        XCTAssertEqual(diagram?.subgraphs.first?.id, "missing_end")
        XCTAssertTrue(diagram?.subgraphs.first?.nodeIds.contains("A") ?? false)
        XCTAssertTrue(diagram?.subgraphs.first?.nodeIds.contains("B") ?? false)
    }

    // MARK: - FP-52: Empty subgraph

    func test_FP52_emptySubgraph() {
        let source = """
        flowchart TD
            subgraph empty_sub
            end
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.id, "empty_sub")
        XCTAssertEqual(sg?.nodeIds.count, 0)
        XCTAssertEqual(sg?.edges.count, 0)
    }

    // MARK: - FP-54: Subgraphs nested too deeply for the stack

    /// FP-54: the subgraphs that do not fit are skipped with one error, and parsing goes on after them.
    func test_FP54_deeplyNestedSubgraphs() {
        let source = "flowchart TD\n"
            + String(repeating: "subgraph s\n", count: 1_000) + "A\n" + String(repeating: "end\n", count: 1_000)
            + "Y --> Z\n"
        let (codes, nodeIds) = onSmallStack { () -> ([String?], [String]) in
            let (diagram, diagnostics) = FlowchartParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
            return (diagnostics.errors.map(\.code), diagram?.nodes.map(\.id) ?? [])
        }
        XCTAssertEqual(codes, [MermaidDiagnosticCode.depthLimitExceeded.rawValue])
        XCTAssertTrue(nodeIds.contains("Z"), "\(nodeIds)")
    }

    // MARK: - FP-56: Subgraph with only edges, nodes implicitly declared

    func test_FP56_subgraphOnlyEdgesImplicitNodes() {
        let source = """
        flowchart TD
            subgraph sub1
                X --> Y
            end
        """
        let (diagram, _) = parse(source)
        // Nodes X and Y should be in root nodes
        let rootNodeIds = diagram?.nodes.map { $0.id } ?? []
        XCTAssertTrue(rootNodeIds.contains("X"))
        XCTAssertTrue(rootNodeIds.contains("Y"))
        // And their IDs in subgraph's nodeIds
        let sg = diagram?.subgraphs.first
        XCTAssertTrue(sg?.nodeIds.contains("X") ?? false)
        XCTAssertTrue(sg?.nodeIds.contains("Y") ?? false)
    }

    // MARK: - FP-57: classDef parsing

    func test_FP57_classDefParsing() {
        let source = """
        flowchart TD
            classDef red fill:#f00,stroke:#900
            A --> B
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.styleDefinitions.count, 1)
        let sd = diagram?.styleDefinitions.first
        XCTAssertEqual(sd?.name, "red")
        XCTAssertEqual(sd?.properties["fill"], "#f00")
        XCTAssertEqual(sd?.properties["stroke"], "#900")
    }

    // MARK: - FP-59: class statement parsing

    func test_FP59_classStatementParsing() {
        let source = """
        flowchart TD
            A --> B
            class A,B red
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.classApplications.count, 1)
        let ca = diagram?.classApplications.first
        XCTAssertEqual(ca?.nodeIds, ["A", "B"])
        XCTAssertEqual(ca?.className, "red")
    }

    // MARK: - FP-61: linkStyle parsing

    func test_FP61_linkStyleParsing() {
        let source = """
        flowchart TD
            A --> B
            linkStyle 0 stroke:#ff3,stroke-width:4px
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.linkStyles.count, 1)
        let ls = diagram?.linkStyles.first
        XCTAssertEqual(ls?.target, .index(0))
        XCTAssertEqual(ls?.properties["stroke"], "#ff3")
        XCTAssertEqual(ls?.properties["stroke-width"], "4px")
    }

    // MARK: - FP-62: linkStyle default

    func test_FP62_linkStyleDefault() {
        let source = """
        flowchart TD
            A --> B
            linkStyle default stroke:#ff3
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.linkStyles.count, 1)
        XCTAssertEqual(diagram?.linkStyles.first?.target, .defaultStyle)
    }

    // MARK: - FP-63: linkStyle multiple indices

    func test_FP63_linkStyleMultipleIndices() {
        let source = """
        flowchart TD
            A --> B
            B --> C
            C --> D
            linkStyle 0,1,2 stroke:#ff3
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.linkStyles.count, 3)
        XCTAssertEqual(diagram?.linkStyles[0].target, .index(0))
        XCTAssertEqual(diagram?.linkStyles[1].target, .index(1))
        XCTAssertEqual(diagram?.linkStyles[2].target, .index(2))
    }

    // MARK: - FP-64: click with URL and tooltip

    func test_FP64_clickWithURLAndTooltip() {
        let source = """
        flowchart TD
            A --> B
            click A "https://example.com" "Tooltip text"
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.clickActions.count, 1)
        let ca = diagram?.clickActions.first
        XCTAssertEqual(ca?.nodeId, "A")
        XCTAssertEqual(ca?.action, .url("https://example.com"))
        XCTAssertEqual(ca?.tooltip, "Tooltip text")
    }

    // MARK: - FP-65: click with callback

    func test_FP65_clickWithCallback() {
        let source = """
        flowchart TD
            A --> B
            click B myCallback "Call handler"
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.clickActions.count, 1)
        let ca = diagram?.clickActions.first
        XCTAssertEqual(ca?.nodeId, "B")
        XCTAssertEqual(ca?.action, .callback("myCallback"))
        XCTAssertEqual(ca?.tooltip, "Call handler")
    }

    // MARK: - FP-66: Flat node model

    func test_FP66_flatNodeModel() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
            C --> D
        """
        let (diagram, _) = parse(source)
        // All nodes should be in the flat root array
        let nodeIds = Set(diagram?.nodes.map { $0.id } ?? [])
        XCTAssertTrue(nodeIds.contains("A"))
        XCTAssertTrue(nodeIds.contains("B"))
        XCTAssertTrue(nodeIds.contains("C"))
        XCTAssertTrue(nodeIds.contains("D"))
    }

    // MARK: - FP-67: SubgraphNodeIds are references

    func test_FP67_subgraphNodeIdsAreReferences() {
        let source = """
        flowchart TD
            subgraph sub1
                A[Hello] --> B[World]
            end
        """
        let (diagram, _) = parse(source)
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.nodeIds, ["A", "B"])

        // Verify these are references into root nodes
        let rootA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertNotNil(rootA)
        XCTAssertEqual(rootA?.label, "Hello")
    }

    // MARK: - TC-FC-01: Minimal Flowchart

    func test_TCFC01_minimalFlowchart() {
        let (diagram, diag) = parse("flowchart TD\n    A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .TD)
        XCTAssertEqual(diagram?.nodes.count, 2)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "A")
        XCTAssertEqual(diagram?.edges.first?.to, "B")
        XCTAssertEqual(diagram?.edges.first?.style, .solid)
    }

    // MARK: - TC-FC-02: All Classic Node Shapes

    func test_TCFC02_allClassicNodeShapes() {
        let source = """
        flowchart LR
            A[Rectangle]
            B(Rounded)
            C([Stadium])
            D[[Subroutine]]
            E[(Cylinder)]
            F((Circle))
            G>Asymmetric]
            H{Rhombus}
            I{{Hexagon}}
            J[/Parallelogram/]
            K[\\Parallelogram Alt\\]
            L[/Trapezoid\\]
            M[\\Trapezoid Alt/]
            N(((Double Circle)))
            O(-Ellipse-)
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.nodes.count, 15)

        func node(_ id: String) -> FlowchartNode? {
            diagram?.nodes.first { $0.id == id }
        }

        XCTAssertEqual(node("A")?.shape, .rectangle)
        XCTAssertEqual(node("B")?.shape, .roundedRect)
        XCTAssertEqual(node("C")?.shape, .stadium)
        XCTAssertEqual(node("D")?.shape, .subroutine)
        XCTAssertEqual(node("E")?.shape, .cylinder)
        XCTAssertEqual(node("F")?.shape, .circle)
        XCTAssertEqual(node("G")?.shape, .asymmetric)
        XCTAssertEqual(node("H")?.shape, .rhombus)
        XCTAssertEqual(node("I")?.shape, .hexagon)
        XCTAssertEqual(node("J")?.shape, .parallelogram)
        XCTAssertEqual(node("N")?.shape, .doubleCircle)
        XCTAssertEqual(node("O")?.shape, .ellipse)
    }

    // MARK: - TC-FC-04: All Edge Types

    func test_TCFC04_allEdgeTypes() {
        let source = """
        flowchart TD
            A --> B
            A --- C
            A -.-> D
            A -.- E
            A ==> F
            A === G
            A ~~~ H
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertGreaterThanOrEqual(diagram?.edges.count ?? 0, 7)
        XCTAssertEqual(diagram?.edges[0].style, .solid)
        XCTAssertEqual(diagram?.edges[1].style, .solid) // --- is still solid, just no arrowhead
        XCTAssertEqual(diagram?.edges[2].style, .dotted)
        XCTAssertEqual(diagram?.edges[3].style, .dotted)
        XCTAssertEqual(diagram?.edges[4].style, .thick)
        XCTAssertEqual(diagram?.edges[5].style, .thick)
        XCTAssertEqual(diagram?.edges[6].style, .invisible)
    }

    // MARK: - TC-FC-05: Edge Chaining and Ampersand

    func test_TCFC05_edgeChainingAndAmpersand() {
        let source = """
        flowchart TD
            A --> B --> C
            D & E --> F & G
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.edges.count, 6)
    }

    // MARK: - TC-FC-06: Subgraph with Direction Override

    func test_TCFC06_subgraphWithDirectionOverride() {
        let source = """
        flowchart TD
            subgraph sub1 [My Subgraph]
                direction LR
                X --> Y
            end
            A --> sub1
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let sg = diagram?.subgraphs.first
        XCTAssertEqual(sg?.id, "sub1")
        XCTAssertEqual(sg?.label, "My Subgraph")
        XCTAssertEqual(sg?.direction, .LR)
        XCTAssertTrue(sg?.nodeIds.contains("X") ?? false)
        XCTAssertTrue(sg?.nodeIds.contains("Y") ?? false)
        XCTAssertEqual(sg?.edges.count, 1)
        XCTAssertEqual(sg?.edges.first?.from, "X")
        XCTAssertEqual(sg?.edges.first?.to, "Y")

        // Top-level edge A --> sub1
        let topEdge = diagram?.edges.first { $0.from == "A" && $0.to == "sub1" }
        XCTAssertNotNil(topEdge)
    }

    // MARK: - TC-FC-07: Nested Subgraphs (3 Levels)

    func test_TCFC07_nestedSubgraphs3Levels() {
        let source = """
        flowchart TD
            subgraph outer
                subgraph middle
                    subgraph inner
                        A --> B
                    end
                end
            end
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let outer = diagram?.subgraphs.first
        XCTAssertEqual(outer?.id, "outer")
        let middle = outer?.subgraphs.first
        XCTAssertEqual(middle?.id, "middle")
        let inner = middle?.subgraphs.first
        XCTAssertEqual(inner?.id, "inner")
        XCTAssertTrue(inner?.nodeIds.contains("A") ?? false)
        XCTAssertTrue(inner?.nodeIds.contains("B") ?? false)
    }

    // MARK: - TC-FC-09: Style and Class Definitions

    func test_TCFC09_styleAndClassDefinitions() {
        let source = """
        flowchart TD
            classDef red fill:#f00,stroke:#900
            A --> B
            class A,B red
            linkStyle 0 stroke:#ff0,stroke-width:2px
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // StyleDefinition
        XCTAssertEqual(diagram?.styleDefinitions.count, 1)
        XCTAssertEqual(diagram?.styleDefinitions.first?.name, "red")

        // ClassApplication
        XCTAssertEqual(diagram?.classApplications.count, 1)
        XCTAssertEqual(diagram?.classApplications.first?.nodeIds, ["A", "B"])
        XCTAssertEqual(diagram?.classApplications.first?.className, "red")

        // LinkStyle
        XCTAssertEqual(diagram?.linkStyles.count, 1)
        XCTAssertEqual(diagram?.linkStyles.first?.target, .index(0))
    }

    // MARK: - TC-FC-10: Unicode Labels

    func test_TCFC10_unicodeLabels() {
        let source = """
        flowchart TD
            A["日本語ラベル"] --> B["Ñoño"]
            C["Привет мир"] --> D["مرحبا"]
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)

        func nodeLabel(_ id: String) -> String? {
            diagram?.nodes.first { $0.id == id }?.label
        }

        // Unicode labels should be preserved (with quotes stripped if present in label)
        XCTAssertNotNil(nodeLabel("A"))
        XCTAssertNotNil(nodeLabel("B"))
        XCTAssertNotNil(nodeLabel("C"))
        XCTAssertNotNil(nodeLabel("D"))
    }

    // MARK: - TC-FC-11: Edge Labels

    func test_TCFC11_edgeLabels() {
        let source = """
        flowchart TD
            A -->|pipe label| B
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.label, "pipe label")
    }

    // MARK: - TC-FC-12: Multiple statements on one line (semicolons)

    func test_TCFC12_multipleStatementsOnOneLine() {
        let source = "flowchart TD\n    A --> B; C --> D; E --> F"
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.edges.count, 3)
    }

    // MARK: - TC-FC-13: Comments interspersed

    func test_TCFC13_commentsInterspersed() {
        let source = """
        flowchart TD
            %% This is a comment
            A --> B
            %% Another comment
            C --> D
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.edges.count, 2)
        XCTAssertEqual(diagram?.edges[0].from, "A")
        XCTAssertEqual(diagram?.edges[0].to, "B")
        XCTAssertEqual(diagram?.edges[1].from, "C")
        XCTAssertEqual(diagram?.edges[1].to, "D")
    }

    // MARK: - TC-FC-15: Click Statements

    func test_TCFC15_clickStatements() {
        let source = """
        flowchart TD
            A --> B
            click A "https://example.com" "Open Example"
            click B myCallback "Call handler"
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.clickActions.count, 2)

        let clickA = diagram?.clickActions.first { $0.nodeId == "A" }
        XCTAssertEqual(clickA?.action, .url("https://example.com"))
        XCTAssertEqual(clickA?.tooltip, "Open Example")

        let clickB = diagram?.clickActions.first { $0.nodeId == "B" }
        XCTAssertEqual(clickB?.action, .callback("myCallback"))
        XCTAssertEqual(clickB?.tooltip, "Call handler")
    }

    // MARK: - TC-FC-17: Empty Flowchart

    func test_TCFC17_emptyFlowchart() {
        let (diagram, diag) = parse("flowchart TD")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .TD)
        XCTAssertEqual(diagram?.nodes.count, 0)
        XCTAssertEqual(diagram?.edges.count, 0)
        XCTAssertEqual(diagram?.subgraphs.count, 0)
    }

    // MARK: - TC-FC-19: Error Recovery - Unclosed Subgraph

    func test_TCFC19_errorRecoveryUnclosedSubgraph() {
        let source = """
        flowchart TD
            subgraph missing_end
                A --> B
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        XCTAssertEqual(diagram?.subgraphs.count, 1)
        XCTAssertEqual(diagram?.subgraphs.first?.id, "missing_end")
    }

    // MARK: - TC-FC-20: Self-Referencing Edge

    func test_TCFC20_selfReferencingEdge() {
        let (diagram, diag) = parse("flowchart TD\n    A --> A")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "A")
        XCTAssertEqual(diagram?.edges.first?.to, "A")
    }

    // MARK: - TC-FC-21: Ellipse Node Shape

    func test_TCFC21_ellipseNodeShape() {
        let source = """
        flowchart TD
            A(-Ellipse Text-)
            A --> B
        """
        let (diagram, _) = parse(source)
        let nodeA = diagram?.nodes.first { $0.id == "A" }
        XCTAssertEqual(nodeA?.shape, .ellipse)
        XCTAssertEqual(nodeA?.label, "Ellipse Text")
        let nodeB = diagram?.nodes.first { $0.id == "B" }
        XCTAssertNotNil(nodeB)
        XCTAssertEqual(diagram?.edges.count, 1)
    }

    // MARK: - TC-FC-22: Flat Node Scope with Subgraph

    func test_TCFC22_flatNodeScopeWithSubgraph() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
            C --> A
        """
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // All three nodes at root
        let nodeIds = Set(diagram?.nodes.map { $0.id } ?? [])
        XCTAssertEqual(nodeIds.count, 3)
        XCTAssertTrue(nodeIds.contains("A"))
        XCTAssertTrue(nodeIds.contains("B"))
        XCTAssertTrue(nodeIds.contains("C"))

        // sub1 nodeIds
        let sg = diagram?.subgraphs.first
        XCTAssertEqual(Set(sg?.nodeIds ?? []), Set(["A", "B"]))

        // Subgraph edges
        XCTAssertEqual(sg?.edges.count, 1)
        XCTAssertEqual(sg?.edges.first?.from, "A")
        XCTAssertEqual(sg?.edges.first?.to, "B")

        // Top-level edges
        XCTAssertEqual(diagram?.edges.count, 1)
        XCTAssertEqual(diagram?.edges.first?.from, "C")
        XCTAssertEqual(diagram?.edges.first?.to, "A")
    }

    // MARK: - Additional AC coverage

    // FP-43: Edge between node and subgraph
    func test_FP43_edgeBetweenNodeAndSubgraph() {
        let source = """
        flowchart TD
            subgraph sub1
                X --> Y
            end
            A --> sub1
        """
        let (diagram, _) = parse(source)
        let edge = diagram?.edges.first { $0.to == "sub1" }
        XCTAssertNotNil(edge)
        XCTAssertEqual(edge?.from, "A")
    }

    // FP-50: Edges at appropriate scope level
    func test_FP50_edgesAtAppropriateScope() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
            C --> D
        """
        let (diagram, _) = parse(source)
        // Subgraph edge
        XCTAssertEqual(diagram?.subgraphs.first?.edges.count, 1)
        // Top-level edge
        XCTAssertEqual(diagram?.edges.count, 1)
    }

    // FP-68: Node in multiple subgraphs
    // (This is an edge case and depends on how the parser handles it.
    // In Mermaid.js, a node can be in multiple subgraphs.)
    func test_FP68_nodeAppearsOnceInFlatModel() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
            end
            subgraph sub2
                A --> C
            end
        """
        let (diagram, _) = parse(source)
        // A should appear once in the flat nodes array
        let aNodes = diagram?.nodes.filter { $0.id == "A" } ?? []
        XCTAssertEqual(aNodes.count, 1)
    }

    // MARK: - Graph keyword support

    func test_graphKeyword() {
        let (diagram, diag) = parse("graph LR\n  A --> B")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.direction, .LR)
        XCTAssertFalse(diag.hasErrors)
    }

    // MARK: - Missing keyword

    func test_missingKeywordProducesError() {
        let (diagram, diag) = parse("something else\n  A --> B")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Multiple classDef statements

    func test_multipleClassDefStatements() {
        let source = """
        flowchart TD
            classDef red fill:#f00
            classDef blue fill:#00f
            A --> B
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.styleDefinitions.count, 2)
        XCTAssertEqual(diagram?.styleDefinitions[0].name, "red")
        XCTAssertEqual(diagram?.styleDefinitions[1].name, "blue")
    }

    // MARK: - Click action with URL only (no tooltip)

    func test_clickActionURLOnly() {
        let source = """
        flowchart TD
            A --> B
            click A "https://example.com"
        """
        let (diagram, _) = parse(source)
        XCTAssertEqual(diagram?.clickActions.count, 1)
        let ca = diagram?.clickActions.first
        XCTAssertEqual(ca?.action, .url("https://example.com"))
        XCTAssertNil(ca?.tooltip)
    }

    // MARK: - Subgraph style statements parsed

    func test_styleStatementsInsideSubgraph() {
        let source = """
        flowchart TD
            subgraph sub1
                A --> B
                classDef green fill:#0f0
            end
        """
        let (diagram, _) = parse(source)
        XCTAssertNotNil(diagram)
        // classDef should be collected at diagram level
        XCTAssertEqual(diagram?.styleDefinitions.count, 1)
        XCTAssertEqual(diagram?.styleDefinitions.first?.name, "green")
    }

    // MARK: - All directions

    func test_allDirections() {
        for dir in ["TB", "TD", "BT", "RL", "LR"] {
            let (diagram, _) = parse("flowchart \(dir)\n  A --> B")
            XCTAssertNotNil(diagram, "Failed for direction \(dir)")
            XCTAssertEqual(diagram?.direction, FlowchartDirection(rawValue: dir), "Wrong direction for \(dir)")
        }
    }

    // MARK: - Default direction when missing

    func test_defaultDirectionWhenMissing() {
        let (diagram, _) = parse("flowchart\n  A --> B")
        XCTAssertEqual(diagram?.direction, .TB)
    }
}
