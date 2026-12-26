import XCTest
@testable import LayoutEngine

/// Numbers that are no lengths, such as the size of a measurement that went wrong. They do not stop a layout.
final class OddNumberTests: XCTestCase {

    private let algorithms = [LayoutAlgorithm.layered, .stress, .force, .mrtree]
    private let oddNumbers = [Double.nan, -40, -.infinity, .infinity, .greatestFiniteMagnitude, .leastNonzeroMagnitude]

    /// Groups in groups, and arrows of all kinds. Everything that can have a text has one, and all options are the default.
    private func graph(_ algorithm: LayoutAlgorithm) -> LayoutGraph {
        let text = LabelSize(width: 60, height: 16)
        func edge(_ ends: String) -> LayoutEdge { arrow(ends, label: text, start: text, end: text) }
        let inner = group("H", title: text, [box("c"), box("d")], [edge("c>d")])
        let options = LayoutOptions(
            algorithm: algorithm, postProcessors: [.sporeOverlap],
            stressOptions: .default, forceOptions: .default, sporeOverlapOptions: .default
        )
        return LayoutGraph(
            nodes: [box("a"), group("G", title: text, options: NodeOptions(spacing: .default), [box("b"), inner], [edge("b>H")]), box("e")],
            edges: [edge("a>b"), edge("b>a"), edge("a>d"), edge("e>e"), edge("G>c"), edge("e>G")], options: options
        )
    }

    private func check(_ graph: LayoutGraph, _ place: WritableKeyPath<LayoutGraph, Double>, isLike number: Double, line: UInt = #line) {
        var expected = graph
        expected[keyPath: place] = number
        let result = LayoutEngine().layout(expected)
        for odd in oddNumbers {
            var graph = graph
            graph[keyPath: place] = odd
            XCTAssertEqual(LayoutEngine().layout(graph), result, "\(graph.options.algorithm): \(odd) in \(place)", line: line)
        }
    }

    func test_oddSizesCountAsZero() {
        let places: [WritableKeyPath<LayoutGraph, Double>] = [
            \.nodes[0].width, \.nodes[0].height, \.nodes[1].width, \.nodes[1].children[1].children[0].width, \.nodes[1].children[1].children[1].height,
            \.nodes[1].label!.width, \.nodes[1].label!.height, \.nodes[1].children[1].label!.width,
            \.edges[0].label!.width, \.edges[0].label!.height, \.edges[1].sourceLabel!.width, \.edges[1].sourceLabel!.height,
            \.edges[2].targetLabel!.width, \.edges[2].targetLabel!.height, \.edges[3].label!.width, \.edges[4].label!.width,
            \.nodes[1].edges[0].label!.width, \.nodes[1].children[1].edges[0].sourceLabel!.height, \.nodes[1].children[1].edges[0].targetLabel!.width,
        ]
        for algorithm in algorithms {
            for place in places { check(graph(algorithm), place, isLike: 0) }
        }
    }

    func test_oddOptionsCountAsTheDefault() {
        let spacings: [WritableKeyPath<LayoutGraph, SpacingOptions>] = [\.options.spacing, \.nodes[1].options!.spacing!]
        for algorithm in algorithms {
            for path in spacings {
                check(graph(algorithm), path.appending(path: \.nodeSpacing), isLike: 50)
                check(graph(algorithm), path.appending(path: \.rankSpacing), isLike: 50)
                check(graph(algorithm), path.appending(path: \.edgeSpacing), isLike: 10)
                check(graph(algorithm), path.appending(path: \.groupPadding), isLike: 20)
            }
            check(graph(algorithm), \.options.stressOptions!.desiredEdgeLength, isLike: 100)
            check(graph(algorithm), \.options.forceOptions!.repulsion, isLike: 300)
            check(graph(algorithm), \.options.forceOptions!.attractionEdge, isLike: 0.01)
            check(graph(algorithm), \.options.forceOptions!.temperature, isLike: 100)
            check(graph(algorithm), \.options.sporeOverlapOptions!.overlapRemovalSpeed, isLike: 0.5)

            var odd = graph(algorithm)
            odd.options.stressOptions!.iterationLimit = -1
            odd.options.forceOptions!.iterationLimit = -1
            XCTAssertEqual(LayoutEngine().layout(odd), LayoutEngine().layout(graph(algorithm)), "\(algorithm)")
        }
    }

    func test_usableNumbersStayAsTheyAre() {
        for algorithm in algorithms {
            var graph = graph(algorithm)
            graph.nodes[0].width = 0
            graph.nodes[2].height = 1e100
            graph.options.spacing = SpacingOptions(nodeSpacing: 0, rankSpacing: 7, edgeSpacing: 0.5, groupPadding: 0)
            graph.options.stressOptions = StressOptions(desiredEdgeLength: 5, iterationLimit: 0, convergenceTolerance: -1)
            graph.options.forceOptions = ForceOptions(repulsion: 0, attractionEdge: 0, iterationLimit: 0, temperature: 0)
            graph.options.sporeOverlapOptions = SporeOverlapOptions(overlapRemovalSpeed: 0)
            XCTAssertEqual(graph.usable(), graph)
        }
    }

    func test_oddNumbersInDeepGroups() {
        let depth = 1_000
        var node = box("x", .nan)
        for level in 0..<depth { node = group("\(level)", [node]) }
        for algorithm in algorithms {
            let graph = LayoutGraph(nodes: [node], edges: [], options: LayoutOptions(algorithm: algorithm))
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
            XCTAssertEqual(result!.size, Size(width: Double(40 * depth), height: Double(40 * depth + 40)), "\(algorithm)")
        }
    }

