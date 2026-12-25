import LayoutEngine
import ParserTestUtilities
import SwiftUI
import XCTest
@testable import DiagramRenderer

private let allArrowStyles: [ArrowStyle] = [
    .none, .arrow, .openArrow, .diamond, .circle, .cross, .hollowArrow, .hollowDiamond, .hollowCircle, .one, .zeroOrOne, .oneOrMore, .zeroOrMore
]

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
        edgeTexts: [String: String] = [:], sourceTexts: [String: String] = [:], targetTexts: [String: String] = [:], width: Int = 200, height: Int = 200
    ) throws -> Pixels {
        let result = LayoutResult(nodes: nodes, edges: edges, size: Size(width: Double(width), height: Double(height)))
        let view = DiagramView(
            result: result, style: style, nodeLabels: texts, edgeLabels: edgeTexts, sourceLabels: sourceTexts, targetLabels: targetTexts
        )
        return try Pixels(view, width: width, height: height)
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
        for style in allArrowStyles {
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
                if [.arrow, .openArrow, .diamond, .hollowArrow, .hollowDiamond].contains(style) {
                    let slope = [.diamond, .hollowDiamond].contains(style) ? 2.0 / 3 : 0.5
                    XCTAssertLessThan(spots.map { $0.beside + min($0.along, 0) * slope }.max()!, 1.6, name)
                }
                XCTAssertGreaterThan(spots.map(\.along).max()!, -2, name)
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

    /// Where blue begins and ends along a row or a column of the picture.
    private func runs(_ colors: [String]) -> [ClosedRange<Int>] {
        var runs: [ClosedRange<Int>] = []
        for (place, color) in colors.enumerated() where color == "blue" {
            if let last = runs.last, last.upperBound == place - 1 { runs[runs.count - 1] = last.lowerBound...place } else { runs.append(place...place) }
        }
        return runs
    }

    /// The border is as wide as the line, and the line ends at the back of the head.
    @MainActor
    func test_DR15_hollowHeads() throws {
        for (style, length, height) in [(ArrowStyle.hollowArrow, 60, 40), (.hollowDiamond, 60, 40), (.hollowCircle, 40, 40)] {
            for pattern in [GroupStrokePattern.solid, .dashed(lengths: [7, 3])] {
                var look = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, arrowStyle: style, arrowSize: 40)
                look.edgeStyles["e"] = EdgeStyleOverride(strokePattern: pattern)
                let pixels = try picture([], [line("e", [(0, 100), (150, 100)])], look)
                let level = runs((60..<200).map { pixels[$0, 100] }), name = "\(style) \(pattern)"
                // The last run is the tip. The one before is the back, together with the line if that is solid.
                guard level.count >= 2 else { return XCTFail("\(name) \(level)") }
                XCTAssertEqual(Double(level.last!.upperBound + 60), 149, accuracy: 1.5, name)
                let back = level[level.count - 2]
                XCTAssertEqual(Double(back.upperBound + 60), Double(150 - length) + (style == .hollowDiamond ? 7 : 4), accuracy: 1.5, name)
                // Straight up through the middle: border, nothing, border
                let middle = 150 - (style == .hollowArrow ? 40 : length / 2), upright = runs((0..<200).map { pixels[middle, $0] })
                XCTAssertEqual(upright.count, 2, name)
                XCTAssertEqual(Double(upright.last!.upperBound - upright[0].lowerBound + 1), Double(height), accuracy: 1.5, name)
                XCTAssertTrue(upright.allSatisfy { (3...6).contains($0.count) }, "\(name) \(upright)")
            }
        }
    }

    /// A thick line leaves something of the inside.
    @MainActor
    func test_DR15_hollowHeadsOfThickLines() throws {
        for (style, middle) in [(ArrowStyle.hollowArrow, 112), (.hollowDiamond, 120), (.hollowCircle, 130)] {
            let look = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 60, arrowStyle: style, arrowSize: 40)
            let pixels = try picture([], [line("e", [(0, 100), (150, 100)])], look)
            XCTAssertEqual(pixels[middle, 100], "white", "\(style)")
        }
    }

    /// The ends of a line in an ER diagram, from the box: bars or three toes, then a circle or a bar.
    @MainActor
    func test_DR15_endsOfERLines() throws {
        // How many lines there are at the box, how often the row beside the line meets something, and where the line has a gap
        let looks: [(ArrowStyle, toes: Int, beside: Int, gap: Int?)] = [
            (.one, 1, 2, nil), (.zeroOrOne, 1, 3, 100), (.oneOrMore, 3, 2, nil), (.zeroOrMore, 3, 3, 95)
        ]
        for (style, toes, beside, gap) in looks {
            for pattern in [GroupStrokePattern.solid, .dashed(lengths: [7, 3])] {
                var look = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 2, arrowStyle: .none, arrowSize: 40)
                look.edgeStyles["e"] = EdgeStyleOverride(arrowStyle: style, strokePattern: pattern)
                let pixels = try picture([], [line("e", [(0, 100), (150, 100)])], look), name = "\(style) \(pattern)"
                XCTAssertEqual(runs((0..<200).map { pixels[148, $0] }).count, toes, name)
                XCTAssertEqual(runs((70..<150).map { pixels[$0, 110] }).count, beside, name)
                XCTAssertEqual(runs((70..<150).map { pixels[$0, 90] }).count, beside, "\(name) on the other side")
                // The line itself: solid from the box to the circle or to the last bar
                let level = (0..<150).map { pixels[$0, 100] }
                if let gap {
                    XCTAssertEqual(level[gap], "white", name)
                    XCTAssertEqual(Set(level[(gap + 18)...]), ["blue"], name)
                } else {
                    XCTAssertEqual(Set(level[(style == .one ? 112 : 96)...]), ["blue"], name)
                }
                XCTAssertEqual(level[..<70].contains("white"), pattern != .solid, name)
            }
        }
    }

    /// The marks stay in front of the last bend of a line, and leave room for the texts beside it.
    @MainActor
    func test_DR15_sizeOfTheMarks() throws {
        for style in allArrowStyles where style != .none {
            let look = DiagramStyle(edgeStrokeColor: Pixels.blue, arrowStyle: style)
            let plain = DiagramStyle(edgeStrokeColor: Pixels.blue, arrowStyle: .none)
            let edge = line("e", [(100, 20), (100, 180)])
            let mark = Set(try picture([], [edge], look).drawn().map { [$0.x, $0.y] }).subtracting(try picture([], [edge], plain).drawn().map { [$0.x, $0.y] })
            XCTAssertFalse(mark.isEmpty, "\(style)")
            XCTAssertTrue(mark.allSatisfy { $0[1] > 164 && abs($0[0] - 100) < 7.5 }, "\(style)")
        }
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
            let rows = pixels.rows()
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
            let row = try picture([node], [], style, texts: ["n": "HHHH"]).rows()
            XCTAssertEqual(row.count, 1, "\(shape)")
            XCTAssertEqual((row[0].left + row[0].right) / 2, middle.x, accuracy: 1.1, "\(shape)")
            XCTAssertEqual(row[0].top + 5, middle.y, accuracy: 1.6, "\(shape)")
        }
    }

    /// A person stands above the text. Around both there is a box without a border, so the text is readable on any background.
    @MainActor
    func test_DR14_personAboveItsText() throws {
        let style = DiagramStyle(nodeFillColor: Pixels.green, nodeStrokeColor: Pixels.blue, nodeStrokeWidth: 2)
        let node = box("n", CGRect(x: 40, y: 50, width: 120, height: 100), .person)
        func ends(_ pixels: Pixels, _ colors: [String]) -> (top: Double, bottom: Double) {
            let places = pixels.drawn().filter { colors.contains(pixels[Int($0.x), Int($0.y)]) }.map(\.y)
            return (places.min() ?? .nan, places.max() ?? .nan)
        }
        let alone = try picture([node], [], style)
        XCTAssertEqual(ends(alone, ["blue"]).top, 50, accuracy: 1.6)
        XCTAssertEqual(ends(alone, ["blue"]).bottom, 150, accuracy: 1.6)
        XCTAssertEqual(alone[100, 100], "blue", "the body")
        for (x, y) in [(100, 68), (42, 52), (157, 52), (42, 147), (157, 147), (41, 100)] { XCTAssertEqual(alone[x, y], "green", "\(x) \(y)") }
        for (x, y) in [(38, 100), (161, 100), (45, 48), (45, 152)] { XCTAssertEqual(alone[x, y], "white", "\(x) \(y)") }

        let pixels = try picture([node], [], style, texts: ["n": "HHHH\nHHHH"]), rows = pixels.rows(color: "black")
        let lineHeight = TextSize.of("H", fontSize: style.nodeFontSize).height, gap = style.nodeFontSize / 4
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].top + 5, 150 - gap - 1.5 * lineHeight, accuracy: 1.6)
        XCTAssertEqual(rows[1].top + 5, 150 - gap - 0.5 * lineHeight, accuracy: 1.6)
        XCTAssertEqual((rows[1].left + rows[1].right) / 2, 100, accuracy: 1.1)
        XCTAssertEqual(ends(pixels, ["blue"]).top, 50 + gap, accuracy: 1.6)
        XCTAssertEqual(ends(pixels, ["blue"]).bottom, 150 - 2 * gap - 2 * lineHeight, accuracy: 1.6)

        // In a box that has no room for a figure, there is only the text.
        let low = try picture([box("n", CGRect(x: 40, y: 50, width: 120, height: 14), .person)], [], style, texts: ["n": "HHHH"])
        XCTAssertEqual(low.rows(color: "black").count, 1)
        XCTAssertFalse(ends(low, ["blue"]).bottom - ends(low, ["blue"]).top > 4)
    }

    /// Such as "1" and "0..*"
    @MainActor
    func test_DR16_textsAtBothEndsOfAnArrow() throws {
        let clear = Color(red: 1, green: 1, blue: 1)
        let style = DiagramStyle(edgeStrokeColor: clear, arrowStyle: .none)
        var edge = line("e", [(0, 0), (0, 1)])
        edge.sourceLabel = PositionedLabel(x: 40, y: 30, width: 10, height: 15)
        edge.label = PositionedLabel(x: 100, y: 100, width: 50, height: 15)
        edge.targetLabel = PositionedLabel(x: 160, y: 170, width: 30, height: 15)
        var bare = edge
        bare.id = "bare"
        let pixels = try picture([], [edge, bare], style, edgeTexts: ["e": "HHHH"], sourceTexts: ["e": "H"], targetTexts: ["e": "HH"])
        let rows = pixels.rows()
        guard rows.count == 3 else { return XCTFail("\(rows)") }
        for (row, middle) in zip(rows, [(40.0, 30.0), (100, 100), (160, 170)]) {
            XCTAssertEqual((row.left + row.right) / 2, middle.0, accuracy: 1.1)
            XCTAssertEqual(row.top + 5, middle.1, accuracy: 2)
        }
        XCTAssertLessThan(rows[0].right - rows[0].left, rows[2].right - rows[2].left)
        XCTAssertLessThan(rows[2].right - rows[2].left, rows[1].right - rows[1].left)
    }

    /// The text in the middle hides its line, with a margin around it. The texts at the ends stand beside the line and have none.
    @MainActor
    func test_DR16_backgroundOfTheTexts() throws {
        let style = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeStrokeWidth: 4, edgeLabelBackground: Pixels.green, arrowStyle: .none)
        var edge = line("e", [(100, 0), (100, 200)])
        edge.sourceLabel = PositionedLabel(x: 40, y: 30, width: 20, height: 16)
        edge.label = PositionedLabel(x: 100, y: 100, width: 50, height: 16)
        edge.targetLabel = PositionedLabel(x: 160, y: 170, width: 30, height: 16)
        let pixels = try picture([], [edge], style, edgeTexts: ["e": "H"], sourceTexts: ["e": "H"], targetTexts: ["e": "H"])
        for (part, area) in [
            (CGRect(x: 0, y: 0, width: 80, height: 60), CGRect(x: 30, y: 22, width: 20, height: 16)),
            (CGRect(x: 0, y: 60, width: 200, height: 80), CGRect(x: 71, y: 90, width: 58, height: 20)),
            (CGRect(x: 120, y: 140, width: 80, height: 60), CGRect(x: 145, y: 162, width: 30, height: 16)),
        ] {
            let green = pixels.drawn(in: part).filter { pixels[Int($0.x), Int($0.y)] == "green" }
            XCTAssertEqual(green.reduce(CGRect.null) { $0.union(CGRect(x: $1.x - 0.5, y: $1.y - 0.5, width: 1, height: 1)) }, area)
        }
        XCTAssertEqual([88, 91, 108, 111].map { pixels[100, $0] }, ["blue", "green", "green", "blue"])
    }

    /// A text at an end stands close to the head there, and its background hides nothing of it.
    @MainActor
    func test_DR16_textsAtTheEndsLeaveTheHeadsAlone() throws {
        for style in allArrowStyles where style != .none {
            var look = DiagramStyle(edgeStrokeColor: Pixels.blue, edgeLabelBackground: .white, arrowStyle: style)
            look.edgeStyles["e"] = EdgeStyleOverride(sourceArrowStyle: style)
            var edge = line("e", [(100, 20), (100, 180)])
            let heads = CGRect(x: 90, y: 0, width: 17, height: 200), plain = try picture([], [edge], look).drawn(in: heads)
            edge.sourceLabel = PositionedLabel(x: 123, y: 31.5, width: 30, height: 15)
            edge.targetLabel = PositionedLabel(x: 123, y: 168.5, width: 30, height: 15)
            let withTexts = try picture([], [edge], look, sourceTexts: ["e": "HHH"], targetTexts: ["e": "HHH"])
            XCTAssertEqual(withTexts.drawn(in: heads), plain, "\(style)")
            XCTAssertFalse(withTexts.drawn(in: CGRect(x: 108, y: 0, width: 92, height: 200)).isEmpty, "\(style)")
        }
    }

    @MainActor
    func test_DR13_emptyLineKeepsItsPlace() throws {
        let style = DiagramStyle(nodeStrokeColor: Color(red: 1, green: 1, blue: 1))
        let node = box("n", CGRect(x: 20, y: 20, width: 160, height: 160))
        let whole = try picture([node], [], style, texts: ["n": "H\nH\nH"]).rows()
        let gap = try picture([node], [], style, texts: ["n": "H\n\nH"]).rows()
        XCTAssertEqual(gap.map(\.top), [whole.first, whole.last].map { $0?.top })
    }

    /// The title begins at the same place, however many lines it has.
    @MainActor
    func test_DR13_titleOfAGroupBeginsAtTheTop() throws {
        let clear = Color(red: 1, green: 1, blue: 1)
        let style = DiagramStyle(nodeStrokeColor: clear, groupFillColor: clear, groupStrokeColor: clear)
        let group = box("n", CGRect(x: 20, y: 10, width: 160, height: 190), children: [box("child", CGRect(x: 95, y: 180, width: 10, height: 10))])
        let tops = try ["H", "H\nH", "H\nH\nH"].map { text in
            try picture([group], [], style, texts: ["n": text]).rows().first?.top
        }
        XCTAssertEqual(tops, [tops[0], tops[0], tops[0]])
        XCTAssertNotNil(tops[0])
    }
}
