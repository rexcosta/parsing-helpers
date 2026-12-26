# Mermaid Core — Acceptance Criteria

**Platform:** macOS 26+ / iOS 26+
**Technology:** Swift (native)
**Version:** v1.0
**Scope:** Cross-cutting lexer, parser router, frontmatter/directives, accessibility, styling types, error handling, file reader, performance
**Diagram Types:** Flowchart, Sequence, Class, State, ER, Gitgraph, Timeline, Gantt

> **Note:** Diagram-specific parsing rules and test cases are in separate files: `mermaid-{flowchart,sequence,class,state,er,gitgraph,timeline,gantt}-acceptance-criteria.md`

---

## 1. Overview

This document defines the acceptance criteria for a standalone Swift Package that lexes and parses Mermaid diagram syntax into typed Abstract Syntax Trees (ASTs). The package is independent — it has no rendering, layout, export, or UI concerns. Its output is consumed by downstream systems such as renderers, linters, code generators, analyzers, or documentation tools.

### Pipeline

```
Raw Mermaid Text
       │
       ▼
  ┌─────────┐
  │  Lexer   │── tokenize(_:) ──▶ [MermaidToken]
  └─────────┘
       │
       ▼
  ┌─────────┐
  │  Parser  │── parse(_:) ──▶ MermaidParseResult
  └─────────┘                    │
                                 ├── Typed AST (diagram-specific)
                                 ├── [Diagnostic]
                                 └── isValid: Bool
```

### Diagram Types in Scope

| Diagram Type | Declaration Keyword(s) |
|---|---|
| Flowchart | `flowchart`, `graph` |
| Sequence Diagram | `sequenceDiagram` |
| Class Diagram | `classDiagram`, `classDiagram-v2` |
| State Diagram | `stateDiagram-v2`, `stateDiagram` |
| ER Diagram | `erDiagram` |
| Gitgraph | `gitGraph` |
| Timeline | `timeline` |
| Gantt | `gantt` |

### Out of Scope

The following concerns are explicitly **not** covered by this package:

- Visual rendering and drawing primitives
- Graph layout and node positioning
- SwiftUI views or any UI framework dependency
- Export to image formats (PNG, PDF, SVG)
- Theming and visual styling application
- Gesture handling, accessibility rendering, or interaction

| ID | Criteria |
|----|----------|
| OV-01 | The package accepts raw Mermaid text as input and produces a typed AST as output |
| OV-02 | The package exposes two distinct public stages: a Lexer (text → tokens) and a Parser (text or tokens → AST) |
| OV-03 | The package supports all eight diagram types listed in the scope table |
| OV-04 | The package has no rendering, layout, UI, or export functionality |
| OV-05 | The package produces structured diagnostics (errors, warnings, info) alongside the AST for invalid or deprecated input |

---

## 2. Package & Distribution

| ID | Criteria |
|----|----------|
| PK-01 | The package is distributable via Swift Package Manager with a standard `Package.swift` manifest |
| PK-02 | The package supports macOS 26+ and iOS 26+ as minimum deployment targets |
| PK-03 | The package has zero third-party dependencies; all lexing and parsing logic is self-contained using Swift standard library only |
| PK-04 | The package compiles with no warnings under strict concurrency checking (`-strict-concurrency=complete`) |
| PK-05 | The package exposes three logical module areas: Lexer API, Parser API, and AST types; all are importable via a single `import MermaidParser` statement |
| PK-06 | Internal implementation types use `internal` or `private` access; only explicitly public API types are exposed |
| PK-07 | All public types conform to `Sendable` |
| PK-08 | All public AST types conform to `Equatable` and `Codable` |
| PK-09 | All public AST types are value types (structs or enums), not reference types |
| PK-10 | The package provides no `@MainActor`-isolated APIs; all public APIs are callable from any actor or isolation domain |

---

## 3. Public API Surface

### 3.1 Lexer API

| ID | Criteria |
|----|----------|
| API-01 | The package exposes a `MermaidLexer` type with a `tokenize(_: String) -> [MermaidToken]` method that converts raw Mermaid text into an ordered array of tokens |
| API-02 | The lexer also provides a lazy/streaming variant `tokenize(_: String) -> MermaidTokenSequence` that yields tokens on demand without materializing the full array |
| API-03 | The lexer is stateless between calls; each invocation of `tokenize` is independent |
| API-04 | The lexer is safe to use from any actor; `MermaidLexer` conforms to `Sendable` |

### 3.2 Parser API

| ID | Criteria |
|----|----------|
| API-05 | The package exposes a `MermaidParser` type with a synchronous `parse(_: String) -> MermaidParseResult` method |
| API-06 | The parser also provides an async variant `parse(_: String) async throws -> MermaidParseResult` that supports cooperative cancellation via Swift concurrency |
| API-07 | The parser accepts raw Mermaid text (it invokes the lexer internally); a separate overload `parse(tokens: [MermaidToken]) -> MermaidParseResult` accepts pre-lexed tokens |
| API-08 | The parser is stateless between calls; each invocation of `parse` is independent |
| API-09 | The parser is safe to use from any actor; `MermaidParser` conforms to `Sendable` |

### 3.3 MermaidParseResult

| ID | Criteria |
|----|----------|
| API-10 | `MermaidParseResult` is a public struct containing: the typed diagram AST, the tokens, the diagnostics, and a validity flag |
| API-11 | The diagram AST is exposed as a `Diagram` enum with cases for each diagram type: `.flowchart(FlowchartDiagram)`, `.sequence(SequenceDiagram)`, `.classDiagram(ClassDiagramAST)`, `.state(StateDiagram)`, `.erDiagram(ERDiagram)`, `.gitgraph(GitgraphDiagram)`, `.timeline(TimelineDiagram)`, `.gantt(GanttDiagram)` |
| API-12 | `MermaidParseResult.isValid` is `true` only when there are zero diagnostics with severity `.error` |
| API-13 | `MermaidParseResult.diagnostics` contains all collected diagnostics (errors, warnings, info) in source order |
| API-14 | `MermaidParseResult` conforms to `Sendable`, `Equatable`, and `Codable` |
| API-15 | When parsing fails fatally (unknown diagram type, empty input), the `MermaidParseResult.diagram` property is `nil` and `isValid` is `false` |

### 3.4 MermaidToken

| ID | Criteria |
|----|----------|
| API-16 | `MermaidToken` is a public struct with fields: `kind: MermaidTokenKind`, `lexeme: String`, `range: SourceRange` |
| API-17 | `MermaidTokenKind` is a public enum containing all token types produced by the lexer (see Section 4) |
| API-18 | `MermaidToken` conforms to `Sendable`, `Equatable`, and `Codable` |
| API-19 | `MermaidToken.lexeme` contains the exact source text that produced the token, preserving original casing and whitespace within the lexeme |

### 3.5 Diagnostic

| ID | Criteria |
|----|----------|
| API-20 | `Diagnostic` is a public struct with fields: `severity: Severity`, `message: String`, `range: SourceRange`, `code: String?` (machine-readable, from `MermaidDiagnosticCode` enum), `sourceLineContent: String` (convenience), `fixSuggestion: String?` (convenience) |
| API-21 | `Severity` uses ParserCore's 3-case enum: `.error`, `.warning`, `.info`; former `fatal` cases are now `.error` with AST set to `nil` |
| API-22 | `MermaidDiagnosticCode` is a parser-local enum with cases: `unknownDiagramType`, `emptyInput`, `unexpectedToken`, `expectedToken`, `duplicateNodeId`, `undefinedNodeReference`, `duplicateParticipant`, `invalidArrowType`, `unclosedBlock`, `invalidNesting`, `depthLimitExceeded`, `deprecatedSyntax`, `invalidDirection`, `unknownToken`, `fatalError`, `syntaxError`, `semanticError`, `unsupportedDiagram` (from MermaidRenderer) — converted to `String` for the `code` field |
| API-23 | `Diagnostic` conforms to `Sendable`, `Equatable`, and `Codable` |

### 3.6 Source Position Types

| ID | Criteria |
|----|----------|
| API-24 | `SourcePosition` is a public struct (from ParserCore) with fields: `offset: Int` (UTF-8 byte offset, 0-based), `line: Int` (0-based), `column: Int` (0-based) |
| API-25 | `SourceRange` is a public struct with fields: `start: SourcePosition`, `end: SourcePosition` |
| API-26 | Both `SourcePosition` and `SourceRange` conform to `Sendable`, `Equatable`, `Codable`, and `Comparable` |

---

## 4. Lexer (Tokenization)

The lexer is the first stage of the pipeline. It converts raw Mermaid text into a flat, ordered sequence of typed tokens. The lexer operates character-by-character using a longest-match strategy and is context-sensitive: after recognizing the diagram declaration keyword, it switches to a diagram-specific tokenization mode that resolves syntactic ambiguities.

### 4.1 Token Kind Enumeration

| ID | Criteria |
|----|----------|
| LX-01 | The `MermaidTokenKind` enum contains distinct cases for every token type the lexer can produce |
| LX-02 | Every token produced by the lexer has a non-empty `lexeme` except `eof` |
| LX-03 | The lexer always terminates the token stream with a single `eof` token |

#### Structural Tokens

| Token Kind | Lexeme | Description |
|---|---|---|
| `newline` | `\n`, `\r\n`, `\r` | Line terminator |
| `semicolon` | `;` | Statement separator |
| `colon` | `:` | Label delimiter, member type separator |
| `comma` | `,` | List separator |
| `pipe` | `\|` | Edge label delimiter (flowchart), cardinality marker (ER) |
| `ampersand` | `&` | Multi-node connector (flowchart) |
| `at` | `@` | Edge ID prefix, extended shape prefix |
| `hash` | `#` | Visibility modifier (class diagram), HTML entity prefix |
| `tilde` | `~` | Generic delimiter (class diagram), visibility modifier |
| `plus` | `+` | Visibility modifier (class diagram), activation shorthand (sequence) |
| `minus` | `-` | Visibility modifier (class diagram), deactivation shorthand (sequence) |
| `asterisk` | `*` | Abstract classifier (class diagram), composition marker |
| `dollar` | `$` | Static classifier (class diagram) |

#### Bracket and Delimiter Tokens

| Token Kind | Lexeme | Description |
|---|---|---|
| `bracketOpen` | `[` | Rectangle node, label start |
| `bracketClose` | `]` | Rectangle node, label end |
| `parenOpen` | `(` | Rounded node start, method params |
| `parenClose` | `)` | Rounded node end, method params |
| `braceOpen` | `{` | Rhombus node, class body, composite state |
| `braceClose` | `}` | Rhombus node, class body, composite state |
| `doubleBracketOpen` | `[[` | Subroutine node start |
| `doubleBracketClose` | `]]` | Subroutine node end |
| `doubleParenOpen` | `((` | Circle node start |
| `doubleParenClose` | `))` | Circle node end |
| `tripleParenOpen` | `(((` | Double circle node start |
| `tripleParenClose` | `)))` | Double circle node end |
| `bracketParenOpen` | `[(` | Cylinder node start |
| `bracketParenClose` | `)]` | Cylinder node end |
| `parenBracketOpen` | `([` | Stadium node start |
| `parenBracketClose` | `])` | Stadium node end |
| `doubleBraceOpen` | `{{` | Hexagon node start (flowcharts only) |
| `doubleBraceClose` | `}}` | Hexagon node end (flowcharts only; elsewhere each `}` closes a block of its own) |
| `angleBracketOpen` | `>` | Asymmetric/flag node start |
| `slashBracketOpen` | `[/` | Parallelogram start |
| `slashBracketClose` | `/]` | Parallelogram end |
| `backslashBracketOpen` | `[\` | Parallelogram alt start |
| `backslashBracketClose` | `\]` | Parallelogram alt end |
| `chevronOpen` | `<<` | Annotation start (class diagram), bidirectional arrow component |
| `chevronClose` | `>>` | Annotation end (class diagram), bidirectional arrow component |
| `ellipseOpen` | `(-` | Ellipse node start |
| `ellipseClose` | `-)` | Ellipse node end |

#### Keyword Tokens — Diagram Declarations

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwFlowchart` | `flowchart` | Diagram declaration |
| `kwGraph` | `graph` | Diagram declaration (flowchart alias) |
| `kwSequenceDiagram` | `sequenceDiagram` | Diagram declaration |
| `kwClassDiagram` | `classDiagram` | Diagram declaration |
| `kwClassDiagramV2` | `classDiagram-v2` | Diagram declaration (class diagram alias) |
| `kwStateDiagramV2` | `stateDiagram-v2` | Diagram declaration |
| `kwStateDiagram` | `stateDiagram` | Diagram declaration |
| `kwErDiagram` | `erDiagram` | Diagram declaration |
| `kwGitGraph` | `gitGraph` | Diagram declaration |
| `kwTimeline` | `timeline` | Diagram declaration |
| `kwGantt` | `gantt` | Diagram declaration |

#### Keyword Tokens — Shared

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwEnd` | `end` | Block terminator |
| `kwDirection` | `direction` | Direction statement |
| `kwSubgraph` | `subgraph` | Subgraph block (flowchart) |
| `kwStyle` | `style` | Inline style statement |
| `kwClassDef` | `classDef` | Style class definition |
| `kwClass` | `class` | Class application (flowchart), class declaration (class diagram) |
| `kwClick` | `click` | Click interaction |

#### Keyword Tokens — Accessibility

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwAccTitle` | `accTitle` | Accessibility title statement (all diagrams) |
| `kwAccDescr` | `accDescr` | Accessibility description, single-line (all diagrams) |
| `kwAccDescrMultiline` | `accDescr {` | Accessibility description, multi-line open (all diagrams) |

#### Keyword Tokens — Flowchart

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwLinkStyle` | `linkStyle` | Edge style statement |
| `kwDefault` | `default` | Default link style target |

#### Keyword Tokens — Sequence Diagram

Capital letters make no difference in these keywords (SP-78).

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwParticipant` | `participant` | Participant declaration |
| `kwActor` | `actor` | Actor participant |
| `kwBoundary` | `boundary` | Boundary participant |
| `kwControl` | `control` | Control participant |
| `kwEntity` | `entity` | Entity participant |
| `kwDatabase` | `database` | Database participant |
| `kwCollections` | `collections` | Collections participant |
| `kwQueue` | `queue` | Queue participant |
| `kwCreate` | `create` | Dynamic participant creation |
| `kwDestroy` | `destroy` | Participant destruction |
| `kwActivate` | `activate` | Explicit activation |
| `kwDeactivate` | `deactivate` | Explicit deactivation |
| `kwNote` | `Note` | Note statement |
| `kwRightOf` | `right of` | Note position |
| `kwLeftOf` | `left of` | Note position |
| `kwOver` | `over` | Note position |
| `kwLoop` | `loop` | Loop block |
| `kwAlt` | `alt` | Alternative block |
| `kwElse` | `else` | Alternative branch |
| `kwOpt` | `opt` | Optional block |
| `kwPar` | `par`, `par_over` | Parallel block |
| `kwAnd` | `and` | Parallel branch |
| `kwCritical` | `critical` | Critical block |
| `kwOption` | `option` | Critical fallback branch |
| `kwBreak` | `break` | Break block |
| `kwRect` | `rect` | Background rectangle |
| `kwBox` | `box` | Participant grouping box |
| `kwAutonumber` | `autonumber` | Sequence numbering |
| `kwAs` | `as` | Alias keyword |
| `kwLink` | `link` | Actor link |
| `kwLinks` | `links` | Actor links |

