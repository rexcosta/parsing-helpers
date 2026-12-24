import XCTest
import SwiftUI
@testable import DiagramRenderer
import LayoutEngine

final class DiagramRendererTests: XCTestCase {

    @MainActor
    func test_DR01_drawProducesImage() throws {
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 0, y: 90, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 40, y: 40), Point(x: 40, y: 90)], label: nil)
            ],
            size: Size(width: 80, height: 130)
        )
        let view = DiagramView(result: result, nodeLabels: ["A": "Start", "B": "End"])
        let renderer = ImageRenderer(content: view.frame(width: 200, height: 200))
        XCTAssertNotNil(renderer.cgImage)
    }

    @MainActor
    func test_DR02_drawWithOverrides() throws {
        let result = LayoutResult(
            nodes: [PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .circle, children: [])],
            edges: [], size: Size(width: 80, height: 40)
        )
        var style = DiagramStyle.default
        style.nodeStyles["A"] = NodeStyleOverride(fillColor: .blue)
        let view = DiagramView(result: result, style: style, nodeLabels: ["A": "Node"])
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 200, height: 200)).cgImage)
    }

    @MainActor
    func test_DR03_drawWithEdgeLabels() throws {
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 0, y: 90, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 40, y: 40), Point(x: 40, y: 90)],
                    label: PositionedLabel(x: 40, y: 65, width: 30, height: 15))
            ],
            size: Size(width: 80, height: 130)
        )
        let view = DiagramView(result: result, nodeLabels: ["A": "Start", "B": "End"], edgeLabels: ["e1": "Yes"])
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 200, height: 200)).cgImage)
    }

    @MainActor
    func test_DR04_allCurveModes() throws {
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 60, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 100, y: 100, width: 60, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 30, y: 40), Point(x: 30, y: 70), Point(x: 130, y: 70), Point(x: 130, y: 100)],
                    label: nil)
            ],
            size: Size(width: 160, height: 140)
        )
        for mode in [EdgeCurveMode.straight, .roundedCorners, .spline] {
            var style = DiagramStyle.default
            style.edgeCurveMode = mode
            let view = DiagramView(result: result, style: style)
            XCTAssertNotNil(ImageRenderer(content: view.frame(width: 200, height: 200)).cgImage, "Mode \(mode) failed")
        }
    }

    @MainActor
    func test_DR05_drawWithGroups() throws {
        let result = LayoutResult(
            nodes: [
                PositionedNode(id: "G1", x: 0, y: 0, width: 200, height: 120, shape: .rectangle, children: [
                    PositionedNode(id: "A", x: 20, y: 20, width: 60, height: 40, shape: .circle, children: []),
                    PositionedNode(id: "B", x: 120, y: 20, width: 60, height: 40, shape: .circle, children: [])
                ])
            ],
            edges: [], size: Size(width: 200, height: 120)
        )
        let view = DiagramView(result: result, nodeLabels: ["G1": "Group", "A": "First", "B": "Second"])
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 300, height: 200)).cgImage)
    }

    @MainActor
    func test_DR06_emptyResult() throws {
        let result = LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
        let view = DiagramView(result: result)
        XCTAssertNotNil(ImageRenderer(content: view.frame(width: 100, height: 100)).cgImage)
    }

    @MainActor
    func test_DR07_allShapesRender() throws {
        let shapes: [NodeShape] = [
            .rectangle, .roundedRect, .stadium, .circle, .ellipse,
            .diamond, .hexagon, .parallelogram, .parallelogramAlt,
            .trapezoid, .trapezoidAlt, .subroutine, .cylindrical,
            .doubleCircle, .asymmetric
        ]
        for shape in shapes {
            let result = LayoutResult(
                nodes: [PositionedNode(id: "N", x: 0, y: 0, width: 80, height: 40, shape: shape, children: [])],
                edges: [], size: Size(width: 80, height: 40)
            )
            let view = DiagramView(result: result, nodeLabels: ["N": "Test"])
            XCTAssertNotNil(ImageRenderer(content: view.frame(width: 100, height: 100)).cgImage, "Shape \(shape) failed")
        }
    }

    @MainActor
    func test_DR08_allArrowStyles() throws {
        for arrow in [ArrowStyle.none, .arrow, .openArrow, .diamond, .circle] {
            let result = LayoutResult(
                nodes: [
                    PositionedNode(id: "A", x: 0, y: 0, width: 60, height: 40, shape: .rectangle, children: []),
                    PositionedNode(id: "B", x: 0, y: 90, width: 60, height: 40, shape: .rectangle, children: [])
                ],
                edges: [PositionedEdge(id: "e1", source: "A", target: "B",
                    points: [Point(x: 30, y: 40), Point(x: 30, y: 90)], label: nil)],
                size: Size(width: 60, height: 130)
            )
            var style = DiagramStyle.default
            style.arrowStyle = arrow
            let view = DiagramView(result: result, style: style)
            XCTAssertNotNil(ImageRenderer(content: view.frame(width: 100, height: 200)).cgImage, "Arrow \(arrow) failed")
        }
    }

    // MARK: - Names

    /// This file imports SwiftUI and LayoutEngine together. The layout direction type
    /// must be nameable here without clashing with SwiftUI's `LayoutFlowDirection`.
    func test_layoutFlowDirection_isNameableAlongsideSwiftUI() {
        let direction: LayoutFlowDirection = .leftToRight
        XCTAssertEqual(LayoutOptions(direction: direction).direction, .leftToRight)
        XCTAssertEqual(NodeOptions(direction: direction).direction, .leftToRight)
    }
}
