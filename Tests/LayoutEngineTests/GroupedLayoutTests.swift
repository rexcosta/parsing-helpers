import XCTest
@testable import LayoutEngine

/// What the stress, force and tree layouts do with groups, and with arrows between the same two boxes.
final class GroupedLayoutTests: XCTestCase {

    private let algorithms = [LayoutAlgorithm.stress, .force, .mrtree]
    private let directions = [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft]
    private let text = LabelSize(width: 60, height: 16)

    // MARK: - Groups

    func test_boxesOfAGroupAreThere() {
        for algorithm in algorithms {
            func end(_ width: Double) -> LabelSize { LabelSize(width: width, height: 15) }
            let inner = group("H", [box("c"), box("d")], [arrow("c>d", start: end(4))])
            let picture = draw(
                [group("G", title: LabelSize(width: 200, height: 18), [box("a"), box("b"), inner], [arrow("a>b", start: end(3))]), box("X")],
                [arrow("X>G", start: end(1)), arrow("b>c", start: end(2))], LayoutOptions(algorithm: algorithm)
            )
            XCTAssertEqual(picture.ids, ["G", "a", "b", "H", "c", "d", "X"], "\(algorithm)")
            XCTAssertEqual(picture.groups["c"], ["G", "H"], "\(algorithm)")
            // The arrows of the graph come first, as in the layered layout.
            XCTAssertEqual(picture.result.edges.map(\.id), ["X>G", "b>c", "a>b", "c>d"], "\(algorithm)")
            XCTAssertEqual(picture.result.edges.map(\.sourceLabel?.width), [1, 2, 3, 4], "\(algorithm)")
            XCTAssertEqual(picture.roughProblems, [], "\(algorithm)")
        }
    }

    func test_groupFitsItsContent() {
        for algorithm in algorithms {
            let picture = draw([group("G", title: LabelSize(width: 200, height: 18), [box("a")]), group("H", [box("b")])], [], LayoutOptions(algorithm: algorithm))
            // 20 points on each side, and the title above the content
            let (g, a) = (picture.frame("G"), picture.frame("a"))
            XCTAssertEqual(g.size, CGSize(width: 240, height: 98), "\(algorithm)")
            XCTAssertEqual(a.midX, g.midX, accuracy: 1e-9, "\(algorithm)")
            XCTAssertEqual(a.minY - g.minY, 38, accuracy: 1e-9, "\(algorithm)")
            XCTAssertEqual(picture.frame("H").insetBy(dx: 20, dy: 20).size, picture.frame("b").size, "\(algorithm)")
        }
    }

    func test_groupHasItsOwnSpacingAndDirection() {
        let own = SpacingOptions(nodeSpacing: 90, rankSpacing: 70, edgeSpacing: 10, groupPadding: 45)
        for algorithm in algorithms {
            let options = NodeOptions(direction: .leftToRight, spacing: own)
            // The group inside has no options of its own, so it takes those around it.
            let inner = group("H", [box("c"), box("d"), box("e")], [arrow("c>d"), arrow("c>e")])
            let picture = draw([group("G", options: options, [box("a"), inner], [arrow("a>H")])], [], LayoutOptions(algorithm: algorithm))
            XCTAssertEqual(picture.roughProblems, [], "\(algorithm)")
            let (h, c, d, e) = (picture.frame("H"), picture.frame("c"), picture.frame("d"), picture.frame("e"))
            XCTAssertEqual(h.insetBy(dx: 45, dy: 45), c.union(d).union(e), "\(algorithm)")
            if algorithm == .mrtree {
                XCTAssertEqual([h.minX - picture.frame("a").maxX, d.minX - c.maxX, d.minX - e.minX, abs(d.midY - e.midY) - 40], [70, 70, 0, 90])
            } else {
                for (a, b) in [(c, d), (c, e), (d, e), (picture.frame("a"), h)] {
                    let distance = max(a.minX - b.maxX, b.minX - a.maxX, a.minY - b.maxY, b.minY - a.maxY)
                    XCTAssertGreaterThanOrEqual(distance, 90 - 1e-9, "\(algorithm)")
                }
            }
        }
    }