#### Keyword Tokens — Class Diagram

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwNamespace` | `namespace` | Namespace block |

#### Keyword Tokens — State Diagram

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwState` | `state` | State declaration/composite |
| `kwChoiceAnnotation` | `<<choice>>` | Choice pseudo-state |
| `kwForkAnnotation` | `<<fork>>` | Fork pseudo-state |
| `kwJoinAnnotation` | `<<join>>` | Join pseudo-state |
| `kwEndNote` | `end note` | Multi-line note terminator |
| `kwConcurrentSeparator` | `--` | Concurrent region separator (state diagram context only) |

#### Keyword Tokens — ER Diagram

No ER-specific keywords beyond shared keywords. Cardinality markers are handled as dedicated token kinds (see below).

#### Keyword Tokens — Gitgraph

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwCommit` | `commit` | Commit statement |
| `kwBranch` | `branch` | Branch creation |
| `kwCheckout` | `checkout` | Branch checkout |
| `kwSwitch` | `switch` | Branch switch (checkout alias) |
| `kwMerge` | `merge` | Branch merge |
| `kwCherryPick` | `cherry-pick` | Cherry-pick statement |

Note: Property names (`id`, `msg`, `tag`, `type`, `order`) and commit type values (`NORMAL`, `REVERSE`, `HIGHLIGHT`) are tokenized as `identifier` tokens and recognized by the parser via lexeme comparison (see LX-83). This follows the LX-67a precedent for direction modifiers.

#### Keyword Tokens — Timeline

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwSection` | `section` | Section grouping (shared with other diagrams, but primary in timeline) |
| `kwTitle` | `title` | Diagram title statement |

Note: In timeline mode, `section` and `title` are keyword tokens. Period text (time period names) and event text (after `:`) are captured as `identifier` or `stringLiteral` tokens. The colon (`:`) is the event delimiter. The lexer is case-insensitive for keywords in timeline mode.

#### Keyword Tokens — Gantt

| Token Kind | Lexeme | Context |
|---|---|---|
| `kwDateFormat` | `dateFormat` | Date input format statement |
| `kwAxisFormat` | `axisFormat` | Date display format statement |
| `kwTickInterval` | `tickInterval` | Axis tick interval statement |
| `kwExcludes` | `excludes` | Excluded dates/days statement |
| `kwIncludes` | `includes` | Included dates/days statement |
| `kwInclusiveEndDates` | `inclusiveEndDates` | Inclusive end dates flag |
| `kwTopAxis` | `topAxis` | Top axis flag |
| `kwTodayMarker` | `todayMarker` | Today marker style statement |
| `kwWeekday` | `weekday` | Week start day statement |
| `kwWeekend` | `weekend` | Weekend start day statement |
| `kwAfter` | `after` | Task dependency prefix |
| `kwUntil` | `until` | Task reverse dependency prefix |

Note: In gantt mode, keywords are case-insensitive. Task tags (`done`, `active`, `crit`, `milestone`) are recognized by the parser via lexeme comparison, not as separate keyword tokens. Task names and metadata are captured as text tokens separated by `:`.

#### Arrow and Edge Tokens — Flowchart

All of them have the token kind `arrow(String)`, which has the lexeme with it.

| Lexeme(s) | Description |
|---|---|
| `-->` | Solid line, arrowhead |
| `---` | Solid line, no arrowhead |
| `-.->` | Dotted line, arrowhead |
| `-.-` | Dotted line, no arrowhead |
| `==>` | Thick line, arrowhead |
| `===` | Thick line, no arrowhead |
| `~~~` | Invisible link |
| `--o`, `-.-o`, `==o` | Circle end |
| `--x`, `-.-x`, `==x` | Cross end |
| `o--o`, `o-.-o`, `o==o` | Bidirectional circles |
| `x--x`, `x-.-x`, `x==x` | Bidirectional crosses |
| `<-->`, `<-.->`, `<==>` | Bidirectional arrowheads |
| `--`, `-.`, `==` | First half of an arrow with a text inside, also with `<`, `o` or `x` before it |
| `.->`, `.-` | Second half of a dotted one without its first dash. All other arrows close as they are |

Extended length variants (`--->`, `---->`, `---->`, `-..->`, etc.) are recognized as the same token kind with an additional `minLength` property derivable from the lexeme length.

| ID | Criteria |
|----|----------|
| LX-04 | Flowchart arrow tokens are recognized using longest-match scanning: `---->` is a single extended-length `arrow` token, not `--` + `-->` |
| LX-05 | Extended arrow length is derivable from the token lexeme: each extra `-`, `.`, or `=` character adds one rank to the minimum span |

#### Arrow and Edge Tokens — Sequence Diagram

| Token Kind | Lexeme | Description |
|---|---|---|
| `seqArrowSolid` | `->` | Solid, open end |
| `seqArrowDotted` | `-->` | Dotted, open end |
| `seqArrowSolidFilled` | `->>` | Solid, filled arrowhead |
| `seqArrowDottedFilled` | `-->>` | Dotted, filled arrowhead |
| `seqArrowBidiSolid` | `<<->>` | Bidirectional, solid |
| `seqArrowBidiDotted` | `<<-->>` | Bidirectional, dotted |
| `seqArrowSolidCross` | `-x` | Solid, cross end |
| `seqArrowDottedCross` | `--x` | Dotted, cross end |
| `seqArrowSolidAsync` | `-)` | Solid, async (open arrow) |
| `seqArrowDottedAsync` | `--)` | Dotted, async (open arrow) |

Half-arrow tokens:

| Token Kind | Lexeme | Description |
|---|---|---|
| `seqHalfArrowTopSolid` | `-\|\` | Solid, top half arrowhead |
| `seqHalfArrowTopDotted` | `--\|\` | Dotted, top half arrowhead |
| `seqHalfArrowBottomSolid` | `-\|/` | Solid, bottom half arrowhead |
| `seqHalfArrowBottomDotted` | `--\|/` | Dotted, bottom half arrowhead |
| `seqHalfArrowRevTopSolid` | `/\|-` | Solid, reverse top half |
| `seqHalfArrowRevTopDotted` | `/\|--` | Dotted, reverse top half |
| `seqHalfArrowRevBottomSolid` | `\\|-` | Solid, reverse bottom half |
| `seqHalfArrowRevBottomDotted` | `\\|--` | Dotted, reverse bottom half |
| `seqStickTopSolid` | `-\` | Solid, top stick half |
| `seqStickTopDotted` | `--\` | Dotted, top stick half |
| `seqStickBottomSolid` | `-//` | Solid, bottom stick half |
| `seqStickBottomDotted` | `--//` | Dotted, bottom stick half |
| `seqStickRevTopSolid` | `//-` | Solid, reverse top stick |
| `seqStickRevTopDotted` | `//--` | Dotted, reverse top stick |
| `seqStickRevBottomSolid` | `\\-` | Solid, reverse bottom stick |
| `seqStickRevBottomDotted` | `\\--` | Dotted, reverse bottom stick |

| ID | Criteria |
|----|----------|
| LX-06 | Sequence diagram arrow tokens are context-sensitive: `-->` in a sequence diagram produces `seqArrowDotted`, not the flowchart `arrow` |
| LX-07 | All 10 standard and 16 half-arrow sequence token kinds are recognized. Note: Half-arrow token kinds are declared but emit `.unknown` with `.warning` diagnostic in P1 (see AC-GAP-010) |

#### Arrow and Edge Tokens — Class Diagram

| Token Kind | Lexeme | Description |
|---|---|---|
| `classArrowInherit` | `<\|--` | Inheritance (solid, hollow triangle) |
| `classArrowComposition` | `*--` | Composition (solid, filled diamond) |
| `classArrowAggregation` | `o--` | Aggregation (solid, hollow diamond) |
| `classArrowAssociation` | `-->` | Association (solid, arrow) |
| `classArrowLink` | `--` | Link, solid |
| `classArrowDependency` | `..>` | Dependency (dashed, arrow) |
| `classArrowRealization` | `..\|>` | Realization (dashed, hollow triangle) |
| `classArrowDashedLink` | `..` | Link, dashed |
| `classLollipopLeft` | `()--` | Lollipop interface (left) |
| `classLollipopRight` | `--()` | Lollipop interface (right) |

A token has the heads at both ends, in any combination (e.g., `--\|>`, `*-->`, `<..>`). Its kind follows from the most telling head (see CP-63).

| ID | Criteria |
|----|----------|
| LX-08 | Class diagram arrow tokens include directional variants; `<\|--` and `--\|>` are both recognized as inheritance with direction metadata |
| LX-09 | Bidirectional class relationships (e.g., `<\|--\|>`) are recognized as a single token or a valid token pair |

#### Arrow and Edge Tokens — State Diagram

| Token Kind | Lexeme | Description |
|---|---|---|
| `stateArrow` | `-->` | State transition |

| ID | Criteria |
|----|----------|
| LX-10 | In state diagram context, `-->` is tokenized as `stateArrow`; `--` followed by context determines whether it is `kwConcurrentSeparator` or the start of a longer token |

#### Cardinality Tokens — ER Diagram

| Token Kind | Lexeme | Description |
|---|---|---|
| `erCardZeroOrOneLeft` | `\|o` | Zero or one (left side) |
| `erCardZeroOrOneRight` | `o\|` | Zero or one (right side) |
| `erCardExactlyOne` | `\|\|` | Exactly one |
| `erCardZeroOrMoreLeft` | `}o` | Zero or more (left side) |
| `erCardZeroOrMoreRight` | `o{` | Zero or more (right side) |
| `erCardOneOrMoreLeft` | `}\|` | One or more (left side) |
| `erCardOneOrMoreRight` | `\|{` | One or more (right side) |
| `erIdentifying` | `--` | Identifying relationship line |
| `erNonIdentifying` | `..` | Non-identifying relationship line |

Text alias tokens for cardinality:

| Token Kind | Lexeme(s) | Equivalent |
|---|---|---|
| `erTextZeroOrOne` | `zero or one`, `one or zero` | Zero or one |
| `erTextExactlyOne` | `only one`, `1` | Exactly one |
| `erTextZeroOrMore` | `zero or more`, `zero or many`, `many(0)`, `0+` | Zero or more |
| `erTextOneOrMore` | `one or more`, `one or many`, `many(1)`, `1+` | One or more |
| `erTextIdentifying` | `to` | Identifying |
| `erTextNonIdentifying` | `optionally to` | Non-identifying |

| ID | Criteria |
|----|----------|
| LX-11 | ER cardinality markers are tokenized as composite tokens; `\|o` is a single `erCardZeroOrOneLeft` token, not `pipe` + `identifier(o)` |
| LX-12 | ER text aliases are recognized as multi-word keyword tokens using lookahead; `one or more` is a single `erTextOneOrMore` token |
| LX-13 | ER cardinality tokens are only produced in ER diagram mode; in flowchart mode, `\|` and `{` retain their standard structural/delimiter meanings |

#### Literal Tokens

| Token Kind | Description |
|---|---|
| `stringLiteral` | Text enclosed in double quotes: `"hello world"` |
| `markdownStringLiteral` | Text enclosed in `` "`...`" `` (double-quote backtick syntax) for Markdown labels |
| `integerLiteral` | Sequence of digits: `100`, `50` |
| `floatLiteral` | Digits with decimal point: `5.02`, `0.5` |
| `colorLiteral` | Color values: `#f9f`, `#ff99ff`, `rgb(...)`, `rgba(...)`, named colors |

| ID | Criteria |
|----|----------|
| LX-14 | String literals preserve their content exactly, including internal whitespace, Unicode, and escaped characters |
| LX-15 | Markdown string literals (`` "`text`" ``) are recognized as a distinct token kind from plain string literals |
| LX-16 | The lexeme of a string literal includes the enclosing delimiters (`"..."` or `` "`...`" ``) |

#### Identifier Token

| Token Kind | Description |
|---|---|
| `identifier` | Node ID, participant name, class name, state name, entity name — any sequence of valid identifier characters not matching a keyword |

| ID | Criteria |
|----|----------|
| LX-17 | Identifiers consist of Unicode letters, digits, underscores (`_`), and hyphens (`-`) |
| LX-18 | Identifiers are case-sensitive: `NodeA` and `nodea` are distinct |
| LX-19 | Identifiers cannot start with a digit in isolation; a digit-starting sequence is tokenized as `integerLiteral` unless it contains non-digit identifier characters |
| LX-20 | When an identifier matches a keyword in the current diagram context, it is tokenized as the keyword; in non-matching contexts, it remains an `identifier` |

#### Comment and Directive Tokens

| Token Kind | Lexeme | Description |
|---|---|---|
| `lineComment` | `%% ...` | Line comment; extends to end of line |
| `directiveOpen` | `%%{` | Directive block opening |
| `directiveClose` | `}%%` | Directive block closing |
| `directiveContent` | (varies) | Content between directive delimiters |

| ID | Criteria |
|----|----------|
| LX-21 | `%%` at the start of a token position (not inside a string literal) begins a line comment that extends to end of line |
| LX-22 | `%%{` specifically is recognized as a directive opening, not a line comment; the lexer switches to directive mode and scans for `}%%` |
| LX-23 | Inside a string literal, `%%` has no special meaning and is part of the string content |

#### Frontmatter Tokens

| Token Kind | Lexeme | Description |
|---|---|---|
| `frontmatterDelimiter` | `---` | Frontmatter opening/closing delimiter |
| `frontmatterContent` | (varies) | YAML content between frontmatter delimiters |

| ID | Criteria |
|----|----------|
| LX-24 | `---` is recognized as `frontmatterDelimiter` only when it appears as the first non-empty content in the input (opening) or as the closing delimiter of an open frontmatter block |
| LX-25 | After a frontmatter block, `---` in the diagram body is tokenized according to the diagram context (e.g., solid edge in flowchart) |

#### Special Tokens

| Token Kind | Description |
|---|---|
| `whitespace` | Horizontal whitespace (spaces, tabs) between tokens on the same line; produced but may be skipped by the parser |
| `unknown` | Any character or character sequence the lexer cannot classify |
| `eof` | End of input marker; always the last token |

| ID | Criteria |
|----|----------|
| LX-26 | The `unknown` token kind is used for any character the lexer cannot classify; the lexer advances past the character and continues scanning |
| LX-27 | The lexer never halts, crashes, or enters an infinite loop on any input, including malformed, binary, or adversarial content |

### 4.2 Whitespace Handling

| ID | Criteria |
|----|----------|
| LX-28 | Leading and trailing horizontal whitespace (spaces, tabs) on each line is tokenized as `whitespace` tokens but is not semantically significant; the parser ignores them |
| LX-29 | Horizontal whitespace between tokens on the same line serves only to separate tokens; multiple spaces/tabs are equivalent to one |
| LX-30 | Whitespace inside string literals is preserved exactly as written |
| LX-31 | Indentation within YAML frontmatter is significant and preserved in `frontmatterContent` tokens |
| LX-32 | Blank lines (lines containing only whitespace and/or a newline) produce `newline` tokens and are treated as statement separators |
| LX-33 | Indentation within diagram body lines is not semantically significant; it does not affect parsing or AST structure |

### 4.3 String Literals and Escape Sequences

