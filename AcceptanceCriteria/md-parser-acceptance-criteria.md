# Acceptance Criteria — MarkdownParser

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Date:** 2026-03-31

---

## 1. API Behavior

| ID | Expected Behavior |
|----|-------------------|
| AC-API-001 | `parse(_ source:)` accepts a `String` and returns `[MarkdownBlock]` synchronously |
| AC-API-002 | `parseStream(_ source:)` accepts a `String` and returns an `AsyncStream<MarkdownBlock>` |
| AC-API-003 | Both `parse()` and `parseStream()` produce the same sequence of tokens for identical input |
| AC-API-004 | `parseStream()` yields each token individually as it is parsed, then finishes the stream |
| AC-API-005 | `MarkdownParser` can be instantiated with no arguments via `init()` |
| AC-API-006 | `parseInline(_ text:)` is publicly accessible and returns `[InlineContent]` for a given string |

---

## 2. Block-Level Parsing

### 2.1 Headings

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-001 | `# text` is parsed as a heading with level `1` |
| AC-BLK-002 | `## text` is parsed as a heading with level `2` |
| AC-BLK-003 | `### text` is parsed as a heading with level `3` |
| AC-BLK-004 | `#### text` is parsed as a heading with level `4` |
| AC-BLK-005 | `##### text` is parsed as a heading with level `5` |
| AC-BLK-006 | `###### text` is parsed as a heading with level `6` |
| AC-BLK-007 | Heading content is parsed for inline formatting (bold, italic, links, etc.) |
| AC-BLK-008 | Leading/trailing whitespace after `#` markers is trimmed from heading content. Trailing `#` characters (optionally preceded by spaces) are stripped from heading content per CommonMark §4.2. E.g., `## Title ##` produces heading content `Title`. |
| AC-BLK-009 | A line with more than 6 `#` characters is **not** parsed as a heading |
| AC-BLK-010 | `#` alone (no text after the space or at end of line) produces `.heading(level: 1, content: [])` |
| AC-BLK-061 | Empty heading — `#` alone produces `.heading(level: 1, content: [])`. `## ` (hash-hash-space) produces `.heading(level: 2, content: [])`. |
| AC-BLK-062 | Trailing hash stripping — `## Title ##` produces `.heading(level: 2, content: [.text("Title")])`. Trailing `#` characters preceded by whitespace are stripped. |

### 2.2 Paragraphs

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-011 | Plain text lines that do not match any other block element are parsed as a `paragraph` |
| AC-BLK-012 | Consecutive non-blank, non-block lines are merged into a single paragraph joined by spaces |
| AC-BLK-013 | Paragraph content is parsed for inline formatting |
| AC-BLK-014 | A paragraph ends when a blank line is encountered |
| AC-BLK-015 | A paragraph ends when a block-level element is encountered (heading, code fence, blockquote, list, horizontal rule) |

