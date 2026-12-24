# Mermaid Gantt Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 13. Gantt Parsing

### 13.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `GanttDiagram` | `title: String?`, `dateFormat: String`, `axisFormat: String`, `tickInterval: String?`, `inclusiveEndDates: Bool`, `topAxis: Bool`, `todayMarker: String?`, `weekday: GanttWeekday`, `weekend: GanttWeekend`, `excludes: [GanttExclude]`, `includes: [GanttInclude]`, `sections: [GanttSection]`, `clickActions: [GanttClickAction]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `GanttClickAction` | `taskId: String`, `href: String?`, `callback: String?`, `range: SourceRange` | Click binding per GT-40/GT-43 |
| `GanttSection` | `name: String`, `tasks: [GanttTask]`, `range: SourceRange` | Section grouping |
| `GanttTask` | `name: String`, `id: String`, `tags: GanttTaskTags`, `startSpec: GanttDateSpec?`, `endSpec: GanttDateSpec?`, `range: SourceRange` | Task declaration |
| `GanttTaskTags` | `done: Bool`, `active: Bool`, `crit: Bool`, `milestone: Bool`, `vert: Bool` | Task status/type flags |
| `GanttDateSpec` | enum: `.date(String)`, `.duration(String)`, `.after([String])`, `.until([String])` | Date specification (raw, not resolved) |
| `GanttExclude` | enum: `.weekends`, `.dayOfWeek(String)`, `.specificDate(String)` | Exclusion entry |
| `GanttInclude` | enum: `.dayOfWeek(String)`, `.specificDate(String)` | Inclusion entry |
| `GanttWeekday` | enum: `.sunday`, `.monday`, `.tuesday`, `.wednesday`, `.thursday`, `.friday`, `.saturday` | Week start day |
| `GanttWeekend` | enum: `.friday`, `.saturday` | Weekend start day |

| ID | Criteria |
|----|----------|
| GT-01 | The gantt parser produces a `GanttDiagram` root node containing all configuration, sections, tasks, and metadata |
| GT-02 | All gantt AST types conform to `Sendable`, `Equatable`, and `Codable` |
| GT-03 | Every AST node carries a `range` indicating its exact position in the source text |
| GT-04 | The parser stores raw date specifications (strings, duration strings, `after`/`until` references) without resolving them to concrete dates. Date arithmetic is a consumer responsibility |

### 13.2 Configuration Statements

| ID | Criteria |
|----|----------|
| GT-05 | `dateFormat <format>` sets the input date format; default is `YYYY-MM-DD`. The format string uses Day.js tokens (`YYYY`, `MM`, `DD`, `HH`, `mm`, `ss`, `X`, `x`, etc.) |
| GT-06 | `axisFormat <format>` sets the display date format for axis labels; default is `YYYY-MM-DD`. Uses D3 strftime tokens (`%Y`, `%m`, `%d`, `%H`, `%M`, etc.) |
| GT-07 | `tickInterval <value>` sets the x-axis tick spacing. Format: `<number><unit>` where unit is `millisecond`, `second`, `minute`, `hour`, `day`, `week`, or `month`. Example: `1day`, `2week` |
| GT-08 | `inclusiveEndDates` (no parameters) enables inclusive end date mode; explicit end dates have 1 day added |
| GT-09 | `topAxis` (no parameters) places the date axis at the top of the chart |
| GT-10 | `todayMarker <value>` configures the today marker. `off` hides it; a CSS style string (e.g., `stroke-width:5px,stroke:#0f0`) customizes it |
| GT-11 | `weekday <day>` sets the week start day for week-based tick intervals. Valid values: `monday` through `sunday`; default is `sunday` |
| GT-12 | `weekend <day>` sets when weekends start. Valid values: `friday` (Fri-Sat weekends) or `saturday` (Sat-Sun, default) |
| GT-13 | Gantt keywords are case-insensitive: `DateFormat`, `DATEFORMAT`, `dateFormat` are all valid |

### 13.3 Excludes and Includes

| ID | Criteria |
|----|----------|
| GT-14 | `excludes <values>` specifies dates or days to exclude from duration calculations; values are space or comma-separated |
| GT-15 | Exclude values may be: `weekends` (keyword), a day name (`monday` through `sunday`, case-insensitive), or a specific date string matching the `dateFormat` |
| GT-16 | `includes <values>` specifies dates or days to force-include; format matches excludes. Includes take precedence over excludes |
| GT-17 | Multiple `excludes` or `includes` statements **replace** (not accumulate) — the last statement wins. This matches Mermaid's `setExcludes`/`setIncludes` which assign rather than append. The parser stores only the final values |

### 13.4 Section Parsing

| ID | Criteria |
|----|----------|
| GT-18 | `section <name>` creates a `GanttSection`; all subsequent tasks belong to it until the next `section` |
| GT-19 | Section names may contain `<br>` tags for multi-line display; preserved as-is in the AST |
| GT-20 | Tasks before any `section` statement belong to an implicit default section with `name: ""` |