| ID | Criteria |
|----|----------|
| LX-34 | Double-quoted string literals begin with `"` and end with the next unescaped `"` |
| LX-35 | Within double-quoted strings, the following escape sequences are recognized: `\"` (literal quote), `\\` (literal backslash) |
| LX-36 | HTML line break tags `<br>` and `<br/>` within labels are preserved in the token lexeme; the parser interprets them as line breaks |
| LX-37 | HTML entity codes (`#amp;`, `#lt;`, `#gt;`, `#quot;`, `#<number>;`) within labels are preserved in the token lexeme. In sequence, state and ER diagrams, where a `;` would end the label, `#name;` is one `text` token. In class diagrams, where `#` is also a sign, the parser takes the `;` as a part of the label or member |
| LX-38 | Markdown string literals use the `` "`...`" `` syntax (double-quote, backtick, content, backtick, double-quote). In a flowchart they can go over several lines |
| LX-39 | An unterminated string literal (no closing `"` before end of line) produces the string token up to end of line and emits an `unknownToken` diagnostic. In a flowchart it goes on in the next lines if the next `"` there closes it, that is, if the text behind it fits to the sign in front of the string: `["…"]`, `\|"…"\|`, `-- "…" --`, `label: "…",`. After a blank or a line break nothing but the end of the line fits. A `"` opens a string there only behind a blank, an opening bracket or another sign that can stand in front of a label. Behind a word it is plain text: `A[5"]` |
| LX-40 | An empty string literal `""` is a valid `stringLiteral` token with empty content |
| LX-41 | String literals may contain Mermaid keywords, arrow syntax, or any other characters without those being interpreted as Mermaid syntax |

### 4.4 Comment Handling

| ID | Criteria |
|----|----------|
| LX-42 | `%%` at the beginning of a token position (after any leading whitespace) begins a line comment |
| LX-43 | A line comment extends from `%%` to the end of the line (before the newline character) |
| LX-44 | `%%` inside a string literal is not treated as a comment start |
| LX-45 | `%%{` is treated as a directive opening, not a comment; it takes precedence over comment detection |
| LX-46 | Comment-only lines produce `lineComment` and `newline` tokens; the parser skips them during AST construction |
| LX-47 | Inline comments (after a statement on the same line, e.g., `A --> B %% a connection`) are recognized: the `%%` begins a `lineComment` token, and the preceding tokens on that line are valid statement tokens |

### 4.5 Identifier Rules

| ID | Criteria |
|----|----------|
| LX-48 | Valid identifier characters are: Unicode letters (category L), Unicode digits (category N), underscore (`_`), and hyphen (`-`) |
| LX-49 | Identifiers are case-sensitive; `MyNode` and `mynode` are distinct identifiers |
| LX-50 | An identifier that matches a context-sensitive keyword is tokenized as that keyword, not as an identifier |
| LX-51 | `end` is tokenized as `kwEnd` in block-terminating contexts; `End`, `END`, or `"end"` (quoted) are tokenized as identifiers. In sequence diagrams, `End` and `END` are `kwEnd` too (SP-78) |
| LX-52 | Single-character identifiers `o` and `x` are valid identifiers when not in an edge-marker position; context determines whether they are identifiers or part of an edge token. At the start of a statement and after an arrow, a `&` or a `\|`, they are identifiers: `o-->x` |
| LX-53 | An identifier consisting solely of hyphens (e.g., `--`) is not valid; hyphens must be mixed with letters/digits/underscores |

### 4.6 Arrow and Edge Tokenization Strategy

| ID | Criteria |
|----|----------|
| LX-54 | The lexer uses longest-match scanning for arrow tokens: it consumes as many characters as possible to form the longest valid arrow token |
| LX-55 | When multiple arrow interpretations are possible, the context-sensitive mode determines the correct tokenization |
| LX-56 | Extended-length arrows (extra dashes, dots, or equals signs) are recognized as the same arrow token kind; the extra length is encoded in the lexeme, not in a separate token |
| LX-57 | Edge markers (`o`, `x`) at the start or end of an arrow sequence are consumed as part of the arrow token, not as separate identifiers |

### 4.7 Context-Sensitive Tokenization

| ID | Criteria |
|----|----------|
| LX-58 | The lexer begins in a `neutral` mode that recognizes frontmatter, directives, comments, and diagram declaration keywords |
| LX-59 | After the diagram declaration keyword is recognized, the lexer switches to a diagram-specific mode: `flowchart`, `sequence`, `classDiagram`, `stateDiagram`, `erDiagram`, `gitgraph`, `timeline`, or `gantt`. Inside of a diagram, and behind the declaration on its line, the declaration keywords are identifiers |
| LX-60 | In `flowchart` mode: `\|` is `pipe`, `{` is `braceOpen`, `-->` is `arrow`, `--` within body is part of edge syntax |
| LX-61 | In `sequence` mode: `-->` is `seqArrowDotted`, `->>` is `seqArrowSolidFilled`, `+`/`-` after actor name are activation/deactivation shorthand |
| LX-62 | In `classDiagram` mode: `-->` is `classArrowAssociation`, `<\|--` is `classArrowInherit`, `~` is generic delimiter, `..` is dashed link |
| LX-86 | In `classDiagram` mode, a text between two backticks on one line is an `identifier` token without the backticks. The lexeme has them |
| LX-63 | In `stateDiagram` mode: `-->` is `stateArrow`, `--` inside `{}` composite is `kwConcurrentSeparator`, `[*]` is a start/end state marker |
| LX-64 | In `erDiagram` mode: `\|o`, `\|\|`, `}o`, `}\|` and their mirrors are cardinality tokens; `--` is `erIdentifying`; `..` is `erNonIdentifying` |
| LX-65 | The mode switch occurs at the newline (or semicolon) following the diagram declaration; direction modifiers on the same line as the declaration are parsed in neutral mode |
| LX-66 | If no valid diagram declaration is found, the lexer remains in `neutral` mode and tokenizes the remaining input as identifiers, structural tokens, and unknowns |
| LX-67a | Direction modifiers `TB`, `TD`, `BT`, `RL`, `LR` are tokenized as `identifier` tokens in all modes. The parser recognizes them by lexeme value comparison. They are NOT keyword tokens |
| LX-67b | `kwNoteLC` token (lexeme `note`, lowercase) is added for state diagram mode. `kwNote` remains for sequence diagram mode, with the lexeme `Note` or `note` (SP-78) |
| LX-79 | `accTitle`, `accDescr`, and `accDescr {` are recognized as keyword tokens in all diagram-specific modes. They are shared accessibility keywords, not diagram-specific |
| LX-80 | `accTitle` and `accDescr` (single-line) are followed by `:` and a text value extending to end of line. `accDescr {` opens a multi-line block closed by `}` on its own line |
| LX-81 | `(-` and `-)` are recognized as `ellipseOpen` and `ellipseClose` tokens in flowchart mode, forming the ellipse node shape syntax `(-text-)` |
| LX-82 | `classDiagram-v2` is recognized as `kwClassDiagramV2` in neutral mode and triggers class diagram mode, identical to `kwClassDiagram` |
| LX-85 | In `gantt` mode: `dateFormat`, `axisFormat`, `tickInterval`, `excludes`, `includes`, `inclusiveEndDates`, `topAxis`, `todayMarker`, `weekday`, `weekend`, `section`, `title`, `click` are keyword tokens. Keywords are case-insensitive. Task declarations use the `taskName : metadata` format where `:` separates name from metadata. Task tags (`done`, `active`, `crit`, `milestone`, `vert`) and dependency keywords (`after`, `until`) are recognized by the parser via lexeme comparison within metadata |
| LX-84 | In `timeline` mode: `section` and `title` are recognized as keyword tokens. Keywords are case-insensitive. Period names are any text not starting with `:`, `#`, or newline. Events are delimited by `: ` (colon-space); multiple events on one line are separated by `: `. Continuation events on subsequent lines start with `: `. Both `%%` and `#` introduce comments |
| LX-83 | In `gitgraph` mode: `commit`, `branch`, `checkout`, `switch`, `merge`, and `cherry-pick` are recognized as keyword tokens. Property names (`id`, `msg`, `tag`, `type`, `order`) and commit type values (`NORMAL`, `REVERSE`, `HIGHLIGHT`) are tokenized as `identifier` tokens and recognized by the parser via lexeme comparison. Direction modifiers (`LR`, `TB`, `BT`) on the declaration line follow LX-67a. The colon (`:`) following a direction modifier or bare `gitGraph` is tokenized as `colon` |

### 4.8 Lexer Error Handling

| ID | Criteria |
|----|----------|
| LX-67 | On encountering an unrecognized character, the lexer emits an `unknown` token containing that character and advances past it |
| LX-68 | On encountering a null byte (`\0`) or control character (except `\t`, `\n`, `\r`), the lexer emits an `unknown` token and continues |
| LX-69 | On encountering a UTF-8 BOM (`U+FEFF`) at the start of input, the lexer silently skips it (no token produced, no diagnostic) |
| LX-70 | On encountering an unterminated directive (`%%{` without `}%%`), the lexer emits `directiveOpen`, tokenizes the remaining content as `directiveContent` to end of line, and emits a diagnostic |
| LX-71 | The lexer produces a diagnostic (severity `warning`, category `unknownToken`) for each `unknown` token emitted |

### 4.9 Source Position Tracking in Tokens

| ID | Criteria |
|----|----------|
| LX-72 | Every token carries a `SourceRange` indicating its exact start and end position in the source text |
| LX-73 | Line numbers are 0-based (first line is line 0) |
| LX-74 | Column numbers are 0-based (first character on a line is column 0) |
| LX-75 | A tab character (`\t`) advances the column by 1 (each tab counts as one column position) |
| LX-76 | Multi-byte Unicode characters advance the column by 1 per grapheme cluster, not per byte or code point |
| LX-77 | All line ending styles (`\n`, `\r\n`, `\r`) are normalized to produce a single `newline` token; the line counter increments by 1 regardless of line ending style |
| LX-78 | The `eof` token's position is the position immediately after the last character in the source text |

---

## 5. General Parsing Rules

These rules apply across **all** diagram types. The parser consumes the token stream produced by the lexer and constructs a typed AST. This section covers cross-cutting parsing behavior.

### 5.1 Diagram Declaration Detection

| ID | Criteria |
|----|----------|
| GP-01 | The parser identifies the diagram type from the first non-whitespace, non-comment, non-frontmatter token in the input |
| GP-02 | The diagram declaration token determines which diagram-specific parser is invoked |
| GP-03 | If no valid diagram declaration token is found, the parser emits an `.error` diagnostic (code: `"fatalError"`, message: "No diagram declaration found") and returns a `nil` AST |
| GP-04 | If the input is empty (zero tokens or only `eof`), the parser emits an `.error` diagnostic (code: `"fatalError"`, message: "No diagram content") and returns a `nil` AST |
| GP-05 | If the input contains only comments, the parser emits an `.error` diagnostic (code: `"fatalError"`, message: "No diagram declaration found; input contains only comments") and returns a `nil` AST |
| GP-06 | If the declaration token is an unrecognized keyword, the parser emits an `.error` diagnostic (code: `"fatalError"`, message: "Unknown diagram type: '<keyword>'") and returns a `nil` AST |

#### Declaration Mapping

| Declaration Token(s) | Parser Invoked |
|---|---|
| `kwFlowchart` | Flowchart parser |
| `kwGraph` | Flowchart parser (alias) |
| `kwSequenceDiagram` | Sequence diagram parser |
| `kwClassDiagram` | Class diagram parser |
| `kwClassDiagramV2` | Class diagram parser (alias) |
| `kwStateDiagramV2` | State diagram parser (v2) |
| `kwStateDiagram` | State diagram parser (v1/legacy) |
| `kwErDiagram` | ER diagram parser |
| `kwGitGraph` | Gitgraph parser |
| `kwTimeline` | Timeline parser |
| `kwGantt` | Gantt parser |

### 5.2 Statement Structure

| ID | Criteria |
|----|----------|
| GP-07 | Statements are delimited by `newline` tokens or `semicolon` tokens |
| GP-08 | Multiple statements on a single line separated by semicolons are parsed independently: `A --> B; C --> D` produces two edge statements |
| GP-09 | Multiple consecutive newlines or semicolons (blank lines) are treated as a single statement separator |
| GP-10 | A statement may span no more than one line unless it is a block construct (subgraph, loop, class body, composite state, etc.) |

### 5.3 Comment and Whitespace Filtering

| ID | Criteria |
|----|----------|
| GP-11 | The parser skips `lineComment` tokens; they do not produce AST nodes and do not interrupt statement parsing |
| GP-12 | The parser skips `whitespace` tokens; they serve only to separate tokens at the lexer level |
| GP-13 | Comments between statements have no effect on parsing: `A --> B \n %% comment \n C --> D` parses as two independent edge statements |
| GP-14 | Comments do not terminate block constructs; `%% end` inside a subgraph is a comment, not a block terminator |

### 5.4 Direction Parsing

| ID | Criteria |
|----|----------|
| GP-15 | The `direction` keyword followed by a direction modifier sets the layout direction for the current scope |
| GP-16 | Valid direction modifiers are: `TB`, `TD`, `BT`, `RL`, `LR` |
| GP-17 | `TB` and `TD` are equivalent (both mean top-to-bottom) |
| GP-18 | If no direction is specified, the default depends on the diagram type (flowchart: `TD`, class/state/ER: `TB`) |
| GP-19 | The direction modifier on the diagram declaration line (e.g., `flowchart LR`) is syntactic sugar for an implicit `direction LR` statement |
| GP-20 | Direction modifiers are read in upper and lower case |
| GP-21 | An unrecognized direction modifier has no effect. Class diagrams report it as an `invalidDirection` error, the other diagrams as EH-11 says |

### 5.5 Keyword Case Sensitivity

| ID | Criteria |
|----|----------|
| GP-22 | All diagram declaration keywords are case-sensitive and must match exactly as specified: `flowchart`, `graph`, `sequenceDiagram`, `classDiagram`, `classDiagram-v2`, `stateDiagram-v2`, `stateDiagram`, `erDiagram`, `gitGraph`, `timeline`, `gantt` |
| GP-23 | Block keywords are case-sensitive: `subgraph`, `end`, `state`, `namespace`. In sequence diagrams they are not, as in Mermaid (SP-78): `loop`, `alt`, `else`, `opt`, `par`, `and`, `critical`, `option`, `break`, `end` |
| GP-24 | In sequence diagrams, `Note` and `note` are the same keyword (SP-78) |
| GP-25 | Node IDs, participant names, class names, state IDs, and entity names are case-sensitive |
| GP-26 | Direction modifiers (`TB`, `TD`, `BT`, `RL`, `LR`) are not case-sensitive (GP-20) |

### 5.6 Style and Class Statement Parsing

| ID | Criteria |
|----|----------|
| GP-27 | `classDef` statements are parsed into `StyleDefinition` AST nodes containing the class name and a dictionary of CSS-like property key-value pairs |
| GP-28 | `style` statements are parsed into `InlineStyle` AST nodes containing the target node ID and property dictionary |
| GP-29 | `class` statements (flowchart context) are parsed into `ClassApplication` AST nodes containing target node IDs and the class name |
| GP-30 | The `:::` operator on a node reference is parsed as an inline class application attached to the node's AST node |
| GP-31 | Style property values are stored as raw strings in the AST; the parser does not validate CSS property names or values |
| GP-32 | `linkStyle` statements are parsed into `LinkStyle` AST nodes containing a `target: LinkStyleTarget` (either `.index(Int)` for specific edges or `.defaultStyle` for all edges) and property dictionary |

