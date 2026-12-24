import XCTest
@testable import LayoutEngine

final class LayoutResultTests: XCTestCase {

    // MARK: - LR-01: PositionedLabel

    func test_LR01_positionedLabel() {
        let label = PositionedLabel(x: 50, y: 25, width: 60, height: 20)
        XCTAssertEqual(label.x, 50)
        XCTAssertEqual(label.y, 25)
    }

    func test_LR02_positionedLabelCodable() throws {
        let label = PositionedLabel(x: 10, y: 20, width: 30, height: 15)
        let data = try JSONEncoder().encode(label)
        let decoded = try JSONDecoder().decode(PositionedLabel.self, from: data)
        XCTAssertEqual(label, decoded)
    }

    // MARK: - LR-03: PositionedEdge

    func test_LR03_positionedEdge() {
        let edge = PositionedEdge(
            id: "e1", source: "A", target: "B",
            points: [Point(x: 0, y: 0), Point(x: 100, y: 100)],
            label: nil
        )
        XCTAssertEqual(edge.points.count, 2)
        XCTAssertNil(edge.label)
    }

    func test_LR04_positionedEdgeWithLabel() {
        let edge = PositionedEdge(
            id: "e1", source: "A", target: "B",
            points: [Point(x: 0, y: 0), Point(x: 50, y: 50), Point(x: 100, y: 100)],
            label: PositionedLabel(x: 50, y: 50, width: 30, height: 15)
        )
        XCTAssertEqual(edge.points.count, 3)
        XCTAssertNotNil(edge.label)
    }

    // MARK: - LR-05: PositionedNode

    func test_LR05_positionedLeafNode() {
        let node = PositionedNode(id: "A", x: 10, y: 20, width: 80, height: 40, shape: .rectangle, children: [])
        XCTAssertEqual(node.id, "A")
        XCTAssertEqual(node.x, 10)
        XCTAssertEqual(node.y, 20)
        XCTAssertTrue(node.children.isEmpty)
    }

    func test_LR06_positionedGroupNode() {
        let child = PositionedNode(id: "B", x: 5, y: 5, width: 40, height: 20, shape: .circle, children: [])
        let group = PositionedNode(id: "G1", x: 0, y: 0, width: 100, height: 60, shape: .rectangle, children: [child])
        XCTAssertEqual(group.children.count, 1)
        XCTAssertEqual(group.children[0].id, "B")
    }

    func test_LR07_positionedNodeCodable() throws {
        let node = PositionedNode(id: "X", x: 15, y: 25, width: 90, height: 45, shape: .diamond, children: [])
        let data = try JSONEncoder().encode(node)
        let decoded = try JSONDecoder().decode(PositionedNode.self, from: data)
        XCTAssertEqual(node, decoded)
    }

    // MARK: - LR-08: LayoutResult

    func test_LR08_emptyResult() {
        let result = LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
        XCTAssertTrue(result.nodes.isEmpty)
        XCTAssertTrue(result.edges.isEmpty)
    }

    func test_LR09_resultCodable() throws {
        let result = LayoutResult(
            nodes: [PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: [])],
            edges: [PositionedEdge(id: "e1", source: "A", target: "A", points: [Point(x: 0, y: 0)], label: nil)],
            size: Size(width: 200, height: 150)
        )
        let data = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(LayoutResult.self, from: data)
        XCTAssertEqual(result, decoded)
    }
}
