import DiagramRenderer
import LayoutEngine
import ParserCore
import ParserTestUtilities
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// Sequence diagrams: what the text says must be in the drawing.
final class SequenceDrawingTests: XCTestCase {

    private func draw(_ lines: String..., messages: [String] = [], file: StaticString = #filePath, line: UInt = #line) -> MermaidDrawing {
        let drawing = MermaidDrawing((["sequenceDiagram"] + lines).joined(separator: "\n"))
        XCTAssertEqual(drawing.diagnostics.map(\.message), messages, file: file, line: line)
        XCTAssertNotNil(drawing.layout, file: file, line: line)
        XCTAssertEqual(drawing.sequenceProblems, [], file: file, line: line)
        return drawing
    }

    // MARK: - Participants

    func test_MR70_participants() throws {
        let drawing = draw("participant B as Bob<br>Builder", "actor A as Alice #amp; co", "A->>C: hi")
        XCTAssertEqual(drawing.nodes.map(\.id), ["B", "A", "C", "\nbelow B", "\nbelow A", "\nbelow C"])
        XCTAssertEqual(drawing.nodeLabels, [
            "B": "Bob\nBuilder", "A": "Alice & co", "C": "C", "\nbelow B": "Bob\nBuilder", "\nbelow A": "Alice & co", "\nbelow C": "C",
        ])
        XCTAssertEqual(drawing.nodes.map(\.shape), [.rectangle, .person, .rectangle, .rectangle, .person, .rectangle])
        let nodes = drawing.nodes
        for (upper, lower) in zip(nodes[0..<3], nodes[3...]) {
            XCTAssertEqual(upper.middle.x, lower.middle.x)
            XCTAssertEqual(CGSize(width: upper.width, height: upper.height), CGSize(width: lower.width, height: lower.height))
        }
        // The lifelines begin and end at one height, and the boxes are equally high.
        XCTAssertEqual(Set(nodes[0..<3].map(\.frame.maxY)).count, 1)
        XCTAssertEqual(Set(nodes[3...].map(\.y)).count, 1)
        XCTAssertEqual(nodes[0].height, nodes[2].height)
        XCTAssertEqual(drawing.helperLines("lifeline").map(\.source), ["B", "A", "C"])
        XCTAssertEqual(drawing.style.edgeStyles["\nlifeline 0 B"]?.arrowStyle, ArrowStyle.none)
    }

    /// The box of a person has room for the name, and for a figure of three times the font size.
    func test_MR70_sizeOfAPerson() throws {
        for (name, isWide) in [("Head of the Department", true), ("I", false), ("Two<br>lines", true)] {
            let drawing = draw("actor A as \(name)"), text = TextSize.of(drawing.nodeLabels["A"]!, fontSize: 14), node = try drawing.node("A")
            XCTAssertEqual(node.width, (isWide ? text.width : 28) + 7, accuracy: 0.01, name)
            XCTAssertEqual(node.height, 3 * 14 + 3 * 3.5 + text.height, accuracy: 0.01, name)
        }
    }

    func test_MR70_withoutMessages() {
        XCTAssertEqual(draw("participant A").nodes.count, 2)
        XCTAssertEqual(draw("participant A", "participant B").helperLines("lifeline").count, 2)
        for text in ["sequenceDiagram", "sequenceDiagram\ntitle Nobody", "sequenceDiagram\nloop\nend"] {
            XCTAssertNil(MermaidDrawing(text).layout, text)
        }
    }

    func test_MR70_lookOfTheApp() {
        var style = DiagramStyle.mermaid
        style.nodeStyles["A"] = .init(fillColor: .red)
        style.edgeStyles["1"] = .init(strokeColor: .blue)
        let drawing = MermaidDrawing("sequenceDiagram\nA->>B: x\nB-->>A: y", style: style)
        XCTAssertEqual(drawing.style.nodeStyles["A"], .init(fillColor: .red))
        XCTAssertEqual(drawing.style.nodeStyles["\nbelow A"], .init(fillColor: .red))
        XCTAssertNil(drawing.style.nodeStyles["\nbelow B"])
        XCTAssertEqual(drawing.style.edgeStyles["1"], .init(strokeColor: .blue, strokePattern: .dashed(lengths: [3, 3])))
    }

    // MARK: - Distances

    func test_MR71_boxesStandApart() throws {
        let drawing = draw("participant A as A long name for somebody", "participant B", "participant C")
        XCTAssertEqual(try drawing.node("B").x - drawing.node("A").frame.maxX, 50, accuracy: 0.01)
        XCTAssertEqual(try drawing.node("C").x - drawing.node("B").frame.maxX, 50, accuracy: 0.01)
    }

