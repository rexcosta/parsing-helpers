import XCTest
import ParserCore
@testable import MermaidCore

final class MermaidLexerTests: XCTestCase {
    let lexer = MermaidLexer()

    // MARK: - Helper

    private func tokenize(_ input: String) -> [MermaidToken] {
        lexer.tokenize(input)
    }

    private func kinds(_ input: String) -> [MermaidTokenKind] {
        tokenize(input).map(\.kind)
    }

    // MARK: - Diagram Keyword Recognition

    func test_flowchartKeyword() {
        let tokens = tokenize("flowchart")
        XCTAssertEqual(tokens[0].kind, .kwFlowchart)
        XCTAssertEqual(tokens[0].lexeme, "flowchart")
    }

    func test_graphKeyword() {
        let tokens = tokenize("graph")
        XCTAssertEqual(tokens[0].kind, .kwGraph)
        XCTAssertEqual(tokens[0].lexeme, "graph")
    }

    func test_sequenceDiagramKeyword() {
        let tokens = tokenize("sequenceDiagram")
        XCTAssertEqual(tokens[0].kind, .kwSequenceDiagram)
    }

    func test_classDiagramKeyword() {
        let tokens = tokenize("classDiagram")
        XCTAssertEqual(tokens[0].kind, .kwClassDiagram)
    }

    func test_classDiagramV2Keyword() {
        let tokens = tokenize("classDiagram-v2")
        XCTAssertEqual(tokens[0].kind, .kwClassDiagramV2)
        XCTAssertEqual(tokens[0].lexeme, "classDiagram-v2")
    }

    func test_stateDiagramKeyword() {
        let tokens = tokenize("stateDiagram")
        XCTAssertEqual(tokens[0].kind, .kwStateDiagram)
    }

    func test_stateDiagramV2Keyword() {
        let tokens = tokenize("stateDiagram-v2")
        XCTAssertEqual(tokens[0].kind, .kwStateDiagramV2)
        XCTAssertEqual(tokens[0].lexeme, "stateDiagram-v2")
    }

    func test_erDiagramKeyword() {
        let tokens = tokenize("erDiagram")
        XCTAssertEqual(tokens[0].kind, .kwErDiagram)
    }

    func test_gitGraphKeyword() {
        let tokens = tokenize("gitGraph")
        XCTAssertEqual(tokens[0].kind, .kwGitGraph)
    }

    func test_timelineKeyword() {
        let tokens = tokenize("timeline")
        XCTAssertEqual(tokens[0].kind, .kwTimeline)
    }

    func test_ganttKeyword() {
        let tokens = tokenize("gantt")
        XCTAssertEqual(tokens[0].kind, .kwGantt)
    }

    // MARK: - Structural Tokens

    func test_semicolon() {
        let tokens = tokenize(";")
        XCTAssertEqual(tokens[0].kind, .semicolon)
    }

    func test_colon() {
        let tokens = tokenize(":")
        XCTAssertEqual(tokens[0].kind, .colon)
    }

    func test_comma() {
        let tokens = tokenize(",")
        XCTAssertEqual(tokens[0].kind, .comma)
    }

    func test_pipe() {
        let tokens = tokenize("flowchart\n|")
        // After newline, mode switches to flowchart
        let pipeToken = tokens.first(where: { $0.kind == .pipe })
        XCTAssertNotNil(pipeToken)
    }

    func test_ampersand() {
        let tokens = tokenize("&")
        XCTAssertEqual(tokens[0].kind, .ampersand)
    }

    func test_at() {
        let tokens = tokenize("@")
        XCTAssertEqual(tokens[0].kind, .at)
    }

    func test_hash() {
        let tokens = tokenize("flowchart\n#")
        let hashToken = tokens.first(where: { $0.kind == .hash })
        XCTAssertNotNil(hashToken)
    }

    func test_tilde() {
        let tokens = tokenize("flowchart\n~")
        let tildeToken = tokens.first(where: { $0.kind == .tilde })
        XCTAssertNotNil(tildeToken)
    }

