import XCTest
@testable import LayoutEngine

// MARK: - Stress Algorithm Tests

final class StressAlgorithmTests: XCTestCase {

    func test_SA01_twoNodes() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .stress)
        )
        let result = StressAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x + 20, y: a.y + 20).distance(to: Point(x: b.x + 20, y: b.y + 20))
        XCTAssertGreaterThan(dist, 50)
    }

    func test_SA02_triangle() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "C", width: 40, height: 40, shape: .circle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "A", target: "B"),
                LayoutEdge(id: "e2", source: "B", target: "C"),
                LayoutEdge(id: "e3", source: "A", target: "C")
            ],
            options: LayoutOptions(algorithm: .stress)
        )
        let result = StressAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)
        let positions = result.nodes.map { Point(x: $0.x, y: $0.y) }
        for i in 0..<positions.count {
            for j in (i+1)..<positions.count {
                XCTAssertGreaterThan(positions[i].distance(to: positions[j]), 20)
            }
        }
    }

    func test_SA03_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .stress))
        let result = StressAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }
}

// MARK: - Force Algorithm Tests

final class ForceAlgorithmTests: XCTestCase {

    func test_FA01_twoNodesSeparate() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .force)
        )
        let result = ForceAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertGreaterThan(dist, 10)
    }

    func test_FA02_disconnectedRepel() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [],
            options: LayoutOptions(algorithm: .force)
        )
        let result = ForceAlgorithm.layout(graph)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        let dist = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertGreaterThan(dist, 30)
    }

    func test_FA03_noBarnesHut() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "A", width: 40, height: 40, shape: .circle),
                LayoutNode(id: "B", width: 40, height: 40, shape: .circle)
            ],
            edges: [LayoutEdge(id: "e1", source: "A", target: "B")],
            options: LayoutOptions(algorithm: .force, forceOptions: ForceOptions(useBarnesHut: false))
        )
        let result = ForceAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 2)
    }

    func test_FA04_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .force))
        let result = ForceAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }

    /// With a theta of 0 no square stands for the boxes in it, so the sum is the one of all single forces.
    func test_quadTreeAddsUpAllForces() {
        var dice = Dice(state: 1)
        let places = (0..<50).map { _ in Point(x: .random(in: 0...1000, using: &dice), y: .random(in: 0...1000, using: &dice)) }
        var tree = QuadTree(bounds: (0, 0, 1000, 1000))
        for (number, place) in places.enumerated() { tree.insert(index: number, x: place.x, y: place.y) }
        for place in places {
            var sum = Point(x: 0, y: 0)
            for other in places where other != place {
                let distance = place.distance(to: other)
                sum.x -= 300 * (other.x - place.x) / (distance * distance * distance)
                sum.y -= 300 * (other.y - place.y) / (distance * distance * distance)
            }
            let found = tree.calculateForce(px: place.x, py: place.y, repulsion: 300, theta: 0)
            XCTAssertEqual(found.fx, sum.x, accuracy: 1e-9)
            XCTAssertEqual(found.fy, sum.y, accuracy: 1e-9)
        }
    }
}

// MARK: - MRTree Algorithm Tests

final class MRTreeAlgorithmTests: XCTestCase {