    /// An arrow counts for the boxes that it connects in the group around both ends.
    func test_arrowsIntoGroupsPlaceTheGroups() {
        let nodes = [group("G", [box("a")]), group("H", [box("b")]), group("I", [box("c")])]
        for direction in directions {
            let picture = draw(nodes, [arrow("c>b"), arrow("b>a")], LayoutOptions(algorithm: .mrtree, direction: direction))
            let places = ["I", "H", "G"].map { id -> Double in
                let frame = picture.frame(id)
                return switch direction {
                case .topToBottom: frame.minY
                case .bottomToTop: -frame.maxY
                case .leftToRight: frame.minX
                case .rightToLeft: -frame.maxX
                }
            }
            XCTAssertEqual(places, places.sorted(), "\(direction)")
            XCTAssertEqual(zip(places.dropFirst(), places).map { $0 - $1 }, direction.isVertical ? [130, 130] : [170, 170], "\(direction)")
            XCTAssertEqual(picture.roughProblems, [], "\(direction)")
        }
    }

    /// Between the two groups is room for the line, and for its text.
    func test_lineOfATreeTurnsOutsideOfGroups() {
        for direction in directions {
            let picture = draw(
                [group("G", [box("a", 80, 300), box("b", 300, 80)]), group("H", [box("c")]), box("D")],
                [arrow("a>c", label: text), arrow("G>D", label: text), arrow("H>D", label: text)], LayoutOptions(algorithm: .mrtree, direction: direction)
            )
            XCTAssertEqual(picture.roughProblems, [], "\(direction)")
            for edge in picture.result.edges {
                let ends = [edge.source, edge.target].map { picture.groups[$0]!.first ?? $0 }
                let bends = edge.points.dropFirst().dropLast(), middle = CGPoint(x: edge.label!.x, y: edge.label!.y)
                for id in ends {
                    XCTAssertFalse(picture.frame(id).insetBy(dx: 0.01, dy: 0.01).contains(middle), "\(direction): text of \(edge.id) in \(id)")
                    for bend in bends { XCTAssertFalse(picture.frame(id).insetBy(dx: 0.01, dy: 0.01).contains(CGPoint(x: bend.x, y: bend.y)), "\(direction): \(edge.id) turns in \(id)") }
                }
            }
        }
    }

    func test_arrowBetweenAGroupAndABoxInside() {
        for algorithm in algorithms {
            for title in [nil, LabelSize(width: 60, height: 18)] {
                let picture = draw(
                    [group("G", title: title, [box("a"), group("H", [box("b")])]), box("X")],
                    [arrow("G>a", label: text), arrow("a>G"), arrow("b>G"), arrow("a>X")], LayoutOptions(algorithm: algorithm)
                )
                XCTAssertEqual(picture.roughProblems, [], "\(algorithm)")
                // On the shortest way to the border, but not through the title
                let frame = picture.frame("G"), line = picture.line("b>G")
                XCTAssertEqual(line[0].distance(to: line[1]), 40, accuracy: 1e-6, "\(algorithm)")
                if title != nil {
                    for id in ["G>a", "a>G", "b>G"] { XCTAssertFalse(picture.line(id).contains { abs($0.y - frame.minY) < 1 }, "\(algorithm) \(id)") }
                }
            }
        }
    }

    /// The box at the top is nearer to the upper border than to the sides, but there can be the title.
    func test_arrowToTheUpperBorder() {
        let content = [box("a"), box("b"), box("c")], arrows = [arrow("a>b"), arrow("a>c")]
        for (title, line) in [(nil, [Point(x: 125, y: 0), Point(x: 125, y: 20)]), (text, [Point(x: 0, y: 56), Point(x: 85, y: 56)])] {
            let picture = draw([group("G", title: title, content, arrows)], [arrow("G>a")], LayoutOptions(algorithm: .mrtree))
            XCTAssertEqual(picture.line("G>a"), line)
        }
    }