### 5.7 Click Statement Parsing

| ID | Criteria |
|----|----------|
| GP-33 | `click` statements are parsed into `ClickAction` AST nodes containing: target node ID, action type (URL or callback name), and optional tooltip text |
| GP-34 | URL values in click statements are stored as raw strings; the parser does not validate URL format |
| GP-35 | Callback names are stored as identifiers; the parser does not resolve or validate them |

### 5.8 Label Parsing

| ID | Criteria |
|----|----------|
| GP-36 | Unquoted labels extend to the closing delimiter of their containing shape syntax (e.g., `]`, `)`, `}`) |
| GP-37 | Quoted labels (`"text"`) may contain any characters including shape delimiters, arrow syntax, and keywords |
| GP-38 | Markdown labels (`` "`text`" ``) are parsed as `markdownStringLiteral` tokens; the parser stores the inner content and a flag indicating Markdown formatting |
| GP-39 | `<br>` and `<br/>` within labels are parsed as line break markers in the AST; the AST stores structured label content (text segments and line breaks) |
| GP-40 | HTML entity codes within labels are stored as-is in the AST; decoding is the consumer's responsibility |
| GP-41 | Empty labels (e.g., `A[]`, `A()`) are valid; the AST stores an empty string as the label content |

### 5.9 Accessibility Statement Parsing

| ID | Criteria |
|----|----------|
| GP-42 | `accTitle : <text>` statements are parsed into an `accessibilityTitle: String?` field on the root diagram AST node. The text extends from after the colon to end of line, with leading/trailing whitespace trimmed |
| GP-43 | `accDescr : <text>` statements are parsed into an `accessibilityDescription: String?` field on the root diagram AST node. The text extends from after the colon to end of line, with leading/trailing whitespace trimmed |
| GP-44 | Multi-line `accDescr { ... }` statements are parsed by collecting all lines between `{` and the closing `}` (on its own line) into a single `accessibilityDescription: String?` field, joined by newlines. Without a `}` the lines reach to the end, and an `unclosedBlock` error is reported |
| GP-45 | Accessibility statements are valid in all eight diagram types. They may appear anywhere a top-level statement is valid (after the diagram declaration) |
| GP-46 | Duplicate `accTitle` or `accDescr` statements: the last value wins; a `deprecatedSyntax` diagnostic is emitted for the earlier occurrence |

---


## 14. Error Handling and Recovery

The parser is error-tolerant by design. It collects all diagnostics and produces a best-effort AST even when errors are present. This section specifies how errors are detected, reported, and recovered from at both the lexer and parser levels.

### 14.1 Diagnostic Model

| ID | Criteria |
|----|----------|
| EH-01 | Every diagnostic includes: severity, code (machine-readable string), human-readable message, source range, source line content (the full line of text containing the error), and an optional fix suggestion |
| EH-02 | Diagnostics are collected in source order (by start position) in the `MermaidParseResult.diagnostics` array |
| EH-03 | The parser never stops at the first error; it collects ALL diagnostics and returns them alongside the best-effort AST |
| EH-03a | The `semanticError` diagnostic category has severity `.error` and sets `isValid = false` |

#### Severity Levels

| Severity | Meaning | Effect on `isValid` |
|---|---|---|
| `error` | Cannot determine diagram type (no AST produced), or invalid syntax/structure (partial AST produced) | `isValid = false` |
| `warning` | Valid but suspicious or non-standard syntax | No effect on `isValid` |
| `info` | Deprecated syntax or informational notice | No effect on `isValid` |

#### Diagnostic Codes (MermaidDiagnosticCode)

| Code | Severity | Typical Cause |
|---|---|---|
| `fatalError` | `error` | Unknown diagram type, empty input, no declaration found (AST is `nil`) |
| `syntaxError` | `error` | Invalid syntax on a specific line |
| `semanticError` | `error` | Valid syntax but questionable semantics (circular refs, cross-composite transitions) |
| `deprecatedSyntax` | `info` | Using deprecated or redefined syntax |
| `unknownToken` | `warning` | Unrecognized character or keyword |
| `depthLimitExceeded` | `error` | Blocks nested too deeply to parse; the innermost ones are skipped |
| `unsupportedDiagram` | `warning` | `MermaidRenderer` cannot draw this type of diagram yet. The parser itself never reports it |

### 14.2 Lexer Error Recovery

| ID | Criteria |
|----|----------|
| EH-04 | On unrecognized character: emit `unknown` token, emit `unknownToken` diagnostic, advance one character, continue scanning |
| EH-05 | On unterminated string literal: emit `stringLiteral` token to end of line, emit `syntaxError` diagnostic ("Unterminated string literal"), continue scanning from next line |
| EH-06 | On unterminated directive (`%%{` without `}%%`): emit `directiveOpen` token, emit `directiveContent` for remaining text on line, emit `syntaxError` diagnostic ("Unterminated directive; expected `}%%`"), continue scanning |
| EH-07 | On null byte or invalid control character: emit `unknown` token, emit `unknownToken` diagnostic, advance past it |
| EH-08 | The lexer never enters an infinite loop; on any unhandled case, it advances at least one character |

### 14.3 Parser Error Recovery Strategies

| ID | Criteria |
|----|----------|
| EH-09 | **Panic-mode recovery**: on a syntax error within a statement, the parser skips tokens until it reaches a synchronization point (newline, semicolon, `end`, or closing brace), records the skipped range in the diagnostic, and resumes parsing |
| EH-10 | **Block-level recovery**: on an unclosed block construct (`subgraph`, `loop`, `alt`, `opt`, `par`, `critical`, `break`, `state {`, `namespace {`), the parser implicitly inserts the missing terminator at end of input or at the next block-level keyword that is inconsistent with nesting; a `syntaxError` diagnostic is emitted identifying the unclosed block and its start position |
| EH-11 | **Statement-level recovery**: on a malformed statement that cannot be parsed as any valid construct, the parser skips to the next newline or semicolon, records the skipped text in the diagnostic, and continues. Flowcharts, sequence, class, state and ER diagrams report it as an `unexpectedToken` warning that quotes the text, also for Mermaid syntax they do not support yet. A statement they do not know adds nothing to the diagram, and a multi-line note is left out as a whole. An error about a skipped statement covers all of it |
| EH-12 | **Missing-reference recovery**: on a reference to an undeclared node, participant, state, or entity, the parser creates an implicit declaration with default properties; no diagnostic is emitted (implicit declaration is standard Mermaid behavior) |
| EH-13 | Skipped content (from panic-mode or statement-level recovery) is recorded in the diagnostic's `sourceLineContent` field for debugging |

### 14.4 Per-Diagram Error Recovery

#### Flowchart

| ID | Criteria |
|----|----------|
| EH-14 | Unmatched `subgraph` without `end`: implicitly close at end of input; emit `syntaxError` |
| EH-15 | Invalid edge syntax (e.g., `A --> --> B`): skip the malformed edge statement; emit `syntaxError` |
| EH-16 | Unrecognized shape delimiter (e.g., `A{[text]}`): fall back to `.rectangle` shape; emit `unknownToken` warning |
| EH-17 | `end` ambiguity: if `end` could be both block terminator and node ID, prioritize block terminator; emit `info` diagnostic suggesting workarounds |

#### Sequence Diagram

| ID | Criteria |
|----|----------|
| EH-18 | Unmatched control flow block (`loop`, `alt`, etc.) without `end`: implicitly close at end of input; emit `syntaxError` |
| EH-19 | Invalid arrow syntax: fall back to solid/none/forward arrow type; emit `syntaxError` |
| EH-20 | Missing message text after colon: accept empty message; emit `warning` diagnostic |
| EH-21 | `end` matching wrong block type: each `end` closes the innermost block regardless of type; if a block type mismatch is suspected (e.g., `alt` closed by `end` that was expected by inner `loop`), emit `warning` |

#### Class Diagram