    func test_MR71_textsMakeRoom() throws {
        let long = "a text that is much longer than the boxes", plain = draw("participant A", "participant B", "participant C")
        for line in ["A->>B: \(long)", "B->>A: \(long)", "A->>A: \(long)", "Note right of A: \(long)", "Note left of B: \(long)", "Note over A,B: \(long)"] {
            let drawing = draw("participant A", "participant B", "participant C", line)
            XCTAssertGreaterThan(drawing.lifeline("B") - drawing.lifeline("A"), 230, line)
            XCTAssertEqual(drawing.lifeline("C") - drawing.lifeline("B"), plain.lifeline("C") - plain.lifeline("B"), accuracy: 0.01, line)
        }
        // In the middle over B, it needs half of its room on each side.
        let over = draw("participant A", "participant B", "participant C", "Note over B: \(long)")
        XCTAssertGreaterThan(over.lifeline("B") - over.lifeline("A"), 140)
        XCTAssertEqual(over.lifeline("B") - over.lifeline("A"), over.lifeline("C") - over.lifeline("B"), accuracy: 0.01)
        // The picture grows for what stands beside the first and the last one.
        for line in ["Note left of A: \(long)", "Note right of B: \(long)", "B->>B: \(long)", "Note over A: \(long)"] {
            let drawing = draw("participant A", "participant B", line)
            XCTAssertGreaterThan(try XCTUnwrap(drawing.layout).size.width, 300, line)
        }
    }

    /// A long text over several participants pushes them all apart, not only some of them.
    func test_MR71_participantsBelowALongText() throws {
        let start = ["participant A", "participant B as a wider box", "participant C", "participant D as D and more"], long = String(repeating: "long ", count: 30)
        func gaps(_ lines: String...) throws -> [Double] {
            let drawing = MermaidDrawing((["sequenceDiagram"] + start + lines).joined(separator: "\n"))
            XCTAssertEqual(drawing.sequenceProblems, [])
            let boxes = try ["A", "B", "C", "D"].map { try drawing.node($0) }
            return zip(boxes, boxes.dropFirst()).map { $1.x - $0.frame.maxX }
        }
        let even = try gaps("A->>D: \(long)")
        XCTAssertGreaterThan(even[0], 100)
        XCTAssertEqual(even[1], even[0], accuracy: 0.1)
        XCTAssertEqual(even[2], even[0], accuracy: 0.1)

        // B and C need more, so the others share what is left.
        let uneven = try gaps("A->>D: \(long)", "B->>C: \(String(repeating: "long ", count: 15))")
        XCTAssertGreaterThan(uneven[1], even[1] + 50)
        XCTAssertEqual(uneven[0], uneven[2], accuracy: 0.1)
        XCTAssertEqual(uneven.reduce(0, +), even.reduce(0, +), accuracy: 0.1)

        // A small note over one of them holds none.
        for (gap, other) in zip(try gaps("A->>D: \(long)", "Note over B: n"), even) { XCTAssertEqual(gap, other, accuracy: 0.1) }
    }

    /// A text has 10 points on each side, whatever the bars and the direction are.
    func test_MR71_roomBesideTexts() throws {
        let long = "a text that is much longer than the boxes"
        for bars in [[], ["A", "A", "A"], ["B", "B", "B"], ["A", "B", "B"]] {
            let start = ["participant A", "participant B"] + bars.map { "activate \($0)" }
            for arrow in ["A->>B", "B->>A", "A->>+B", "B->>+A"] {
                let line = try draw((start + ["\(arrow): \(long)"]).joined(separator: "\n")).edge("0")
                XCTAssertEqual(abs(line.points[0].x - line.points[1].x), line.label!.width + 20, accuracy: 0.01, "\(bars) \(arrow)")
                // Its number stands in this room, 4 points before the text.
                let numbered = draw((["autonumber"] + start + ["\(arrow): \(long)"]).joined(separator: "\n")), other = try numbered.edge("0")
                XCTAssertEqual(abs(other.points[0].x - other.points[1].x), other.label!.width + numbered.helpers("number")[0].width + 8, accuracy: 0.01)
            }
            for arrow in ["A->>A", "A->>+A", "A->>-A"] {
                let drawing = draw((start + ["\(arrow): \(long)"]).joined(separator: "\n")), line = try drawing.edge("0"), text = line.label!.frame
                XCTAssertEqual(line.points[1].x - max(line.points[0].x, line.points[3].x), 30, accuracy: 0.01, "\(bars) \(arrow)")
                XCTAssertEqual(text.minX - line.points[1].x, 10, accuracy: 0.01)
                XCTAssertEqual(drawing.lifeline("B") - text.maxX, 20, accuracy: 0.01, "\(bars) \(arrow)")
            }
        }
        // Without a text there is room for the heads and some line.
        for start in ["", "autonumber"] {
            let drawing = draw(start, "participant A", String(repeating: "activate A\n", count: 20), "A->>B:"), line = try drawing.edge("0")
            let number = drawing.helpers("number").first?.width ?? 0
            XCTAssertEqual(line.points[1].x - line.points[0].x, 3 * drawing.style.arrowSize + number / 2, accuracy: 0.01)
        }
    }

