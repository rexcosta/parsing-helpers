import MermaidCore
import MermaidState
import ParserCore
import XCTest

/// Each state is listed once, with everything that the text says about it.
final class StateListTests: XCTestCase {

    private func parse(_ statements: String) -> (diagram: StateDiagram?, diagnostics: DiagnosticCollection) {
        let source = "stateDiagram-v2\n\(statements)"
        let result = StateDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
        return (result.0, result.1)
    }

    /// The states, each in one line: `A choice`, `B: text` or `C composite {D; E}`.
    private func states(_ statements: String) -> [String] {
        describe(parse(statements).diagram?.states ?? [])
    }

    private func describe(_ states: [StateDefinition]) -> [String] {
        states.map { state in
            var line = state.id + (state.type == .simple ? "" : " \(state.type)") + (state.description.map { ": \($0)" } ?? "")
            for part in [state.children ?? []] + (state.concurrentRegions ?? []).map(\.states) where !part.isEmpty {
                line += " {\(describe(part).joined(separator: "; "))}"
            }
            return line
        }
    }

    // MARK: - STP-59 One entry for each state

    func test_STP59_usedFirstAndDescribedLater() {
        XCTAssertEqual(states("A --> B\nB : text\nB --> C"), ["A", "B: text", "C"])
        XCTAssertEqual(states("A --> B\nstate \"text\" as A"), ["A: text", "B"])
        XCTAssertEqual(states("A --> B\nstate A <<choice>>"), ["A choice", "B"])
        XCTAssertEqual(states("A --> B\nstate A {\nC\n}"), ["A composite {C}", "B"])
        XCTAssertEqual(states("A\nA\nstate A"), ["A"])
    }

    func test_STP59_descriptionsAddUp() {
        XCTAssertEqual(states("A : one\nA : two"), ["A: one\ntwo"])
        XCTAssertEqual(states("state \"one\" as A {\nB\n}\nA : two"), ["A composite: one\ntwo {B}"])
        XCTAssertEqual(states("state A <<fork>>\nA --> B\nA : one"), ["A fork: one", "B"])
        XCTAssertEqual(states("state \"\" as A\nA : one\nstate \"\" as A"), ["A: one"])
        XCTAssertEqual(states("A\nstate \"\" as A\nA --> B"), ["A: ", "B"])
    }

    func test_STP59_insideOfAStateAndItsRegions() {
        XCTAssertEqual(states("state C {\nA --> B\nB : text\n--\nD --> E\nD : text\n}"), ["C composite {A; B: text} {D: text; E}"])
    }

    /// The parts of a composite state add up as well.
    func test_STP59_compositeStateInTwoParts() {
        let first = parse("state C {\ndirection LR\nA --> B\n}\nstate C {\nB : text\nB --> D\n}\nstate C").diagram?.states
        XCTAssertEqual(describe(first ?? []), ["C composite {A; B: text; D}"])
        XCTAssertEqual(first?.first?.transitions?.map(\.to), ["B", "D"])
        XCTAssertEqual(first?.first?.direction, .leftToRight)
        XCTAssertEqual(states("state C {\nA\n--\nB\n}\nstate C {\nD\n}"), ["C composite {D} {A} {B}"])
        XCTAssertEqual(states("state C {\nA\n--\nB\n}\nstate C {\nD\n--\nE\n}"), ["C composite {A} {B} {D} {E}"])
    }

    /// The state around an arrow or a note is not its own child.
    func test_STP59_nameOfTheStateAround() {
        XCTAssertEqual(states("state C {\nC --> A\nstate D {\nnote left of C : text\nB --> D\n}\n}\nC --> E"), ["C composite {A; D composite {B}}", "E"])
        XCTAssertEqual(states("state C {\nA\n}\nstate D {\nC\n}"), ["C composite {A}", "D composite {C}"])
    }

    /// The range is the one of the last statement that says more than the name.
    func test_STP59_rangeOfADescribedState() {
        let states = parse("A --> B\nB : text\nA --> B").diagram?.states
        XCTAssertEqual(states?.map(\.range.start.line), [1, 2])
    }

    // MARK: - STP-04 Ranges

