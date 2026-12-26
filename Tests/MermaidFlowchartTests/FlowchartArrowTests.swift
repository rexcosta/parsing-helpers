import MermaidCore
import ParserCore
import XCTest

/// The line, the heads and the text of an arrow.
final class FlowchartArrowTests: XCTestCase {

    // MARK: - FP-26: the line and the heads

    func test_FP26_lineAndHeads() {
        let meanings = [
            "-->": "none solid arrow", "---": "none solid none", "--o": "none solid circle", "--x": "none solid cross",
            "<-->": "arrow solid arrow", "<---": "arrow solid none", "o--o": "circle solid circle", "x--x": "cross solid cross",
            "-.->": "none dotted arrow", "-.-": "none dotted none", "-.-o": "none dotted circle", "-.-x": "none dotted cross",
            "<-.->": "arrow dotted arrow", "o-.-o": "circle dotted circle", "x-.-x": "cross dotted cross",
            "==>": "none thick arrow", "===": "none thick none", "==o": "none thick circle", "==x": "none thick cross",
            "<==>": "arrow thick arrow", "o==o": "circle thick circle", "x==x": "cross thick cross",
            "~~~": "none invisible none",
            "---->": "none solid arrow", "----": "none solid none", "-..->": "none dotted arrow", "====>": "none thick arrow",
        ]
        for (arrow, meaning) in meanings {
            XCTAssertEqual(arrows("A \(arrow) B"), ["A \(meaning) B"], arrow)
            XCTAssertEqual(nodes("A \(arrow) B"), ["A", "B"], arrow)
        }
    }

    func test_FP42_everyArrowOfAChainHasItsOwnHeads() {
        XCTAssertEqual(arrows("A <--> B -.-x C === D"), [
            "A arrow solid arrow B", "B none dotted cross C", "C none thick none D",
        ])
    }

    func test_circleAndCrossAsNodes() {
        XCTAssertEqual(arrows("o --> x\nx-->o"), ["o none solid arrow x", "x none solid arrow o"])
        XCTAssertEqual(arrows("A-->o-->B"), ["A none solid arrow o", "o none solid arrow B"])
        XCTAssertEqual(arrows("A --o B"), ["A none solid circle B"])
        XCTAssertEqual(arrows("A -- o --> B"), ["A none solid arrow B: o"])
    }

    // MARK: - FP-28: a text inside of the arrow

    func test_FP28_textInsideOfTheArrow() {
        let meanings = [
            "-- yes -->": "none solid arrow", "-- yes ---": "none solid none", "-- yes --x": "none solid cross",
            "-- yes ---->": "none solid arrow", "--yes-->": "none solid arrow",
            "<-- yes -->": "arrow solid arrow", "o-- yes --o": "circle solid circle", "x-- yes --x": "cross solid cross",
            "== yes ==>": "none thick arrow", "== yes ===": "none thick none", "==yes==>": "none thick arrow",
            "<== yes ==>": "arrow thick arrow", "x== yes ==x": "cross thick cross",
            "-. yes .->": "none dotted arrow", "-. yes .-": "none dotted none", "-.yes.->": "none dotted arrow",
            "-. yes -.->": "none dotted arrow", "-. yes ..->": "none dotted arrow", "<-. yes .->": "arrow dotted arrow",
            "o-. yes .-o": "circle dotted circle",
            "-- yes x--x": "cross solid cross", "-- yes <-->": "arrow solid arrow", "== yes o==o": "circle thick circle",
        ]
        for (arrow, meaning) in meanings {
            XCTAssertEqual(arrows("A \(arrow) B"), ["A \(meaning) B: yes"], arrow)
            XCTAssertEqual(nodes("A \(arrow) B"), ["A", "B"], arrow)
            XCTAssertTrue(parseFlowchart("A \(arrow) B").diagnostics.isEmpty, arrow)
        }
    }