### 2.3 Fenced Code Blocks

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-016 | A line starting with `` ``` `` or `~~~` opens a fenced code block. Both backtick (`` ``` ``) and tilde (`~~~`) fences are supported. A backtick fence cannot be closed by a tilde fence and vice versa. |
| AC-BLK-017 | Text after the opening `` ``` `` or `~~~` is captured as the language identifier |
| AC-BLK-018 | If no language is specified after `` ``` ``, the language is `nil` |
| AC-BLK-019 | All lines between the opening and closing `` ``` `` are captured as raw code content |
| AC-BLK-020 | Code block content preserves original line content (no trimming of individual lines) |
| AC-BLK-021 | Code block lines are joined with `\n` separators |
| AC-BLK-022 | A closing `` ``` `` line terminates the code block |
| AC-BLK-023 | If no closing `` ``` `` is found, the code block consumes all remaining lines |
| AC-BLK-024 | Inline formatting is **not** applied inside code blocks |
| AC-BLK-065 | The `code` string in `.codeBlock` includes a trailing `\n` after the last line of content |

### 2.4 Blockquotes

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-025 | Lines starting with `>` are parsed as a `blockquote` |
| AC-BLK-026 | The `>` prefix and leading whitespace after it are stripped from blockquote content |
| AC-BLK-027 | Consecutive `>` lines are grouped into a single blockquote |
| AC-BLK-028 | Blockquote content is recursively parsed for nested block-level elements (headings, paragraphs, lists, etc.) |
| AC-BLK-029 | A blockquote ends when a line without the `>` prefix is encountered |

### 2.5 Unordered Lists

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-030 | Lines starting with `- ` (dash + space) are parsed as unordered list items |
| AC-BLK-031 | Lines starting with `* ` (asterisk + space) are parsed as unordered list items |
| AC-BLK-032 | Lines starting with `+ ` (plus + space) are parsed as unordered list items |
| AC-BLK-033 | Consecutive unordered list items are grouped into a single `unorderedList` token |
| AC-BLK-034 | The marker and following space are stripped; remaining text is the item content |
| AC-BLK-035 | List item content is parsed for inline formatting |
| AC-BLK-036 | An unordered list ends when a line is not a valid unordered item |

### 2.6 Ordered Lists

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-037 | Lines matching `<number>. <text>` are parsed as ordered list items. `<number>` consists of ASCII digits and fits an `Int`; any other line is paragraph text |
| AC-BLK-038 | Consecutive ordered list items are grouped into a single `orderedList` token |
| AC-BLK-039 | The number and `. ` prefix are stripped; remaining text is the item content |
| AC-BLK-040 | List item content is parsed for inline formatting |
| AC-BLK-041 | An ordered list ends when a line is not a valid ordered item |

### 2.7 Tables

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-042 | A line containing `|` followed by an alignment row on the next line starts a table |
| AC-BLK-043 | The first row is parsed as table header cells |
| AC-BLK-044 | The second row is parsed as the alignment row and determines column alignments |
| AC-BLK-045 | `:---` in an alignment cell indicates left alignment |
| AC-BLK-046 | `:---:` (or `::` after trimming dashes) in an alignment cell indicates center alignment |
| AC-BLK-047 | `---:` in an alignment cell indicates right alignment |
| AC-BLK-048 | `---` (no colons) in an alignment cell indicates no specific alignment (`.none`) |
| AC-BLK-049 | Subsequent rows containing `|` are parsed as body rows |
| AC-BLK-050 | Table parsing ends when a line without `|` is encountered |
| AC-BLK-051 | Cell content is trimmed of whitespace |
| AC-BLK-052 | Empty cells from leading/trailing `|` are filtered out |
| AC-BLK-053 | Cell content is parsed for inline formatting |
| AC-BLK-063 | Table detection requires at least two `|` characters — `The | operator` in a paragraph does NOT trigger table parsing. |
| AC-BLK-064 | Table with intentional empty cell — `| a | | c |` produces a row with three cells: `[.text("a")]`, `[]`, `[.text("c")]`. |

### 2.8 Horizontal Rules

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-054 | A line of 3 or more `-` characters (with optional spaces) is parsed as a `horizontalRule` |
| AC-BLK-055 | A line of 3 or more `*` characters (with optional spaces) is parsed as a `horizontalRule` |
| AC-BLK-056 | A line of 3 or more `_` characters (with optional spaces) is parsed as a `horizontalRule` |
| AC-BLK-057 | Spaces between rule characters are allowed (e.g., `- - -`) |
| AC-BLK-058 | Fewer than 3 characters do not produce a horizontal rule |

### 2.9 Blank Lines

| ID | Expected Behavior |
|----|-------------------|
| AC-BLK-059 | Empty or whitespace-only lines are parsed as a `.blank` token |

---

## 3. Inline Content Parsing

### 3.1 Plain Text

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-001 | Text without any special formatting markers is parsed as `.text` |

### 3.2 Bold

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-002 | Text wrapped in `**` is parsed as `.bold` with inner content |
| AC-INL-003 | Bold content is recursively parsed for nested inline elements |
| AC-INL-004 | Unclosed `**` is treated as literal text |

### 3.3 Italic

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-005 | Text wrapped in `*` is parsed as `.italic` with inner content |
| AC-INL-006 | Italic content is recursively parsed for nested inline elements |
| AC-INL-007 | Unclosed `*` is treated as literal text |

### 3.4 Bold + Italic

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-008 | Text wrapped in `***` is parsed as `.bold([.italic(...)])` (bold wrapping italic) |
| AC-INL-009 | Bold+italic content is recursively parsed for nested inline elements |

### 3.5 Strikethrough

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-010 | Text wrapped in `~~` is parsed as `.strikethrough` with inner content |
| AC-INL-011 | Strikethrough content is recursively parsed for nested inline elements |
| AC-INL-012 | Unclosed `~~` is treated as literal text |

### 3.6 Code Spans

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-013 | Text wrapped in single backtick `` ` `` is parsed as `.code` |
| AC-INL-014 | Multiple consecutive opening backticks require the same number of closing backticks |
| AC-INL-015 | Code span content is captured as raw text (no nested inline parsing) |
| AC-INL-016 | If no closing backtick sequence is found, the opening backticks are returned as literal text |