### 13.5 Task Parsing

| ID | Criteria |
|----|----------|
| GT-21 | Tasks are declared as `<taskName> : <metadata>` where `<taskName>` is text before the colon and `<metadata>` is everything after |
| GT-22 | Task metadata is comma-separated and parsed into: optional tags, optional task ID, start specification, and end specification |
| GT-23 | Tags must appear first in metadata if present. Valid tags: `done`, `active`, `crit`, `milestone`, `vert`. Multiple tags are comma-separated: `crit,done` |
| GT-24 | Tag `done` sets `tags.done = true`; `active` sets `tags.active = true`; `crit` sets `tags.crit = true`; `milestone` sets `tags.milestone = true`; `vert` sets `tags.vert = true` |
| GT-25 | If no task ID is provided, one is auto-generated as `task1`, `task2`, etc. |
| GT-26 | Task IDs are used for dependency references (`after`/`until`) and click bindings |

#### Task Metadata Patterns

| ID | Criteria |
|----|----------|
| GT-27 | One-item metadata: `<end>` — start defaults to previous task's end; end is a date or duration |
| GT-28 | Two-item metadata: `<start>, <end>` — explicit start and end (date, duration, `after`, or `until`) |
| GT-29 | Three-item metadata: `<id>, <start>, <end>` — explicit task ID, start, and end |
| GT-30 | Start spec `after <id1> [<id2> ...]` means "start after the latest end date of referenced tasks"; multiple IDs are space-separated |
| GT-31 | End spec `until <id1> [<id2> ...]` means "end at the earliest start date of referenced tasks"; multiple IDs are space-separated |
| GT-32 | Duration strings use the format `<number><unit>`: `d` (days), `w` (weeks), `h` (hours), `m` (minutes), `s` (seconds), `ms` (milliseconds), `M` (months), `y` (years). Decimal values allowed: `1.5d` |
| GT-33 | An explicit date string is parsed according to the `dateFormat` setting |
| GT-34 | Tags and metadata can be combined: `crit,active, taskId, after otherId, 5d` |

#### Task Edge Cases

| ID | Criteria |
|----|----------|
| GT-35 | A task referencing a non-existent ID in `after` or `until` does not produce an error at parse time; the raw reference is stored. Resolution is the consumer's responsibility |
| GT-36 | Forward references (a task referencing a later-defined task) are valid; multi-pass compilation resolves them |
| GT-37 | Milestone tasks (`milestone` tag) store duration in the AST like normal tasks; the rendering interpretation (display at midpoint) is a consumer concern |
| GT-38 | Vert tasks (`vert` tag) are stored as normal tasks in the AST; the vertical-line rendering is a consumer concern |
| GT-39 | An invalid duration string (e.g., `3dX`) is stored as-is; the parser does not validate duration format |

### 13.6 Click Statements

| ID | Criteria |
|----|----------|
| GT-40 | `click <taskId> href "<url>"` stores a URL binding for the task |
| GT-41 | `click <taskId> call <functionName>()` stores a callback binding with optional arguments |
| GT-42 | Click href and callback can be combined in either order on one statement |
| GT-43 | Click bindings are stored as AST metadata; execution is a consumer concern |

### 13.7 Error Handling

| ID | Criteria |
|----|----------|
| GT-44 | Unrecognized configuration statements produce a `syntaxError` diagnostic and are skipped |
| GT-45 | Invalid `tickInterval` format (e.g., `0day`, `abc`) produces a `syntaxError` diagnostic |
| GT-46 | Invalid `weekday` or `weekend` value produces a `syntaxError` diagnostic; the default is used |
| GT-47 | A task line with no `:` separator (bare text not matching any keyword) produces a `syntaxError` diagnostic |
| GT-48 | An empty gantt diagram (no tasks) is valid; produces `GanttDiagram(sections: [])` |

---


### 19.8 Gantt Test Cases

#### TC-GT-01: Minimal Gantt

```mermaid
gantt
    title Simple Project
    dateFormat YYYY-MM-DD
    section Planning
        Research :a1, 2024-01-01, 5d
        Design   :a2, after a1, 3d
```

**Expected AST:** `GanttDiagram(dateFormat: "YYYY-MM-DD", title: "Simple Project")`. Section "Planning" with 2 tasks. Task `a1` has startSpec `.date("2024-01-01")`, endSpec `.duration("5d")`. Task `a2` has startSpec `.after(["a1"])`, endSpec `.duration("3d")`.
**Expected Diagnostics:** None

---

#### TC-GT-02: Task Tags

```mermaid
gantt
    dateFormat YYYY-MM-DD
    section Work
        Done task   :done, t1, 2024-01-01, 2024-01-05
        Active task :active, t2, after t1, 3d
        Critical    :crit, t3, after t2, 2d
        Milestone   :milestone, m1, after t3, 0d
```