    /// A graph without groups stays as the algorithm places it, also with boxes on each other. With a group it is different.
    func test_boxesOverlapOnlyWithoutGroups() {
        for algorithm in [LayoutAlgorithm.stress, .force] {
            let nodes = ["A", "B", "C"].map { box($0, 200, 200) }, options = LayoutOptions(algorithm: algorithm)
            XCTAssertTrue(draw(nodes, [arrow("A>B")], options).frame("A").intersects(draw(nodes, [arrow("A>B")], options).frame("B")), "\(algorithm)")
            for grouped in [[group("G", nodes)], nodes + [group("G", [box("a")])]] {
                let picture = draw(grouped, [arrow("A>B")], options)
                XCTAssertEqual(picture.roughProblems, [], "\(algorithm)")
                for (a, b) in [("A", "B"), ("A", "C"), ("B", "C")] {
                    let (a, b) = (picture.frame(a), picture.frame(b))
                    XCTAssertGreaterThanOrEqual(max(a.minX - b.maxX, b.minX - a.maxX, a.minY - b.maxY, b.minY - a.maxY), 50 - 1e-9, "\(algorithm)")
                }
            }
        }
    }

    func test_spreadBoxesKeepTheirOrder() {
        let small = Size(width: 40, height: 20)
        // Enough space: nothing moves.
        let far = [Point(x: 0, y: 0), Point(x: 50, y: 3), Point(x: 7, y: 33)]
        XCTAssertEqual(GroupedLayout.spread(far, sizes: [small, small, small], space: 10), far)
        // Three in a row push each other apart, and the one in the middle stays.
        let near = GroupedLayout.spread([Point(x: 20, y: 0), Point(x: 0, y: 0), Point(x: 10, y: 0)], sizes: [small, small, small], space: 10)
        XCTAssertEqual(near, [Point(x: 60, y: 0), Point(x: -40, y: 0), Point(x: 10, y: 0)])
        // Not further than needed: the lower one is nearer to its place below.
        let crossed = GroupedLayout.spread([Point(x: 0, y: 0), Point(x: 10, y: 10)], sizes: [small, small], space: 10)
        XCTAssertEqual(crossed, [Point(x: 0, y: -10), Point(x: 10, y: 20)])
        // At one place the first one goes to the left.
        let same = GroupedLayout.spread([Point(x: 5, y: 5), Point(x: 5, y: 5)], sizes: [small, Size(width: 100, height: 100)], space: 0)
        XCTAssertEqual(same, [Point(x: -30, y: 5), Point(x: 40, y: 5)])
    }

    func test_deepGroupsOnASmallStack() {
        let depth = 1_000
        var node = box("x")
        for level in 0..<depth { node = group("\(level)", [node]) }
        for algorithm in algorithms {
            let graph = LayoutGraph(nodes: [node, box("y")], edges: [arrow("x>y"), arrow("0>x"), arrow("x>999")], options: LayoutOptions(algorithm: algorithm))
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
            XCTAssertEqual(result!.nodes[0].height, Double(40 * depth + 40), "\(algorithm)")
            XCTAssertEqual(result?.edges.map(\.points.count), [2, 2, 2], "\(algorithm)")
        }
    }

    // MARK: - Boxes of different sizes

