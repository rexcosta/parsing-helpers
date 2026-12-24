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
                    XCTAssertGreaterThan(distance(ends.line("A>C").last!, ends.line("B>C").last!), 6.9, "\(direction) \(routing)")
                    ends = picture([arrow("A>C", from: first), arrow("A>D", from: second)])
                    XCTAssertGreaterThan(distance(ends.line("A>C").first!, ends.line("A>D").first!), 6.9, "\(direction) \(routing)")
                }
                let same = picture([arrow("A>C", from: "x", to: "cross"), arrow("B>C", to: "cross")])
                XCTAssertEqual(distance(same.line("A>C").last!, same.line("B>C").last!), 0, accuracy: 1e-6, "\(direction) \(routing)")
            }
        }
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
        XCTAssertGreaterThan(distance(picture.line("C>A").last!, picture.line("D>A").last!), 6.9)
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
            let arrows = dice.arrows(.random(in: 1...(nodes.count * 2), using: &dice), between: nodes.map(\.id))
            let graph = LayoutGraph(nodes: nodes, edges: arrows, options: dice.options())
            let picture = Picture(graph)
            XCTAssertEqual(picture.problems, [], "seed \(seed), \(graph.options.direction), \(graph.options.edgeRouting)")
            XCTAssertEqual(LayoutEngine().layout(graph), picture.result, "seed \(seed)")
        }
    }
}
