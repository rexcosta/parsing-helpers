import MermaidCore
import ParserCore
import ParserTestUtilities
import XCTest

/// Twice the text takes about twice the time, whatever stands in it.
final class FlowchartTimeTests: XCTestCase {

    // MARK: - FP-73

    /// The classes that a node has already are not read again, and not copied, for each new one.
    func test_FP73_manyStyleClasses() {
        assertTimeGrowsWithLength(from: 4_000) { bytes in
            (0..<bytes / 9).map { "A:::b\($0)\n" }.joined()
        } parse: {
            _ = parseFlowchart($0)
        }
    }

    /// A later statement changes only what it names.
    func test_FP73_statementsAboutOneNode() {
        let node = parseFlowchart("A:::red\nA{a}:::blue\nB --> A:::red\nA:::green").diagram?.nodes.first
        XCTAssertEqual(node?.label, "a")
        XCTAssertEqual(node?.shape, .rhombus)
        XCTAssertEqual(node?.styleClasses, ["red", "blue", "green"])
        XCTAssertEqual(node?.range.start.line, 2)
        // A shape alone counts, and so does a label alone
        for statement in ["A@{ shape: diamond }", "A@{ label: \"a\" }"] {
            XCTAssertEqual(parseFlowchart("A --> B\n\(statement)\nA").diagram?.nodes.first?.range.start.line, 2, statement)
        }
    }
}
