import XCTest
@testable import LayoutEngine

/// What a picture of a graph without groups must show.
final class LayeredPictureTests: XCTestCase {

    private let diamond = ["A>B", "A>C", "B>D", "C>D"].map { arrow($0) }

    // MARK: Boxes

    func test_branchesThatJoinAgainLieSideBySide() {
        let picture = draw([box("A"), box("B"), box("C"), box("D")], diamond)
        XCTAssertEqual(picture.problems, [])
        let middle = (picture.frame("B").midX + picture.frame("C").midX) / 2
        XCTAssertEqual(picture.frame("A").midX, middle, accuracy: 0.01)
        XCTAssertEqual(picture.frame("D").midX, middle, accuracy: 0.01)
    }

    func test_twoSourcesOfOneBoxLieSideBySide() {
        XCTAssertEqual(draw([box("A"), box("B"), box("C")], [arrow("A>C"), arrow("B>C")]).problems, [])
    }

    func test_boxesFollowTheOrderOfTheText() {
        let names = ["B", "C", "D", "E", "F"]
        let picture = draw(([box("A")] + names.map { box($0) }), names.map { arrow("A>\($0)") })
        XCTAssertEqual(names.sorted { picture.frame($0).minX < picture.frame($1).minX }, names)
    }

    func test_theSameGraphGivesTheSamePicture() {
        var dice = Dice(state: 1)
        let nodes = (0..<12).map { dice.box("n\($0)") }
        let graph = LayoutGraph(nodes: nodes, edges: dice.arrows(18, between: nodes.map(\.id)), options: .default)
        let first = LayoutEngine().layout(graph)
        // The order in a dictionary depends on its place in memory. The ones kept here make each round use another place.
        var kept: [[String: Int]] = []
        for round in 0..<20 {
            for _ in 0...round { kept.append(Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, round) })) }
            XCTAssertEqual(LayoutEngine().layout(graph), first)
        }
    }

    func test_repeatedIdCountsOnce() {
        let picture = draw([box("A"), box("B", 80), box("B", 200)], [arrow("A>B")])
        XCTAssertEqual(picture.ids, ["A", "B"])
        XCTAssertEqual(picture.frame("B").width, 80)
        XCTAssertEqual(picture.problems, [])
    }

    func test_boxWithoutIncomingArrowsSitsAboveItsTarget() {
        let picture = draw(["A", "B", "C", "X"].map { box($0) }, ["A>B", "B>C", "X>C"].map { arrow($0) })
        XCTAssertEqual(picture.frame("X").minY, picture.frame("B").minY, accuracy: 0.01)
    }

    // MARK: Arrows

    func test_arrowThatSkipsALayerPassesBesideTheBoxes() {
        for strategy in [LayeredOptions.NodePlacementStrategy.brandesKoepf, .simple] {
            let picture = draw(
                ["A", "B", "C", "D"].map { box($0) }, ["A>B", "B>C", "C>D", "A>D"].map { arrow($0) },
                LayoutOptions(layeredOptions: LayeredOptions(nodePlacement: strategy))
            )
            XCTAssertEqual(picture.problems, [], "\(strategy)")
        }
    }

    func test_tallBoxIsNotCrossed() {
        let picture = draw(
            [box("A"), box("Short", 80, 40), box("Tall", 120, 300), box("Other", 80, 40), box("D")],
            ["A>Short", "A>Tall", "A>Other", "Short>D", "Tall>D", "Other>D"].map { arrow($0) }
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowsWithDifferentEndsDoNotShareALine() {
        // Two pairs that cross: without tracks, both bends lie on one line and A seems to lead to both.
        let picture = draw(
            ["A", "B", "C", "D", "E", "F"].map { box($0) },
            ["A>D", "B>C", "A>E", "B>F", "C>F", "D>E"].map { arrow($0) }
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowBackMeetsTheBoxBesideTheArrowForward() {
        let picture = draw(["A", "B", "C"].map { box($0) }, ["A>B", "B>C", "C>A"].map { arrow($0) })
        XCTAssertEqual(picture.problems, [])
        let leaves = picture.line("A>B").first!, enters = picture.line("C>A").last!
        XCTAssertEqual(leaves.y, picture.frame("A").maxY, accuracy: 0.01)
        XCTAssertEqual(enters.y, picture.frame("A").maxY, accuracy: 0.01)
        XCTAssertGreaterThan(abs(leaves.x - enters.x), 10)
    }

    func test_twoWayArrowsRunSideBySide() {
        let picture = draw([box("A"), box("B")], [arrow("A>B"), arrow("B>A")])
        XCTAssertEqual(picture.problems, [])
        let down = picture.line("A>B"), up = picture.line("B>A")
        XCTAssertEqual(down.count, 2)
        XCTAssertEqual(up.count, 2)
        XCTAssertEqual(abs(down[0].x - up[0].x), 10, accuracy: 0.01)
        XCTAssertLessThan(down[0].y, down[1].y)
        XCTAssertGreaterThan(up[0].y, up[1].y)
    }

    func test_linesOfOneBoxDoNotCrossBesideIt() {
        let picture = draw(
            ["Ready", "Start", "Repair"].map { box($0) },
            [
                arrow("Ready>Start", label: LabelSize(width: 160, height: 16)), arrow("Ready>Repair", label: LabelSize(width: 14, height: 16)),
                arrow("Repair>Ready", label: LabelSize(width: 63, height: 16))
            ]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings("Ready>Start", "Ready>Repair"), 0)
        // The way to Repair leads straight down to its text, and the one to Start leaves on its left.
        XCTAssertEqual(picture.line("Ready>Repair")[0].x, picture.text("Ready>Repair").midX, accuracy: 0.01)
        XCTAssertLessThan(picture.line("Ready>Start")[0].x, picture.line("Ready>Repair")[0].x)
    }

    func test_smallGraphsHaveNoCrossings() {
        let graphs = [
            // The ends at A have to follow the order of the other ends.
            ["A>C", "B>A", "C>B"],
            // The rows have to be sorted from below too: only then the text stands on the right side.
            ["A>B", "A>C", "B>A*"],
            // B and C stand equally well on both sides at first.
            ["A>B", "A>C", "D>B*"],
            // The horizontal parts have to follow each other in the right order.
            ["A>B", "A>C", "A>C*"]
        ]
        for arrows in graphs {
            let picture = draw(texts: arrows)
            XCTAssertEqual(picture.problems, [], "\(arrows)")
            XCTAssertEqual(picture.crossings(among: arrows.indices.map { "\($0)" }), 0, "\(arrows)")
        }
    }

    func test_arrowsOfOneBoxShareTheirHorizontalLine() {
        let arrows = ["A>B", "A>C", "A>D", "A>E"]
        let picture = draw(texts: arrows)
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(Set(arrows.indices.map { picture.line("\($0)")[1].y }).count, 1)
    }

    // MARK: Arrows of different kinds

    private func distance(_ a: Point, _ b: Point) -> Double { a.distance(to: b) }

    func test_arrowsOfDifferentKindsMeetABoxSideBySide() {
        for routing in [EdgeRouting.orthogonal, .polyline] {
            for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
                func picture(_ arrows: [LayoutEdge]) -> Picture {
                    let picture = draw(["A", "B", "C", "D"].map { box($0, 60, 60) }, arrows, LayoutOptions(direction: direction, edgeRouting: routing))
                    XCTAssertEqual(picture.problems, [], "\(direction) \(routing)")
                    return picture
                }
                for (first, second) in [(nil, "cross"), ("circle", "cross")] as [(String?, String?)] {
                    var ends = picture([arrow("A>C", to: first), arrow("B>C", to: second)])
                    XCTAssertGreaterThan(distance(ends.line("A>C").last!, ends.line("B>C").last!), 8.9, "\(direction) \(routing)")
                    ends = picture([arrow("A>C", from: first), arrow("A>D", from: second)])
                    XCTAssertGreaterThan(distance(ends.line("A>C").first!, ends.line("A>D").first!), 8.9, "\(direction) \(routing)")
                }
                let same = picture([arrow("A>C", from: "x", to: "cross"), arrow("B>C", to: "cross")])
                XCTAssertEqual(distance(same.line("A>C").last!, same.line("B>C").last!), 0, accuracy: 1e-6, "\(direction) \(routing)")
            }
        }
    }

    /// They may have heads. So they keep their distance even where a line could be straight if it came closer to the next one.
    func test_arrowsOfDifferentKindsKeepTheirDistance() {
        let arrows = [arrow("A>B", from: "w"), arrow("A>C", from: "x"), arrow("A>D", from: "y"), arrow("A>E", from: "z")]
        for width in stride(from: 60.0, through: 120, by: 2) {
            let picture = draw([box("A", width)] + ["B", "C", "D", "E"].map { box($0) }, arrows)
            XCTAssertEqual(picture.problems, [], "\(width)")
            let places = arrows.map { picture.line($0.id).first!.x }
            XCTAssertGreaterThan(zip(places.dropFirst(), places).map { $0 - $1 }.min()!, 8.9, "\(width)")
        }
    }

    /// Lines that do not meet a box together stand as far to the one side of the middle as to the other.
    func test_linesSideBySideStandAroundTheMiddle() {
        let text = LabelSize(width: 20, height: 15)
        for direction in [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft] {
            /// Where the arrows meet A, from the middle of its side
            func places(_ arrows: [LayoutEdge]) -> [Double] {
                let picture = draw([box("A", 160, 160), box("B", 200, 200), box("C", 200, 200)], arrows, LayoutOptions(direction: direction))
                XCTAssertEqual(picture.problems, [], "\(direction)")
                return arrows.map { edge in
                    let end = edge.source == "A" ? picture.line(edge.id).first! : picture.line(edge.id).last!, frame = picture.frame("A")
                    return direction.isVertical ? end.x - frame.midX : end.y - frame.midY
                }
            }
            XCTAssertEqual(places([arrow("A>B", from: "x"), arrow("A>C", from: "y")]), [-5, 5], "\(direction)")
            // The text of the first line with 12 points around it, and the usual 10 points are between the two.
            let distance = direction.isVertical ? 42.0 : 37
            XCTAssertEqual(places([arrow("A>B", start: text), arrow("A>C", start: text)]), [-distance / 2, distance / 2], "\(direction)")
            XCTAssertEqual(places([arrow("B>A", end: text), arrow("C>A", end: text)]), [-distance / 2, distance / 2], "\(direction)")
        }
        // The first line is straight and stands farther outside. The second one keeps its place.
        let picture = draw([box("A"), box("B", 160), box("C")], [arrow("A>B", end: text), arrow("C>B")])
        XCTAssertEqual(picture.line("A>B").count, 2)
        XCTAssertEqual(picture.line("C>B").last!.x, picture.frame("B").midX + 21)
    }

    func test_arrowsOfAnotherKindComeInBetween() {
        let arrows = [arrow("A>D", to: "x"), arrow("B>D", to: "y"), arrow("C>D", to: "x")]
        let picture = draw(["A", "B", "C", "D"].map { box($0) }, arrows)
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings(among: arrows.map(\.id)), 0)
        XCTAssertEqual(Set(arrows.map { picture.line($0.id).last!.x }).count, 3)
    }

    func test_arrowsBackOfDifferentKinds() {
        // Both arrows to A point against the flow.
        let arrows = [arrow("A>B"), arrow("B>C"), arrow("B>D"), arrow("C>A", to: "x"), arrow("D>A", to: "y")]
        let picture = draw(["A", "B", "C", "D"].map { box($0) }, arrows)
        XCTAssertEqual(picture.problems, [])
        XCTAssertGreaterThan(distance(picture.line("C>A").last!, picture.line("D>A").last!), 8.9)
    }

    func test_arrowsLeaveOnBothSidesOfAnArrowBetweenThem() {
        // Two arrows lead to C, and C is in the middle.
        let picture = draw(
            ["A", "B", "C", "D"].map { box($0) }, [arrow("A>B"), arrow("A>C"), arrow("A>C", id: "second"), arrow("A>D")]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings(among: ["A>B", "A>C", "second", "A>D"]), 0)
    }

    func test_twoBoxesWithArrowsToTheSameTwoBoxes() {
        let arrows = ["A>C", "A>D", "B>C", "B>D"]
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            let picture = draw(["A", "B", "C", "D"].map { box($0) }, arrows.map { arrow($0) }, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(direction)")
            for id in arrows { XCTAssertLessThanOrEqual(picture.line(id).count, 4, "\(direction) \(id)") }
        }
    }

    func test_arrowsBetweenTwoLowBoxesDoNotCross() {
        // Four arrows need more room than a side of 40 points gives them.
        let label = LabelSize(width: 30, height: 16)
        let picture = draw(
            [box("A"), box("B")],
            [arrow("A>B", id: "1", label: label), arrow("B>A", id: "2", label: label), arrow("A>B", id: "3", label: label), arrow("B>A", id: "4", label: label)],
            LayoutOptions(direction: .leftToRight)
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings(among: ["1", "2", "3", "4"]), 0)
    }

    func test_longSlantedLinesDoNotGetFlat() {
        // The outer boxes are almost 2,000 points away from the middle.
        let picture = draw(
            [box("A")] + (0..<30).map { box("\($0)") }, (0..<30).map { arrow("A>\($0)") }, LayoutOptions(edgeRouting: .polyline)
        )
        XCTAssertEqual(picture.problems, [])
        for number in 0..<30 {
            let line = picture.line("A>\(number)")
            for (from, to) in zip(line, line.dropFirst()) {
                XCTAssertGreaterThanOrEqual(abs(to.y - from.y), abs(to.x - from.x) / 8, "\(number)")
            }
        }
    }

    func test_longArrowStaysStraightWhereOthersCrossIt() {
        // The arrow from C to D has to cross the one from B to E.
        let arrows = ["A>B", "A>C", "B>C", "B>D", "B>E", "C>D", "D>E"]
        let picture = draw(["A", "B", "C", "D", "E"].map { box($0) }, arrows.map { arrow($0) })
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings(among: arrows), 1)
        XCTAssertEqual(picture.line("B>E").count, 4)
    }

    func test_arrowsBetweenTwoBoxesStaySideBySide() {
        // The text of the third arrow needs a row of its own, and it pulls at A.
        let picture = draw(["A", "B", "C"].map { box($0) }, [arrow("A>B"), arrow("B>A"), arrow("A>C", label: LabelSize(width: 60, height: 16))])
        XCTAssertEqual(picture.problems, [])
        let there = picture.line("A>B"), back = picture.line("B>A")
        XCTAssertEqual([there.count, back.count], [2, 2])
        XCTAssertEqual(abs(there[0].x - back[0].x), 10, accuracy: 0.01)
    }

    /// Two arrows with texts meet at B. A stands right above it, so its arrow is straight from end to end.
    func test_wholeLinesAreStraightBeforeTheirParts() {
        let text = LabelSize(width: 30, height: 16)
        for routing in [EdgeRouting.orthogonal, .polyline] {
            let options = LayoutOptions(edgeRouting: routing, layeredOptions: LayeredOptions(nodePlacement: .simple))
            let picture = draw([box("left"), box("A"), box("far"), box("B")], [arrow("far>B", label: text), arrow("A>B", label: text)], options)
            XCTAssertEqual(picture.problems, [])
            XCTAssertEqual(picture.line("A>B").count, 2, "\(routing)")
        }
    }

    func test_linesHaveNoNeedlessBends() {
        // Arrows, boxes without an arrow, and the bends that the arrows need together.
        let graphs: [([String], String, Int)] = [
            (["A>B", "A>B", "A>B*"], "C", 0), (["A>B", "A>B*", "A>C"], "", 4), (["A>B", "A>B", "A>C", "A>C"], "", 0),
            (["A>B", "A>B", "A>C", "A>C*"], "", 4), (["A>B", "A>C", "A>C*"], "D", 4), (["B>C", "B>C", "B>D"], "A", 2),
            (["B>A", "D>A", "D>A", "D>B"], "C", 4)
        ]
        for (arrows, boxes, bends) in graphs {
            let picture = draw(texts: arrows, boxes: boxes)
            XCTAssertEqual(picture.problems, [], "\(arrows)")
            XCTAssertEqual(picture.result.edges.reduce(0) { $0 + $1.points.count - 2 }, bends, "\(arrows)")
        }
    }

    func test_straightLinesMayStandALittleCloser() {
        // The two arrows from A to B need 70 points, and the third one leaves A beside them. A is 80 points wide.
        let label = LabelSize(width: 60, height: 16)
        let picture = draw(
            ["A", "B", "C", "D"].map { box($0) }, [arrow("A>B", id: "1", label: label), arrow("A>B", id: "2", label: label), arrow("A>C", label: label)]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual([picture.line("1").count, picture.line("2").count], [2, 2])
        XCTAssertGreaterThanOrEqual(picture.line("A>C")[0].x - picture.line("2")[0].x, 7)
    }

    func test_arrowsBetweenTwoBoxesAreStraight() {
        // The two arrows need 52.5 points between them, and the lower box is 59 points wide.
        let picture = draw([box("wide", 180), box("narrow", 59)], [arrow("wide>narrow", label: LabelSize(width: 85, height: 16)), arrow("wide>narrow", id: "second")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.line("wide>narrow").count, 2)
        XCTAssertEqual(picture.line("second").count, 2)
    }

    func test_straightLineMayGoNearTheCorner() {
        // The outer lanes are 18 points from the middle, and the sides end at 20 points.
        let picture = draw(
            [box("A"), box("B")], [arrow("A>B", id: "1"), arrow("A>B", id: "2", label: LabelSize(width: 60, height: 16)), arrow("B>A", id: "3")],
            LayoutOptions(direction: .leftToRight)
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(["1", "2", "3"].map { picture.line($0).count }, [2, 2, 2])
    }

    func test_straightLineKeepsClearOfTheCornerIfItCan() {
        // The arrow back from C passes B. An arrow head is 8 points wide.
        let picture = draw(
            ["A", "B", "C"].map { box($0) }, [arrow("A>B"), arrow("B>C"), arrow("C>A")], LayoutOptions(direction: .leftToRight)
        )
        XCTAssertEqual(picture.problems, [])
        let line = picture.line("C>A")
        XCTAssertEqual(line.count, 2)
        XCTAssertGreaterThan(picture.frame("A").maxY - line.last!.y, 4)
        XCTAssertGreaterThan(picture.frame("C").maxY - line.first!.y, 4)
    }

    func test_arrowToTheSameBoxStaysBesideIt() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            let picture = draw(
                [box("A"), box("B"), box("C")],
                [arrow("A>A", label: LabelSize(width: 60, height: 16)), arrow("A>A", id: "second"), arrow("A>B"), arrow("A>C")],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            XCTAssertNotEqual(picture.frame("A").midX, picture.frame("B").midX, "A and B are in different layers: \(direction)")
        }
    }

    func test_arrowsToTheSameBoxStandAroundEachOther() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            let picture = draw(
                [box("A")],
                [arrow("A>A", id: "1", label: LabelSize(width: 60, height: 16)), arrow("A>A", id: "2", label: LabelSize(width: 30, height: 16))],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            let (inner, outer) = (picture.line("1"), picture.line("2")), (first, second) = (picture.text("1"), picture.text("2"))
            XCTAssertGreaterThan(inner.first!.distance(to: outer.first!), 1, "\(direction)")
            XCTAssertGreaterThan(inner.last!.distance(to: outer.last!), 1, "\(direction)")
            XCTAssertEqual(picture.crossings("1", "2"), 0, "\(direction)")
            // The texts stand one above the other, not side by side.
            XCTAssertLessThanOrEqual(min(first.maxY, second.maxY), max(first.minY, second.minY), "\(direction)")
            XCTAssertLessThan(max(first.minX, second.minX), min(first.maxX, second.maxX), "\(direction)")
        }
    }

    func test_linesMeetTheShapeInsideItsFrame() {
        // A circle in a frame of 200 x 40 points is 40 points wide. Three arrows side by side fit on it.
        struct Circle: ShapeGeometry {
            func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
                NodeShape.circle.geometry.intersect(center: center, size: Size(width: 40, height: 40), outsidePoint: outsidePoint)
            }
        }
        for isCustom in [false, true] {
            let round = LayoutNode(id: "B", width: 200, height: 40, shape: isCustom ? .rectangle : .circle)
            let label = LabelSize(width: 50, height: 16)
            let graph = LayoutGraph(
                nodes: [box("A", 200), round], edges: ["1", "2", "3"].map { arrow("A>B", id: $0, label: label) }, options: .default
            )
            let result = LayoutEngine().layout(graph, customGeometries: isCustom ? ["B": Circle()] : [:])
            let frame = Picture(result).frame("B")
            for edge in result.edges {
                let end = edge.points.last!
                XCTAssertEqual(end.distance(to: Point(x: frame.midX, y: frame.midY)), 20, accuracy: 0.01, "\(isCustom) \(edge.id)")
                XCTAssertEqual(end.x, edge.points[edge.points.count - 2].x, accuracy: 0.01, "\(isCustom) \(edge.id)")
            }
        }
    }

    /// A flag has a notch on the left. A line that comes from below or above must not end there.
    func test_linesDoNotMeetTheNotchOfAFlag() {
        let flag = LayoutNode(id: "B", width: 100, height: 60, shape: .asymmetric)
        let label = LabelSize(width: 90, height: 16)
        for direction in [.topToBottom, .bottomToTop] as [LayoutFlowDirection] {
            let picture = draw([box("A"), flag], ["1", "2", "3"].map { arrow("A>B", id: $0, label: label) }, LayoutOptions(direction: direction))
            for edge in picture.result.edges {
                let (end, before) = (edge.points.last!, edge.points[edge.points.count - 2])
                XCTAssertEqual(end.x, before.x, accuracy: 0.01, "\(direction) \(edge.id)")
                XCTAssertEqual(end.y, direction == .topToBottom ? picture.frame("B").minY : picture.frame("B").maxY, accuracy: 0.01)
            }
        }
    }

    /// Four loops at one box spread over its whole side, but a circle is not as long as its frame.
    func test_loopsMeetTheShapeInsideItsFrame() {
        for (shape, width, height) in [(.asymmetric, 100, 60), (.circle, 200, 40), (.circle, 40, 200)] as [(NodeShape, Double, Double)] {
            for direction in [.topToBottom, .leftToRight] as [LayoutFlowDirection] {
                let node = LayoutNode(id: "A", width: width, height: height, shape: shape)
                let picture = draw([node], (1...4).map { arrow("A>A", id: "\($0)") }, LayoutOptions(direction: direction))
                XCTAssertEqual(picture.problems, [], "\(shape) \(width) \(direction)")
            }
        }
    }

    func test_arrowToAnUnknownBoxHasNoLine() {
        let picture = draw([box("A")], [arrow("A>nowhere")])
        XCTAssertEqual(picture.line("A>nowhere"), [])
    }

    // MARK: Texts

    func test_textOfAnArrowHasRoom() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            let picture = draw(
                ["A", "B", "C"].map { box($0) },
                [arrow("A>B", label: LabelSize(width: 220, height: 16)), arrow("A>C", label: LabelSize(width: 90, height: 16))],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
        }
    }

    func test_textOfAnArrowThatSkipsALayerIsOnItsOwnLine() {
        let picture = draw(
            ["A", "B", "C", "D"].map { box($0) },
            [arrow("A>B"), arrow("B>C"), arrow("C>D"), arrow("A>D", label: LabelSize(width: 80, height: 16))]
        )
        XCTAssertEqual(picture.problems, [])
        let text = picture.text("A>D")
        XCTAssertTrue(picture.result.edges.last!.segments.contains { text.isCrossed(by: $0) })
    }

    func test_textsOfTwoWayArrowsDoNotTouch() {
        let label = LabelSize(width: 50, height: 16)
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let picture = draw(
                [box("Idle", 140, 60), box("Busy", 140, 60)],
                [arrow("Idle>Busy", label: label), arrow("Busy>Idle", label: label), arrow("Idle>Busy", id: "again", label: label)],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
        }
    }

    // MARK: Texts at the ends

    /// Such as "1" and "0..*". Each one stands beside the line, at its own end.
    func test_textsAtBothEndsOfAnArrow() {
        let one = LabelSize(width: 8, height: 15), many = LabelSize(width: 26, height: 15)
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            for label in [nil, LabelSize(width: 60, height: 15)] {
                for (start, end) in [(one, many), (one, nil), (nil, many)] {
                    let picture = draw([box("A"), box("B")], [arrow("A>B", label: label, start: start, end: end)], LayoutOptions(direction: direction))
                    let name = "\(direction) \(label == nil ? "" : "with a text"), \(start == nil ? "" : "start") \(end == nil ? "" : "end")"
                    XCTAssertEqual(picture.problems, [], name)
                    XCTAssertEqual(picture.line("A>B").count, 2, name)
                    XCTAssertEqual(picture.result.edges[0].texts.count, [start, label, end].count { $0 != nil }, name)
                    for (size, frame, id) in [(start, picture.result.edges[0].sourceLabel?.frame, "A"), (end, picture.result.edges[0].targetLabel?.frame, "B")] {
                        XCTAssertEqual(frame?.size, size.map { CGSize(width: $0.width, height: $0.height) }, name)
                        guard let frame else { continue }
                        XCTAssertLessThan(frame.distance(to: picture.frame(id)), 6, name)
                        XCTAssertGreaterThan(frame.distance(to: picture.frame(id == "A" ? "B" : "A")), 20, name)
                    }
                }
            }
        }
    }

    /// The flow goes from A to C. The arrow from C to A has its start at the lower box.
    func test_textsAtTheEndsOfAnArrowBack() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let picture = draw(
                ["A", "B", "C"].map { box($0) },
                [arrow("A>B"), arrow("B>C"), arrow("C>A", label: LabelSize(width: 60, height: 15), start: LabelSize(width: 10, height: 15), end: LabelSize(width: 30, height: 15))],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            XCTAssertEqual([picture.startText("C>A").width, picture.endText("C>A").width], [10, 30])
            XCTAssertLessThan(picture.startText("C>A").distance(to: picture.frame("C")), 6, "\(direction)")
            XCTAssertLessThan(picture.endText("C>A").distance(to: picture.frame("A")), 6, "\(direction)")
        }
    }

    func test_textsAtTheEndsOfAnArrowOverSeveralRows() {
        let picture = draw(
            ["A", "B", "C", "D"].map { box($0) },
            [arrow("A>B"), arrow("B>C"), arrow("C>D"), arrow("A>D", label: LabelSize(width: 60, height: 15), start: LabelSize(width: 20, height: 15), end: LabelSize(width: 20, height: 15))]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.startText("A>D").distance(to: picture.frame("A")), 6)
        XCTAssertGreaterThan(picture.text("A>D").minY, picture.frame("B").minY)
        XCTAssertLessThan(picture.endText("A>D").distance(to: picture.frame("D")), 6)
    }

    /// The lines leave the wide box so far apart that each text stands at the box, beside its own line.
    func test_textsAtTheEndsOfArrowsAtOneBox() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let picture = draw([box("A", 160, 160), box("B"), box("C"), box("D")], ["B", "C", "D"].map {
                arrow("A>\($0)", start: LabelSize(width: 20, height: 15), end: LabelSize(width: 20, height: 15))
            }, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(direction)")
            for other in ["B", "C", "D"] {
                XCTAssertLessThan(picture.startText("A>\(other)").distance(to: picture.frame("A")), 6, "\(other) \(direction)")
                XCTAssertLessThan(picture.endText("A>\(other)").distance(to: picture.frame(other)), 6, "\(other) \(direction)")
            }
            // As far to the one side of the middle as to the other
            let starts = ["B", "C", "D"].map { direction.isVertical ? picture.line("A>\($0)")[0].x : picture.line("A>\($0)")[0].y }
            let middle = direction.isVertical ? picture.frame("A").midX : picture.frame("A").midY
            XCTAssertEqual(middle - starts[0], starts[2] - middle, accuracy: 1e-6)
            XCTAssertGreaterThan(starts[2], middle)
        }
    }

    /// A narrow box has no room for the texts of many arrows, so it gets larger. All of them stand right at the box.
    func test_textsAtTheEndsOfManyArrowsAtASmallBox() {
        for direction in [LayoutFlowDirection.topToBottom, .rightToLeft] {
            let picture = draw([box("A", 50, 50), box("B"), box("C"), box("D")], ["B", "C", "D"].flatMap { other in
                [arrow("A>\(other)", start: LabelSize(width: 30, height: 15), end: LabelSize(width: 20, height: 15)), arrow("\(other)>A", start: LabelSize(width: 8, height: 15))]
            }, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(direction)")
            for edge in picture.result.edges {
                XCTAssertLessThan(picture.startText(edge.id).distance(to: picture.frame(edge.source)), 6, "\(edge.id) \(direction)")
            }
        }
    }

    /// A box gets larger if a side is too short for the texts of its arrows, and only then.
    func test_boxGrowsForTheTextsOfItsArrows() {
        let text = LabelSize(width: 20, height: 15)
        func picture(_ node: LayoutNode, _ direction: LayoutFlowDirection, _ text: LabelSize?) -> CGRect {
            let others = (1...4).map { box("\($0)") }
            let picture = draw([node] + others, others.map { arrow("A>\($0.id)", start: text) }, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(node.shape) \(direction)")
            return picture.frame("A")
        }
        // Four times the text with 12 points around it, and 10 points between the lines and at the corners
        XCTAssertEqual(picture(box("A", 60, 40), .topToBottom, text).size, CGSize(width: 178, height: 40))
        XCTAssertEqual(picture(box("A", 60, 40), .leftToRight, text).size, CGSize(width: 60, height: 158))
        XCTAssertEqual(picture(box("A", 200, 40), .topToBottom, text).size, CGSize(width: 200, height: 40))
        XCTAssertEqual(picture(box("A", 30, 40), .topToBottom, nil).size, CGSize(width: 30, height: 40))
        XCTAssertEqual(picture(box("A", 0, 40), .topToBottom, text).size, CGSize(width: 178, height: 40))
        // A circle stays one. A flag has less room beside its notch.
        let circle = LayoutNode(id: "A", width: 60, height: 60, shape: .circle), flag = LayoutNode(id: "A", width: 60, height: 40, shape: .asymmetric)
        XCTAssertEqual(picture(circle, .topToBottom, text).size, CGSize(width: 178, height: 178))
        XCTAssertEqual(picture(flag, .topToBottom, text).width, 178 / 0.7, accuracy: 1e-6)
    }

    /// Lines with texts at their ends are straight if there is a place for that. The lines beside them make way.
    func test_linesWithTextsAtTheirEndsAreStraight() {
        func size(_ width: Double) -> LabelSize { LabelSize(width: width, height: 15) }
        func check(_ nodes: [LayoutNode], _ arrows: [LayoutEdge], straight: [String], line: UInt = #line) {
            for direction in [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft] {
                // The same picture in each direction
                let nodes = nodes.map { direction.isVertical ? $0 : box($0.id, $0.height, $0.width) }
                func turned(_ size: LabelSize?) -> LabelSize? { direction.isVertical ? size : size.map { LabelSize(width: $0.height, height: $0.width) } }
                let arrows = arrows.map { edge in
                    var edge = edge
                    (edge.sourceLabel, edge.label, edge.targetLabel) = (turned(edge.sourceLabel), turned(edge.label), turned(edge.targetLabel))
                    return edge
                }
                let picture = draw(nodes, arrows, LayoutOptions(direction: direction))
                XCTAssertEqual(picture.problems, [], "\(direction)", line: line)
                for id in straight { XCTAssertEqual(picture.line(id).count, 2, "\(id) \(direction)", line: line) }
            }
        }
        // The upper end of the second line moves over the lower one.
        check([box("A", 160, 70), box("B", 130, 60)], [
            arrow("A>B", id: "1", label: size(60), start: size(7), end: size(22)), arrow("A>B", id: "2", end: size(7))
        ], straight: ["1", "2"])
        // The first line makes way for the second one.
        check([box("A", 180, 40), box("B", 110, 120)], [
            arrow("A>B", id: "1", start: size(24), end: size(7)), arrow("A>B", id: "2", end: size(24))
        ], straight: ["1", "2"])
        // The text in the middle moves too.
        check([box("A", 50, 130), box("B", 80, 190)], [
            arrow("A>B", id: "1", start: size(15), end: size(15)), arrow("B>A", id: "2", label: size(15), start: size(15), end: size(15))
        ], straight: ["1", "2"])
        // Only the first line can be straight.
        check([box("A", 170, 170), box("B", 210, 120), box("C", 90, 60)], [
            arrow("A>B", id: "1", start: size(22), end: size(24)), arrow("A>C", id: "2", from: "diamond")
        ], straight: ["1"])
        check([box("A", 130, 130), box("B", 160, 90), box("C", 70, 160)], [
            arrow("A>B", id: "1", from: "hollow", start: size(15), end: size(15)), arrow("A>C", id: "2", from: "diamond")
        ], straight: ["1"])
    }

    /// Where texts are, no line leaves or enters near a corner.
    func test_linesWithTextsKeepClearOfTheCorners() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            for width in [60.0, 130] {
                let text = LabelSize(width: 7, height: 15), nodes = [box("A", width, 40), box("B", 60, 40), box("C", 60, 40), box("D", 60, 40), box("E", 60, 40)]
                let arrows = [arrow("A>B", start: text), arrow("A>C", start: text), arrow("A>D", start: text), arrow("C>E"), arrow("E>A"), arrow("B>E", start: text), arrow("B>D")]
                let picture = draw(nodes, arrows, LayoutOptions(direction: direction)), name = "\(direction) \(width)"
                XCTAssertEqual(picture.problems, [], name)
                for (line, id, isStart) in [("A>B", "A", true), ("A>C", "A", true), ("A>D", "A", true), ("E>A", "A", false), ("B>E", "B", true), ("B>D", "B", true)] {
                    let end = isStart ? picture.line(line).first! : picture.line(line).last!, box = picture.frame(id)
                    let distance = direction.isVertical ? min(end.x - box.minX, box.maxX - end.x) : min(end.y - box.minY, box.maxY - end.y)
                    XCTAssertGreaterThanOrEqual(distance, 9.99, "\(line) at \(id), \(name)")
                }
            }
        }
    }

    /// Lines that would lie on each other make way. A line with a text beside it cannot, because the text would be in its way.
    func test_linesMakeWayWithoutMeetingATextAtAnEnd() {
        let text = LabelSize(width: 20, height: 15)
        let picture = draw(
            ["A", "B", "C", "D"].map { box($0) },
            [arrow("A>D"), arrow("D>C", end: text), arrow("A>C"), arrow("C>D"), arrow("C>B"), arrow("B>D", start: text)],
            LayoutOptions(layeredOptions: LayeredOptions(crossingMinimization: .median))
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_textsAtTheEndsOfSlantedLines() {
        let options = LayoutOptions(edgeRouting: .polyline)
        let text = LabelSize(width: 20, height: 15)
        let picture = draw(["A", "B", "C"].map { box($0) }, ["B", "C"].map { arrow("A>\($0)", start: text, end: text) }, options)
        XCTAssertEqual(picture.problems, [])
        // The lines are upright beside the texts: 27 points at both ends, and 25 for the rest.
        XCTAssertEqual(picture.frame("B").minY - picture.frame("A").maxY, 79)
        XCTAssertEqual(picture.line("A>B").map { $0.y.rounded() }, [40, 67, 92, 119])
    }

    /// A text wider than half of its box stands out on the side. The lines and boxes there keep away from it.
    func test_wideTextAtTheEndOfAnArrow() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let picture = draw(
                ["A", "B", "C", "D"].map { box($0, 30, 20) }, ["A>C", "B>D", "B>C"].map { arrow($0, start: LabelSize(width: 90, height: 30)) },
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            XCTAssertLessThan(picture.startText("A>C").distance(to: picture.frame("A")), 6, "\(direction)")
            // A single arrow meets the middle of the side. So its box does not have to grow for the text.
            XCTAssertEqual(picture.frame("A").size, CGSize(width: 30, height: 20), "\(direction)")
        }
    }

    func test_textsAtTheEndsOfALoop() {
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let sizes = [8.0, 60, 30].map { LabelSize(width: $0, height: 15) }
            let picture = draw(
                [box("A"), box("B")], [arrow("A>A", label: sizes[1], start: sizes[0], end: sizes[2]), arrow("A>A", id: "again", end: sizes[0]), arrow("A>B")],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            XCTAssertEqual([picture.startText("A>A").width, picture.text("A>A").width, picture.endText("A>A").width], [8, 60, 30])
        }
    }

    /// The texts of two loops look like one text if nothing is between them.
    func test_textsOfTwoLoopsStandApart() {
        let text = LabelSize(width: 30, height: 15)
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            for loops in [
                [arrow("A>A", id: "1", label: text), arrow("A>A", id: "2", label: text)],
                [arrow("A>A", id: "1", start: text), arrow("A>A", id: "2", label: text)],
                [arrow("A>A", id: "1", label: text), arrow("A>A", id: "2", end: text)],
            ] {
                let picture = draw([box("A")], loops, LayoutOptions(direction: direction))
                let texts = picture.result.edges.flatMap { $0.texts.map(\.frame) }
                guard texts.count == 2 else { return XCTFail("\(texts)") }
                XCTAssertEqual(texts[0].distance(to: texts[1]), 10, "\(direction)")
                // The outer loop runs right beside the first text.
                let line = picture.result.edges[1].segments
                XCTAssertEqual(line.map { texts[0].distance(to: $0) }.min()!, 5, "\(direction)")
            }
        }
    }

    /// The texts of a loop can stick out beside the box. Other texts still stand right at the box if there is room for them.
    func test_textsAtTheEndsStandAtABoxWithALoop() {
        let short = LabelSize(width: 20, height: 15)
        for direction in [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft] {
            for wide in [LabelSize(width: 20, height: 15), LabelSize(width: 200, height: 160)] {
                let arrows = [arrow("A>A", label: LabelSize(width: 200, height: 160)), arrow("B>A", end: wide), arrow("A>C", start: wide), arrow("A>D", start: short)]
                let picture = draw(["A", "B", "C", "D"].map { box($0, 80, 60) }, arrows, LayoutOptions(direction: direction))
                XCTAssertEqual(picture.problems, [], "\(direction)")
                guard wide == short else { continue }
                for text in [picture.endText("B>A"), picture.startText("A>C"), picture.startText("A>D")] {
                    XCTAssertLessThan(text.distance(to: picture.frame("A")), 6, "\(direction)")
                }
            }
        }
    }

    /// The texts of a loop follow each other along the flow, as its ends do. So it is clear which end each of them belongs to.
    func test_textsAtTheEndsOfALoopStandAtTheirEnds() {
        let text = LabelSize(width: 20, height: 15)
        for direction in [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft] {
            func along(_ frame: CGRect) -> Double {
                (direction.isVertical ? frame.midY : frame.midX) * (direction == .bottomToTop || direction == .rightToLeft ? -1 : 1)
            }
            let long = LabelSize(width: 70, height: 15)
            let loops = ["one", "two"].map { arrow("A>A", id: $0, label: $0 == "one" ? long : nil, start: text, end: text) }
            let picture = draw([box("A", 90, 60)], loops, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(direction)")
            let one = [picture.startText("one"), picture.text("one"), picture.endText("one")], two = [picture.startText("two"), picture.endText("two")]
            for texts in [one, two] {
                for (text, next) in zip(texts, texts.dropFirst()) { XCTAssertLessThan(along(text) + 14, along(next), "\(direction)") }
            }
            if !direction.isVertical {
                // The row of the ends comes first. It does not get wider than the box because of the text in the middle.
                XCTAssertEqual([one[0].midY, two[0].midY], [one[2].midY, two[1].midY], "\(direction)")
                XCTAssertGreaterThanOrEqual(one[1].minY, one[0].maxY, "\(direction)")
                XCTAssertEqual(picture.result.size.width, picture.frame("A").width, accuracy: 1e-6, "\(direction)")
                // Each text is where its end is, if there is enough space between the ends.
                XCTAssertEqual([two[0].midX, two[1].midX], [picture.line("two").first!.x, picture.line("two").last!.x], "\(direction)")
            }
            // It is clear too which texts belong together.
            let (first, second) = (one.dropFirst().reduce(one[0]) { $0.union($1) }, two[0].union(two[1]))
            XCTAssertGreaterThanOrEqual(first.distance(to: second), 10, "\(direction)")
            XCTAssertGreaterThan(second.midY * (direction == .bottomToTop ? -1 : 1), first.midY * (direction == .bottomToTop ? -1 : 1), "\(direction)")
        }
    }

    // MARK: Big graphs

    func test_longChainOnASmallStack() {
        let done = expectation(description: "layout")
        let thread = Thread {
            let nodes = (0..<10_000).map { box("n\($0)") }
            let result = LayoutEngine().layout(LayoutGraph(nodes: nodes, edges: (1..<10_000).map { arrow("n\($0 - 1)>n\($0)") }, options: .default))
            XCTAssertEqual(result.nodes.count, 10_000)
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 60)
    }

    func test_manyLongArrows() {
        let last = 300
        let chain = (1...last).map { arrow("n\($0 - 1)>n\($0)") }
        let long = (0..<(last - 1)).map { arrow("n\($0)>n\(last)", id: "long\($0)") }
        let result = LayoutEngine().layout(LayoutGraph(nodes: (0...last).map { box("n\($0)") }, edges: chain + long, options: .default))
        XCTAssertTrue(result.edges.allSatisfy { $0.points.count >= 2 })
    }

    // MARK: Random graphs

    func test_randomGraphsHaveNoProblems() {
        for seed in 1...300 {
            var dice = Dice(state: UInt64(seed))
            let nodes = (0..<Int.random(in: 2...14, using: &dice)).map { dice.box("n\($0)") }
            let arrows = dice.arrows(.random(in: 1...(nodes.count * 2), using: &dice), between: nodes.map(\.id), endTexts: seed % 2 * 30)
            let graph = LayoutGraph(nodes: nodes, edges: arrows, options: dice.options())
            let picture = Picture(graph)
            XCTAssertEqual(picture.problems, [], "seed \(seed), \(graph.options.direction), \(graph.options.edgeRouting)")
            XCTAssertEqual(LayoutEngine().layout(graph), picture.result, "seed \(seed)")
        }
    }
}