    func test_MT01_simpleTree() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "R", target: "A"),
                LayoutEdge(id: "e2", source: "R", target: "B")
            ],
            options: LayoutOptions(algorithm: .mrtree, direction: .topToBottom)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 3)

        let r = result.nodes.first { $0.id == "R" }!
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        XCTAssertLessThan(r.y, a.y)
        XCTAssertLessThan(r.y, b.y)
        XCTAssertEqual(a.y, b.y, accuracy: 1e-6)
        XCTAssertNotEqual(a.x, b.x)
    }

    func test_MT02_forest() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R1", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "R2", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "B", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [
                LayoutEdge(id: "e1", source: "R1", target: "A"),
                LayoutEdge(id: "e2", source: "R2", target: "B")
            ],
            options: LayoutOptions(algorithm: .mrtree)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 4)
    }

    func test_MT03_leftToRight() {
        let graph = LayoutGraph(
            nodes: [
                LayoutNode(id: "R", width: 60, height: 40, shape: .rectangle),
                LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle)
            ],
            edges: [LayoutEdge(id: "e1", source: "R", target: "A")],
            options: LayoutOptions(algorithm: .mrtree, direction: .leftToRight)
        )
        let result = MRTreeAlgorithm.layout(graph)
        let r = result.nodes.first { $0.id == "R" }!
        let a = result.nodes.first { $0.id == "A" }!
        XCTAssertLessThan(r.x, a.x)
    }

    func test_MT04_emptyGraph() {
        let graph = LayoutGraph(nodes: [], edges: [], options: LayoutOptions(algorithm: .mrtree))
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertTrue(result.nodes.isEmpty)
    }

    func test_MT05_singleNode() {
        let graph = LayoutGraph(
            nodes: [LayoutNode(id: "A", width: 60, height: 40, shape: .rectangle)],
            edges: [],
            options: LayoutOptions(algorithm: .mrtree)
        )
        let result = MRTreeAlgorithm.layout(graph)
        XCTAssertEqual(result.nodes.count, 1)
        XCTAssertEqual(result.nodes[0].x, 0, accuracy: 1e-6)
        XCTAssertEqual(result.nodes[0].y, 0, accuracy: 1e-6)
    }

    // MARK: Graphs that are not trees

    private func tree(_ arrows: [String], _ direction: LayoutFlowDirection = .topToBottom) -> Picture {
        let ends = Set(arrows.flatMap { $0.split(separator: ">").map(String.init) }).subtracting(["unknown"])
        return draw(ends.sorted().map { box($0) }, arrows.map { arrow($0) }, LayoutOptions(algorithm: .mrtree, direction: direction))
    }

    func test_MT06_arrowBackToABoxAbove() {
        let picture = tree(["A>B", "B>C", "C>B"])
        XCTAssertEqual(["A", "B", "C"].map { picture.frame($0).minY }, [0, 90, 180])
        XCTAssertEqual(picture.line("C>B").count, 2)
    }

    func test_MT07_circleWithoutARoot() {
        let picture = tree(["A>B", "B>C", "C>A", "X>Y"])
        XCTAssertEqual(["A", "B", "C"].map { picture.frame($0).minY }, [0, 90, 180])
        XCTAssertGreaterThanOrEqual(picture.frame("X").minX, picture.frame("A").maxX + 50)
    }

    func test_MT08_circleHangsBelowARoot() {
        let picture = tree(["A>B", "B>A", "C>A"])
        XCTAssertEqual(["C", "A", "B"].map { picture.frame($0).minY }, [0, 90, 180])
    }

    func test_MT09_boxesOfDifferentSizes() {
        for direction in [LayoutFlowDirection.topToBottom, .bottomToTop] {
            let picture = draw([box("A", 200, 100), box("B")], [arrow("A>B")], LayoutOptions(algorithm: .mrtree, direction: direction))
            let (a, b) = (picture.frame("A"), picture.frame("B"))
            XCTAssertEqual(a.midX, b.midX, "\(direction)")
            XCTAssertEqual(direction == .topToBottom ? b.minY - a.maxY : a.minY - b.maxY, 50, "\(direction)")
        }
    }

    func test_MT10_boxWithTwoParentsHangsBelowTheFirst() {
        // An arrow from A to itself changes nothing.
        let picture = tree(["A>A", "A>C", "B>C", "B>D"])
        XCTAssertEqual(picture.frame("C").midX, picture.frame("A").midX)
        XCTAssertEqual(picture.frame("D").midX, picture.frame("B").midX)
        XCTAssertEqual(picture.line("B>C").count, 4)
    }

    func test_MT11_shortWayDownCounts() {
        // C is a child of A, although B reaches it too. Below B, the arrow from A would run behind B.
        let picture = tree(["A>B", "B>C", "A>C"])
        XCTAssertEqual(picture.frame("B").minY, picture.frame("C").minY)
        XCTAssertEqual(picture.line("B>C"), [Point(x: 80, y: 110), Point(x: 130, y: 110)])
    }

    func test_MT12_arrowsToAnUnknownBoxAndToTheSameBox() {
        let arrows = [arrow("A>unknown", label: LabelSize(width: 60, height: 16)), arrow("unknown>B"), arrow("A>A"), arrow("A>B")]
        let picture = draw([box("A"), box("B")], arrows, LayoutOptions(algorithm: .mrtree))
        XCTAssertEqual(picture.frame("B").minY - picture.frame("A").maxY, 50)
        XCTAssertEqual(picture.result.edges.map(\.id), arrows.map(\.id))
        XCTAssertEqual(picture.line("A>unknown"), [])
        XCTAssertNil(picture.result.edges[0].label)
    }

    /// The layouts without room for texts put them beside the first and the last piece of the line.
    func test_textsAtTheEndsInOtherLayouts() {
        for algorithm in [LayoutAlgorithm.mrtree, .stress, .force] {
            for direction in [LayoutFlowDirection.topToBottom, .leftToRight] {
                let ends = [arrow("A>B", start: LabelSize(width: 10, height: 15), end: LabelSize(width: 30, height: 15)), arrow("C>A", end: LabelSize(width: 10, height: 15))]
                let picture = draw(["A", "B", "C"].map { box($0) }, ends, LayoutOptions(algorithm: algorithm, direction: direction))
                let name = "\(algorithm) \(direction)"
                for (text, line, id) in [(picture.startText("A>B"), "A>B", "A"), (picture.endText("A>B"), "A>B", "B"), (picture.endText("C>A"), "C>A", "A")] {
                    let points = picture.line(line), distance = zip(points, points.dropFirst()).map { text.distance(to: Segment(from: $0, to: $1)) }.min()!
                    XCTAssertEqual(distance, 8, accuracy: algorithm == .force ? 3 : 1e-6, name)
                    XCTAssertLessThan(text.distance(to: picture.frame(id)), 9, name)
                }
                XCTAssertEqual([picture.startText("A>B").width, picture.endText("A>B").width], [10, 30], name)
                XCTAssertNil(picture.result.edges[1].sourceLabel, name)
            }
        }
        // No line, no texts
        let lost = draw([box("A")], [arrow("A>unknown", start: LabelSize(width: 10, height: 15))], LayoutOptions(algorithm: .mrtree))
        XCTAssertNil(lost.result.edges[0].sourceLabel)
        // An arrow from a box to itself has a line without a length here.
        let loop = draw([box("A")], [arrow("A>A", start: LabelSize(width: 10, height: 15))], LayoutOptions(algorithm: .stress))
        XCTAssertTrue(loop.startText("A>A").midX.isFinite)
    }

    func test_arrowsWithoutAnyBox() {
        for algorithm in [LayoutAlgorithm.layered, .mrtree, .stress, .force] {
            let text = LabelSize(width: 10, height: 15)
            let result = draw([], [arrow("A>B", label: text, start: text, end: text)], LayoutOptions(algorithm: algorithm)).result
            // As in a graph with other boxes, the arrow is there, but it has no line.
            let edge = PositionedEdge(id: "A>B", source: "A", target: "B", points: [], label: nil)
            XCTAssertEqual(result, LayoutResult(nodes: [], edges: [edge], size: Size(width: 0, height: 0)), "\(algorithm)")
        }
    }

    func test_MT13_longChainOnASmallStack() {
        let count = 10_000
        let nodes = (0..<count).map { box("\($0)") }, arrows = (1..<count).map { arrow("\($0 - 1)>\($0)") }
        let graph = LayoutGraph(nodes: nodes, edges: arrows, options: LayoutOptions(algorithm: .mrtree))
        let done = expectation(description: "layout")
        let thread = Thread {
            XCTAssertEqual(LayoutEngine().layout(graph).size.height, Double(count * 90 - 50))
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 60)
    }

    func test_MT14_noBoxesOverlapInAnyDirection() {
        let arrows = ["A>B", "A>C", "B>D", "C>D", "D>A", "C>E", "X>E", "E>X", "Y>Z", "Z>Y"]
        for direction in [LayoutFlowDirection.topToBottom, .leftToRight, .bottomToTop, .rightToLeft] {
            let picture = tree(arrows, direction), ids = ["A", "B", "C", "D", "E", "X", "Y", "Z"]
            for (number, a) in ids.enumerated() {
                for b in ids[(number + 1)...] { XCTAssertFalse(picture.frame(a).intersects(picture.frame(b)), "\(direction): \(a) and \(b)") }
            }
        }
    }

    func test_MT15_deepNodesStartANewTree() {
        let options = LayoutOptions(algorithm: .mrtree, mrtreeOptions: MRTreeOptions(treeLevel: 1))
        let picture = draw(["A", "B", "C", "D"].map { box($0) }, ["A>B", "B>C", "C>D"].map { arrow($0) }, options)
        XCTAssertEqual(["A", "B", "C", "D"].map { picture.frame($0).minY }, [0, 90, 0, 90])
        XCTAssertGreaterThanOrEqual(picture.frame("C").minX, picture.frame("A").maxX + 50)
    }
}