| ID | Criteria |
|----|----------|
| EH-22 | Unmatched `{` in class body without `}`: implicitly close at end of input or next class declaration; emit `syntaxError` |
| EH-23 | Invalid member syntax (line inside class body that doesn't match attribute or method pattern): store as raw text member; emit `syntaxError` |
| EH-24 | Unrecognized relationship arrow: fall back to `.association` with solid line; emit `unknownToken` warning |

#### State Diagram

| ID | Criteria |
|----|----------|
| EH-25 | Unmatched `{` in composite state: implicitly close at end of input; emit `syntaxError` |
| EH-26 | `--` outside composite state context: emit `syntaxError` ("Concurrent separator `--` is only valid inside composite states") |
| EH-27 | `end note` without matching `note`: emit `syntaxError`; skip the tokens |

#### ER Diagram

| ID | Criteria |
|----|----------|
| EH-28 | Invalid cardinality marker combination: emit `syntaxError` ("Invalid cardinality marker"); skip the relationship line |
| EH-29 | Malformed attribute line (e.g., only one word, or key designation without preceding type/name): emit `syntaxError`; skip the line |
| EH-30 | Missing relationship label (no text after colon): accept with empty label; emit `warning` |

#### Gitgraph

| ID | Criteria |
|----|----------|
| EH-43 | Duplicate branch creation: emit `semanticError`; branch statement is skipped |
| EH-44 | Checkout non-existent branch: emit `semanticError`; checkout statement is skipped, `currentBranch` unchanged |
| EH-45 | Merge branch into itself: emit `semanticError`; merge statement is skipped |
| EH-46 | Merge when current or target branch has no commits: emit `semanticError`; merge statement is skipped |
| EH-47 | Cherry-pick non-existent commit: emit `semanticError`; cherry-pick statement is skipped |
| EH-48 | Cherry-pick merge commit without `parent:` property: emit `semanticError`; cherry-pick statement is skipped |
| EH-49 | Duplicate commit ID (from commit, merge, or cherry-pick): emit `semanticError`; the statement producing the duplicate is skipped |

#### Timeline

| ID | Criteria |
|----|----------|
| EH-50 | Event before any period: emit `syntaxError` ("Event has no associated period"); event is discarded |
| EH-51 | Unrecognized statement in timeline mode: emit `syntaxError`; line is skipped |

#### Gantt

| ID | Criteria |
|----|----------|
| EH-52 | Invalid `tickInterval` format: emit `syntaxError`; tickInterval remains unset |
| EH-53 | Invalid `weekday` or `weekend` value: emit `syntaxError`; default value used |
| EH-54 | Task line with no `:` separator: emit `syntaxError`; line is skipped |

### 14.5 Ambiguity Resolution Rules

The following table defines how the parser resolves syntactic ambiguities. These rules are deterministic — the same input always produces the same parse result.

| Ambiguity | Context | Resolution Rule |
|---|---|---|
| `end` as keyword vs. node ID | Flowchart, State (v1) | At statement start in a block context → block terminator. As target of edge → node ID. Use `End`, `END`, or quote to force node ID interpretation |
| `o` as node ID vs. edge circle marker | Flowchart | After `--` → edge marker (`--o`). As bare identifier at statement start → node ID. Between two identifiers without `--` prefix → node ID |
| `x` as node ID vs. edge cross marker | Flowchart | Same rules as `o`: after `--` → edge marker (`--x`). Otherwise → node ID |
| `--` as edge vs. concurrent separator | State diagram | Inside composite `{}` body, on its own line → concurrent separator. In transition context (`id1 -- id2`) → not valid (state uses `-->` only); emit diagnostic |
| `---` as frontmatter delimiter vs. extended edge | All | First non-blank content in file → frontmatter delimiter. After diagram declaration → extended solid edge (flowchart) or invalid (other diagrams) |
| `>` as arrow component vs. shape delimiter | Flowchart | After `--`, `..`, `==` → arrow component. After node ID + `[` or `(` → not relevant. As `>text]` → asymmetric shape delimiter |
| `%%{` as directive vs. comment | All | `%%{` specifically (percent-percent-brace) → directive opening. `%%` followed by any other character → line comment |
| `class` as CSS application vs. class keyword | Context-dependent | In flowchart: `class` followed by node IDs + class name → CSS class application. In class diagram: `class` followed by identifier → class declaration |
| `note` / `Note` as keyword vs. identifier | Sequence, State | In sequence: `Note` or `note` followed by `right of`, `left of`, or `over` → note keyword. In state: `note` followed by `right of` or `left of` → note keyword. Otherwise → identifier |
| `state` as keyword vs. state ID | State diagram | Followed by `"` (description) or identifier + `{` (composite) or identifier + `<<` (pseudo-state) → keyword. Otherwise → state ID |
| `participant` as keyword vs. participant name | Sequence | At statement start → keyword. In message `from`/`to` position → participant reference |
| `direction` as keyword vs. identifier | All directed diagrams | Followed by `TB`, `TD`, `BT`, `RL`, `LR` → direction keyword. Otherwise → identifier |
| `cherry-pick` as keyword vs. identifiers | Gitgraph | At statement start in gitgraph mode → single `kwCherryPick` keyword token (hyphen is part of token, not a separate operator). Precedent: `classDiagram-v2` (LX-82) |
| `branch` with keyword-like name | Gitgraph | `branch commit` creates a branch named `"commit"`. The token after `branch` is always the branch name. Use quotes to disambiguate: `branch "merge"` |

| ID | Criteria |
|----|----------|
| EH-31 | All ambiguities listed in the resolution table are resolved deterministically using the specified rules |
| EH-32 | When an ambiguity is resolved in a way that might surprise the user (e.g., `end` interpreted as block terminator instead of node ID), the parser emits an `info` diagnostic with a suggestion for the alternative interpretation |

### 14.6 Error Message Quality

| ID | Criteria |
|----|----------|
| EH-33 | Error messages include what was found: "Found '<token>' but expected <expected>" |
| EH-34 | Error messages include what was expected: "Expected a node ID or shape delimiter after '-->' arrow" |
| EH-35 | Error messages reference the source location: "at line X, column Y" (derived from `SourceRange`) |
| EH-36 | Fix suggestions are provided for common mistakes: "Did you mean `-->` instead of `->>`?" (only when confident in the suggestion) |
| EH-37 | Unclosed block diagnostics reference the opening: "Unclosed `subgraph` started at line X; insert `end` to close" |
| EH-38 | Duplicate definition diagnostics reference both declarations: "Node 'A' redefined at line X; previous definition at line Y" |

### 14.7 Partial Parse Guarantees

| ID | Criteria |
|----|----------|
| EH-39 | Even with errors, the parser produces a best-effort AST containing all successfully parsed constructs |
| EH-40 | Successfully parsed nodes, edges, participants, messages, states, entities, and relationships are included in the AST regardless of errors in other parts of the diagram |
| EH-41 | Regions that failed to parse are omitted from the AST; the corresponding diagnostics identify the skipped regions |
| EH-42 | The relative order of successfully parsed elements is preserved in the AST |

---

## 15. Source Position Tracking

Source position tracking is a first-class feature of the parser. Every token and every AST node carries its exact position in the original source text, enabling downstream tools to implement error highlighting, go-to-definition, code navigation, and source mapping.

| ID | Criteria |
|----|----------|
| SR-01 | `SourcePosition` has three fields: `offset: Int` (UTF-8 byte offset, 0-based), `line: Int` (0-based), and `column: Int` (0-based) |
| SR-02 | `SourceRange` has two fields: `start: SourcePosition` and `end: SourcePosition` |
| SR-03 | The `end` position is exclusive: it points to the position immediately after the last character of the construct |
| SR-04 | Every `MermaidToken` carries a `range: SourceRange` spanning its exact lexeme |
| SR-05 | Every AST node carries a `range: SourceRange` spanning its entire syntactic construct |
| SR-06 | For single-line constructs (e.g., an edge statement), the source range spans from the first word to the last word of the statement; blanks and comments behind it do not belong to it |
| SR-07 | For multi-line constructs (e.g., subgraphs, composite states, class bodies, control flow blocks), the source range spans from the opening keyword to the closing `end` or `}` |
| SR-08 | For implicitly closed constructs (missing `end`/`}`), the source range ends at the position where the implicit close was inserted |
| SR-09 | Tab characters advance the column by 1 (one tab = one column) |
| SR-10 | Multi-byte Unicode characters (including multi-code-point grapheme clusters like emoji) advance the column by 1 per grapheme cluster |
| SR-11 | Line endings (`\n`, `\r\n`, `\r`) are all treated as a single newline: the line counter increments by 1 regardless of line ending style |
| SR-12 | Mixed line endings within a single file are handled correctly; each line ending increments the line counter by 1 |
| SR-13 | A UTF-8 BOM at the start of the file does not affect column numbering (it is silently consumed before position tracking begins) |
| SR-14 | `SourceRange` for the root diagram AST node spans the entire input from line 0, column 0 to the last character |
| SR-15 | `SourcePosition` and `SourceRange` conform to `Comparable`; positions are ordered by line first, then column |

---

## 16. Frontmatter and Directive Parsing

### 16.1 Frontmatter

| ID | Criteria |
|----|----------|
| FD-01 | Frontmatter is recognized when `---` appears as the very first non-empty content in the source (after optional BOM and whitespace-only lines) |
| FD-02 | The opening `---` must be the only non-whitespace content on its line |
| FD-03 | The closing `---` must also be the only non-whitespace content on its line. It is indented like the opening one or not at all. With any other indentation it belongs to the YAML |
| FD-04 | Content between the `---` delimiters is parsed as YAML |
| FD-05 | The parser implements a YAML subset sufficient for Mermaid configuration: scalar strings, integers, floats, booleans, null, objects (maps), and arrays (sequences) |
| FD-06 | YAML indentation within frontmatter is significant and must be consistent (spaces only, no tabs for indentation) |
| FD-07 | Tabs in YAML indentation produce a `syntaxError` diagnostic |

#### Frontmatter AST Representation

| AST Type | Fields | Purpose |
|---|---|---|
| `FrontmatterConfig` | `title: String?`, `diagramConfig: YAMLValue?`, `rawYAML: YAMLValue`, `range: SourceRange` | Parsed frontmatter |

| ID | Criteria |
|----|----------|
| FD-08 | The `title` field is extracted from the `title` YAML key. The first key shows how far the top-level keys are indented |
| FD-09 | The theme value is extracted by consumers from the `diagramConfig` field (path: `config.theme` within YAML); it is not a top-level field on `FrontmatterConfig` |
| FD-10 | Theme variable overrides are extracted by consumers from the `diagramConfig` field (path: `config.themeVariables` within YAML); they are not top-level fields on `FrontmatterConfig` |
| FD-11 | Per-diagram config objects are extracted from `config.flowchart`, `config.sequence`, `config.class`, `config.state`, `config.er`, `config.gitgraph`, `config.timeline`, `config.gantt` |
| FD-12 | The complete parsed YAML dictionary is stored in `rawYAML` for consumers that need non-standard fields |
| FD-13 | Unknown YAML keys are stored in `rawYAML` but do not produce diagnostics (forward compatibility) |

#### Frontmatter Edge Cases

| ID | Criteria |
|----|----------|
| FD-14 | Missing closing `---`: the parser treats the content to end of file as frontmatter, emits a `syntaxError` diagnostic ("Unterminated frontmatter; expected closing `---`"), and attempts to parse whatever follows as diagram content |
| FD-15 | Invalid YAML within frontmatter: the parser emits a `syntaxError` diagnostic with the YAML parse error, stores `nil` for `FrontmatterConfig`, and continues parsing diagram content after the closing `---` |
| FD-16 | Empty frontmatter block (`---\n---`): valid; produces a `FrontmatterConfig` with all fields `nil` and empty `rawYAML` |
| FD-17 | Frontmatter containing `---` within a YAML string value: the YAML parser handles this correctly (the closing `---` must be on its own line, indented as FD-03 says) |
| FD-18 | Frontmatter with only a `title` field: valid; other fields are `nil` |

### 16.2 Directives

| ID | Criteria |
|----|----------|
| FD-19 | Inline directives use the syntax `%%{init: {JSON}}%%` |
| FD-20 | The content between `%%{` and `}%%` is extracted and parsed as JSON |
| FD-21 | Directives can appear above or below the diagram declaration line |
| FD-22 | Multiple directives are allowed; each is parsed independently and merged in order (later values override earlier) |
| FD-23 | When both frontmatter and directives are present, directive values override frontmatter values |
| FD-24 | Invalid JSON within a directive: emit `syntaxError` diagnostic ("Invalid JSON in directive"); the directive is discarded but parsing continues |

#### Directive AST Representation

| AST Type | Fields | Purpose |
|---|---|---|
| `Directive` | `type: DirectiveType`, `content: YAMLValue`, `range: SourceRange` | Parsed directive |

| ID | Criteria |
|----|----------|
| FD-25 | Each directive is stored as a `Directive` AST node in the diagram's `directives` array |
| FD-26 | The merged config from frontmatter + directives is accessible on the root diagram node; consumers can use it to configure downstream behavior |

---

## 17. Unicode and Internationalization

| ID | Criteria |
|----|----------|
| UC-01 | The parser accepts UTF-8 encoded input; other encodings are not supported and produce undefined behavior |
| UC-02 | Unicode letters (Unicode category L: Lu, Ll, Lt, Lm, Lo) are valid in identifiers |
| UC-03 | Unicode digits (Unicode category Nd) are valid in identifiers |
| UC-04 | Unicode characters in any category are valid within string literals (double-quoted and Markdown) |
| UC-05 | Emoji characters (including multi-code-point sequences with ZWJ) are valid within string literals |
| UC-06 | Emoji characters in identifiers: the parser does not accept emoji as identifier characters (they are not in categories L or N); emoji in an identifier position produce an `unknown` token |
| UC-07 | Combining characters (Unicode category M) following a base letter are treated as part of the same grapheme cluster and the same identifier token |
| UC-08 | A UTF-8 BOM (`U+FEFF`, byte sequence `EF BB BF`) at the start of input is silently consumed; it does not affect parsing or position tracking |
| UC-09 | Bidirectional text (RTL characters like Arabic or Hebrew) in labels is stored as-is; text directionality is a rendering concern |
| UC-10 | The parser does not perform Unicode normalization (NFC/NFD) on identifiers; `é` (U+00E9, precomposed) and `é` (U+0065 U+0301, decomposed) are treated as distinct identifiers |
| UC-11 | HTML entities in label text (`#amp;`, `#lt;`, `#gt;`, `#quot;`, `#<number>;`) are stored as-is in the AST; decoding is the consumer's responsibility |
| UC-12 | Supplementary plane characters (U+10000 and above, e.g., mathematical symbols, historic scripts) are valid within string literals |
| UC-13 | Invalid UTF-8 byte sequences produce `unknown` tokens with `unknownToken` diagnostics; the parser advances past the invalid bytes and continues |
| UC-14 | Zero-width characters (U+200B zero-width space, U+200C ZWNJ, U+200D ZWJ, U+FEFF after BOM position) within identifiers: zero-width space and ZWNJ are not valid identifier characters and produce token boundaries; ZWJ within emoji sequences is handled as part of the grapheme cluster within string literals |
| UC-15 | Identifiers that appear visually identical but differ in Unicode composition (homoglyph attacks) are treated as distinct; the parser does not warn about confusable identifiers |

---

## 18. Performance Requirements

Performance targets are for parse-only operations (lexing + parsing to produce AST), measured on Apple M1 or later hardware. These do not include rendering or layout time.

### 18.1 Throughput Targets

| Input Size | Lines | ~Nodes/Messages | Lex Time | Parse Time | Total (Lex+Parse) | Peak Memory |
|---|---|---|---|---|---|---|
| Tiny | 10 | 5 | < 0.5ms | < 1ms | < 1.5ms | < 0.5MB |
| Small | 50 | 25 | < 2ms | < 5ms | < 7ms | < 1MB |
| Medium | 100 | 50 | < 5ms | < 10ms | < 15ms | < 3MB |
| Large | 500 | 200 | < 20ms | < 40ms | < 60ms | < 10MB |
| Very Large | 1000 | 500 | < 40ms | < 100ms | < 140ms | < 25MB |
| Stress | 5000 | 2000+ | < 150ms | < 400ms | < 550ms | < 75MB |

| ID | Criteria |
|----|----------|
| PP-01 | Lexing time scales linearly with input size (O(n) where n is the number of characters) |
| PP-02 | Parsing time scales linearly with the number of tokens for non-nested diagrams; for nested diagrams (subgraphs, composite states), time scales linearly with the depth × breadth product |
| PP-03 | The total lex + parse time for each input size category meets or exceeds the targets in the table above |
| PP-04 | Peak memory usage during parsing does not exceed the limits in the table above |
| PP-11 | Lexing time scales linearly for unusual texts too, such as a long row of `.`, `-` or `=` that is no arrow, or many strings without an end |

### 18.2 Async and Cancellation

| ID | Criteria |
|----|----------|
| PP-05 | The async `parse` method supports cooperative cancellation via Swift structured concurrency (`Task.isCancelled` / `Task.checkCancellation()`) |
| PP-06 | Cancellation checks occur at natural boundaries (between statements, between diagram sections, between tokens in the lexer) at a frequency of at least once per 1000 tokens |
| PP-07 | When cancelled, the async parser throws `CancellationError`; any partial AST is discarded |
| PP-08 | The synchronous `parse` method does not check for cancellation and runs to completion |

### 18.3 Thread Safety

| ID | Criteria |
|----|----------|
| PP-09 | Multiple `MermaidLexer` and `MermaidParser` instances can operate concurrently from different actors/threads without contention |
| PP-10 | The parser uses no global mutable state; all state is stack-local or instance-scoped |

---


## 19. Test Catalog

This section provides representative Mermaid source snippets with expected parse results. Each test case specifies the input, a summary of the expected AST, and any expected diagnostics. These serve as both acceptance verification and implementer reference.


### 19.9 Cross-Cutting Test Cases

#### TC-CC-01: YAML Frontmatter

```mermaid
---
title: My Diagram
config:
  theme: dark
  themeVariables:
    primaryColor: "#ff0000"
---
flowchart TD
    A --> B
```

**Expected AST:** `FrontmatterConfig(title: "My Diagram", diagramConfig: .object([("theme", .string("dark")), ("themeVariables", .object([("primaryColor", .string("#ff0000"))]))]), rawYAML: ...)`. Flowchart with one edge.
**Expected Diagnostics:** None

---

#### TC-CC-02: Inline Directive

```mermaid
%%{init: {"theme": "forest", "flowchart": {"curve": "linear"}}}%%
flowchart TD
    A --> B
```

**Expected AST:** Directive with content `{theme: "forest", flowchart: {curve: "linear"}}`. Flowchart with one edge.
**Expected Diagnostics:** None

---

#### TC-CC-03: Frontmatter and Directive Merge

```mermaid
---
config:
  theme: dark
---
%%{init: {"theme": "forest"}}%%
flowchart TD
    A --> B
```

**Expected AST:** Frontmatter `diagramConfig` contains `theme: "dark"`. Directive content contains `theme: "forest"`. Consumers merge configs; directive overrides frontmatter (theme = "forest").
**Expected Diagnostics:** None

---

#### TC-CC-04: Empty Input

```
```

**Expected AST:** `nil` (no diagram produced).
**Expected Diagnostics:** `[error(fatalError): "No diagram content"]`

---

#### TC-CC-05: Comment-Only Input

```mermaid
%% Just a comment
%% Another comment
```

**Expected AST:** `nil`.
**Expected Diagnostics:** `[error(fatalError): "No diagram declaration found; input contains only comments"]`

---

#### TC-CC-06: Unknown Diagram Type

```mermaid
unknownDiagram
    A --> B
```

**Expected AST:** `nil`.
**Expected Diagnostics:** `[error(fatalError): "Unknown diagram type: 'unknownDiagram'"]`

---

#### TC-CC-07: BOM at Start of File

```
\uFEFFflowchart TD
    A --> B
```

**Expected AST:** Flowchart with one edge. BOM silently consumed.
**Expected Diagnostics:** None

---

#### TC-CC-08: Mixed Line Endings

```
flowchart TD\r\n    A --> B\n    C --> D\r    E --> F
```

**Expected AST:** Flowchart with three edges. All line ending styles handled.
**Expected Diagnostics:** None

---

#### TC-CC-09: Inline Comment After Statement

```mermaid
flowchart TD
    A --> B %% this is a comment
    C --> D
```

**Expected AST:** Two edges: `A→B`, `C→D`. Inline comment does not affect parsing.
**Expected Diagnostics:** None

---

#### TC-CC-10: Multiple Errors in One Diagram

```mermaid
flowchart TD
    A --> --> B
    subgraph missing
        C --> D
    A -.-> E
```

**Expected AST:** Best-effort: nodes C, D, A, E. Edge `C→D`, edge `A→E`. Malformed edge skipped, subgraph implicitly closed.
**Expected Diagnostics:** `[syntaxError: "Unexpected '-->' at line 2", syntaxError: "Unclosed 'subgraph' started at line 3"]`

---

#### TC-CC-11: Accessibility Statements

```mermaid
flowchart TD
    accTitle: My Diagram Title
    accDescr: A brief description
    A --> B
```

**Expected AST:** `FlowchartDiagram` with `accessibilityTitle: "My Diagram Title"`, `accessibilityDescription: "A brief description"`. One edge `A→B`.
**Expected Diagnostics:** None

---

#### TC-CC-12: Multi-line Accessibility Description

```mermaid
sequenceDiagram
    accTitle: Sequence Title
    accDescr {
        This is a multi-line
        accessibility description
    }
    Alice->>Bob: Hello
```

**Expected AST:** `SequenceDiagram` with `accessibilityTitle: "Sequence Title"`, `accessibilityDescription: "This is a multi-line\naccessibility description"`. One message.
**Expected Diagnostics:** None

---

#### TC-CC-13: Accessibility in ER Diagram

```mermaid
erDiagram
    accTitle: ER Title
    CUSTOMER ||--o{ ORDER : places
```

**Expected AST:** `ERDiagram` with `accessibilityTitle: "ER Title"`. One relationship.
**Expected Diagnostics:** None

---


## 20. AC ID Reference Index

| Prefix | Section or document | Description | Count |
|---|---|---|---|
| OV- | 1. Overview | Package scope and pipeline | 5 |
| PK- | 2. Package & Distribution | SPM, targets, dependencies | 10 |
| API- | 3. Public API Surface | Lexer, parser, AST, diagnostic types | 26 |
| LX- | 4. Lexer (Tokenization) | Token kinds, whitespace, strings, context modes | 88 |
| GP- | 5. General Parsing Rules | Declaration detection, statements, labels, accessibility | 46 |
| FP- | `mermaid-flowchart-acceptance-criteria.md` | Nodes, edges, subgraphs, styles | 73 |
| SP- | `mermaid-sequence-acceptance-criteria.md` | Participants, messages, blocks, notes | 81 |
| CP- | `mermaid-class-acceptance-criteria.md` | Classes, members, relationships, namespaces | 69 |
| STP- | `mermaid-state-acceptance-criteria.md` | States, transitions, composites, regions | 61 |
| EP- | `mermaid-er-acceptance-criteria.md` | Entities, relationships, attributes | 44 |
| GIT- | `mermaid-gitgraph-acceptance-criteria.md` | Commits, branches, merges, cherry-picks | 67 |
| TL- | `mermaid-timeline-acceptance-criteria.md` | Sections, periods, events | 41 |
| GT- | `mermaid-gantt-acceptance-criteria.md` | Tasks, dependencies, excludes, configuration | 48 |
| EH- | 14. Error Handling & Recovery | Diagnostics, recovery strategies, ambiguity | 55 |
| SR- | 15. Source Position Tracking | Positions, ranges, Unicode handling | 15 |
| FD- | 16. Frontmatter & Directives | YAML frontmatter, JSON directives, merge | 26 |
| UC- | 17. Unicode & Internationalization | Unicode categories, BOM, grapheme clusters | 15 |
| PP- | 18. Performance Requirements | Throughput, memory, cancellation, thread safety | 11 |
| TC- | 19. Test Catalog, and the end of each diagram document | Concrete test cases with expected results | 138 |
| FR- | 21. File Reader | Reading a diagram from a file | 10 |
| IN-, E2E- | 22. Integration & End-to-End | Whole diagrams | 23 |
| AC-GAP- | 23. Identified Gaps / Out of Scope | What is not covered | 35 |
| — | **Total** | | **~980** |

---


## 21. File Reader

| ID | Criteria |
|----|----------|
| FR-01 | `parseFile(at url: URL) throws -> MermaidParseResult` reads file and returns identical result to `parse(_:)` on file content |
| FR-02 | Async variant `parseFile(at url: URL) async throws -> MermaidParseResult` supports cooperative cancellation |
| FR-03 | UTF-8 BOM at file start is stripped before lexing (consistent with LX-69) |
| FR-04 | Non-existent file throws `SourceFileError.fileNotFound(URL)` |
| FR-05 | Non-UTF-8 file throws `SourceFileError.invalidEncoding(URL)` |
| FR-06 | CRLF and CR-only line endings passed to lexer as-is for normalization by LX-77/SR-11 |
| FR-07 | `SourceFileError` (from ParserCore) conforms to `Error`, `Sendable`, `Equatable`, `Codable` |
| FR-08 | No maximum file size limit at API level; performance targets in §18 apply |
| FR-09 | On iOS, sandbox restrictions surface underlying Foundation errors |
| FR-10 | File Reader is stateless; concurrent calls are safe |


## 22. Integration & End-to-End

### Integration

| ID | Criteria |
|----|----------|
| IN-01 | Fixture `flowchart_simple.mermaid` — `isValid: true`, `.flowchart` diagram, empty diagnostics |
| IN-02 | Fixture `sequence_all_arrows.mermaid` — `SequenceDiagram` with 10 standard + 16 half-arrow messages |
| IN-03 | Fixture `class_full.mermaid` — `ClassDiagramAST` with all classes, members, relationships, annotations |
| IN-04 | Fixture `state_concurrent.mermaid` — `StateDiagram` with correct `ConcurrentRegion` counts |
| IN-05 | Fixture `er_all_cardinalities.mermaid` — `ERDiagram` with all 16 cardinality combinations |
| IN-06 | `tokenize(_:)` then `parse(tokens:)` produces AST identical to `parse(_:)` directly |
| IN-07 | Streaming `tokenize(_:) -> MermaidTokenSequence` produces same token order as array `tokenize(_:) -> [MermaidToken]` |
| IN-08 | Fixture with YAML frontmatter + inline directive — both present, directive overrides shared keys |
| IN-09 | Comment-only preamble before valid declaration — `isValid: true`, no error diagnostic |
| IN-10 | Multiple syntax errors — `isValid: false`, best-effort AST, one diagnostic per error in source order |
| IN-11 | Fixture `gitgraph_branching.mermaid` — `GitgraphDiagram` with correct commit parentage, branch tracking, and merge topology |
| IN-12 | Fixture `timeline_sections.mermaid` — `TimelineDiagram` with correct section grouping, period-event association, and multi-line event continuation |
| IN-13 | Fixture `gantt_dependencies.mermaid` — `GanttDiagram` with correct task dependencies (`after`/`until`), excludes handling, multi-section layout, and tag combinations |

### End-to-End

| ID | Criteria |
|----|----------|
| E2E-01 | Valid Mermaid for any diagram type produces `isValid: true`, non-nil `Diagram`, empty diagnostics |
| E2E-02 | Root diagram AST `range` spans from first line through last non-whitespace character |
| E2E-03 | Token ranges cover every non-whitespace character with no gaps or overlaps; only `eof` starts past last char |
| E2E-04 | Node IDs reachable via AST walk match IDs from `identifier` token scan (excluding keywords/arrows/literals) |
| E2E-05 | "Very Large" tier (1000 lines, 500 nodes) parses within §18.1 timing budget with valid AST |
| E2E-06 | `isValid: false` iff at least one `.error` diagnostic exists; `isValid: true` otherwise |
| E2E-07 | Async and sync `parse(_:)` produce identical results when task is not cancelled |
| E2E-08 | Concurrent parse on different instances with different inputs — independent, correct, no data races |
| E2E-09 | All test cases in §19 pass when executed as XCTest/Swift Testing functions |
| E2E-10 | Official Mermaid.js documentation examples parse with `isValid: true` and no `.error` diagnostics |


## 23. Identified Gaps / Out of Scope

> Rendering, layout, export, and UI concerns are excluded (see Section 1). This section tracks parser-level gaps.

| ID | Description | Impact |
|----|-------------|--------|
| AC-GAP-001 | **No `block` diagram type (Mermaid v10+)** — Fatal "Unknown diagram type" diagnostic | Block diagram consumers must wait for future version |
| AC-GAP-002 | **No `mindmap` type** — Fatal diagnostics | Mindmap receives no partial AST |
| AC-GAP-003 | **No `xychart-beta` or `sankey-beta` types** — Fatal diagnostics | Beta diagram consumers unserved |
| AC-GAP-004 | **No `stateDiagram` v1 composite state syntax** — v1 `end`-delimited composites may produce incorrect ASTs | Users should migrate to `stateDiagram-v2` |
| AC-GAP-005 | **No icon/image URL validation** — `IconConfig`/`ImageConfig` parsed but not validated | Invalid icons/URLs silently stored |
| AC-GAP-006 | **No CSS property validation in `classDef`/`style`** — Raw `[String: String]` stored | Invalid CSS passes through silently |
| AC-GAP-007 | **No `sequenceDiagram` direction statement** — Produces `syntaxError` diagnostic | Sequence diagrams don't support layout direction |
| AC-GAP-008 | **No directive support beyond `%%{init:...}%%`** — Unknown keys passed through | Forward-compatible but no type safety |
| AC-GAP-009 | **No multi-file or `include` support** — Single string input only | Multi-file composition requires pre-assembly |
| AC-GAP-010 | **Half-arrow tokens deferred to P2** — Token kinds declared but emit `unknown` with `.warning` in P1 | Advanced sequence diagrams limited in P1 |
| AC-GAP-011 | **No `[|key:value|label]` VERTEX_WITH_PROPS syntax** — Flowchart property-carrying nodes not parsed | Niche feature; consumers can use `@{...}` extended shape syntax instead |
| AC-GAP-012 | **No `linkStyle N interpolate curveType` clause** — Interpolation method on edges not parsed | Rendering concern primarily; raw CSS fallback via properties dict |
| AC-GAP-013 | **No `BR` direction modifier** — Bottom-right direction not recognized | Rare direction; `TB`, `BT`, `LR`, `RL` cover standard use |
| AC-GAP-014 | **No `par_over` sequence block kind** — It is read as `par` | Mermaid draws its branches at one height; here they stand one below the other |
| AC-GAP-015 | **No `properties`/`details` sequence statements** — Structured data attachments to participants not parsed | Rarely used in practice |
| AC-GAP-016 | **No floating state notes** — `note "text" as stateId` syntax not supported | Only positioned notes (`note right of`/`note left of`) supported |
| AC-GAP-018 | **No `click` statements in state diagrams** — Click actions on states not parsed | State click confirmed in Mermaid `stateDb.ts` but deferred to P2 |
| AC-GAP-019 | **No `MD_PARENT` (`u`) ER cardinality marker** — Undirected parent marker not recognized | Rare ER extension |
| AC-GAP-020 | **No `:::` style on ER entities** — ER entity styling via style separator not parsed | ER styling confirmed in `erDb.ts` (addClass, setClass, addCssStyles) but deferred to P2 |
| AC-GAP-022 | **`@` lookahead conflict: LINK_ID vs SHAPE_DATA** — `@` prefix ambiguity between edge IDs and extended shape syntax | Requires multi-token lookahead; edge ID + `@{` shape data co-occurrence deferred |
| AC-GAP-023 | **No `clickActions` on StateDiagram in v1** — Field reserved in type but always empty | Click handling for states deferred to P2 |
| AC-GAP-024 | **No styling fields on ERDiagram in v1** — `styleDefinitions`, `classApplications` fields not present | ER styling support deferred to P2 |
| AC-GAP-025 | **No `callback` (legacy click) in class diagrams** — Legacy callback keyword syntax not parsed | Modern `click` with URL/callback supported |
| AC-GAP-027 | **No `hide empty description` in state diagrams** — Rendering directive not parsed | Rendering concern; no AST impact beyond a boolean flag |
| AC-GAP-028 | **No `scale N width` in state diagrams** — Scale directive not parsed | Rendering concern; no AST impact |
| AC-GAP-031 | **No mixed `.-`/`-.` ER identification lines** — Only `--` (identifying) and `..` (non-identifying) recognized | Hybrid identification markers deferred |
| AC-GAP-032 | **No `+`/`-` activation on non-standard arrow types** — Activation shorthand only confirmed on standard arrows | Edge case with cross/async/half-arrow types |
| AC-GAP-033 | **No `()` central connection** — `()` beside a sequence arrow is left out with a warning (SP-25) | The line ends as others do |
| AC-GAP-034 | **No `[*]` inside class bodies** — Star-bracket notation inside class member blocks not handled | Edge case; no standard meaning in class diagrams |
| AC-GAP-035 | **No nested `{` inside class bodies** — Brace nesting beyond one level not parsed | Complex member types deferred |
| AC-GAP-036 | **No COMPOSIT_STATE vs ID disambiguation for state names with colons** — State IDs containing colons may conflict with description syntax | Requires careful lookahead in state lexer |
| AC-GAP-037 | **`end` as final edge target inside subgraph** — `A --> end` inside subgraph body resolves as block terminator, not node ID | Same as EH-17 workaround guidance (capitalize or quote) |
| AC-GAP-038 | **Minor missing AST fields** — Small fields (e.g., `StateDiagram.hideEmptyDescription`, `StateDiagram.scale`) not yet integrated | Low impact; rendering-oriented fields deferred |
| AC-GAP-039 | **No `gitGraph` parallel commits layout** — `parallelCommits` config option not exposed in AST | Rendering concern; consumers extract from `diagramConfig` |
| AC-GAP-040 | **No per-branch theme colors in gitGraph** — Per-branch color overrides from config not parsed into AST | Theme colors are rendering config; consumers extract from `diagramConfig` |


## 24. Data Model Reference

> This section consolidates all public type definitions. Detailed per-diagram AST field tables are in §6.1, §7.1, §8.1, §9.1, §10.1, §11.1, §12.1, §13.1. Shared types from Review Findings are promoted here as normative.

### Root Result Types

| Type | Description |
|------|-------------|
| `MermaidParseResult` | `diagram: Diagram?`, `tokens: [MermaidToken]`, `diagnostics: DiagnosticCollection`, `isValid: Bool` |
| `Diagram` | Enum: `.flowchart`, `.sequence`, `.classDiagram`, `.state`, `.erDiagram`, `.gitgraph`, `.timeline`, `.gantt` |
| `MermaidDirection` | Enum: `.topToBottom` (TB/TD), `.bottomToTop` (BT), `.leftToRight` (LR), `.rightToLeft` (RL). For class, state and ER diagrams. Flowcharts, gitgraphs and timelines have enums of their own |

### Shared Styling Types

| Type | Key Fields |
|------|------------|
| `StyleDefinition` | `name: String`, `properties: [String: String]`, `range: SourceRange` |
| `InlineStyle` | `targetNodeId: String`, `properties: [String: String]`, `range: SourceRange` |
| `ClassApplication` | `nodeIds: [String]`, `className: String`, `range: SourceRange` |
| `LinkStyle` | `target: LinkStyleTarget`, `properties: [String: String]`, `range: SourceRange` |
| `ClickAction` | `nodeId: String`, `action: ClickActionType`, `tooltip: String?`, `range: SourceRange` |

### Class Diagram Member Model

> **Note:** Class diagram members are represented by the unified `ClassMember` struct (defined in Section 8.1).
> The `isMethod: Bool` field distinguishes methods from attributes. `isAbstract` (`*`) and `isStatic` (`$`) handle the
> modifiers. The `ClassMethod` type that previously appeared here has been **removed** to resolve the
> conflict with `ClassMember` (see Amendment A-002).

### Directive & Link Style Types

| Type | Key Fields |
|------|------------|
| `DirectiveType` | Enum: `.initialize` (raw value `"init"`) |
| `LinkStyleTarget` | Enum: `.index(Int)`, `.defaultStyle` |
| `MermaidAutonumber` | `isEnabled: Bool`, `start: Int?` (nil = the count goes on), `step: Int?` (nil = 1 behind a new start), `range: SourceRange`. Canonical struct definition in Updated Structs section |

```swift
public enum DirectiveType: String, Sendable, Equatable {
    case initialize = "init"  // %%{init: {...}}%%
}

public enum LinkStyleTarget: Sendable, Equatable {
    case index(Int)
    case defaultStyle
}

// MermaidAutonumber — canonical definition is in the Updated Structs section below.
// `start` and `step` are Int? (nil when `autonumber` is used without arguments).
// See SP-66, SP-76a for usage.
```

### Frontmatter & Directive Types

| Type | Key Fields |
|------|------------|
| `YAMLValue` | Recursive enum: `.string`, `.int`, `.double`, `.bool`, `.null`, `.array`, `.object` |
| `FrontmatterConfig` | `title: String?`, `diagramConfig: YAMLValue?`, `rawYAML: YAMLValue`, `range` |
| `Directive` | `type: DirectiveType`, `content: YAMLValue`, `range` |

### MermaidToken & Diagnostic Types

| Type | Key Fields |
|------|------------|
| `MermaidToken` | `kind: MermaidTokenKind`, `lexeme: String`, `range: SourceRange` |
| `Diagnostic` | `severity: Severity`, `message: String`, `range: SourceRange`, `code: String?`, `sourceLineContent: String`, `fixSuggestion: String?` |
| `SourceRange` | `start: SourcePosition`, `end: SourcePosition` (exclusive, 0-based line/column) |

---

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above.

### 1. Corrections

- **Parallelogram/Trapezoid Token Collision:** RESOLVED — The four trapezoid-specific token kinds (`trapezoidOpen`, `trapezoidClose`, `trapezoidAltOpen`, `trapezoidAltClose`) are REMOVED. The lexer emits only four delimiter tokens: `slashBracketOpen` (`[/`), `slashBracketClose` (`/]`), `backslashBracketOpen` (`[\`), `backslashBracketClose` (`\]`). The PARSER disambiguates shape by inspecting the closing delimiter: `[/text/]` = parallelogram, `[\text\]` = parallelogram alt, `[/text\]` = trapezoid, `[\text/]` = trapezoid alt. The lexer cannot disambiguate without backtracking.
- **CP-32 (Relationship count):** CORRECTED — "All **9** relationship arrow types" (not 8). The `ClassRelationshipType` enum has 9 cases: `.inheritance`, `.composition`, `.aggregation`, `.association`, `.link`, `.dependency`, `.realization`, `.dashed`, `.lollipop`.
- **LX-24 / Ambiguity table (`---` characterization):** CORRECTED — `---` is the STANDARD solid open edge (no arrowhead, `minLength: 1`), NOT an "extended" edge. An "extended" edge would be `----` (four dashes, `minLength: 2`). The ambiguity table entry is updated: "`---` after diagram declaration → standard solid open edge (flowchart)."
- **`semanticError` severity:** RESOLVED — The `semanticError` diagnostic category severity is changed from `warning` to `error`. Semantic errors (e.g., `[*] --> [*]` direct start-to-end transition, `deactivate` without matching `activate`) set `isValid = false`. The categories table is updated accordingly.
- **`Note` keyword case:** CLARIFIED — The lexer has TWO keyword tokens for notes: `kwNote` (lexeme `Note`, used in sequence diagrams) and `kwNoteLC` (lexeme `note`, used in state diagrams). In sequence diagram mode, only `kwNote` is recognized, also with a lowercase n (SP-78). In state diagram mode, only `kwNoteLC` (lowercase n) is recognized. These are context-sensitive per the diagram mode.
- **TC-FC-03 (Extended shape alias):** CLARIFIED — `diamond` is NOT a valid extended shape alias. The test case should use a valid alias from the canonical list. Valid aliases include: `proc` → `rect`, `pill` → `stadium`, `db` → `cyl`, `diam` → `diamond` (the canonical name IS `diam`, and `diamond` is the resolved name — the alias direction was stated backwards in the test).
- **FP-31 / FlowchartEdge sources/targets:** RESOLVED — Ampersand-expanded edges are ALWAYS materialized as individual `FlowchartEdge` nodes. `A & B --> C & D` produces exactly four edge nodes, each with `from: String` and `to: String` (single values, not arrays).
- **`deprecatedSyntax` diagnostic severity:** KEPT AS `info` — Duplicate node/participant redeclarations (FP-12, SP-16) produce `deprecatedSyntax` diagnostics at `info` severity. This is correct — these are informational notices, not warnings. `isValid` remains `true`.

### 2. Missing Definitions

```swift
/// Direction enum for class, state and ER diagrams, and for composite states
public enum MermaidDirection: Sendable, Equatable, Codable {
    case topToBottom           // TB, also TD (top-down, legacy alias)
    case bottomToTop           // BT
    case leftToRight           // LR
    case rightToLeft           // RL
}
// Note: "TD" maps to .topToBottom. Both "TB" and "TD" produce the same case.
// Direction keywords are tokenized as `identifier` tokens and recognized
// by the parser via lexeme comparison (they are NOT keyword tokens).

/// Direction enum for flowcharts and subgraphs. `TB` and `TD` mean the same
public enum FlowchartDirection: String, Sendable, Equatable, Codable {
    case TB, TD, BT, RL, LR
}

/// Style definition for classDef statements
public struct StyleDefinition: Sendable, Equatable, Codable {
    public let name: String                    // Class name (e.g., "default", "highlight")
    public let properties: [String: String]    // CSS-like property map (e.g., ["fill": "#f9f", "stroke": "#333"])
    public let range: SourceRange
}

/// Inline style for style statements targeting specific nodes
public struct InlineStyle: Sendable, Equatable, Codable {
    public let targetNodeId: String             // Single node ID (flowchart grammar targets one node per style statement)
    public let properties: [String: String]    // CSS-like property map
    public let range: SourceRange
}

/// Class application (applying a classDef to nodes)
public struct ClassApplication: Sendable, Equatable, Codable {
    public let nodeIds: [String]               // Nodes receiving the class
    public let className: String               // Name of the classDef to apply
    public let range: SourceRange
}

/// Link style for styling edges
public struct LinkStyle: Sendable, Equatable, Codable {
    public let target: LinkStyleTarget         // .index(Int) for specific edges or .defaultStyle for all edges
    public let properties: [String: String]    // CSS-like property map
    public let range: SourceRange
}

/// Click action for interactive behavior
public struct ClickAction: Sendable, Equatable, Codable {
    public let nodeId: String                  // Node that receives the click handler
    public let action: ClickActionType
    public let tooltip: String?                // Optional tooltip text
    public let range: SourceRange
}

public enum ClickActionType: Sendable, Equatable, Codable {
    case url(String)                           // Navigate to URL
    case callback(String)                      // JavaScript callback function name
}

/// Icon and Image configuration for extended node shapes
public struct IconConfig: Sendable, Equatable, Codable {
    public let name: String                    // Icon identifier
    public let position: String?               // Optional position hint
}

public struct ImageConfig: Sendable, Equatable, Codable {
    public let src: String                     // Image source URL/path
    public let width: Int?                     // Optional width in pixels
    public let height: Int?                    // Optional height in pixels
    public let position: String?               // Optional position hint
}

/// FlowchartSubgraph with nodeIds (flat node model — see Amendment A-005)
public struct FlowchartSubgraph: Sendable, Equatable, Codable {
    public let id: String
    public let label: MermaidLabel?
    public let direction: FlowchartDirection?
    public let nodeIds: [String]               // Node ID references into root FlowchartDiagram.nodes (was nodes: [FlowchartNode])
    public let edges: [FlowchartEdge]
    public let subgraphs: [FlowchartSubgraph]
    public let range: SourceRange
}

/// Updated FlowchartEdge with single source and target (matches Section 6.1 definition)
public struct FlowchartEdge: Sendable, Equatable, Codable {
    public let from: String                    // Single source node ID
    public let to: String                      // Single target node ID
    public let label: MermaidLabel?
    public let style: FlowchartEdgeStyle       // .solid, .dotted, .thick, .invisible
    public let startMarker: FlowchartEdgeMarker // .none, .arrow, .circle, .cross
    public let endMarker: FlowchartEdgeMarker  // .none, .arrow, .circle, .cross
    public let minLength: Int                  // Default 1; extra dashes increase this
    public let edgeId: String?                 // Optional edge ID (e.g., e1@-->)
    public let animation: EdgeAnimation?       // Optional animation config
    public let range: SourceRange
}

/// Updated ClassDefinition with generic field and unified member model
public struct ClassDefinition: Sendable, Equatable, Codable {
    public let id: String
    public let label: String?
    public let members: [ClassMember]          // Unified: attributes have isMethod=false, methods have isMethod=true
    public let annotation: String?
    public let generic: String?                // ADDED — was missing
    public let styleClasses: [String]          // ADDED — was in S8.1 but missing from S21
    public let range: SourceRange
}

/// Updated SequenceDiagram with activationSpans
public struct SequenceDiagram: Sendable, Equatable, Codable {
    public let participants: [SequenceParticipant]
    public let messages: [SequenceMessage]
    public let notes: [SequenceNote]
    public let blocks: [SequenceBlock]
    public let activationSpans: [ActivationSpan]  // ADDED — was homeless
    public let autonumbers: [MermaidAutonumber]    // UPDATED from Bool
    public let title: String?
    public let accessibilityTitle: String?      // ADDED — from accTitle statement
    public let accessibilityDescription: String? // ADDED — from accDescr statement
    public let range: SourceRange
    // Note: SequenceDiagram intentionally omits styleDefinitions and classApplications
    // because Mermaid sequence diagrams do not support classDef/style constructs.
}

/// One `autonumber` statement. It counts for the messages behind it
public struct MermaidAutonumber: Sendable, Equatable, Codable {
    public let isEnabled: Bool
    public let start: Int?                     // The number of the next message
    public let step: Int?                      // Optional step increment (default: 1)
    public let range: SourceRange
}

/// Typed YAML value replacing [String: Any] for Codable compliance
public enum YAMLValue: Sendable, Equatable, Codable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null
    case array([YAMLValue])
    case object([(key: String, value: YAMLValue)])
}

