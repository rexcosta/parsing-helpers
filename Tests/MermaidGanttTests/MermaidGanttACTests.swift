import XCTest
import MermaidCore
import MermaidGantt
import ParserCore

// MARK: - AC-Traced Tests for Mermaid Gantt Parser
// Acceptance criteria from: AcceptanceCriteria/mermaid-gantt-acceptance-criteria.md

final class MermaidGanttACTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = GanttParser()

    private func parse(_ source: String) -> (GanttDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    /// Tokens that lack the `.eof` at the end do not hang the parser.
    func test_tokensWithoutEndMarker() {
        let tokens = MermaidLexer().tokenize("%%{").dropLast()
        XCTAssertNil(GanttParser().parse(tokens: Array(tokens), source: "%%{").0)
    }

    // MARK: - 13.1 AST Types (GT-01 through GT-04)

    /// GT-01: The gantt parser produces a GanttDiagram root node containing all configuration, sections, tasks, and metadata.
    func test_GT01_rootNodeContainsAllData() {
        let (diagram, diag) = parse("""
        gantt
            title My Project
            dateFormat YYYY-MM-DD
            section Planning
                Research :a1, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram, "GT-01: Parser must produce a GanttDiagram root node")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "My Project")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].tasks.count, 1)
    }

    /// GT-02: All gantt AST types conform to Sendable, Equatable, and Codable.
    func test_GT02_typeConformance() {
        let range = SourceRange.empty
        let tags1 = GanttTaskTags(done: true)
        let tags2 = GanttTaskTags(done: true)
        XCTAssertEqual(tags1, tags2, "GT-02: GanttTaskTags must be Equatable")

        let task1 = GanttTask(name: "T", id: "t1", tags: tags1, startSpec: .date("2024-01-01"), endSpec: .duration("5d"), range: range)
        let task2 = GanttTask(name: "T", id: "t1", tags: tags2, startSpec: .date("2024-01-01"), endSpec: .duration("5d"), range: range)
        XCTAssertEqual(task1, task2, "GT-02: GanttTask must be Equatable")

        let section1 = GanttSection(name: "S", tasks: [task1], range: range)
        let section2 = GanttSection(name: "S", tasks: [task2], range: range)
        XCTAssertEqual(section1, section2, "GT-02: GanttSection must be Equatable")

        // Verify Codable conformance
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let diagram = GanttDiagram(
            title: nil, dateFormat: "YYYY-MM-DD", axisFormat: "YYYY-MM-DD",
            tickInterval: nil, inclusiveEndDates: false, topAxis: false,
            excludes: [], includes: [], todayMarker: nil,
            weekday: .sunday, weekend: .saturday,
            sections: [section1], clickActions: [], range: range
        )
        let data = try? encoder.encode(diagram)
        XCTAssertNotNil(data, "GT-02: GanttDiagram must be Codable (encodable)")
        if let data = data {
            let decoded = try? decoder.decode(GanttDiagram.self, from: data)
            XCTAssertEqual(decoded, diagram, "GT-02: GanttDiagram must be Codable (decodable)")
        }
    }

    /// GT-03: Every AST node carries a range indicating its exact position in the source text.
    func test_GT03_sourceRanges() {
        let (diagram, _) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section S1
                Task A :a1, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diagram!.range.length > 0, "GT-03: Diagram must have non-empty range")

        let section = diagram!.sections[0]
        XCTAssertTrue(section.range.length > 0, "GT-03: Section must have non-empty range")

        let task = section.tasks[0]
        XCTAssertTrue(task.range.length > 0, "GT-03: Task must have non-empty range")
    }

    /// GT-04: The parser stores raw date specifications without resolving them to concrete dates.
    func test_GT04_rawDateSpecs() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 5d
            Task B :after a1, 3d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        // Raw date string stored, not resolved
        XCTAssertEqual(tasks[0].startSpec, .date("2024-01-01"), "GT-04: Raw date string must be stored")
        XCTAssertEqual(tasks[0].endSpec, .duration("5d"), "GT-04: Raw duration string must be stored")
        XCTAssertEqual(tasks[1].startSpec, .after(["a1"]), "GT-04: After reference must be stored raw")
    }

    // MARK: - 13.2 Configuration Statements (GT-05 through GT-13)

    /// GT-05: `dateFormat <format>` sets the input date format; default is "YYYY-MM-DD".
    func test_GT05_dateFormat() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD", "GT-05: dateFormat must be set correctly")
    }

    /// GT-05: Default dateFormat when not specified.
    func test_GT05_defaultDateFormat() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD", "GT-05: Default dateFormat must be YYYY-MM-DD")
    }

    /// GT-06: `axisFormat <format>` sets the display date format; default is "YYYY-MM-DD".
    func test_GT06_axisFormat() {
        let (diagram, diag) = parse("""
        gantt
            axisFormat %Y-%m
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.axisFormat, "%Y-%m", "GT-06: axisFormat must be set correctly")
    }

    /// GT-06: Default axisFormat when not specified.
    func test_GT06_defaultAxisFormat() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.axisFormat, "YYYY-MM-DD", "GT-06: Default axisFormat must be YYYY-MM-DD")
    }

    /// GT-07: `tickInterval <value>` sets the x-axis tick spacing.
    func test_GT07_tickInterval() {
        let (diagram, diag) = parse("""
        gantt
            tickInterval 1week
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.tickInterval, "1week", "GT-07: tickInterval must be stored")
    }

    /// GT-08: `inclusiveEndDates` enables inclusive end date mode.
    func test_GT08_inclusiveEndDates() {
        let (diagram, diag) = parse("""
        gantt
            inclusiveEndDates
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertTrue(diagram?.inclusiveEndDates ?? false, "GT-08: inclusiveEndDates must be true")
    }

    /// GT-08: Default inclusiveEndDates is false.
    func test_GT08_defaultInclusiveEndDates() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertFalse(diagram?.inclusiveEndDates ?? true, "GT-08: Default inclusiveEndDates must be false")
    }

    /// GT-09: `topAxis` places the date axis at the top.
    func test_GT09_topAxis() {
        let (diagram, diag) = parse("""
        gantt
            topAxis
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertTrue(diagram?.topAxis ?? false, "GT-09: topAxis must be true")
    }

    /// GT-09: Default topAxis is false.
    func test_GT09_defaultTopAxis() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertFalse(diagram?.topAxis ?? true, "GT-09: Default topAxis must be false")
    }

    /// GT-10: `todayMarker <value>` configures the today marker.
    func test_GT10_todayMarkerOff() {
        let (diagram, diag) = parse("""
        gantt
            todayMarker off
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.todayMarker, "off", "GT-10: todayMarker 'off' must be stored")
    }

    /// GT-10: todayMarker with CSS style string.
    func test_GT10_todayMarkerCSS() {
        let (diagram, diag) = parse("""
        gantt
            todayMarker stroke-width:5px,stroke:#0f0
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertNotNil(diagram?.todayMarker, "GT-10: todayMarker CSS style must be stored")
    }

    /// GT-11: `weekday <day>` sets the week start day; default is sunday.
    func test_GT11_weekday() {
        let (diagram, diag) = parse("""
        gantt
            weekday monday
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.weekday, .monday, "GT-11: weekday must be set to monday")
    }

    /// GT-11: Default weekday is sunday.
    func test_GT11_defaultWeekday() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.weekday, .sunday, "GT-11: Default weekday must be sunday")
    }

    /// GT-12: `weekend <day>` sets when weekends start; default is saturday.
    func test_GT12_weekend() {
        let (diagram, diag) = parse("""
        gantt
            weekend friday
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.weekend, .friday, "GT-12: weekend must be set to friday")
    }

    /// GT-12: Default weekend is saturday.
    func test_GT12_defaultWeekend() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.weekend, .saturday, "GT-12: Default weekend must be saturday")
    }

    // MARK: - 13.3 Excludes and Includes (GT-14 through GT-17)

    /// GT-14: `excludes <values>` specifies dates or days to exclude.
    func test_GT14_excludesWeekends() {
        let (diagram, diag) = parse("""
        gantt
            excludes weekends
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.excludes, [.weekends], "GT-14: excludes weekends must be parsed")
    }

    /// GT-14, GT-16: a space, a comma, or both stand between two values.
    func test_GT14_GT16_spaceOrComma() {
        for text in ["weekends 2024-01-02 friday", "weekends,2024-01-02,friday", " weekends , 2024-01-02\tfriday,", "weekends, 2024-01-02,  ,friday"] {
            let (diagram, diag) = parse("gantt\n    excludes \(text)\n    includes \(text.replacingOccurrences(of: "weekends", with: "monday"))")
            XCTAssertEqual(diag.map(\.message), [], text)
            XCTAssertEqual(diagram?.excludes, [.weekends, .specificDate("2024-01-02"), .dayOfWeek("friday")], text)
            XCTAssertEqual(diagram?.includes, [.dayOfWeek("monday"), .specificDate("2024-01-02"), .dayOfWeek("friday")], text)
        }
    }

    /// GT-15: Exclude values may be weekends, day name, or specific date.
    func test_GT15_excludeTypes() {
        let (diagram, diag) = parse("""
        gantt
            excludes weekends, monday, 2024-01-15
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.excludes.count, 3, "GT-15: Three exclude items must be parsed")
        XCTAssertTrue(diagram?.excludes.contains(.weekends) ?? false, "GT-15: weekends must be in excludes")
        XCTAssertTrue(diagram?.excludes.contains(.dayOfWeek("monday")) ?? false, "GT-15: monday must be in excludes")
        XCTAssertTrue(diagram?.excludes.contains(.specificDate("2024-01-15")) ?? false, "GT-15: specific date must be in excludes")
    }

    /// GT-16: `includes <values>` specifies dates or days to force-include.
    func test_GT16_includes() {
        let (diagram, diag) = parse("""
        gantt
            includes 2024-01-13
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.includes, [.specificDate("2024-01-13")], "GT-16: includes must be parsed")
    }

    /// GT-17: Multiple excludes/includes statements replace (last wins).
    func test_GT17_lastExcludesWins() {
        let (diagram, diag) = parse("""
        gantt
            excludes weekends
            excludes 2024-01-15
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // Second excludes should replace first
        XCTAssertEqual(diagram?.excludes, [.specificDate("2024-01-15")], "GT-17: Last excludes statement must win")
    }

    /// GT-17: Multiple includes statements replace (last wins).
    func test_GT17_lastIncludesWins() {
        let (diagram, diag) = parse("""
        gantt
            includes 2024-01-13
            includes 2024-01-20
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.includes, [.specificDate("2024-01-20")], "GT-17: Last includes statement must win")
    }

    // MARK: - 13.4 Section Parsing (GT-18 through GT-20)

    /// GT-18: `section <name>` creates a GanttSection.
    func test_GT18_sectionCreation() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Planning
                Research :a1, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1, "GT-18: Section must be created")
        XCTAssertEqual(diagram?.sections[0].name, "Planning", "GT-18: Section name must be correct")
    }

    /// GT-19: Section names may contain `<br>` tags, preserved as-is.
    func test_GT19_sectionNameWithBr() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Phase 1 <br> Planning
                Task :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections[0].name, "Phase 1 <br> Planning", "GT-19: <br> must be preserved in section name")
    }

    /// GT-20: Tasks before any section belong to implicit default section with name "".
    func test_GT20_implicitDefaultSection() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :2024-01-01, 5d
            Task B :2024-01-06, 3d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1, "GT-20: Must have one implicit section")
        XCTAssertEqual(diagram?.sections[0].name, "", "GT-20: Implicit section name must be empty string")
        XCTAssertEqual(diagram?.sections[0].tasks.count, 2)
    }

    // MARK: - 13.5 Task Parsing (GT-21 through GT-34)

    /// GT-21: Tasks are declared as `<taskName> : <metadata>`.
    func test_GT21_taskDeclaration() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Research :a1, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertEqual(task?.name, "Research", "GT-21: Task name must be text before colon")
    }

    /// GT-23/GT-24: Tags must appear first in metadata. Valid tags: done, active, crit, milestone, vert.
    func test_GT23_GT24_taskTags() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Done task   :done, t1, 2024-01-01, 2024-01-05
                Active task :active, t2, 2024-01-06, 3d
                Critical    :crit, t3, 2024-01-10, 2d
                Milestone   :milestone, m1, 2024-01-12, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 4)
        XCTAssertTrue(tasks[0].tags.done, "GT-24: done tag must be true")
        XCTAssertTrue(tasks[1].tags.active, "GT-24: active tag must be true")
        XCTAssertTrue(tasks[2].tags.crit, "GT-24: crit tag must be true")
        XCTAssertTrue(tasks[3].tags.milestone, "GT-24: milestone tag must be true")
    }

    /// GT-25: If no task ID is provided, one is auto-generated as task1, task2, etc.
    func test_GT25_autoGeneratedIds() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :2024-01-01, 3d
            Task B :2024-01-04, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 2)
        XCTAssertEqual(tasks[0].id, "task1", "GT-25: First task auto-ID must be task1")
        XCTAssertEqual(tasks[1].id, "task2", "GT-25: Second task auto-ID must be task2")
    }

    /// GT-27: One-item metadata: end spec only.
    func test_GT27_oneItemMetadata() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertEqual(task?.endSpec, .duration("5d"), "GT-27: One-item metadata must be endSpec")
    }

    /// GT-28: Two-item metadata: start and end.
    func test_GT28_twoItemMetadata() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertEqual(task?.startSpec, .date("2024-01-01"), "GT-28: Two-item first must be startSpec")
        XCTAssertEqual(task?.endSpec, .duration("5d"), "GT-28: Two-item second must be endSpec")
    }

    /// GT-29: Three-item metadata: id, start, end.
    func test_GT29_threeItemMetadata() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :taskA, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertEqual(task?.id, "taskA", "GT-29: Three-item first must be task ID")
        XCTAssertEqual(task?.startSpec, .date("2024-01-01"), "GT-29: Three-item second must be startSpec")
        XCTAssertEqual(task?.endSpec, .duration("5d"), "GT-29: Three-item third must be endSpec")
    }

    /// GT-30: Start spec `after <id1> [<id2> ...]` means start after referenced tasks.
    func test_GT30_afterDependency() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 3d
            Task B :after a1, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[1].startSpec, .after(["a1"]), "GT-30: after dependency must be parsed")
    }

    /// GT-30: Multiple after IDs.
    func test_GT30_multipleAfterIds() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a, 2024-01-01, 3d
            Task B :b, 2024-01-02, 4d
            Task C :c, after a b, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[2].startSpec, .after(["a", "b"]), "GT-30: Multiple after IDs must be parsed")
    }

    /// GT-31: End spec `until <id1> [<id2> ...]`.
    func test_GT31_untilDependency() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Deadline :d1, 2024-02-01, 1d
            Prep     :p1, 2024-01-15, until d1
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[1].endSpec, .until(["d1"]), "GT-31: until dependency must be parsed")
    }

    /// GT-32: Duration strings use <number><unit> format.
    func test_GT32_durationUnits() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Durations
                Hours   :h1, 2024-01-01, 4h
                Minutes :m1, after h1, 30m
                Weeks   :w1, after m1, 2w
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[0].endSpec, .duration("4h"), "GT-32: Hours duration must be stored")
        XCTAssertEqual(tasks[1].endSpec, .duration("30m"), "GT-32: Minutes duration must be stored")
        XCTAssertEqual(tasks[2].endSpec, .duration("2w"), "GT-32: Weeks duration must be stored")
    }

    /// GT-34: Tags and metadata can be combined.
    func test_GT34_combinedTagsAndMetadata() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Release
                Final review :crit, active, r1, 2024-03-01, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertTrue(task?.tags.crit ?? false, "GT-34: crit tag must be set")
        XCTAssertTrue(task?.tags.active ?? false, "GT-34: active tag must be set")
        XCTAssertEqual(task?.id, "r1", "GT-34: Task ID must be parsed")
    }

    // MARK: - 13.5.1 Task Edge Cases (GT-35 through GT-39)

    /// GT-35: A task referencing a non-existent ID in after does not produce an error at parse time.
    func test_GT35_nonExistentAfterRef() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :after nonexistent, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "GT-35: Non-existent after reference must not produce parse error")
        let task = diagram?.sections[0].tasks[0]
        XCTAssertEqual(task?.startSpec, .after(["nonexistent"]), "GT-35: Raw reference must be stored")
    }

    /// GT-37: Milestone tasks store duration in the AST like normal tasks.
    func test_GT37_milestoneStoredNormally() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Milestones
                Release :milestone, m1, 2024-06-01, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        XCTAssertTrue(task?.tags.milestone ?? false, "GT-37: milestone tag must be set")
        XCTAssertEqual(task?.endSpec, .duration("0d"), "GT-37: Milestone duration must be stored in AST")
    }

    /// GT-39: An invalid duration string is stored as-is.
    func test_GT39_invalidDurationStored() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :a1, 2024-01-01, 3dX
        """)
        XCTAssertNotNil(diagram)
        // The parser does not validate duration format, so the value is stored as-is
        XCTAssertFalse(diag.hasErrors)
        let task = diagram?.sections[0].tasks[0]
        // 3dX starts with digit and ends with letter, so it should be classified as duration
        XCTAssertEqual(task?.endSpec, .duration("3dX"), "GT-39: Invalid duration must still be stored")
    }

    // MARK: - 13.6 Click Statements (GT-40 through GT-43)

    /// GT-40: `click <taskId> href "<url>"` stores a URL binding.
    func test_GT40_clickHref() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 3d
            click a1 href "https://example.com"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.clickActions.count, 1, "GT-40: One click action must be parsed")
        XCTAssertEqual(diagram?.clickActions[0].taskId, "a1", "GT-40: Task ID must match")
        XCTAssertEqual(diagram?.clickActions[0].href, "https://example.com", "GT-40: href must be parsed")
    }

    /// GT-41: `click <taskId> call <functionName>()` stores a callback binding.
    func test_GT41_clickCall() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 3d
            click a1 call myFunction()
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.clickActions.count, 1, "GT-41: One click action must be parsed")
        XCTAssertEqual(diagram?.clickActions[0].taskId, "a1", "GT-41: Task ID must match")
        XCTAssertEqual(diagram?.clickActions[0].callback, "myFunction", "GT-41: callback must be parsed")
    }

    /// GT-43: Click bindings are stored as AST metadata.
    func test_GT43_clickStoredAsMetadata() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 3d
            click a1 href "https://example.com"
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        // Click actions stored at diagram level, not on individual tasks
        XCTAssertFalse(diagram?.clickActions.isEmpty ?? true, "GT-43: Click actions must be in diagram metadata")
        let action = diagram?.clickActions[0]
        XCTAssertNotNil(action?.range, "GT-43: Click action must have a range")
    }

    // MARK: - 13.7 Error Handling (GT-44 through GT-48)

    /// GT-46: Invalid weekday value produces a diagnostic; default is used.
    func test_GT46_invalidWeekday() {
        let (diagram, diag) = parse("""
        gantt
            weekday badvalue
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diag.hasErrors, "GT-46: Invalid weekday must produce a diagnostic")
        XCTAssertEqual(diagram?.weekday, .sunday, "GT-46: Default weekday must be used on error")
    }

    /// GT-48: An empty gantt diagram (no tasks) is valid.
    func test_GT48_emptyGantt() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram, "GT-48: Empty gantt must produce a valid diagram")
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 0, "GT-48: Empty gantt must have no sections")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
    }

    // MARK: - 19.8 Gantt Test Cases

    /// TC-GT-01: Minimal Gantt
    func test_TC_GT01_minimalGantt() {
        let (diagram, diag) = parse("""
        gantt
            title Simple Project
            dateFormat YYYY-MM-DD
            section Planning
                Research :a1, 2024-01-01, 5d
                Design   :a2, after a1, 3d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-01: No diagnostics expected")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(diagram?.title, "Simple Project")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 2)
        XCTAssertEqual(tasks[0].id, "a1")
        XCTAssertEqual(tasks[0].startSpec, .date("2024-01-01"))
        XCTAssertEqual(tasks[0].endSpec, .duration("5d"))
        XCTAssertEqual(tasks[1].id, "a2")
        XCTAssertEqual(tasks[1].startSpec, .after(["a1"]))
        XCTAssertEqual(tasks[1].endSpec, .duration("3d"))
    }

    /// TC-GT-02: Task Tags
    func test_TC_GT02_taskTags() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Done task   :done, t1, 2024-01-01, 2024-01-05
                Active task :active, t2, after t1, 3d
                Critical    :crit, t3, after t2, 2d
                Milestone   :milestone, m1, after t3, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-02: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 4)
        XCTAssertTrue(tasks[0].tags.done, "TC-GT-02: t1 must have done=true")
        XCTAssertEqual(tasks[0].id, "t1")
        XCTAssertTrue(tasks[1].tags.active, "TC-GT-02: t2 must have active=true")
        XCTAssertEqual(tasks[1].id, "t2")
        XCTAssertTrue(tasks[2].tags.crit, "TC-GT-02: t3 must have crit=true")
        XCTAssertEqual(tasks[2].id, "t3")
        XCTAssertTrue(tasks[3].tags.milestone, "TC-GT-02: m1 must have milestone=true")
        XCTAssertEqual(tasks[3].id, "m1")
    }

    /// TC-GT-03: Combined Tags
    func test_TC_GT03_combinedTags() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Release
                Final review :crit, active, r1, 2024-03-01, 2d
                Ship         :crit, done, milestone, r2, after r1, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-03: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 2)
        // r1: crit=true, active=true
        XCTAssertTrue(tasks[0].tags.crit, "TC-GT-03: r1 crit must be true")
        XCTAssertTrue(tasks[0].tags.active, "TC-GT-03: r1 active must be true")
        XCTAssertEqual(tasks[0].id, "r1")
        // r2: crit=true, done=true, milestone=true
        XCTAssertTrue(tasks[1].tags.crit, "TC-GT-03: r2 crit must be true")
        XCTAssertTrue(tasks[1].tags.done, "TC-GT-03: r2 done must be true")
        XCTAssertTrue(tasks[1].tags.milestone, "TC-GT-03: r2 milestone must be true")
        XCTAssertEqual(tasks[1].id, "r2")
    }

    /// TC-GT-04: Excludes and Includes (last wins)
    func test_TC_GT04_excludesAndIncludes() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            excludes weekends
            excludes 2024-01-15
            includes 2024-01-13
            section Sprint
                Task1 :t1, 2024-01-08, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-04: No diagnostics expected")
        // Second excludes replaces first per GT-17
        XCTAssertEqual(diagram?.excludes, [.specificDate("2024-01-15")], "TC-GT-04: Last excludes must win")
        XCTAssertEqual(diagram?.includes, [.specificDate("2024-01-13")], "TC-GT-04: includes must be parsed")
    }

    /// TC-GT-05: Configuration Statements
    func test_TC_GT05_configurationStatements() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            axisFormat %d/%m
            tickInterval 1week
            inclusiveEndDates
            topAxis
            todayMarker off
            weekday monday
            weekend friday
            section Work
                Task :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-05: No diagnostics expected")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(diagram?.axisFormat, "%d/%m")
        XCTAssertEqual(diagram?.tickInterval, "1week")
        XCTAssertTrue(diagram?.inclusiveEndDates ?? false)
        XCTAssertTrue(diagram?.topAxis ?? false)
        XCTAssertEqual(diagram?.todayMarker, "off")
        XCTAssertEqual(diagram?.weekday, .monday)
        XCTAssertEqual(diagram?.weekend, .friday)
    }

    /// TC-GT-06: Multiple Dependencies (after)
    func test_TC_GT06_multipleDependencies() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a, 2024-01-01, 3d
            Task B :b, 2024-01-02, 4d
            Task C :c, after a b, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-06: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[2].id, "c")
        XCTAssertEqual(tasks[2].startSpec, .after(["a", "b"]), "TC-GT-06: Multiple after IDs must be parsed")
        XCTAssertEqual(tasks[2].endSpec, .duration("2d"))
    }

    /// TC-GT-07: Until Dependencies
    func test_TC_GT07_untilDependencies() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Deadline :d1, 2024-02-01, 1d
            Prep     :p1, 2024-01-15, until d1
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-07: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[1].id, "p1")
        XCTAssertEqual(tasks[1].startSpec, .date("2024-01-15"))
        XCTAssertEqual(tasks[1].endSpec, .until(["d1"]), "TC-GT-07: until dependency must be parsed")
    }

    /// TC-GT-08: Duration Units
    func test_TC_GT08_durationUnits() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Durations
                Hours   :h1, 2024-01-01, 4h
                Minutes :m1, after h1, 30m
                Weeks   :w1, after m1, 2w
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-08: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[0].endSpec, .duration("4h"), "TC-GT-08: 4h duration")
        XCTAssertEqual(tasks[1].endSpec, .duration("30m"), "TC-GT-08: 30m duration")
        XCTAssertEqual(tasks[2].endSpec, .duration("2w"), "TC-GT-08: 2w duration")
    }

    /// TC-GT-09: Auto-Generated IDs
    func test_TC_GT09_autoGeneratedIds() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :2024-01-01, 3d
            Task B :after task1, 2d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-09: No diagnostics expected")
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks[0].id, "task1", "TC-GT-09: First task auto-ID must be task1")
        // Second task references task1 via after
        XCTAssertEqual(tasks[1].startSpec, .after(["task1"]), "TC-GT-09: after task1 reference must work")
    }

    /// TC-GT-10: Empty Gantt
    func test_TC_GT10_emptyGantt() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram, "TC-GT-10: Empty gantt must produce a diagram")
        XCTAssertFalse(diag.hasErrors, "TC-GT-10: No diagnostics expected")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(diagram?.sections.count, 0, "TC-GT-10: Empty gantt must have no sections")
    }

    /// TC-GT-11: Click Statements
    func test_TC_GT11_clickStatements() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            Task A :a1, 2024-01-01, 3d
            click a1 href "https://example.com"
            click a1 call myFunction()
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-11: No diagnostics expected")
        XCTAssertEqual(diagram?.clickActions.count, 2, "TC-GT-11: Two click actions must be parsed")
        XCTAssertEqual(diagram?.clickActions[0].href, "https://example.com")
        XCTAssertEqual(diagram?.clickActions[1].callback, "myFunction")
    }

    /// TC-GT-12: Accessibility Statements
    func test_TC_GT12_accessibility() {
        let (diagram, diag) = parse("""
        gantt
            accTitle: Project Schedule
            accDescr: Q1 sprint timeline
            dateFormat YYYY-MM-DD
            Task A :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-12: No diagnostics expected")
        XCTAssertEqual(diagram?.accessibilityTitle, "Project Schedule")
        XCTAssertEqual(diagram?.accessibilityDescription, "Q1 sprint timeline")
    }

    /// GP-42 to GP-44: The lines of an `accDescr { … }` are the description, not tasks. The colon may be missing.
    func test_GP44_accessibilityStatements() {
        for (statement, title, description) in [
            ("accDescr {\n  first line\n\n  section x : y\n}", nil, "first line\nsection x : y"), ("accDescr { one }", nil, "one"),
            ("accTitle: T\naccDescr : D: d", "T", "D: d"), ("accTitle T\naccDescr D", "T", "D"), ("accTitle\naccDescr", "", ""),
        ] as [(String, String?, String)] {
            for source in ["gantt\n\(statement)\nsection S\nTask :a1, 2024-01-01, 5d", "gantt\nsection S\nTask :a1, 2024-01-01, 5d\n\(statement)"] {
                let (diagram, diag) = parse(source)
                XCTAssertTrue(diag.isEmpty, "\(source): \(diag)")
                XCTAssertEqual(diagram?.accessibilityTitle, title, source)
                XCTAssertEqual(diagram?.accessibilityDescription, description, source)
                XCTAssertEqual(diagram?.sections.map { "\($0.name): \($0.tasks.map(\.name))" }, ["S: [\"Task\"]"], source)
            }
        }
    }

    /// TC-GT-13: Multi-Section with Mixed Dependencies
    func test_TC_GT13_multiSectionMixedDeps() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Phase 1
                Design  :des, 2024-01-01, 5d
                Build   :bld, after des, 10d
            section Phase 2
                Test    :tst, after bld, 5d
                Release :crit, milestone, rel, after tst, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-13: No diagnostics expected")
        XCTAssertEqual(diagram?.sections.count, 2)

        let phase1 = diagram?.sections[0]
        XCTAssertEqual(phase1?.name, "Phase 1")
        XCTAssertEqual(phase1?.tasks.count, 2)
        XCTAssertEqual(phase1?.tasks[1].startSpec, .after(["des"]))

        let phase2 = diagram?.sections[1]
        XCTAssertEqual(phase2?.name, "Phase 2")
        XCTAssertEqual(phase2?.tasks.count, 2)
        // Cross-section dependency
        XCTAssertEqual(phase2?.tasks[0].startSpec, .after(["bld"]), "TC-GT-13: Cross-section after dep must work")
        // Release with crit + milestone tags
        XCTAssertTrue(phase2?.tasks[1].tags.crit ?? false, "TC-GT-13: rel crit must be true")
        XCTAssertTrue(phase2?.tasks[1].tags.milestone ?? false, "TC-GT-13: rel milestone must be true")
    }

    /// TC-GT-14: Excludes Day Names
    func test_TC_GT14_excludesDayNames() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            excludes friday, saturday, sunday
            section Work
                Sprint :2024-01-01, 10d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors, "TC-GT-14: No diagnostics expected")
        XCTAssertEqual(diagram?.excludes.count, 3, "TC-GT-14: Three exclude items expected")
        XCTAssertTrue(diagram?.excludes.contains(.dayOfWeek("friday")) ?? false)
        XCTAssertTrue(diagram?.excludes.contains(.dayOfWeek("saturday")) ?? false)
        XCTAssertTrue(diagram?.excludes.contains(.dayOfWeek("sunday")) ?? false)
    }
}
