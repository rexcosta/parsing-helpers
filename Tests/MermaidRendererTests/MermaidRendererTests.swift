import DiagramRenderer
import MermaidCore
import MermaidParser
import ParserCore
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// What comes back for any text: a drawing, or none and the reason.
final class MermaidRendererTests: XCTestCase {

    func test_MR01_nothingToDraw() {
        for text in ["", " \n%% only a comment", "hello world", "flowchart LR", "stateDiagram-v2\n", "---\ntitle: Alone\n---\nflowchart LR"] {
            let drawing = MermaidRenderer().render(text)
            XCTAssertNil(drawing.layout, text)
            XCTAssertEqual(drawing.nodeLabels, [:], text)
            XCTAssertEqual(drawing.edgeLabels, [:], text)
            XCTAssertEqual(drawing.diagnostics, MermaidParser().parse(text).diagnostics, text)
        }
    }

    func test_MR02_kindsThatAreNotDrawn() {
        let texts = [
            "gitGraph\ncommit", "timeline\n2024 : A", "gantt\nsection S\nA : a1, 2024-01-01, 1d", "sequenceDiagram\nA->>B: Hi",
            "classDiagram\nclass A", "erDiagram\nA { int id }",
        ]
        for text in texts {
            let drawing = MermaidRenderer().render("%% a comment\n\(text)")
            XCTAssertNil(drawing.layout, text)
            let keyword = text.prefix { $0 != "\n" }
            XCTAssertEqual(drawing.diagnostics.map(\.message), ["'\(keyword)' cannot be drawn yet"], text)
            XCTAssertEqual(drawing.diagnostics.map(\.code), [MermaidDiagnosticCode.unsupportedDiagram.rawValue], text)
            XCTAssertEqual(drawing.diagnostics.map(\.severity), [.warning], text)
            XCTAssertEqual(drawing.diagnostics.map(\.range.start.line), [1], text)
            XCTAssertEqual(drawing.diagnostics.map { $0.range.end.offset - $0.range.start.offset }, [keyword.utf8.count], text)
        }
    }

    /// The message comes behind those of the parser.
    func test_MR02_messagesOfTheParserStay() {
        let text = "sequenceDiagram\nA->>B: Hi\n???"
        let expected = MermaidParser().parse(text).diagnostics.map(\.message)
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(MermaidRenderer().render(text).diagnostics.map(\.message), expected + ["'sequenceDiagram' cannot be drawn yet"])
    }

    @MainActor
    func test_MR03_viewOfNothingHasNoSize() {
        XCTAssertNil(ImageRenderer(content: MermaidView("")).cgImage)
        XCTAssertNil(ImageRenderer(content: MermaidView(MermaidRenderer().render("gitGraph\ncommit"))).cgImage)
    }
}