**Expected AST:** Four tasks with tags: `t1(done=true)`, `t2(active=true)`, `t3(crit=true)`, `m1(milestone=true)`.
**Expected Diagnostics:** None

---

#### TC-GT-03: Combined Tags

```mermaid
gantt
    dateFormat YYYY-MM-DD
    section Release
        Final review :crit,active, r1, 2024-03-01, 2d
        Ship         :crit,done,milestone, r2, after r1, 0d
```

**Expected AST:** Task `r1` tags: `crit=true, active=true`. Task `r2` tags: `crit=true, done=true, milestone=true`.
**Expected Diagnostics:** None

---

#### TC-GT-04: Excludes and Includes

```mermaid
gantt
    dateFormat YYYY-MM-DD
    excludes weekends
    excludes 2024-01-15
    includes 2024-01-13
    section Sprint
        Task1 :t1, 2024-01-08, 5d
```

**Expected AST:** `excludes: [.specificDate("2024-01-15")]` (second `excludes` replaces first per GT-17 last-wins), `includes: [.specificDate("2024-01-13")]`.
**Expected Diagnostics:** None

---

#### TC-GT-05: Configuration Statements

```mermaid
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
```

**Expected AST:** `dateFormat: "YYYY-MM-DD"`, `axisFormat: "%d/%m"`, `tickInterval: "1week"`, `inclusiveEndDates: true`, `topAxis: true`, `todayMarker: "off"`, `weekday: .monday`, `weekend: .friday`.
**Expected Diagnostics:** None

---

#### TC-GT-06: Multiple Dependencies (after)

```mermaid
gantt
    dateFormat YYYY-MM-DD
    Task A :a, 2024-01-01, 3d
    Task B :b, 2024-01-02, 4d
    Task C :c, after a b, 2d
```

**Expected AST:** Task `c` has startSpec `.after(["a", "b"])`, endSpec `.duration("2d")`. Consumer resolves to latest end of `a` and `b`.
**Expected Diagnostics:** None

---

#### TC-GT-07: Until Dependencies

```mermaid
gantt
    dateFormat YYYY-MM-DD
    Deadline :d1, 2024-02-01, 1d
    Prep     :p1, 2024-01-15, until d1
```

**Expected AST:** Task `p1` has startSpec `.date("2024-01-15")`, endSpec `.until(["d1"])`.
**Expected Diagnostics:** None

---

#### TC-GT-08: Duration Units

```mermaid
gantt
    dateFormat YYYY-MM-DD
    section Durations
        Hours   :h1, 2024-01-01, 4h
        Minutes :m1, after h1, 30m
        Weeks   :w1, after m1, 2w
```

**Expected AST:** Tasks with duration endSpecs: `"4h"`, `"30m"`, `"2w"`.
**Expected Diagnostics:** None

---

#### TC-GT-09: Auto-Generated IDs

```mermaid
gantt
    dateFormat YYYY-MM-DD
    Task A :2024-01-01, 3d
    Task B :after task1, 2d
```

**Expected AST:** First task auto-ID `"task1"`. Second task references `after task1`.
**Expected Diagnostics:** None

---

#### TC-GT-10: Empty Gantt

```mermaid
gantt
```

**Expected AST:** `GanttDiagram(dateFormat: "YYYY-MM-DD", sections: [])`.
**Expected Diagnostics:** None

---

#### TC-GT-11: Click Statements

```mermaid
gantt
    dateFormat YYYY-MM-DD
    Task A :a1, 2024-01-01, 3d
    click a1 href "https://example.com"
    click a1 call myFunction()
```

**Expected AST:** Task `a1` with click href and callback bindings.
**Expected Diagnostics:** None

---

#### TC-GT-12: Accessibility Statements

```mermaid
gantt
    accTitle: Project Schedule
    accDescr: Q1 sprint timeline
    dateFormat YYYY-MM-DD
    Task A :2024-01-01, 5d
```

**Expected AST:** `accessibilityTitle: "Project Schedule"`, `accessibilityDescription: "Q1 sprint timeline"`.
**Expected Diagnostics:** None

---

#### TC-GT-13: Multi-Section with Mixed Dependencies

```mermaid
gantt
    dateFormat YYYY-MM-DD
    section Phase 1
        Design  :des, 2024-01-01, 5d
        Build   :bld, after des, 10d
    section Phase 2
        Test    :tst, after bld, 5d
        Release :rel, crit,milestone, after tst, 0d
```

**Expected AST:** Two sections. Cross-section dependency: `tst` starts after `bld` (Phase 1). `rel` has tags `crit, milestone`.
**Expected Diagnostics:** None

---

#### TC-GT-14: Excludes Day Names

```mermaid
gantt
    dateFormat YYYY-MM-DD
    excludes friday, saturday, sunday
    section Work
        Sprint :2024-01-01, 10d
```

**Expected AST:** `excludes: [.dayOfWeek("friday"), .dayOfWeek("saturday"), .dayOfWeek("sunday")]`.
**Expected Diagnostics:** None

---

