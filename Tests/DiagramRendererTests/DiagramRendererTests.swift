import XCTest
import SwiftUI
@testable import DiagramRenderer
import LayoutEngine
import ParserTestUtilities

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
        for shape in allShapes + [.person] {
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
        for arrow in [ArrowStyle.none, .arrow, .openArrow, .diamond, .circle, .cross] {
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

    /// Groups lie below the arrows, inner groups above outer ones, and boxes above everything.
    @MainActor
    func test_DR09_orderOfDrawing() throws {
        let inner = PositionedNode(id: "inner", x: 20, y: 20, width: 100, height: 160, shape: .rectangle, children: [
            PositionedNode(id: "A", x: 40, y: 30, width: 60, height: 40, shape: .rectangle, children: []),
            PositionedNode(id: "B", x: 40, y: 130, width: 60, height: 40, shape: .rectangle, children: [])
        ])
        let result = LayoutResult(
            nodes: [PositionedNode(id: "outer", x: 0, y: 0, width: 140, height: 200, shape: .rectangle, children: [inner])],
            edges: [PositionedEdge(id: "e1", source: "A", target: "B", points: [Point(x: 70, y: 50), Point(x: 70, y: 130)], label: nil)],
            size: Size(width: 140, height: 200)
        )
        var style = DiagramStyle(nodeFillColor: .white, edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 6)
        style.nodeStyles["outer"] = NodeStyleOverride(fillColor: Pixels.red)
        style.nodeStyles["inner"] = NodeStyleOverride(fillColor: Pixels.green)

        let pixels = try Pixels(DiagramView(result: result, style: style), width: 140, height: 200)
        XCTAssertEqual(pixels[10, 100], "red", "outer group")
        XCTAssertEqual(pixels[30, 100], "green", "inner group")
        XCTAssertEqual(pixels[70, 100], "blue", "arrow inside the groups")
        XCTAssertEqual(pixels[70, 60], "white", "box above its arrow")
    }

    /// An area that is no group, such as a frame around some messages, can lie where groups do.
    @MainActor
    func test_DR09_boxesBehindTheLines() throws {
        func box(_ id: String, x: Double, width: Double, children: [PositionedNode] = []) -> PositionedNode {
            PositionedNode(id: id, x: x, y: 0, width: width, height: 60, shape: .rectangle, children: children)
        }
        let result = LayoutResult(
            nodes: [
                box("front", x: 0, width: 40), box("back", x: 40, width: 100), box("above", x: 60, width: 20),
                box("group", x: 120, width: 60, children: [box("inside", x: 160, width: 20)]),
            ],
            edges: [PositionedEdge(id: "e1", source: "", target: "", points: [Point(x: 0, y: 30), Point(x: 180, y: 30)], label: nil)],
            size: Size(width: 180, height: 60)
        )
        var style = DiagramStyle(nodeFillColor: .white, edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 6, arrowStyle: .none)
        style.nodeStyles["back"] = NodeStyleOverride(fillColor: Pixels.red, isBehindLines: true)
        style.nodeStyles["above"] = NodeStyleOverride(fillColor: Pixels.green, isBehindLines: true)
        style.nodeStyles["group"] = NodeStyleOverride(fillColor: Pixels.green)
        style.nodeStyles["inside"] = NodeStyleOverride(fillColor: Pixels.red, isBehindLines: true)

        let pixels = try Pixels(DiagramView(result: result, style: style, nodeLabels: ["back": "H"]), width: 180, height: 60)
        let places = [10, 50, 70, 100, 130, 150, 170]
        XCTAssertEqual(places.map { pixels[$0, 10] }, ["white", "red", "green", "red", "green", "green", "red"], "beside the line")
        XCTAssertEqual(places.map { pixels[$0, 30] }, ["white", "blue", "blue", "blue", "blue", "blue", "blue"], "on the line")
        // Its text is there too, here below the line.
        XCTAssertTrue((82..<98).contains { x in (20..<40).contains { pixels[x, $0] == "black" } })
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
