# Parsing Helpers

Multi-format parser package with diagram layout and rendering. Zero external dependencies.

## Architecture

1. **ParserCore** — protocols (`ParserProtocol`, `StreamableParserProtocol`, `TokenProtocol`, `ASTNodeProtocol`, `ParseResultProtocol`), source locations (`SourcePosition`, `SourceRange`, `SourceLineIndex`), diagnostics (`Diagnostic`, `DiagnosticCollection`, `Severity`), and file reading (`SourceFileReader`, `SourceFileError`).
2. **Format parsers** — JSON, CSV, XML, YAML, SQL, Markdown, DBML, RTF. Each depends only on ParserCore.
3. **Mermaid** — MermaidCore (shared lexer, tokens, result, all diagram models), eight diagram modules (Flowchart, Sequence, Class, State, ER, Gitgraph, Timeline, Gantt), and MermaidParser, which detects the diagram type and dispatches.
4. **LayoutEngine** — graph layout (layered, stress, force, MRTree). No parser dependency.
5. **DiagramRenderer** — draws a `LayoutResult` to a SwiftUI `Canvas`. Depends on LayoutEngine. With `package` access it also holds what the two modules below share: the graph that becomes a drawing, and the sizes of texts and shapes.
6. **MermaidRenderer** — a Mermaid text as a picture. Turns the model of `MermaidParser` into a `LayoutGraph`, or lays it out itself (sequence diagrams), and hands the result to DiagramRenderer.
7. **DbmlRenderer** — a DBML text as a picture, in the same way. It finds out what partials, aliases and names mean, because `DbmlParser` only reads the text.

MermaidRenderer and DbmlRenderer are the only modules that know both a parser and the drawing. Neither depends on the other, so an app builds only the parsers that it uses.

Library products, one per module: `ParserCore`, `JsonParser`, `CsvParser`, `XmlParser`, `YamlParser`, `SqlParser`, `MarkdownParser`, `DbmlParser`, `RtfParser`, `MermaidCore`, `MermaidFlowchart`, `MermaidSequence`, `MermaidClass`, `MermaidState`, `MermaidER`, `MermaidGitgraph`, `MermaidTimeline`, `MermaidGantt`, `MermaidParser`, `LayoutEngine`, `DiagramRenderer`, `MermaidRenderer`, `DbmlRenderer`.

## Parser Families

| Family | Modules | Shape |
|---|---|---|
| Token-based | JSON, YAML, XML, SQL, DBML, RTF | Conforms to `ParserProtocol`. Lexer → tokens → parser → result with `value`, `ast`, `tokens`, `diagnostics`. |
| Direct | CSV, Markdown | No public tokens or AST. `parse(_:)` returns the document model. Conforms to `StreamableParserProtocol`. CSV carries a `DiagnosticCollection` in its document; Markdown has no diagnostics or source ranges and degrades unrecognised input to text, as its acceptance criteria specify. |
| Mermaid | MermaidCore, diagram modules, MermaidParser | One mode-switching lexer. Each diagram module exposes `parse(tokens:source:)`. `MermaidParser` returns `MermaidParseResult`. |

## Rules

**Types**
- Model types (values, tokens, AST nodes, results, diagnostic codes, options) are structs or enums and are `Sendable`, `Equatable` and `Codable`.
- Service types (parsers, lexers, the layout engine, `MermaidRenderer`, `DbmlRenderer`, SQL dialect configurations, the file reader) are structs or enums and need only `Sendable`.
- DiagramRenderer's style types (`DiagramStyle`, `NodeStyleOverride`, `EdgeStyleOverride`, `ArrowStyle`, `EdgeCurveMode`, `GroupStrokePattern`) are `Sendable` and `Equatable`; they are exempt from `Codable` because they hold SwiftUI `Color`. The same goes for `MermaidDrawing` and `DbmlDrawing`, which hold a style. `DiagramRenderer` is a namespace of drawing functions. `DiagramView`, `MermaidView` and `DbmlView` are SwiftUI views.
- No classes.

**Names**
- A source location property is named `range`.
- A public type name is unique across the package and does not shadow a Foundation or SwiftUI type.
- New public types in a format module carry the module prefix (`Json…`, `Sql…`, `Mermaid…`).

**Lexers**
- A lexer is internal. It is public only when the module's acceptance criteria define it as API (today: `SqlLexer`, `MermaidLexer`). The public way to get tokens is the parser's `tokenize(_:)`.

**Files**
- Every format parser, and `MermaidParser`, offers `parseFile(at:)`, reads through `SourceFileReader`, and throws `SourceFileError`. The eight Mermaid diagram modules take tokens and have no file API.

**Robustness**
- A function that calls itself once per nesting level checks `StackLimit` (ParserCore) first. Past the limit it reports `depthLimitExceeded` (Markdown keeps the text instead) and goes on after the over-deep part. YAML is the exception: its fixed limit of 64 levels always fits.
- `==` calls itself once per level too. If a type can contain itself, also through other types, one `==` on the way asks `DeepComparison` (ParserCore), unless the parser stops at a depth that fits. Each parser has a test that compares its deepest results.
- A loop that reads tokens consumes at least one per round.

## Adding a Token-Based Parser

1. Create a target in `Package.swift` depending on `ParserCore`
2. Implement `TokenProtocol` for lexer tokens
3. Implement an internal lexer producing `[Token]`
4. Implement `ASTNodeProtocol` for AST nodes
5. Implement `ParserProtocol` with `parse()` and `tokenize()`
6. Implement `ParseResultProtocol` wrapping value, AST, tokens, diagnostics
7. Define a `DiagnosticCode` enum for format-specific errors
8. Add `parseFile(at:)` using `SourceFileReader`
9. Add a test target depending on `ParserTestUtilities`, and an acceptance-criteria document

## Adding a Direct Parser

Use this shape only when the format has no useful token stream. Return a document model that carries its own `DiagnosticCollection` (Markdown is the one existing exception: it reports no diagnostics), conform to `StreamableParserProtocol` if elements can be yielded one at a time, and follow steps 1, 7, 8 and 9 above.

## Build & Test

`ParserTestUtilities` imports XCTest, so building everything needs the Xcode toolchain, not the Command Line Tools:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

The optimizer can make mistakes that a debug build does not show. So before a PR, run the tests as a release build too:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test -c release -Xswiftc -enable-testing
```

Specifications live in `AcceptanceCriteria/`, one document per parser module, and one each for MermaidRenderer and DbmlRenderer. LayoutEngine, DiagramRenderer and MermaidParser have no document of their own. Test fixtures live in `Tests/<Module>Tests/Fixtures/` and are loaded by path with `FixtureLoader`.

## Docs

Designs, plans and open items go in `docs/`. They are local: `.gitignore` keeps that folder and `.superpowers/` out of the repository.

- `docs/remain_open.md`: what is still open, and what was left as it is on purpose. Read it before you change a module, and update it when you finish an item.
- `docs/superpowers/specs/` and `docs/superpowers/plans/`: the designs and the plans each step was built from. History: the code and the acceptance criteria are current.

## PRs

- Do not use `git push` for the `main` branch. Make each change in a branch, and send the branch as a PR.
- Before you make a PR, use the `pr-description` agent. Tell the agent the branch, its base branch, and which checks you did.
- Show the title and the body from the agent to the user before you make the PR.
- Do not merge a PR. The user merges the PRs.