    /// The line turns in the middle between the two boxes. So it runs through none of the others, and its head points along the flow.
    func test_lineOfATreeTurnsBetweenTheBoxes() {
        for direction in directions {
            let isUpright = [.topToBottom, .bottomToTop].contains(direction)
            func box(_ id: String, _ length: Double) -> LayoutNode { LayoutNode(id: id, width: isUpright ? 40 : length, height: isUpright ? length : 40, shape: .rectangle) }
            let picture = draw(
                [box("P", 40), box("A", 200), box("B", 40), box("C", 120)], ["P>A", "P>B", "P>C"].map { arrow($0, label: text) },
                LayoutOptions(algorithm: .mrtree, direction: direction)
            )
            /// How far down the flow a place is, from the border of the box at the top
            func depth(_ point: Point) -> Double {
                let top = picture.frame("P")
                return switch direction {
                case .topToBottom: point.y - top.maxY
                case .bottomToTop: top.minY - point.y
                case .leftToRight: point.x - top.maxX
                case .rightToLeft: top.minX - point.x
                }
            }
            XCTAssertEqual(picture.line("P>A").map(depth), [0, 25, 25, 50], "\(direction)")
            XCTAssertEqual(picture.line("P>B").map(depth), [0, 50], "\(direction)")
            XCTAssertEqual(picture.line("P>C").map(depth), [0, 25, 25, 50], "\(direction)")
            for id in ["P>A", "P>B", "P>C"] {
                let line = picture.line(id), middle = Point(x: (line[0].x + line.last!.x) / 2, y: (line[0].y + line.last!.y) / 2)
                XCTAssertEqual(Point(x: picture.text(id).midX, y: picture.text(id).midY), middle, "\(direction) \(id)")
            }
        }
    }

    /// The text is in the middle of the part that a person sees, also at a large box.
    func test_textInTheMiddleOfTheLine() {
        for algorithm in algorithms {
            for direction in directions {
                let options = LayoutOptions(algorithm: algorithm, direction: direction, stressOptions: StressOptions(desiredEdgeLength: 400), forceOptions: ForceOptions(repulsion: 500_000))
                let picture = draw([box("A"), box("B", 300, 300)], [arrow("A>B", label: text)], options), line = picture.line("A>B")
                XCTAssertEqual(picture.roughProblems, [], "\(algorithm) \(direction)")
                XCTAssertEqual(picture.text("A>B").midX, (line[0].x + line[1].x) / 2, accuracy: 1e-6, "\(algorithm) \(direction)")
                XCTAssertEqual(picture.text("A>B").midY, (line[0].y + line[1].y) / 2, accuracy: 1e-6, "\(algorithm) \(direction)")
            }
        }
    }

    /// Boxes that lie on each other have no line between them. The text is in the middle of the part that both of them cover.
    func test_textOfBoxesThatLieOnEachOther() {
        for algorithm in [LayoutAlgorithm.stress, .force] {
            for direction in directions {
                let options = LayoutOptions(algorithm: algorithm, direction: direction)
                let even = draw([box("A", 200, 200), box("B", 200, 200)], [arrow("A>B", label: text)], options), (a, b) = (even.frame("A"), even.frame("B"))
                XCTAssertTrue(a.intersects(b), "\(algorithm) \(direction)")
                XCTAssertEqual(even.text("A>B").midX, (a.midX + b.midX) / 2, accuracy: 1e-6, "\(algorithm) \(direction)")
                XCTAssertEqual(even.text("A>B").midY, (a.midY + b.midY) / 2, accuracy: 1e-6, "\(algorithm) \(direction)")
                for ends in ["A>B", "B>A"] {
                    let picture = draw([box("A", 100, 60), box("B", 400, 300)], [arrow(ends, label: text)], options), middle = CGPoint(x: picture.text(ends).midX, y: picture.text(ends).midY)
                    XCTAssertTrue(picture.frame("A").intersection(picture.frame("B")).contains(middle), "\(algorithm) \(direction) \(ends)")
                }
            }
        }
    }