    /// A range has no blanks at its end.
    func test_STP04_ranges() {
        let text = "  A  -->  B  : x  ; B : y  \n  D  ; note left of A : n  \n state \"e\" as E { F  --> G  } \n state H  "
        func parts(_ ranges: [SourceRange]?) -> [String] { (ranges ?? []).map { $0.substring(from: "stateDiagram-v2\n" + text) } }
        let diagram = parse(text).diagram
        XCTAssertEqual(parts(diagram?.transitions.map(\.range)), ["A  -->  B  : x"])
        XCTAssertEqual(parts(diagram?.states.map(\.range)), ["A  -->  B  : x", "B : y", "D", "state \"e\" as E { F  --> G  }", "state H"])
        XCTAssertEqual(parts(diagram?.notes.map(\.range)), ["note left of A : n"])
        XCTAssertEqual(parts(diagram?.states[3].transitions?.map(\.range)), ["F  --> G"])
        XCTAssertEqual(parts(diagram?.states[3].children?.map(\.range)), ["F  --> G", "F  --> G"])
    }

    /// A region without a statement has an empty range, not the one of the `--` behind it.
    func test_STP04_rangesOfRegions() {
        let text = "state C {\n A\n\n --\n --\n B %% note\n }"
        let regions = parse(text).diagram?.states.first?.concurrentRegions
        XCTAssertEqual(regions?.map { $0.range.substring(from: "stateDiagram-v2\n" + text) }, ["A", "", "B"])
    }

    // MARK: - STP-60 Names

    func test_STP60_namesWithDigitsAndSigns() {
        for name in ["1", "2.5", "s.1", "a/b", "R&D", "1a", "a-b", "a-1.5", "a*b", "a$b", "end", "click", "ä1", "#lt;x"] {
            XCTAssertEqual(states("\(name) --> Z"), [name, "Z"], name)
            XCTAssertEqual(states("Z --> \(name)"), ["Z", name], name)
            XCTAssertEqual(states("\(name) : text"), ["\(name): text"], name)
            XCTAssertEqual(states("state \"text\" as \(name)"), ["\(name): text"], name)
            XCTAssertEqual(states("state \(name) {\nA\n}"), ["\(name) composite {A}"], name)
            XCTAssertEqual(parse("note left of \(name) : text").diagram?.notes.map(\.stateId), [name], name)
            XCTAssertTrue(parse("\(name) --> Z").diagnostics.isEmpty, name)
        }
    }

    // MARK: - STP-16 The word `state`

    func test_STP16_stateIsAName() {
        for text in ["state", "state %% comment", "[*] --> state", "state-->[*]", "state --> state : text"] {
            XCTAssertEqual(states(text), ["state"], text)
            XCTAssertEqual(states("state C {\n\(text)\n}\nstate D"), ["C composite {state}", "D"], text)
            XCTAssertEqual(parse(text).diagnostics.map(\.message), [], text)
        }
        for text in ["state : text", "state: text", "state --> [*]\nstate : text"] {
            XCTAssertEqual(states(text), ["state: text"], text)
            XCTAssertEqual(parse(text).diagnostics.map(\.message), [], text)
        }
    }

    func test_STP16_declarationWithoutAName() {
        for text in ["state {", "state <<fork>>", "state [*] --> A"] {
            XCTAssertEqual(parse(text).diagnostics.map(\.message), ["Expected state name"], text)
        }
    }

    /// `[*]` is the start or the end of an arrow, not a state.
    func test_STP09_STP10_startAndEnd() {
        XCTAssertEqual(states("[*] --> A\nA --> [*]\nstate C {\n[*] --> B\n--\nB --> [*]\n}"), ["A", "C composite {B} {B}"])
    }

    // MARK: - STP-51, GP-42 to GP-44

    func test_STP51_noteOfAnUnknownState() {
        XCTAssertEqual(states("note right of A : text"), ["A"])
        XCTAssertEqual(states("state C {\nnote right of A : text\n}\nA : text"), ["C composite {A}", "A: text"])
    }

    func test_GP42_GP44_titleAndDescription() {
        let (diagram, diagnostics) = parse("accTitle: My title\naccDescr {\n  one --> two\n  three\n}\nA --> B")
        XCTAssertEqual(diagram?.accessibilityTitle, "My title")
        XCTAssertEqual(diagram?.accessibilityDescription, "one --> two\nthree")
        XCTAssertEqual(diagram?.states.map(\.id), ["A", "B"])
        XCTAssertTrue(diagnostics.isEmpty)
        XCTAssertEqual(parse("state C {\naccDescr: text\n}").diagram?.accessibilityDescription, "text")
    }
}