### 3.7 Links

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-017 | `[text](url)` is parsed as `.link` with text and url components |
| AC-INL-018 | Link text is recursively parsed for nested inline elements |
| AC-INL-019 | If `]` is missing, the `[` is treated as literal text |
| AC-INL-020 | If `(` does not follow `]`, the `[text]` is treated as literal text |
| AC-INL-021 | If `)` is missing after `(`, the link is treated as literal text |

### 3.8 Images

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-022 | `![alt](url)` is parsed as `.image` with alt text and url components |
| AC-INL-023 | Image alt text is recursively parsed for nested inline elements |
| AC-INL-024 | If the image syntax is malformed, `!` is treated as literal text |

### 3.9 Escape Characters

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-025 | A backslash `\` before a **CommonMark ASCII punctuation character** (`` !"#$%&'()*+,-./:;<=>?@[\]^_`{|}~ ``) causes that character to be treated as literal text. A backslash before a non-punctuation character is preserved literally (both the backslash and the character appear in the output). |
| AC-INL-026 | `\*` produces a literal `*` instead of starting italic |
| AC-INL-027 | `\\` produces a literal `\` |
| AC-INL-028 | A trailing backslash at end of input is ignored (no crash) |

### 3.10 Hard Line Breaks

| ID | Expected Behavior |
|----|-------------------|
| AC-INL-029 | Hard line break — Two trailing spaces before a newline within a paragraph produce `.hardBreak` in the inline content array. |
| AC-INL-030 | Backslash before newline — `\` at the end of a line within a paragraph produces `.hardBreak`. |

---

## 4. Edge Cases

| ID | Expected Behavior |
|----|-------------------|
| AC-EDG-001 | An empty string `""` input returns an empty array `[]` |
| AC-EDG-002 | Input with only blank lines returns only `.blank` tokens |
| AC-EDG-003 | Nested bold inside italic (e.g., `*text **bold** text*`) is correctly parsed |
| AC-EDG-004 | Nested italic inside bold (e.g., `**text *italic* text**`) is correctly parsed |
| AC-EDG-005 | A code fence without a closing fence consumes all remaining lines until end of input |
| AC-EDG-006 | A blockquote containing another blockquote (`> > nested`) is handled via recursive parsing |
| AC-EDG-007 | Inline code spans prevent interpretation of formatting markers inside them (e.g., `` `**not bold**` ``) |
| AC-EDG-008 | A single `#` with no following text IS a valid heading producing `.heading(level: 1, content: [])` |
| AC-EDG-009 | A horizontal rule pattern inside a code block is not treated as a horizontal rule |
| AC-EDG-010 | A table where subsequent rows have more or fewer columns than the header does not crash |
| AC-EDG-011 | Mixed unordered list markers (e.g., `-` then `*` then `+`) are grouped into the same list |
| AC-EDG-012 | Very long input with many lines does not cause a crash or infinite loop |
| AC-EDG-013 | Lines with only whitespace are treated as blank lines |
| AC-EDG-014 | Paragraph merging handles lines with varied leading/trailing whitespace |
| AC-EDG-015 | A link URL containing parentheses may be cut short at the first `)` |
| AC-EDG-016 | Setext heading ambiguity — `text\n---` produces `.paragraph([.text("text")])` followed by `.horizontalRule`. NOTE: This is INCORRECT per CommonMark (should be H2) but is expected behavior given AC-GAP-005. Documented as known limitation. |
| AC-EDG-017 | Nested bold inside bold — `**outer **inner** outer**` produces `.bold([.text("outer "), .bold([.text("inner")]), .text(" outer")])` or degrades to text if delimiter resolution fails. |
| AC-EDG-018 | Horizontal rule with mixed characters — `- * -` does NOT produce a horizontal rule (CommonMark requires a single character type). Falls through to paragraph. |
| AC-EDG-019 | Overlapping emphasis `*text **bold** text*` resolves to `.italic([.text("text "), .bold([.text("bold")]), .text(" text")])` |

