# Acceptance Criteria — MermaidRenderer (Swift)

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Builds on:** MermaidParser (reading), LayoutEngine (places), DiagramRenderer (drawing)

`MermaidRenderer` turns the text of a Mermaid diagram into a finished picture. The words *box*, *arrow* and *group* stand for `PositionedNode`, `PositionedEdge` and a node with children.

---

## 1. API

| ID | Criteria |
|----|----------|
| MR-01 | `MermaidRenderer(style:).render(_:)` returns a `MermaidDrawing` for every text. `layout` is nil if there is nothing to draw: an empty text, an unknown type, a diagram without content. `diagnostics` holds all diagnostics of the parser |
| MR-02 | A diagram that can be read but not drawn has no layout, and one more warning with the code `unsupportedDiagram` at its keyword: `'gantt' cannot be drawn yet` |
| MR-03 | `MermaidView(_ text:)` and `MermaidView(_ drawing:)` show the picture in its natural size. Without a layout the view takes no space |
| MR-04 | The same text and style always give the same drawing |

## 2. Texts

What a label says is drawn as plain text. This holds for boxes, arrows, titles and notes.

| ID | Criteria |
|----|----------|
| MR-10 | Quotes around the whole label are not drawn. Quotes inside of it are |
| MR-11 | `<br>`, `<br/>`, `\n` and a line break in the source start a new line. Empty lines at the start and at the end are left out, those in between stay. Several blanks count as one, and blanks at the ends of a line do not count |
| MR-12 | HTML tags are left out, and `<p>`, `<div>`, `<li>` and other blocks begin a new line. Something that only looks like a tag stays: `List<int>`, `a < b`, and a tag without attributes that the label never closes, such as `Set<S>` |
| MR-13 | Codes stand for their character: `#lt;`, `#9829;`, `#x2665;`, `&amp;`, `&#38;`. The names are those of HTML 4. An unknown code stays as it is |
| MR-14 | Icons such as `fa:fa-car` are left out. A label that has nothing else shows their names: `car` |
| MR-15 | In a Markdown string (between `` "` `` and `` `" ``) the marks of Markdown are left out. Any other label keeps them: `2*3*4` |
| MR-16 | Time grows linearly with the length of a label |
| MR-17 | The size of a text is measured with the font that draws it |

## 3. Flowcharts

| ID | Criteria |
|----|----------|
| MR-20 | Each of the 15 shapes has its `NodeShape`. A node without brackets is a rectangle |
| MR-21 | A box is as large as its text needs in this shape: the whole text lies inside of the outline, below the lid of a cylinder and beside the notch of a flag |
| MR-22 | Boxes have the ID of their node, and groups the ID of their subgraph. A node or subgraph without a label shows its ID. An empty label is no text |
| MR-23 | The layout gets boxes and groups in the order in which the text uses them first |
| MR-24 | An arrow has its number in the text as ID, from `0` on, as in `linkStyle` |
| MR-25 | An arrow has the heads that the text gives it. How an arrowhead looks is up to `DiagramStyle.arrowStyle`. `-.->` is dotted, and `==>` is 2 points thicker than other lines. `~~~` keeps its boxes in order, but it is not drawn. Arrows with different lines or heads meet a box side by side, and their heads do not touch if the box is wide enough |
| MR-26 | A subgraph is a group with a title and its direction, inside of other subgraphs too. If an arrow goes through its border, it has the direction around it, as in Mermaid |
| MR-27 | A node that several subgraphs name is in the one that ends first, as in Mermaid. Subgraphs with the same ID are one group, at the place of the first one |
| MR-28 | A subgraph without nodes is a box that looks like a group |
| MR-29 | An arrow from or to a subgraph ends at its border |
| MR-30 | The direction is the one of the first line: `TB`, `TD`, `BT`, `LR` or `RL` |
| MR-31 | The title of the frontmatter stands above the picture, in its middle |
| MR-32 | Around the picture is a margin of 8 points. Nothing is drawn beyond `layout.size`, with lines as thick as in `DiagramStyle.mermaid` |
| MR-33 | `nodeStyles` and `edgeStyles` of the app are kept. They count more than what the text says. The colours of the text (`classDef`, `style`, `linkStyle`) and `click` are not used yet |

## 4. State Diagrams

| ID | Criteria |
|----|----------|
| MR-40 | A state is a box with round corners. It shows its description, or its ID if it has none. Several descriptions are lines of one text. An empty description is no text |
| MR-41 | `[*]` is a filled circle where a transition starts, and a ring with a filled circle inside where one ends. The diagram, each composite state and each region have at most one of each |
| MR-42 | A composite state is a group with a title and its direction. If a transition goes through its border, it has the direction around it, as in Mermaid. Without content it is a box that looks like a group |
| MR-43 | The regions of a composite state are groups with a dashed border and no title, side by side across the flow. An empty region is not drawn |
| MR-44 | `<<choice>>` is a small rhombus. `<<fork>>` and `<<join>>` are filled bars across the flow. None of them has a text |
| MR-45 | A note is a box where its state is, with a dotted line without a head: `left of` puts it before the state, and `right of` behind it, in the direction of the flow. A note of `[*]` has no line, because the text does not say which point it means |
| MR-46 | An ID stands for one state, as in Mermaid. If several lists name it, it is in the composite state or region that names it last, or in the inner one, and it has the descriptions and the content from all of them. The diagram itself counts only if no other list names the state. A state is never inside of itself |
| MR-47 | A transition has its number in the text as ID, from `0` on, and its label as text. The direction of the diagram is `TB` if the text gives none. The title of the frontmatter stands above the picture |

## 5. Class Diagrams

