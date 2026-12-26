# Mermaid Timeline Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 12. Timeline Parsing

### 12.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `TimelineDiagram` | `direction: TimelineDirection`, `title: String?`, `sections: [TimelineSection]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `TimelineSection` | `name: String`, `periods: [TimelinePeriod]`, `range: SourceRange` | Named section grouping periods |
| `TimelinePeriod` | `name: String`, `events: [TimelineEvent]`, `range: SourceRange` | Time period with associated events |
| `TimelineEvent` | `text: String`, `range: SourceRange` | One event of a period |
| `TimelineDirection` | enum: `.leftToRight` (LR, default), `.topDown` (TD) | Layout direction |

| ID | Criteria |
|----|----------|
| TL-01 | The timeline parser produces a `TimelineDiagram` root node containing all sections, periods, events, and metadata |
| TL-02 | All timeline AST types conform to `Sendable`, `Equatable`, and `Codable` |
| TL-03 | Every AST node carries a `range` indicating its exact position in the source text |

### 12.2 Declaration and Direction

| ID | Criteria |
|----|----------|
| TL-04 | `timeline` on its own line declares a timeline diagram with default direction `.leftToRight` |
| TL-05 | `timeline LR` declares a timeline diagram with direction `.leftToRight` |
| TL-06 | `timeline TD` declares a timeline diagram with direction `.topDown` (vertical layout) |
| TL-07 | Timeline keywords are case-insensitive: `Timeline`, `TIMELINE`, `timeline` are all valid |

### 12.3 Title and Accessibility

| ID | Criteria |
|----|----------|
| TL-08 | `title <text>` sets the diagram title; the text extends from after `title ` to end of line |
| TL-09 | The title is stored in `TimelineDiagram.title` as a `String?`; if no `title` statement is present, the field is `nil` |
| TL-10 | Title text may contain special characters including semicolons, hashes, and Unicode |
| TL-39 | `accTitle: <text>`, `accDescr: <text>` and `accDescr { … }` are read as in the other diagrams (GP-42 to GP-44). The lines between the braces are text, not periods, events or sections. Without a `}` they reach to the end, and an `unclosedBlock` error says so |

### 12.4 Section Parsing

| ID | Criteria |
|----|----------|
| TL-11 | `section <name>` creates a `TimelineSection` with the given name; the name extends from after `section ` to end of line |
| TL-12 | Section names may not contain colons (`:` is reserved for event delimiters); colons in section names are not parsed |
| TL-13 | Multiple sections are supported; each `section` statement begins a new section scope |
| TL-14 | All periods and events following a `section` statement belong to that section until the next `section` or end of input. A `title`, `accTitle` or `accDescr` between them does not end the section |
| TL-15 | Section names may contain `<br>` tags for line breaks in rendered output; these are preserved as-is in the AST |

### 12.5 Period Parsing

| ID | Criteria |
|----|----------|
| TL-16 | A period (time point) is any non-blank line that does not start with `:`, `#`, `%%`, or a keyword (`section`, `title`, `accTitle`, `accDescr`); the full line text becomes the period name |
| TL-17 | Periods are added to the most recently declared section; if no section has been declared, they belong to an implicit default section with an empty name |
| TL-18 | Period names are trimmed of leading and trailing whitespace |
| TL-19 | Period names may contain special characters, hyphens, digits, and Unicode text |

### 12.6 Event Parsing

| ID | Criteria |
|----|----------|
| TL-20 | Events are delimited by `: ` (colon followed by space) and are associated with the most recently declared period. Quotes do not change that: `5.25" disk : 3.5" disk` are two events |
| TL-21 | Multiple events on the same line as a period: `2004 : Facebook : Google : Twitter` produces period `"2004"` with events `["Facebook", "Google", "Twitter"]` |
| TL-22 | Continuation events on subsequent lines start with `: `: a line beginning with `: event text` appends the event to the current period. It can have several events, as in TL-21 |
| TL-23 | Events are trimmed of leading and trailing whitespace |
| TL-24 | Event text may contain `<br>` tags for line breaks; these are preserved as-is in the AST |
| TL-25 | Event text may contain markdown links: `[text](url)` is preserved as-is |
| TL-26 | Colons within event text are allowed if not followed by a space; `http://example.com` within event text does not split into multiple events |
| TL-27 | A period with no events (bare period name, no colon) is valid; `events` is an empty array |

#### Event Edge Cases

| ID | Criteria |
|----|----------|
| TL-28 | An event line (`: text`) before any period has been declared produces a `syntaxError` diagnostic ("Event has no associated period") |
| TL-29 | Very long event text (>500 characters) is accepted without truncation; text length limits are a rendering concern |
| TL-30 | Empty event text (`: ` with nothing after) is **not valid** — the Mermaid jison grammar requires at least one character after `: ` (the event regex uses `+` quantifier). It produces a `syntaxError` diagnostic, also at the end of a line; the period and the other events of the line are kept |
| TL-41 | A `:` without a space behind it begins no event. Mermaid allows it only inside of an event (TL-26), so elsewhere it produces a `syntaxError` diagnostic: in the name of a period (`12:30 : lunch`, `2004:x`), which keeps it, and at the beginning of a line (`:x`), which is skipped |
| TL-40 | The time for the events of one period grows with their number, not with its square (PP-02) |