---

## 5. Identified Gaps / Missing Features

| ID | Description | Impact |
|----|-------------|--------|
| AC-GAP-001 | **No nested list support** — Sub-items (indented list items) are not recognized; they may be parsed as paragraph text or skipped | Limits complex document structures |
| AC-GAP-002 | **No task/checkbox lists** — `- [ ]` and `- [x]` syntax is not recognized; items are treated as regular unordered list text | Cannot represent task lists |
| AC-GAP-003 | **No reference-style links** — `[text][ref]` and `[ref]: url` are not supported | Only inline links work |
| AC-GAP-004 | **No HTML pass-through** — Raw HTML tags in markdown are not preserved; they are treated as plain text | Cannot embed HTML |
| AC-GAP-005 | **No setext-style headings** — Headings via underlines (`===` / `---`) are not supported | Only ATX `#` headings work |
| AC-GAP-006 | **No footnotes** — `[^1]` footnote syntax is not recognized | Cannot represent footnotes |
| AC-GAP-007 | **No definition lists** — `term\n: definition` syntax is not supported | Cannot represent definition lists |
| AC-GAP-008 | **No autolinks** — Bare URLs and `<url>` angle-bracket links are not auto-detected | URLs must use `[text](url)` syntax |
| AC-GAP-009 | **`isOrderedItem` false positives** — The check `line.split(separator: ".", maxSplits: 1)` may match lines like `123.456` or sentences starting with a number followed by a period | May misclassify non-list content |
| AC-GAP-010 | **No underscore bold/italic** — `__bold__` and `_italic_` are not supported; only asterisk variants work | Limits formatting options |
| AC-GAP-011 | ~~**No line break support**~~ — **RESOLVED by AC-INL-029/AC-INL-030:** Hard line breaks (trailing double-space and backslash-newline) are now supported and produce `.hardBreak` in the inline content array. `<br>` tag support remains out of scope (HTML not parsed). | Gap partially closed |
| AC-GAP-012 | **No multi-line list items** — Continuation lines (indented under a list item) are not grouped with the parent item | List items are single-line only |
| AC-GAP-013 | **Loose alignment row detection** — alignment-row validation may accept rows that have at least one alignment-like cell among non-alignment content | May incorrectly trigger table parsing |
| AC-GAP-014 | **No indented code blocks** — 4-space or tab-indented code blocks are not recognized; only fenced (`` ``` ``) blocks are supported | Alternative code block syntax not available |

---

## 6. Data Model Reference

### MarkdownBlock (Block-Level)

| Case | Fields |
|------|--------|
| `heading` | `level: Int`, `content: [InlineContent]` |
| `paragraph` | `[InlineContent]` |
| `codeBlock` | `language: String?`, `code: String` |
| `blockquote` | `[MarkdownBlock]` |
| `unorderedList` | `[ListItem]` |
| `orderedList` | `[ListItem]` |
| `table` | `header: [TableCell]`, `alignments: [TableAlignment]`, `rows: [[TableCell]]` |
| `horizontalRule` | — |
| `blank` | — |

### ListItem

| Field | Type |
|-------|------|
| `content` | `[InlineContent]` |
| `startNumber` | `Int?` — Populated for `orderedList` items; `nil` for unordered |

### InlineContent

| Case | Fields |
|------|--------|
| `text` | `String` |
| `bold` | `[InlineContent]` |
| `italic` | `[InlineContent]` |
| `strikethrough` | `[InlineContent]` |
| `code` | `String` |
| `link` | `text: [InlineContent]`, `url: String` |
| `image` | `alt: [InlineContent]`, `url: String` |
| `hardBreak` | (no fields) — Per AC-INL-029/030: trailing double-space or backslash before newline |

---

## 7. File Reader

| ID | Expected Behavior |
|----|-------------------|
| AC-FR-001 | `parseFile(at url: URL) throws -> [MarkdownBlock]` reads a file and returns parsed blocks |
| AC-FR-002 | Non-existent file path throws `fileNotFound` error |
| AC-FR-003 | Valid UTF-8 file content is passed to `parse(_:)` after BOM stripping |
| AC-FR-004 | UTF-8 BOM (`EF BB BF`) is silently stripped; no BOM-containing `.text` token produced |
| AC-FR-005 | CRLF line endings are normalized to `\n` before parsing |
| AC-FR-006 | CR-only (`\r`) line endings are normalized to `\n` before parsing |
| AC-FR-007 | Invalid UTF-8 bytes throw `invalidEncoding` error; no partial result returned |
| AC-FR-008 | Empty (zero-byte) file returns empty token array `[]`, consistent with AC-EDG-001 |

## 8. Error Handling

> The Markdown parser never throws. All input produces best-effort output. This section documents graceful degradation contracts.

| ID | Expected Behavior |
|----|-------------------|
| AC-ERR-001 | `parse(_:)` and `parseStream(_:)` never throw and never return nil; all input produces valid `[MarkdownBlock]` |
| AC-ERR-002 | Unclosed inline delimiter (`**`, `*`, `~~`, `` ` ``) produces `.text` containing the raw delimiter characters |
| AC-ERR-003 | Any unmatched line becomes a paragraph line; no line is silently discarded |
| AC-ERR-004 | A fence opened with N backticks is not closed by fewer than N backticks; the shorter fence is raw code content |
| AC-ERR-005 | Unclosed code fence consumes all remaining lines to EOF as a single `.codeBlock` token |
| AC-ERR-006 | Malformed link `[text]` not followed by `(url)` produces `.text` nodes with raw brackets |
| AC-ERR-007 | Malformed image `![alt]` not followed by `(url)` produces `.text` nodes for `!` and brackets |
| AC-ERR-008 | Trailing backslash at EOF is silently ignored; no crash or extra token |
| AC-ERR-009 | Table row with more cells than header does not crash; extra cells truncated or given `.none` alignment |
| AC-ERR-010 | Deeply nested blockquotes (8+ levels) do not cause stack overflow. Past the 384 KB of stack a parse may use, the rest of a quote or link is kept as plain text |

