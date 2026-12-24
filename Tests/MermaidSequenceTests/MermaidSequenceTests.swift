import XCTest
import MermaidCore
import MermaidSequence
import ParserCore

final class MermaidSequenceTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = SequenceParser()

    private func parse(_ source: String) -> (SequenceDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Participant Declarations

    func test_explicitParticipant() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            participant Alice
            participant Bob
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
        XCTAssertEqual(diagram?.participants[0].participantType, .participant)
    }

    func test_actorDeclaration() {
        let (diagram, _) = parse("""
        sequenceDiagram
            actor Alice
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.participants.count, 1)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[0].participantType, .actor)
    }

    func test_participantWithAlias() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant A as Alice
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.participants.count, 1)
        XCTAssertEqual(diagram?.participants[0].name, "A")
        XCTAssertEqual(diagram?.participants[0].alias, "Alice")
    }

    func test_implicitParticipants() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
    }

    func test_mixedExplicitAndImplicit() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            Alice->>Bob: Hello
        """)
        XCTAssertNotNil(diagram)
        // Alice declared explicitly, Bob implicitly
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
    }

    // MARK: - Arrow Types

    func test_solidArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .solid)
    }

    func test_dottedArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice-->Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .dotted)
    }

    func test_solidFilledArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .solidArrow)
    }

    func test_dottedFilledArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice-->>Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .dottedArrow)
    }

    func test_solidCrossArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice-xBob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .solidCross)
    }

    func test_dottedCrossArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice--xBob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .dottedCross)
    }

    func test_solidOpenArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice-)Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .solidOpen)
    }

    func test_dottedOpenArrow() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice--)Bob: msg
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .dottedOpen)
    }

    // MARK: - Messages

    func test_messageWithText() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello Bob!
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.messages.count, 1)
        let msg = diagram?.messages.first
        XCTAssertEqual(msg?.from, "Alice")
        XCTAssertEqual(msg?.to, "Bob")
        XCTAssertEqual(msg?.text, "Hello Bob!")
    }

    func test_messageEmptyText() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob:
        """)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages.first?.text, "")
    }

    func test_selfMessage() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Alice: Self note
        """)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages.first?.from, "Alice")
        XCTAssertEqual(diagram?.messages.first?.to, "Alice")
    }

    func test_multipleMessages() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
            Bob-->>Alice: Hi back
        """)
        XCTAssertEqual(diagram?.messages.count, 2)
        XCTAssertEqual(diagram?.messages[0].from, "Alice")
        XCTAssertEqual(diagram?.messages[0].to, "Bob")
        XCTAssertEqual(diagram?.messages[0].arrowType, .solidArrow)
        XCTAssertEqual(diagram?.messages[1].from, "Bob")
        XCTAssertEqual(diagram?.messages[1].to, "Alice")
        XCTAssertEqual(diagram?.messages[1].arrowType, .dottedArrow)
    }

    // MARK: - Control Flow Blocks

    func test_loopBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            loop Every minute
                Alice->>Bob: Ping
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .loop)
        XCTAssertEqual(block?.label, "Every minute")
        XCTAssertEqual(block?.messages.count, 1)
    }

    func test_altBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            alt Success
                Alice->>Bob: OK
            else Failure
                Alice->>Bob: Error
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .alt)
        XCTAssertEqual(block?.label, "Success")
        XCTAssertEqual(block?.messages.count, 1)
        XCTAssertNotNil(block?.alternatives)
        XCTAssertEqual(block?.alternatives?.count, 1)
        XCTAssertEqual(block?.alternatives?.first?.label, "Failure")
    }

    func test_optBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            opt Extra
                Alice->>Bob: Bonus
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .opt)
        XCTAssertEqual(diagram?.blocks.first?.label, "Extra")
    }

    func test_parBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            par Action 1
                Alice->>Bob: Hello
            and Action 2
                Alice->>Charlie: Hi
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .par)
        XCTAssertEqual(block?.label, "Action 1")
        XCTAssertEqual(block?.alternatives?.count, 1)
        XCTAssertEqual(block?.alternatives?.first?.label, "Action 2")
    }

    func test_criticalBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            critical Establish connection
                Alice->>Bob: Connect
            option Timeout
                Alice->>Alice: Retry
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .critical)
        XCTAssertEqual(block?.label, "Establish connection")
        XCTAssertEqual(block?.alternatives?.count, 1)
    }

    func test_breakBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            break When error
                Alice->>Bob: Error
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .break)
    }

    // MARK: - Nested Blocks

    func test_nestedBlocks() {
        let (diagram, _) = parse("""
        sequenceDiagram
            loop Retry
                alt Success
                    Alice->>Bob: OK
                else Failure
                    Alice->>Bob: Error
                end
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let loop = diagram?.blocks.first
        XCTAssertEqual(loop?.kind, .loop)
        XCTAssertEqual(loop?.blocks?.map(\.kind), [.alt])
    }

    // MARK: - Edge Cases

    func test_emptyDiagram() {
        let (diagram, _) = parse("sequenceDiagram\n")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.participants.count, 0)
        XCTAssertEqual(diagram?.messages.count, 0)
        XCTAssertEqual(diagram?.blocks.count, 0)
    }

    func test_autoCreatedParticipants() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
            Bob->>Charlie: Forward
        """)
        XCTAssertEqual(diagram?.participants.count, 3)
        // Order should be: Alice (first appearance), Bob, Charlie
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
        XCTAssertEqual(diagram?.participants[2].name, "Charlie")
    }

    // MARK: - Error Recovery

    func test_errorRecoverySkipsBadLine() {
        let (diagram, _) = parse("""
        sequenceDiagram
            !!!invalid!!!
            Alice->>Bob: Hello
        """)
        XCTAssertNotNil(diagram)
        // Should still parse the valid message
        XCTAssertEqual(diagram?.messages.count, 1)
    }

    func test_missingKeyword() {
        let (diagram, diag) = parse("somethingElse\n  Alice->Bob: msg")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    func test_unclosedBlock() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            loop Forever
                Alice->>Bob: Ping
        """)
        // Should still produce a diagram with unclosed block diagnostic
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Rect Block

    func test_rectBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            rect rgb(200, 150, 255)
                Alice->>Bob: Hello
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .rect)
    }

    // MARK: - Alt Without Else

    func test_altWithoutElse() {
        let (diagram, _) = parse("""
        sequenceDiagram
            alt Condition
                Alice->>Bob: msg
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .alt)
        XCTAssertNil(block?.alternatives)
    }

    // MARK: - Multiple Alt/Else Branches

    func test_altWithMultipleElse() {
        let (diagram, _) = parse("""
        sequenceDiagram
            alt Case1
                Alice->>Bob: msg1
            else Case2
                Alice->>Bob: msg2
            else Case3
                Alice->>Bob: msg3
            end
        """)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.alternatives?.count, 2)
    }

    // MARK: - Sendable Conformance

    func test_parserIsSendable() {
        let p: any Sendable = SequenceParser()
        XCTAssertNotNil(p)
    }
}
