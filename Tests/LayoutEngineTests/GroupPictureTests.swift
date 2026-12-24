import XCTest
@testable import LayoutEngine

/// What a picture of a graph with groups must show.
final class GroupPictureTests: XCTestCase {

    func test_arrowsInsideAGroupHaveALine() {
        let picture = draw([group("G", [box("A"), box("B")], [arrow("A>B")]), box("C")], [arrow("G>C")])
        XCTAssertEqual(picture.result.edges.map(\.id), ["G>C", "A>B"])
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowOfTheGraphBetweenTwoBoxesOfAGroup() {
        let picture = draw([group("G", [box("A"), box("B")])], [arrow("A>B")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.frame("A").maxY, picture.frame("B").minY)
    }

    func test_arrowIntoAGroupPassesTheBoxesInside() {
        // B is the second box of the group: the arrow has to pass A.
        let picture = draw([box("X"), group("G", [box("A"), box("B")], [arrow("A>B")])], [arrow("X>B")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.frame("X").maxY, picture.frame("G").minY)
    }

    func test_arrowOutOfAGroupPassesTheBoxesInside() {
        let picture = draw([group("G", [box("A"), box("B")], [arrow("A>B")]), box("X")], [arrow("A>X")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.frame("G").maxY, picture.frame("X").minY)
    }

    func test_arrowBetweenInnerBoxesOfTwoGroups() {
        // The example of the Mermaid documentation.
        let picture = draw(
            [
                group("one", [box("a1"), box("a2")], [arrow("a1>a2")]),
                group("two", [box("b1"), box("b2")], [arrow("b1>b2")]),
                group("three", [box("c1"), box("c2")], [arrow("c1>c2")])
            ],
            [arrow("c1>a2"), arrow("three>two"), arrow("two>c2")]
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowThroughSeveralBorders() {
        let inner = group("inner", [box("A"), box("B")], [arrow("A>B")])
        let picture = draw([group("outer", [inner, box("C")], [arrow("B>C")]), box("X"), box("Y")], [arrow("X>B"), arrow("A>Y"), arrow("Y>X")])
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowDoesNotBendAtBorders() {
        let inner = group("inner", [box("A"), box("B")], [arrow("A>B")])
        let picture = draw([group("outer", [inner, box("C")], [arrow("B>C")]), box("X"), box("Y")], [arrow("X>B"), arrow("A>Y"), arrow("Y>X")])
        // Beside B, and then to Y: two times to the side, each with two bends.
        XCTAssertLessThanOrEqual(picture.line("A>Y").count, 6)
        XCTAssertLessThanOrEqual(picture.line("B>C").count, 4)
    }

    func test_arrowsBetweenTheSameBoxesRunSideBySideThroughABorder() {
        let picture = draw([group("G", [box("A")]), box("B")], [arrow("A>B"), arrow("B>A"), arrow("A>B", id: "again")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(["A>B", "B>A", "again"].map { picture.line($0).count }, [2, 2, 2])
    }

    func test_boxLinesUpWithTheBoxInsideAGroup() {
        let picture = draw([group("G", [box("a"), box("b")]), box("C")], [arrow("C>a")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.line("C>a").count, 2)
        XCTAssertEqual(picture.frame("C").midX, picture.frame("a").midX, accuracy: 0.01)
    }

    func test_lineDoesNotStepAsideForABoxThatItOnlyPasses() {
        // Straight down from b, the arrow to D passes c at a distance of 20 points.
        let picture = draw(
            [group("G", [group("H", [box("a"), box("b")]), box("c")]), box("D")], [arrow("a>D"), arrow("b>c"), arrow("b>D")]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.line("b>D").count, 4)
    }

    func test_endAtABoxFollowsThePlaceAtABorder() {
        // The arrow back from X passes Y. Its end at X can move, its place at the border of the group cannot.
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
            let picture = draw(
                [group("outer", title: LabelSize(width: 40, height: 18), [group("inner", title: LabelSize(width: 40, height: 18), [box("A"), box("B")]), box("C")]), box("X"), box("Y")],
                [arrow("A>B"), arrow("B>C"), arrow("X>B"), arrow("A>Y"), arrow("Y>X")], LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            for id in ["X>B", "A>Y", "Y>X"] {
                for part in picture.result.edges.first(where: { $0.id == id })!.segments.dropFirst().dropLast() {
                    XCTAssertGreaterThan(part.from.distance(to: part.to), 5, "\(direction) \(id)")
                }
            }
        }
    }

    func test_linesThatAreAlmostStraightAreStraight() {
        // The middles of G and D are 20 points further apart than those of b and c.
        let picture = draw([group("G", [box("a")]), group("H", [box("b"), box("c")]), box("D")], [arrow("G>b"), arrow("D>c")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(["G>b", "D>c"].map { picture.line($0).count }, [2, 2])
    }

    func test_arrowsBetweenAGroupAndItsOwnBox() {
        // One starts at the border and one ends there, so they cannot run side by side.
        let picture = draw([group("G", [box("A")])], [arrow("G>A"), arrow("A>G")])
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowsThroughABorderDoNotShareALine() {
        // Both ends of the arrow to D have a fixed place, so its line has to go round the one from b to c.
        let picture = draw(
            [group("G", [group("H", [box("a"), box("b")]), box("c")]), box("D")], [arrow("a>c"), arrow("a>D"), arrow("b>c")]
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_linesThatAlmostTouchDoNotShareATrack() {
        let picture = draw([group("G", [box("a")]), group("H", [box("b"), box("c")]), box("D")], [arrow("a>H"), arrow("b>G"), arrow("G>c")])
        XCTAssertEqual(picture.problems, [])
    }

    func test_manyArrowsAtOneBorderDoNotShareAPlace() {
        // Three arrows go through the left border of H, and seven others end there.
        let nodes = [group("G", [group("S", [box("a")]), box("b"), box("c")]), group("H", [box("d")]), box("e"), box("f")]
        let arrows = ["H>G", "c>e", "b>d", "H>b", "f>d", "f>H", "d>G", "b>H", "H>e", "H>f", "S>d", "e>f", "G>H", "G>H"]
        let picture = draw(
            nodes, arrows.enumerated().map { arrow($1, id: "\($0) \($1)") }, LayoutOptions(direction: .leftToRight)
        )
        XCTAssertEqual(picture.problems, [])
    }

    func test_arrowsAtABorderKeepTheirOrder() {
        // The arrow out of the group goes to the right, the one into it comes from the left.
        let picture = draw(
            [group("one", [box("a1"), box("a2")], [arrow("a1>a2")]), group("two", [box("b1")]), group("three", [box("c1"), box("c2")], [arrow("c1>c2")])],
            [arrow("c1>a2"), arrow("one>two"), arrow("three>two"), arrow("two>c2")]
        )
        XCTAssertEqual(picture.problems, [])
        XCTAssertEqual(picture.crossings("c1>a2", "one>two"), 0)
    }

    func test_arrowPassesBesideTheTitle() {
        for direction in [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft] {
            let title = LabelSize(width: 90, height: 20)
            let picture = draw(
                [box("X"), group("G", title: title, [box("A"), box("B")], [arrow("A>B")]), box("Y")],
                [arrow("X>A"), arrow("B>X"), arrow("G>B"), arrow("A>Y"), arrow("B>Y")],
                LayoutOptions(direction: direction)
            )
            XCTAssertEqual(picture.problems, [], "\(direction)")
            // The title stands in the middle, between the border of the group and its content.
            let frame = picture.frame("G"), content = min(picture.frame("A").minY, picture.frame("B").minY)
            let room = CGRect(x: frame.midX - 45, y: frame.minY + 0.5, width: 90, height: content - frame.minY - 1)
            for edge in picture.result.edges {
                let part = edge.segments.first { room.intersection(CGRect(x: frame.midX - 45, y: frame.minY, width: 90, height: 40)).isCrossed(by: $0) }
                XCTAssertNil(part, "\(edge.id), \(direction)")
            }
        }
    }

    func test_arrowBetweenAGroupAndABoxInside() {
        let picture = draw([group("G", [box("A"), box("B")], [arrow("A>B")])], [arrow("G>B"), arrow("A>G")])
        XCTAssertEqual(picture.problems, [])
    }

    func test_titleHasRoom() {
        let title = LabelSize(width: 200, height: 20)
        let plain = draw([group("G", [box("A")])], [])
        let titled = draw([group("G", title: title, [box("A")])], [])
        XCTAssertEqual(titled.frame("A").minY - titled.frame("G").minY, plain.frame("A").minY - plain.frame("G").minY + 20, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(titled.frame("G").width, 200)
        XCTAssertEqual(titled.frame("A").midX, titled.frame("G").midX, accuracy: 0.01)
    }

    func test_ownPaddingIsOnAllSides() {
        let spacing = SpacingOptions(nodeSpacing: 50, rankSpacing: 50, edgeSpacing: 10, groupPadding: 45)
        let picture = draw([group("G", options: NodeOptions(spacing: spacing), [box("A")])], [])
        XCTAssertEqual(picture.frame("G").insetBy(dx: 45, dy: 45), picture.frame("A"))
    }

    func test_groupKeepsItsOwnDirection() {
        let options = NodeOptions(direction: .leftToRight)
        let picture = draw([group("G", options: options, [box("A"), box("B")], [arrow("A>B")]), box("C")], [arrow("G>C")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.frame("A").maxX, picture.frame("B").minX)
    }

    func test_groupWithAnArrowThroughItsBorderTakesTheDirectionAroundIt() {
        let options = NodeOptions(direction: .leftToRight)
        let picture = draw([group("G", options: options, [box("A"), box("B")], [arrow("A>B")]), box("C")], [arrow("B>C")])
        XCTAssertEqual(picture.problems, [])
        XCTAssertLessThan(picture.frame("A").maxY, picture.frame("B").minY)
    }

    /// `width` is how long a bar is, whatever the direction. What counts is the direction that its group really has.
    func test_barLiesAcrossTheFlow() {
        let lying = CGSize(width: 70, height: 10), standing = CGSize(width: 10, height: 70)
        let bar = LayoutNode(id: "bar", width: 70, height: 10, shape: .bar)
        let arrows = [arrow("A>bar"), arrow("bar>B"), arrow("bar>C")]
        for (direction, size) in [(.topToBottom, lying), (.bottomToTop, lying), (.leftToRight, standing), (.rightToLeft, standing)] as [(LayoutFlowDirection, CGSize)] {
            let picture = draw([box("A"), bar, box("B"), box("C")], arrows, LayoutOptions(direction: direction))
            XCTAssertEqual(picture.problems, [], "\(direction)")
            XCTAssertEqual(picture.frame("bar").size, size, "\(direction)")
        }
        let own = group("G", options: NodeOptions(direction: .leftToRight), [box("A"), bar, box("B"), box("C")], arrows)
        XCTAssertEqual(draw([own], []).frame("bar").size, standing)
        XCTAssertEqual(draw([own, box("X")], [arrow("C>X")]).frame("bar").size, lying)
    }

    func test_repeatedIdInAnotherGroupCountsOnce() {
        let picture = draw([group("G", [box("A"), box("B")]), group("H", [box("A"), box("C")])], [arrow("A>C")])
        XCTAssertEqual(picture.ids, ["G", "A", "B", "H", "C"])
        XCTAssertEqual(picture.problems, [])
    }

    // MARK: Random graphs

    func test_deepGroupsOnASmallStack() {
        let depth = 1_000
        var node = box("x")
        for level in 0..<depth { node = group("\(level)", [node]) }
        let graph = LayoutGraph(nodes: [node, box("y")], edges: [arrow("x>y")], options: .default)
        // The picture outlives the thread, because a nested value needs some stack too when it goes away.
        nonisolated(unsafe) var result: LayoutResult?
        let done = expectation(description: "layout")
        let thread = Thread {
            result = LayoutEngine().layout(graph)
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 60)
        XCTAssertEqual(result?.nodes.first?.height, Double(40 * depth + 40))
        XCTAssertEqual(result?.edges.first?.points.count, 2)
    }

    func test_randomGraphsWithGroupsHaveNoProblems() {
        for seed in 1...300 {
            var dice = Dice(state: UInt64(seed) << 20)
            var ids: [String] = []

            func boxes(depth: Int) -> [LayoutNode] {
                (0..<Int.random(in: 1...4, using: &dice)).map { _ in
                    let id = "n\(ids.count)"
                    ids.append(id)
                    guard depth < 3, dice.chance(35) else { return dice.box(id) }
                    let title = dice.chance(50) ? LabelSize(width: .random(in: 20...200, using: &dice).rounded(), height: 18) : nil
                    let direction: LayoutFlowDirection? = dice.chance(30) ? dice.options().direction : nil
                    return group(id, title: title, options: NodeOptions(direction: direction), boxes(depth: depth + 1))
                }
            }

            let nodes = boxes(depth: 0)
            let arrows = dice.arrows(.random(in: 1...(ids.count + 2), using: &dice), between: ids)
            let graph = LayoutGraph(nodes: nodes, edges: arrows, options: dice.options())
            let picture = Picture(graph)
            XCTAssertEqual(picture.problems, [], "seed \(seed), \(graph.options.direction), \(graph.options.edgeRouting)")
            XCTAssertEqual(LayoutEngine().layout(graph), picture.result, "seed \(seed)")
        }
    }
}
