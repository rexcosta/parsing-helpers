import XCTest
@testable import LayoutEngine

final class EdgeTrimmerTests: XCTestCase {

    private let accuracy = 1e-6

    func test_ET01_trimHorizontalEdge() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 200, y: 0, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 40, y: 20), Point(x: 240, y: 20)],
                    label: nil)
            ],
            size: Size(width: 280, height: 40)
        )

        let trimmed = EdgeTrimmer.trim(result, graph: graph, customGeometries: [:])

        XCTAssertEqual(trimmed.edges[0].points[0].x, 80, accuracy: accuracy)
        XCTAssertEqual(trimmed.edges[0].points[0].y, 20, accuracy: accuracy)
        XCTAssertEqual(trimmed.edges[0].points.last!.x, 200, accuracy: accuracy)
        XCTAssertEqual(trimmed.edges[0].points.last!.y, 20, accuracy: accuracy)
    }

    func test_ET02_trimToCircle() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 60, height: 60, shape: .circle),
                LayoutNode(id: "B", width: 60, height: 60, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 60, height: 60, shape: .circle, children: []),
                PositionedNode(id: "B", x: 200, y: 0, width: 60, height: 60, shape: .circle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 30, y: 30), Point(x: 230, y: 30)],
                    label: nil)
            ],
            size: Size(width: 260, height: 60)
        )

        let trimmed = EdgeTrimmer.trim(result, graph: graph, customGeometries: [:])
        XCTAssertEqual(trimmed.edges[0].points[0].x, 60, accuracy: accuracy)
        XCTAssertEqual(trimmed.edges[0].points.last!.x, 200, accuracy: accuracy)
    }

    func test_ET03_customGeometryOverride() {
        struct FarIntersection: ShapeGeometry {
            func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
                return Point(x: 999, y: 999)
            }
        }

        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 80, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: .default
        )
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 200, y: 0, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 40, y: 20), Point(x: 240, y: 20)],
                    label: nil)
            ],
            size: Size(width: 280, height: 40)
        )

        let customGeometries: [String: any ShapeGeometry] = ["A": FarIntersection()]
        let trimmed = EdgeTrimmer.trim(result, graph: graph, customGeometries: customGeometries)

        XCTAssertEqual(trimmed.edges[0].points[0].x, 999)
        XCTAssertEqual(trimmed.edges[0].points.last!.x, 200, accuracy: accuracy)
    }

    func test_ET04_noEdges() {
        let graph = LayoutGraph(
            nodes: [LayoutNode(id: "A", width: 80, height: 40, shape: .rectangle)],
            edges: [],
            options: .default
        )
        let result = LayoutResult(
            nodes: [PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: [])],
            edges: [],
            size: Size(width: 80, height: 40)
        )

        let trimmed = EdgeTrimmer.trim(result, graph: graph, customGeometries: [:])
        XCTAssertTrue(trimmed.edges.isEmpty)
    }
}
