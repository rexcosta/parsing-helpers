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

    /// The sample files of the parser tests: none stops the process, and every arrow has a line.
    func test_MR01_sampleFiles() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(
            at: tests.appendingPathComponent("MermaidParserTests/Fixtures"), includingPropertiesForKeys: nil
        )
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let drawing = MermaidRenderer().render(text), name = file.lastPathComponent
            switch MermaidParser().parse(text).diagram {
            case .flowchart, .state: XCTAssertFalse(drawing.nodes.isEmpty, name)
            default: XCTAssertNil(drawing.layout, name)
            }
            for edge in drawing.edges { XCTAssertGreaterThanOrEqual(edge.points.count, 2, name) }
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
    func test_MR03_viewHasItsNaturalSize() throws {
        let text = "flowchart LR\nA[Start] --> B{Ready?}", drawing = MermaidRenderer().render(text)
        let size = try XCTUnwrap(drawing.layout).size
        for view in [MermaidView(text), MermaidView(drawing)] {
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            XCTAssertEqual(Double(image.width), size.width, accuracy: 1)
            XCTAssertEqual(Double(image.height), size.height, accuracy: 1)
        }
    }

    @MainActor
    func test_MR03_viewOfNothingHasNoSize() {
        XCTAssertNil(ImageRenderer(content: MermaidView("")).cgImage)
        XCTAssertNil(ImageRenderer(content: MermaidView(MermaidRenderer().render("gitGraph\ncommit"))).cgImage)
    }
}
