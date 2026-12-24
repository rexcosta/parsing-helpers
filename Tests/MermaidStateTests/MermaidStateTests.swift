import XCTest
import MermaidCore
import MermaidState
import ParserCore

final class MermaidStateTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = StateDiagramParser()

    private func parse(_ source: String) -> (StateDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Simple States

    func test_simpleStates() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 2)
        // Active should appear in states
        let names = diagram?.states.map { $0.id } ?? []
        XCTAssertTrue(names.contains("Active"))
    }

    func test_stateWithDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state "Waiting for input" as waiting
            waiting --> processing
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let waiting = diagram?.states.first { $0.id == "waiting" }
        XCTAssertNotNil(waiting)
        XCTAssertEqual(waiting?.description, "Waiting for input")
    }

    func test_stateWithColonDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            processing : Processing data
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let processing = diagram?.states.first { $0.id == "processing" }
        XCTAssertNotNil(processing)
        XCTAssertEqual(processing?.description, "Processing data")
    }

    // MARK: - Transitions with Labels

    func test_transitionWithLabel() {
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

    func test_transitionWithoutLabel() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            A --> B
        """)
        XCTAssertEqual(diagram?.transitions.count, 1)
        XCTAssertNil(diagram?.transitions.first?.label)
    }

    // MARK: - Start and End States

    func test_startAndEndStates() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            [*] --> Active
            Active --> [*]
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 2)

        let t1 = diagram?.transitions[0]
        XCTAssertEqual(t1?.from, "[*]")
        XCTAssertEqual(t1?.to, "Active")

        let t2 = diagram?.transitions[1]
        XCTAssertEqual(t2?.from, "Active")
        XCTAssertEqual(t2?.to, "[*]")
    }

    // MARK: - Composite States

    func test_compositeState() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Outer {
                A --> B
            }
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let outer = diagram?.states.first { $0.id == "Outer" }
        XCTAssertNotNil(outer)
        XCTAssertEqual(outer?.type, .composite)
        XCTAssertEqual(outer?.transitions?.count, 1)
        XCTAssertEqual(outer?.transitions?.first?.from, "A")
        XCTAssertEqual(outer?.transitions?.first?.to, "B")
    }

    func test_nestedCompositeState() {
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
        XCTAssertNotNil(outer)
        XCTAssertEqual(outer?.type, .composite)

        let inner = outer?.children?.first { $0.id == "Inner" }
        XCTAssertNotNil(inner)
        XCTAssertEqual(inner?.type, .composite)
        XCTAssertEqual(inner?.transitions?.count, 1)
    }

    func test_emptyCompositeState() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            state Empty {
            }
        """)
        let empty = diagram?.states.first { $0.id == "Empty" }
        XCTAssertNotNil(empty)
        XCTAssertEqual(empty?.type, .composite)
        XCTAssertEqual(empty?.children?.count ?? 0, 0)
        XCTAssertEqual(empty?.transitions?.count ?? 0, 0)
    }

    // MARK: - Concurrent Regions

    func test_concurrentRegions() {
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
        XCTAssertEqual(parallel?.concurrentRegions?.count, 2)

        // First region has transitions involving A, B
        let region1 = parallel?.concurrentRegions?.first
        XCTAssertNotNil(region1)
        XCTAssertGreaterThanOrEqual(region1?.transitions.count ?? 0, 2)

        // Second region has transitions involving C, D
        let region2 = parallel?.concurrentRegions?.last
        XCTAssertNotNil(region2)
        XCTAssertGreaterThanOrEqual(region2?.transitions.count ?? 0, 2)
    }

    // MARK: - Forks and Joins

    func test_forkPseudoState() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state fork1 <<fork>>
            [*] --> fork1
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let fork = diagram?.states.first { $0.id == "fork1" }
        XCTAssertNotNil(fork)
        XCTAssertEqual(fork?.type, .fork)
    }

    func test_joinPseudoState() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            state join1 <<join>>
            join1 --> [*]
        """)
        let join = diagram?.states.first { $0.id == "join1" }
        XCTAssertNotNil(join)
        XCTAssertEqual(join?.type, .join)
    }

    func test_forkAndJoinTogether() {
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
        XCTAssertEqual(diagram?.transitions.count, 6)

        let fork = diagram?.states.first { $0.id == "fork1" }
        XCTAssertEqual(fork?.type, .fork)

        let join = diagram?.states.first { $0.id == "join1" }
        XCTAssertEqual(join?.type, .join)
    }

    // MARK: - Choice

    func test_choicePseudoState() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state check <<choice>>
            [*] --> check
            check --> Active : Yes
            check --> Inactive : No
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let choice = diagram?.states.first { $0.id == "check" }
        XCTAssertNotNil(choice)
        XCTAssertEqual(choice?.type, .choice)
        XCTAssertEqual(diagram?.transitions.count, 3)
    }

    // MARK: - Notes

    func test_singleLineNote() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            Active : System is active
            note right of Active : This is a note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.stateId, "Active")
        XCTAssertEqual(note?.position, .rightOf)
        XCTAssertEqual(note?.text, "This is a note")
    }

    func test_noteLeftOf() {
        let (diagram, _) = parse("""
        stateDiagram-v2
            state Active
            note left of Active : Left note
        """)
        let note = diagram?.notes.first
        XCTAssertNotNil(note)
        XCTAssertEqual(note?.position, .leftOf)
        XCTAssertEqual(note?.text, "Left note")
    }

    func test_multiLineNote() {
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
        // Multi-line note should contain both lines
        XCTAssertTrue(note?.text.contains("Multi-line") ?? false)
        XCTAssertTrue(note?.text.contains("note content") ?? false)
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.states.count, 0)
        XCTAssertEqual(diagram?.transitions.count, 0)
    }

    // MARK: - Error Recovery

    func test_errorRecovery_unclosedComposite() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state Missing {
                A --> B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        // Should still produce the composite with best-effort parsing
        let missing = diagram?.states.first { $0.id == "Missing" }
        XCTAssertNotNil(missing)
    }

    func test_errorRecovery_missingKeyword() {
        let (diagram, diag) = parse("not a diagram")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - v1 Declaration

    func test_v1Declaration() {
        let (diagram, diag) = parse("""
        stateDiagram
            [*] --> Active
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.transitions.count, 1)
    }

    // MARK: - State with Description via state keyword

    func test_stateKeywordWithDescription() {
        let (diagram, diag) = parse("""
        stateDiagram-v2
            state "Waiting for input" as waiting
            state "Processing data" as processing
            waiting --> processing
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let waiting = diagram?.states.first { $0.id == "waiting" }
        XCTAssertEqual(waiting?.description, "Waiting for input")
        let processing = diagram?.states.first { $0.id == "processing" }
        XCTAssertEqual(processing?.description, "Processing data")
    }
}