    /// Only a complete arrow of the same kind ends the text.
    func test_FP28_everythingElseIsText() {
        for text in [
            "This is the text!", "a.b - c", "a -- b", "a ==> b", "a .-> b", "a <-> b", "a; b", "end", "subgraph x", "graph",
            "#quot;a#quot;", "\"a --> b\"", "[a] (b) {c}", "|a|", "o", "a & b",
        ] {
            XCTAssertEqual(arrows("A -- \(text) --> B"), ["A none solid arrow B: \(text)"], text)
        }
        XCTAssertEqual(arrows("A -. v1.2, or a.b. .-> B"), ["A none dotted arrow B: v1.2, or a.b."])
        for text in ["x", "o", "a <"] { XCTAssertEqual(arrows("A -. \(text).-> B"), ["A none dotted arrow B: \(text)"], text) }
        XCTAssertEqual(arrows("A == a = b --> c ==> B"), ["A none thick arrow B: a = b --> c"])
    }

    func test_FP28_textsInAChainAndBetweenGroups() {
        XCTAssertEqual(arrows("A -- one --> B == two ==> C"), ["A none solid arrow B: one", "B none thick arrow C: two"])
        XCTAssertEqual(arrows("A & B -- yes --> C & D"), [
            "A none solid arrow C: yes", "A none solid arrow D: yes", "B none solid arrow C: yes", "B none solid arrow D: yes",
        ])
    }

    /// FP-29: `|yes|` after the arrow gives the same as `yes` inside of it.
    func test_FP29_bothWaysToWriteATextGiveTheSame() {
        XCTAssertEqual(arrows("A -->| yes | B"), arrows("A -- yes --> B"))
        XCTAssertEqual(arrows("A -->|\"yes\"| B"), arrows("A -- \"yes\" --> B"))
    }

    /// The arrow goes to the next node, as without a text, and the line after it is read.
    func test_FP28_arrowThatNeverEnds() {
        for (statement, target) in [("A -- B", "B"), ("A == B", "B"), ("A -. B", "B"), ("A -- one two", "one"), ("A -- B ==> C", "B")] {
            let (diagram, diagnostics) = parseFlowchart("\(statement)\nX --> Y")
            XCTAssertEqual(diagram?.edges.first?.to, target, statement)
            XCTAssertEqual(diagram?.edges.last?.from, "X", statement)
            XCTAssertEqual(diagnostics.errors.count, 1, statement)
            XCTAssertEqual(diagnostics.errors.first?.range.start.line, 1, statement)
        }
    }

    func test_FP39_nothingBehindTheArrow() {
        for arrow in ["-->", "-- yes -->", "x== yes ==x", "-->|yes|"] {
            let diagnostics = parseFlowchart("A \(arrow)\nB").diagnostics
            XCTAssertEqual(diagnostics.map(\.message), ["Expected target node after arrow"], arrow)
            XCTAssertEqual(diagnostics.map(\.range.start.column), [2], arrow)
            XCTAssertEqual(diagnostics.map(\.range.end.column), [arrow == "-->|yes|" ? 5 : 2 + arrow.count], arrow)
        }
    }

    func test_FP31_nothingBehindTheAmpersand() {
        for (text, column, count) in [("A & --> B", 2, 1), ("A --> B &", 8, 1), ("A & B & ; A --> B", 6, 1)] {
            let (diagram, diagnostics) = parseFlowchart(text)
            XCTAssertEqual(diagram?.nodes.map(\.id), ["A", "B"], text)
            XCTAssertEqual(diagram?.edges.count, count, text)
            XCTAssertEqual(diagnostics.map(\.message), ["Expected a node after '&'"], text)
            XCTAssertEqual(diagnostics.map(\.range.start.column), [column], text)
        }
    }

    func test_FP28_textOverSeveralLines() {
        XCTAssertEqual(arrows("A -- \"x\ny\" --> B"), ["A none solid arrow B: \"x\ny\""])
    }

    /// Each arrow looks for its end, but no part of the line is searched again and again.
    func test_manyArrowsThatNeverEnd() {
        XCTAssertEqual(arrows("A" + String(repeating: " -- A", count: 50_000)).count, 50_000)
    }

    func test_FP28_twoTextsOnOneArrow() {
        XCTAssertEqual(arrows("A -- x -->|y| B"), ["A none solid arrow B: x"])
        XCTAssertEqual(parseFlowchart("A -- x -->|y| B").diagnostics.map(\.message), ["Unrecognized text '|y|' is left out of the diagram"])
        XCTAssertEqual(arrows("A -- -->|y| B"), ["A none solid arrow B: y"])
    }
}
