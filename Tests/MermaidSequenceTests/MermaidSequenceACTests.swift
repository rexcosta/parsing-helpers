import XCTest
import MermaidCore
import MermaidSequence
import ParserCore
import ParserTestUtilities

/// AC-traced tests for the Mermaid Sequence Diagram parser.
///
/// Each test is tagged with the AC ID(s) it validates from
/// `AcceptanceCriteria/mermaid-sequence-acceptance-criteria.md`.
final class MermaidSequenceACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = SequenceParser()

    private func parse(_ source: String) -> (SequenceDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - 7.1 AST Types

    /// SP-01: Root node contains participants in order, messages, blocks, notes, metadata.
    func test_SP01_rootNodeContainsAllCollections() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            participant Alice
            participant Bob
            Alice->>Bob: Hello
            Note right of Alice: A note
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.notes.count, 1)
    }

    /// SP-02: All sequence AST types conform to Sendable, Equatable, Codable.
    func test_SP02_astTypesConformToProtocols() {
        // SequenceDiagram
        let diag1: any Sendable = SequenceDiagram(
            participants: [], messages: [], blocks: [], range: .empty
        )
        XCTAssertNotNil(diag1)

        // SequenceParticipant
        let p1 = SequenceParticipant(name: "A", alias: nil, participantType: .participant, range: .empty)
        let p2 = SequenceParticipant(name: "A", alias: nil, participantType: .participant, range: .empty)
        XCTAssertEqual(p1, p2) // Equatable

        // SequenceMessage
        let m1 = SequenceMessage(from: "A", to: "B", text: "hi", arrowType: .solid, range: .empty)
        let m2 = SequenceMessage(from: "A", to: "B", text: "hi", arrowType: .solid, range: .empty)
        XCTAssertEqual(m1, m2) // Equatable

        // SequenceNote
        let n1 = SequenceNote(position: .rightOf, participants: ["A"], text: "note", range: .empty)
        let n2 = SequenceNote(position: .rightOf, participants: ["A"], text: "note", range: .empty)
        XCTAssertEqual(n1, n2) // Equatable

        // ActivationSpan
        let a1 = ActivationSpan(participant: "A", range: .empty)
        let a2 = ActivationSpan(participant: "A", range: .empty)
        XCTAssertEqual(a1, a2) // Equatable

        // Codable round-trip for SequenceParticipant
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try! encoder.encode(p1)
        let decoded = try! decoder.decode(SequenceParticipant.self, from: data)
        XCTAssertEqual(p1, decoded)
    }

    /// SP-03: Every AST node carries a range.
    func test_SP03_sourceRangePresent() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            Alice->>Bob: Hello
            Note right of Alice: Note text
        """)
        XCTAssertNotNil(diagram)
        XCTAssertNotEqual(diagram?.range, .empty)
        XCTAssertNotEqual(diagram?.participants.first?.range, .empty)
        XCTAssertNotEqual(diagram?.messages.first?.range, .empty)
        XCTAssertNotEqual(diagram?.notes.first?.range, .empty)
    }

    // MARK: - 7.2 Participant Parsing

    /// SP-04: Implicit participant declaration on first message appearance, in order.
    func test_SP04_implicitParticipantDeclaration() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
            Bob->>Charlie: Forward
        """)
        XCTAssertEqual(diagram?.participants.count, 3)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
        XCTAssertEqual(diagram?.participants[2].name, "Charlie")
    }

    /// SP-05: `participant Alice` declares type .participant.
    func test_SP05_explicitParticipantDeclaration() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
        """)
        XCTAssertEqual(diagram?.participants.count, 1)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[0].participantType, .participant)
    }

    /// SP-06: `actor Bob` declares type .actor.
    func test_SP06_actorDeclaration() {
        let (diagram, _) = parse("""
        sequenceDiagram
            actor Bob
        """)
        XCTAssertEqual(diagram?.participants.count, 1)
        XCTAssertEqual(diagram?.participants[0].name, "Bob")
        XCTAssertEqual(diagram?.participants[0].participantType, .actor)
    }

    /// SP-08: `participant A as Alice` declares with alias.
    func test_SP08_participantWithAlias() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant A as Alice
        """)
        XCTAssertEqual(diagram?.participants.count, 1)
        XCTAssertEqual(diagram?.participants[0].name, "A")
        XCTAssertEqual(diagram?.participants[0].alias, "Alice")
    }

    /// SP-11: Explicit declarations maintain declared position when mixed with implicit.
    func test_SP11_explicitDeclarationOrder() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            Alice->>Bob: Hello
        """)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
    }

    // MARK: - 7.3 Message Parsing

    /// SP-20: Message form: <from> <arrow> <to> : <text>.
    func test_SP20_messageForm() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello Bob!
        """)
        let msg = diagram?.messages.first
        XCTAssertEqual(msg?.from, "Alice")
        XCTAssertEqual(msg?.to, "Bob")
        XCTAssertEqual(msg?.text, "Hello Bob!")
    }

    /// SP-21: from/to are participant IDs; undeclared ones are implicitly declared.
    func test_SP21_implicitParticipantsFromMessage() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
    }

    /// SP-22: Arrow token determines arrow type.
    func test_SP22_arrowTypeDetermination() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: solid filled
        """)
        XCTAssertEqual(diagram?.messages.first?.arrowType, .solidArrow)
    }

    /// SP-23: Message text follows the first colon; all remaining text to EOL.
    func test_SP23_messageTextAfterColon() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello World
        """)
        XCTAssertEqual(diagram?.messages.first?.text, "Hello World")
    }

    /// SP-26: All 10 standard arrow types are correctly mapped.
    func test_SP26_allStandardArrowTypes() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant A
            participant B
            A->B: solid open
            A-->B: dotted open
            A->>B: solid filled
            A-->>B: dotted filled
            A-xB: solid cross
            A--xB: dotted cross
            A-)B: solid async
            A--)B: dotted async
        """)
        XCTAssertEqual(diagram?.messages.count, 8)
        XCTAssertEqual(diagram?.messages[0].arrowType, .solid)
        XCTAssertEqual(diagram?.messages[1].arrowType, .dotted)
        XCTAssertEqual(diagram?.messages[2].arrowType, .solidArrow)
        XCTAssertEqual(diagram?.messages[3].arrowType, .dottedArrow)
        XCTAssertEqual(diagram?.messages[4].arrowType, .solidCross)
        XCTAssertEqual(diagram?.messages[5].arrowType, .dottedCross)
        XCTAssertEqual(diagram?.messages[6].arrowType, .solidOpen)
        XCTAssertEqual(diagram?.messages[7].arrowType, .dottedOpen)
    }

    /// SP-29: Empty message text is valid.
    func test_SP29_emptyMessageText() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob:
        """)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages.first?.text, "")
    }

    /// SP-30: Only the first colon is the delimiter; remaining colons are content.
    func test_SP30_messageTextWithColons() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Time is 12:30
        """)
        XCTAssertEqual(diagram?.messages.first?.text, "Time is 12:30")
    }

    /// SP-32: Self-message is valid.
    func test_SP32_selfMessage() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Alice: Self note
        """)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages.first?.from, "Alice")
        XCTAssertEqual(diagram?.messages.first?.to, "Alice")
    }

    /// SP-33: Activation shorthand +/- on messages.
    func test_SP33_activationShorthand() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>+Bob: Hello
            Alice->>-Bob: Bye
        """)
        XCTAssertEqual(diagram?.messages.count, 2)
        XCTAssertEqual(diagram?.messages[0].activateTarget, true)
        XCTAssertEqual(diagram?.messages[0].deactivateSource, false)
        XCTAssertEqual(diagram?.messages[1].activateTarget, false)
        XCTAssertEqual(diagram?.messages[1].deactivateSource, true)
    }

    /// SP-34: Undeclared participant in message is implicitly declared.
    func test_SP34_undeclaredParticipantImplicit() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertEqual(diagram?.participants.count, 2)
        // Both Alice and Bob are implicitly declared
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
    }

    // MARK: - 7.4 Activation Parsing

    /// SP-35: `activate Alice` creates an activation span.
    func test_SP35_activateStatement() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            activate Alice
            Alice->>Bob: Hello
            deactivate Alice
        """)
        XCTAssertNotNil(diagram)
        XCTAssertGreaterThanOrEqual(diagram?.activationSpans.count ?? 0, 1)
        XCTAssertEqual(diagram?.activationSpans.first?.participant, "Alice")
    }

    /// SP-36: `deactivate Alice` creates an activation end marker.
    func test_SP36_deactivateStatement() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            activate Alice
            deactivate Alice
        """)
        XCTAssertNotNil(diagram)
        // Both activate and deactivate produce activation spans
        XCTAssertEqual(diagram?.activationSpans.count, 2)
    }

    /// SP-37: Shorthand `+` on target is equivalent to activate.
    func test_SP37_activateShorthand() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>+Bob: Request
        """)
        XCTAssertEqual(diagram?.messages.first?.activateTarget, true)
    }

    /// SP-38: Shorthand `-` deactivates the source, not the target.
    func test_SP38_deactivateShorthandSourceNotTarget() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>-Bob: Bye
        """)
        let msg = diagram?.messages.first
        XCTAssertEqual(msg?.deactivateSource, true)
        XCTAssertEqual(msg?.activateTarget, false)
    }

    // MARK: - 7.5 Control Flow Block Parsing

    /// SP-42: Loop block.
    func test_SP42_loopBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            loop Every minute
                Alice->>Bob: Ping
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .loop)
        XCTAssertEqual(diagram?.blocks.first?.label, "Every minute")
        XCTAssertEqual(diagram?.blocks.first?.messages.count, 1)
    }

    /// SP-43: Alt/else block with two sections.
    func test_SP43_altElseBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            alt Success
                Alice->>Bob: OK
            else Failure
                Alice->>Bob: Error
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .alt)
        XCTAssertEqual(block?.label, "Success")
        XCTAssertEqual(block?.messages.count, 1)
        XCTAssertEqual(block?.alternatives?.count, 1)
        XCTAssertEqual(block?.alternatives?.first?.label, "Failure")
    }

    /// SP-44: Opt block.
    func test_SP44_optBlock() {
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

    /// SP-45: Par/and block.
    func test_SP45_parAndBlock() {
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

    /// SP-46: Critical/option block.
    func test_SP46_criticalOptionBlock() {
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

    /// SP-47: Break block.
    func test_SP47_breakBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            break When error
                Alice->>Bob: Error
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .break)
        XCTAssertEqual(diagram?.blocks.first?.label, "When error")
    }

    /// SP-48: Nested control flow blocks.
    func test_SP48_nestedBlocks() {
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
        XCTAssertEqual(diagram?.blocks.count, 1)
        let loop = diagram?.blocks.first
        XCTAssertEqual(loop?.kind, .loop)
        XCTAssertEqual(loop?.blocks?.map(\.kind), [.alt])
        XCTAssertNil(loop?.alternatives)
    }

    /// SP-49: A nested block belongs to the branch it stands in, also in the first one.
    func test_SP49_blocksInEveryBranch() {
        for (open, next) in [("alt", "else"), ("par", "and"), ("critical", "option")] {
            let (diagram, diag) = parse("""
            sequenceDiagram
                \(open) One
                    loop Inner
                        Alice->>Bob: first
                    end
                \(next) Two
                    opt Other
                        Bob->>Alice: second
                    end
                end
            """)
            XCTAssertTrue(diag.isEmpty, open)
            let block = diagram?.blocks.first
            XCTAssertEqual(block?.blocks?.map(\.label), ["Inner"], open)
            XCTAssertEqual(block?.blocks?.first?.messages.map(\.text), ["first"], open)
            XCTAssertEqual(block?.alternatives?.map(\.label), ["Two"], open)
            XCTAssertEqual(block?.alternatives?.first?.blocks?.map(\.label), ["Other"], open)
            XCTAssertNil(block?.alternatives?.first?.alternatives, open)
        }
    }

    /// SP-49: The same holds for blocks with a single branch.
    func test_SP49_blocksInEveryKind() {
        for kind in ["loop", "opt", "break", "rect"] {
            let (diagram, diag) = parse("sequenceDiagram\n  \(kind) One\n    loop Inner\n      Alice->>Bob: hi\n    end\n  end")
            XCTAssertTrue(diag.isEmpty, kind)
            XCTAssertEqual(diagram?.blocks.first?.blocks?.map(\.label), ["Inner"], kind)
        }
    }

    /// SP-11, SP-16: A declaration also counts after the first use; a second one is left out with a warning.
    func test_SP11_16_declaredAfterUse() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            A->>B: hi
            actor B
            participant A as Alice
            participant C
            participant C as Carol
        """)
        XCTAssertEqual(diagram?.participants.map(\.name), ["A", "B", "C"])
        XCTAssertEqual(diagram?.participants.map(\.alias), ["Alice", nil, nil])
        XCTAssertEqual(diagram?.participants.map(\.participantType), [.participant, .actor, .participant])
        XCTAssertEqual(diag.map(\.code), [MermaidDiagnosticCode.duplicateParticipant.rawValue])
        XCTAssertEqual(diag.all.first?.range.start.line, 5)
    }

    /// SP-74: The `;` of an entity code ends nothing.
    func test_SP74_entityCodes() {
        let (diagram, diag) = parse("sequenceDiagram\n  A->>B: I #9829; you #lt;3; B->>A: ok\n  Note over A: x #amp; y\n  loop n #gt; 1\n  end")
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.messages.map(\.text), ["I #9829; you #lt;3", "ok"])
        XCTAssertEqual(diagram?.notes.map(\.text), ["x #amp; y"])
        XCTAssertEqual(diagram?.blocks.map(\.label), ["n #gt; 1"])
    }

    /// EH-11: A statement the parser does not know is left out, with a warning that quotes it.
    func test_EH11_unrecognizedStatements() {
        for line in [
            "box Aqua Group", "create participant Carol", "link Alice: Home @ https://example.com", "Alice<<->>Bob: both",
            "participant \"Alice Smith\"", "Note above Bob: x", "Note 5: x", "activate 5", "else x", "what is this",
        ] {
            let (diagram, diag) = parse("sequenceDiagram\n  Alice->>Bob: one\n  \(line)\n  Alice->>Bob: two")
            XCTAssertEqual(diagram?.messages.map(\.text), ["one", "two"], line)
            XCTAssertEqual(diag.map(\.severity), [.warning], line)
            XCTAssertEqual(diag.all.first?.message.contains("'\(line)'"), true, line)
            XCTAssertEqual(diag.all.first?.range.start.line, 2, line)
            XCTAssertEqual(diag.all.first?.range.end.column, 2 + line.count, line)
        }
    }

    /// EH-11: What follows a statement that the parser does know is reported as well.
    func test_EH11_unrecognizedRest() {
        for (line, rest) in [("autonumber 10 5", "10 5"), ("participant A B C", "B C"), ("activate A now", "now")] {
            let (_, diag) = parse("sequenceDiagram\n  \(line)")
            XCTAssertEqual(diag.map(\.severity), [.warning], line)
            XCTAssertEqual(diag.all.first?.message.contains("'\(rest)'"), true, line)
        }
        XCTAssertEqual(parse("sequenceDiagram now\n  A->>B: hi").1.map(\.severity), [.warning])
    }

    /// GP-42 to GP-44: The lines of an `accDescr { … }` are text, not messages.
    func test_GP42_GP44_titleAndDescription() {
        let (diagram, diag) = parse("sequenceDiagram\n  accTitle: Greeting: hi\n  accDescr {\n    A->>B: no message\n    loop\n  }\n  A->>B: hi")
        XCTAssertEqual(diagram?.accessibilityTitle, "Greeting: hi")
        XCTAssertEqual(diagram?.accessibilityDescription, "A->>B: no message\nloop")
        XCTAssertEqual(diagram?.messages.map(\.text), ["hi"])
        XCTAssertEqual(diagram?.blocks.count, 0)
        XCTAssertTrue(diag.isEmpty)
    }

    /// EH-11: Comments and directives are no content, and tokens may come without an `.eof`.
    func test_EH11_nothingToReport() {
        XCTAssertTrue(parse("sequenceDiagram %% c\n  %%{init: {}}%%\n  Alice->>Bob: one %% c").1.isEmpty)
        let tokens = MermaidLexer().tokenize("sequenceDiagram\n  Alice->>Bob: one\n  box Aqua")
        let (diagram, diag) = SequenceParser().parse(tokens: tokens.dropLast(), source: "")
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diag.count, 1)
        for source in ["%%{", "sequenceDiagram\n  Note over A,", "sequenceDiagram\n  alt a\n  else", "sequenceDiagram\n  par a\n  and", "sequenceDiagram\n  critical a\n  option"] {
            XCTAssertTrue(SequenceParser().parse(tokens: MermaidLexer().tokenize(source).dropLast(), source: source).1.count <= 1, source)
        }
    }

    /// SP-50: Alt without else is valid, single section.
    func test_SP50_altWithoutElse() {
        let (diagram, _) = parse("""
        sequenceDiagram
            alt Condition
                Alice->>Bob: msg
            end
        """)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .alt)
        XCTAssertNil(block?.alternatives)
    }

    /// SP-51: Par without and is valid.
    func test_SP51_parWithoutAnd() {
        let (diagram, _) = parse("""
        sequenceDiagram
            par Single
                Alice->>Bob: msg
            end
        """)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .par)
        XCTAssertNil(block?.alternatives)
    }

    /// SP-52: Critical without option is valid.
    func test_SP52_criticalWithoutOption() {
        let (diagram, _) = parse("""
        sequenceDiagram
            critical Main
                Alice->>Bob: msg
            end
        """)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .critical)
        XCTAssertNil(block?.alternatives)
    }

    /// SP-53: Empty block body is valid.
    func test_SP53_emptyBlockBody() {
        let (diagram, _) = parse("""
        sequenceDiagram
            loop Check
            end
        """)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .loop)
        XCTAssertEqual(block?.messages.count, 0)
    }

    /// SP-55: Unclosed block emits diagnostic and produces best-effort AST.
    func test_SP55_unclosedBlock() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            loop Check
                Alice->>Bob: Hi
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.messages.count, 1)
    }

    /// SP-56: Each `end` closes the innermost open block.
    func test_SP56_endMatchesInnermostBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            loop Outer
                opt Inner
                    Alice->>Bob: msg
                end
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let outer = diagram?.blocks.first
        XCTAssertEqual(outer?.kind, .loop)
        XCTAssertEqual(outer?.blocks?.map(\.label), ["Inner"])
    }

    /// SP-57: Deeply nested blocks (10+ levels).
    func test_SP57_deeplyNestedBlocks() {
        var source = "sequenceDiagram\n"
        for i in 0..<12 {
            source += String(repeating: "    ", count: i + 1) + "loop Level\(i)\n"
        }
        source += String(repeating: "    ", count: 13) + "Alice->>Bob: deep\n"
        for i in (0..<12).reversed() {
            source += String(repeating: "    ", count: i + 1) + "end\n"
        }
        let (diagram, diag) = parse(source)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // Should have the outermost loop block
        XCTAssertEqual(diagram?.blocks.count, 1)
    }

    /// SP-57: the blocks that do not fit on the stack are skipped with one error, and parsing goes on after them.
    func test_SP57_blocksNestedTooDeeply() {
        for open in ["loop x", "alt x", "opt x", "par x", "critical x", "break x", "rect red"] {
            let source = "sequenceDiagram\n"
                + String(repeating: open + "\n", count: 1_000) + "A->>B: m\n" + String(repeating: "end\n", count: 1_000)
                + "B->>Z: bye\n"
            let (codes, names) = onSmallStack { () -> ([String?], [String]) in
                let (diagram, diagnostics) = SequenceParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
                return (diagnostics.errors.map(\.code), diagram?.participants.map(\.name) ?? [])
            }
            XCTAssertEqual(codes, [MermaidDiagnosticCode.depthLimitExceeded.rawValue], open)
            XCTAssertTrue(names.contains("Z"), "\(open) \(names)")
        }
    }

    // MARK: - 7.6 Note Parsing

    /// SP-58: Note right of Alice.
    func test_SP58_noteRightOf() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            Note right of Alice: Right note
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .rightOf)
        XCTAssertEqual(note?.participants, ["Alice"])
        XCTAssertEqual(note?.text, "Right note")
    }

    /// SP-59: Note left of Bob.
    func test_SP59_noteLeftOf() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Bob
            Note left of Bob: Left note
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .leftOf)
        XCTAssertEqual(note?.participants, ["Bob"])
        XCTAssertEqual(note?.text, "Left note")
    }

    /// SP-60: Note over single participant.
    func test_SP60_noteOverSingle() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            Note over Alice: Over one
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .over)
        XCTAssertEqual(note?.participants, ["Alice"])
        XCTAssertEqual(note?.text, "Over one")
    }

    /// SP-61: Note over two participants.
    func test_SP61_noteOverTwo() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            participant Bob
            Note over Alice,Bob: Over both
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .over)
        XCTAssertEqual(note?.participants, ["Alice", "Bob"])
        XCTAssertEqual(note?.text, "Over both")
    }

    /// SP-63: Note over 3+ actors.
    func test_SP63_noteOverThreeActors() {
        let (diagram, _) = parse("""
        sequenceDiagram
            participant Alice
            participant Bob
            participant Charlie
            Note over Alice,Bob,Charlie: Over three
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        let note = diagram?.notes.first
        XCTAssertEqual(note?.position, .over)
        XCTAssertEqual(note?.participants, ["Alice", "Bob", "Charlie"])
    }

    /// SP-64: Note referencing undeclared participant implicitly declares it.
    func test_SP64_noteImplicitParticipant() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Note right of NewPerson: Hello
        """)
        XCTAssertEqual(diagram?.notes.count, 1)
        // NewPerson should be implicitly declared
        XCTAssertTrue(diagram?.participants.contains(where: { $0.name == "NewPerson" }) ?? false)
    }

    // MARK: - 7.7 Autonumber, Rect

    /// SP-66: `autonumber` sets autonumber flag.
    func test_SP66_autonumber() {
        let (diagram, _) = parse("""
        sequenceDiagram
            autonumber
            Alice->>Bob: First
            Bob->>Alice: Second
        """)
        XCTAssertEqual(diagram?.autonumber, true)
        XCTAssertEqual(diagram?.messages.count, 2)
    }

    /// SP-66 negative: Without autonumber, flag is false.
    func test_SP66_noAutonumber() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertEqual(diagram?.autonumber, false)
    }

    /// SP-69: Rect block parsing.
    func test_SP69_rectBlock() {
        let (diagram, _) = parse("""
        sequenceDiagram
            rect rgb(200, 150, 255)
                Alice->>Bob: Inside rect
            end
        """)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .rect)
        XCTAssertEqual(diagram?.blocks.first?.messages.count, 1)
    }

    // MARK: - 7.8 Sequence Numbers

    /// SP-75: Autonumber does not carry number on message; derived from order.
    func test_SP75_autonumberDerivedFromOrder() {
        let (diagram, _) = parse("""
        sequenceDiagram
            autonumber
            Alice->>Bob: First
            Bob->>Alice: Second
            Alice->>Bob: Third
        """)
        XCTAssertEqual(diagram?.autonumber, true)
        XCTAssertEqual(diagram?.messages.count, 3)
        // No sequence number property on messages — derived from index
        XCTAssertEqual(diagram?.messages[0].text, "First")
        XCTAssertEqual(diagram?.messages[1].text, "Second")
        XCTAssertEqual(diagram?.messages[2].text, "Third")
    }

    /// SP-76: Autonumber is a global diagram property, not per-message.
    func test_SP76_autonumberIsGlobal() {
        let (diagram, _) = parse("""
        sequenceDiagram
            autonumber
            Alice->>Bob: msg
        """)
        XCTAssertEqual(diagram?.autonumber, true)
        // The message itself does not carry a number
    }

    /// SP-77: Title statement.
    func test_SP77_titleStatement() {
        let (diagram, _) = parse("""
        sequenceDiagram
            title My Diagram
            Alice->>Bob: Hello
        """)
        XCTAssertEqual(diagram?.title, "My Diagram")
    }

    /// SP-77 negative: No title.
    func test_SP77_noTitle() {
        let (diagram, _) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertNil(diagram?.title)
    }

    // MARK: - Test Cases from AC Document

    /// TC-SD-01: Minimal Sequence Diagram.
    func test_TCSD01_minimalSequenceDiagram() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].name, "Alice")
        XCTAssertEqual(diagram?.participants[1].name, "Bob")
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages[0].arrowType, .solidArrow)
        XCTAssertEqual(diagram?.messages[0].text, "Hello")
    }

    /// TC-SD-02: All standard arrow types.
    func test_TCSD02_allStandardArrowTypes() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            participant A
            participant B
            A->B: solid open
            A-->B: dotted open
            A->>B: solid filled
            A-->>B: dotted filled
            A-xB: solid cross
            A--xB: dotted cross
            A-)B: solid async
            A--)B: dotted async
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.messages.count, 8)
        XCTAssertEqual(diagram?.messages[0].arrowType, .solid)
        XCTAssertEqual(diagram?.messages[1].arrowType, .dotted)
        XCTAssertEqual(diagram?.messages[2].arrowType, .solidArrow)
        XCTAssertEqual(diagram?.messages[3].arrowType, .dottedArrow)
        XCTAssertEqual(diagram?.messages[4].arrowType, .solidCross)
        XCTAssertEqual(diagram?.messages[5].arrowType, .dottedCross)
        XCTAssertEqual(diagram?.messages[6].arrowType, .solidOpen)
        XCTAssertEqual(diagram?.messages[7].arrowType, .dottedOpen)
    }

    /// TC-SD-03: Participants with aliases.
    func test_TCSD03_participantsWithAliases() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            participant A as Alice
            actor B as Bob
            A->>B: Hello
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.participants[0].name, "A")
        XCTAssertEqual(diagram?.participants[0].alias, "Alice")
        XCTAssertEqual(diagram?.participants[0].participantType, .participant)
        XCTAssertEqual(diagram?.participants[1].name, "B")
        XCTAssertEqual(diagram?.participants[1].alias, "Bob")
        XCTAssertEqual(diagram?.participants[1].participantType, .actor)
    }

    /// TC-SD-05: Activation shorthand.
    func test_TCSD05_activationShorthand() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            Alice->>+Bob: Request
            Bob-->>-Alice: Response
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.messages.count, 2)
        XCTAssertEqual(diagram?.messages[0].activateTarget, true)
        XCTAssertEqual(diagram?.messages[0].deactivateSource, false)
        XCTAssertEqual(diagram?.messages[1].deactivateSource, true)
        XCTAssertEqual(diagram?.messages[1].activateTarget, false)
    }

    /// TC-SD-06: Explicit activations.
    func test_TCSD06_explicitActivations() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            activate Alice
            Alice->>Bob: First
            activate Alice
            Alice->>Bob: Second
            deactivate Alice
            deactivate Alice
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.messages.count, 2)
        // Should have activation spans for Alice
        XCTAssertGreaterThanOrEqual(diagram?.activationSpans.count ?? 0, 2)
    }

    /// TC-SD-07: Nested control flow blocks.
    func test_TCSD07_nestedControlFlowBlocks() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            Alice->>Bob: Hello
            alt Option A
                Bob->>Alice: A reply
                opt Maybe
                    Alice->>Bob: Follow up
                end
            else Option B
                Bob->>Alice: B reply
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.blocks.count, 1)
        let alt = diagram?.blocks.first
        XCTAssertEqual(alt?.kind, .alt)
        XCTAssertEqual(alt?.label, "Option A")
        XCTAssertNotNil(alt?.alternatives)
        XCTAssertEqual(alt?.alternatives?.count, 1)
        XCTAssertEqual(alt?.alternatives?.first?.label, "Option B")
        XCTAssertEqual(alt?.blocks?.map(\.label), ["Maybe"])
        XCTAssertEqual(alt?.blocks?.first?.messages.map(\.text), ["Follow up"])
    }

    /// TC-SD-08: Notes in all positions.
    func test_TCSD08_notesInAllPositions() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            participant Alice
            participant Bob
            Note right of Alice: Right note
            Note left of Bob: Left note
            Note over Alice: Over one
            Note over Alice,Bob: Over both
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.notes.count, 4)
        XCTAssertEqual(diagram?.notes[0].position, .rightOf)
        XCTAssertEqual(diagram?.notes[0].participants, ["Alice"])
        XCTAssertEqual(diagram?.notes[0].text, "Right note")
        XCTAssertEqual(diagram?.notes[1].position, .leftOf)
        XCTAssertEqual(diagram?.notes[1].participants, ["Bob"])
        XCTAssertEqual(diagram?.notes[1].text, "Left note")
        XCTAssertEqual(diagram?.notes[2].position, .over)
        XCTAssertEqual(diagram?.notes[2].participants, ["Alice"])
        XCTAssertEqual(diagram?.notes[2].text, "Over one")
        XCTAssertEqual(diagram?.notes[3].position, .over)
        XCTAssertEqual(diagram?.notes[3].participants, ["Alice", "Bob"])
        XCTAssertEqual(diagram?.notes[3].text, "Over both")
    }

    /// TC-SD-09: Autonumber.
    func test_TCSD09_autonumber() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            autonumber
            Alice->>Bob: First
            Bob->>Alice: Second
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.autonumber, true)
        XCTAssertEqual(diagram?.messages.count, 2)
    }

    /// TC-SD-12: Self-message.
    func test_TCSD12_selfMessage() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            Alice->>Alice: Talk to myself
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.messages.count, 1)
        XCTAssertEqual(diagram?.messages.first?.from, "Alice")
        XCTAssertEqual(diagram?.messages.first?.to, "Alice")
    }

    /// TC-SD-14: Unclosed loop error recovery.
    func test_TCSD14_unclosedLoopErrorRecovery() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            loop Checking
                Alice->>Bob: Check
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors)
        XCTAssertEqual(diagram?.blocks.count, 1)
        XCTAssertEqual(diagram?.blocks.first?.kind, .loop)
        XCTAssertEqual(diagram?.blocks.first?.messages.count, 1)
    }

    /// TC-SD-16: Message text containing colons.
    func test_TCSD16_messageTextWithColons() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            Alice->>Bob: Time is 12:30:00
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.messages.first?.text, "Time is 12:30:00")
    }

    // MARK: - Additional AC coverage

    /// SP-01 + SP-77: Full diagram with title, notes, autonumber, activations.
    func test_fullDiagramWithAllFeatures() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            title Order Flow
            autonumber
            participant Client
            actor Server
            Client->>+Server: Request
            Note right of Server: Processing
            Server-->>-Client: Response
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "Order Flow")
        XCTAssertEqual(diagram?.autonumber, true)
        XCTAssertEqual(diagram?.participants.count, 2)
        XCTAssertEqual(diagram?.participants[0].participantType, .participant)
        XCTAssertEqual(diagram?.participants[1].participantType, .actor)
        XCTAssertEqual(diagram?.messages.count, 2)
        XCTAssertEqual(diagram?.messages[0].activateTarget, true)
        XCTAssertEqual(diagram?.messages[1].deactivateSource, true)
        XCTAssertEqual(diagram?.notes.count, 1)
        XCTAssertEqual(diagram?.notes[0].position, .rightOf)
        XCTAssertEqual(diagram?.notes[0].participants, ["Server"])
    }

    /// Multiple alt/else branches.
    func test_altWithMultipleElseBranches() {
        let (diagram, diag) = parse("""
        sequenceDiagram
            alt Case1
                Alice->>Bob: msg1
            else Case2
                Alice->>Bob: msg2
            else Case3
                Alice->>Bob: msg3
            end
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let block = diagram?.blocks.first
        XCTAssertEqual(block?.kind, .alt)
        XCTAssertEqual(block?.alternatives?.count, 2)
    }

    /// Empty diagram produces valid AST.
    func test_emptyDiagram() {
        let (diagram, _) = parse("sequenceDiagram\n")
        XCTAssertNotNil(diagram)
        XCTAssertEqual(diagram?.participants.count, 0)
        XCTAssertEqual(diagram?.messages.count, 0)
        XCTAssertEqual(diagram?.blocks.count, 0)
        XCTAssertEqual(diagram?.notes.count, 0)
        XCTAssertEqual(diagram?.activationSpans.count, 0)
        XCTAssertNil(diagram?.title)
        XCTAssertEqual(diagram?.autonumber, false)
    }
}