    /// Beside an upright line, the texts at its ends stand on the right, and beside a level one below.
    func test_sideOfTheTextsAtTheEnds() {
        for direction in directions {
            let picture = draw([box("A"), box("B")], [arrow("A>B", start: text, end: text)], LayoutOptions(algorithm: .mrtree, direction: direction))
            let line = picture.line("A>B")
            for text in [picture.startText("A>B"), picture.endText("A>B")] {
                XCTAssertEqual(line[0].x == line[1].x ? text.minX - line[0].x : text.minY - line[0].y, 8, "\(direction)")
            }
        }
    }

    /// Boxes that lie on each other move apart, and the text stays on the line between their middles.
    func test_textStaysOnTheLineOfBoxesThatMoveApart() {
        for algorithm in [LayoutAlgorithm.stress, .force] {
            for (wide, high) in [(400.0, 300.0), (150, 300), (300, 60)] {
                let pictures = [[], [PostProcessor.sporeOverlap]].map {
                    draw([box("A", 200, 60), box("B", wide, high)], [arrow("A>B", label: text)], LayoutOptions(algorithm: algorithm, postProcessors: $0))
                }
                XCTAssertNotEqual(pictures[0].result.nodes, pictures[1].result.nodes, "\(algorithm) \(wide) x \(high)")
                let middles = [pictures[1].frame("A"), pictures[1].frame("B"), pictures[1].text("A>B")].map { Point(x: $0.midX, y: $0.midY) }
                XCTAssertEqual(middles[2].distance(to: Segment(from: middles[0], to: middles[1])), 0, accuracy: 1e-6, "\(algorithm) \(wide) x \(high)")
            }
        }
        // Without a repulsion, both boxes begin at the same place.
        let options = LayoutOptions(algorithm: .force, postProcessors: [.sporeOverlap], forceOptions: ForceOptions(repulsion: 0))
        let picture = draw([box("A"), box("B")], [arrow("A>B", label: text)], options)
        XCTAssertEqual(picture.text("A>B").midX, (picture.frame("A").midX + picture.frame("B").midX) / 2, accuracy: 1e-6)
        XCTAssertEqual(picture.text("A>B").midY, (picture.frame("A").midY + picture.frame("B").midY) / 2, accuracy: 1e-6)
    }

    // MARK: - Arrows between the same two boxes

    func test_arrowsInBothDirectionsRunSideBySide() {
        for algorithm in algorithms {
            for direction in directions {
                for nodes in [[box("A"), box("B")], [box("A", 80, 40), box("B", 200, 90), box("C")], [box("A", 70, 10), box("B", 10, 70)]] {
                    let arrows = [arrow("A>B"), arrow("B>A")] + (nodes.count > 2 ? [arrow("A>C"), arrow("C>A"), arrow("A>C", id: "again")] : [])
                    let picture = draw(nodes, arrows, LayoutOptions(algorithm: algorithm, direction: direction, postProcessors: [.sporeOverlap]))
                    XCTAssertEqual(picture.roughProblems, [], "\(algorithm) \(direction)")
                }
            }
        }
        // They are as far apart as other lines beside each other.
        for (spacing, distance) in [(10.0, 10.0), (4, 4), (100, 80.0 / 3)] {
            let options = LayoutOptions(algorithm: .mrtree, spacing: SpacingOptions(nodeSpacing: 50, rankSpacing: 50, edgeSpacing: spacing, groupPadding: 20))
            let picture = draw([box("A"), box("B")], [arrow("A>B"), arrow("B>A")], options)
            let places = [picture.line("A>B")[0].x, picture.line("B>A")[0].x]
            XCTAssertEqual(abs(places[0] - places[1]), distance, accuracy: 1e-9)
            XCTAssertEqual(places[0] + places[1], 80, accuracy: 1e-9)
        }
        // Both of them reach a narrow box, too.
        for (a, b) in [(6.0, 80.0), (80, 6)] {
            let picture = draw([box("A", a), box("B", b)], [arrow("A>B"), arrow("A>B", id: "again")], LayoutOptions(algorithm: .mrtree))
            XCTAssertEqual(picture.line("A>B").map(\.x), [41, 41])
            XCTAssertEqual(picture.line("again").map(\.x), [39, 39])
        }
    }

