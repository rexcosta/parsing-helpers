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
        var style = DiagramStyle(nodeFillColor: .white, edgeStrokeColor: Color(red: 0, green: 0, blue: 1), edgeStrokeWidth: 6)
        style.nodeStyles["outer"] = NodeStyleOverride(fillColor: Color(red: 1, green: 0, blue: 0))
        style.nodeStyles["inner"] = NodeStyleOverride(fillColor: Color(red: 0, green: 1, blue: 0))

        let color = try pixels(of: DiagramView(result: result, style: style), width: 140, height: 200)
        XCTAssertEqual(color(10, 100), "red", "outer group")
        XCTAssertEqual(color(30, 100), "green", "inner group")
        XCTAssertEqual(color(70, 100), "blue", "arrow inside the groups")
        XCTAssertEqual(color(70, 60), "white", "box above its arrow")
    }

    /// Draws a view and names the colour at a point.
    @MainActor
    private func pixels(of view: some View, width: Int, height: Int) throws -> (Int, Int) -> String {
        let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let copy = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let colors = (0..<width * height).map { pixel in (0..<3).map { copy[pixel * 4 + $0] > 127 } }
        return { x, y in
            switch colors[y * width + x] {
            case [true, false, false]: "red"
            case [false, true, false]: "green"
            case [false, false, true]: "blue"
            case [true, true, true]: "white"
            default: "other"
            }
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