    /// Between two rows, 14 points are free.
    func test_MR71_rows() throws {
        let drawing = draw(
            "Note over A: 0", "A->>B: a text", "Note over A: 1", "A->>B:", "Note over A: 2", "B->>B: a<br>text<br>of<br>four", "Note over A: 3", "B->>B:",
            "alt x", "A->>B:", "else y", "Note over A: 4", "end", "Note over A: 5"
        )
        func row(_ frame: CGRect) -> [Double] { [frame.minY, frame.maxY] }
        func row(_ number: Int) throws -> [Double] {
            let edge = try drawing.edge(String(number)), places = edge.points.map(\.y) + (edge.label.map { row($0.frame) } ?? [])
            return [places.min()!, places.max()!]
        }
        let notes = drawing.helpers("note").map { row($0.frame) }, frame = drawing.helpers("frame")[0].frame, tab = drawing.helpers("tab")[0].frame
        let texts = drawing.helpers("text").map(\.frame), branch = drawing.helperLines("branch")[0].points[0].y
        let rows = [
            notes[0], try row(0), notes[1], try row(1), notes[2], try row(2), notes[3], try row(3),
            row(tab), try row(4), [branch, texts[1].maxY], notes[4], [frame.maxY, frame.maxY], notes[5],
        ]
        for (number, (one, next)) in zip(rows, rows.dropFirst()).enumerated() { XCTAssertEqual(next[0] - one[1], 14, accuracy: 0.01, "below row \(number)") }
        XCTAssertEqual(texts[1].minY - branch, 4, accuracy: 0.01)
        XCTAssertEqual(texts[0].midY, tab.midY, accuracy: 0.01)
        let word = TextSize.of("alt", fontSize: 14)
        XCTAssertEqual(tab.width, word.width + 20, accuracy: 0.01)
        XCTAssertEqual(tab.height, word.height + 4, accuracy: 0.01)
    }

    // MARK: - Messages

    func test_MR72_messages() throws {
        let drawing = draw("A->>B: one", "loop often", "B->>C: two<br>lines", "alt x", "C->>A: three", "else y", "A->>B:", "end", "end", "B->>C: five")
        XCTAssertEqual(drawing.messages.map(\.id), ["0", "1", "2", "3", "4"])
        XCTAssertEqual(drawing.messages.map { "\($0.source)>\($0.target)" }, ["A>B", "B>C", "C>A", "A>B", "B>C"])
        XCTAssertEqual(drawing.edgeLabels, ["0": "one", "1": "two\nlines", "2": "three", "4": "five"])
        for edge in drawing.messages {
            XCTAssertEqual(edge.points.count, 2)
            XCTAssertEqual(edge.points[0].x, drawing.lifeline(edge.source), accuracy: 0.01)
            XCTAssertEqual(edge.points[1].x, drawing.lifeline(edge.target), accuracy: 0.01)
            guard let label = edge.label else { continue }
            XCTAssertEqual(label.x, (edge.points[0].x + edge.points[1].x) / 2, accuracy: 0.01)
            XCTAssertEqual(edge.points[0].y - label.frame.maxY, 4, accuracy: 0.01)
        }
    }

    func test_MR72_heads() {
        let arrows = ["->", "-->", "->>", "-->>", "-x", "--x", "-)", "--)", "<<->>", "<<-->>"]
        let drawing = MermaidDrawing((["sequenceDiagram"] + arrows.map { "A\($0)B: x" }).joined(separator: "\n"))
        XCTAssertEqual(drawing.sequenceProblems, [])
        let looks = arrows.indices.map { drawing.style.edgeStyles[String($0)] }
        XCTAssertEqual(looks.map { $0?.strokePattern != nil }, [false, true, false, true, false, true, false, true, false, true])
        XCTAssertEqual(looks.map { $0?.arrowStyle }, [ArrowStyle.none, ArrowStyle.none, nil, nil, .cross, .cross, .openArrow, .openArrow, nil, nil])
        XCTAssertEqual(looks.map { $0?.sourceArrowStyle }, [nil, nil, nil, nil, nil, nil, nil, nil, .arrow, .arrow])
    }

    func test_MR73_messageToOneself() throws {
        let drawing = draw("A->>A: think", "A->>B: x", "B->>B: a text<br>of<br>three lines", "B->>B:")
        let (first, second) = (try drawing.edge("0"), try drawing.edge("2"))
        for edge in [first, second, try drawing.edge("3")] {
            XCTAssertEqual(edge.points.count, 4)
            XCTAssertEqual(edge.points[0].x, edge.points[3].x)
            XCTAssertEqual(edge.points[1].x - edge.points[0].x, 30, accuracy: 0.01)
            XCTAssertEqual(edge.points[3].y - edge.points[0].y, 20, accuracy: 0.01)
        }
        let label = try XCTUnwrap(first.label).frame
        XCTAssertEqual(label.minX - first.points[1].x, 10, accuracy: 0.01)
        XCTAssertLessThan(label.maxX, drawing.lifeline("B"))
        XCTAssertEqual(try XCTUnwrap(second.label).y, (second.points[0].y + second.points[3].y) / 2, accuracy: 0.01)
    }

