import XCTest
import MermaidCore
import MermaidGantt
import ParserCore

final class MermaidGanttTests: XCTestCase {

    private let lexer = MermaidLexer()
    private let parser = GanttParser()

    private func parse(_ source: String) -> (GanttDiagram?, DiagnosticCollection) {
        let tokens = lexer.tokenize(source)
        return parser.parse(tokens: tokens, source: source)
    }

    // MARK: - Empty Diagram

    func test_emptyDiagram() {
        let (diagram, diag) = parse("gantt\n")
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertNil(diagram?.title)
        XCTAssertEqual(diagram?.sections.count, 0)
    }

    // MARK: - Title

    func test_title() {
        let (diagram, diag) = parse("""
        gantt
            title My Gantt Chart
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "My Gantt Chart")
    }

    // MARK: - Configuration: dateFormat

    func test_dateFormat() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
    }

    // MARK: - Configuration: axisFormat

    func test_axisFormat() {
        let (diagram, diag) = parse("""
        gantt
            axisFormat %Y-%m
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.axisFormat, "%Y-%m")
    }

    // MARK: - Configuration: excludes

    func test_excludes() {
        let (diagram, diag) = parse("""
        gantt
            excludes weekends
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.excludes, [.weekends])
    }

    func test_multipleExcludes() {
        let (diagram, diag) = parse("""
        gantt
            excludes weekends, 2024-12-25, 2024-01-01
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.excludes.count, 3)
        XCTAssertTrue(diagram?.excludes.contains(.weekends) ?? false)
    }

    // MARK: - Configuration: todayMarker

    func test_todayMarker() {
        let (diagram, diag) = parse("""
        gantt
            todayMarker off
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.todayMarker, "off")
    }

    // MARK: - Configuration: tickInterval

    func test_tickInterval() {
        let (diagram, diag) = parse("""
        gantt
            tickInterval 1week
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.tickInterval, "1week")
    }

    // MARK: - Sections

    func test_singleSection() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Planning
                Research :a1, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].name, "Planning")
    }

    func test_multipleSections() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Planning
                Research :a1, 2024-01-01, 5d
            section Development
                Coding :a2, 2024-01-06, 10d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.sections.count, 2)
        XCTAssertEqual(diagram?.sections[0].name, "Planning")
        XCTAssertEqual(diagram?.sections[1].name, "Development")
    }

    // MARK: - Tasks with IDs

    func test_taskWithId() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :taskA, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertNotNil(task)
        XCTAssertEqual(task?.name, "Task A")
        XCTAssertEqual(task?.id, "taskA")
    }

    // MARK: - Tasks with Tags

    func test_taskWithDoneTag() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Completed task :done, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertNotNil(task)
        XCTAssertTrue(task?.tags.done ?? false)
    }

    func test_taskWithActiveTag() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Current task :active, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertTrue(task?.tags.active ?? false)
    }

    func test_taskWithCritTag() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Critical task :crit, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertTrue(task?.tags.crit ?? false)
    }

    func test_taskWithMultipleTags() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Important done task :done, crit, 2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertTrue(task?.tags.done ?? false)
        XCTAssertTrue(task?.tags.crit ?? false)
    }

    // MARK: - Tasks with Dates and Durations

    func test_taskWithStartDateAndDuration() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertNotNil(task)
        XCTAssertEqual(task?.name, "Task A")
    }

    // MARK: - Task Dependencies (after)

    func test_taskWithAfterDependency() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :a1, 2024-01-01, 5d
                Task B :after a1, 3d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertEqual(tasks.count, 2)
        XCTAssertEqual(tasks[1].name, "Task B")
        XCTAssertEqual(tasks[1].startSpec, .after(["a1"]))
    }

    // MARK: - Milestone Tasks

    func test_milestoneTask() {
        let (diagram, diag) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Milestones
                Release :milestone, 2024-06-01, 0d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)

        let task = diagram?.sections[0].tasks.first
        XCTAssertTrue(task?.tags.milestone ?? false)
    }

    // MARK: - Full Configuration

    func test_fullConfiguration() {
        let (diagram, diag) = parse("""
        gantt
            title Project Plan
            dateFormat YYYY-MM-DD
            axisFormat %Y-%m-%d
            todayMarker off
            excludes weekends
            section Phase 1
                Design :des1, 2024-01-01, 10d
                Review :after des1, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertFalse(diag.hasErrors)
        XCTAssertEqual(diagram?.title, "Project Plan")
        XCTAssertEqual(diagram?.dateFormat, "YYYY-MM-DD")
        XCTAssertEqual(diagram?.axisFormat, "%Y-%m-%d")
        XCTAssertEqual(diagram?.todayMarker, "off")
        XCTAssertEqual(diagram?.excludes, [.weekends])
        XCTAssertEqual(diagram?.sections.count, 1)
        XCTAssertEqual(diagram?.sections[0].tasks.count, 2)
    }

    // MARK: - Error Recovery

    func test_errorRecovery() {
        let (diagram, _) = parse("""
        gantt
            dateFormat YYYY-MM-DD
            section Work
                Task A :a1, 2024-01-01, 5d
                Task B :a2, 2024-01-06, 3d
        """)
        XCTAssertNotNil(diagram)
        let tasks = diagram?.sections[0].tasks ?? []
        XCTAssertGreaterThanOrEqual(tasks.count, 2)
    }

    func test_missingKeyword() {
        let (diagram, diag) = parse("timeline\n  title Test")
        XCTAssertNil(diagram)
        XCTAssertTrue(diag.hasErrors)
    }

    // MARK: - Source Ranges

    func test_diagramHasSourceRange() {
        let (diagram, _) = parse("""
        gantt
            title Test
            section S1
                Task :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        XCTAssertTrue(diagram!.range.length > 0)
    }

    func test_taskHasSourceRange() {
        let (diagram, _) = parse("""
        gantt
            section S1
                Task A :2024-01-01, 5d
        """)
        XCTAssertNotNil(diagram)
        let task = diagram?.sections[0].tasks.first
        XCTAssertNotNil(task)
        XCTAssertTrue(task!.range.length > 0)
    }
}