// MARK: - All Algorithms

final class AllAlgorithmTests: XCTestCase {

    func test_repeatedIdCountsOnce() {
        for algorithm in [LayoutAlgorithm.layered, .stress, .force, .mrtree] {
            let picture = draw([box("A"), box("B"), box("A", 200, 200)], [arrow("A>B")], LayoutOptions(algorithm: algorithm))
            XCTAssertEqual(picture.result.nodes.map(\.id), ["A", "B"], "\(algorithm)")
            XCTAssertEqual(picture.frame("A").width, 80, "\(algorithm)")
        }
    }

    func test_noLineNoText() {
        for algorithm in [LayoutAlgorithm.layered, .stress, .force, .mrtree] {
            let text = LabelSize(width: 60, height: 16), arrows = ["A>unknown", "unknown>B", "x>y"].map { arrow($0, label: text, start: text, end: text) }
            let picture = draw([box("A"), box("B")], arrows, LayoutOptions(algorithm: algorithm))
            XCTAssertEqual(picture.result.edges.map(\.points), [[], [], []], "\(algorithm)")
            XCTAssertTrue(picture.result.edges.allSatisfy { $0.label == nil && $0.sourceLabel == nil && $0.targetLabel == nil }, "\(algorithm)")
        }
    }

    /// An arrow from a box to itself has a line without a length in these layouts, but its text has a place.
    func test_textOfAnArrowToTheSameBox() {
        for algorithm in [LayoutAlgorithm.stress, .force, .mrtree] {
            let text = LabelSize(width: 60, height: 16)
            let picture = draw([box("A"), box("B")], [arrow("A>A", label: text), arrow("A>A", id: "again", label: text)], LayoutOptions(algorithm: algorithm))
            for id in ["A>A", "again"] {
                let (label, frame) = (picture.text(id), picture.frame("A"))
                XCTAssertEqual([label.midX, label.midY], [frame.midX, frame.midY], "\(algorithm)")
            }
        }
    }
}

