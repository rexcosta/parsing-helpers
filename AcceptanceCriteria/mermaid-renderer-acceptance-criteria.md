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