    /// The texts stand one below the other. Those on the left and on the right are beside their lines, and the one between them is on its own.
    func test_threeArrowsBetweenTheSameBoxes() {
        let end = LabelSize(width: 10, height: 15)
        for algorithm in algorithms {
            let options = LayoutOptions(
                algorithm: algorithm, spacing: SpacingOptions(nodeSpacing: 50, rankSpacing: 120, edgeSpacing: 10, groupPadding: 20),
                stressOptions: StressOptions(desiredEdgeLength: 250), forceOptions: ForceOptions(repulsion: 300_000)
            )
            let picture = draw([box("A"), box("B")], [arrow("B>A"), arrow("A>B", label: text, start: end), arrow("B>A", id: "again")], options)
            XCTAssertEqual(picture.roughProblems, [], "\(algorithm)")
            // The one in the middle has its texts where an arrow that is alone has them.
            let alone = draw([box("A"), box("B")], [arrow("A>B", label: text, start: end)], options)
            let places = [picture, alone].map { picture -> [Double] in
                let line = picture.line("A>B"), (middle, start) = (picture.text("A>B"), picture.startText("A>B"))
                return [middle.midX - (line[0].x + line[1].x) / 2, middle.midY - (line[0].y + line[1].y) / 2, start.midX - line[0].x, start.midY - line[0].y]
            }
            for (a, b) in zip(places[0], places[1]) { XCTAssertEqual(a, b, accuracy: 1e-9, "\(algorithm)") }
        }
        let picture = draw([box("A"), box("B")], ["1", "2", "3"].map { arrow("A>B", id: $0, label: text) }, LayoutOptions(algorithm: .mrtree))
        let middle = picture.frame("A").midX
        XCTAssertEqual(["1", "2", "3"].map { picture.line($0)[0].x - middle }, [10, 0, -10])
        XCTAssertEqual(["1", "2", "3"].map { picture.text($0).midY }, [52.5, 65, 77.5]) // The lines go from 40 to 90.
        XCTAssertEqual([picture.text("1").minX, picture.text("2").midX, picture.text("3").maxX].map { $0 - middle }, [14, 0, -14])
    }

    /// In a narrow gap, lines side by side turn inside of the boxes. The texts are still at the part that a person sees.
    func test_textsInANarrowGap() {
        let options = LayoutOptions(algorithm: .mrtree, spacing: SpacingOptions(nodeSpacing: 50, rankSpacing: 4, edgeSpacing: 10, groupPadding: 20))
        let picture = draw([box("A", 300, 40), box("B"), box("C")], [arrow("A>B", label: text), arrow("A>B", id: "again", label: text), arrow("A>C")], options)
        XCTAssertEqual([picture.frame("A"), picture.frame("B")], [CGRect(x: 0, y: 0, width: 300, height: 40), CGRect(x: 45, y: 44, width: 80, height: 40)])
        // The first one turns beside B, so it can be seen from (155, 40) over (155, 47) to (125, 47). The other one turns in A, and
        // can be seen from (80, 40) to (80, 44).
        XCTAssertEqual(picture.text("A>B"), CGRect(x: 113.5, y: 51, width: 60, height: 16))
        XCTAssertEqual(picture.text("again"), CGRect(x: 16, y: 34, width: 60, height: 16))
    }

    /// An arrow from a box to itself has no line here, so nothing can run beside it. Its texts stand outside of the box.
    func test_arrowsFromABoxToItself() {
        for algorithm in algorithms {
            let end = LabelSize(width: 10, height: 15)
            let picture = draw([box("A")], ["1", "2"].map { arrow("A>A", id: $0, start: end) }, LayoutOptions(algorithm: algorithm))
            XCTAssertEqual(picture.startText("1"), picture.startText("2"), "\(algorithm)")
            XCTAssertFalse(picture.startText("1").intersects(picture.frame("A")), "\(algorithm)")
            XCTAssertEqual(picture.result.size, Size(width: 80, height: 40), "\(algorithm)")
        }
    }