/// Updated FrontmatterConfig using YAMLValue
public struct FrontmatterConfig: Sendable, Equatable, Codable {
    public let title: String?
    public let diagramConfig: YAMLValue?       // Was [String: Any]? — now Codable
    public let rawYAML: YAMLValue              // Was [String: Any] — now Codable
    public let range: SourceRange
}

/// Updated Directive using YAMLValue
public struct Directive: Sendable, Equatable, Codable {
    public let type: DirectiveType
    public let content: YAMLValue              // Was [String: Any] — now Codable
    public let range: SourceRange
}

/// MermaidTokenSequence type definition
public struct MermaidTokenSequence: Sequence, IteratorProtocol, Sendable {
    public typealias Element = MermaidToken
    // Single-pass iterator over lazily-produced tokens.
    // Supports `for token in tokenSequence { ... }` iteration.
    // Multi-pass is NOT supported — consume once only.
    public mutating func next() -> MermaidToken?
}

/// ControlFlowSection — updated to preserve ordering
public struct ControlFlowSection: Sendable, Equatable, Codable {
    public let label: String?
    public let elements: [SequenceElement]     // CHANGED from separate messages/notes/nestedBlocks arrays
    // Using a single polymorphic array preserves interleaving order of messages and notes.
}

/// StateDefinition nil vs empty convention
// nil = field not applicable (e.g., simple state has children: nil)
// [] = field applicable but currently empty (e.g., composite state with no children yet)
// This distinction is deliberate and must be preserved.