    func test_plus() {
        let tokens = tokenize("+")
        XCTAssertEqual(tokens[0].kind, .plus)
    }

    func test_minus() {
        // Single minus that doesn't form an arrow
        let tokens = tokenize("flowchart\n- ")
        let minusToken = tokens.first(where: { $0.kind == .minus })
        XCTAssertNotNil(minusToken)
    }

    func test_asterisk() {
        let tokens = tokenize("*")
        XCTAssertEqual(tokens[0].kind, .asterisk)
    }

    func test_dollar() {
        let tokens = tokenize("$")
        XCTAssertEqual(tokens[0].kind, .dollar)
    }

    // MARK: - Brackets

    func test_brackets() {
        let tokens = tokenize("flowchart\n[]")
        let open = tokens.first(where: { $0.kind == .bracketOpen })
        let close = tokens.first(where: { $0.kind == .bracketClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_parens() {
        let tokens = tokenize("()")
        XCTAssertEqual(tokens[0].kind, .parenOpen)
        XCTAssertEqual(tokens[1].kind, .parenClose)
    }

    func test_braces() {
        let tokens = tokenize("flowchart\n{}")
        let open = tokens.first(where: { $0.kind == .braceOpen })
        let close = tokens.first(where: { $0.kind == .braceClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_doubleBrackets() {
        let tokens = tokenize("flowchart\n[[]]")
        let open = tokens.first(where: { $0.kind == .doubleBracketOpen })
        let close = tokens.first(where: { $0.kind == .doubleBracketClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_doubleParens() {
        let tokens = tokenize("(( ))")
        XCTAssertEqual(tokens[0].kind, .doubleParenOpen)
    }

    func test_tripleParens() {
        let tokens = tokenize("((( )))")
        XCTAssertEqual(tokens[0].kind, .tripleParenOpen)
    }

    func test_bracketParenOpen() {
        let tokens = tokenize("[(")
        XCTAssertEqual(tokens[0].kind, .bracketParenOpen)
    }

    func test_parenBracketOpen() {
        let tokens = tokenize("([")
        XCTAssertEqual(tokens[0].kind, .parenBracketOpen)
    }

    func test_doubleBraces() {
        let tokens = tokenize("flowchart\n{{ }}")
        let open = tokens.first(where: { $0.kind == .doubleBraceOpen })
        XCTAssertNotNil(open)
    }

    func test_slashBrackets() {
        let tokens = tokenize("flowchart\n[/ /]")
        let open = tokens.first(where: { $0.kind == .slashBracketOpen })
        let close = tokens.first(where: { $0.kind == .slashBracketClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_backslashBrackets() {
        let tokens = tokenize("flowchart\n[\\ \\]")
        let open = tokens.first(where: { $0.kind == .backslashBracketOpen })
        let close = tokens.first(where: { $0.kind == .backslashBracketClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_chevrons() {
        let tokens = tokenize("flowchart\n<< >>")
        let open = tokens.first(where: { $0.kind == .chevronOpen })
        let close = tokens.first(where: { $0.kind == .chevronClose })
        XCTAssertNotNil(open)
        XCTAssertNotNil(close)
    }

    func test_ellipseDelimiters() {
        let tokens = tokenize("flowchart\n(- -)")
        let open = tokens.first(where: { $0.kind == .ellipseOpen })
        XCTAssertNotNil(open)
    }

    // MARK: - Identifiers and Strings

    func test_identifier() {
        let tokens = tokenize("flowchart\nMyNode")
        let idToken = tokens.first(where: {
            if case .identifier = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(idToken)
        XCTAssertEqual(idToken?.lexeme, "MyNode")
    }

    func test_identifierWithHyphen() {
        let tokens = tokenize("flowchart\nmy-node")
        let idToken = tokens.first(where: {
            if case .identifier = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(idToken)
        XCTAssertEqual(idToken?.lexeme, "my-node")
    }

    func test_identifierWithUnderscore() {
        let tokens = tokenize("flowchart\nmy_node")
        let idToken = tokens.first(where: {
            if case .identifier = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(idToken)
        XCTAssertEqual(idToken?.lexeme, "my_node")
    }

    func test_quotedString() {
        let tokens = tokenize("\"hello world\"")
        XCTAssertEqual(tokens[0].kind, .stringLiteral("\"hello world\""))
        XCTAssertEqual(tokens[0].lexeme, "\"hello world\"")
    }

    func test_emptyQuotedString() {
        let tokens = tokenize("\"\"")
        XCTAssertEqual(tokens[0].kind, .stringLiteral("\"\""))
    }

    func test_stringWithEscapes() {
        let tokens = tokenize("\"hello \\\"world\\\"\"")
        XCTAssertEqual(tokens[0].lexeme, "\"hello \\\"world\\\"\"")
    }

    func test_markdownString() {
        let tokens = tokenize("\"`hello`\"")
        XCTAssertEqual(tokens[0].kind, .markdownStringLiteral("\"`hello`\""))
        XCTAssertEqual(tokens[0].lexeme, "\"`hello`\"")
    }

    // MARK: - Numbers

    func test_integerLiteral() {
        let tokens = tokenize("42")
        XCTAssertEqual(tokens[0].kind, .integerLiteral("42"))
        XCTAssertEqual(tokens[0].lexeme, "42")
    }

    func test_floatLiteral() {
        let tokens = tokenize("3.14")
        XCTAssertEqual(tokens[0].kind, .floatLiteral("3.14"))
        XCTAssertEqual(tokens[0].lexeme, "3.14")
    }

    // MARK: - Arrow Recognition (Flowchart)

    func test_flowchartArrowSolid() {
        let tokens = tokenize("flowchart\nA --> B")
        let arrowToken = tokens.first(where: {
            if case .arrow("-->") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
        XCTAssertEqual(arrowToken?.lexeme, "-->")
    }

    func test_flowchartArrowExtended() {
        let tokens = tokenize("flowchart\nA ---> B")
        let arrowToken = tokens.first(where: {
            if case .arrow = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
        XCTAssertEqual(arrowToken?.lexeme, "--->")
    }

    func test_flowchartArrowDotted() {
        let tokens = tokenize("flowchart\nA -.-> B")
        let arrowToken = tokens.first(where: {
            if case .arrow("-.->") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    func test_flowchartArrowThick() {
        let tokens = tokenize("flowchart\nA ==> B")
        let arrowToken = tokens.first(where: {
            if case .arrow("==>") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    func test_flowchartArrowInvisible() {
        let tokens = tokenize("flowchart\nA ~~~ B")
        let arrowToken = tokens.first(where: {
            if case .arrow("~~~") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    func test_flowchartBidiArrow() {
        let tokens = tokenize("flowchart\nA <--> B")
        let arrowToken = tokens.first(where: {
            if case .arrow("<-->") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    // MARK: - Arrow Recognition (Sequence)

    func test_sequenceArrowSolid() {
        let tokens = tokenize("sequenceDiagram\nA->B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowSolid })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowDotted() {
        let tokens = tokenize("sequenceDiagram\nA-->B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowDotted })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowSolidFilled() {
        let tokens = tokenize("sequenceDiagram\nA->>B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowSolidFilled })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowDottedFilled() {
        let tokens = tokenize("sequenceDiagram\nA-->>B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowDottedFilled })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowSolidCross() {
        let tokens = tokenize("sequenceDiagram\nA-xB")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowSolidCross })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowDottedCross() {
        let tokens = tokenize("sequenceDiagram\nA--xB")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowDottedCross })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowSolidAsync() {
        let tokens = tokenize("sequenceDiagram\nA-)B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowSolidAsync })
        XCTAssertNotNil(arrowToken)
    }

    func test_sequenceArrowDottedAsync() {
        let tokens = tokenize("sequenceDiagram\nA--)B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowDottedAsync })
        XCTAssertNotNil(arrowToken)
    }

    // MARK: - Arrow Recognition (Class Diagram)

    func test_classArrowInherit() {
        let tokens = tokenize("classDiagram\nA <|-- B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowInherit })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowComposition() {
        let tokens = tokenize("classDiagram\nA *-- B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowComposition })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowAssociation() {
        let tokens = tokenize("classDiagram\nA --> B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowAssociation })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowDependency() {
        let tokens = tokenize("classDiagram\nA ..> B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowDependency })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowRealization() {
        let tokens = tokenize("classDiagram\nA ..|> B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowRealization })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowLink() {
        let tokens = tokenize("classDiagram\nA -- B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowLink })
        XCTAssertNotNil(arrowToken)
    }

    func test_classArrowDashedLink() {
        let tokens = tokenize("classDiagram\nA .. B")
        let arrowToken = tokens.first(where: { $0.kind == .classArrowDashedLink })
        XCTAssertNotNil(arrowToken)
    }

    // MARK: - Arrow Recognition (State Diagram)

    func test_stateArrow() {
        let tokens = tokenize("stateDiagram-v2\nA --> B")
        let arrowToken = tokens.first(where: { $0.kind == .stateArrow })
        XCTAssertNotNil(arrowToken)
    }

    // MARK: - ER Cardinality Tokens

    func test_erCardExactlyOne() {
        let tokens = tokenize("erDiagram\nA ||--|| B : has")
        let exactlyOne = tokens.first(where: { $0.kind == .erCardExactlyOne })
        XCTAssertNotNil(exactlyOne)
    }

    func test_erIdentifying() {
        let tokens = tokenize("erDiagram\nA ||--|| B : has")
        let identifying = tokens.first(where: { $0.kind == .erIdentifying })
        XCTAssertNotNil(identifying)
    }

    func test_erCardZeroOrOneLeft() {
        let tokens = tokenize("erDiagram\n|o")
        let card = tokens.first(where: { $0.kind == .erCardZeroOrOneLeft })
        XCTAssertNotNil(card)
    }

    func test_erCardZeroOrOneRight() {
        let tokens = tokenize("erDiagram\no|")
        let card = tokens.first(where: { $0.kind == .erCardZeroOrOneRight })
        XCTAssertNotNil(card)
    }

    func test_erCardZeroOrMoreLeft() {
        let tokens = tokenize("erDiagram\n}o")
        let card = tokens.first(where: { $0.kind == .erCardZeroOrMoreLeft })
        XCTAssertNotNil(card)
    }

    func test_erCardOneOrMoreLeft() {
        let tokens = tokenize("erDiagram\n}|")
        let card = tokens.first(where: { $0.kind == .erCardOneOrMoreLeft })
        XCTAssertNotNil(card)
    }

    // MARK: - Comments

    func test_lineComment() {
        let tokens = tokenize("%% this is a comment")
        XCTAssertEqual(tokens[0].kind, .lineComment("%% this is a comment"))
        XCTAssertEqual(tokens[0].lexeme, "%% this is a comment")
    }

    func test_lineCommentDoesNotConsumeNewline() {
        let tokens = tokenize("%% comment\nfoo")
        XCTAssertEqual(tokens[0].kind, .lineComment("%% comment"))
        XCTAssertEqual(tokens[1].kind, .newline)
    }

    func test_inlineComment() {
        let tokens = tokenize("flowchart\nA %% comment")
        let commentToken = tokens.first(where: {
            if case .lineComment = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(commentToken)
    }

    // MARK: - Directives

    func test_directiveOpen() {
        let tokens = tokenize("%%{ init: { } }%%")
        XCTAssertEqual(tokens[0].kind, .directiveOpen)
        XCTAssertEqual(tokens[0].lexeme, "%%{")
    }

    func test_directiveClose() {
        let tokens = tokenize("%%{ }%%")
        // Should find directiveOpen, then whitespace, then directiveClose
        let closeToken = tokens.first(where: { $0.kind == .directiveClose })
        XCTAssertNotNil(closeToken)
    }

    // MARK: - Whitespace and Newlines

    func test_whitespace() {
        let tokens = tokenize("  \t  ")
        XCTAssertEqual(tokens[0].kind, .whitespace("  \t  "))
    }

    func test_newlineLF() {
        let tokens = tokenize("\n")
        XCTAssertEqual(tokens[0].kind, .newline)
    }

    func test_newlineCRLF() {
        let tokens = tokenize("\r\n")
        XCTAssertEqual(tokens[0].kind, .newline)
        // Only one newline token for \r\n
        XCTAssertEqual(tokens.filter { $0.kind == .newline }.count, 1)
    }

    func test_newlineCR() {
        let tokens = tokenize("\r")
        XCTAssertEqual(tokens[0].kind, .newline)
    }

    // MARK: - Position Tracking

    func test_positionTracking_firstToken() {
        let tokens = tokenize("flowchart")
        XCTAssertEqual(tokens[0].range.start.line, 0)
        XCTAssertEqual(tokens[0].range.start.column, 0)
        XCTAssertEqual(tokens[0].range.start.offset, 0)
    }

    func test_positionTracking_secondLine() {
        let tokens = tokenize("flowchart\nLR")
        // Find LR token on second line
        let lrToken = tokens.first(where: {
            if case .identifier("LR") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(lrToken)
        XCTAssertEqual(lrToken?.range.start.line, 1)
        XCTAssertEqual(lrToken?.range.start.column, 0)
    }

    func test_positionTracking_withWhitespace() {
        let tokens = tokenize("  flowchart")
        // Whitespace starts at 0:0, flowchart starts at 0:2
        XCTAssertEqual(tokens[0].range.start.column, 0) // whitespace
        XCTAssertEqual(tokens[1].range.start.column, 2) // flowchart
    }

    func test_positionTracking_offset() {
        let tokens = tokenize("AB\nCD")
        // AB at offset 0, newline at offset 2, CD at offset 3
        let cdToken = tokens.first(where: {
            if case .identifier("CD") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(cdToken)
        XCTAssertEqual(cdToken?.range.start.offset, 3)
    }

    // MARK: - EOF

    func test_eofAlwaysPresent() {
        let tokens = tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertTrue(tokens[0].isEOF)
    }

    func test_eofAtEnd() {
        let tokens = tokenize("flowchart")
        XCTAssertTrue(tokens.last!.isEOF)
    }

    // MARK: - Edge Cases

    func test_emptyInput() {
        let tokens = tokenize("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertEqual(tokens[0].kind, .eof)
    }

    func test_whitespaceOnly() {
        let tokens = tokenize("   \t  ")
        // Should have whitespace + EOF
        XCTAssertEqual(tokens.count, 2)
        XCTAssertEqual(tokens[0].kind, .whitespace("   \t  "))
        XCTAssertTrue(tokens[1].isEOF)
    }

    func test_unknownCharacter() {
        let tokens = tokenize("^")
        if case .unknown("^") = tokens[0].kind {
            // pass
        } else {
            XCTFail("Expected unknown('^'), got \(tokens[0].kind)")
        }
    }

    func test_lexerNeverCrashesOnBinaryInput() {
        let binaryData = String(bytes: [0x00, 0x01, 0xFF, 0xFE], encoding: .utf8) ?? "\u{0}\u{1}"
        let tokens = tokenize(binaryData)
        // Should not crash, and should end with EOF
        XCTAssertTrue(tokens.last!.isEOF)
    }

    func test_utf8BOMSkipped() {
        let tokens = tokenize("\u{FEFF}flowchart")
        XCTAssertEqual(tokens[0].kind, .kwFlowchart)
    }

    // MARK: - Mode Switching

    func test_modeSwitchAfterNewline() {
        // In flowchart mode after newline, --> is a flowchart arrow
        let tokens = tokenize("flowchart\nA --> B")
        let arrowToken = tokens.first(where: {
            if case .arrow = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    func test_modeSwitchSequence() {
        // In sequence mode, --> is seqArrowDotted
        let tokens = tokenize("sequenceDiagram\nA-->B")
        let arrowToken = tokens.first(where: { $0.kind == .seqArrowDotted })
        XCTAssertNotNil(arrowToken)
    }

    func test_modeSwitchAfterSemicolon() {
        // Semicolons also trigger mode switch
        let tokens = tokenize("flowchart;A --> B")
        let arrowToken = tokens.first(where: {
            if case .arrow = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(arrowToken)
    }

    // MARK: - Keyword Recognition In Context

    func test_flowchartSubgraphKeyword() {
        let tokens = tokenize("flowchart\nsubgraph")
        let kw = tokens.first(where: { $0.kind == .kwSubgraph })
        XCTAssertNotNil(kw)
    }

    func test_flowchartEndKeyword() {
        let tokens = tokenize("flowchart\nend")
        let kw = tokens.first(where: { $0.kind == .kwEnd })
        XCTAssertNotNil(kw)
    }

    func test_sequenceParticipantKeyword() {
        let tokens = tokenize("sequenceDiagram\nparticipant")
        let kw = tokens.first(where: { $0.kind == .kwParticipant })
        XCTAssertNotNil(kw)
    }

    func test_sequenceLoopKeyword() {
        let tokens = tokenize("sequenceDiagram\nloop")
        let kw = tokens.first(where: { $0.kind == .kwLoop })
        XCTAssertNotNil(kw)
    }

    func test_classDiagramClassKeyword() {
        let tokens = tokenize("classDiagram\nclass")
        let kw = tokens.first(where: { $0.kind == .kwClass })
        XCTAssertNotNil(kw)
    }

    func test_stateDiagramStateKeyword() {
        let tokens = tokenize("stateDiagram-v2\nstate")
        let kw = tokens.first(where: { $0.kind == .kwState })
        XCTAssertNotNil(kw)
    }

    func test_gitgraphCommitKeyword() {
        let tokens = tokenize("gitGraph\ncommit")
        let kw = tokens.first(where: { $0.kind == .kwCommit })
        XCTAssertNotNil(kw)
    }

    func test_gitgraphCherryPickKeyword() {
        let tokens = tokenize("gitGraph\ncherry-pick")
        let kw = tokens.first(where: { $0.kind == .kwCherryPick })
        XCTAssertNotNil(kw)
    }

    func test_timelineSectionKeyword() {
        let tokens = tokenize("timeline\nsection")
        let kw = tokens.first(where: { $0.kind == .kwSection })
        XCTAssertNotNil(kw)
    }

    func test_ganttDateFormatKeyword() {
        let tokens = tokenize("gantt\ndateFormat")
        let kw = tokens.first(where: { $0.kind == .kwDateFormat })
        XCTAssertNotNil(kw)
    }

    func test_ganttKeywordsCaseInsensitive() {
        // Gantt keywords should be case-insensitive
        let tokens = tokenize("gantt\nDateFormat")
        let kw = tokens.first(where: { $0.kind == .kwDateFormat })
        XCTAssertNotNil(kw)
    }

    func test_accTitleKeyword() {
        let tokens = tokenize("flowchart\naccTitle")
        let kw = tokens.first(where: { $0.kind == .kwAccTitle })
        XCTAssertNotNil(kw)
    }

    func test_directionKeyword() {
        let tokens = tokenize("flowchart\ndirection")
        let kw = tokens.first(where: { $0.kind == .kwDirection })
        XCTAssertNotNil(kw)
    }

    // MARK: - Identifier as direction modifier (LX-67a)

    func test_directionModifierAsIdentifier() {
        // Direction modifiers TB, TD, BT, RL, LR are identifiers, not keywords
        let tokens = tokenize("flowchart\nLR")
        let idToken = tokens.first(where: {
            if case .identifier("LR") = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(idToken)
    }

    // MARK: - Complex Flowchart

    func test_flowchartFullExample() {
        let input = """
        flowchart LR
            A[Start] --> B{Decision}
            B -->|Yes| C[End]
        """
        let tokens = tokenize(input)
        // Should not crash and should produce reasonable token sequence
        XCTAssertTrue(tokens.last!.isEOF)
        XCTAssertTrue(tokens.count > 10) // Reasonable number of tokens
    }

    // MARK: - Sequence Diagram Full Example

    func test_sequenceFullExample() {
        let input = """
        sequenceDiagram
            participant Alice
            participant Bob
            Alice->>Bob: Hello
            Bob-->>Alice: Hi
        """
        let tokens = tokenize(input)
        XCTAssertTrue(tokens.last!.isEOF)
        let participant = tokens.first(where: { $0.kind == .kwParticipant })
        XCTAssertNotNil(participant)
    }

    // MARK: - AST Types Compile and Conform

    func test_flowchartDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = FlowchartDiagram(direction: .LR, nodes: [], edges: [], subgraphs: [], range: range)
        let d2 = FlowchartDiagram(direction: .LR, nodes: [], edges: [], subgraphs: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_sequenceDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = SequenceDiagram(participants: [], messages: [], blocks: [], range: range)
        let d2 = SequenceDiagram(participants: [], messages: [], blocks: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_classDiagramASTEquatable() {
        let range = SourceRange.empty
        let d1 = ClassDiagramAST(classes: [], relationships: [], annotations: [], range: range)
        let d2 = ClassDiagramAST(classes: [], relationships: [], annotations: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_stateDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = StateDiagram(version: .v2, states: [], transitions: [], notes: [], range: range)
        let d2 = StateDiagram(version: .v2, states: [], transitions: [], notes: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_erDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = ERDiagram(entities: [], relationships: [], range: range)
        let d2 = ERDiagram(entities: [], relationships: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_gitgraphDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = GitgraphDiagram(commits: [], branches: [], currentBranch: "main", range: range)
        let d2 = GitgraphDiagram(commits: [], branches: [], currentBranch: "main", range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_timelineDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = TimelineDiagram(title: nil, sections: [], range: range)
        let d2 = TimelineDiagram(title: nil, sections: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_ganttDiagramEquatable() {
        let range = SourceRange.empty
        let d1 = GanttDiagram(title: nil, dateFormat: "", axisFormat: "", tickInterval: nil,
                               inclusiveEndDates: false, topAxis: false, excludes: [], includes: [],
                               todayMarker: nil, weekday: .monday, weekend: .saturday,
                               sections: [], clickActions: [], range: range)
        let d2 = GanttDiagram(title: nil, dateFormat: "", axisFormat: "", tickInterval: nil,
                               inclusiveEndDates: false, topAxis: false, excludes: [], includes: [],
                               todayMarker: nil, weekday: .monday, weekend: .saturday,
                               sections: [], clickActions: [], range: range)
        XCTAssertEqual(d1, d2)
    }

    func test_diagramEnumEquatable() {
        let range = SourceRange.empty
        let flow = FlowchartDiagram(direction: .TD, nodes: [], edges: [], subgraphs: [], range: range)
        let d1 = Diagram.flowchart(flow)
        let d2 = Diagram.flowchart(flow)
        XCTAssertEqual(d1, d2)
    }

    func test_mermaidParseResultEquatable() {
        let r1 = MermaidParseResult(diagram: nil, tokens: [], diagnostics: DiagnosticCollection())
        let r2 = MermaidParseResult(diagram: nil, tokens: [], diagnostics: DiagnosticCollection())
        XCTAssertEqual(r1, r2)
        XCTAssertTrue(r1.isValid) // No errors = valid
    }

    func test_mermaidParseResultIsValidWithError() {
        var diags = DiagnosticCollection()
        diags.append(Diagnostic.error("test", at: .empty, code: MermaidDiagnosticCode.unknownDiagramType.rawValue))
        let r = MermaidParseResult(diagram: nil, tokens: [], diagnostics: diags)
        XCTAssertFalse(r.isValid)
    }

    func test_mermaidDiagnosticCodeRawValues() {
        XCTAssertEqual(MermaidDiagnosticCode.unknownDiagramType.rawValue, "unknownDiagramType")
        XCTAssertEqual(MermaidDiagnosticCode.emptyInput.rawValue, "emptyInput")
        XCTAssertEqual(MermaidDiagnosticCode.fatalError.rawValue, "fatalError")
    }

    // MARK: - Codable round-trip for AST types

    func test_flowchartDiagramCodable() throws {
        let range = SourceRange.empty
        let node = FlowchartNode(id: "A", label: "Start", shape: .rectangle, range: range)
        let edge = FlowchartEdge(from: "A", to: "B", label: nil, style: .solid, range: range)
        let diagram = FlowchartDiagram(direction: .LR, nodes: [node], edges: [edge], subgraphs: [], range: range)

        let data = try JSONEncoder().encode(diagram)
        let decoded = try JSONDecoder().decode(FlowchartDiagram.self, from: data)
        XCTAssertEqual(diagram, decoded)
    }

    func test_diagramEnumCodable() throws {
        let range = SourceRange.empty
        let seq = SequenceDiagram(participants: [], messages: [], blocks: [], range: range)
        let diagram = Diagram.sequence(seq)

        let data = try JSONEncoder().encode(diagram)
        let decoded = try JSONDecoder().decode(Diagram.self, from: data)
        XCTAssertEqual(diagram, decoded)
    }

    func test_mermaidTokenCodable() throws {
        let token = MermaidToken(kind: .kwFlowchart, lexeme: "flowchart", range: .empty)
        let data = try JSONEncoder().encode(token)
        let decoded = try JSONDecoder().decode(MermaidToken.self, from: data)
        XCTAssertEqual(token, decoded)
    }

    func test_mermaidParseResultCodable() throws {
        let result = MermaidParseResult(diagram: nil, tokens: [], diagnostics: DiagnosticCollection())
        let data = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(MermaidParseResult.self, from: data)
        XCTAssertEqual(result, decoded)
    }

    // MARK: - Chevron close (>>)

    func test_chevronClose() {
        let tokens = tokenize("flowchart\n>>")
        let close = tokens.first(where: { $0.kind == .chevronClose })
        XCTAssertNotNil(close)
    }

    // MARK: - Color literal

    func test_colorLiteral() {
        let tokens = tokenize("flowchart\n#ff0099")
        let color = tokens.first(where: {
            if case .colorLiteral = $0.kind { return true }
            return false
        })
        XCTAssertNotNil(color)
        XCTAssertEqual(color?.lexeme, "#ff0099")
    }

    // MARK: - Lexer Mode enum

    func test_lexerModeRawValues() {
        XCTAssertEqual(MermaidLexerMode.neutral.rawValue, "neutral")
        XCTAssertEqual(MermaidLexerMode.flowchart.rawValue, "flowchart")
        XCTAssertEqual(MermaidLexerMode.sequence.rawValue, "sequence")
        XCTAssertEqual(MermaidLexerMode.classDiagram.rawValue, "classDiagram")
        XCTAssertEqual(MermaidLexerMode.stateDiagram.rawValue, "stateDiagram")
        XCTAssertEqual(MermaidLexerMode.erDiagram.rawValue, "erDiagram")
        XCTAssertEqual(MermaidLexerMode.gitgraph.rawValue, "gitgraph")
        XCTAssertEqual(MermaidLexerMode.timeline.rawValue, "timeline")
        XCTAssertEqual(MermaidLexerMode.gantt.rawValue, "gantt")
    }

    // MARK: - MermaidToken conformance

    func test_tokenProtocolConformance() {
        let token = MermaidToken(kind: .kwFlowchart, lexeme: "flowchart", range: .empty)
        XCTAssertEqual(token.literal, "flowchart")
        XCTAssertFalse(token.isEOF)

        let eofToken = MermaidToken(kind: .eof, lexeme: "", range: .empty)
        XCTAssertTrue(eofToken.isEOF)
    }
}
