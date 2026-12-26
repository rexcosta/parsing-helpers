# Mermaid Flowchart Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 6. Flowchart Parsing

### 6.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `FlowchartDiagram` | `direction: FlowchartDirection`, `nodes: [FlowchartNode]`, `edges: [FlowchartEdge]`, `subgraphs: [FlowchartSubgraph]`, `styleDefinitions: [StyleDefinition]`, `classApplications: [ClassApplication]`, `linkStyles: [LinkStyle]`, `clickActions: [ClickAction]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `FlowchartNode` | `id: String`, `label: MermaidLabel?`, `shape: FlowchartNodeShape`, `styleClasses: [String]`, `range: SourceRange` | Node declaration |
| `FlowchartEdge` | `from: String`, `to: String`, `label: MermaidLabel?`, `style: FlowchartEdgeStyle`, `startMarker: FlowchartEdgeMarker`, `endMarker: FlowchartEdgeMarker`, `minLength: Int`, `edgeId: String?`, `animation: EdgeAnimation?`, `range: SourceRange` | Edge declaration |
| `FlowchartSubgraph` | `id: String`, `label: MermaidLabel?`, `direction: FlowchartDirection?`, `nodeIds: [String]`, `edges: [FlowchartEdge]`, `subgraphs: [FlowchartSubgraph]`, `range: SourceRange` | Subgraph block |
| `MermaidLabel` | `segments: [LabelSegment]`, `isMarkdown: Bool` | Structured label content |
| `LabelSegment` | enum: `.text(String)`, `.lineBreak` | Label content element |
| `FlowchartNodeShape` | enum: see shape table below | Node shape |
| `FlowchartEdgeStyle` | enum: `.solid`, `.dotted`, `.thick`, `.invisible` | Edge line rendering |
| `FlowchartEdgeMarker` | enum: `.none`, `.arrow`, `.circle`, `.cross` | Edge endpoint marker |
| `FlowchartDirection` | enum: `.TB`, `.TD`, `.BT`, `.RL`, `.LR` | Layout direction. `.TB` and `.TD` mean the same |
| `EdgeAnimation` | `enabled: Bool`, `speed: AnimationSpeed?` | Edge animation config |
| `AnimationSpeed` | enum: `.fast`, `.slow` | Animation speed |

| ID | Criteria |
|----|----------|
| FP-01 | The flowchart parser produces a `FlowchartDiagram` root node containing all parsed nodes, edges, subgraphs, styles, and metadata |
| FP-02 | All AST types conform to `Sendable`, `Equatable`, and `Codable` |
| FP-03 | Every AST node carries a `range` indicating its exact position in the source text |
| FP-73 | Parsing time scales linearly (see PP-02) for unusual texts too, such as many style classes for one node. Only `A & B --> C & D` takes longer, because it is an edge for each pair |

#### FlowchartNodeShape Enum

| Case | Corresponding Syntax |
|---|---|
| `.rectangle` | `[text]` |
| `.roundedRect` | `(text)` |
| `.stadium` | `([text])` |
| `.subroutine` | `[[text]]` |
| `.cylinder` | `[(text)]` |
| `.circle` | `((text))` |
| `.asymmetric` | `>text]` |
| `.rhombus` | `{text}` |
| `.hexagon` | `{{text}}` |
| `.parallelogram` | `[/text/]` |
| `.parallelogramAlt` | `[\text\]` |
| `.trapezoid` | `[/text\]` |
| `.trapezoidAlt` | `[\text/]` |
| `.doubleCircle` | `(((text)))` |
| `.ellipse` | `(-text-)` |
| `.icon(config: IconConfig)` | `@{ icon: "name", ... }` (not supported yet) |
| `.image(config: ImageConfig)` | `@{ img: "url", ... }` (not supported yet) |