/// Root AST node for gitGraph diagrams (Amendment A-013)
public struct GitgraphDiagram: Sendable, Equatable, Codable {
    public let direction: GitgraphDirection
    public let commits: [GitgraphCommit]
    public let branches: [GitgraphBranch]
    public let currentBranch: String
    public let mainBranchName: String          // Default "main"; from frontmatter config
    public let mainBranchOrder: Int            // Default 0; from frontmatter config
    public let accessibilityTitle: String?
    public let accessibilityDescription: String?
    public let frontmatter: FrontmatterConfig?
    public let directives: [Directive]
    public let range: SourceRange
}

/// Direction for gitgraph layout (RL not supported)
public enum GitgraphDirection: String, Sendable, Equatable, Codable {
    case leftToRight = "LR"       // Default
    case topToBottom = "TB"
    case bottomToTop = "BT"
}

/// A commit in the gitgraph
public struct GitgraphCommit: Sendable, Equatable, Codable {
    public let id: String                      // Custom or auto-generated
    public let message: String                 // Empty string if not specified
    public let seq: Int                        // 0-based sequential number
    public let type: GitgraphCommitType        // Effective type (may be auto-set for merge/cherry-pick)
    public let tags: [String]                  // Empty array if no tags
    public let parents: [String]               // Empty for root; 1 for normal; 2 for merge/cherry-pick
    public let branch: String                  // Branch this commit was created on
    public let customId: Bool                  // true if id: was explicitly provided
    public let customType: GitgraphCommitType? // nil if type was auto-determined
    public let range: SourceRange
}

/// Commit type classification
public enum GitgraphCommitType: Int, Sendable, Equatable, Codable {
    case normal = 0
    case reverse = 1
    case highlight = 2
    case merge = 3                             // Auto-set for merge commits
    case cherryPick = 4                        // Auto-set for cherry-pick commits
}

/// A branch in the gitgraph
public struct GitgraphBranch: Sendable, Equatable, Codable {
    public let name: String
    public let order: Int?                     // Display order; nil if not specified
    public let range: SourceRange
}

/// Root AST node for timeline diagrams (Amendment A-014)
public struct TimelineDiagram: Sendable, Equatable, Codable {
    public let direction: TimelineDirection
    public let title: String?                  // From `title` statement
    public let sections: [TimelineSection]
    public let accessibilityTitle: String?
    public let accessibilityDescription: String?
    public let frontmatter: FrontmatterConfig?
    public let directives: [Directive]
    public let range: SourceRange
}

/// Direction for timeline layout
public enum TimelineDirection: String, Sendable, Equatable, Codable {
    case leftToRight = "LR"       // Default — horizontal
    case topDown = "TD"           // Vertical
}

/// A section grouping time periods
public struct TimelineSection: Sendable, Equatable, Codable {
    public let name: String                    // Empty string for implicit default section
    public let periods: [TimelinePeriod]
    public let range: SourceRange
}

/// A time period with associated events
public struct TimelinePeriod: Sendable, Equatable, Codable {
    public let name: String                    // Period/task name
    public let events: [TimelineEvent]         // May be empty
    public let range: SourceRange
}

/// One event of a time period
public struct TimelineEvent: Sendable, Equatable, Codable {
    public let text: String
    public let range: SourceRange
}

/// Root AST node for gantt diagrams (Amendment A-015)
public struct GanttDiagram: Sendable, Equatable, Codable {
    public let title: String?
    public let dateFormat: String               // Default "YYYY-MM-DD"
    public let axisFormat: String               // Default "YYYY-MM-DD"
    public let tickInterval: String?
    public let inclusiveEndDates: Bool          // Default false
    public let topAxis: Bool                    // Default false
    public let todayMarker: String?             // nil=default, "off"=hidden, or CSS style
    public let weekday: GanttWeekday            // Default .sunday
    public let weekend: GanttWeekend            // Default .saturday
    public let excludes: [GanttExclude]
    public let includes: [GanttInclude]
    public let sections: [GanttSection]
    public let clickActions: [GanttClickAction]
    public let accessibilityTitle: String?
    public let accessibilityDescription: String?
    public let frontmatter: FrontmatterConfig?
    public let directives: [Directive]
    public let range: SourceRange
}

public struct GanttSection: Sendable, Equatable, Codable {
    public let name: String
    public let tasks: [GanttTask]
    public let range: SourceRange
}

public struct GanttTask: Sendable, Equatable, Codable {
    public let name: String
    public let id: String                       // Explicit or auto-generated
    public let tags: GanttTaskTags
    public let startSpec: GanttDateSpec?        // nil if defaulting to prev task end
    public let endSpec: GanttDateSpec?          // nil if defaulting
    public let range: SourceRange
}

/// Click binding of a task: a URL, a callback, or both
public struct GanttClickAction: Sendable, Equatable, Codable {
    public let taskId: String
    public let href: String?
    public let callback: String?
    public let range: SourceRange
}

public struct GanttTaskTags: Sendable, Equatable, Codable {
    public let done: Bool
    public let active: Bool
    public let crit: Bool
    public let milestone: Bool
    public let vert: Bool
}

