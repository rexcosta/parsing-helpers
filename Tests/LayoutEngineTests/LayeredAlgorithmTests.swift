import XCTest
@testable import LayoutEngine

final class CycleBreakerTests: XCTestCase {

    func test_CB01_acyclicGraphUnchanged() {
        var edges = [
            InternalEdge(id: "e1", source: "A", target: "B"),
            InternalEdge(id: "e2", source: "B", target: "C")
        ]
        let reversed = CycleBreaker.breakCycles(nodes: ["A", "B", "C"], edges: &edges, strategy: .depthFirst)
        XCTAssertTrue(reversed.isEmpty)
    }

    func test_CB02_simpleCycleBroken() {
        var edges = [
            InternalEdge(id: "e1", source: "A", target: "B"),
            InternalEdge(id: "e2", source: "B", target: "C"),
            InternalEdge(id: "e3", source: "C", target: "A")
        ]
        let reversed = CycleBreaker.breakCycles(nodes: ["A", "B", "C"], edges: &edges, strategy: .depthFirst)
        XCTAssertFalse(reversed.isEmpty)
    }

    func test_CB03_selfLoopBroken() {
        var edges = [InternalEdge(id: "e1", source: "A", target: "A")]
        let reversed = CycleBreaker.breakCycles(nodes: ["A"], edges: &edges, strategy: .depthFirst)
        XCTAssertEqual(reversed.count, 1)
    }

    func test_CB04_greedyStrategy() {
        var edges = [
            InternalEdge(id: "e1", source: "A", target: "B"),
            InternalEdge(id: "e2", source: "B", target: "A")
        ]
        let reversed = CycleBreaker.breakCycles(nodes: ["A", "B"], edges: &edges, strategy: .greedy)
        XCTAssertEqual(reversed.count, 1)
    }
}

final class LayerAssignerTests: XCTestCase {

    func test_LA01_linearChain() {
        let edges = [
            InternalEdge(id: "e1", source: "A", target: "B"),
            InternalEdge(id: "e2", source: "B", target: "C")
        ]
        let layers = LayerAssigner.assign(nodes: ["A", "B", "C"], edges: edges)
        XCTAssertEqual(layers["A"], 0)
        XCTAssertEqual(layers["B"], 1)
        XCTAssertEqual(layers["C"], 2)
    }

    func test_LA02_diamondGraph() {
        let edges = [
            InternalEdge(id: "e1", source: "A", target: "B"),
            InternalEdge(id: "e2", source: "A", target: "C"),
            InternalEdge(id: "e3", source: "B", target: "D"),
            InternalEdge(id: "e4", source: "C", target: "D")
        ]
        let layers = LayerAssigner.assign(nodes: ["A", "B", "C", "D"], edges: edges)
        XCTAssertEqual(layers["A"], 0)
        XCTAssertEqual(layers["B"], 1)
        XCTAssertEqual(layers["C"], 1)
        XCTAssertEqual(layers["D"], 2)
    }

    func test_LA03_singleNode() {
        let layers = LayerAssigner.assign(nodes: ["A"], edges: [])
        XCTAssertEqual(layers["A"], 0)
    }
}

final class CrossingMinimizerTests: XCTestCase {

    func test_CM01_noCrossings() {
        var layers: [[String]] = [["A", "B"], ["C", "D"]]
        let edges = [
            InternalEdge(id: "e1", source: "A", target: "C"),
            InternalEdge(id: "e2", source: "B", target: "D")
        ]
        CrossingMinimizer.minimize(layers: &layers, edges: edges, strategy: .barycenter)
        XCTAssertEqual(layers[0], ["A", "B"])
        XCTAssertEqual(layers[1], ["C", "D"])
    }

    func test_CM02_crossingResolved() {
        var layers: [[String]] = [["A", "B"], ["C", "D"]]
        let edges = [
            InternalEdge(id: "e1", source: "A", target: "D"),
            InternalEdge(id: "e2", source: "B", target: "C")
        ]
        CrossingMinimizer.minimize(layers: &layers, edges: edges, strategy: .barycenter)
        XCTAssertEqual(layers[1], ["D", "C"])
    }
}

final class NodePlacerTests: XCTestCase {

    func test_NP01_simplePlacement() {
        let layers: [[String]] = [["A"], ["B"]]
        let sizes: [String: Size] = ["A": Size(width: 80, height: 40), "B": Size(width: 80, height: 40)]
        let positions = NodePlacer.place(
            layers: layers, sizes: sizes, edges: [],
            direction: .topToBottom, spacing: .default, strategy: .simple
        )
        XCTAssertNotNil(positions["A"])
        XCTAssertNotNil(positions["B"])
        XCTAssertEqual(positions["A"]!.x, positions["B"]!.x, accuracy: 1e-6)
        XCTAssertLessThan(positions["A"]!.y, positions["B"]!.y)
    }

    func test_NP02_horizontalSpacing() {
        let layers: [[String]] = [["A", "B"]]
        let sizes: [String: Size] = ["A": Size(width: 80, height: 40), "B": Size(width: 80, height: 40)]
        let positions = NodePlacer.place(
            layers: layers, sizes: sizes, edges: [],
            direction: .topToBottom,
            spacing: SpacingOptions(nodeSpacing: 50, rankSpacing: 50, edgeSpacing: 10, groupPadding: 20),
            strategy: .simple
        )
        let gap = positions["B"]!.x - (positions["A"]!.x + 80)
        XCTAssertEqual(gap, 50, accuracy: 1e-6)
    }