| ID | Criteria |
|----|----------|
| FP-04 | The `FlowchartNodeShape` enum has a case for each of the 15 classic shape syntaxes |
| FP-05 | The shape names and aliases of Mermaid 11.4 in `@{ shape: name }` give one of the 15 shapes, if one of them looks the same |
| FP-06 | These are: `rect`, `rectangle`, `proc`, `process` → `.rectangle`; `rounded`, `event` → `.roundedRect`; `stadium`, `pill`, `terminal` → `.stadium`; `fr-rect`, `framed-rectangle`, `subproc`, `subprocess`, `subroutine` → `.subroutine`; `cyl`, `cylinder`, `database`, `db` → `.cylinder`; `circle`, `circ` → `.circle`; `dbl-circ`, `double-circle` → `.doubleCircle`; `odd` → `.asymmetric`; `diam`, `diamond`, `decision`, `question` → `.rhombus`; `hex`, `hexagon`, `prepare` → `.hexagon`; `lean-r`, `lean-right`, `in-out` → `.parallelogram`; `lean-l`, `lean-left`, `out-in` → `.parallelogramAlt`; `trap-b`, `trapezoid`, `trapezoid-bottom`, `priority` → `.trapezoid`; `trap-t`, `trapezoid-top`, `inv-trapezoid`, `manual` → `.trapezoidAlt` |
| FP-07 | All other names, such as `docs`, produce a `warning` diagnostic and fall back to `.rectangle` |

### 6.2 Node Parsing

| ID | Criteria |
|----|----------|
| FP-08 | A bare identifier on its own (not part of an edge) declares a node with the ID as both identifier and label, shape `.rectangle` |
| FP-09 | An identifier followed by a shape delimiter sequence declares a node with the specified shape and label |
| FP-10 | If a node is declared multiple times with different labels, the **last** label definition wins; earlier declarations are overwritten |
| FP-11 | If a node is declared multiple times with different shapes, the **last** shape definition wins |
| FP-12 | Duplicate node ID redeclarations produce a `deprecatedSyntax` diagnostic ("Node '<id>' redefined; using last definition") |
| FP-13 | Node IDs appearing in edges but not explicitly declared are implicitly declared with default shape (`.rectangle`) and the ID as label |
| FP-71 | A node ID starts with a letter, a digit or `_`, and reaches up to a blank, a bracket, an arrow or `:::`. So `1`, `2.5`, `a.b`, `src/main`, `C++`, `R&D` and `std::string` are IDs. The same goes for the IDs in `class` and `click`, and for the names of classes |
| FP-14 | `ID@{ shape: name, label: "Text" }` declares a node, also behind a shape in brackets or a `:::className`. An entry ends with a comma or a line break, so the block can go over several lines. If the node is known already, only what the entries name changes. A block without its `}` produces a `syntaxError` and ends with its line |
| FP-15 | The entries `shape` and `label` are read. Every other entry produces an `unexpectedToken` warning that quotes it, also those of icons and images, which are not supported yet (FP-16, FP-17) |
| FP-16 | Icon configuration (`icon`, `form`, `label`, `pos`, `h`) is parsed into an `IconConfig` struct |
| FP-17 | Image configuration (`img`, `label`, `pos`, `w`, `h`, `constraint`) is parsed into an `ImageConfig` struct |

#### Node Parsing Edge Cases

| ID | Criteria |
|----|----------|
| FP-18 | `end` as a node ID: if `end` appears in a context where it could be both a block terminator and a node ID, it is parsed as the block terminator; to use `end` as a node ID, the source must use `End`, `END`, or quote it (`"end"`) |
| FP-19 | `subgraph` as a node ID: if `subgraph` appears as a bare identifier outside of subgraph-opening position, it is treated as a node ID; at the start of a statement, it opens a subgraph block |
| FP-20 | Node ID containing adjacent hyphens (e.g., `my--node`): the lexer's longest-match for arrows takes precedence; `my--node` is not treated as a single node ID because `--` begins arrow token scanning, splitting the input into multiple tokens |
| FP-21 | Empty label `A[]` is valid: creates a node with ID `A`, shape `.rectangle`, and empty label |
| FP-22 | Label containing shape delimiters `A[text [with] brackets]`: the parser matches the outermost delimiter pair; inner brackets are part of the label text. If an inner bracket has no partner, the last closing one in front of the next arrow, `&`, `;` or line break ends the label |
| FP-23 | Label containing line breaks `A[line1<br>line2]`: the label is parsed as structured content with `[.text("line1"), .lineBreak, .text("line2")]` |
| FP-24 | Very long labels (>1000 characters): the parser accepts them without truncation; label length limits are a rendering concern |
| FP-72 | The delimiter counts, and not the token it is in: `A[f(x)]` and `A[src/]` are rectangles with the labels `f(x)` and `src/`. A label without its closing delimiter reaches to the end of the line and produces a `syntaxError` |