/// Raw date specification — stored unresolved; consumer does date arithmetic
public enum GanttDateSpec: Sendable, Equatable, Codable {
    case date(String)                           // Explicit date string per dateFormat
    case duration(String)                       // Duration: "3d", "2w", "4h", etc.
    case after([String])                        // After task ID(s) — uses latest end
    case until([String])                        // Until task ID(s) — uses earliest start
}

public enum GanttExclude: Sendable, Equatable, Codable {
    case weekends                               // Saturday-Sunday (or Friday-Saturday)
    case dayOfWeek(String)                      // "monday", "friday", etc.
    case specificDate(String)                   // Date string per dateFormat
}

public enum GanttInclude: Sendable, Equatable, Codable {
    case dayOfWeek(String)
    case specificDate(String)
}

public enum GanttWeekday: String, Sendable, Equatable, Codable {
    case sunday, monday, tuesday, wednesday, thursday, friday, saturday
}

public enum GanttWeekend: String, Sendable, Equatable, Codable {
    case friday, saturday
}
```

### 3. Clarifications

**YAML Subset for Frontmatter Parsing:**
The built-in YAML subset parser supports:
- Scalar values: plain (unquoted), single-quoted, double-quoted
- Mappings (block style only): `key: value`
- Sequences (block style only): `- item`
- Nesting via indentation (up to 10 levels)
- Comments (`#`)
- `null`, `true`, `false`, integers, floats as typed values

NOT supported (out of scope):
- Anchors and aliases (`&name`, `*name`)
- Block scalars (`|`, `>`)
- Flow collections (`[...]`, `{...}`)
- Multi-document streams (`---`, `...`)
- Tags (`!!str`, `!custom`)
- Escape sequences beyond `\\`, `\"`, `\'` in quoted strings
- `%YAML` and `%TAG` directives

**parse(tokens:) Trust Model:**
`parse(tokens: [MermaidToken])` TRUSTS the token stream as authoritative. It does NOT re-lex or validate that tokens were produced by the correct lexer mode. If tokens from the wrong mode are passed, the parser may produce incorrect results or error diagnostics. Callers are responsible for ensuring token/diagram-type consistency.

**Orphaned Annotations (Class Diagram):**
A `ClassAnnotation` that appears with no following class declaration produces a `.warning` diagnostic: "Annotation has no associated class." The annotation is DISCARDED from the AST.

**ERDiagram Styling:**
`ERDiagram` does not support `styleDefinitions`, `classApplications`, `inlineStyles`, `linkStyles`, or `clickActions` **in v1**. However, Mermaid.js `erDb.ts` DOES support entity styling via `:::`, `addClass()`, `setClass()`, and `addCssStyles()`. This is **deferred to P2** (see AC-GAP-020 and AC-GAP-024), not absent from Mermaid.

### 4. New Criteria

**LX-NEW-01:** Direction modifiers `TB`, `TD`, `BT`, `RL`, `LR` are tokenized as `identifier` tokens in all modes. The parser recognizes them by lexeme value comparison. They are NOT keyword tokens.

**LX-NEW-02:** `kwNoteLC` token (lexeme `note`, lowercase) is added for state diagram mode. `kwNote` (lexeme `Note` or `note`) remains for sequence diagram mode.

**AST-NEW-01:** `ClassDefinition.generic` field — `class List~T~` produces `ClassDefinition(id: "List", generic: "T")`.

**AST-NEW-02:** `SequenceDiagram.activationSpans` field — `activate Alice` / `deactivate Alice` produces `ActivationSpan(participant: "Alice", isStart: true)` and `ActivationSpan(participant: "Alice", isStart: false)`.

**AST-NEW-03:** `autonumber 10 5` produces `MermaidAutonumber(isEnabled: true, start: 10, step: 5)`.

**AST-NEW-04:** `ControlFlowSection.elements` preserves interleaving order — a loop containing `Alice->>Bob: msg1`, `Note right of Bob: info`, `Bob->>Alice: msg2` produces `elements: [.message(msg1), .note(info), .message(msg2)]` in order.

**EH-NEW-01:** Orphaned class annotation produces `.warning` diagnostic and is discarded.

**EH-NEW-02:** `semanticError` category has severity `.error` and sets `isValid = false`.

### 5. Resolved Questions

**RQ-1: `ControlFlowSection` — polymorphic `[SequenceElement]` or separate arrays?**
**Decision:** Polymorphic `[SequenceElement]` model. Already specified in AST-NEW-04. Preserves interleaving order of messages and notes, which is required by EH-42 ("relative order of successfully parsed elements is preserved"). Consumers can project into filtered sequences via `compactMap`. The separate-arrays model would lose ordering, which is unrecoverable without additional index metadata.

**RQ-2: Should `YAMLValue` be public or internal?**
**Decision:** Public. `FrontmatterConfig` and `Directive` are public types with `YAMLValue` fields (`rawYAML`, `content`). An internal `YAMLValue` would make these fields unexpressible without `Any`, which violates PK-08 (`Codable`) and PK-07 (`Sendable`). The `rawYAML` field exists for forward compatibility with non-standard keys (FD-13) and is useless if callers cannot inspect its type.

**RQ-3: Should `parse(tokens:)` validate token modes or trust the caller?**
**Decision:** Trust the caller. Already settled in the Amendments "parse(tokens:) Trust Model" clarification. Validation would re-implement lexer mode logic, defeating the efficiency purpose of this overload. Mode mismatches are a caller error, not a parser concern. Document the trust contract in the method's documentation comment.

**RQ-4: Should `StateDefinition` use `nil` vs `[]` distinction?**
**Decision:** Keep the distinction. `nil` = "field not applicable" (simple state), `[]` = "field applicable but currently empty" (composite state with no children yet). This carries genuine semantic information that `StateType` alone does not make redundant. Optional collections encode correctly as `null` vs `[]` in `Codable` JSON.

**RQ-5: Should `autonumber off` be in the AST or not?**
**Decision:** `MermaidAutonumber(isEnabled: false, start: nil, step: nil)`. This distinguishes three states: (a) no statement = never mentioned, (b) `isEnabled: true` = active with parameters, (c) `isEnabled: false` = explicitly disabled. There is one for each statement, because each one counts only for the messages behind it. The distinction matters for linters and diff tools that detect intentional `off` directives. Matches the pattern of explicit boolean flags elsewhere in the AST.

**RQ-6: Should half-arrow tokens be in P1?**
**Decision:** Exclude from P1, defer to P2. Half-arrows are rarely used in practice. Declare the token kinds in the `MermaidTokenKind` enum from day one (to avoid a breaking enum change later), but the lexer emits them as `unknown` tokens with a `.warning` diagnostic in P1. The `MessageEndMarker` enum already has all half-arrow cases, so P2 requires no breaking AST changes.

**RQ-7: Should `TC-FC-08` (`C --> [end]`) be clarified?**
**Decision:** `[end]` in edge target position is invalid syntax — it produces a `syntaxError` diagnostic. `[` opens a shape definition on a previously-declared node (FP-09), not an inline node reference. The correct workarounds for using `end` as a node ID are `End` or `END` (capitalized). Remove `C --> [end]` from the test case and replace with `C --> End`.

### 6. Gap Analysis Amendments (2026-04-02)

> 44 gaps were identified via cross-reference analysis against the Mermaid.js jison parsers and database modules.
> All gaps were verified as real features in the source code. 12 gaps are integrated into main sections;
> 28 are deferred to Section 21 as AC-GAP-011 through AC-GAP-038.

#### Amendment A-001: `classDiagram-v2` Declaration Keyword (G-10) — CRITICAL
- **Sections affected:** 1 (scope table), 4.1 (declaration tokens), 5.1 (declaration mapping), 5.5 (GP-22)
- **Change:** Added `classDiagram-v2` / `kwClassDiagramV2` as an alias for `classDiagram`, identical behavior
- **New criterion:** LX-82

#### Amendment A-002: ClassMethod/ClassMember Conflict Resolution (G-30) — CRITICAL
- **Sections affected:** 8.1, 21
- **Change:** Removed `ClassMethod` struct from Section 22. The unified `ClassMember` (Section 8.1) with `isMethod: Bool` is the sole model. Removed `methods: [ClassMethod]` field from `ClassDefinition`.
- **Rationale:** `ClassMember` already has `isMethod`, `parameters`, `type`, `isStatic`, `isAbstract` — it fully subsumes `ClassMethod`

#### Amendment A-003: Ellipse Node Shape (G-01, G-42) — HIGH
- **Sections affected:** 4.1 (bracket tokens), 6.1 (FlowchartNodeShape enum, FP-04 count)
- **Change:** Added `ellipseOpen`/`ellipseClose` tokens and `.ellipse` FlowchartNodeShape case for `(-text-)` syntax
- **New criterion:** LX-81

#### Amendment A-004: Accessibility Statements (G-09, G-36) — HIGH
- **Sections affected:** 4.1 (new token kinds), 5.9 (new subsection), 6.1, 7.1, 8.1, 9.1, 10.1, 21
- **Change:** Added `kwAccTitle`, `kwAccDescr`, `kwAccDescrMultiline` tokens. Added `accessibilityTitle` and `accessibilityDescription` fields to all 5 root diagram AST types. Added parsing criteria GP-42 through GP-46.
- **New criteria:** LX-79, LX-80, GP-42 through GP-46

#### Amendment A-005: FlowchartDiagram.nodes Flat Scope (G-32) — HIGH
- **Sections affected:** 6.1 (AST types), 6.4 (subgraph parsing), 21
- **Change:** `FlowchartDiagram.nodes` is now documented as a flat array of ALL nodes. `FlowchartSubgraph.nodes` renamed to `FlowchartSubgraph.nodeIds` (type `[String]`) — references, not instances. Matches Mermaid.js flat `vertices` Map model.
- **New criteria:** FP-66, FP-67, FP-68
- **Breaking change:** `FlowchartSubgraph.nodes: [FlowchartNode]` → `FlowchartSubgraph.nodeIds: [String]`

#### Amendment A-006: State Transition Scoping (G-33) — HIGH
- **Sections affected:** 9.4
- **Change:** Clarified that `StateDiagram.transitions` holds root-level transitions only. `StateDefinition.transitions` holds transitions scoped to the composite state body. Matches Mermaid.js Document/relations model.
- **New criteria:** STP-56, STP-57, STP-58

#### Amendment A-007: InlineStyle Singular Target (G-31) — MEDIUM
- **Sections affected:** 21
- **Change:** `InlineStyle.targetNodeIds: [String]` → `InlineStyle.targetNodeId: String`. Mermaid `style` grammar targets single node per statement.
- **Breaking change:** Field rename and type change

#### Amendment A-008: SequenceDiagram.title Field (G-35) — MEDIUM
- **Sections affected:** 7.1
- **Change:** Added `title: String?` to the Section 7.1 AST type table (was already in Section 22 struct)
- **New criterion:** SP-77

#### Amendment A-009: AutonumberConfig Type Consistency (G-29) — MEDIUM
- **Sections affected:** 21
- **Change:** Reconciled table (`start: Int`) with struct (`start: Int?`). Resolution: `Int?` with nil meaning "use default of 1"

#### Amendment A-010: Missing Token Kinds — partial (G-41) — HIGH
- **Sections affected:** 4.1
- **Change:** 6 of 13 missing token kinds integrated: `ellipseOpen`, `ellipseClose`, `kwAccTitle`, `kwAccDescr`, `kwAccDescrMultiline`, `kwClassDiagramV2`. Remaining 7 covered by deferred AC-GAP entries.
- **New criteria:** LX-79, LX-80, LX-81, LX-82

#### Amendment A-011: ER Styling Clarification Correction (G-20/G-38) — MEDIUM
- **Section affected:** Review Findings, Section 3 "Clarifications"
- **Change:** Corrected the clarification: Mermaid ER diagrams DO support styling (confirmed in `erDb.ts`), but it is DEFERRED to P2 (AC-GAP-020, AC-GAP-024)

#### Amendment A-012: 28 Deferred Gaps Added to Section 21
- **Section affected:** 21
- **Change:** Added AC-GAP-011 through AC-GAP-038, each documenting a verified Mermaid.js feature deferred from v1

#### Amendment A-013: Gitgraph Diagram Type (New) — HIGH
- **Sections affected:** 1 (scope table), 3.3 (API-11), 4.1 (keyword tokens), 4.7 (context-sensitive tokenization), 5.1 (declaration mapping), 5.5 (GP-22), 5.9 (GP-45), NEW Section 11 (complete Gitgraph Parsing), 12 (error handling), 14 (frontmatter), 17 (test catalog), 18 (AC ID reference index), 20 (integration), 21 (gaps), 22 (data model reference)
- **Change:** Added Gitgraph as 6th diagram type. 67 new criteria (GIT-01 through GIT-67), 7 error handling criteria (EH-43 through EH-49), 1 lexer criterion (LX-83), 20 test cases (TC-GIT-01 through TC-GIT-20), 1 integration fixture (IN-11), 2 gap entries (AC-GAP-039, AC-GAP-040). All sections 11-21 renumbered to 12-22.
- **New types:** `GitgraphDiagram`, `GitgraphCommit`, `GitgraphBranch`, `GitgraphDirection`, `GitgraphCommitType`

#### Amendment A-014: Timeline Diagram Type (New) — HIGH
- **Sections affected:** 1 (scope table), 3.3 (API-11), 4.1 (keyword tokens), 4.7 (LX-84), 5.1 (declaration mapping), 5.5 (GP-22), 5.9 (GP-45), NEW Section 12 (complete Timeline Parsing), 13 (error handling), 15 (frontmatter), 18 (test catalog), 19 (AC ID reference index), 21 (integration), 22 (gaps — AC-GAP-002 updated), 23 (data model reference)
- **Change:** Added Timeline as 7th diagram type. 38 new criteria (TL-01 through TL-38), 2 error handling criteria (EH-50, EH-51), 1 lexer criterion (LX-84), 12 test cases (TC-TL-01 through TC-TL-12), 1 integration fixture (IN-12). All sections 12-22 renumbered to 13-23. AC-GAP-002 updated to remove timeline (now covers only mindmap).
- **New types:** `TimelineDiagram`, `TimelineSection`, `TimelinePeriod`, `TimelineEvent`, `TimelineDirection`

#### Amendment A-015: Gantt Diagram Type (New) — HIGH
- **Sections affected:** 1 (scope table), 3.3 (API-11), 4.1 (keyword tokens), 4.7 (LX-85), 5.1 (declaration mapping), 5.5 (GP-22), 5.9 (GP-45), NEW Section 13 (complete Gantt Parsing), 14 (error handling), 16 (frontmatter), 19 (test catalog), 20 (AC ID reference index), 22 (integration), 24 (data model reference)
- **Change:** Added Gantt as 8th diagram type. 48 new criteria (GT-01 through GT-48), 3 error handling criteria (EH-52 through EH-54), 1 lexer criterion (LX-85), 14 test cases (TC-GT-01 through TC-GT-14), 1 integration fixture (IN-13). All sections 13-23 renumbered to 14-24. Key design decision: parser stores raw date specifications without resolving — date arithmetic is consumer responsibility.
- **New types:** `GanttDiagram`, `GanttSection`, `GanttTask`, `GanttTaskTags`, `GanttDateSpec`, `GanttExclude`, `GanttInclude`, `GanttWeekday`, `GanttWeekend`, `GanttClickAction`
