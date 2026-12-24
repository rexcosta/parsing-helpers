import LayoutEngine
import ParserTestUtilities
import SwiftUI
import XCTest
@testable import DiagramRenderer

/// Lines with their heads, and texts of several lines, as they look in the picture.
final class LineAndTextTests: XCTestCase {

    private func line(_ id: String, _ points: [(Double, Double)]) -> PositionedEdge {
        PositionedEdge(id: id, source: "", target: "", points: points.map { Point(x: $0.0, y: $0.1) }, label: nil)
    }

    private func box(_ id: String, _ rect: CGRect, _ shape: NodeShape = .rectangle, children: [PositionedNode] = []) -> PositionedNode {
        PositionedNode(id: id, x: rect.minX, y: rect.minY, width: rect.width, height: rect.height, shape: shape, children: children)
    }

    @MainActor
    private func picture(
        _ nodes: [PositionedNode] = [], _ edges: [PositionedEdge] = [], _ style: DiagramStyle, texts: [String: String] = [:],
        edgeTexts: [String: String] = [:], width: Int = 200, height: Int = 200
    ) throws -> Pixels {
        let result = LayoutResult(nodes: nodes, edges: edges, size: Size(width: Double(width), height: Double(height)))
        return try Pixels(DiagramView(result: result, style: style, nodeLabels: texts, edgeLabels: edgeTexts), width: width, height: height)
    }

    // MARK: - Lines

