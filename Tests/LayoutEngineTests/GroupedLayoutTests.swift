import XCTest
@testable import LayoutEngine

/// What the stress, force and tree layouts do with groups.
final class GroupedLayoutTests: XCTestCase {

    private let algorithms = [LayoutAlgorithm.stress, .force, .mrtree]
    private let directions = [LayoutFlowDirection.topToBottom, .bottomToTop, .leftToRight, .rightToLeft]
    private let text = LabelSize(width: 60, height: 16)

    // MARK: - Groups

    func test_boxesOfAGroupAreThere() {
        for algorithm in algorithms {
            let inner = group("H", [box("c")])
            let picture = draw(
                [group("G", title: LabelSize(width: 200, height: 18), [box("a"), box("b"), inner], [arrow("a>b")]), box("X")],
                [arrow("X>G"), arrow("b>c")], LayoutOptions(algorithm: algorithm)
            )
            XCTAssertEqual(picture.ids, ["G", "a", "b", "H", "c", "X"], "\(algorithm)")
            XCTAssertEqual(picture.groups["c"], ["G", "H"], "\(algorithm)")
            // The arrows of the graph come first, as in the layered layout.
            XCTAssertEqual(picture.result.edges.map(\.id), ["X>G", "b>c", "a>b"], "\(algorithm)")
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
            let arrows = dice.arrows(.random(in: 1...(ids.count + 2), using: &dice), between: ids, loops: 0, endTexts: seed % 2 * 30)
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