    func test_MR74_numbers() throws {
        let drawing = draw("autonumber", "A->>B: x", "B-->>A: y", "loop z", "A->>A: w", "end", "A<<->>B: v", "A->>+B: u", "B->>-A:", "B<<->>A: t")
        let numbers = drawing.helpers("number")
        XCTAssertEqual(numbers.map { drawing.nodeLabels[$0.id] }, ["1", "2", "3", "4", "5", "6", "7"])
        for (number, edge) in zip(numbers, drawing.messages) {
            // A disc where the line leaves the lifeline or the bar
            XCTAssertEqual(number.shape, .stadium)
            XCTAssertEqual(number.width, number.height)
            XCTAssertEqual(number.middle.y, edge.points[0].y, accuracy: 0.01)
            XCTAssertEqual(number.middle.x, drawing.lifeline(edge.source) - (edge.id == "5" ? 5 : 0), accuracy: 0.01)
            // The head of a line with two of them stands beside it.
            let start = ["3": number.frame.maxX, "6": number.frame.minX][edge.id] ?? number.middle.x
            XCTAssertEqual(edge.points[0].x, start, accuracy: 0.01)
        }
        // The colours of a box: the text of a box is readable on them, in every style.
        let style = drawing.style
        XCTAssertEqual(style.nodeStyles["\nnumber 0"], .init(strokeColor: style.edgeStrokeColor, strokeWidth: style.groupStrokeWidth))
        XCTAssertEqual(draw("A->>B: x").helpers("number").count, 0)
    }

    /// A statement counts for the messages behind it. Messages without a number count too, as in Mermaid.
    func test_MR74_autonumberInTheText() {
        let drawing = draw(
            "A->>B: a", "autonumber", "A->>B: b", "autonumber 10 5", "A->>B: c", "loop", "A->>A: d", "autonumber off", "A->>B: e", "end", "A->>B: f",
            "autonumber", "A->>B: g", "autonumber 3", "A->>B: h", "A->>B: i"
        )
        let numbers = Dictionary(uniqueKeysWithValues: drawing.helpers("number").map { ($0.id, drawing.nodeLabels[$0.id]) })
        XCTAssertEqual(numbers, [
            "\nnumber 1": "2", "\nnumber 2": "10", "\nnumber 3": "15", "\nnumber 6": "30", "\nnumber 7": "3", "\nnumber 8": "4",
        ])
        XCTAssertEqual(draw("autonumber off", "A->>B: x").helpers("number").count, 0)
        // Numbers without an end
        XCTAssertEqual(draw("autonumber \(Int.max)", "A->>B:", "A->>B:").helpers("number").count, 2)
    }

    /// Without a text above the line, the lines stand so far apart that the numbers do.
    func test_MR74_numbersBelowEachOther() throws {
        let drawing = draw("autonumber", "A->>B:", "A->>B:", "A->>A: x", "A->>A:", "alt", "A->>B:", "else", "end")
        let numbers = drawing.helpers("number")
        for (one, next) in zip(numbers, numbers.dropFirst()) { XCTAssertGreaterThan(next.y - one.frame.maxY, 5) }
        XCTAssertGreaterThan(numbers[4].y, drawing.helpers("tab")[0].frame.maxY + 5)
        // They need no more room below a text.
        let plain = draw("A->>B: x", "A->>B: y"), numbered = draw("autonumber", "A->>B: x", "A->>B: y")
        XCTAssertEqual(plain.messages.map(\.points[0].y), numbered.messages.map(\.points[0].y))
    }

    func test_MR74_numbersOfManyMessages() throws {
        // The numbers have four digits, and the boxes are small.
        let texts = ["A<<->>B:", "B<<->>A: a text", "A<<->>A:"]
        let drawing = MermaidDrawing((["sequenceDiagram", "autonumber"] + (0..<1200).map { texts[$0 % 3] }).joined(separator: "\n"))
        XCTAssertEqual(drawing.nodeLabels["\nnumber 1199"], "1200")
        let numbers = drawing.helpers("number")
        XCTAssertGreaterThan(numbers[1199].width, numbers[8].width + 20)
        for (number, edge) in zip(numbers, drawing.messages).suffix(3) {
            XCTAssertGreaterThan(abs(edge.points[1].x - edge.points[0].x), 20, "room for both heads")
            if let label = edge.label { XCTAssertGreaterThan(number.x - label.frame.maxX, 3) }
        }
    }

    // MARK: - Activation

    /// The frames of all bars, measured from the lifeline and from the first message.
    private func bars(_ drawing: MermaidDrawing, _ name: String) throws -> [[Double]] {
        let y = try drawing.edge("0").points[0].y
        return drawing.helpers("bar").filter { $0.id.hasSuffix(" \(name)") }.map {
            [$0.x - drawing.lifeline(name), $0.frame.maxX - drawing.lifeline(name), $0.y - y, $0.frame.maxY - y].map { ($0 * 100).rounded() / 100 }
        }
    }

    func test_MR75_activation() throws {
        for lines in [["A->>+B: x", "B->>C: y", "B-->>-A: z"], ["A->>B: x", "activate B", "B->>C: y", "B-->>A: z", "deactivate B"]] {
            let drawing = MermaidDrawing((["sequenceDiagram"] + lines).joined(separator: "\n"))
            XCTAssertEqual(drawing.sequenceProblems, [])
            let last = try drawing.edge("2").points[0].y - drawing.edge("0").points[0].y
            XCTAssertEqual(try bars(drawing, "B"), [[-5, 5, 0, (last * 100).rounded() / 100]])
            XCTAssertEqual(try drawing.edge("0").points[1].x, drawing.lifeline("B") - 5, accuracy: 0.01)
            XCTAssertEqual(try drawing.edge("1").points[0].x, drawing.lifeline("B") + 5, accuracy: 0.01)
            XCTAssertEqual(try drawing.edge("2").points[0].x, drawing.lifeline("B") - 5, accuracy: 0.01)
            XCTAssertEqual(drawing.helperLines("lifeline").filter { $0.source == "B" }.count, 2)
        }
    }

