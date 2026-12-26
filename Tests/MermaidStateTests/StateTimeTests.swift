import MermaidCore
import MermaidState
import ParserCore
import ParserTestUtilities
import XCTest

/// Twice the text takes about twice the time, whatever stands in it.
final class StateTimeTests: XCTestCase {

    private func parse(_ source: String) -> (diagram: StateDiagram?, diagnostics: DiagnosticCollection) {
        let result = StateDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
        return (result.0, result.1)
    }

    // MARK: - STP-61

    /// The rest of the line, or the text up to the next note of a state, is not read again for each note without a state.
    func test_STP61_notesWithoutAState() {
        for (part, end) in [("}note", ""), ("note}", ": t"), ("note\n", "note right of A : t")] {
            assertTimeGrowsWithLength(of: part, behind: "stateDiagram-v2\n", before: end) { _ = parse($0) }
        }
    }

    /// Each of these notes has its own end, whatever a search for an earlier one has found.
    func test_STP61_endsOfNotesWithoutAState() {
        let (diagram, diagnostics) = parse("""
            stateDiagram-v2
            note}note : t
            note
            note right of A
            x
            end note
            note
            y
            end note
            B
            """)
        XCTAssertEqual(diagram?.states.map(\.id), ["A", "B"])
        XCTAssertEqual(diagram?.notes.map(\.text), ["x"])
        XCTAssertEqual(diagnostics.map(\.range.start.line), [1, 1, 1, 2, 6])
    }

    /// Such a note has its text in its line, behind a `:` or in quotes. Else the text goes on up to `end note`, also over a line
    /// with the word `note`.
    func test_STP61_textsOfNotesWithoutAState() {
        for (note, states) in [
            ("note : t", ["A", "B"]), ("note \"t\"", ["A", "B"]), ("note", ["B"]), ("note; C : t", ["B"]), ("note\nsee the note below", ["B"]),
        ] {
            XCTAssertEqual(parse("stateDiagram-v2\n\(note)\nA\nend note\nB").diagram?.states.map(\.id), states, note)
        }
    }
}