    func test_NP03_leftToRight() {
        let layers: [[String]] = [["A"], ["B"]]
        let sizes: [String: Size] = ["A": Size(width: 80, height: 40), "B": Size(width: 80, height: 40)]
        let positions = NodePlacer.place(
            layers: layers, sizes: sizes, edges: [],
            direction: .leftToRight, spacing: .default, strategy: .simple
        )
        XCTAssertLessThan(positions["A"]!.x, positions["B"]!.x)
    }
}

final class EdgeRouterTests: XCTestCase {

    func test_ER01_polylineDirectEdge() {
        let points = EdgeRouter.routePolyline(source: Point(x: 50, y: 50), target: Point(x: 200, y: 200))
        XCTAssertEqual(points.count, 2)
    }

    func test_ER02_orthogonalEdge() {
        let points = EdgeRouter.routeOrthogonal(
            source: Point(x: 50, y: 50), target: Point(x: 200, y: 200), direction: .topToBottom
        )
        XCTAssertGreaterThanOrEqual(points.count, 2)
        for i in 0..<(points.count - 1) {
            let dx = abs(points[i + 1].x - points[i].x)
            let dy = abs(points[i + 1].y - points[i].y)
            XCTAssertTrue(dx < 1e-6 || dy < 1e-6, "Segment \(i) should be axis-aligned")
        }
    }

    func test_ER03_selfLoop() {
        let points = EdgeRouter.routeSelfLoop(
            nodeCenter: Point(x: 100, y: 100), nodeSize: Size(width: 80, height: 40),
            edgeSpacing: 10, loopIndex: 0
        )
        XCTAssertGreaterThanOrEqual(points.count, 4)
    }

    func test_ER04_edgeLabelPosition() {
        let points = [Point(x: 0, y: 0), Point(x: 100, y: 0)]
        let label = EdgeRouter.positionLabel(along: points, labelSize: LabelSize(width: 40, height: 20))
        XCTAssertEqual(label.x, 50, accuracy: 1e-6)
        XCTAssertEqual(label.width, 40)
    }
}

final class LayeredAlgorithmTests: XCTestCase {

    func test_LY01_twoNodeGraph() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom)
        )
        let result = LayeredAlgorithm.layout(graph)

        XCTAssertEqual(result.nodes.count, 2)
        let nodeA = result.nodes.first { $0.id == "A" }!
        let nodeB = result.nodes.first { $0.id == "B" }!
        XCTAssertLessThan(nodeA.y, nodeB.y)
    }

    func test_LY02_leftToRight() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .layered, direction: .leftToRight)
        )
        let result = LayeredAlgorithm.layout(graph)
        let nodeA = result.nodes.first { $0.id == "A" }!
        let nodeB = result.nodes.first { $0.id == "B" }!
        XCTAssertLessThan(nodeA.x, nodeB.x)
    }

    func test_LY03_diamondGraph() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "C", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "D", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "A", target: "C"),
                LayoutEdge(id: "e3", source: "B", target: "D"),
                LayoutEdge(id: "e4", source: "C", target: "D")
            ],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom)
        )
        let result = LayeredAlgorithm.layout(graph)
        let nodeA = result.nodes.first { $0.id == "A" }!
        let nodeD = result.nodes.first { $0.id == "D" }!
        XCTAssertLessThan(nodeA.y, nodeD.y)
        XCTAssertEqual(result.edges.count, 4)
    }

    func test_LY04_cyclicGraph() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "C", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "B", target: "C"),
                LayoutEdge(id: "e3", source: "C", target: "A")
            ],
            options: LayoutOptions(algorithm: .layered, direction: .topToBottom)
        )
        let result = LayeredAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)
        XCTAssertEqual(result.edges.count, 3)
    }

    func test_LY05_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: .default)
        let result = LayeredAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }

    func test_LY06_boundingBox() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let result = LayeredAlgorithm.layout(graph)
        XCTAssertGreaterThan(result.size.width, 0)
        XCTAssertGreaterThan(result.size.height, 0)
    }
}

final class HierarchyTests: XCTestCase {

    func test_HH01_flatGraphPassesThrough() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let result = HierarchyHandler.layout(graph, algorithm: LayeredAlgorithm.layoutFlat)
        XCTAssertEqual(result.nodes.count, 2)
    }

    func test_HH02_singleLevelSubgraph() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "G1", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "A", width: 40, height: 20, shape: .circle),
                    LayoutNode(id: "B", width: 40, height: 20, shape: .circle)
                ], edges: [
                    LayoutEdge(id: "e_inner", source: "A", target: "B")
                ]),
                LayoutNode(id: "C", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e_outer", source: "G1", target: "C")],
            options: .default
        )
        let result = HierarchyHandler.layout(graph, algorithm: LayeredAlgorithm.layoutFlat)
        let g1 = result.nodes.first { $0.id == "G1" }!
        XCTAssertEqual(g1.children.count, 2)
        XCTAssertGreaterThan(g1.width, 0)
        XCTAssertGreaterThan(g1.height, 0)
    }

    func test_HH03_absoluteCoordinates() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "G1", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "A", width: 40, height: 20, shape: .circle)
                ])
            ],
            edges: [],
            options: .default
        )
        let result = HierarchyHandler.layout(graph, algorithm: LayeredAlgorithm.layoutFlat)
        let g1 = result.nodes.first { $0.id == "G1" }!
        let a = g1.children.first { $0.id == "A" }!
        XCTAssertGreaterThanOrEqual(a.x, g1.x)
        XCTAssertGreaterThanOrEqual(a.y, g1.y)
    }
}
