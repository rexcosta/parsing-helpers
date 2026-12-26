# Parsing Helpers

A Swift package of parsers for common text formats and Mermaid diagrams, plus a graph layout engine and SwiftUI views that draw Mermaid diagrams and DBML schemas. It has no external dependencies. No parser throws on malformed input: every parser except Markdown reports problems as diagnostics with source positions, and Markdown falls back to plain text.

## Requirements

- macOS 26 or iOS 26, or later
- Swift 6.2 or later

## Modules

Each module is its own library product, so you only link what you use.

| Module | What it does |
|---|---|
| `ParserCore` | Shared protocols, source positions and ranges, diagnostics, and file reading with BOM detection |
| `JsonParser` | JSON to a `JsonValue` tree, with tokens and an AST |
| `CsvParser` | CSV and TSV to a `CsvDocument`: delimiter detection, type inference, schema validation, row streaming |
| `XmlParser` | XML to an `XmlValue` tree: namespaces, DOCTYPE with internal DTD subset, CDATA, entities |
| `YamlParser` | YAML to `[YamlDocument]`: multiple documents, anchors and aliases |
| `SqlParser` | SQL to statements, in six dialects (ANSI, MySQL, PostgreSQL, SQLite, SQL Server, Oracle) |
| `MarkdownParser` | Markdown to `[MarkdownBlock]`: block and inline elements, tables, block streaming |
| `DbmlParser` | DBML to a `DbmlSchema`: tables, relationships, enums, indexes, table groups |
| `RtfParser` | RTF to an `RtfDocument`: formatting, tables, headers and footers, embedded pictures |
| `MermaidCore` | The shared Mermaid lexer, tokens, result type and all diagram models |
| `MermaidFlowchart` | Parser for flowchart diagrams |
| `MermaidSequence` | Parser for sequence diagrams |
| `MermaidClass` | Parser for class diagrams |
| `MermaidState` | Parser for state diagrams |
| `MermaidER` | Parser for entity-relationship diagrams |
| `MermaidGitgraph` | Parser for gitgraph diagrams |
| `MermaidTimeline` | Parser for timeline diagrams |
| `MermaidGantt` | Parser for Gantt charts |
| `MermaidParser` | The Mermaid entry point: detects the diagram type and calls the right parser |
| `LayoutEngine` | Graph layout: layered, stress, force and tree algorithms. All four lay out nested groups too |
| `DiagramRenderer` | Draws a laid-out graph in a SwiftUI `Canvas` |
| `MermaidRenderer` | Shows a Mermaid text as a picture: reads it, lays it out and draws it. Flowcharts, state, class, ER and sequence diagrams |
| `DbmlRenderer` | Shows a DBML text as a picture in the same way: tables, relationships, enums, table groups and notes |

## Usage

Add the package to your `Package.swift` and pick the products you need:

```swift
dependencies: [
    .package(url: "https://github.com/rexcosta/parsing-helpers", branch: "main")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "JsonParser", package: "parsing-helpers")
    ])
]
```

Follow `main` until version 1.0.0.

A token-based parser returns a result with the value, the AST, the tokens and the diagnostics:

```swift
import JsonParser

let json = JsonParser().parse(#"{"a": 1}"#)
print(json.value as Any, json.diagnostics.hasErrors)
```

A direct parser returns its document model:

```swift
import CsvParser

let csv = CsvParser().parse("name,age\nAda,36\n")
print(csv.rows[0].field(named: "age")?.typedValue as Any)
```

Mermaid has one entry point for all eight diagram types:

```swift
import MermaidParser
import MermaidCore

let mermaid = MermaidParser().parse("flowchart LR\n  A --> B")
if case .flowchart(let chart) = mermaid.diagram {
    print(chart.nodes.count)
}
```

`MermaidRenderer` shows a Mermaid text as a picture:

```swift
import MermaidRenderer

MermaidView("""
    flowchart LR
      text[/Mermaid text/] --> read{Can it be read?}
      read -->|yes| draw([Draw it])
      read -.->|no| report>Say what is wrong]
    """)
```

<img src="images/flowchart.png" width="584" alt="A flowchart: an arrow leads from Mermaid text to the question Can it be read? From there, yes leads to Draw it, and a dotted arrow with no leads to Say what is wrong.">

It also draws state diagrams, class diagrams, ER diagrams and sequence diagrams:

<img src="images/class.png" width="478" alt="A class diagram: a drawing shows any number of shapes. The abstract class Shape has a name and an area, and the classes Circle and Square inherit from it.">

<img src="images/er.png" width="483" alt="An ER diagram: the entities Customer and Order with the type, name and key of each attribute. One customer places zero or more orders.">

<img src="images/sequence.png" width="442" alt="A sequence diagram: a reader opens a file with a diagram in an app. The app lets the Mermaid parser read the text, and gets the diagram and messages back. If it is readable, the app lays it out and shows the picture. If it is not, the app says what is wrong.">

`MermaidRenderer().render(text)` returns the same picture without a view: the places, the texts, the style and the diagnostics. Gitgraphs, timelines and Gantt charts give no picture and a warning.

`DbmlRenderer` does the same for a DBML text. An app that uses only one of the two does not build the parsers of the other:

```swift
import DbmlRenderer

DbmlView("""
    Table customers {
      id integer [pk, increment]
      email varchar(255) [unique, not null, note: 'For the bill']
    }

    Table orders {
      id integer [pk, increment]
      customer_id integer [not null, ref: > customers.id]
      status order_status
    }

    Enum order_status {
      open
      paid
    }
    """)
```

`DbmlRenderer().render(text)` returns a `DbmlDrawing`, with the same parts.

Every format parser, and `MermaidParser`, also has `parseFile(at:)`, which throws `SourceFileError` when the file cannot be read.

## Build and test

The test utilities import XCTest, so building the whole package needs the Xcode toolchain. The Command Line Tools on their own can build the libraries but not the tests.

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

## Project layout

| Folder | Contents |
|---|---|
| `Sources/` | One folder per module |
| `Tests/` | One test target per module, with fixtures under `Fixtures/`, and the shared `ParserTestUtilities` |
| `AcceptanceCriteria/` | The specifications, one document per parser module, and one each for `MermaidRenderer` and `DbmlRenderer` |
| `images/` | The pictures in this file |

The structural rules every module follows are in `CLAUDE.md`.
