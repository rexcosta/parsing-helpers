import XCTest
@testable import LayoutEngine

// MARK: - Stress Algorithm Tests

final class StressAlgorithmTests: XCTestCase {

    func test_SA01_twoNodes() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .stress)
        )
        let result = StressAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x + 20, y: a.y + 20).distance(to: Point(x: b.x + 20, y: b.y + 20))
        XCTAssertGreaterThan(dist, 50)
    }

    func test_SA02_triangle() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "C", width: 40, height: 40, shape: .circle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "B", target: "C"),
                LayoutEdge(id: "e3", source: "A", target: "C")
            ],
            options: LayoutOptions(algorithm: .stress)
        )
        let result = StressAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)
        let positions = result.nodes.map { Point(x: $0.x, y: $0.y) }
        for i in 0..<positions.count {
            for j in (i+1)..<positions.count {
                XCTAssertGreaterThan(positions[i].distance(to: positions[j]), 20)
            }
        }
    }

    func test_SA03_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .stress))
        let result = StressAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }
}

// MARK: - Force Algorithm Tests

final class ForceAlgorithmTests: XCTestCase {

    func test_FA01_twoNodesSeparate() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .force)
        )
        let result = ForceAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertGreaterThan(dist, 10)
    }

    func test_FA02_disconnectedRepel() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [],
            options: LayoutOptions(algorithm: .force)
        )
        let result = ForceAlgorithm.layout(graph)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertGreaterThan(dist, 30)
    }

    func test_FA03_noBarnesHut() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .force, forceOptions: ForceOptions(useBarnesHut: false))
        )
        let result = ForceAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
    }

    func test_FA04_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .force))
        let result = ForceAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }
}

// MARK: - MRTree Algorithm Tests

final class MRTreeAlgorithmTests: XCTestCase {

    func test_MT01_simpleTree() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "R", target: "A"),
                LayoutEdge(id: "e2", source: "R", target: "B")
            ],
            options: LayoutOptions(algorithm: .mrtree, direction: .topToBottom)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)

        let r = result.nodes.first { $0.id == "R" }!
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        XCTAssertLessThan(r.y, a.y)
        XCTAssertLessThan(r.y, b.y)
        XCTAssertEqual(a.y, b.y, accuracy: 1e-6)
        XCTAssertNotEqual(a.x, b.x)
    }

    func test_MT02_forest() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R1", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "R2", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "R1", target: "A"),
                LayoutEdge(id: "e2", source: "R2", target: "B")
            ],
            options: LayoutOptions(algorithm: .mrtree)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 4)
    }

    func test_MT03_leftToRight() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "R", target: "A")],
            options: LayoutOptions(algorithm: .mrtree, direction: .leftToRight)
        )
        let result = MRTreeAlgorithm.layout(graph)
        let r = result.nodes.first { $0.id == "R" }!
        let a = result.nodes.first { $0.id == "A" }!
        XCTAssertLessThan(r.x, a.x)
    }

    func test_MT04_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .mrtree))
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }

    func test_MT05_singleNode() {
        let graph = LayoutGraph(
            nodes: [LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle)],
            edges: [],
            options: LayoutOptions(algorithm: .mrtree)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 1)
        XCTAssertEqual(result.nodes[0].x, 0, accuracy: 1e-6)
        XCTAssertEqual(result.nodes[0].y, 0, accuracy: 1e-6)
    }
}

// MARK: - Spore Overlap Tests

final class SporeOverlapTests: XCTestCase {

    func test_SO01_overlappingNodesSeparated() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 10, y: 5, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 90, height: 45)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        let overlapX = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let overlapY = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        let overlaps = overlapX > 0 && overlapY > 0
        XCTAssertFalse(overlaps)
    }

    func test_SO02_nonOverlappingUnchanged() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 40, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 200, y: 200, width: 40, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 240, height: 240)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        let dist_before = Point(x: 0, y: 0).distance(to: Point(x: 200, y: 200))
        let dist_after = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertEqual(dist_before, dist_after, accuracy: 1.0)
    }

    func test_SO03_relativeOrderPreserved() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 30, y: 0, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 110, height: 40)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        XCTAssertLessThan(a.x, b.x)
    }
}