## 9. Integration & End-to-End

### Integration

| ID | Expected Behavior |
|----|-------------------|
| AC-INT-001 | Fixture `simple_heading.md` (H1-H6) returns exactly six `.heading` tokens with correct levels |
| AC-INT-002 | Fixture `mixed_blocks.md` (all block types) returns tokens of all eight block types in correct order |
| AC-INT-003 | Fixture `inline_formatting.md` (all inline types) produces correct `InlineContent` tree per paragraph |
| AC-INT-004 | Fixture `nested_blockquote.md` returns `.blockquote` containing `.heading` and nested `.blockquote` |
| AC-INT-005 | `parseFile(at:)` and `parse(_:)` on same content produce identical token arrays |
| AC-INT-006 | `parseFile(at:)` on non-existent path throws `fileNotFound` |
| AC-INT-007 | Fixture `table_alignments.md` returns correct `TableAlignment` values for each column |

### End-to-End

| ID | Expected Behavior |
|----|-------------------|
| AC-E2E-001 | `parse(_:)` and `parseStream(_:)` produce element-for-element equal token arrays for all fixtures |
| AC-E2E-002 | CommonMark subset document parses with each block element in source order |
| AC-E2E-003 | Real-world README.md (200+ lines, all supported types) parses without crash, completes in under 100ms |
| AC-E2E-004 | 1,000-line alternating headings/paragraphs produces 1,000 non-blank tokens without memory issues |
| AC-E2E-005 | `parseStream` yields tokens incrementally; first token arrives before last line is processed |
| AC-E2E-006 | Malformed input always produces non-empty token array; at least as many tokens as non-blank lines |