### 6.3 Edge Parsing

| ID | Criteria |
|----|----------|
| FP-25 | An edge is recognized when two node references are connected by an arrow token |
| FP-26 | The edge's `style`, `startMarker`, `endMarker`, and `minLength` are derived from the arrow token kind and lexeme |
| FP-27 | Edge labels using pipe syntax `A -->\|label text\| B` are parsed: the label is the content between the two `\|` delimiters |
| FP-28 | Edge labels using inline syntax `A -- label text --> B` are parsed: the label is the text between `--` and `-->`, without the blanks around it. The same goes for `== label text ==>` and `-. label text .->`, and with a marker at both ends (`<-- label text -->`). A second label in pipes behind it is reported as EH-11 says |
| FP-29 | Both pipe and inline label syntax produce the same AST structure; the `label` field of the edge is populated identically |
| FP-30 | Chaining: `A --> B --> C` is parsed as two edges: `A→B` and `B→C`; intermediate nodes are implicitly declared if not already known |
| FP-31 | Ampersand operator: `A & B --> C & D` is parsed as four edges: `A→C`, `A→D`, `B→C`, `B→D`. An `&` without a node behind it produces a `syntaxError`, and the rest is read |
| FP-32 | Chaining and ampersand can be combined: `A & B --> C --> D & E` produces edges: `A→C`, `B→C`, `C→D`, `C→E` |
| FP-33 | Extended edge length: extra dashes in `A ---> B` produce `minLength: 2` (one more than default); `A ----> B` produces `minLength: 3`; same pattern for dotted (`-..->`) and thick (`===>`) |
| FP-34 | Edge ID syntax: `A e1@--> B` attaches the edge ID `e1` to the edge AST node. If the arrow stands for several edges, only the one from the last source to the first target gets the ID |
| FP-35 | Edge animation: when an edge ID is present and animation properties follow (`animate: true`, `animation: fast`), they are parsed into the `EdgeAnimation` struct. This is not supported yet: `e1@{ animate: true }` is reported as in FP-15, and adds no node `e1` |

#### Edge Parsing Edge Cases

| ID | Criteria |
|----|----------|
| FP-36 | Self-referencing edge `A --> A` is valid and produces an edge where source and target are the same node ID |
| FP-37 | Edge to nonexistent node: `A --> Z` where `Z` is not previously declared creates an implicit declaration of `Z` with default shape and ID as label |
| FP-38 | Edge label containing `\|` character: within pipe-delimited labels, `\|` must be escaped or the parser uses the first pair of `\|` tokens as delimiters |
| FP-39 | Dangling arrow with no target: `A -->` at end of line produces a `syntaxError` diagnostic ("Expected target node after arrow"); the edge is not added to the AST |
| FP-40 | Multiple edges between the same nodes: `A --> B` and `A --> B` appearing on different lines both produce separate edge AST nodes |
| FP-41 | Very long chains (100+ nodes): `A --> B --> C --> ... --> Z` are parsed correctly; each segment produces one edge |
| FP-42 | Mixed arrow types in a chain: `A --> B -.-> C ==> D` produces three edges, each with its own line style and markers |
| FP-43 | Edge between node and subgraph: `A --> subgraphId` produces an edge where the target is the subgraph's ID, before and after the subgraph in the text. It adds no node with that ID |
| FP-69 | Only a complete arrow of the same line style ends an inline label. Everything before it on the line is part of the label, also `;`, `end`, brackets and other arrows: in `A -- a ==> b --> B` it is `a ==> b` |
| FP-70 | An inline label that no arrow ends, as in `A -- B`, produces a `syntaxError`. The edge goes to the next node, without a label |

### 6.4 Subgraph Parsing

