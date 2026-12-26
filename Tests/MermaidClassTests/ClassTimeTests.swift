import MermaidClass
import MermaidCore
import ParserCore
import ParserTestUtilities
import XCTest

/// Twice the text takes about twice the time, also if it is one long line.
final class ClassTimeTests: XCTestCase {

    // MARK: - CP-67

    /// A `}` ends a statement that is not understood. What stands behind it is not read again for each of them.
    func test_CP67_statementsBetweenBraces() {
        for part in ["style}", "style a}", "a~}", "a~}b}", "}note for a~"] {
            assertTimeGrowsWithLength(of: part) { _ = parseClassDiagram($0) }
        }
    }

    /// The types of all these statements end at the last `~`. What stands behind it is not read again either.
    func test_CP67_longEndOfTheLine() {
        for (start, part, end) in [("", ":::b", ""), ("[\"", "b", "\"]"), (" \"", "b", "\"")] {
            assertTimeGrowsWithLength { bytes in
                String(repeating: "a~}", count: bytes / 6) + "a~" + start + String(repeating: part, count: bytes / 2 / part.count) + end
            } parse: {
                _ = parseClassDiagram($0)
            }
        }
    }

    func test_CP67_manyStyleClasses() {
        assertTimeGrowsWithLength(from: 4_000) { bytes in
            "class a" + (0..<bytes / 7).map { ":::\($0)" }.joined()
        } parse: {
            _ = parseClassDiagram($0)
        }
    }

    /// A statement that is understood counts, also behind others in its line that are not.
    func test_CP67_understoodBehindOthers() {
        XCTAssertEqual(relations("note for a~}d }b~}c~ \"\" --> x"), ["b \"\" --> x"])
        XCTAssertEqual(classes("a~}class b~ c~ x"), ["b<c>"])
        XCTAssertEqual(parseClassDiagram("style a}style b;style c fill:red").diagram?.styleDefinitions.map(\.name), ["c"])
        XCTAssertEqual(parseClassDiagram("note for a~}c~ \"\"}note for b \"text\"").diagram?.notes.map(\.forClass), ["b"])
    }

    /// The first note has no text, because its type ends at the last `~`. That says nothing about a second one whose class
    /// has no type.
    func test_CP67_notesBehindANoteWithoutAText() {
        for (text, note) in [("note for a~}note for b c~ \"\"", "c~ \"\""), ("note for a~}note for b~", "~")] {
            let notes = parseClassDiagram(text).diagram?.notes
            XCTAssertEqual(notes?.map(\.forClass), ["b"], text)
            XCTAssertEqual(notes?.map(\.text), [note], text)
        }
        let result = parseClassDiagram("note for a~}note for b~}c~ \"\"")
        XCTAssertEqual(result.diagram?.notes, [])
        XCTAssertEqual(result.diagnostics.map(\.range.start.column), [0, 11, 12, 23, 24], "each message begins with its statement")
    }
}
