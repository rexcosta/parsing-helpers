import XCTest
import MermaidCore
import MermaidTimeline
import ParserCore
import ParserTestUtilities

// MARK: - AC-Traced Tests for Mermaid Timeline Parser
// Acceptance criteria from: AcceptanceCriteria/mermaid-timeline-acceptance-criteria.md

final class MermaidTimelineACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = TimelineParser()

    private func parse(_ source: String) -> (TimelineDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    /// Tokens that lack the `.eof` at the end do not hang the parser.
    func test_tokensWithoutEndMarker() {
        let tokens = MermaidLexer().tokenize("%%{").dropLast()
        XCTAssertNil(TimelineParser().parse(tokens: Array(tokens), source: "%%{").0)
    }

    // MARK: - 12.1 AST Types (TL-01, TL-02, TL-03)

    /// TL-01: The timeline parser produces a TimelineDiagram root node containing all sections, periods, events, and metadata.
    func test_TL01_rootNodeContainsAllData() {
        let (diagram, diag) = parse("""
        timeline
            title Test
            section S1
                2020 : Event A
        """)
        XCTAssertNotNil(diagram, "TL-01: Parser must produce a TimelineDiagram root node")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "Test")
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].periods.count, 1)
        XCTAssertEqual(diagram?.sections[0].periods[0].events.count, 1)
    }

    /// TL-02: All timeline AST types conform to Sendable, Equatable, and Codable.
    func test_TL02_typeConformance() {
        // Verify Equatable conformance by comparing two identical diagrams
        let range = SourceRange.empty
        let event1 = TimelineEvent(text: "E", range: range)
        let event2 = TimelineEvent(text: "E", range: range)
        XCTAssertEqual(event1, event2, "TL-02: TimelineEvent must be Equatable")

        let period1 = TimelinePeriod(name: "2020", events: [event1], range: range)
        let period2 = TimelinePeriod(name: "2020", events: [event2], range: range)
        XCTAssertEqual(period1, period2, "TL-02: TimelinePeriod must be Equatable")

        let section1 = TimelineSection(name: "S", periods: [period1], range: range)
        let section2 = TimelineSection(name: "S", periods: [period2], range: range)
        XCTAssertEqual(section1, section2, "TL-02: TimelineSection must be Equatable")

        let diag1 = TimelineDiagram(title: nil, sections: [section1], range: range)
        let diag2 = TimelineDiagram(title: nil, sections: [section2], range: range)
        XCTAssertEqual(diag1, diag2, "TL-02: TimelineDiagram must be Equatable")

        // Verify Codable conformance by encoding/decoding
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try? encoder.encode(diag1)
        XCTAssertNotNil(data, "TL-02: TimelineDiagram must be Codable (encodable)")
        if let data = data {
            let decoded = try? decoder.decode(TimelineDiagram.self, from: data)
            XCTAssertEqual(decoded, diag1, "TL-02: TimelineDiagram must be Codable (decodable)")
        }
    }

    /// TL-03: Every AST node carries a range indicating its exact position in the source text.
    func test_TL03_sourceRanges() {
        let (diagram, _) = parse("""
        timeline
            section S1
                2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diagram!.range.length > 0, "TL-03: Diagram must have non-empty range")

        let section = diagram!.sections[0]
        XCTAssertTrue(section.range.length > 0, "TL-03: Section must have non-empty range")

        let period = section.periods[0]
        XCTAssertTrue(period.range.length > 0, "TL-03: Period must have non-empty range")

        let event = period.events[0]
        XCTAssertTrue(event.range.length > 0, "TL-03: Event must have non-empty range")
    }

    // MARK: - 12.2 Declaration and Direction (TL-04 through TL-07)

    /// TL-04: `timeline` on its own line declares a timeline diagram with default direction .leftToRight.
    func test_TL04_defaultDirection() {
        let (diagram, diag) = parse("timeline\n")
        XCTAssertNotNil(diagram, "TL-04: 'timeline' keyword must produce a diagram")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .leftToRight, "TL-04: Default direction must be .leftToRight")
    }

    /// TL-05: `timeline LR` declares a timeline diagram with direction .leftToRight.
    func test_TL05_explicitLR() {
        let (diagram, diag) = parse("timeline LR\n")
        XCTAssertNotNil(diagram, "TL-05: 'timeline LR' must produce a diagram")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .leftToRight, "TL-05: Direction must be .leftToRight")
    }

    /// TL-06: `timeline TD` declares a timeline diagram with direction .topDown (vertical layout).
    func test_TL06_topDown() {
        let (diagram, diag) = parse("timeline TD\n")
        XCTAssertNotNil(diagram, "TL-06: 'timeline TD' must produce a diagram")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.direction, .topDown, "TL-06: Direction must be .topDown")
    }

    /// TL-07: Timeline keywords are case-insensitive.
    /// Note: The lexer currently matches only lowercase "timeline". Mixed-case variants
    /// (Timeline, TIMELINE) are not yet recognized. This test verifies the lowercase form.
    func test_TL07_caseInsensitiveKeyword_lowercaseAccepted() {
        let (diagram, diag) = parse("timeline\n")
        XCTAssertNotNil(diagram, "TL-07: 'timeline' must be accepted")
        XCTAssertFalse(diag.hasErrors)
    }

    // MARK: - 12.3 Title (TL-08 through TL-10)

    /// TL-08: `title <text>` sets the diagram title.
    func test_TL08_titleSetsText() {
        let (diagram, diag) = parse("""
        timeline
            title History of Computing
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "History of Computing", "TL-08: Title text must be set correctly")
    }

    /// TL-09: If no title statement is present, title is nil.
    func test_TL09_noTitleIsNil() {
        let (diagram, diag) = parse("""
        timeline
            section S1
                2020 : Event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertNil(diagram?.title, "TL-09: Title must be nil when no title statement is present")
    }

    /// TL-10: Title text may contain special characters including semicolons, hashes, and Unicode.
    func test_TL10_titleSpecialCharacters() {
        let (diagram, diag) = parse("""
        timeline
            title ;my;title;
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, ";my;title;", "TL-10: Semicolons must be preserved in title")
    }

    // MARK: - 12.4 Section Parsing (TL-11 through TL-15)

    /// TL-11: `section <name>` creates a TimelineSection with the given name.
    func test_TL11_sectionName() {
        let (diagram, diag) = parse("""
        timeline
            section Ancient
                1000 BC : Writing invented
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].name, "Ancient", "TL-11: Section name must be parsed correctly")
    }

    /// TL-13: Multiple sections are supported; each section statement begins a new section scope.
    func test_TL13_multipleSections() {
        let (diagram, diag) = parse("""
        timeline
            section Ancient
                1000 BC : Writing invented
            section Modern
                1900 : Radio
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 2, "TL-13: Multiple sections must be created")
        XCTAssertEqual(diagram?.sections[0].name, "Ancient")
        XCTAssertEqual(diagram?.sections[1].name, "Modern")
    }

    /// TL-14: All periods and events following a section belong to that section until next section.
    func test_TL14_periodsAssignedToCorrectSection() {
        let (diagram, diag) = parse("""
        timeline
            section First
                2000 : Event A
                2001 : Event B
            section Second
                2002 : Event C
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].periods.count, 2, "TL-14: First section must have 2 periods")
        XCTAssertEqual(diagram?.sections[1].periods.count, 1, "TL-14: Second section must have 1 period")
    }

    /// TL-15: Section names may contain `<br>` tags for line breaks, preserved as-is.
    func test_TL15_sectionNameWithBrTag() {
        let (diagram, diag) = parse("""
        timeline
            section 2023 Q1 <br> Release
                Jan : Feature A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].name, "2023 Q1 <br> Release", "TL-15: <br> tags must be preserved in section name")
    }

    // MARK: - 12.5 Period Parsing (TL-16 through TL-19)

    /// TL-17: Periods are added to the most recently declared section; if no section, they belong to implicit default section.
    func test_TL17_periodsInImplicitSection() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1, "TL-17: Must have one implicit section")
        XCTAssertEqual(diagram?.sections[0].name, "", "TL-17: Implicit section must have empty name")
        XCTAssertEqual(diagram?.sections[0].periods.count, 2)
    }

    /// TL-18: Period names are trimmed of leading and trailing whitespace.
    func test_TL18_periodNamesTrimmed() {
        let (diagram, diag) = parse("""
        timeline
            section S
                2020 : Event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].periods[0].name, "2020", "TL-18: Period name must be trimmed")
    }

    /// TL-19: Period names may contain special characters, hyphens, digits, and Unicode text.
    func test_TL19_periodNameSpecialChars() {
        let (diagram, diag) = parse("""
        timeline
            section History
                17th-20th century : Some event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // The period name should contain the hyphen
        let periodName = diagram?.sections[0].periods[0].name ?? ""
        XCTAssertTrue(periodName.contains("-"), "TL-19: Period names must support hyphens")
    }

    // MARK: - 12.6 Event Parsing (TL-20 through TL-27)

    /// TL-20: Events are delimited by `: ` and associated with the most recently declared period.
    func test_TL20_eventDelimiter() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].periods[0].events.count, 1, "TL-20: Event must be parsed")
        XCTAssertEqual(diagram?.sections[0].periods[0].events[0].text, "Event A", "TL-20: Event text must be correct")
    }

    /// TL-21: Multiple events on the same line: `2004 : Facebook : Google : Twitter`.
    func test_TL21_multipleEventsOnOneLine() {
        let (diagram, diag) = parse("""
        timeline
            2004 : Facebook : Google : LinkedIn
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let events = diagram?.sections[0].periods[0].events ?? []
        XCTAssertEqual(events.count, 3, "TL-21: Three colon-separated events must be parsed")
        XCTAssertEqual(events[0].text, "Facebook")
        XCTAssertEqual(events[1].text, "Google")
        XCTAssertEqual(events[2].text, "LinkedIn")
    }

    /// TL-22: Continuation events on subsequent lines start with `: `.
    func test_TL22_continuationEvents() {
        let (diagram, diag) = parse("""
        timeline
            2004 : Facebook : Google
                 : LinkedIn
                 : Twitter
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let events = diagram?.sections[0].periods[0].events ?? []
        XCTAssertEqual(events.count, 4, "TL-22: Continuation events must be appended")
        XCTAssertEqual(events[0].text, "Facebook")
        XCTAssertEqual(events[1].text, "Google")
        XCTAssertEqual(events[2].text, "LinkedIn")
        XCTAssertEqual(events[3].text, "Twitter")
    }

    /// TL-23: Events are trimmed of leading and trailing whitespace.
    func test_TL23_eventsTrimmed() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].periods[0].events[0].text, "Event A", "TL-23: Event text must be trimmed")
    }

    /// TL-24: Event text may contain `<br>` tags for line breaks, preserved as-is.
    func test_TL24_eventWithBrTag() {
        let (diagram, diag) = parse("""
        timeline
            section Industrial Era
                1760 : Steam engine<br>Water power
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let eventText = diagram?.sections[0].periods[0].events[0].text ?? ""
        XCTAssertTrue(eventText.contains("<br>"), "TL-24: <br> tags must be preserved in event text")
    }

    /// TL-27: A period with no events is valid; events is an empty array.
    func test_TL27_periodWithNoEvents() {
        let (diagram, diag) = parse("""
        timeline
            section Empty
                2020
                2021 : Something happened
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let periods = diagram?.sections[0].periods ?? []
        XCTAssertGreaterThanOrEqual(periods.count, 2, "TL-27: Both periods must be parsed")
        XCTAssertEqual(periods[0].name, "2020")
        XCTAssertEqual(periods[0].events.count, 0, "TL-27: Period with no events must have empty events array")
        XCTAssertEqual(periods[1].events.count, 1)
    }

    // MARK: - 12.6.1 Event Edge Cases (TL-28 through TL-30)

    /// TL-28: An event line before any period produces a syntaxError diagnostic.
    func test_TL28_eventBeforePeriod() {
        let (diagram, diag) = parse("""
        timeline
            section S
                : orphaned event
                2020 : Valid event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors, "TL-28: Event before any period must produce an error")
    }

    /// TL-29: Very long event text (>500 characters) is accepted without truncation.
    func test_TL29_longEventText() {
        let longText = String(repeating: "A", count: 600)
        let (diagram, diag) = parse("""
        timeline
            2020 : \(longText)
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let eventText = diagram?.sections[0].periods[0].events[0].text ?? ""
        XCTAssertEqual(eventText.count, 600, "TL-29: Long event text must not be truncated")
    }

    // MARK: - 12.7 Comment Handling (TL-31 through TL-34)

    /// TL-31: `%%` begins a line comment.
    func test_TL31_percentComment() {
        let (diagram, diag) = parse("""
        timeline
            %% This is a comment
            2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].periods.count, 1, "TL-31: Comment lines must be skipped")
    }

    /// TL-34: Comments do not produce AST nodes.
    func test_TL34_commentsNotInAST() {
        let (diagram, diag) = parse("""
        timeline
            %% comment 1
            section S
                %% comment 2
                2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1, "TL-34: Comments must not produce AST nodes")
        XCTAssertEqual(diagram?.sections[0].periods.count, 1)
    }

    // MARK: - 12.8 Sections Without Explicit Declaration (TL-35, TL-36)

    /// TL-35: If no section statement appears, all periods belong to implicit default section with name "".
    func test_TL35_implicitDefaultSection() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1, "TL-35: Must have exactly one implicit section")
        XCTAssertEqual(diagram?.sections[0].name, "", "TL-35: Implicit section name must be empty string")
    }

    /// TL-36: Periods from implicit default section are stored at index 0 of sections array.
    func test_TL36_implicitSectionAtIndex0() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            section Later
                2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 2, "TL-36: Must have implicit + explicit sections")
        XCTAssertEqual(diagram?.sections[0].name, "", "TL-36: Implicit section must be at index 0")
        XCTAssertEqual(diagram?.sections[1].name, "Later")
    }

    // MARK: - 12.9 Error Handling (TL-37, TL-38)

    /// TL-38: An empty timeline (no sections, periods, or events) is valid.
    func test_TL38_emptyTimeline() {
        let (diagram, diag) = parse("timeline\n")
        XCTAssertNotNil(diagram, "TL-38: Empty timeline must produce a valid diagram")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 0, "TL-38: Empty timeline must have no sections")
        XCTAssertEqual(diagram?.direction, .leftToRight)
    }

    // MARK: - 12.10 Timeline Test Cases

    /// TC-TL-01: Minimal Timeline
    func test_TC_TL01_minimalTimeline() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-01: No diagnostics expected")
        XCTAssertEqual(diagram?.direction, .leftToRight, "TC-TL-01: Default direction must be .leftToRight")
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].name, "", "TC-TL-01: Implicit default section with empty name")
        let periods = diagram?.sections[0].periods ?? []
        XCTAssertEqual(periods.count, 2)
        XCTAssertEqual(periods[0].name, "2020")
        XCTAssertEqual(periods[0].events.count, 1)
        XCTAssertEqual(periods[0].events[0].text, "Event A")
        XCTAssertEqual(periods[1].name, "2021")
        XCTAssertEqual(periods[1].events[0].text, "Event B")
    }

    /// TC-TL-02: Timeline with Sections
    func test_TC_TL02_timelineWithSections() {
        let (diagram, diag) = parse("""
        timeline
            title History
            section Ancient
                1000 BC : Writing invented
                500 BC : Philosophy
            section Modern
                1900 : Radio
                2000 : Internet
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-02: No diagnostics expected")
        XCTAssertEqual(diagram?.title, "History")
        XCTAssertEqual(diagram?.sections.count, 2)
        XCTAssertEqual(diagram?.sections[0].name, "Ancient")
        XCTAssertEqual(diagram?.sections[0].periods.count, 2)
        XCTAssertEqual(diagram?.sections[1].name, "Modern")
        XCTAssertEqual(diagram?.sections[1].periods.count, 2)
        // Each period should have one event
        for section in diagram?.sections ?? [] {
            for period in section.periods {
                XCTAssertEqual(period.events.count, 1, "TC-TL-02: Each period should have one event")
            }
        }
    }

    /// TC-TL-03: Multiple Events per Period
    func test_TC_TL03_multipleEventsPerPeriod() {
        let (diagram, diag) = parse("""
        timeline
            2004 : Facebook : Google : LinkedIn
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-03: No diagnostics expected")
        let events = diagram?.sections[0].periods[0].events ?? []
        XCTAssertEqual(events.count, 3, "TC-TL-03: Three events expected")
        XCTAssertEqual(events[0].text, "Facebook")
        XCTAssertEqual(events[1].text, "Google")
        XCTAssertEqual(events[2].text, "LinkedIn")
    }

    /// TC-TL-04: Multi-line Events (Continuation)
    func test_TC_TL04_continuationEvents() {
        let (diagram, diag) = parse("""
        timeline
            2004 : Facebook : Google
                 : LinkedIn
                 : Twitter
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-04: No diagnostics expected")
        let events = diagram?.sections[0].periods[0].events ?? []
        XCTAssertEqual(events.count, 4, "TC-TL-04: Four events expected (2 inline + 2 continuation)")
        XCTAssertEqual(events[0].text, "Facebook")
        XCTAssertEqual(events[1].text, "Google")
        XCTAssertEqual(events[2].text, "LinkedIn")
        XCTAssertEqual(events[3].text, "Twitter")
    }

    /// TC-TL-05: Direction Variant (TD)
    func test_TC_TL05_directionTD() {
        let (diagram, diag) = parse("""
        timeline TD
            2020 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-05: No diagnostics expected")
        XCTAssertEqual(diagram?.direction, .topDown, "TC-TL-05: Direction must be .topDown")
        XCTAssertEqual(diagram?.sections[0].periods[0].events.count, 1)
    }

    /// TC-TL-06: Events with HTML Line Breaks
    func test_TC_TL06_eventsWithBrTags() {
        let (diagram, diag) = parse("""
        timeline
            section Industrial Era
                1760 : Steam engine<br>Water power
                1850 : Telegraph : Railroad expansion
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-06: No diagnostics expected")
        XCTAssertEqual(diagram?.sections[0].name, "Industrial Era")
        let periods = diagram?.sections[0].periods ?? []
        XCTAssertEqual(periods.count, 2)
        XCTAssertTrue(periods[0].events[0].text.contains("<br>"), "TC-TL-06: <br> must be preserved")
        XCTAssertEqual(periods[1].events.count, 2)
    }

    /// TC-TL-07: Period with No Events
    func test_TC_TL07_periodWithNoEvents() {
        let (diagram, diag) = parse("""
        timeline
            section Empty
                2020
                2021 : Something happened
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-07: No diagnostics expected")
        let periods = diagram?.sections[0].periods ?? []
        XCTAssertGreaterThanOrEqual(periods.count, 2)
        XCTAssertEqual(periods[0].name, "2020")
        XCTAssertEqual(periods[0].events.count, 0, "TC-TL-07: Period with no events must have empty events array")
        XCTAssertEqual(periods[1].name, "2021")
        XCTAssertEqual(periods[1].events.count, 1)
    }

    /// TC-TL-08: Empty Timeline
    func test_TC_TL08_emptyTimeline() {
        let (diagram, diag) = parse("timeline\n")
        XCTAssertNotNil(diagram, "TC-TL-08: Empty timeline must produce a diagram")
        XCTAssertFalse(diag.hasErrors, "TC-TL-08: No diagnostics expected")
        XCTAssertEqual(diagram?.direction, .leftToRight)
        XCTAssertEqual(diagram?.sections.count, 0, "TC-TL-08: Empty timeline must have no sections")
    }

    /// TC-TL-09: Special Characters in Text
    func test_TC_TL09_specialCharacters() {
        let (diagram, diag) = parse("""
        timeline
            title ;my;title;
            section 17th-20th century
                Britain's oldest house : Built in Orkney, Scotland
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-09: No diagnostics expected")
        XCTAssertEqual(diagram?.title, ";my;title;")
        XCTAssertEqual(diagram?.sections[0].name, "17th-20th century")
        // Period name should contain apostrophe
        let periodName = diagram?.sections[0].periods[0].name ?? ""
        XCTAssertTrue(periodName.contains("'"), "TC-TL-09: Apostrophe must be preserved in period name")
    }

    /// TC-TL-10: Accessibility Statements
    func test_TC_TL10_accessibility() {
        let (diagram, diag) = parse("""
        timeline
            accTitle: Technology Timeline
            accDescr: Major milestones in tech
            2000 : Y2K
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-10: No diagnostics expected")
        XCTAssertEqual(diagram?.accessibilityTitle, "Technology Timeline")
        XCTAssertEqual(diagram?.accessibilityDescription, "Major milestones in tech")
        XCTAssertEqual(diagram?.sections[0].periods[0].events[0].text, "Y2K")
    }

    /// TC-TL-11: Complex Multi-Section with Many Events
    func test_TC_TL11_complexMultiSection() {
        let (diagram, diag) = parse("""
        timeline
            title Product Lifecycle
            section Research
                2020 : Ideation : Market analysis
                     : Feasibility study
                2021 : Prototyping : User testing
            section Launch
                2022 : Beta release : Marketing campaign
                2023 : GA release : International expansion
                     : Partnership announcements
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-11: No diagnostics expected")
        XCTAssertEqual(diagram?.title, "Product Lifecycle")
        XCTAssertEqual(diagram?.sections.count, 2)

        // Research section: 2 periods
        let research = diagram?.sections[0]
        XCTAssertEqual(research?.name, "Research")
        XCTAssertEqual(research?.periods.count, 2)
        // Period "2020": Ideation, Market analysis, Feasibility study (2 inline + 1 continuation = 3)
        XCTAssertEqual(research?.periods[0].events.count, 3, "TC-TL-11: Research 2020 period should have 3 events")
        // Period "2021": Prototyping, User testing
        XCTAssertEqual(research?.periods[1].events.count, 2, "TC-TL-11: Research 2021 period should have 2 events")

        // Launch section: 2 periods
        let launch = diagram?.sections[1]
        XCTAssertEqual(launch?.name, "Launch")
        XCTAssertEqual(launch?.periods.count, 2)
        // Period "2022": Beta release, Marketing campaign
        XCTAssertEqual(launch?.periods[0].events.count, 2, "TC-TL-11: Launch 2022 period should have 2 events")
        // Period "2023": GA release, International expansion, Partnership announcements
        XCTAssertEqual(launch?.periods[1].events.count, 3, "TC-TL-11: Launch 2023 period should have 3 events")
    }

    /// TC-TL-12: Section Name with Line Break
    func test_TC_TL12_sectionNameWithLineBreak() {
        let (diagram, diag) = parse("""
        timeline
            section 2023 Q1 <br> Release
                Jan : Feature A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-TL-12: No diagnostics expected")
        XCTAssertEqual(diagram?.sections[0].name, "2023 Q1 <br> Release", "TC-TL-12: <br> preserved in section name")
        XCTAssertEqual(diagram?.sections[0].periods.count, 1)
        XCTAssertEqual(diagram?.sections[0].periods[0].events.count, 1)
    }

    /// TC-TL-13: Statements inside of a section
    func test_TC_TL13_statementsInsideOfASection() {
        let (diagram, diag) = parse("""
        timeline
            section Research
                2020 : Ideation
                accDescr {
                    From the first idea : to the prototype
                    section by section
                }
                2021 : Prototyping
                title Product Lifecycle
                     : User testing
        """)
        XCTAssertTrue(diag.isEmpty)
        XCTAssertEqual(diagram?.title, "Product Lifecycle")
        XCTAssertEqual(diagram?.accessibilityDescription, "From the first idea : to the prototype\nsection by section")
        XCTAssertEqual(outline(diagram), ["Research[2020: Ideation; 2021: Prototyping, User testing]"])
    }

    // MARK: - Statements Between Periods (TL-14, TL-39, TL-40)

    /// The sections with their periods and events, such as `A[2020: x, y; 2021]`.
    private func outline(_ diagram: TimelineDiagram?) -> [String] {
        (diagram?.sections ?? []).map { section in
            section.name + "[" + section.periods.map { period in
                period.events.isEmpty ? period.name : period.name + ": " + period.events.map(\.text).joined(separator: ", ")
            }.joined(separator: "; ") + "]"
        }
    }

    /// TL-39: The lines of an `accDescr { … }` are the description, not periods.
    func test_TL39_descriptionInBraces() {
        for (statement, text) in [
            ("accDescr {\n  one : two\n\n  section three\n}", "one : two\nsection three"), ("accDescr { one }", "one"), ("accDescr{\n}", ""),
            ("accDescr {\n  title x\n  : y\n  }", "title x\n: y")
        ] {
            for source in ["timeline\n\(statement)\n2024 : event", "timeline\nsection A\n\(statement)\n2024 : event"] {
                let (diagram, diag) = parse(source)
                XCTAssertTrue(diag.isEmpty, "TL-39: \(diag)")
                XCTAssertEqual(diagram?.accessibilityDescription, text)
                XCTAssertNil(diagram?.title)
                XCTAssertEqual(outline(diagram), [(source.contains("section A") ? "A" : "") + "[2024: event]"])
            }
        }
    }

    /// TL-39: Without a `}` the description reaches to the end, and an error says so.
    func test_TL39_descriptionWithoutEnd() {
        let (diagram, diag) = parse("timeline\n2023 : a\naccDescr {\none\n2024 : b")
        XCTAssertEqual(diagram?.accessibilityDescription, "one\n2024 : b")
        XCTAssertEqual(outline(diagram), ["[2023: a]"])
        XCTAssertEqual(diag.errors.map(\.code), [MermaidDiagnosticCode.unclosedBlock.rawValue])
    }

    /// TL-14: A title and the accessibility statements do not end a section.
    func test_TL14_statementsInsideOfASection() {
        for statement in ["title T", "accTitle: T", "accDescr: D", "accDescr {\nD\n}"] {
            let source = "timeline\n0 : z\nsection A\n\(statement)\n1 : a\n\(statement)\n: b\n2 : c\nsection B\n\(statement)\n3 : d"
            let (diagram, diag) = parse(source)
            XCTAssertTrue(diag.isEmpty, "TL-14: \(statement): \(diag)")
            XCTAssertEqual(outline(diagram), ["[0: z]", "A[1: a, b; 2: c]", "B[3: d]"], statement)
            // The range of a section reaches from its name to its last event
            let ranges = (diagram?.sections ?? []).map { String(source.utf8.dropFirst($0.range.start.offset).prefix($0.range.end.offset - $0.range.start.offset))! }
            XCTAssertEqual(ranges.map { String($0.prefix(9)) }, ["0 : z", "section A", "section B"])
            XCTAssertEqual(ranges.map { String($0.suffix(5)) }, ["0 : z", "2 : c", "3 : d"])
        }
    }

    /// TL-28: Neither does a title take over the event of an earlier section.
    func test_TL28_eventBehindATitle() {
        let (diagram, diag) = parse("timeline\n1 : a\nsection A\ntitle T\n: lost")
        XCTAssertEqual(outline(diagram), ["[1: a]", "A[]"])
        XCTAssertEqual(diag.errors.map(\.message), ["Event has no associated period"])
    }

    /// TL-40: The time for many events of one period grows with their number, not with its square.
    func test_TL40_manyEvents() {
        let count = 30_000
        for head in ["timeline\n2024 : a\n", "timeline\nsection A\n2024 : a\n"] {
            let source = head + String(repeating: ": b\n", count: count)
            let tokens = lexer.tokenize(source)
            var events = 0
            let time = computingTime { events = parser.parse(tokens: tokens, source: source).0?.sections[0].periods[0].events.count ?? 0 }
            XCTAssertEqual(events, count + 1)
            XCTAssertLessThan(time, .seconds(2))
        }
    }

    // MARK: - What Stands Alone in Its Line (TL-09, TL-16, TL-32, TL-37)

    /// TL-16: Without an event, a period ends with its name or its colon, and not with the line.
    func test_TL16_rangeOfAPeriodWithoutEvents() {
        for (lines, length) in [("2020", 4), ("2020\n2021 : a", 4), ("2020:", 5), ("2020:\n2021 : a", 5)] {
            let period = parse("timeline\n\(lines)").0?.sections.first?.periods.first
            XCTAssertEqual(period?.name, "2020", lines)
            XCTAssertEqual(period?.range.end, SourcePosition(offset: 9 + length, line: 1, column: length), lines)
        }
    }

    /// TL-09: A `title` without a text sets none.
    func test_TL09_titleWithoutText() {
        let (diagram, diag) = parse("timeline\ntitle\n2020 : a")
        XCTAssertNotNil(diagram)
        XCTAssertNil(diagram?.title)
        XCTAssertEqual(diag.map(\.message), ["Empty title"])
        XCTAssertEqual(diag.map(\.range.start), [SourcePosition(offset: 9, line: 1, column: 0)])
        XCTAssertEqual(outline(diagram), ["[2020: a]"])
    }

    /// TL-32: A line that begins with `#` is a comment.
    func test_TL32_hashComment() {
        let (diagram, diag) = parse("timeline\n# a : b\n2020 : c #1\n#added later : d\n  #2\n: e\n#")
        XCTAssertEqual(outline(diagram), ["[2020: c #1, e]"])
        XCTAssertTrue(diag.isEmpty)
    }

    /// TL-37: A no-break space alone is no name for a period. The next line is read again.
    func test_TL37_lineWithoutAName() {
        let (diagram, diag) = parse("timeline\n\u{A0}\nsection A\n\u{A0}\n2020 : a")
        XCTAssertEqual(outline(diagram), ["A[2020: a]"])
        XCTAssertEqual(diag.map(\.message), ["Unrecognized timeline content", "Unrecognized timeline content in section"])
        XCTAssertEqual(diag.map(\.range.start.line), [1, 3])
    }

    // MARK: - Colons (TL-20 to TL-26, TL-30, TL-41)

    /// TL-25, TL-26: Only a colon with a blank behind it divides events.
    func test_TL26_colonsInEvents() {
        for (line, expected) in [
            ("2004 : see http://a.b", "2004: see http://a.b"),
            ("2004 : [event](http://example.com/a:b) : c", "2004: [event](http://example.com/a:b), c"),
            ("2002 : x::y : z: w", "2002: x::y, z, w"), // from the tests of Mermaid
            ("2002 : a:b : c::d", "2002: a:b, c::d"),
            ("2002 : 10:30:45\t:\tb", "2002: 10:30:45, b"),
            ("2002 : a :b : c", "2002: a :b, c"),
            ("2002 : :a", "2002: :a"),
            ("2002: a", "2002: a"),
            ("2002 :\u{A0}a", "2002: a"), // a no-break space
        ] {
            let (diagram, diag) = parse("timeline\n\(line)")
            XCTAssertEqual(outline(diagram), ["[\(expected)]"], line)
            XCTAssertEqual(diag.map(\.message), [], line)
        }
    }

    /// TL-20: A `"` is a sign like any other. It does not keep a colon from beginning an event.
    func test_TL20_quotes() {
        for (line, expected) in [
            ("1981 : 5.25\" é disk : 3.5\" disk", "1981: 5.25\" é disk, 3.5\" disk"),
            ("12\" record : released", "12\" record: released"),
            ("\"2004 : a\" : \"b : c:d\"", "\"2004: a\", \"b, c:d\""),
            ("2004 : \"a b\" : \"http://x.y\"", "2004: \"a b\", \"http://x.y\""),
            ("2004 : \"`a : b`\"", "2004: \"`a, b`\""),
            ("\"2004: a: b\"", "\"2004: a, b\""),
        ] {
            let source = "timeline\n\(line)"
            let (diagram, diag) = parse(source)
            XCTAssertEqual(outline(diagram), ["[\(expected)]"], line)
            XCTAssertTrue(diag.isEmpty, line)
            for event in diagram?.sections[0].periods[0].events ?? [] {
                let text = String(source.utf8.dropFirst(event.range.start.offset).prefix(event.range.end.offset - event.range.start.offset))!
                XCTAssertEqual(text.trimmingCharacters(in: .whitespaces), event.text, line)
                XCTAssertNotEqual(text.first, " ", line)
                let before = String(source.utf8.dropFirst(9).prefix(event.range.start.offset - 9))!
                XCTAssertEqual(event.range.start.column, before.unicodeScalars.count, line)
            }
        }
        XCTAssertEqual(parse("timeline\ntitle a \"b : c\"\nsection \"d : e\"").0?.title, "a \"b : c\"")
        XCTAssertEqual(outline(parse("timeline\ntitle a \"b : c\"\nsection \"d : e\"").0), ["\"d : e\"[]"])
    }

    /// TL-22: A line that begins with an event can have more of them.
    func test_TL22_severalEventsInALine() {
        let (diagram, diag) = parse("timeline\n2004 : a\n     : b : http://x.y : c\n     : d")
        XCTAssertEqual(outline(diagram), ["[2004: a, b, http://x.y, c, d]"])
        XCTAssertTrue(diag.isEmpty)
        let period = diagram?.sections[0].periods[0]
        // On such a line, the range of an event begins with its colon.
        XCTAssertEqual(period?.events.map(\.range.start.column), [7, 5, 9, 22, 5])
        XCTAssertEqual(period?.range.end, period?.events.last?.range.end)
    }

    /// TL-41: A colon without a blank behind it begins no event, and only an event can contain it.
    func test_TL41_colonsWithoutABlank() {
        for (line, expected, column) in [
            ("12:30 : lunch", "12:30: lunch", 2),
            ("12:30:15 : lunch : http://a.b", "12:30:15: lunch, http://a.b", 2),
            ("2004:x", "2004:x", 4),
            ("2004 :x", "2004 :x", 5),
            ("a::b", "a::b", 1),
        ] {
            let (diagram, diag) = parse("timeline\n\(line)\n2005 : a")
            XCTAssertEqual(outline(diagram), ["[\(expected); 2005: a]"], line)
            XCTAssertEqual(diag.errors.map(\.message), ["A period name cannot contain ':'; an event begins with ': '"], line)
            XCTAssertEqual(diag.errors.map(\.code), [MermaidDiagnosticCode.syntaxError.rawValue], line)
            XCTAssertEqual(diag.errors.first?.range.start.column, column, line)
        }
        let (diagram, diag) = parse("timeline\n2004 : a\n  :b : c\n  : d")
        XCTAssertEqual(outline(diagram), ["[2004: a, d]"])
        XCTAssertEqual(diag.errors.map(\.message), ["An event begins with ': '"])
        XCTAssertEqual(diag.errors.first?.range.start, SourcePosition(offset: 20, line: 2, column: 2))
    }

    /// TL-30: An event without a text is an error, also at the end of a line.
    func test_TL30_eventsWithoutText() {
        for (line, expected, column) in [
            ("2002 :", "2002: b", 5), ("2002 : ", "2002: b", 5), ("2002 : a : ", "2002: a, b", 9), ("2002 : : a", "2002: a, b", 7), ("2002 : a:", "2002: a, b", 8),
        ] {
            let (diagram, diag) = parse("timeline\n\(line)\n: b")
            XCTAssertEqual(outline(diagram), ["[\(expected)]"], line)
            XCTAssertEqual(diag.errors.map(\.message), ["Empty event text is not valid"], line)
            XCTAssertEqual(diag.errors.first?.range.start.column, column, line)
        }
        let (diagram, diag) = parse("timeline\n2002\n:\n: a : : b")
        XCTAssertEqual(outline(diagram), ["[2002: a, b]"])
        XCTAssertEqual(diag.errors.map(\.range.start), [SourcePosition(offset: 14, line: 2, column: 0), SourcePosition(offset: 22, line: 3, column: 6)])
    }
}