| ID | Criteria |
|----|----------|
| FP-44 | A subgraph block begins with the `subgraph` keyword and ends with `end` |
| FP-45 | `subgraph title_text` creates a subgraph with the title as both ID and display title. The title reaches to the end of the line, without quotes around it. Only the display title of a Markdown string, such as `` "`**Two**`" ``, keeps them, like the label of a node |
| FP-46 | `subgraph id [Title Text]` creates a subgraph with an explicit ID and a separate display title |
| FP-47 | A `direction` statement inside a subgraph, in any place, overrides the parent's direction for that subgraph only |
| FP-48 | Subgraphs are nestable to arbitrary depth; the parser recurses to parse inner subgraphs |
| FP-49 | Node IDs for nodes declared within a subgraph body are added to that subgraph's `nodeIds` array. The `FlowchartNode` instances themselves reside in the root `FlowchartDiagram.nodes` array (flat model). Edges within a subgraph body are children of that subgraph's `edges` array |
| FP-50 | Edges connecting a node inside a subgraph to a node outside produce edge AST nodes at the appropriate scope level |

#### Subgraph Parsing Edge Cases

| ID | Criteria |
|----|----------|
| FP-51 | Missing `end`: if a subgraph is not closed with `end` before the next `subgraph` keyword or end of input, the parser implicitly closes it, emits a `syntaxError` diagnostic ("Unclosed subgraph '<id>' started at line X; implicitly closed"), and produces a best-effort AST |
| FP-52 | Empty subgraph: `subgraph empty_sub \n end` is valid and produces a subgraph with no children |
| FP-53 | Subgraph ID matching a node ID: the subgraph ID takes precedence; edges targeting that ID connect to the subgraph, and the node is left out |
| FP-54 | Deeply nested subgraphs (10+ levels): parsed correctly; the parser does not impose a nesting depth limit. A block nested too deeply for the 384 KB of stack a parse may use is skipped with one `depthLimitExceeded` error |
| FP-55 | `subgraph end` (subgraph titled "end"): the word `end` immediately after `subgraph` is treated as the title, not the block terminator; the block remains open until a subsequent `end` on its own line |
| FP-56 | Subgraph with only edges and no explicit node declarations: nodes referenced in edges are implicitly declared in the root `FlowchartDiagram.nodes` and their IDs are added to the subgraph's `nodeIds` |

#### Node Scope Model

| ID | Criteria |
|----|----------|
| FP-66 | `FlowchartDiagram.nodes` is a flat array containing ALL nodes in the diagram, in the order of their first use, regardless of subgraph membership. This matches Mermaid.js's flat `vertices` Map model |
| FP-67 | `FlowchartSubgraph.nodeIds` is an array of node ID strings referencing nodes in the root `FlowchartDiagram.nodes` array. Subgraphs track membership, not separate node instances |
| FP-68 | A node appearing in multiple subgraphs (edge case) appears once in `FlowchartDiagram.nodes` and its ID appears in each subgraph's `nodeIds` array |

### 6.5 Style and Interaction Parsing (Flowchart-Specific)

| ID | Criteria |
|----|----------|
| FP-57 | `classDef className fill:#f9f,stroke:#333` is parsed into a `StyleDefinition` with class name and property dictionary `{fill: "#f9f", stroke: "#333"}` |
| FP-58 | `style nodeId fill:#f9f,stroke:#333` is parsed into an `InlineStyle` targeting `nodeId` |
| FP-59 | `class A,B className` is parsed into a `ClassApplication` targeting nodes `A` and `B`. A line without the name of a class, such as `class A,B`, is reported as EH-11 says |
| FP-60 | `A:::className --> B` attaches `className` to node `A`'s `styleClasses` array. Classes from several places add up. For a subgraph it is a `ClassApplication` |
| FP-61 | `linkStyle 0 stroke:#ff3,stroke-width:4px` is parsed into a `LinkStyle` targeting edge index 0 |
| FP-62 | `linkStyle default stroke:#ff3` is parsed into a `LinkStyle` with `target: .defaultStyle` targeting all edges |
| FP-63 | `linkStyle 0,1,2 stroke:#ff3` is parsed into a `LinkStyle` targeting edges at indices 0, 1, and 2 |
| FP-64 | `click A "https://example.com" "Tooltip text"` is parsed into a `ClickAction` with URL and tooltip. `href` can stand in front of the URL. A link target such as `_blank` is not supported yet and is reported |
| FP-65 | `click A callback "Tooltip text"` and `click A call callback() "Tooltip text"` are parsed into a `ClickAction` with callback name and tooltip. Arguments between the parentheses are not supported yet and are reported |

