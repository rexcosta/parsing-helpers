import XCTest
@testable import LayoutEngine

final class GraphBuilderTests: XCTestCase {

    func test_GB01_flattenNodes() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let builder = GraphBuilder(graph)
        XCTAssertEqual(builder.allNodeIDs.count, 2)
        XCTAssertNotNil(builder.node(id: "A"))
        XCTAssertNotNil(builder.node(id: "B"))
        XCTAssertNil(builder.node(id: "C"))
    }

    func test_GB02_nestedNodeLookup() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "G1", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "A", width: 40, height: 20, shape: .circle),
                    LayoutNode(id: "B", width: 40, height: 20, shape: .circle)
                ])
            ],
            edges: [],
            options: .default
        )
        let builder = GraphBuilder(graph)
        XCTAssertNotNil(builder.node(id: "A"))
        XCTAssertNotNil(builder.node(id: "B"))
        XCTAssertNotNil(builder.node(id: "G1"))
        XCTAssertEqual(builder.parent(of: "A"), "G1")
        XCTAssertNil(builder.parent(of: "G1"))
    }

    func test_GB03_adjacencyList() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "C", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "A", target: "C")
            ],
            options: .default
        )
        let builder = GraphBuilder(graph)
        XCTAssertEqual(builder.successors(of: "A").sorted(), ["B", "C"])
        XCTAssertEqual(builder.predecessors(of: "B"), ["A"])
        XCTAssertTrue(builder.successors(of: "C").isEmpty)
    }

    func test_GB04_lowestCommonAncestor() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "G1", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "A", width: 40, height: 20, shape: .circle)
                ]),
                LayoutNode(id: "G2", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "B", width: 40, height: 20, shape: .circle)
                ])
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let builder = GraphBuilder(graph)
        XCTAssertNil(builder.lowestCommonAncestor("A", "B"))
    }

    func test_GB05_lcaSameParent() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "G1", width: 0, height: 0, shape: .rectangle, children: [
                    LayoutNode(id: "A", width: 40, height: 20, shape: .circle),
                    LayoutNode(id: "B", width: 40, height: 20, shape: .circle)
                ])
            ],
            edges: [],
            options: .default
        )
        let builder = GraphBuilder(graph)
        XCTAssertEqual(builder.lowestCommonAncestor("A", "B"), "G1")
    }
}
