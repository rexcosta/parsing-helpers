import XCTest
import MermaidCore
import MermaidState
import ParserCore
import ParserTestUtilities

/// AC-traced tests for the State Diagram parser.
///
/// Each test maps to specific acceptance criteria IDs from
/// `AcceptanceCriteria/mermaid-state-acceptance-criteria.md`.
final class MermaidStateACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = StateDiagramParser()

    private func parse(_ source: String) -> (StateDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - STP-01: Root node structure

    /// STP-01: The state parser produces a `StateDiagram` root node containing
    /// all states, transitions, notes, styles, and metadata.
    func test_STP01_rootNodeStructure() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram, "STP-01: Parser must produce a StateDiagram root node")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertFalse(diagram!.states.isEmpty, "STP-01: Root node must contain states")
        XCTAssertFalse(diagram!.transitions.isEmpty, "STP-01: Root node must contain transitions")
    }

    // MARK: - STP-02: Version detection

    /// STP-02: `stateDiagram-v2` sets `version: .v2`; `stateDiagram` sets `version: .v1`.
    func test_STP02_versionV2() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.version, .v2, "STP-02: stateDiagram-v2 must set version .v2")
    }

    /// STP-02: `stateDiagram` sets `version: .v1`.
    func test_STP02_versionV1() {
        let (diagram, diag) = parse("""
        stateDiagram
            [*] --> Active
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.version, .v1, "STP-02: stateDiagram must set version .v1")
    }

    // MARK: - STP-03: Conformances

    /// STP-03: All state diagram AST types conform to Sendable, Equatable, and Codable.
    func test_STP03_conformances() {
        let range = SourceRange.empty

        // StateDiagram
        let d1 = StateDiagram(version: .v2, states: [], transitions: [], notes: [], range: range)
        let d2 = StateDiagram(version: .v2, states: [], transitions: [], notes: [], range: range)
        XCTAssertEqual(d1, d2, "STP-03: StateDiagram must be Equatable")

        // StateDefinition
        let s1 = StateDefinition(id: "A", description: nil, type: .simple, range: range)
        let s2 = StateDefinition(id: "A", description: nil, type: .simple, range: range)
        XCTAssertEqual(s1, s2, "STP-03: StateDefinition must be Equatable")

        // StateTransition
        let t1 = StateTransition(from: "A", to: "B", label: nil, range: range)
        let t2 = StateTransition(from: "A", to: "B", label: nil, range: range)
        XCTAssertEqual(t1, t2, "STP-03: StateTransition must be Equatable")

        // ConcurrentRegion
        let r1 = ConcurrentRegion(states: [], transitions: [], range: range)
        let r2 = ConcurrentRegion(states: [], transitions: [], range: range)
        XCTAssertEqual(r1, r2, "STP-03: ConcurrentRegion must be Equatable")

        // StateNote
        let n1 = StateNote(stateId: "A", position: .rightOf, text: "note", range: range)
        let n2 = StateNote(stateId: "A", position: .rightOf, text: "note", range: range)
        XCTAssertEqual(n1, n2, "STP-03: StateNote must be Equatable")

        // Codable: encode and decode a StateDiagram
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let encoded = try? encoder.encode(d1)
        XCTAssertNotNil(encoded, "STP-03: StateDiagram must be Codable (encode)")
        if let data = encoded {
            let decoded = try? decoder.decode(StateDiagram.self, from: data)
            XCTAssertEqual(decoded, d1, "STP-03: StateDiagram must be Codable (decode)")
        }
    }

    // MARK: - STP-04: Source ranges

    /// STP-04: Every AST node carries a `range`.
    func test_STP04_sourceRanges() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram)
        // Diagram-level range
        XCTAssertNotEqual(diagram?.range, .empty, "STP-04: Diagram must have range")
        // State range
        if let state = diagram?.states.first {
            XCTAssertNotEqual(state.range, .empty, "STP-04: State must have range")
        }
        // Transition range
        if let transition = diagram?.transitions.first {
            XCTAssertNotEqual(transition.range, .empty, "STP-04: Transition must have range")
        }
    }

    // MARK: - STP-05: Bare identifier declares simple state

    /// STP-05: A bare identifier on its own line declares a simple state.
    func test_STP05_bareIdentifier() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            StateId
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let state = diagram?.states.first { $0.id == "StateId" }
        XCTAssertNotNil(state, "STP-05: Bare identifier must declare a state")
        XCTAssertEqual(state?.type, .simple, "STP-05: Bare identifier state must be .simple")
    }

    // MARK: - STP-06: State with description via "as" keyword

    /// STP-06: `state "Description text" as stateId` declares a state with a description.
    func test_STP06_stateWithAsDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state "Waiting for input" as waiting
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let waiting = diagram?.states.first { $0.id == "waiting" }
        XCTAssertNotNil(waiting, "STP-06: State must be declared")
        XCTAssertEqual(waiting?.description, "Waiting for input", "STP-06: Description must match")
    }

    // MARK: - STP-07: State with colon description

    /// STP-07: `stateId : Description text` declares a state with description using colon syntax.
    func test_STP07_colonDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            processing : Processing data
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let processing = diagram?.states.first { $0.id == "processing" }
        XCTAssertNotNil(processing, "STP-07: State must be declared")
        XCTAssertEqual(processing?.description, "Processing data", "STP-07: Description must match")
    }

    // MARK: - STP-08, STP-09, STP-10: [*] start/end references

    /// STP-08: `[*]` is parsed as a special state reference.
    /// STP-09: When `[*]` is the source, it represents start state.
    /// STP-10: When `[*]` is the target, it represents end state.
    func test_STP08_09_10_startEndStateReferences() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 2)

        // STP-09: [*] as source = start
        let t1 = diagram?.transitions[0]
        XCTAssertEqual(t1?.from, "[*]", "STP-09: [*] as source represents start state")
        XCTAssertEqual(t1?.to, "Active")

        // STP-10: [*] as target = end
        let t2 = diagram?.transitions[1]
        XCTAssertEqual(t2?.from, "Active")
        XCTAssertEqual(t2?.to, "[*]", "STP-10: [*] as target represents end state")
    }

    // MARK: - STP-11, STP-12, STP-13: Pseudo-state annotations

    /// STP-11: `state stateId <<choice>>` declares a choice pseudo-state.
    func test_STP11_choiceAnnotation() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state check <<choice>>
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let check = diagram?.states.first { $0.id == "check" }
        XCTAssertEqual(check?.type, .choice, "STP-11: <<choice>> must set type .choice")
    }

    /// STP-12: `state stateId <<fork>>` declares a fork pseudo-state.
    func test_STP12_forkAnnotation() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state fork1 <<fork>>
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let fork = diagram?.states.first { $0.id == "fork1" }
        XCTAssertEqual(fork?.type, .fork, "STP-12: <<fork>> must set type .fork")
    }

    /// STP-13: `state stateId <<join>>` declares a join pseudo-state.
    func test_STP13_joinAnnotation() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state join1 <<join>>
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let join = diagram?.states.first { $0.id == "join1" }
        XCTAssertEqual(join?.type, .join, "STP-13: <<join>> must set type .join")
    }

    // MARK: - STP-14: Implicit state declaration

    /// STP-14: States appearing in transitions but not explicitly declared are implicitly declared.
    func test_STP14_implicitStateDeclaration() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            A --> B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let stateIds = diagram?.states.map { $0.id } ?? []
        XCTAssertTrue(stateIds.contains("A"), "STP-14: State A must be implicitly declared")
        XCTAssertTrue(stateIds.contains("B"), "STP-14: State B must be implicitly declared")
        XCTAssertEqual(diagram?.states.first { $0.id == "A" }?.type, .simple)
        XCTAssertEqual(diagram?.states.first { $0.id == "B" }?.type, .simple)
    }

    // MARK: - STP-19: Transition arrow syntax

    /// STP-19: Transitions use `-->` arrow.
    func test_STP19_transitionArrow() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            s1 --> s2
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 1)
        XCTAssertEqual(diagram?.transitions[0].from, "s1")
        XCTAssertEqual(diagram?.transitions[0].to, "s2")
    }

    // MARK: - STP-20: Transition labels

    /// STP-20: Transition labels follow a colon.
    func test_STP20_transitionLabel() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            s1 --> s2 : On event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions[0].label, "On event", "STP-20: Transition label must be parsed")
    }

    // MARK: - STP-21, STP-22: Start/end transitions

    /// STP-21: `[*] --> s1` produces a transition from start.
    func test_STP21_startTransition() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            [*] --> s1
        """)
        XCTAssertEqual(diagram?.transitions.first?.from, "[*]", "STP-21: Transition from start state")
        XCTAssertEqual(diagram?.transitions.first?.to, "s1")
    }

    /// STP-22: `s1 --> [*]` produces a transition to end.
    func test_STP22_endTransition() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            s1 --> [*]
        """)
        XCTAssertEqual(diagram?.transitions.first?.from, "s1")
        XCTAssertEqual(diagram?.transitions.first?.to, "[*]", "STP-22: Transition to end state")
    }

    // MARK: - STP-23: Start to end direct transition (semantic error)

    /// STP-23: `[*] --> [*]` produces a semantic error but transition is accepted.
    func test_STP23_startToEndDirect() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> [*]
        """)
        XCTAssertNotNil(diagram, "STP-23: Diagram must still be produced")
        XCTAssertEqual(diagram?.transitions.count, 1, "STP-23: Transition must be in AST")
        XCTAssertEqual(diagram?.transitions[0].from, "[*]")
        XCTAssertEqual(diagram?.transitions[0].to, "[*]")
        XCTAssertTrue(diag.hasErrors, "STP-23: Must produce a semantic error")
        let errorMessages = diag.errors.map { $0.message }
        XCTAssertTrue(errorMessages.contains { $0.contains("start to end") },
                      "STP-23: Error must mention start to end: \(errorMessages)")
    }

    // MARK: - STP-26: Transition with no target

    /// STP-26: `s1 -->` at end of line produces a `syntaxError` diagnostic.
    func test_STP26_transitionNoTarget() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            s1 -->
        """)
        XCTAssertNotNil(diagram, "STP-26: Diagram must still be produced")
        XCTAssertTrue(diag.hasErrors, "STP-26: Must produce a syntax error")
    }

    // MARK: - STP-27, STP-28, STP-29: Composite state

    /// STP-27: `state CompositeId { ... }` declares a composite state.
    /// STP-28: The composite body is parsed recursively.
    /// STP-29: Child states and transitions are stored in composite fields.
    func test_STP27_28_29_compositeState() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Outer {
                A --> B
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let outer = diagram?.states.first { $0.id == "Outer" }
        XCTAssertNotNil(outer, "STP-27: Composite state must be declared")
        XCTAssertEqual(outer?.type, .composite, "STP-27: Must be .composite type")
        XCTAssertEqual(outer?.transitions?.count, 1, "STP-29: Transitions stored in composite")
        XCTAssertEqual(outer?.transitions?.first?.from, "A")
        XCTAssertEqual(outer?.transitions?.first?.to, "B")

        // STP-29: Children
        let childIds = outer?.children?.map { $0.id } ?? []
        XCTAssertTrue(childIds.contains("A"), "STP-29: Child state A must be in children")
        XCTAssertTrue(childIds.contains("B"), "STP-29: Child state B must be in children")
    }

    // MARK: - STP-30: Deep nesting

    /// STP-30: Composite states are nestable to arbitrary depth.
    func test_STP30_deepNesting() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Outer {
                state Inner {
                    A --> B
                }
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let outer = diagram?.states.first { $0.id == "Outer" }
        let inner = outer?.children?.first { $0.id == "Inner" }
        XCTAssertNotNil(inner, "STP-30: Nested composite must be found")
        XCTAssertEqual(inner?.type, .composite)
        XCTAssertEqual(inner?.transitions?.count, 1, "STP-30: Nested transitions must be parsed")
    }

    // MARK: - STP-32: Missing closing brace

    /// STP-32: Missing closing `}` produces syntaxError and best-effort AST.
    func test_STP32_unclosedComposite() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Missing {
                A --> B
        """)
        XCTAssertNotNil(diagram, "STP-32: Must produce best-effort AST")
        XCTAssertTrue(diag.hasErrors, "STP-32: Must produce syntaxError")
        let missing = diagram?.states.first { $0.id == "Missing" }
        XCTAssertNotNil(missing, "STP-32: Composite must be in AST despite missing brace")
        XCTAssertEqual(missing?.type, .composite)
    }

    // MARK: - STP-33: Empty composite

    /// STP-33: `state Empty { }` is valid; produces composite with no children.
    func test_STP33_emptyComposite() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Empty {
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "STP-33: Empty composite is valid")
        let empty = diagram?.states.first { $0.id == "Empty" }
        XCTAssertNotNil(empty)
        XCTAssertEqual(empty?.type, .composite)
        XCTAssertEqual(empty?.children?.count ?? 0, 0, "STP-33: No children")
        XCTAssertEqual(empty?.transitions?.count ?? 0, 0, "STP-33: No transitions")
    }

    // MARK: - STP-34: Composite with only transitions

    /// STP-34: States referenced in transitions are implicitly declared as children.
    func test_STP34_compositeImplicitChildren() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Comp {
                X --> Y
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let comp = diagram?.states.first { $0.id == "Comp" }
        let childIds = comp?.children?.map { $0.id } ?? []
        XCTAssertTrue(childIds.contains("X"), "STP-34: X must be implicitly declared as child")
        XCTAssertTrue(childIds.contains("Y"), "STP-34: Y must be implicitly declared as child")
    }

    // MARK: - STP-35: Composites nested too deeply for the stack

    /// STP-35: the composites that do not fit are skipped with one error, and parsing goes on after them.
    func test_STP35_deeplyNestedComposites() {
        let source = "stateDiagram-v2\n"
            + String(repeating: "state s {\n", count: 1_000) + "a --> b\n" + String(repeating: "}\n", count: 1_000)
            + "y --> z\n"
        let (codes, transitionCount) = onSmallStack { () -> ([String?], Int?) in
            let (diagram, diagnostics) = StateDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
            return (diagnostics.errors.map(\.code), diagram?.transitions.count)
        }
        XCTAssertEqual(codes, [MermaidDiagnosticCode.depthLimitExceeded.rawValue])
        XCTAssertEqual(transitionCount, 1)
    }

    // MARK: - STP-37, STP-38, STP-39: Concurrent regions

    /// STP-37: `--` separates concurrent regions.
    /// STP-38: Each region is parsed as independent sub-diagram.
    /// STP-39: Regions stored in `concurrentRegions`.
    func test_STP37_38_39_concurrentRegions() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Parallel {
                [*] --> A
                A --> B
                --
                [*] --> C
                C --> D
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let parallel = diagram?.states.first { $0.id == "Parallel" }
        XCTAssertNotNil(parallel)
        XCTAssertEqual(parallel?.type, .composite)
        XCTAssertEqual(parallel?.concurrentRegions?.count, 2, "STP-37: Two regions separated by --")

        // STP-38: Each region has own states and transitions
        let region1 = parallel?.concurrentRegions?.first
        XCTAssertNotNil(region1)
        XCTAssertGreaterThanOrEqual(region1?.transitions.count ?? 0, 2,
                                    "STP-38: Region 1 transitions")

        let region2 = parallel?.concurrentRegions?.last
        XCTAssertNotNil(region2)
        XCTAssertGreaterThanOrEqual(region2?.transitions.count ?? 0, 2,
                                    "STP-38: Region 2 transitions")
    }

    // MARK: - STP-45, STP-46: Single-line notes

    /// STP-45: `note right of stateId : text` produces a right-of note.
    func test_STP45_noteRightOf() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            Active : System is active
            note right of Active : This is a note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.stateId, "Active", "STP-45: Note must reference stateId")
        XCTAssertEqual(note?.position, .rightOf, "STP-45: Position must be .rightOf")
        XCTAssertEqual(note?.text, "This is a note", "STP-45: Text must match")
    }

    /// STP-46: `note left of stateId : text` produces a left-of note.
    func test_STP46_noteLeftOf() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Active
            note left of Active : Left side note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .leftOf, "STP-46: Position must be .leftOf")
        XCTAssertEqual(note?.text, "Left side note")
    }

    // MARK: - STP-47, STP-48: Multi-line notes

    /// STP-47: Multi-line notes read all lines between note and end note.
    /// STP-48: `end note` terminates a multi-line note block.
    func test_STP47_48_multiLineNote() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            Active : System is active
            note right of Active
                Multi-line
                note content
            end note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertNotNil(note)
        XCTAssertEqual(note?.position, .rightOf)
        XCTAssertTrue(note?.text.contains("Multi-line") ?? false, "STP-47: Must contain first line")
        XCTAssertTrue(note?.text.contains("note content") ?? false, "STP-47: Must contain second line")
    }

    /// STP-48, STP-50: `end note` on a line of its own ends the note, and parsing goes on after it.
    func test_STP48_50_statementsAfterTheNote() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            note right of A
                the end note comes later
            end note
            A --> B
        """)
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.notes.map(\.text), ["the end note comes later"])
        XCTAssertEqual(diagram?.transitions.map(\.to), ["B"])

        let (inner, innerDiag) = parse("stateDiagram-v2\n  state S {\n  note right of A\n    x\n  end note }\n  note left of S\n    y\n  end note %% c\n  A --> B")
        XCTAssertTrue(innerDiag.isEmpty)
        XCTAssertEqual(inner?.notes.map(\.text), ["x", "y"])
        XCTAssertEqual(inner?.transitions.count, 1)
    }

    /// STP-45, EH-11: Only `right of` and `left of` exist. Any other note is reported as a whole, with its lines.
    func test_STP45_otherPositions() {
        for note in ["note above A : text", "note over A : text", "note over A\n    text\n  end note", "note \"text\" as N"] {
            let (diagram, diag) = parse("stateDiagram-v2\n  \(note)\n  A --> B")
            XCTAssertEqual(diagram?.notes.count, 0, note)
            XCTAssertEqual(diagram?.states.map(\.id), ["A", "B"], note)
            XCTAssertEqual(diag.map(\.severity), [.warning], note)
            XCTAssertEqual(diag.all.first?.message.contains("'\(note)'"), true, note)
        }

        // Such a note takes nothing with it that belongs to a later one
        for note in ["note \"text\" as N", "note over A", "note"] {
            let (diagram, diag) = parse("stateDiagram-v2\n  \(note)\n  A --> B\n  note right of A\n    note this\n  end note")
            XCTAssertEqual(diagram?.transitions.count, 1, note)
            XCTAssertEqual(diagram?.notes.map(\.text), ["note this"], note)
            XCTAssertEqual(diag.all.first?.message.contains("'\(note)'"), true, note)
        }
    }

    /// STP-49, EH-10: A note without `end note` and an `end note` without a note are reported.
    func test_STP49_unmatchedEndNote() {
        let (_, unclosed) = parse("stateDiagram-v2\n  note right of A\n    text\n  A --> B")
        XCTAssertEqual(unclosed.map(\.code), [MermaidDiagnosticCode.unclosedBlock.rawValue])
        XCTAssertEqual(unclosed.all.first?.range.start.line, 1)

        let (diagram, stray) = parse("stateDiagram-v2\n  A --> B\n  end note\n  B --> C")
        XCTAssertEqual(stray.map(\.code), [MermaidDiagnosticCode.syntaxError.rawValue])
        XCTAssertEqual(diagram?.transitions.map(\.to), ["B", "C"])
    }

    /// STP-31, STP-45: Notes and directions inside composite states and their regions are kept.
    func test_STP31_45_insideCompositeStates() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state One {
                direction LR
                A --> B
                note right of A : first
            }
            state Two {
                C --> D
                note right of C : second
                --
                direction BT
                E --> F
                note left of E
                    third
                end note
            }
        """)
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.notes.map(\.text), ["first", "second", "third"])
        XCTAssertNil(diagram?.direction)
        XCTAssertEqual(diagram?.states.map(\.direction), [.leftToRight, nil])
        XCTAssertEqual(diagram?.states.last?.concurrentRegions?.map(\.direction), [nil, .bottomToTop])
    }

    /// STP-37, STP-38: Braces and `--` in labels and notes do not disturb the regions, and `--` may have company.
    func test_STP37_38_regionsBesideText() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state C {
                D --> E : a } b {
                note right of D
                    --
                    }
                end note
                -- %% second
                F --> G
                --;
                H --> I
            }
            state J {
                note right of J
                    --
                end note
                K
            }
        """)
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.states.first?.concurrentRegions?.map { $0.transitions.map(\.to) }, [["E"], ["G"], ["I"]])
        XCTAssertNil(diagram?.states.last?.concurrentRegions)
        XCTAssertEqual(diagram?.states.last?.children?.map(\.id), ["K"])
    }

    /// STP-11 to STP-13, EH-11: An annotation that the parser does not know, or cannot use, is reported.
    func test_STP11_unknownAnnotation() {
        let (diagram, diag) = parse("stateDiagram-v2\n  state A <<chioce>>\n  state B <<fork>> { x }\n  state C <<join>>")
        XCTAssertEqual(diagram?.states.map(\.type), [.simple, .composite, .join])
        XCTAssertEqual(diag.map(\.severity), [.warning, .warning])
        XCTAssertEqual(diag.map(\.message).map { $0.contains("'<<chioce>>'") || $0.contains("'<<fork>>'") }, [true, true])
    }

    // MARK: - Statements and braces on one line

    /// STP-27, STP-30: A `}` closes its composite state wherever it stands, also twice in a row.
    func test_STP27_30_compositesOnOneLine() {
        let (diagram, diag) = parse("stateDiagram-v2\n  state A { state B { x --> y }}\n  state C { z }\n  A --> C")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.transitions.map(\.to), ["C"])
        XCTAssertEqual(diagram?.states.first?.children?.first?.transitions?.map(\.to), ["y"])
    }

    /// STP-24: A label is everything up to the end of the line, braces included.
    func test_STP24_bracesInLabels() {
        let (diagram, diag) = parse("stateDiagram-v2\n  A --> B : go {{x}}\n  state C {\n    D --> E : a } b\n  }\n  B : say }}")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.transitions.first?.label, "go {{x}}")
        XCTAssertEqual(diagram?.states.first { $0.id == "C" }?.transitions?.map(\.label), ["a } b"])
        XCTAssertEqual(diagram?.states.last?.description, "say }}")
    }

    /// GP-08: `;` separates statements.
    func test_GP08_semicolons() {
        let (diagram, diag) = parse("stateDiagram-v2; A --> B; B --> C : go; state D; note right of D : text; D --> A")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.transitions.map(\.to), ["B", "C", "A"])
        XCTAssertEqual(diagram?.transitions.map(\.label), [nil, "go", nil])
        XCTAssertEqual(diagram?.notes.map(\.text), ["text"])
    }

    /// LX-37, GP-40: The `;` of an entity code ends nothing.
    func test_GP40_entityCodes() {
        let (diagram, diag) = parse("stateDiagram-v2\n  A --> B : I #9829; you; C : a #lt; b\n  note right of A : x #gt; y")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.states.map(\.id), ["A", "B", "C"])
        XCTAssertEqual(diagram?.transitions.map(\.label), ["I #9829; you"])
        XCTAssertEqual(diagram?.states.last?.description, "a #lt; b")
        XCTAssertEqual(diagram?.notes.map(\.text), ["x #gt; y"])
    }

    /// STP-43, EH-26: A stray `--` or `}` is reported, and parsing goes on after it.
    func test_STP43_strayMarkers() {
        for marker in ["--", "}"] {
            let (diagram, diag) = parse("stateDiagram-v2\n  A --> B\n  \(marker)\n  B --> C")
            XCTAssertEqual(diagram?.transitions.map(\.to), ["B", "C"], marker)
            XCTAssertEqual(diag.map(\.code), [MermaidDiagnosticCode.syntaxError.rawValue], marker)
            XCTAssertEqual(diag.all.first?.range.end.column, 2 + marker.count, marker)
        }
    }

    /// EH-11: What the parser does not know is left out, with a warning that quotes it. Nothing is made up from it.
    func test_EH11_unrecognizedText() {
        for (line, text) in [
            ("classDef red fill:#f00", "classDef red fill:#f00"), ("class B red", "class B red"), ("direction UP", "direction UP"),
            ("?? what", "?? what"), ("B is this", "B is this"), ("D is new", "D is new"), ("A:::red --> B", ":::red"),
            ("A :::red --> B", ":::red"), ("style A fill:#f00", "style A fill:#f00"), ("hide empty description", "hide empty description"),
            ("[* --> B", "[* --> B"), ("A --> B now", "now"), ("state B now", "now"), ("direction LR now", "now"),
        ] {
            let (diagram, diag) = parse("stateDiagram-v2\n  A --> B\n  \(line)\n  B --> C")
            XCTAssertEqual(diagram.map { Set($0.states.map(\.id)) }, ["A", "B", "C"], line)
            XCTAssertEqual(diag.map(\.severity), [.warning], line)
            XCTAssertEqual(diag.all.first?.message.contains("'\(text)'"), true, line)
        }
        XCTAssertEqual(parse("stateDiagram-v2\n  A:::red --> B:::blue : go").0?.transitions.map(\.label), ["go"])
        XCTAssertEqual(parse("stateDiagram-v2 now\n  A --> B").1.map(\.severity), [.warning])
    }

    /// EH-11: The lines of an `accDescr { … }` are text. It is reported as a whole.
    func test_EH11_descriptionBlock() {
        let (diagram, diag) = parse("stateDiagram-v2\n  accDescr {\n    one\n    A --> B\n  }\n  C")
        XCTAssertEqual(diagram?.states.map(\.id), ["C"])
        XCTAssertEqual(diag.map { [$0.range.start.line, $0.range.end.line] }, [[1, 4]])
    }

    /// EH-11: An error about a statement that is skipped covers all of it.
    func test_EH11_errorsCoverTheStatement() {
        for line in ["A --> 1 : important", "state 5 : lost", "state \"d\" as 7 rest", "note right of 9 : gone"] {
            let (diagram, diag) = parse("stateDiagram-v2\n  \(line)\n  B")
            XCTAssertEqual(diagram?.states.map(\.id), ["B"], line)
            XCTAssertEqual(diag.map(\.severity), [.error], line)
            XCTAssertEqual(diag.map { [$0.range.start.column, $0.range.end.column] }, [[2, 2 + line.count]], line)
        }
    }

    /// EH-11: Comments and directives are no content, and tokens may come without an `.eof`.
    func test_EH11_nothingToReport() {
        XCTAssertTrue(parse("stateDiagram-v2 %% c\n  %%{init: {}}%%\n  A --> B %% c\n  C %% c").1.isEmpty)
        for source in ["stateDiagram-v2\n  A", "stateDiagram-v2\n  A --> B", "stateDiagram-v2\n  A:::red", "stateDiagram-v2\n  state A {"] {
            let (diagram, _) = StateDiagramParser().parse(tokens: MermaidLexer().tokenize(source).dropLast(), source: source)
            XCTAssertEqual(diagram?.states.first?.id, "A", source)
        }
        for (source, errors) in [("%%{", 1), ("stateDiagram-v2\n  state A {\n  state B { x }", 1)] {
            XCTAssertEqual(StateDiagramParser().parse(tokens: MermaidLexer().tokenize(source).dropLast(), source: source).1.count, errors, source)
        }
    }

    // MARK: - STP-56, STP-57, STP-58: Transition scoping

    /// STP-56: Root transitions contain ONLY root-level transitions.
    /// STP-57: Composite transitions contain those declared within composite body.
    /// STP-58: A transition never appears in both root and composite.
    func test_STP56_57_58_transitionScoping() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> A
            A --> B
            state A {
                [*] --> Inner1
                Inner1 --> Inner2
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // STP-56: Root transitions only
        let rootTransitions = diagram?.transitions ?? []
        XCTAssertEqual(rootTransitions.count, 2, "STP-56: Root must have exactly 2 transitions")
        let rootFromTo = rootTransitions.map { "\($0.from)->\($0.to)" }
        XCTAssertTrue(rootFromTo.contains("[*]->A"), "STP-56: Root must contain [*]->A")
        XCTAssertTrue(rootFromTo.contains("A->B"), "STP-56: Root must contain A->B")

        // STP-57: Composite A's transitions
        let compA = diagram?.states.first { $0.id == "A" && $0.type == .composite }
        XCTAssertNotNil(compA, "STP-57: Composite A must exist")
        let innerTransitions = compA?.transitions ?? []
        XCTAssertEqual(innerTransitions.count, 2, "STP-57: Composite A must have 2 transitions")
        let innerFromTo = innerTransitions.map { "\($0.from)->\($0.to)" }
        XCTAssertTrue(innerFromTo.contains("[*]->Inner1"), "STP-57: Inner must contain [*]->Inner1")
        XCTAssertTrue(innerFromTo.contains("Inner1->Inner2"), "STP-57: Inner must contain Inner1->Inner2")

        // STP-58: No overlap
        for rootT in rootTransitions {
            for innerT in innerTransitions {
                XCTAssertTrue(rootT != innerT, "STP-58: Transition must not appear in both root and composite")
            }
        }
    }

    // MARK: - TC-ST-01: Minimal State Diagram

    /// TC-ST-01: Minimal state diagram with start/end transitions.
    func test_TC_ST_01_minimalStateDiagram() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.version, .v2)
        XCTAssertEqual(diagram?.transitions.count, 2)

        // States: Active (simple)
        let active = diagram?.states.first { $0.id == "Active" }
        XCTAssertNotNil(active)
        XCTAssertEqual(active?.type, .simple)

        // Transitions
        XCTAssertEqual(diagram?.transitions[0].from, "[*]")
        XCTAssertEqual(diagram?.transitions[0].to, "Active")
        XCTAssertEqual(diagram?.transitions[1].from, "Active")
        XCTAssertEqual(diagram?.transitions[1].to, "[*]")
    }

    // MARK: - TC-ST-02: State with Descriptions

    /// TC-ST-02: State with descriptions via "as" and colon syntax.
    func test_TC_ST_02_stateWithDescriptions() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state "Waiting for input" as waiting
            processing : Processing data
            waiting --> processing
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let waiting = diagram?.states.first { $0.id == "waiting" }
        XCTAssertEqual(waiting?.description, "Waiting for input")

        let processing = diagram?.states.first { $0.id == "processing" }
        XCTAssertEqual(processing?.description, "Processing data")

        XCTAssertEqual(diagram?.transitions.count, 1)
    }

    // MARK: - TC-ST-03: Composite States (Nested)

    /// TC-ST-03: Nested composite states with child states and transitions.
    func test_TC_ST_03_compositeStatesNested() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Outer {
                state Inner {
                    A --> B
                }
                Inner --> C
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let outer = diagram?.states.first { $0.id == "Outer" }
        XCTAssertNotNil(outer)
        XCTAssertEqual(outer?.type, .composite)

        // Inner composite
        let inner = outer?.children?.first { $0.id == "Inner" }
        XCTAssertNotNil(inner)
        XCTAssertEqual(inner?.type, .composite)
        XCTAssertEqual(inner?.transitions?.count, 1)
        XCTAssertEqual(inner?.transitions?.first?.from, "A")
        XCTAssertEqual(inner?.transitions?.first?.to, "B")

        // Outer transition: Inner --> C
        let outerTransitions = outer?.transitions ?? []
        XCTAssertTrue(outerTransitions.contains { $0.from == "Inner" && $0.to == "C" })
    }

    // MARK: - TC-ST-04: Concurrent Regions

    /// TC-ST-04: Concurrent regions within a composite state.
    func test_TC_ST_04_concurrentRegions() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Parallel {
                [*] --> A
                A --> B
                --
                [*] --> C
                C --> D
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let parallel = diagram?.states.first { $0.id == "Parallel" }
        XCTAssertNotNil(parallel)
        XCTAssertEqual(parallel?.concurrentRegions?.count, 2)

        // Region 1: A, B
        let r1States = parallel?.concurrentRegions?[0].states.map { $0.id } ?? []
        XCTAssertTrue(r1States.contains("A"))
        XCTAssertTrue(r1States.contains("B"))

        // Region 2: C, D
        let r2States = parallel?.concurrentRegions?[1].states.map { $0.id } ?? []
        XCTAssertTrue(r2States.contains("C"))
        XCTAssertTrue(r2States.contains("D"))
    }

    // MARK: - TC-ST-05: Choice Pseudo-State

    /// TC-ST-05: Choice pseudo-state with transitions.
    func test_TC_ST_05_choicePseudoState() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state check <<choice>>
            [*] --> check
            check --> Active : Yes
            check --> Inactive : No
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let check = diagram?.states.first { $0.id == "check" }
        XCTAssertEqual(check?.type, .choice)
        XCTAssertEqual(diagram?.transitions.count, 3)
    }

    // MARK: - TC-ST-06: Fork and Join Pseudo-States

    /// TC-ST-06: Fork and join pseudo-states with full workflow.
    func test_TC_ST_06_forkAndJoin() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state fork1 <<fork>>
            state join1 <<join>>
            [*] --> fork1
            fork1 --> A
            fork1 --> B
            A --> join1
            B --> join1
            join1 --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let fork = diagram?.states.first { $0.id == "fork1" }
        XCTAssertEqual(fork?.type, .fork)

        let join = diagram?.states.first { $0.id == "join1" }
        XCTAssertEqual(join?.type, .join)

        XCTAssertEqual(diagram?.transitions.count, 6)
    }

    // MARK: - TC-ST-07: Notes

    /// TC-ST-07: Single-line and multi-line notes.
    func test_TC_ST_07_notes() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            Active : System is active
            note right of Active : This is a note
            note left of Active
                Multi-line
                note content
            end note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 2)

        // First note: single-line, rightOf
        XCTAssertEqual(diagram?.notes[0].position, .rightOf)
        XCTAssertEqual(diagram?.notes[0].text, "This is a note")

        // Second note: multi-line, leftOf
        XCTAssertEqual(diagram?.notes[1].position, .leftOf)
        XCTAssertTrue(diagram?.notes[1].text.contains("Multi-line") ?? false)
        XCTAssertTrue(diagram?.notes[1].text.contains("note content") ?? false)
    }

    // MARK: - TC-ST-08: Direction Override in Composite

    /// TC-ST-08: Direction statement within a composite.
    func test_TC_ST_08_directionOverride() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Horizontal {
                direction LR
                A --> B
                B --> C
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // The composite is parsed; direction is consumed
        let horizontal = diagram?.states.first { $0.id == "Horizontal" }
        XCTAssertNotNil(horizontal)
        XCTAssertEqual(horizontal?.type, .composite)
    }

    // MARK: - TC-ST-09: v1 Declaration

    /// TC-ST-09: `stateDiagram` without `-v2` suffix sets version to .v1.
    func test_TC_ST_09_v1Declaration() {
        let (diagram, diag) = parse("""
        stateDiagram
            [*] --> Active
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.version, .v1)
        XCTAssertEqual(diagram?.transitions.count, 1)
    }

    // MARK: - TC-ST-10: Transition Labels

    /// TC-ST-10: Transitions with labels.
    func test_TC_ST_10_transitionLabels() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            Idle --> Processing : Start job
            Processing --> Complete : Job done
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 2)
        XCTAssertEqual(diagram?.transitions[0].label, "Start job")
        XCTAssertEqual(diagram?.transitions[1].label, "Job done")
    }

    // MARK: - TC-ST-11: Error Recovery - Unclosed Composite

    /// TC-ST-11: Missing `}` causes syntaxError but produces best-effort AST.
    func test_TC_ST_11_unclosedComposite() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Missing {
                A --> B
        """)
        XCTAssertNotNil(diagram, "TC-ST-11: Must produce best-effort AST")
        XCTAssertTrue(diag.hasErrors, "TC-ST-11: Must produce syntaxError")

        let missing = diagram?.states.first { $0.id == "Missing" }
        XCTAssertNotNil(missing)
        XCTAssertEqual(missing?.type, .composite)
        XCTAssertEqual(missing?.transitions?.count, 1)
    }

    // MARK: - TC-ST-12: `--` Ambiguity (Concurrent vs Edge)

    /// TC-ST-12: `--` inside composite is concurrent separator, not edge syntax.
    func test_TC_ST_12_concurrentSeparatorAmbiguity() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Comp {
                A --> B
                --
                C --> D
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let comp = diagram?.states.first { $0.id == "Comp" }
        XCTAssertNotNil(comp)
        XCTAssertEqual(comp?.concurrentRegions?.count, 2,
                       "TC-ST-12: -- must be parsed as concurrent separator")
    }

    // MARK: - TC-ST-13: Start to End Direct

    /// TC-ST-13: `[*] --> [*]` produces semantic error but transition is accepted.
    func test_TC_ST_13_startToEndDirect() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.transitions.count, 1)
        XCTAssertTrue(diag.hasErrors, "TC-ST-13: Must produce semantic error")
        let semanticErrors = diag.errors.filter { $0.code == MermaidDiagnosticCode.semanticError.rawValue }
        XCTAssertFalse(semanticErrors.isEmpty, "TC-ST-13: Error must have semanticError code")
    }

    // MARK: - TC-ST-14: Transition Scoping in Composites

    /// TC-ST-14: Root transitions vs composite transitions are properly scoped.
    func test_TC_ST_14_transitionScoping() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> A
            A --> B
            state A {
                [*] --> Inner1
                Inner1 --> Inner2
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        // Root transitions: [*]-->A, A-->B
        XCTAssertEqual(diagram?.transitions.count, 2, "TC-ST-14: Root must have 2 transitions")

        // Composite A transitions: [*]-->Inner1, Inner1-->Inner2
        let compA = diagram?.states.first { $0.id == "A" && $0.type == .composite }
        XCTAssertNotNil(compA, "TC-ST-14: Composite A must exist")
        XCTAssertEqual(compA?.transitions?.count, 2, "TC-ST-14: Composite must have 2 transitions")
    }

    // MARK: - Direction parsing

    /// STP-31: Direction parsed at root level.
    func test_STP31_directionParsing() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            direction LR
            A --> B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .leftToRight, "Direction LR must be parsed")
    }

    /// Direction TB parsed correctly.
    func test_directionTB() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            direction TB
            A --> B
        """)
        XCTAssertEqual(diagram?.direction, .topToBottom)
    }

    // MARK: - StateVersion enum

    /// StateVersion enum has correct raw values.
    func test_stateVersionEnum() {
        XCTAssertEqual(StateVersion.v1.rawValue, "v1")
        XCTAssertEqual(StateVersion.v2.rawValue, "v2")
    }

    // MARK: - StateType enum

    /// StateType enum has all required cases.
    func test_stateTypeEnum() {
        // Verify all cases exist
        let types: [StateType] = [.simple, .start, .end, .fork, .join, .choice, .composite]
        XCTAssertEqual(types.count, 7)
    }

    // MARK: - StateNotePosition enum

    /// StateNotePosition uses .rightOf and .leftOf.
    func test_stateNotePositionEnum() {
        XCTAssertEqual(StateNotePosition.rightOf.rawValue, "rightOf")
        XCTAssertEqual(StateNotePosition.leftOf.rawValue, "leftOf")
    }

    // MARK: - Backward Compatibility Aliases

    /// Type aliases for backward compatibility work correctly.
    func test_backwardCompatibilityAliases() {
        let range = SourceRange.empty

        // StateNode is alias for StateDefinition
        let node: StateNode = StateDefinition(id: "test", description: nil, type: .simple, range: range)
        XCTAssertEqual(node.id, "test")

        // StateNodeType is alias for StateType
        let nodeType: StateNodeType = .simple
        XCTAssertEqual(nodeType, StateType.simple)

        // StateRegion is alias for ConcurrentRegion
        let region: StateRegion = ConcurrentRegion(states: [], transitions: [], range: range)
        XCTAssertEqual(region.states.count, 0)
    }

    // MARK: - STP-18: Empty description

    /// STP-18: Empty description is valid.
    func test_STP18_emptyDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state "" as emptyState
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let emptyState = diagram?.states.first { $0.id == "emptyState" }
        XCTAssertNotNil(emptyState, "STP-18: State with empty description must be declared")
        XCTAssertEqual(emptyState?.description, "", "STP-18: Description must be empty string")
    }
}