---


### 19.1 Flowchart Test Cases

#### TC-FC-01: Minimal Flowchart

```mermaid
flowchart TD
    A --> B
```

**Expected AST:** `FlowchartDiagram(direction: .TD, nodes: [A(rect), B(rect)], edges: [A→B(solid, arrow)])`
**Expected Diagnostics:** None

---

#### TC-FC-02: All Classic Node Shapes

```mermaid
flowchart LR
    A[Rectangle]
    B(Rounded)
    C([Stadium])
    D[[Subroutine]]
    E[(Cylinder)]
    F((Circle))
    G>Asymmetric]
    H{Rhombus}
    I{{Hexagon}}
    J[/Parallelogram/]
    K[\Parallelogram Alt\]
    L[/Trapezoid\]
    M[\Trapezoid Alt/]
    N(((Double Circle)))
    O(-Ellipse-)
```

**Expected AST:** 15 nodes, each with the corresponding `FlowchartNodeShape` case and label text.
**Expected Diagnostics:** None

---

#### TC-FC-03: Extended Shape Syntax

```mermaid
flowchart TD
    A@{ shape: diam, label: "Decision" }
    B@{ shape: cyl }
    C@{ shape: docs, label: "Documents" }
```

**Expected AST:** `A(shape: .rhombus, label: "Decision")`, `B(shape: .cylinder)`, `C(shape: .rectangle, label: "Documents")`.
**Expected Diagnostics:** `warning`: "Shape 'docs' is not supported; a rectangle takes its place"

---

#### TC-FC-04: All Edge Types

```mermaid
flowchart TD
    A --> B
    A --- C
    A -.-> D
    A -.- E
    A ==> F
    A === G
    A ~~~ H
    A --o I
    A --x J
    A o--o K
    A x--x L
    A <--> M
```

**Expected AST:** 12 edges from A, each with the correct `style`, `startMarker`, and `endMarker`.
**Expected Diagnostics:** None

---

#### TC-FC-05: Edge Chaining and Ampersand

```mermaid
flowchart TD
    A --> B --> C
    D & E --> F & G
```

**Expected AST:** Edges: `[A→B, B→C, D→F, D→G, E→F, E→G]` (6 edges total).
**Expected Diagnostics:** None

---

#### TC-FC-06: Subgraph with Direction Override

```mermaid
flowchart TD
    subgraph sub1 [My Subgraph]
        direction LR
        X --> Y
    end
    A --> sub1
```

**Expected AST:** Subgraph `sub1` with label "My Subgraph", direction `.LR`, nodeIds `["X", "Y"]`, edge `X→Y`. Top-level edge `A→sub1`.
**Expected Diagnostics:** None

---

#### TC-FC-07: Nested Subgraphs (3 Levels)

```mermaid
flowchart TD
    subgraph outer
        subgraph middle
            subgraph inner
                A --> B
            end
        end
    end
```

**Expected AST:** Three nested subgraphs. Innermost contains nodes A, B and edge A→B.
**Expected Diagnostics:** None

---

#### TC-FC-08: Node ID `end` Workarounds

```mermaid
flowchart TD
    End --> B
    A --> END
    C --> End
```

**Expected AST:** Three edges: `End→B`, `A→END`, `C→End`. All end variants are node IDs (capitalized), not block terminators.
**Expected Diagnostics:** None

---

#### TC-FC-09: Style and Class Definitions

```mermaid
flowchart TD
    classDef red fill:#f00,stroke:#900
    A:::red --> B
    style B fill:#0f0,stroke:#090
    class A,B red
    linkStyle 0 stroke:#ff0,stroke-width:2px
```

**Expected AST:** StyleDefinition `red`, node A `styleClasses: ["red"]` (via `:::`), InlineStyle on B, ClassApplication of `red` to A and B (via `class` statement), LinkStyle on edge 0.
**Expected Diagnostics:** None