    /// No text lies on another one or on the line of another one, and all are inside of the picture.
    func test_textsOfArrowsInBothDirections() {
        for algorithm in algorithms {
            for direction in directions {
                let end = LabelSize(width: 10, height: 15)
                // Long lines, because nothing makes room for texts between the boxes
                let options = LayoutOptions(
                    algorithm: algorithm, direction: direction, spacing: SpacingOptions(nodeSpacing: 50, rankSpacing: 120, edgeSpacing: 10, groupPadding: 20),
                    stressOptions: StressOptions(desiredEdgeLength: 250), forceOptions: ForceOptions(repulsion: 300_000)
                )
                let picture = draw([box("A"), box("B")], ["A>B", "B>A"].map { arrow($0, label: text, start: end, end: end) }, options)
                XCTAssertEqual(picture.roughProblems, [], "\(algorithm) \(direction)")
                let page = CGRect(x: 0, y: 0, width: picture.result.size.width, height: picture.result.size.height)
                let texts = picture.result.edges.flatMap { edge in edge.texts.map { (edge: edge.id, frame: $0.frame) } }
                XCTAssertEqual(texts.count, 6)
                for (n, a) in texts.enumerated() {
                    XCTAssertTrue(page.insetBy(dx: -0.01, dy: -0.01).contains(a.frame), "\(algorithm) \(direction): \(a) is outside of the picture")
                    for b in texts[(n + 1)...] { XCTAssertFalse(a.frame.covers(b.frame), "\(algorithm) \(direction): \(a) and \(b)") }
                    for edge in picture.result.edges {
                        XCTAssertFalse(edge.segments.contains { a.frame.isCrossed(by: $0) }, "\(algorithm) \(direction): \(edge.id) runs through \(a)")
                    }
                    // Each text is nearer to its own line.
                    let distances = picture.result.edges.sorted { first, _ in first.id == a.edge }.map { edge in edge.segments.map { a.frame.distance(to: $0) }.min()! }
                    XCTAssertLessThan(distances[0], distances[1], "\(algorithm) \(direction): \(a)")
                }
            }
        }
    }

    /// An arrow to a group points to its middle, and there can be a box.
    func test_arrowsToAGroupAndToTheBoxInside() {
        for algorithm in algorithms {
            for title in [nil, LabelSize(width: 60, height: 18)] {
                for direction in directions {
                    for (content, id, other) in [(["a"], "a>X", "X>G"), (["a"], "a>X", "G>X"), (["a", "b"], "G>X", "a>X"), (["a", "b"], "G>X", "b>X")] {
                        let picture = draw(
                            [group("G", title: title, content.map { box($0) }), box("X")], [arrow(id), arrow(other)], LayoutOptions(algorithm: algorithm, direction: direction)
                        )
                        let name = "\(algorithm) \(direction) \(id) \(other)"
                        XCTAssertEqual(picture.ids, ["G"] + content + ["X"], name)
                        XCTAssertEqual(picture.roughProblems, [], name)
                        let (a, b) = (picture.result.edges[0].segments, picture.result.edges[1].segments)
                        XCTAssertFalse(a.contains { a in b.contains { a.shares($0) || a.crosses($0) } }, name)
                    }
                }
            }
        }
    }

    /// Without an arrow to the group itself, the arrows from its boxes have different ways, and each one points to the middle.
    func test_arrowsFromTwoBoxesOfAGroup() {
        let picture = draw([group("G", [box("a"), box("b")]), box("X")], [arrow("a>X"), arrow("b>X")], LayoutOptions(algorithm: .mrtree))
        for id in ["a>X", "b>X"] {
            XCTAssertEqual(picture.line(id)[0].x, picture.frame(String(id.prefix(1))).midX)
            XCTAssertEqual(picture.line(id).last!.x, picture.frame("X").midX)
        }
    }