    func test_MR75_severalBars() throws {
        let drawing = draw("A->>+B: x", "A->>+B: y", "B->>+B: z", "B-->>-A: a", "B-->>-A: b", "B-->>-A: c")
        let bars = try bars(drawing, "B")
        XCTAssertEqual(bars.map { $0[0] }, [-5, 0, 5])
        XCTAssertEqual(bars.map { $0[1] }, [5, 10, 15])
        XCTAssertEqual(bars.map { $0[2] }, bars.map { $0[2] }.sorted())
        // Each one ends at its message.
        let ends = drawing.messages.map { $0.points[0].y }
        for (bar, end) in zip(drawing.helpers("bar"), [ends[5], ends[4], ends[3]]) { XCTAssertEqual(bar.frame.maxY, end, accuracy: 0.01) }
        // From the second bar to the third one, which begins there
        let loop = try drawing.edge("2")
        XCTAssertEqual(loop.points[0].x - drawing.lifeline("B"), 10, accuracy: 0.01)
        XCTAssertEqual(loop.points[3].x - drawing.lifeline("B"), 15, accuracy: 0.01)
        XCTAssertEqual(drawing.helpers("bar")[2].y, loop.points[3].y, accuracy: 0.01)
        XCTAssertEqual(try drawing.edge("3").points[0].x - drawing.lifeline("B"), -5, accuracy: 0.01)
    }

    func test_MR75_barsWithoutAnEndOrAStart() throws {
        // What is not ended reaches to the last thing. What was not started is no bar.
        let open = draw("activate A", "A->>B: x", "B->>A: y", "deactivate B", "deactivate B", "Note over B: n")
        XCTAssertEqual(open.helpers("bar").count, 1)
        XCTAssertLessThan(open.helpers("bar")[0].y, try open.edge("0").points[0].y)
        XCTAssertEqual(open.helpers("bar")[0].frame.maxY, open.helpers("note")[0].frame.maxY, accuracy: 0.01)
        XCTAssertEqual(try open.edge("0").points[0].x - open.lifeline("A"), 5, accuracy: 0.01)
        // One that ends at once can still be seen, and what follows is below it.
        let short = draw("A->>+B: x", "deactivate B", "B->>+B: y", "deactivate B", "A->>B: z")
        XCTAssertEqual(short.helpers("bar").map(\.height), [16, 16])
        XCTAssertGreaterThan(try short.edge("2").points[0].y, short.helpers("bar")[1].frame.maxY)
    }

    func test_MR75_activationBehindAMessageBelongsToIt() throws {
        let drawing = draw("A->>B: x", "activate A", "activate B", "B->>A: y", "deactivate A", "deactivate B")
        XCTAssertEqual(Set(drawing.helpers("bar").map(\.y)), [try drawing.edge("0").points[0].y])
        XCTAssertEqual(Set(drawing.helpers("bar").map(\.frame.maxY)), [try drawing.edge("1").points[0].y])
        // Not behind a note
        let later = draw("A->>B: x", "Note over A: n", "activate B", "B->>A: y", "deactivate B")
        XCTAssertEqual(later.helpers("bar")[0].y, later.helpers("note")[0].frame.maxY, accuracy: 0.01)
        XCTAssertEqual(try later.edge("0").points[1].x, later.lifeline("B"), accuracy: 0.01)
        // Not that of somebody else
        let other = draw("participant A", "participant B", "participant C", "A->>B: x", "activate C")
        XCTAssertEqual(try other.edge("0").points.map(\.x), [other.lifeline("A"), other.lifeline("B")])
    }

