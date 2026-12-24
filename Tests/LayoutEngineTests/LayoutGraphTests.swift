import XCTest
@testable import LayoutEngine

final class LayoutGraphTests: XCTestCase {

    // MARK: - LG-01: LabelSize

    func test_LG01_labelSizeCodable() throws {
        let label = LabelSize(width: 60, height: 20)
        let data = try JSONEncoder().encode(label)
        let decoded = try JSONDecoder().decode(LabelSize.self, from: data)
        XCTAssertEqual(label, decoded)
    }

    // MARK: - LG-02: LayoutEdge

    func test_LG02_edgeEquality() {
        let e1 = LayoutEdge(id: "e1", source: "A", target: "B", label: nil)
        let e2 = LayoutEdge(id: "e1", source: "A", target: "B", label: nil)
        XCTAssertEqual(e1, e2)
    }

    func test_LG03_edgeWithLabel() {
        let e = LayoutEdge(id: "e1", source: "A", target: "B", label: LabelSize(width: 30, height: 15))
        XCTAssertNotNil(e.label)
        XCTAssertEqual(e.label?.width, 30)
    }

    // MARK: - LG-04: LayoutNode

    func test_LG21_edgeKindsCodable() throws {
        let edge = LayoutEdge(
            id: "e1", source: "A", target: "B", sourceKind: "circle", targetKind: "cross",
            sourceLabel: LabelSize(width: 8, height: 15), targetLabel: LabelSize(width: 26, height: 15)
        )
        XCTAssertEqual(try JSONDecoder().decode(LayoutEdge.self, from: JSONEncoder().encode(edge)), edge)
        // Saved before edges had kinds and texts at their ends
        let old = Data(#"{"id": "e1", "source": "A", "target": "B"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(LayoutEdge.self, from: old), LayoutEdge(id: "e1", source: "A", target: "B"))
    }

    func test_LG04_leafNode() {
        let node = LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle)
        XCTAssertEqual(node.id, "A")
        XCTAssertTrue(node.children.isEmpty)
        XCTAssertTrue(node.edges.isEmpty)
        XCTAssertNil(node.options)
    }

    func test_LG05_groupNode() {
        let child = LayoutNode(id: "B", width: 40, height: 20, shape: .circle)
        let group = LayoutNode(
            id: "G1", width: 0, height: 0, shape: .rectangle,
            children: [child],
            edges: [LayoutEdge(id: "e1", source: "B", target: "B", label: nil)]
        )
        XCTAssertEqual(group.children.count, 1)
        XCTAssertEqual(group.edges.count, 1)
    }

    func test_LG06_nodeCodable() throws {
        let node = LayoutNode(id: "X", width: 100, height: 50, shape: .diamond, label: LabelSize(width: 60, height: 20))
        let data = try JSONEncoder().encode(node)
        let decoded = try JSONDecoder().decode(LayoutNode.self, from: data)
        XCTAssertEqual(node, decoded)
    }

    // MARK: - LG-07: LayoutGraph

    func test_LG07_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: .default)
        XCTAssertTrue(graph.nodes.isEmpty)
        XCTAssertTrue(graph.edges.isEmpty)
    }

    func test_LG08_graphCodable() throws {
        let graph = LayoutGraph(
            nodes: [LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle)],
            edges: [],
            options: .default
        )
        let data = try JSONEncoder().encode(graph)
        let decoded = try JSONDecoder().decode(LayoutGraph.self, from: data)
        XCTAssertEqual(graph, decoded)
    }

    // MARK: - LG-09: LayoutOptions defaults

    func test_LG09_optionsDefaults() {
        let opts = LayoutOptions.default
        XCTAssertEqual(opts.algorithm, .layered)
        XCTAssertEqual(opts.direction, .topToBottom)
        XCTAssertEqual(opts.edgeRouting, .orthogonal)
        XCTAssertTrue(opts.postProcessors.isEmpty)
    }

    func test_LG10_spacingDefaults() {
        let spacing = SpacingOptions.default
        XCTAssertEqual(spacing.nodeSpacing, 50)
        XCTAssertEqual(spacing.rankSpacing, 50)
        XCTAssertEqual(spacing.edgeSpacing, 10)
        XCTAssertEqual(spacing.groupPadding, 20)
    }

    // MARK: - LG-11: Algorithm-specific options

    func test_LG11_layeredOptionsDefault() {
        let opts = LayeredOptions.default
        XCTAssertEqual(opts.nodePlacement, .brandesKoepf)
        XCTAssertEqual(opts.crossingMinimization, .barycenter)
        XCTAssertEqual(opts.cycleBreaking, .depthFirst)
        XCTAssertEqual(opts.mergeEdges, false)
        XCTAssertEqual(opts.considerModelOrder, .nodesAndEdges)
    }

    func test_LG12_stressOptionsDefault() {
        let opts = StressOptions.default
        XCTAssertEqual(opts.desiredEdgeLength, 100)
        XCTAssertEqual(opts.iterationLimit, 300)
        XCTAssertEqual(opts.convergenceTolerance, 0.001)
    }

    func test_LG13_forceOptionsDefault() {
        let opts = ForceOptions.default
        XCTAssertEqual(opts.repulsion, 300)
        XCTAssertEqual(opts.attractionEdge, 0.01)
        XCTAssertEqual(opts.iterationLimit, 300)
        XCTAssertEqual(opts.temperature, 100)
        XCTAssertEqual(opts.useBarnesHut, true)
    }

    func test_LG14_mrtreeOptionsDefault() {
        let opts = MRTreeOptions.default
        XCTAssertNil(opts.treeLevel)
        XCTAssertEqual(opts.compaction, true)
    }

    func test_LG15_sporeOverlapOptionsDefault() {
        let opts = SporeOverlapOptions.default
        XCTAssertEqual(opts.overlapRemovalSpeed, 0.5)
    }

    // MARK: - LG-16: Direction and algorithm enums

    func test_LG16_allDirections() {
        let directions: [LayoutFlowDirection] = [.topToBottom, .bottomToTop, .leftToRight, .rightToLeft]
        XCTAssertEqual(directions.count, 4)
    }

    func test_LG17_allAlgorithms() {
        let algorithms: [LayoutAlgorithm] = [.layered, .stress, .force, .mrtree]
        XCTAssertEqual(algorithms.count, 4)
    }

    func test_LG18_edgeRoutingCodable() throws {
        let routing = EdgeRouting.orthogonal
        let data = try JSONEncoder().encode(routing)
        let decoded = try JSONDecoder().decode(EdgeRouting.self, from: data)
        XCTAssertEqual(routing, decoded)
    }

    func test_LG19_postProcessor() {
        let pp = PostProcessor.sporeOverlap
        XCTAssertEqual(pp.rawValue, "sporeOverlap")
    }

    // MARK: - LG-20: NodeOptions

    func test_LG20_nodeOptions() {
        let opts = NodeOptions(direction: .leftToRight, spacing: SpacingOptions(nodeSpacing: 30, rankSpacing: 30, edgeSpacing: 5, groupPadding: 10))
        XCTAssertEqual(opts.direction, .leftToRight)
        XCTAssertEqual(opts.spacing?.nodeSpacing, 30)
    }
}