    /// Without a repulsion, nothing parts the boxes of the force layout. They all begin at the same place.
    func test_manyBoxesAtOnePlace() {
        let graph = LayoutGraph(
            nodes: (0..<20).map { box("\($0)") }, edges: [], options: LayoutOptions(algorithm: .force, forceOptions: ForceOptions(repulsion: 0))
        )
        XCTAssertEqual(LayoutEngine().layout(graph).size, Size(width: 80, height: 40))

        // Each of them counts for a box that is somewhere else.
        var one = QuadTree(bounds: (0, 0, 100, 100)), three = one
        one.insert(index: 0, x: 10, y: 20)
        for number in 0..<3 { three.insert(index: number, x: 10, y: 20) }
        XCTAssertEqual(three.calculateForce(px: 90, py: 20, repulsion: 300).fx, 3 * one.calculateForce(px: 90, py: 20, repulsion: 300).fx, accuracy: 1e-12)
        three.insert(index: 3, x: 90, y: 60)
        XCTAssertEqual([three.totalMass, three.centerOfMass.x, three.centerOfMass.y], [4, 30, 30])
    }

    /// A geometry can be code of the app. If it gives no place, the line ends in the middle of the box.
    func test_geometryWithoutAPlace() {
        struct NoPlace: ShapeGeometry {
            let place: Point
            func intersect(center: Point, size: Size, outsidePoint: Point) -> Point { place }
        }
        for algorithm in algorithms {
            for place in [Point(x: .nan, y: .nan), Point(x: 0, y: -.infinity), Point(x: .infinity, y: 0)] {
                let picture = Picture(LayoutEngine().layout(graph(algorithm), customGeometries: ["a": NoPlace(place: place), "G": NoPlace(place: place)]))
                XCTAssertNoThrow(try JSONEncoder().encode(picture.result), "\(algorithm)")
                let (start, box) = (picture.line("a>d")[0], picture.frame("a"))
                XCTAssertEqual([start.x, start.y], [box.midX, box.midY], "\(algorithm)")
            }
            // The shape can also be much larger than its box. Then two lines side by side pass a narrow box, and the texts are in the middle.
            let shape = NoPlace(place: Point(x: 1e6, y: 1e6)), text = LabelSize(width: 60, height: 16)
            let arrows = ["1", "2"].map { arrow("a>b", id: $0, label: text) }, nodes = [box("a", 2, 2), box("b", 2, 2)]
            let result = LayoutEngine().layout(LayoutGraph(nodes: nodes, edges: arrows, options: LayoutOptions(algorithm: algorithm)), customGeometries: ["a": shape, "b": shape])
            XCTAssertNoThrow(try JSONEncoder().encode(result), "\(algorithm)")
            if algorithm == .mrtree { XCTAssertEqual(result.edges.map(\.label?.y), [27, 27]) }
        }
    }

    func test_oddNumbersInRandomGraphs() {
        for seed in 1...200 {
            var dice = Dice(state: UInt64(seed) << 24)
            var ids: [String] = []
            func odd(_ number: Double) -> Double { dice.chance(8) ? (oddNumbers + [0, 1e100]).randomElement(using: &dice)! : number }
            func text() -> LabelSize? { dice.chance(60) ? LabelSize(width: odd(60), height: odd(16)) : nil }
            func spacing() -> SpacingOptions {
                SpacingOptions(nodeSpacing: odd(50), rankSpacing: odd(50), edgeSpacing: odd(10), groupPadding: odd(20))
            }
            func boxes(depth: Int) -> [LayoutNode] {
                (0..<Int.random(in: 1...5, using: &dice)).map { _ in
                    var node = dice.box("n\(ids.count)")
                    ids.append(node.id)
                    (node.width, node.height, node.label) = (odd(node.width), odd(node.height), text())
                    if depth < 3, dice.chance(30) {
                        node.children = boxes(depth: depth + 1)
                        node.options = NodeOptions(spacing: dice.chance(50) ? spacing() : nil)
                    }
                    return node
                }
            }
            let nodes = boxes(depth: 0)
            let arrows = dice.arrows(.random(in: 0...(2 * ids.count), using: &dice), between: ids, loops: 5, endTexts: 0).map { edge in
                LayoutEdge(id: edge.id, source: edge.source, target: edge.target, label: text(), sourceLabel: text(), targetLabel: text())
            }
            var options = dice.options()
            (options.spacing, options.postProcessors) = (spacing(), dice.chance(50) ? [.sporeOverlap] : [])
            options.stressOptions = StressOptions(desiredEdgeLength: odd(100), iterationLimit: dice.chance(20) ? -5 : 50, convergenceTolerance: odd(0.001))
            options.forceOptions = ForceOptions(repulsion: odd(300), attractionEdge: odd(0.01), iterationLimit: dice.chance(20) ? -5 : 50, temperature: odd(100))
            options.sporeOverlapOptions = SporeOverlapOptions(overlapRemovalSpeed: odd(0.5))
            for algorithm in algorithms {
                options.algorithm = algorithm
                let result = LayoutEngine().layout(LayoutGraph(nodes: nodes, edges: arrows, options: options))
                // JSON has only finite numbers, so this looks at all of them.
                XCTAssertNoThrow(try JSONEncoder().encode(result), "seed \(seed), \(algorithm)")
            }
        }
    }
}
