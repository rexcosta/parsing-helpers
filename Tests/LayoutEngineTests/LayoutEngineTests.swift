import XCTest
@testable import LayoutEngine

final class LayoutEngineTests: XCTestCase {

    private let engine = LayoutEngine()

    // MARK: - LE-01: Layered via engine

    func test_LE01_layeredViaEngine() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom)
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
        XCTAssertEqual(result.edges.count, 1)
        XCTAssertGreaterThan(result.size.width, 0)
        XCTAssertGreaterThan(result.size.height, 0)
    }

    // MARK: - LE-02: Stress via engine

    func test_LE02_stressViaEngine() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .stress)
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
    }

    // MARK: - LE-03: Force via engine

    func test_LE03_forceViaEngine() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .force)
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
    }

    // MARK: - LE-04: MRTree via engine

    func test_LE04_mrtreeViaEngine() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "R", target: "A")],
            options: LayoutOptions(algorithm: .mrtree)
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
    }

    // MARK: - LE-05: Spore overlap post-processor

    func test_LE05_sporeOverlapPostProcessor() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "C", width: 40, height: 40, shape: .circle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "B", target: "C")
            ],
            options: LayoutOptions(
                algorithm: .stress,
                postProcessors: [.sporeOverlap],
                stressOptions: StressOptions(desiredEdgeLength: 20, iterationLimit: 50, convergenceTolerance: 0.1)
            )
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)
    }

    // MARK: - LE-06: Edge trimming applied

    func test_LE06_edgeTrimmingApplied() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom)
        )
        let result = engine.layout(graph)

        let edge = result.edges[0]
        let nodeA = result.nodes.first { $0.id == "A" }!
        let aCenterY = nodeA.y + nodeA.height / 2
        let startY = edge.points.first!.y
        XCTAssertGreaterThanOrEqual(startY, aCenterY - 1)
    }

    // MARK: - LE-07: Custom geometry

    func test_LE07_customGeometry() {
        struct AlwaysCenter: ShapeGeometry {
            func intersect(center: Point, size: Size, outsidePoint: Point) -> Point { center }
        }

        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .layered)
        )

        let result = engine.layout(graph, customGeometries: ["A": AlwaysCenter()])

        let nodeA = result.nodes.first { $0.id == "A" }!
        let edge = result.edges[0]

        XCTAssertEqual(edge.points.first!.x, nodeA.x + nodeA.width / 2, accuracy: 1e-6)
        XCTAssertEqual(edge.points.first!.y, nodeA.y + nodeA.height / 2, accuracy: 1e-6)
    }

    // MARK: - LE-08: Empty graph

    func test_LE08_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: .default)
        let result = engine.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
        XCTAssertTrue(result.edges.isEmpty)
    }

    // MARK: - LE-09: Protocol conformance

    func test_LE09_protocolConformance() {
        let engine: any LayoutEngineProtocol = LayoutEngine()
        let graph = LayoutGraph(
            nodes: [LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle)],
            edges: [],
            options: .default
        )
        let result = engine.layout(graph)
        XCTAssertEqual(result.nodes.count, 1)
    }

    // MARK: - LE-10: Flowchart-style integration

    func test_LE10_flowchartIntegration() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 100, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 60, shape: .diamond),
                LayoutNode(id: "C", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "D", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "B", target: "C", label: LabelSize(width: 30, height: 15)),
                LayoutEdge(id: "e3", source: "B", target: "D", label: LabelSize(width: 25, height: 15)),
                LayoutEdge(id: "e4", source: "D", target: "A")
            ],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom, edgeRouting: .orthogonal)
        )

        let result = engine.layout(graph)

        XCTAssertEqual(result.nodes.count, 4)
        XCTAssertEqual(result.edges.count, 4)

        let e2 = result.edges.first { $0.id == "e2" }!
        XCTAssertNotNil(e2.label)

        for edge in result.edges {
            XCTAssertGreaterThanOrEqual(edge.points.count, 2, "Edge \(edge.id) should have at least 2 points")
        }
    }
}