    /// A plain picture stays as large as its boxes, also if a text stands out of it.
    func test_pictureGrowsForTextsBesideLines() {
        for algorithm in algorithms {
            let wide = LabelSize(width: 1_000, height: 1_000), options = LayoutOptions(algorithm: algorithm)
            let one = arrow("A>B", label: wide), boxes = draw([box("A"), box("B")], [arrow("A>B")], options).result.size
            // Two arrows to a box that is not there are no lines side by side, and neither are two from a box to itself.
            for arrows in [[one], [one, arrow("A>x"), arrow("x>A")], [one, arrow("A>A"), arrow("A>A", id: "again")]] {
                XCTAssertEqual(draw([box("A"), box("B")], arrows, options).result.size, boxes, "\(algorithm)")
            }
            for picture in [
                draw([box("A"), box("B")], [one, arrow("B>A", label: wide)], options), draw([group("G", [box("A")]), box("B")], [one], options),
            ] {
                let page = CGRect(x: -0.01, y: -0.01, width: picture.result.size.width + 0.02, height: picture.result.size.height + 0.02)
                XCTAssertTrue(picture.result.edges.flatMap(\.texts).allSatisfy { page.contains($0.frame) }, "\(algorithm)")
            }
        }
    }

    // MARK: - Random graphs

    func test_randomGraphsWithGroups() {
        for seed in 1...300 {
            var dice = Dice(state: UInt64(seed) << 20)
            var ids: [String] = []

            func boxes(depth: Int) -> [LayoutNode] {
                (0..<Int.random(in: 1...4, using: &dice)).map { _ in
                    let id = "n\(ids.count)"
                    ids.append(id)
                    guard depth < 3, ids.count == 1 || dice.chance(35) else { return dice.box(id) }
                    let title = dice.chance(50) ? LabelSize(width: .random(in: 20...200, using: &dice).rounded(), height: 18) : nil
                    let direction: LayoutFlowDirection? = dice.chance(30) ? dice.options().direction : nil
                    return group(id, title: title, options: NodeOptions(direction: direction), boxes(depth: depth + 1))
                }
            }

            let nodes = boxes(depth: 0)
            var arrows = dice.arrows(.random(in: 1...(ids.count + 2), using: &dice), between: ids, loops: 0, endTexts: seed % 2 * 30)
            for (number, edge) in arrows.enumerated() where dice.chance(20) {
                arrows.append(LayoutEdge(id: "back \(number)", source: edge.target, target: edge.source, label: edge.label))
            }
            var options = dice.options()
            if dice.chance(50) {
                options.spacing = SpacingOptions(
                    nodeSpacing: .random(in: 0...80, using: &dice), rankSpacing: .random(in: 0...80, using: &dice),
                    edgeSpacing: .random(in: 2...20, using: &dice), groupPadding: .random(in: 0...40, using: &dice)
                )
                options.postProcessors = [.sporeOverlap]
            }
            for algorithm in algorithms {
                options.algorithm = algorithm
                let graph = LayoutGraph(nodes: nodes, edges: arrows, options: options)
                let picture = Picture(graph)
                XCTAssertEqual(picture.ids, ids, "seed \(seed), \(algorithm)")
                XCTAssertEqual(picture.result.edges.map(\.id), arrows.map(\.id), "seed \(seed), \(algorithm)")
                XCTAssertEqual(picture.roughProblems, [], "seed \(seed), \(algorithm), \(options.direction)")
                XCTAssertEqual(LayoutEngine().layout(graph), picture.result, "seed \(seed), \(algorithm)")
            }
        }
    }
}