---

#### TC-FC-10: Unicode Labels

```mermaid
flowchart TD
    A["日本語ラベル"] --> B["Ñoño"]
    C["Привет мир"] --> D["مرحبا"]
```

**Expected AST:** Four nodes with Unicode label text preserved exactly.
**Expected Diagnostics:** None

---

#### TC-FC-11: Edge Labels

```mermaid
flowchart TD
    A -->|pipe label| B
    C -- inline label --> D
```

**Expected AST:** Two edges, both with label text. `A→B` label: "pipe label". `C→D` label: "inline label".
**Expected Diagnostics:** None

---

#### TC-FC-12: Multiple Statements on One Line

```mermaid
flowchart TD
    A --> B; C --> D; E --> F
```

**Expected AST:** Three edges: `A→B`, `C→D`, `E→F`.
**Expected Diagnostics:** None

---

#### TC-FC-13: Comments Interspersed

```mermaid
flowchart TD
    %% This is a comment
    A --> B
    %% Another comment
    C --> D
```

**Expected AST:** Two edges: `A→B`, `C→D`. Comments produce no AST nodes.
**Expected Diagnostics:** None

---

#### TC-FC-14: Extended Edge Lengths

```mermaid
flowchart TD
    A ---> B
    C ----> D
    E -..-> F
    G ===> H
```

**Expected AST:** Four edges with `minLength` values: `A→B(2)`, `C→D(3)`, `E→F(2)`, `G→H(2)`.
**Expected Diagnostics:** None

---

#### TC-FC-15: Click Statements

```mermaid
flowchart TD
    A --> B
    click A "https://example.com" "Open Example"
    click B callback "Call handler"
```

**Expected AST:** Two ClickAction nodes: A with URL, B with callback name.
**Expected Diagnostics:** None

---

#### TC-FC-16: `o` and `x` as Node IDs vs. Edge Markers

```mermaid
flowchart TD
    o --> x
    A --o B
    C --x D
```

**Expected AST:** Edge `o→x` (identifiers), edge `A→B` with circle end marker, edge `C→D` with cross end marker.
**Expected Diagnostics:** None

---

#### TC-FC-17: Empty Flowchart

```mermaid
flowchart TD
```

**Expected AST:** `FlowchartDiagram(direction: .TD, nodes: [], edges: [], subgraphs: [])`.
**Expected Diagnostics:** None

---

#### TC-FC-18: Error Recovery — Malformed Edge

```mermaid
flowchart TD
    A --> --> B
    C --> D
```

**Expected AST:** Edge `C→D` parsed successfully. Malformed line skipped.
**Expected Diagnostics:** `[syntaxError: "Unexpected '-->' at line 2; expected node ID"]`

---

#### TC-FC-19: Error Recovery — Unclosed Subgraph

```mermaid
flowchart TD
    subgraph missing_end
        A --> B
```

**Expected AST:** Subgraph `missing_end` with nodeIds `["A", "B"]` and edge A→B. Implicitly closed.
**Expected Diagnostics:** `[syntaxError: "Unclosed 'subgraph' started at line 2; implicitly closed at end of input"]`

---

#### TC-FC-20: Self-Referencing Edge

```mermaid
flowchart TD
    A --> A
```

**Expected AST:** One edge: `A→A` (source = target).
**Expected Diagnostics:** None

---

#### TC-FC-21: Ellipse Node Shape

```mermaid
flowchart TD
    A(-Ellipse Text-)
    A --> B
```

**Expected AST:** Node `A` with shape `.ellipse` and label `"Ellipse Text"`. Node `B` with default shape. One edge `A→B`.
**Expected Diagnostics:** None

---

#### TC-FC-22: Flat Node Scope with Subgraph

```mermaid
flowchart TD
    subgraph sub1
        A --> B
    end
    C --> A
```

**Expected AST:** `FlowchartDiagram.nodes: [A, B, C]` (flat, all three at root). `sub1.nodeIds: ["A", "B"]`. Sub1 edges: `[A→B]`. Top-level edges: `[C→A]`.
**Expected Diagnostics:** None

---