| ID | Criteria |
|----|----------|
| MR-50 | A class is a rectangle with its name in bold, and with its annotation above that: `«interface»`. The name is the label if the class has one, or else its ID, with the generic type behind it: `List<T>`. The box has the ID of the class. What stands in it is in `nodeTables` |
| MR-51 | Below the name stand the members, one in each row: first the fields, then the methods, both in the order of the text, with a line above each of the two blocks. A member looks as in the text, with its sign (`+`, `-`, `#` or `~`), and the type of a method stands behind a colon: `+getName() : String`. Static members are underlined, and abstract ones are in italics. Without members only the name is there |
| MR-52 | A relation has its number in the text as ID, from `0` on, and its label as text. Each end has the head that the text gives it: a hollow triangle for `<\|`, a filled diamond for `*`, a hollow one for `o`, a hollow circle for `()`, and for `<` or `>` the `DiagramStyle.arrowStyle`. `..` is dashed. The class on the left comes first in the direction of the flow, whatever the heads are. Relations with different lines or heads meet a box side by side, and their heads do not touch if the box is wide enough |
| MR-53 | The texts in quotes beside a relation, such as `"1"` and `"0..*"`, stand beside the line, each at its own class. An empty one is not drawn |
| MR-54 | A namespace is a group with its name as title, inside of other namespaces too. A class that several of them name is in the last one, as in Mermaid, but in an inner namespace rather than in those around it. An empty namespace is a box that looks like a group. The group has the name as its ID, except if a class has the same name |
| MR-55 | `note for` gives a box in front of its class, in the direction of the flow and in the same namespace, with a dotted line without a head. Any other note is a box without a line, in the namespace where the text has it |
| MR-56 | The direction of the diagram is `TB` if the text gives none. The title of the frontmatter stands above the picture. The colours of the text and `click` are not used yet |

## 6. ER Diagrams

| ID | Criteria |
|----|----------|
| MR-60 | An entity is a rectangle with its name in bold: its alias if it has one, or else its ID. The box has the ID of the entity. What stands in it is in `nodeTables` |
| MR-61 | Below the name stand the attributes, one in each row, in the order of the text, with a line above them. The columns are type, name, keys and comment: `string`, `email`, `UK`, `for the bill`. Several keys have a comma between them: `PK, FK`. A column for keys or comments is there only if the entity has some. `~` in a type stands for angle brackets: `List<int>` |
| MR-62 | A relation has its number in the text as ID, from `0` on, and its label as text. Each end shows how many there are of the entity that it is at: two bars for exactly one, a bar and a circle for zero or one, the foot of a crow and a bar for one or more, the foot of a crow and a circle for zero or more. A relation that does not identify (`..`) is dashed. The entity on the left comes first in the direction of the flow. Relations with different lines or ends meet a box side by side, as in MR-52 |
| MR-63 | The direction of the diagram is `TB` if the text gives none. The title of the frontmatter stands above the picture |

## 7. Sequence Diagrams

IDs of what has no name in the text begin with a line break, so no name can be the same.

| ID | Criteria |
|----|----------|
| MR-70 | A participant is a rectangle with its alias, or else its name. An `actor` is a person above this text, on a box without a border. They stand side by side in the order of the text, once above the messages and once below them. The upper box has the name as ID. `nodeStyles` of the app for this ID count for both. A lifeline goes from one to the other. Without participants there is nothing to draw |
| MR-71 | Between two boxes there are at least 50 points. The participants stand farther apart where a text between them needs the room: of a message, of a message to oneself, of a note. No text lies on another one, on a box or on a line, except on lifelines and on the bars there |
| MR-72 | A message has its number in the text as ID, from `0` on. The messages stand one below the other in the order of the text, also those in frames. The text stands above the middle of the line. `->>` has the head of `DiagramStyle.arrowStyle`, `->` none, `-x` a cross, `-)` an open one, and `<<->>` has one at both ends. With `--` the line is dashed |
| MR-73 | A message from a participant to itself goes out to the right and comes back below. Its text stands beside it |
| MR-74 | Behind `autonumber`, each message has its number in a disc on the start of its line. The first message of the text is number 1, whether it shows this or not. `autonumber 10 5` gives the next message the number 10, and each further one 5 more. Behind `autonumber off` the numbers do not show, but the messages count. The discs have the colours of a box, stand apart from each other, and hide neither a text nor the head at the start of `<<->>` |
| MR-75 | While a participant is active, a bar lies on its lifeline: from the message that has the `+`, or that stands right before `activate`, to the one that has the `-`, or that stands right before `deactivate`. Several bars at the same time stand a bit farther to the right each. A message ends at the side of the bar. A bar without an end reaches down to the last message or note, and an end without a start does nothing. Messages between others pass in front of the bars |
| MR-76 | A note is a box in the colours of a group: `right of` and `left of` put it beside the lifeline or its bars, `over` one participant in the middle, and `over` several from the first to the last one, in whatever order the text names them. It covers all bars of the last one |
| MR-77 | `loop`, `alt`, `opt`, `par`, `critical` and `break` are frames around everything in them, 10 points larger than the frames inside. The word stands in the upper left corner, and the text in square brackets beside it. A dashed line begins each `else`, `and` and `option`, with its text below, beside the lifeline and its bar. A frame is as wide as its texts need, and an empty one as wide as the diagram |
| MR-78 | `rect` is an area in the colour of a group, without a border and a text. The colour in the text is not used yet |
| MR-79 | The title stands above the picture, in its middle: that of the `title` line, or else that of the frontmatter. Around the picture is a margin of 8 points. Time grows linearly with the length of the text |
