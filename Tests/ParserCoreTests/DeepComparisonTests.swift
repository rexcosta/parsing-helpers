import XCTest
import ParserCore
import ParserTestUtilities

final class DeepComparisonTests: XCTestCase {

    /// Is compared as the values of the parsers are.
    private struct Tree<Name: Equatable & Sendable>: Equatable, Sendable {
        var name: Name
        var children: [Tree] = []

        static func == (lhs: Tree, rhs: Tree) -> Bool {
            guard DeepComparison.hasRoom else { return DeepComparison.run { lhs == rhs } }
            return lhs.name == rhs.name && lhs.children == rhs.children
        }

        /// This tree with so many levels around it.
        func nested(_ depth: Int) -> Tree {
            var tree = self
            for _ in 0..<depth { tree = Tree(name: name, children: [tree]) }
            return tree
        }

        /// Frees level by level. Swift would call itself for each one, and that needs a large stack too.
        mutating func free() {
            while let child = children.first { self = child }
        }
    }

    /// Notes on which threads it is compared, and how urgent they are. Only one test at a time uses it, and there, one thread
    /// waits for the other.
    private struct Witness: Equatable, Sendable {
        nonisolated(unsafe) static var threads: Set<UInt64> = []
        nonisolated(unsafe) static var urgencies: Set<UInt32> = []

        static func == (lhs: Witness, rhs: Witness) -> Bool {
            var thread: UInt64 = 0
            pthread_threadid_np(nil, &thread)
            threads.insert(thread)
            urgencies.insert(qos_class_self().rawValue)
            return true
        }
    }

    /// How many threads it takes to compare `depth` levels with `width` trees in the last one, on a thread with 512 KB of stack.
    /// `.max` if the answer is wrong.
    private static func threads(depth: Int, width: Int, urgency: qos_class_t = QOS_CLASS_DEFAULT) -> Int {
        Witness.threads = []
        Witness.urgencies = []
        let areEqual = onSmallStack {
            pthread_set_qos_class_self_np(urgency, 0)
            let last = { Tree(name: Witness(), children: Array(repeating: Tree(name: Witness()), count: width)) }
            var one = last().nested(depth), other = last().nested(depth)
            defer { one.free(); other.free() }
            return one == other
        }
        return areEqual ? Witness.threads.count : .max
    }

    /// The first depth that takes so many threads. It is not a fixed one, because a release build needs less stack for a level.
    private static func depth(threads count: Int) -> Int {
        firstDepth(upTo: 1_000_000) { threads(depth: $0, width: 1) >= count }
    }

    /// What `==` says about two trees that are equal, and about two that differ only in the last level.
    private static func answers(depth: Int) -> [Bool] {
        var one = Tree(name: 1).nested(depth), same = Tree(name: 1).nested(depth), other = Tree(name: 1, children: [Tree(name: 2)]).nested(depth - 1)
        defer { one.free(); same.free(); other.free() }
        return [one == same, one == other, other == one, same == one]
    }

    // MARK: - AC-EDG-010: Values of any depth can be compared

    func test_EDG010_anyDepth() {
        for depth in [1, 100, 1_000, Self.depth(threads: 4)] {
            XCTAssertEqual(onSmallStack { Self.answers(depth: depth) }, [true, false, false, true], "\(depth) levels")
        }
    }

    func test_EDG010_whereTheStackEnds() {
        let first = Self.depth(threads: 2)
        let wrong = onSmallStack {
            stride(from: 1, to: 2 * first, by: max(1, first / 500)).filter { Self.answers(depth: $0) != [true, false, false, true] }
        }
        XCTAssertEqual(wrong, [])
    }

    func test_EDG010_aThreadWithHardlyAnyStack() {
        let done = expectation(description: "compared")
        nonisolated(unsafe) var answers: [[Bool]] = []
        let thread = Thread {
            answers = [1, 5_000].map { Self.answers(depth: $0) }
            done.fulfill()
        }
        thread.stackSize = 64 * 1024
        thread.start()
        wait(for: [done], timeout: 60)
        XCTAssertEqual(answers, [[true, false, false, true], [true, false, false, true]])
    }

    func test_EDG010_oneNewThreadHoweverManyTreesAreWhereTheStackEnds() {
        let first = Self.depth(threads: 2)
        XCTAssertEqual((first - 20..<first + 20).map { Self.threads(depth: $0, width: 1_000) }.max(), 2)
        XCTAssertEqual(stride(from: 1, to: 2 * first, by: 10).map { Self.threads(depth: $0, width: 1_000) }.max(), 2)
    }

    /// The first thread waits for the new one, and it can be that of the user interface.
    func test_EDG010_aNewThreadIsAsUrgentAsTheFirstOne() {
        let depth = Self.depth(threads: 2)
        for urgency in [QOS_CLASS_UTILITY, QOS_CLASS_USER_INTERACTIVE] {
            XCTAssertEqual(Self.threads(depth: depth, width: 1, urgency: urgency), 2)
            XCTAssertEqual(Witness.urgencies, [urgency.rawValue])
        }
    }

    func test_EDG010_manyTasksAtOnce() {
        let depth = 2 * Self.depth(threads: 2), done = expectation(description: "no task waits for ever")
        Task.detached {
            let right = await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<1_000 { group.addTask { Self.answers(depth: depth) == [true, false, false, true] } }
                return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
            }
            XCTAssertEqual(right, 1_000)
            done.fulfill()
        }
        wait(for: [done], timeout: 60) // on the main thread, which is not one of those that run tasks
    }
}