## 10. Performance

| ID | Expected Behavior |
|----|-------------------|
| AC-PERF-001 | `parse(_:)` on 100-line input completes in under 5ms on Apple M-series (release build) |
| AC-PERF-002 | `parse(_:)` on 1,000-line input completes in under 50ms |
| AC-PERF-003 | `parse(_:)` on 10,000-line input completes in under 500ms |
| AC-PERF-004 | Peak memory is proportional to input size; 10,000-line doc allocates no more than 50MB |
| AC-PERF-005 | Inline parsing scales linearly; 10,000-char paragraph with nested formatting causes no exponential backtracking |
| AC-PERF-006 | 50-level nested blockquotes parse without stack overflow |
| AC-PERF-007 | `parseStream(_:)` yields cooperatively (`Task.yield()` or equivalent) at least once per block token |
| AC-PERF-008 | Concurrent `parse(_:)` calls on separate instances complete without data races or contention |
| AC-PERF-009 | Twice the text takes about twice the time, whatever stands in it: also many signs that open a span without an end, a long row of one sign, or links in links. 64 KB take less than 0.2 seconds (release build) |

---

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above.

### 1. Corrections

- **AC-BLK-010 (Heading without text):** CORRECTED — `#` alone (or `## ` with only trailing spaces) IS a valid heading per CommonMark §4.2, producing `heading(level: N, content: [])` with empty content array. The original criterion stating "not parsed as a heading" is WRONG. AC-EDG-008 is also corrected accordingly.
- **AC-EDG-011 (Mixed list markers):** FLAGGED AS DELIBERATE DEVIATION — Grouping `-`, `*`, and `+` items into a single unordered list is a deliberate simplification that deviates from CommonMark §5.3, which requires different bullet markers to start separate lists. This is an intentional design choice for parser simplicity, not a spec-conformant edge case.
- **AC-BLK-052 (Table empty cell filtering):** CORRECTED — Only filter empty strings that result from splitting around the OUTERMOST leading/trailing `|` delimiters. Do NOT filter all empty cells. `| a | | c |` must produce three cells: `"a"`, `""`, `"c"`. The empty middle cell is intentional content.
- **AC-INL-025 (Escape characters):** CORRECTED — Backslash escaping applies ONLY to CommonMark ASCII punctuation characters: `` !"#$%&'()*+,-./:;<=>?@[\]^_`{|}~ ``. For non-punctuation characters (e.g., `\a`), the backslash is PRESERVED: `\a` → `.text("\\a")`. The original "any character" wording was incorrect per CommonMark §6.1.
- **AC-GAP-010 (Underscore bold/italic):** ELEVATED from "acceptable gap" to "CommonMark compliance gap." `__bold__` and `_italic_` are Core CommonMark constructs, not extensions. This is a TODO item, not a deferrable feature.
- **AC-GAP-005 (Setext headings):** ADD KNOWN AMBIGUITY WARNING — When setext headings are not supported, the input `text\n---` will be parsed as a paragraph followed by a horizontal rule, which is INCORRECT per CommonMark (should be an H2 heading). Document this as a known incorrect behavior.
- **AC-GAP-008 (Autolinks):** Clarify that `<https://example.com>` angle-bracket autolinks are CommonMark core (§6.7), not just a GFM extension. This is a core compliance gap.
- **AC-BLK-008 (Trailing hash stripping):** ADD — CommonMark ATX headings allow trailing `#` sequences: `## Title ##` should produce heading "Title" with trailing `##` stripped. Add criterion: "Trailing sequences of `#` preceded by whitespace are stripped from heading content."
- **AC-GAP-009 (Ordered list false positive):** Clarify that the detection regex MUST require a space after the period: `^\d+\. ` (number, period, SPACE). Without the trailing space requirement, `2. Some sentence` triggers false positives.