// MARK: - Spore Overlap Tests

final class SporeOverlapTests: XCTestCase {

    func test_SO01_overlappingNodesSeparated() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 10, y: 5, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 90, height: 45)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)

        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        let overlapX = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
        let overlapY = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
        let overlaps = overlapX > 0 && overlapY > 0
        XCTAssertFalse(overlaps)
    }

    func test_SO02_nonOverlappingUnchanged() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 40, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 200, y: 200, width: 40, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 240, height: 240)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!

        let dist_before = Point(x: 0, y: 0).distance(to: Point(x: 200, y: 200))
        let dist_after = Point(x: a.x, y: a.y).distance(to: Point(x: b.x, y: b.y))
        XCTAssertEqual(dist_before, dist_after, accuracy: 1.0)
    }

    func test_SO03_relativeOrderPreserved() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 30, y: 0, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [],
            size: Size(width: 110, height: 40)
        )

        let result = SporeOverlapAlgorithm.process(input, options: .default)
        let a = result.nodes.first { $0.id == "A" }!
        let b = result.nodes.first { $0.id == "B" }!
        XCTAssertLessThan(a.x, b.x)
    }

    func test_SO04_pictureWithoutOverlapsStaysAsItIs() {
        // The boxes do not start at 0, because an arrow passes on the left.
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 30, y: 10, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 30, y: 100, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [PositionedEdge(id: "A>B", source: "A", target: "B", points: [Point(x: 70, y: 50), Point(x: 70, y: 100)], label: nil)],
            size: Size(width: 130, height: 150)
        )
        XCTAssertEqual(SporeOverlapAlgorithm.process(input, options: .default), input)
    }

    func test_SO05_arrowsFollowTheirBoxes() {
        let input = LayoutResult(
            nodes: [
                PositionedNode(id: "A", x: 0, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "B", x: 60, y: 0, width: 80, height: 40, shape: .rectangle, children: []),
                PositionedNode(id: "C", x: 0, y: 200, width: 80, height: 40, shape: .rectangle, children: [])
            ],
            edges: [
                PositionedEdge(
                    id: "A>C", source: "A", target: "C", points: [Point(x: 40, y: 20), Point(x: 40, y: 120), Point(x: 40, y: 220)],
                    label: PositionedLabel(x: 40, y: 120, width: 30, height: 16), targetLabel: PositionedLabel(x: 55, y: 190, width: 10, height: 15)
                ),
                PositionedEdge(
                    id: "C>A", source: "C", target: "A", points: [Point(x: 40, y: 220), Point(x: 40, y: 20)], label: nil,
                    sourceLabel: PositionedLabel(x: 25, y: 190, width: 10, height: 15)
                )
            ],
            size: Size(width: 140, height: 240)
        )
        let result = SporeOverlapAlgorithm.process(input, options: .default)
        let (a, c) = (result.nodes[0], result.nodes[2]), edge = result.edges[0]
        XCTAssertLessThan(a.x, c.x)
        let middle = Point(x: (a.x + c.x) / 2 + 40, y: 120)
        XCTAssertEqual(edge.points, [Point(x: a.x + 40, y: a.y + 20), middle, Point(x: c.x + 40, y: c.y + 20)])
        XCTAssertEqual(edge.label, PositionedLabel(x: middle.x, y: middle.y, width: 30, height: 16))
        XCTAssertEqual(edge.targetLabel, PositionedLabel(x: c.x + 55, y: c.y - 10, width: 10, height: 15))
        XCTAssertEqual(result.edges[1].sourceLabel, PositionedLabel(x: c.x + 25, y: c.y - 10, width: 10, height: 15))
    }
}