    @MainActor
    func test_DR10_dashedLine() throws {
        var style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, arrowStyle: .none)
        style.edgeStyles["dashed"] = EdgeStyleOverride(strokePattern: .dashed(lengths: [10, 10]))
        let lines = [line("solid", [(0, 10), (100, 10)]), line("dashed", [(0, 30), (100, 30)])]
        let pixels = try picture([], lines, style, width: 100, height: 40)
        XCTAssertEqual(Set((0..<100).map { pixels[$0, 10] }), ["blue"])
        XCTAssertEqual(stride(from: 5, to: 100, by: 10).map { pixels[$0, 30] }, (0..<10).map { $0 % 2 == 0 ? "blue" : "white" })
    }

    @MainActor
    func test_DR10_dashedBorder() throws {
        var style = DiagramStyle(nodeStrokeColor: Pixels.blue, nodeStrokeWidth: 4, groupStrokeColor: Pixels.blue, groupStrokeWidth: 4, groupCornerRadius: 0)
        let child = box("child", CGRect(x: 90, y: 90, width: 5, height: 5))
        let boxes = [
            box("solid", CGRect(x: 0, y: 10, width: 100, height: 20)), box("dashed", CGRect(x: 0, y: 40, width: 100, height: 20)),
            box("group", CGRect(x: 0, y: 70, width: 100, height: 30), children: [child]),
            box("solidGroup", CGRect(x: 0, y: 110, width: 100, height: 30), children: [child]),
        ]
        style.nodeStyles["dashed"] = NodeStyleOverride(strokePattern: .dashed(lengths: [10, 10]))
        style.nodeStyles["solidGroup"] = NodeStyleOverride(strokePattern: .solid)
        let pixels = try picture(boxes, [], style, width: 100, height: 150)
        func colors(_ y: Int) -> Set<String> { Set((4..<96).map { pixels[$0, y] == "blue" ? "blue" : "gap" }) }
        XCTAssertEqual(colors(10), ["blue"], "box")
        XCTAssertEqual(colors(40), ["blue", "gap"], "dashed box")
        XCTAssertEqual(colors(70), ["blue", "gap"], "group")
        XCTAssertEqual(colors(110), ["blue"], "solid group")
    }

    // MARK: - Heads

    /// The box is drawn above its arrows. What reaches into it cannot be seen.
    @MainActor
    func test_DR11_headsEndInFrontOfTheBox() throws {
        for style in [ArrowStyle.none, .arrow, .openArrow, .diamond, .circle, .cross] {
            for turn in 0..<12 {
                let angle = Double(turn) * .pi / 6
                let way = (x: cos(angle), y: sin(angle))
                let look = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 5, arrowStyle: style, arrowSize: 24)
                let pixels = try picture([], [line("e", [(100 - 90 * way.x, 100 - 90 * way.y), (100, 100)])], look)
                let spots = pixels.drawn().map { spot in
                    (along: (spot.x - 100) * way.x + (spot.y - 100) * way.y, beside: abs((spot.y - 100) * way.x - (spot.x - 100) * way.y))
                }
                let name = "\(style) \(turn)"
                XCTAssertLessThan(spots.map(\.along).max()!, 1, name)
                XCTAssertLessThan(spots.map(\.along).min()!, -88, name)
                // The line does not stick out beside the tip of the head
                if [.arrow, .openArrow, .diamond].contains(style) {
                    let slope = style == .diamond ? 2.0 / 3 : 0.5
                    XCTAssertLessThan(spots.map { $0.beside + min($0.along, 0) * slope }.max()!, 1.6, name)
                    XCTAssertGreaterThan(spots.map(\.along).max()!, -2, name)
                }
                if style == .circle { XCTAssertGreaterThan(spots.map(\.along).max()!, -2, name) }
            }
        }
    }

    @MainActor
    func test_DR11_circleAndCross() throws {
        let lines = [line("circle", [(0, 50), (150, 50)]), line("cross", [(0, 150), (150, 150)])]
        var style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 2, arrowSize: 40)
        style.edgeStyles["circle"] = EdgeStyleOverride(arrowStyle: .circle)
        style.edgeStyles["cross"] = EdgeStyleOverride(arrowStyle: .cross)
        let pixels = try picture([], lines, style)
        XCTAssertEqual([(130, 50), (130, 35), (130, 65), (115, 50), (147, 50)].map { pixels[$0.0, $0.1] }, Array(repeating: "blue", count: 5))
        XCTAssertEqual([(145, 35), (115, 35), (130, 25)].map { pixels[$0.0, $0.1] }, Array(repeating: "white", count: 3))
        XCTAssertEqual((0..<150).filter { pixels[$0, 150] != "blue" }, [], "the line goes on to the box")

        let cross = pixels.drawn(in: CGRect(x: 80, y: 110, width: 70, height: 80)).filter { abs($0.y - 150) > 3 }
        guard !cross.isEmpty else { return XCTFail("no cross") }
        let middle = (x: (cross.map(\.x).min()! + cross.map(\.x).max()!) / 2, y: (cross.map(\.y).min()! + cross.map(\.y).max()!) / 2)
        XCTAssertEqual(middle.y, 150, accuracy: 1)
        XCTAssertTrue(cross.allSatisfy { abs(abs($0.x - middle.x) - abs($0.y - middle.y)) < 3 }, "only the two bars")
        XCTAssertEqual(Set(cross.map { ($0.x < middle.x ? 1 : 0) + ($0.y < middle.y ? 2 : 0) }).count, 4, "four arms")
        XCTAssertLessThan(cross.map(\.x).max()!, 148)
    }

    @MainActor
    func test_DR11_headsAtBothEnds() throws {
        var style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 2, arrowStyle: .none, arrowSize: 20)
        style.edgeStyles["both"] = EdgeStyleOverride(arrowStyle: .arrow, sourceArrowStyle: .diamond)
        style.edgeStyles["source"] = EdgeStyleOverride(sourceArrowStyle: .arrow)
        let pixels = try picture([], [line("both", [(20, 50), (180, 50)]), line("source", [(20, 150), (180, 150)])], style)
        // How high the line is at some places: at its start, in its middle and at its end
        func heights(_ y: Double) -> [Double] {
            [37.0, 100, 163].map { x in Double(pixels.drawn(in: CGRect(x: x, y: y - 20, width: 1, height: 40)).count) }
        }
        XCTAssertEqual(heights(50)[1], 2)
        XCTAssertEqual(heights(150)[1], 2)
        XCTAssertGreaterThan(heights(50)[0], 14, "diamond at the start")
        XCTAssertGreaterThan(heights(50)[2], 14, "arrow at the end")
        XCTAssertGreaterThan(heights(150)[0], 14, "arrow at the start")
        XCTAssertEqual(heights(150)[2], 2, "no head at the end")
    }

    /// The last piece of a line can be shorter than its head.
    @MainActor
    func test_DR11_headOnAShortEnd() throws {
        for mode in [EdgeCurveMode.straight, .roundedCorners, .spline] {
            for length in [0.5, 5, 10, 20] {
                let style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, arrowSize: 10, edgeCurveMode: mode)
                let pixels = try picture([], [line("e", [(20, 100), (100, 100), (100, 100 + length)])], style)
                XCTAssertTrue((85..<115).contains { pixels[40, $0] == "blue" }, "\(mode) \(length)")
                XCTAssertLessThan(pixels.drawn().map(\.y).max()!, 101 + max(length, 2), "\(mode) \(length)")
            }
            // Heads at both ends, without room for a line
            for length in [0.5, 5, 10, 20] {
                var style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, arrowSize: 10, edgeCurveMode: mode)
                style.edgeStyles["e"] = EdgeStyleOverride(sourceArrowStyle: .arrow)
                let both = try picture([], [line("e", [(100, 100), (100, 100 + length)])], style).drawn()
                XCTAssertGreaterThanOrEqual(both.map(\.y).max()! - both.map(\.y).min()!, min(length, 9), "\(mode) \(length)")
                XCTAssertTrue(both.allSatisfy { (100 - 10.6...100 + length + 10.6).contains($0.y) }, "\(mode) \(length)")
            }
            // Only the head is left
            let style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, arrowSize: 10, edgeCurveMode: mode)
            let short = try picture([], [line("e", [(100, 94), (100, 100)])], style).drawn()
            XCTAssertFalse(short.isEmpty, "\(mode)")
            XCTAssertLessThan(short.map(\.y).max()!, 100.6, "\(mode)")
        }
    }

    // MARK: - Boxes

    /// The border goes all the way round, and the lines inside are where they belong.
    @MainActor
    func test_DR12_bordersAndLinesInside() throws {
        let rect = CGRect(x: 20, y: 20, width: 160, height: 100)
        let style = DiagramStyle(nodeFillColor: Pixels.green, nodeStrokeColor: Pixels.blue, nodeStrokeWidth: 4)
        for shape in allShapes {
            let pixels = try picture([box("a", rect, shape)], [], style, height: 140)
            for step in 0..<72 {
                let angle = (Double(step) + 0.5) * .pi / 36
                let border = shape.geometry.intersect(
                    center: Point(x: rect.midX, y: rect.midY), size: Size(width: rect.width, height: rect.height),
                    outsidePoint: Point(x: rect.midX + cos(angle) * 300, y: rect.midY + sin(angle) * 300)
                )
                XCTAssertEqual(pixels[Int(border.x), Int(border.y)], "blue", "\(shape) \(step)")
            }
        }
        let subroutine = try picture([box("a", rect, .subroutine)], [], style, height: 140)
        for y in [30, 70, 110] {
            XCTAssertEqual([25, 36, 45, 100, 155, 164, 175].map { subroutine[$0, y] }, ["green", "blue", "green", "green", "green", "blue", "green"], "\(y)")
        }
    }

    @MainActor
    func test_DR12_innerCircleOfItsOwnColour() throws {
        var style = DiagramStyle(nodeFillColor: Pixels.green, nodeStrokeColor: Pixels.blue)
        style.nodeStyles["end"] = NodeStyleOverride(innerFillColor: Pixels.red)
        let boxes = [box("end", CGRect(x: 10, y: 10, width: 60, height: 60), .doubleCircle), box("plain", CGRect(x: 110, y: 10, width: 60, height: 60), .doubleCircle)]
        let pixels = try picture(boxes, [], style, width: 180, height: 80)
        XCTAssertEqual([pixels[40, 40], pixels[15, 40]], ["red", "red"])
        XCTAssertEqual([pixels[140, 40], pixels[115, 40]], ["green", "green"])

        // Other shapes have no inner circle.
        for shape in allShapes where shape != .doubleCircle {
            let pixels = try picture([box("end", CGRect(x: 10, y: 10, width: 160, height: 60), shape)], [], style, width: 180, height: 80)
            XCTAssertFalse((0..<180).contains { x in (0..<80).contains { pixels[x, $0] == "red" } }, "\(shape)")
        }
    }

    // MARK: - Texts

    /// The lines of a text from the top, each with its left and right end.
    private func rows(_ pixels: Pixels, in part: CGRect) -> [(top: Double, left: Double, right: Double)] {
        var rows: [(top: Double, left: Double, right: Double)] = []
        var last = -Double.infinity
        for (y, spots) in Dictionary(grouping: pixels.drawn(in: part), by: \.y).sorted(by: { $0.key < $1.key }) {
            let ends = (spots.map(\.x).min()!, spots.map(\.x).max()!)
            if y - last > 1.5 { rows.append((y, ends.0, ends.1)) }
            rows[rows.count - 1].left = min(rows[rows.count - 1].left, ends.0)
            rows[rows.count - 1].right = max(rows[rows.count - 1].right, ends.1)
            last = y
        }
        return rows
    }

    @MainActor
    func test_DR13_linesOfATextAreCentred() throws {
        let text = "HHHHHHHHHH\nH\nHHHHH"
        let clear = Color(red: 1, green: 1, blue: 1)
        let style = DiagramStyle(nodeStrokeColor: clear, edgeStrokeColor: clear, arrowStyle: .none, groupFillColor: clear, groupStrokeColor: clear)
        var edge = line("e", [(0, 0), (0, 1)])
        edge.label = PositionedLabel(x: 100, y: 100, width: 90, height: 50)
        let child = box("child", CGRect(x: 95, y: 180, width: 10, height: 10))
        let pictures = [
            "box": try picture([box("n", CGRect(x: 20, y: 50, width: 160, height: 100))], [], style, texts: ["n": text]),
            "arrow": try picture([], [edge], style, edgeTexts: ["e": text]),
            "group": try picture([box("n", CGRect(x: 20, y: 10, width: 160, height: 190), children: [child])], [], style, texts: ["n": text]),
        ]
        for (name, pixels) in pictures {
            let rows = rows(pixels, in: CGRect(x: 0, y: 0, width: 200, height: 200))
            XCTAssertEqual(rows.count, 3, name)
            for row in rows { XCTAssertEqual((row.left + row.right) / 2, 100, accuracy: 1.1, name) }
            guard rows.count == 3 else { continue }
            XCTAssertGreaterThan(rows[0].right - rows[0].left, 3 * (rows[1].right - rows[1].left), name)
            XCTAssertEqual(rows[1].top - rows[0].top, rows[2].top - rows[1].top, accuracy: 1, name)
            if name != "group" { XCTAssertEqual(rows[1].top + 5, 100, accuracy: 2, name) }
        }
    }

    /// The lid of a cylinder and the notch of a flag take some of the room.
    @MainActor
    func test_DR14_textStandsInTheFreePartOfItsShape() throws {
        let clear = Color(red: 1, green: 1, blue: 1)
        let style = DiagramStyle(nodeStrokeColor: clear)
        let middles: [(NodeShape, CGPoint)] = [
            (.rectangle, CGPoint(x: 100, y: 100)), (.cylindrical, CGPoint(x: 100, y: 105)), (.asymmetric, CGPoint(x: 109, y: 100)),
            (.doubleCircle, CGPoint(x: 100, y: 100)),
        ]
        for (shape, middle) in middles {
            let node = box("n", CGRect(x: 40, y: 50, width: 120, height: 100), shape)
            let row = rows(try picture([node], [], style, texts: ["n": "HHHH"]), in: CGRect(x: 0, y: 0, width: 200, height: 200))
            XCTAssertEqual(row.count, 1, "\(shape)")
            XCTAssertEqual((row[0].left + row[0].right) / 2, middle.x, accuracy: 1.1, "\(shape)")
            XCTAssertEqual(row[0].top + 5, middle.y, accuracy: 1.6, "\(shape)")
        }
    }

    @MainActor
    func test_DR13_emptyLineKeepsItsPlace() throws {
        let style = DiagramStyle(nodeStrokeColor: Color(red: 1, green: 1, blue: 1))
        let node = box("n", CGRect(x: 20, y: 20, width: 160, height: 160))
        let whole = rows(try picture([node], [], style, texts: ["n": "H\nH\nH"]), in: CGRect(x: 0, y: 0, width: 200, height: 200))
        let gap = rows(try picture([node], [], style, texts: ["n": "H\n\nH"]), in: CGRect(x: 0, y: 0, width: 200, height: 200))
        XCTAssertEqual(gap.map(\.top), [whole.first, whole.last].map { $0?.top })
    }

    /// The title begins at the same place, however many lines it has.
    @MainActor
    func test_DR13_titleOfAGroupBeginsAtTheTop() throws {
        let clear = Color(red: 1, green: 1, blue: 1)
        let style = DiagramStyle(nodeStrokeColor: clear, groupFillColor: clear, groupStrokeColor: clear)
        let group = box("n", CGRect(x: 20, y: 10, width: 160, height: 190), children: [box("child", CGRect(x: 95, y: 180, width: 10, height: 10))])
        let tops = try ["H", "H\nH", "H\nH\nH"].map { text in
            rows(try picture([group], [], style, texts: ["n": text]), in: CGRect(x: 0, y: 0, width: 200, height: 200)).first?.top
        }
        XCTAssertEqual(tops, [tops[0], tops[0], tops[0]])
        XCTAssertNotNil(tops[0])
    }
}