### 2. Missing Definitions

```swift
/// List item struct
public struct ListItem: Sendable, Equatable {
    public let content: [InlineContent]
    public let startNumber: Int?  // Populated for orderedList items; nil for unordered
    // Future: public var children: [ListItem] for nested list support
}

/// Table cell struct
public struct TableCell: Sendable, Equatable {
    public let content: [InlineContent]
}

/// Table column alignment
public enum TableAlignment: Sendable, Equatable {
    case left      // :--- or ---
    case center    // :---:
    case right     // ---:
    case none      // unspecified (treated as left by default)
}

/// Updated InlineContent with hardBreak case
/// Note: Cases containing [InlineContent] MUST be declared `indirect`
public indirect enum InlineContent: Sendable, Equatable {
    case text(String)
    case bold([InlineContent])
    case italic([InlineContent])
    case strikethrough([InlineContent])
    case code(String)
    case link(text: [InlineContent], url: String)
    case image(alt: [InlineContent], url: String)
    case hardBreak  // Trailing two-space or backslash-newline
}

/// Note: MarkdownBlock is also recursive via blockquote
/// and MUST use `indirect` for that case:
///   indirect case blockquote([MarkdownBlock])
```

### 3. Clarifications

**Parser Design Philosophy — No Errors:**
The Markdown parser NEVER throws. All input produces best-effort output. There is no error type, no diagnostics array, no failure mode. Malformed or ambiguous input degrades gracefully to `.text` nodes containing the raw source characters.

**Global Fallback Rule:**
Any unmatched or unclosed inline delimiter produces a `.text` node containing the raw delimiter characters. For example, `**unclosed bold` produces `[.text("**unclosed bold")]`. This applies uniformly to `**`, `*`, `~~`, and `` ` ``.

**Block-Level Catch-All:**
Any line that does not match a heading, list item, blockquote prefix, code fence, table row, horizontal rule, or blank line is treated as a paragraph line (AC-BLK-011). This is the default/fallback block type.

**Paragraph Interruption:**
Any block-level element can interrupt a paragraph. This is a simplification of CommonMark's nuanced interruption rules and may produce non-conformant output for edge cases (e.g., a numbered sentence following inline paragraph text).

**parseStream Behavior:**
`parseStream` yields COMPLETE block-level tokens. A fenced code block spanning multiple lines yields a single `.codeBlock` token after the closing fence is parsed (or at end of input if unclosed). The stream does NOT yield partial or line-level fragments. Implementations SHOULD call `Task.yield()` periodically in the continuation to allow cooperative scheduling on the main actor.

**Fenced Code Block Fence Matching:**
The opening fence determines the minimum closing fence length. A closing fence must have AT LEAST as many fence characters as the opening fence. ```` ```` ```` (4 backticks) does NOT close a block opened with `` ``` `` (3 backticks). Tilde fences (`~~~`) ARE supported (per RQ-3 and AC-BLK-016). A backtick fence cannot be closed by a tilde fence and vice versa.

**Code Block Content Trailing Newline:**
The `code` string in `.codeBlock` includes a trailing `\n` after the last line of content, matching CommonMark's canonical rendering.

**Table Detection Guard:**
A line is considered a potential table row only if it contains at least TWO `|` characters outside of backtick-delimited code spans. A single `|` in prose (e.g., "The | operator") does NOT trigger table parsing.

**Link/Image URL — No Validation:**
URL content in `.link` and `.image` is treated as an opaque string. No URL validation is performed. Malformed URLs are silently accepted.

**Bold+Italic Nesting:**
`***text***` produces `.bold([.italic([.text("text")])])`. This is a fixed convention — bold always wraps italic for triple-asterisk sequences. Five or more asterisks (e.g., `*****text*****`) are treated as bold+italic with excess asterisks as literal `.text` content.

### 4. New Criteria

**AC-BLK-061:** Empty heading — `#` alone produces `.heading(level: 1, content: [])`. `## ` (hash-hash-space) produces `.heading(level: 2, content: [])`.

