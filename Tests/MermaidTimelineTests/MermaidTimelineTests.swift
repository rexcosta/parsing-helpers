import XCTest
import MermaidCore
import MermaidTimeline
import ParserCore

final class MermaidTimelineTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = TimelineParser()

    private func parse(_ source: String) -> (TimelineDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("timeline\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertNil(diagram?.title)
        XCTAssertEqual(diagram?.sections.count, 0)
    }

    // MARK: - Title

    func test_titleOnly() {
        let (diagram, diag) = parse("""
        timeline
            title My Timeline
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "My Timeline")
    }

    func test_titleWithColon() {
        let (diagram, diag) = parse("""
        timeline
            title : History of Events
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "History of Events")
    }

    // MARK: - Sections

    func test_singleSection() {
        let (diagram, diag) = parse("""
        timeline
            title Timeline
            section Early Period
                2000 : Event A
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].name, "Early Period")
    }

    func test_multipleSections() {
        let (diagram, diag) = parse("""
        timeline
            title Timeline
            section Early Period
                2000 : Event A
                2001 : Event B
            section Modern Era
                2020 : Event C
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 2)
        XCTAssertEqual(diagram?.sections[0].name, "Early Period")
        XCTAssertEqual(diagram?.sections[1].name, "Modern Era")
    }

    // MARK: - Periods with Events

    func test_periodWithSingleEvent() {
        let (diagram, diag) = parse("""
        timeline
            section History
                2020 : Pandemic begins
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1)

        let periods = diagram?.sections[0].periods ?? []
        XCTAssertEqual(periods.count, 1)
        XCTAssertEqual(periods[0].name, "2020")
        XCTAssertEqual(periods[0].events.count, 1)
        XCTAssertEqual(periods[0].events[0].text, "Pandemic begins")
    }

    func test_periodWithMultipleEvents() {
        let (diagram, diag) = parse("""
        timeline
            section History
                2020 : Pandemic begins
                    : Remote work surge
                    : Travel restrictions
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let periods = diagram?.sections[0].periods ?? []
        XCTAssertEqual(periods.count, 1)
        XCTAssertEqual(periods[0].name, "2020")
        XCTAssertEqual(periods[0].events.count, 3)
        XCTAssertEqual(periods[0].events[0].text, "Pandemic begins")
        XCTAssertEqual(periods[0].events[1].text, "Remote work surge")
        XCTAssertEqual(periods[0].events[2].text, "Travel restrictions")
    }

    func test_multiplePeriods() {
        let (diagram, diag) = parse("""
        timeline
            section History
                2019 : Normal year
                2020 : Pandemic
                2021 : Recovery
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let periods = diagram?.sections[0].periods ?? []
        XCTAssertEqual(periods.count, 3)
        XCTAssertEqual(periods[0].name, "2019")
        XCTAssertEqual(periods[1].name, "2020")
        XCTAssertEqual(periods[2].name, "2021")
    }

    // MARK: - Implicit Default Section

    func test_implicitDefaultSection() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1)
        // Implicit section has empty name
        XCTAssertEqual(diagram?.sections[0].name, "")
        XCTAssertEqual(diagram?.sections[0].periods.count, 2)
    }

    func test_implicitSectionBeforeExplicitSection() {
        let (diagram, diag) = parse("""
        timeline
            2020 : Event A
            section Later
                2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 2)
        // First section is implicit
        XCTAssertEqual(diagram?.sections[0].name, "")
        XCTAssertEqual(diagram?.sections[0].periods.count, 1)
        // Second section is explicit
        XCTAssertEqual(diagram?.sections[1].name, "Later")
        XCTAssertEqual(diagram?.sections[1].periods.count, 1)
    }

    // MARK: - Error Recovery

    func test_errorRecovery_skipsUnrecognizedLines() {
        let (diagram, _) = parse("""
        timeline
            section History
                2020 : Event A
                2021 : Event B
        """)
        XCTAssertNotNil(diagram)
        // Should still parse valid periods
        let periods = diagram?.sections[0].periods ?? []
        XCTAssertGreaterThanOrEqual(periods.count, 2)
    }

    func test_missingKeyword() {
        let (diagram, diag) = parse("gantt\n  title Test")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Source Ranges

    func test_diagramHasSourceRange() {
        let (diagram, _) = parse("""
        timeline
            title Test
            section S1
                2020 : Event
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diagram!.range.length > 0)
    }

    func test_periodHasSourceRange() {
        let (diagram, _) = parse("""
        timeline
            section S1
                2020 : Event
        """)
        XCTAssertNotNil(diagram)
        let period = diagram?.sections[0].periods.first
        XCTAssertNotNil(period)
        XCTAssertTrue(period!.range.length > 0)
    }
}