### 12.7 Comment Handling

| ID | Criteria |
|----|----------|
| TL-31 | `%%` begins a line comment (standard Mermaid comment syntax) |
| TL-32 | A line that begins with `#` is a comment (timeline-specific), also if a color could begin there, as in `#added later` |
| TL-33 | `%%{` is a directive opening, not a comment (standard Mermaid behavior) |
| TL-34 | Comments do not produce AST nodes and are skipped during parsing |

### 12.8 Sections Without Explicit Declaration

| ID | Criteria |
|----|----------|
| TL-35 | If no `section` statement appears before the first period, all periods belong to an implicit default section with `name: ""` (empty string) |
| TL-36 | Periods from the implicit default section are stored in a `TimelineSection` with empty name at index 0 of the `sections` array |

### 12.9 Error Handling

| ID | Criteria |
|----|----------|
| TL-37 | Unrecognized lines in timeline mode that do not match any statement pattern produce a `syntaxError` diagnostic and are skipped |
| TL-38 | An empty timeline (no sections, periods, or events) is valid; produces `TimelineDiagram(sections: [])` |

---


### 12.10 Timeline Test Cases

#### TC-TL-01: Minimal Timeline

```mermaid
timeline
    2020 : Event A
    2021 : Event B
```

**Expected AST:** `TimelineDiagram(direction: .leftToRight)`. One implicit default section (empty name) with two periods: `"2020"` (events: `["Event A"]`) and `"2021"` (events: `["Event B"]`).
**Expected Diagnostics:** None

---

#### TC-TL-02: Timeline with Sections

```mermaid
timeline
    title History
    section Ancient
        1000 BC : Writing invented
        500 BC : Philosophy
    section Modern
        1900 : Radio
        2000 : Internet
```

**Expected AST:** `title: "History"`. Two sections: `"Ancient"` (2 periods) and `"Modern"` (2 periods). Each period has one event.
**Expected Diagnostics:** None

---

#### TC-TL-03: Multiple Events per Period

```mermaid
timeline
    2004 : Facebook : Google : LinkedIn
```

**Expected AST:** One period `"2004"` with `events: ["Facebook", "Google", "LinkedIn"]`.
**Expected Diagnostics:** None

---

#### TC-TL-04: Multi-line Events (Continuation)

```mermaid
timeline
    2004 : Facebook : Google
         : LinkedIn
         : Twitter
```

**Expected AST:** One period `"2004"` with `events: ["Facebook", "Google", "LinkedIn", "Twitter"]`.
**Expected Diagnostics:** None

---

#### TC-TL-05: Direction Variant (TD)

```mermaid
timeline TD
    2020 : Event A
```

**Expected AST:** `TimelineDiagram(direction: .topDown)`. One period, one event.
**Expected Diagnostics:** None

---

#### TC-TL-06: Events with HTML Line Breaks

```mermaid
timeline
    section Industrial Era
        1760 : Steam engine<br>Water power
        1850 : Telegraph : Railroad expansion
```

**Expected AST:** Section `"Industrial Era"`. Period `"1760"` with event `"Steam engine<br>Water power"` (preserved as-is). Period `"1850"` with 2 events.
**Expected Diagnostics:** None

---

#### TC-TL-07: Period with No Events

```mermaid
timeline
    section Empty
        2020
        2021 : Something happened
```

**Expected AST:** Section `"Empty"`. Period `"2020"` with `events: []`. Period `"2021"` with one event.
**Expected Diagnostics:** None

---

#### TC-TL-08: Empty Timeline

```mermaid
timeline
```

**Expected AST:** `TimelineDiagram(direction: .leftToRight, sections: [])`.
**Expected Diagnostics:** None

---

#### TC-TL-09: Special Characters in Text

```mermaid
timeline
    title ;my;title;
    section 17th-20th century
        Britain's oldest house : Built in Orkney, Scotland
```

**Expected AST:** Title `";my;title;"`. Section `"17th-20th century"`. Period with apostrophe in name, one event.
**Expected Diagnostics:** None

---

#### TC-TL-10: Accessibility Statements

```mermaid
timeline
    accTitle: Technology Timeline
    accDescr: Major milestones in tech
    2000 : Y2K
```

**Expected AST:** `accessibilityTitle: "Technology Timeline"`, `accessibilityDescription: "Major milestones in tech"`. One period.
**Expected Diagnostics:** None

---

#### TC-TL-11: Complex Multi-Section with Many Events

```mermaid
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
```

**Expected AST:** Two sections. "Research" has 2 periods (3 events and 2 events). "Launch" has 2 periods (2 events and 3 events).
**Expected Diagnostics:** None

---

#### TC-TL-12: Section Name with Line Break

```mermaid
timeline
    section 2023 Q1 <br> Release
        Jan : Feature A
```

**Expected AST:** Section name `"2023 Q1 <br> Release"` (preserved as-is). One period, one event.
**Expected Diagnostics:** None

---

#### TC-TL-13: Statements inside of a Section

```mermaid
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
```

**Expected AST:** `title: "Product Lifecycle"`, `accessibilityDescription: "From the first idea : to the prototype\nsection by section"`. One section with the periods `"2020"` (1 event) and `"2021"` (2 events).
**Expected Diagnostics:** None

---