**AC-BLK-062:** Trailing hash stripping — `## Title ##` produces `.heading(level: 2, content: [.text("Title")])`. Trailing `#` characters preceded by whitespace are stripped.

**AC-BLK-063:** Table detection requires at least two `|` characters — `The | operator` in a paragraph does NOT trigger table parsing.

**AC-BLK-064:** Table with intentional empty cell — `| a | | c |` produces a row with three cells: `[.text("a")]`, `[]`, `[.text("c")]`.

**AC-INL-029:** Hard line break — Two trailing spaces before a newline within a paragraph produce `.hardBreak` in the inline content array.

**AC-INL-030:** Backslash before newline — `\` at the end of a line within a paragraph produces `.hardBreak`.

**AC-EDG-016:** Setext heading ambiguity — `text\n---` produces `.paragraph([.text("text")])` followed by `.horizontalRule`. NOTE: This is INCORRECT per CommonMark (should be H2) but is expected behavior given AC-GAP-005. Documented as known limitation.

**AC-EDG-017:** Nested bold inside bold — `**outer **inner** outer**` produces `.bold([.text("outer "), .bold([.text("inner")]), .text(" outer")])` or degrades to text if delimiter resolution fails.

**AC-EDG-018:** Horizontal rule with mixed characters — `- * -` does NOT produce a horizontal rule (CommonMark requires a single character type). Falls through to paragraph.

### 5. Resolved Questions

**RQ-1: Should `ListItem` carry a `startNumber: Int?` for ordered lists?**
**Decision:** Yes. Add `startNumber: Int?` to `ListItem`, populated only for `orderedList` items (nil for unordered). The number is already parsed to strip the prefix — discarding it is lossy. A list beginning with `3. item` that renders as "1. item" is a fidelity bug. Zero additional parsing complexity.

**RQ-2: Should `.blank` tokens be suppressed by default?**
**Decision:** No. `.blank` tokens are emitted unconditionally with no configuration flag. They convey visual separation (paragraph spacing, section breaks) needed by rendering pipelines generating PDFs or attributed strings. A configuration flag would risk breaking AC-API-003 (sync/stream consistency). Consumers can filter with a one-liner: `.filter { $0 != .blank }`.

**RQ-3: Should the parser support tilde fences (`~~~`)?**
**Decision:** Yes. Tilde fences are CommonMark core (§4.5), not a GFM extension. A backtick fence cannot be closed by a tilde fence and vice versa. Minimal implementation delta (one additional `hasPrefix` branch). Solves the real problem of embedding backtick-containing code (Swift, shell, markdown-in-markdown).

**RQ-4: Should blockquote lazy continuation lines be supported?**
**Decision:** No. Lazy continuation is incompatible with the single-pass streaming architecture — a yielded `.paragraph` token cannot be retroactively merged into a blockquote. CommonMark §5.1 permits lazy continuation but treats it as an optional relaxation. This remains a documented limitation alongside AC-GAP-005 (setext headings).

**RQ-5: Should a `Document` wrapper type be added?**
**Decision:** Defer to v2. `parse()` continues to return `[MarkdownBlock]` per AC-API-001/002. Design the `Document` type now as the planned v2 return type. Optionally add `public typealias Document = [MarkdownBlock]` as a zero-cost forward-compatibility hedge.

**RQ-6: Should the parser emit `.softBreak` inline nodes?**
**Decision:** No. Space-joining per AC-BLK-012 is correct for rendering consumers. `.hardBreak` was added because trailing-two-space carries explicit authorial intent; soft breaks do not. Adding `.softBreak` would break all downstream exhaustive `switch` statements on `InlineContent` for no visual rendering benefit.

**RQ-7: What is the exact token tree for `*text **bold** text*`?**
**Decision:** `.italic([.text("text "), .bold([.text("bold")]), .text(" text")])`. The outer `*` determines the outer wrapper (italic); the inner `**` forms a nested bold node. This is consistent with AC-INL-003, AC-INL-006, AC-EDG-003, and the bold+italic nesting convention. Canonize as a new criterion (AC-EDG-019).