    func test_MR75_oneBarEndsAndAnotherBegins() throws {
        let drawing = draw("activate A", "A->>B: x", "deactivate A", "activate B", "B->>A: y"), y = try drawing.edge("0").points[0].y
        XCTAssertEqual(drawing.helpers("bar")[0].frame.maxY, y, accuracy: 0.01)
        XCTAssertEqual(drawing.helpers("bar")[1].y, y, accuracy: 0.01)
        XCTAssertEqual(try drawing.edge("0").points[1].x, drawing.lifeline("B") - 5, accuracy: 0.01)
        // One that ends at once needs its room first.
        let short = draw("A->>+B: x", "deactivate B", "activate B", "B->>A: y").helpers("bar")
        XCTAssertEqual(short[1].y, short[0].frame.maxY, accuracy: 0.01)
        // Beside a long text there is room for it, but the bar below it does not end before it.
        let long = draw("activate A", "A->>A: a<br>text<br>of<br>four lines", "activate A", "deactivate A", "deactivate A", "Note right of A: n")
        let bars = long.helpers("bar")
        XCTAssertEqual(bars[1].height, 16, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(bars[0].frame.maxY, bars[1].frame.maxY)
        XCTAssertEqual(try long.helpers("note")[0].y - XCTUnwrap(long.edge("0").label).frame.maxY, 14, accuracy: 0.01)
        // The line ends at the last of the old bars, also with fewer new ones.
        for arrow in ["A->>B", "B->>A"] {
            let drawing = draw("participant A", "activate A", "activate A", "\(arrow): x", "deactivate A", "deactivate A", "activate A")
            XCTAssertEqual(try drawing.edge("0").points.map(\.x).min()!, drawing.lifeline("A") + 10, accuracy: 0.01, arrow)
        }
    }

    func test_MR75_barsAndFrames() throws {
        // A frame or a branch between the message and the bar: it begins where it stands in the text.
        let inside = draw("A->>B: x", "loop", "activate B", "B->>A: y", "deactivate B", "end")
        XCTAssertEqual(inside.helpers("bar")[0].y, inside.helpers("tab")[0].frame.maxY, accuracy: 0.01)
        let branch = draw("alt", "A->>B: x", "else", "activate B", "B->>A: y", "deactivate B", "end")
        XCTAssertEqual(branch.helpers("bar")[0].y, branch.helperLines("branch")[0].points[0].y + 4, accuracy: 0.01)
        let below = draw("loop", "A->>B: x", "end", "activate B", "B->>A: y")
        XCTAssertEqual(below.helpers("bar")[0].y, below.helpers("frame")[0].frame.maxY, accuracy: 0.01)
    }

    func test_MR76_noteOnABar() {
        let drawing = draw("A->>+B: x", "Note over B: n", "B->>B: y", "B-->>-A: z")
        XCTAssertEqual(drawing.helperLines("lifeline").filter { $0.source == "B" }.count, 2)
    }

    func test_MR76_sizeOfANote() {
        let text = "a text that is much longer than the boxes", size = NodeShape.rectangle.size(around: TextSize.of(text, fontSize: 14), fontSize: 14)
        for place in ["left of A", "right of A", "over A", "over A,B"] {
            let note = draw("participant A", "participant B", "Note \(place): \(text)").helpers("note")[0]
            XCTAssertEqual(note.width, size.width, accuracy: 0.01, place)
            XCTAssertEqual(note.height, size.height, accuracy: 0.01, place)
        }
    }

    func test_MR75_messagesPassInFrontOfBars() {
        let drawing = draw("A->>+B: x", "A->>C: over B", "B-->>-A: y")
        XCTAssertEqual(drawing.style.nodeStyles["\nbar 0 B"]?.isBehindLines, true)
        XCTAssertEqual(drawing.messages[1].points.count, 2)
    }

    // MARK: - Notes

    func test_MR76_notes() throws {
        let drawing = draw(
            "participant A", "participant B", "participant C", "Note left of A: 1", "Note right of A: 2", "Note over B: 3<br>4", "Note over C,A: 5", "A->>B: x"
        )
        let notes = drawing.helpers("note")
        XCTAssertEqual(notes.map { drawing.nodeLabels[$0.id] }, ["1", "2", "3\n4", "5"])
        XCTAssertEqual(drawing.lifeline("A") - notes[0].frame.maxX, 10, accuracy: 0.01)
        XCTAssertEqual(notes[1].x - drawing.lifeline("A"), 10, accuracy: 0.01)
        XCTAssertEqual(notes[2].middle.x, drawing.lifeline("B"), accuracy: 0.01)
        XCTAssertEqual(notes[3].x, drawing.lifeline("A") - 10, accuracy: 0.01)
        XCTAssertEqual(notes[3].frame.maxX, drawing.lifeline("C") + 10, accuracy: 0.01)
        for (one, next) in zip(notes, notes.dropFirst()) { XCTAssertGreaterThan(next.y, one.frame.maxY) }
        XCTAssertGreaterThan(try drawing.edge("0").points[0].y, notes[3].frame.maxY)
        XCTAssertEqual(drawing.style.nodeStyles["\nnote 0"], .init(fillColor: drawing.style.groupFillColor, strokeColor: drawing.style.groupStrokeColor))
    }

    func test_MR76_noteBesideABar() {
        let drawing = draw("A->>+B: x", "A->>+B: y", "Note right of B: r", "Note left of B: l")
        let notes = drawing.helpers("note")
        XCTAssertEqual(notes[0].x - drawing.lifeline("B"), 20, accuracy: 0.01)
        XCTAssertEqual(drawing.lifeline("B") - notes[1].frame.maxX, 15, accuracy: 0.01)
    }

    func test_MR76_noteOverStackedBars() {
        for who in ["A,B", "B"] {
            for (count, reach) in [(1, 10.0), (2, 15), (3, 20), (12, 65)] {
                let bars = (0..<count).map { _ in "activate B" }.joined(separator: "\n")
                let drawing = draw("participant A", "participant B", "participant C", bars, "Note over \(who): i"), note = drawing.helpers("note")[0].frame
                XCTAssertGreaterThanOrEqual(note.maxX - drawing.lifeline("B"), reach - 0.01, who)
                if who == "A,B" || count > 3 { XCTAssertEqual(note.maxX - drawing.lifeline("B"), reach, accuracy: 0.01, who) }
                XCTAssertGreaterThan(drawing.lifeline("C") - note.maxX, 9.99, who)
            }
        }
    }

    /// Bars reach out to the right, so the participant before the note counts as well.
    func test_MR76_noteBehindStackedBars() {
        let text = "a text that is wider than the boxes"
        for place in ["left of B", "over B"] {
            let drawing = draw("activate A", "activate A", "activate A", "activate A", "Note \(place): \(text)", "A->>B: x")
            let bar = drawing.helpers("bar")[3].frame
            XCTAssertEqual(bar.maxX - drawing.lifeline("A"), 20, accuracy: 0.01)
            XCTAssertEqual(drawing.helpers("note")[0].x - bar.maxX, 10, accuracy: 0.01, place)
        }
    }

    // MARK: - Frames

    /// The words and texts of all frames.
    private func texts(_ drawing: MermaidDrawing) -> [String?] {
        (drawing.helpers("tab") + drawing.helpers("text")).map { drawing.nodeLabels[$0.id] }
    }

    func test_MR77_frames() throws {
        for word in ["loop", "alt", "opt", "par", "critical", "break"] {
            let drawing = draw("A->>B: before", "\(word) some text", "A->>B: inside", "end", "\(word)", "Note over A,B: inside", "end", "A->>B: after")
            let frames = drawing.helpers("frame")
            XCTAssertEqual(texts(drawing), [word, word, "[some text]"])
            XCTAssertEqual(drawing.helpers("tab").map { CGPoint(x: $0.x, y: $0.y) }, frames.map { CGPoint(x: $0.x, y: $0.y) })
            XCTAssertEqual(frames[0].x, drawing.lifeline("A") - 10, accuracy: 0.01)
            XCTAssertEqual(frames[1].x, drawing.helpers("note")[0].x - 10, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(frames[0].frame.maxX, drawing.lifeline("B") + 9.99)
            XCTAssertEqual(drawing.messages.map { frames[0].frame.contains(CGPoint(x: $0.label!.x, y: $0.label!.y)) }, [false, true, false])
            XCTAssertTrue(frames[1].frame.contains(drawing.helpers("note")[0].frame))
            let style = drawing.style
            XCTAssertEqual(style.nodeStyles["\nframe 0"], .init(
                fillColor: .clear, strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth, strokePattern: style.groupStrokePattern,
                isBehindLines: true
            ))
            XCTAssertEqual(style.nodeStyles["\ntab 0"], .init(
                fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth
            ))
        }
    }

    func test_MR77_branches() throws {
        for (word, next) in [("alt", "else"), ("par", "and"), ("critical", "option")] {
            let drawing = draw("\(word) a", "A->>B: 1", "\(next) b", "A->>B: 2", next, "A->>B: 3", "end")
            let frame = drawing.helpers("frame")[0], lines = drawing.helperLines("branch")
            XCTAssertEqual(texts(drawing), [word, "[a]", "[b]"])
            XCTAssertEqual(lines.count, 2)
            for (number, line) in lines.enumerated() {
                XCTAssertEqual(line.points.map(\.x), [frame.x, frame.frame.maxX])
                XCTAssertGreaterThan(line.points[0].y, drawing.messages[number].points[0].y)
                XCTAssertLessThan(line.points[0].y, drawing.messages[number + 1].label!.frame.minY)
                XCTAssertNotNil(drawing.style.edgeStyles[line.id]?.strokePattern)
                XCTAssertEqual(drawing.style.edgeStyles[line.id]?.arrowStyle, ArrowStyle.none)
            }
            // The texts stand beside the lifeline of A, not on it.
            let texts = drawing.helpers("text")
            XCTAssertGreaterThan(texts[1].y, lines[0].points[0].y)
            XCTAssertEqual(texts[1].x, drawing.lifeline("A") + 15, accuracy: 0.01)
            XCTAssertEqual(texts[0].x, drawing.helpers("tab")[0].frame.maxX + 10, accuracy: 0.01)
        }
    }

    func test_MR77_framesInFrames() {
        let drawing = draw(
            "participant A", "participant B", "participant C", "loop a", "opt b", "B->>C: 1", "break c", "B->>C: 2", "end", "end", "A->>B: 3", "end"
        )
        let frames = drawing.helpers("frame").map(\.frame)
        XCTAssertEqual(frames.count, 3)
        XCTAssertTrue(frames[0].contains(frames[1]) && frames[1].contains(frames[2]))
        for (frame, left, right) in [(frames[0], drawing.lifeline("A") - 10, 30.0), (frames[1], drawing.lifeline("B") - 20, 20), (frames[2], drawing.lifeline("B") - 10, 10)] {
            XCTAssertEqual(frame.minX, left, accuracy: 0.01)
            XCTAssertEqual(frame.maxX, drawing.lifeline("C") + right, accuracy: 0.01)
        }
    }

    /// A frame is 10 points larger than what is in it.
    func test_MR77_frameAroundMessages() throws {
        for arrow in ["A->>B", "B->>A"] {
            let drawing = draw("participant A", "participant B", "activate A", "activate B", "opt", "\(arrow): a longer text", "end")
            let frame = drawing.helpers("frame")[0].frame
            XCTAssertEqual(frame.minX, drawing.lifeline("A") - 15, accuracy: 0.01, arrow)
            XCTAssertEqual(frame.maxX, drawing.lifeline("B") + 15, accuracy: 0.01, arrow)
        }
        let own = draw("opt", "A->>A: a longer text", "end")
        XCTAssertEqual(own.helpers("frame")[0].x, own.lifeline("A") - 10, accuracy: 0.01)
        XCTAssertEqual(own.helpers("frame")[0].frame.maxX, try XCTUnwrap(own.edge("0").label).frame.maxX + 10, accuracy: 0.01)
        let numbered = draw("autonumber", "opt", "A->>B: x", "end")
        XCTAssertEqual(numbered.helpers("frame")[0].x, numbered.helpers("number")[0].x - 10, accuracy: 0.01)
    }

    func test_MR77_wideTextsAndEmptyFrames() {
        let long = "a text that is much longer than everything between the two participants of this diagram"
        for lines in [["alt \(long)", "A->>B: x", "end"], ["alt", "A->>B: x", "else \(long)", "end"]] {
            let drawing = MermaidDrawing((["sequenceDiagram"] + lines).joined(separator: "\n"))
            XCTAssertEqual(drawing.sequenceProblems, [])
            XCTAssertEqual(drawing.helpers("frame")[0].frame.maxX - drawing.helpers("text").last!.frame.maxX, 10, accuracy: 0.01)
        }
        let empty = draw("participant A", "participant B", "participant C", "loop", "end")
        XCTAssertEqual(empty.helpers("frame")[0].x, empty.lifeline("A") - 10, accuracy: 0.01)
        XCTAssertEqual(empty.helpers("frame")[0].frame.maxX, empty.lifeline("C") + 10, accuracy: 0.01)
    }

    func test_MR77_frameWithoutAnEnd() {
        let drawing = draw("loop a", "alt b", "A->>B: x", messages: [
            "Unclosed 'alt' block started at line 3", "Unclosed 'loop' block started at line 2",
        ])
        XCTAssertEqual(drawing.helpers("frame").count, 2)
    }

    func test_MR78_area() {
        let drawing = draw("rect rgb(200, 150, 255)", "A->>B: x", "rect red", "Note over A: n", "end", "end")
        XCTAssertEqual(texts(drawing), [])
        XCTAssertEqual(drawing.helpers("frame").count, 2)
        XCTAssertEqual(
            drawing.style.nodeStyles["\nframe 0"], .init(fillColor: drawing.style.groupFillColor, strokeColor: .clear, isBehindLines: true)
        )
    }

    // MARK: - The whole picture

    func test_MR79_title() throws {
        for text in ["sequenceDiagram\ntitle My #lt;first> diagram\nA->>B: x", "---\ntitle: \"My #lt;first> diagram\"\n---\nsequenceDiagram\nA->>B: x"] {
            let drawing = MermaidDrawing(text), title = try drawing.node("\ntitle")
            XCTAssertEqual(drawing.nodeLabels["\ntitle"], "My <first> diagram")
            XCTAssertEqual(drawing.sequenceProblems, [])
            XCTAssertEqual(title.middle.x, try XCTUnwrap(drawing.layout).size.width / 2, accuracy: 0.01)
            XCTAssertEqual(try drawing.node("A").y - title.frame.maxY, 8, accuracy: 0.01)
            let style = drawing.style
            XCTAssertEqual(style.nodeStyles["\ntitle"], .init(fillColor: style.edgeLabelBackground, strokeColor: .clear, fontColor: style.edgeFontColor))
        }
        let wide = draw("title \(String(repeating: "wide ", count: 20))", "participant A")
        XCTAssertEqual(try wide.node("A").middle.x, try XCTUnwrap(wide.layout).size.width / 2, accuracy: 0.01)
    }

    func test_MR79_deepAndLongTexts() throws {
        func nested(_ levels: Int) -> MermaidDrawing {
            MermaidDrawing("sequenceDiagram\nA->>B: x\n" + String(repeating: "loop x\n", count: levels) + "A->>B: y\n" + String(repeating: "end\n", count: levels))
        }
        let frames = nested(30).helpers("frame")
        XCTAssertEqual(frames.map { $0.x - frames[0].x }, (0..<30).map { 10 * Double($0) })
        XCTAssertGreaterThan(nested(5_000).helpers("frame").count, 30)
        func time(_ count: Int) -> Duration {
            let text = "sequenceDiagram\n" + (0..<count).map { "A\($0 % 50)->>+B\($0 % 40): x\nNote over B1: y\nloop z\nB1->>-A1: w\nend\n" }.joined()
            return computingTime { XCTAssertNotNil(MermaidDrawing(text).layout) }
        }
        _ = time(100)
        XCTAssertLessThan(time(2000) / 8, max(time(250), .milliseconds(5)) * 4)
    }
}
