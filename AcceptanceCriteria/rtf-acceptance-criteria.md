# Acceptance Criteria — RtfParser (Swift)

**Architecture:** Lexer/parser split (like JsonParser). Lexer produces flat `[RtfToken]` stream; parser consumes tokens with group-based formatting state stack.
**Spec baseline:** RTF Specification 1.9.1 (full coverage including Microsoft extensions)
**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Date:** 2026-04-08

**Terminology:** A "control word" is `\name` optionally followed by an integer parameter and a space delimiter. A "control symbol" is `\` followed by a single non-letter character. A "group" is content enclosed in `{ }`. A "destination" is a group whose content is routed to a specific purpose (font table, color table, etc.) rather than the document body. "Half-points" are RTF's unit for font size (24 half-points = 12pt). "Twips" are 1/20 of a point, used for dimensions.

---

## 1. API Surface

| ID | Expected Behavior |
|----|-------------------|
| AC-API-001 | `RtfParser.parse(_: String) -> RtfParseResult` is the primary entry point; accepts a Swift `String`, returns `RtfParseResult` synchronously without throwing |
| AC-API-002 | `RtfParser.tokenize(_: String) -> [RtfToken]` is a lexer-only entry point; returns all tokens including EOF without parsing |
| AC-API-003 | `RtfParser.parseFile(at: URL) throws -> RtfParseResult` throws `SourceFileError` for IO-level failures |
| AC-API-004 | `RtfParser` is instantiated via `init()` with no arguments; all entry points are instance methods |
| AC-API-005 | Each call to `parse(_:)` or `tokenize(_:)` is stateless and independent; identical input produces identical results |
| AC-API-006 | `parse(_:)` never throws; all parse issues are communicated via `RtfParseResult.diagnostics` |
| AC-API-007 | `RtfParseResult.tokens` is always populated (at minimum an EOF token) regardless of parse success |
| AC-API-008 | `RtfParser` and all public API types conform to `Sendable` |
| AC-API-009 | All public types conform to both `Sendable` and `Equatable` |
| AC-API-010 | The parser is reusable — calling `parse()` multiple times with different input returns independent results |

---

## 2. Lexer — Token Recognition

| ID | Expected Behavior |
|----|-------------------|
| AC-LEX-001 | `{` produces a `.groupOpen` token with `literal == "{"` |
| AC-LEX-002 | `}` produces a `.groupClose` token with `literal == "}"` |
| AC-LEX-003 | `\par` (backslash + letters, no parameter) produces `.controlWord("par", nil)` with `literal == "\\par"` |
| AC-LEX-004 | `\f2` (backslash + letters + digits) produces `.controlWord("f", 2)` with `literal == "\\f2"` |
| AC-LEX-005 | `\li-720` (negative parameter) produces `.controlWord("li", -720)` with `literal == "\\li-720"` |
| AC-LEX-006 | `\fs24 ` (control word + space delimiter) — the trailing space is consumed as a delimiter and NOT emitted as a text token |
| AC-LEX-007 | `\b Hello` — after `\b` the space is swallowed; next token is `.text("Hello")` |
| AC-LEX-008 | `\\` produces `.controlSymbol("\\")` with `literal == "\\\\"` |
| AC-LEX-009 | `\{` produces `.controlSymbol("{")` with `literal == "\\{"` |
| AC-LEX-010 | `\}` produces `.controlSymbol("}")` with `literal == "\\}"` |
| AC-LEX-011 | `\~` produces `.controlSymbol("~")` (non-breaking space) |
| AC-LEX-012 | `\_` produces `.controlSymbol("_")` (non-breaking hyphen) |
| AC-LEX-013 | `\-` produces `.controlSymbol("-")` (optional hyphen) |
| AC-LEX-014 | `\*` produces `.controlSymbol("*")` (ignorable destination marker) |
| AC-LEX-015 | `\'41` produces `.hexByte(0x41)` with `literal == "\\'41"` |
| AC-LEX-016 | `\'e9` (lowercase hex) produces `.hexByte(0xE9)` |
| AC-LEX-017 | `\'FF` (uppercase hex) produces `.hexByte(0xFF)` |
| AC-LEX-018 | `\bin5` produces `.binaryData(5)` with `literal == "\\bin5"` |
| AC-LEX-019 | Plain text `Hello World` (no backslash, braces, or newlines) produces a single `.text("Hello World")` token |
| AC-LEX-020 | Text between groups `{Hello}` produces `groupOpen`, `text("Hello")`, `groupClose` |
| AC-LEX-021 | `\r\n` produces a single `.newline` token |
| AC-LEX-022 | `\n` alone produces a `.newline` token |
| AC-LEX-023 | `\r` alone (not followed by `\n`) produces a `.newline` token |
| AC-LEX-024 | Empty input produces only an EOF token |
| AC-LEX-025 | The last token in any token stream is always `.eof` |
| AC-LEX-026 | `\rtf1` produces `.controlWord("rtf", 1)` — the document header control word |

---

## 3. Lexer — Position Tracking

| ID | Expected Behavior |
|----|-------------------|
| AC-POS-001 | The first token's `range.start.offset` is `0` |
| AC-POS-002 | `{A}` — `{` has offset 0 column 0, `A` has offset 1 column 1, `}` has offset 2 column 2 |
| AC-POS-003 | Byte offsets are tracked correctly across multi-token sequences |
| AC-POS-004 | A `\n` newline increments the line counter; the next token starts at column 0 of the new line |
| AC-POS-005 | A `\r\n` CRLF increments the line counter once (not twice) |
| AC-POS-006 | Token `range` uses half-open interval `[start, end)` with UTF-8 byte offsets |
| AC-POS-007 | Control word `range` spans from the backslash to the end of the numeric parameter (not including the swallowed space) |

---

## 4. Lexer — Error Recovery

| ID | Expected Behavior |
|----|-------------------|
| AC-LER-001 | `\'GZ` (invalid hex digits) emits an error diagnostic with code `malformedHexByte` and recovers by producing a `.text` token |
| AC-LER-002 | `\'` at end of input (truncated hex byte) emits an error diagnostic with code `malformedHexByte` and produces a `.text` token |
| AC-LER-003 | `\` at end of input (lone backslash) emits an error diagnostic with code `truncatedDocument` and produces a `.text("\\")` token |
| AC-LER-004 | `\' ` followed by only one hex digit emits `malformedHexByte` diagnostic |
| AC-LER-005 | Malformed input does not prevent the lexer from continuing — subsequent valid tokens are still produced |

---

## 5. Parser — Basic Document Structure

| ID | Expected Behavior |
|----|-------------------|
| AC-DOC-001 | `{\\rtf1}` parses to a non-nil `RtfDocument` with an empty body and no errors |
| AC-DOC-002 | `{\\rtf1 Hello World}` produces a document with one paragraph containing a text run "Hello World" |
| AC-DOC-003 | Empty input `""` produces a non-nil `RtfDocument` with an empty body |
| AC-DOC-004 | The parser always produces a non-nil `value` — even for malformed input, partial results are returned |
| AC-DOC-005 | `RtfParseResult.ast` is a non-nil `RtfASTNode` with `kind == .document` for any input containing `{\\rtf1` |
| AC-DOC-006 | `RtfParseResult.ast.children` is populated with AST nodes for each token consumed |
| AC-DOC-007 | `\\deff0` sets `RtfDocument.defaultFontIndex` to `0` |

---

## 6. Parser — Paragraph Handling

| ID | Expected Behavior |
|----|-------------------|
| AC-PAR-001 | `\\par` creates a paragraph break — text before `\\par` and text after `\\par` appear in separate `RtfBlock.paragraph` entries |
| AC-PAR-002 | `{\\rtf1 Hello\\par World}` produces exactly 2 paragraphs: "Hello" and "World" |
| AC-PAR-003 | `\\pard` resets paragraph formatting to defaults (alignment = left, all indents = 0, all spacing = 0) |
| AC-PAR-004 | Text at the end of a document without a trailing `\\par` is still captured as a final paragraph |
| AC-PAR-005 | An empty paragraph (consecutive `\\par\\par`) produces an empty paragraph block |
| AC-PAR-006 | `\\line` inserts a line break (soft return) within the current paragraph, without ending the paragraph |
| AC-PAR-007 | A `\` at the end of a line is the same as `\\par`. The files of macOS end their paragraphs like this |
| AC-PAR-008 | `\\sect` ends a section and its last paragraph. If a `\\par` stands in front of it, there is no empty paragraph |

---

## 7. Parser — Character Formatting

| ID | Expected Behavior |
|----|-------------------|
| AC-FMT-001 | `\\b` sets `RtfCharacterFormat.bold` to `true` on subsequent text runs |
| AC-FMT-002 | `\\b0` sets `bold` to `false` (explicit toggle off) |
| AC-FMT-003 | `\\i` sets `italic` to `true`; `\\i0` sets it to `false` |
| AC-FMT-004 | `\\strike` sets `strikethrough` to `true`; `\\strike0` sets it to `false` |
| AC-FMT-005 | `\\ul` sets `underline` to `.single`; `\\ulnone` sets it to `.none` |
| AC-FMT-006 | `\\uld` sets `underline` to `.dotted` |
| AC-FMT-007 | `\\uldash` sets `underline` to `.dash` |
| AC-FMT-008 | `\\uldb` sets `underline` to `.double` |
| AC-FMT-009 | `\\ulw` sets `underline` to `.word` |
| AC-FMT-010 | `\\ulwave` sets `underline` to `.wave` |
| AC-FMT-011 | `\\fs24` sets `fontSize` to `24.0` (half-points; 12pt) |
| AC-FMT-012 | `\\f2` sets the font index to `2` on `formatIndices.fontIndex`; if font table entry 2 exists, `format.fontName` is resolved |
| AC-FMT-013 | `\\cf1` sets the foreground color index to `1` on `formatIndices.foregroundColorIndex`; if color table entry 1 exists, `format.foregroundColor` is resolved |
| AC-FMT-014 | `\\cb2` sets the background color index to `2`; `\\highlight2` does the same |
| AC-FMT-015 | `\\super` sets `superscript` to `true`; `\\super0` sets it to `false` |
| AC-FMT-016 | `\\sub` sets `subscript` to `true`; `\\sub0` sets it to `false` |
| AC-FMT-017 | `\\scaps` sets `smallCaps` to `true`; `\\scaps0` sets it to `false` |
| AC-FMT-018 | `\\caps` sets `allCaps` to `true`; `\\caps0` sets it to `false` |
| AC-FMT-019 | `\\plain` resets all character formatting to defaults (bold=false, italic=false, underline=none, fontSize=24.0, etc.) |
| AC-FMT-020 | Default character format: bold=false, italic=false, underline=none, strikethrough=false, fontSize=24.0, fontName=nil, foregroundColor=nil, backgroundColor=nil, superscript=false, subscript=false, smallCaps=false, allCaps=false |

---

## 8. Parser — Paragraph Formatting

| ID | Expected Behavior |
|----|-------------------|
| AC-PFM-001 | `\\ql` sets paragraph alignment to `.left` |
| AC-PFM-002 | `\\qc` sets alignment to `.center` |
| AC-PFM-003 | `\\qr` sets alignment to `.right` |
| AC-PFM-004 | `\\qj` sets alignment to `.justify` |
| AC-PFM-005 | `\\fi720` sets `firstLineIndent` to `36.0` (720 twips / 20 = 36 points) |
| AC-PFM-006 | `\\li1440` sets `leftIndent` to `72.0` (1440 twips / 20 = 72 points) |
| AC-PFM-007 | `\\ri720` sets `rightIndent` to `36.0` |
| AC-PFM-008 | `\\sb240` sets `spaceBefore` to `12.0` (240 twips / 20 = 12 points) |
| AC-PFM-009 | `\\sa240` sets `spaceAfter` to `12.0` |
| AC-PFM-010 | Default paragraph format: alignment=left, firstLineIndent=0, leftIndent=0, rightIndent=0, spaceBefore=0, spaceAfter=0, lineSpacing=nil, styleIndex=nil |
| AC-PFM-011 | Paragraph formatting applies to the current paragraph and persists until changed or reset by `\\pard` |

---

## 9. Parser — Group State Stack

| ID | Expected Behavior |
|----|-------------------|
| AC-GRP-001 | `{` pushes a copy of the current formatting state onto the stack |
| AC-GRP-002 | `}` pops the stack, restoring the previous formatting state |
| AC-GRP-003 | `{\\rtf1 Normal{\\b Bold}Normal}` — text after `}` reverts to non-bold (group scoping) |
| AC-GRP-004 | Nested groups `{\\b {\\i Bold+Italic}Bold}` — bold persists from outer group; italic is scoped to inner group |
| AC-GRP-005 | Groups can be nested up to 512 levels deep without error |
| AC-GRP-006 | Nesting beyond 512 levels produces an error diagnostic with code `maxDepthExceeded`; nested content is skipped |
| AC-GRP-007 | An unmatched `}` (more closes than opens) produces an error diagnostic with code `unmatchedClosingBrace`; the token is ignored and parsing continues |
| AC-GRP-008 | An unclosed group at EOF (more opens than closes) produces an error diagnostic with code `unclosedGroup` for each unclosed group; the document is finalized with the current state |
| AC-GRP-009 | Formatting changes inside a group do not leak to the enclosing scope after the group closes |

---

## 10. Parser — Font Table

| ID | Expected Behavior |
|----|-------------------|
| AC-FNT-001 | `{\\fonttbl{\\f0 Times New Roman;}{\\f1 Arial;}}` produces a font table with 2 entries at indices 0 and 1 |
| AC-FNT-002 | `RtfFontTable.fontName(at: 0)` returns `"Times New Roman"` after parsing the font table above |
| AC-FNT-003 | Font family keywords (`\\fswiss`, `\\froman`, `\\fmodern`, `\\fscript`, `\\fdecor`, `\\ftech`, `\\fbidi`, `\\fnil`) are captured in the font entry's `family` field |
| AC-FNT-004 | `\\fcharset0` in a font entry is captured in the `charset` field |
| AC-FNT-005 | The trailing semicolon in font names (`Times New Roman;`) is stripped — not included in the font name |
| AC-FNT-006 | After the font table is parsed, `\\f0` in the document body resolves `format.fontName` to the name at index 0 |
| AC-FNT-007 | `\\f99` referencing a non-existent font index sets `formatIndices.fontIndex` to 99 but `format.fontName` remains nil; a warning diagnostic with code `unresolvedFontIndex` is produced |
| AC-FNT-008 | Font table entries with duplicate indices produce a warning diagnostic with code `duplicateFontTableEntry` |
| AC-FNT-009 | An empty font table `{\\fonttbl}` produces a font table with zero entries and no errors |
| AC-FNT-010 | A font name is written in the code page of its own font (AC-SYM-012): `{\\f0\\fcharset128 \\'82\\'6c\\'82\\'72 \\'96\\'be\\'92\\'a9;}` is "ＭＳ 明朝" |
| AC-FNT-011 | The entries need no braces: `{\\fonttbl\\f0\\fswiss Helvetica;\\f1\\fnil Menlo;}`, as macOS writes it, has 2 entries |

---

## 11. Parser — Color Table

| ID | Expected Behavior |
|----|-------------------|
| AC-CLR-001 | `{\\colortbl;\\red255\\green0\\blue0;}` produces a color table with 2 entries: index 0 = nil (auto/default), index 1 = RtfColor(red: 255, green: 0, blue: 0) |
| AC-CLR-002 | A bare semicolon `;` in the color table (before any `\\red`/`\\green`/`\\blue`) produces a nil entry (auto/default color) |
| AC-CLR-003 | `\\red128\\green128\\blue128;` produces RtfColor(red: 128, green: 128, blue: 128) |
| AC-CLR-004 | `RtfColorTable.color(at: 1)` returns the color at index 1 |
| AC-CLR-005 | `RtfColorTable.color(at:)` with an out-of-bounds index returns nil |
| AC-CLR-006 | After the color table is parsed, `\\cf1` in the document body resolves `format.foregroundColor` to the color at index 1 |
| AC-CLR-007 | `\\cb2` resolves `format.backgroundColor` to color at index 2 |
| AC-CLR-008 | `\\cf99` referencing a non-existent color index sets `formatIndices.foregroundColorIndex` to 99 but `format.foregroundColor` remains nil; a warning diagnostic with code `unresolvedColorIndex` is produced |
| AC-CLR-009 | Color values are clamped to 0–255 range |
| AC-CLR-010 | An empty color table `{\\colortbl}` produces a color table with zero entries |
| AC-CLR-011 | An index of a nil entry is the automatic color, and so is 0 without a color table: `\\cf0` leaves `format.foregroundColor` nil and gives no diagnostic |

---

## 12. Parser — Stylesheet

| ID | Expected Behavior |
|----|-------------------|
| AC-STY-001 | `{\\stylesheet{\\s0 Normal;}}` produces a stylesheet with one style at index 0 named "Normal" |
| AC-STY-002 | Style entries with `\\sbasedon0` capture the `basedOn` index |
| AC-STY-003 | Formatting control words inside a style entry (e.g., `\\b`, `\\fs28`, `\\qc`) are captured in the style's `characterFormat` and `paragraphFormat` |
| AC-STY-004 | The trailing semicolon in style names is stripped |
| AC-STY-005 | An empty stylesheet `{\\stylesheet}` produces a stylesheet with zero styles |
| AC-STY-006 | A style name is written in the code page of the document. The font of the style (`\\fN`) does not change that |

---

## 13. Parser — Embedded Content

| ID | Expected Behavior |
|----|-------------------|
| AC-EMB-001 | `{\\pict\\pngblip\\picw100\\pich200 89504e47}` produces an `RtfEmbeddedContent` with `kind == .picture`, `pictureType == .png`, `width == 100`, `height == 200`, and `hexPayload == "89504e47"` |
| AC-EMB-002 | `\\jpegblip` sets `pictureType` to `.jpeg` |
| AC-EMB-003 | `\\wmetafile` sets `pictureType` to `.wmf` |
| AC-EMB-004 | `\\emfblip` sets `pictureType` to `.emf` |
| AC-EMB-005 | `\\dibitmap` sets `pictureType` to `.dibitmap` |
| AC-EMB-006 | Hex payload whitespace (spaces, newlines) is stripped — only hex characters are kept |
| AC-EMB-007 | `\\picwgoal` and `\\pichgoal` set width/height if `\\picw`/`\\pich` are not present |
| AC-EMB-008 | Embedded content is attached to the current paragraph's `embeddedContent` array |
| AC-EMB-009 | `{\\object ...}` produces an `RtfEmbeddedContent` with `kind == .object` |
| AC-EMB-010 | `RtfEmbeddedContent.range` spans from the start of the `\\pict` or `\\object` to the closing `}` |
| AC-EMB-011 | The hex payload is stored as-is (not decoded to `Data`) — consumers decode on demand |
| AC-EMB-012 | Groups inside of a picture, such as `{\\*\\picprop ...}` and `{\\*\\blipuid ...}`, are left out. The data behind them belong to the picture |
| AC-EMB-013 | A picture or object in a table cell is in the `embeddedContent` of the cell's paragraph |

---

## 14. Parser — Headers, Footers, Footnotes

| ID | Expected Behavior |
|----|-------------------|
| AC-HDF-001 | `{\\header Header text}` adds an `RtfHeaderFooter` with `kind == .header` to `RtfDocument.headers` |
| AC-HDF-002 | `{\\footer Footer text}` adds an `RtfHeaderFooter` with `kind == .footer` to `RtfDocument.footers` |
| AC-HDF-003 | `{\\headerf ...}` produces kind `.headerFirst` |
| AC-HDF-004 | `{\\headerl ...}` produces kind `.headerLeft`; `{\\headerr ...}` produces `.headerRight` |
| AC-HDF-005 | `{\\footerf ...}` produces kind `.footerFirst` |
| AC-HDF-006 | `{\\footerl ...}` produces kind `.footerLeft`; `{\\footerr ...}` produces `.footerRight` |
| AC-HDF-007 | Header/footer content is parsed into `paragraphs` array with text runs |
| AC-HDF-008 | `{\\footnote Footnote text}` appends an `RtfBlock.footnote` to the document body |
| AC-HDF-009 | Header/footer content does NOT appear in the document body |
| AC-HDF-010 | Text in groups inside of a header, footer or footnote belongs to it, with its format: `{\\header {\\b Page }{\\i 1}}` has a bold run "Page " and an italic run "1" |
| AC-HDF-011 | A header, footer or footnote is read like the body, with fonts, colors and paragraph formats. It begins with the default format, and the text behind it goes on with the format it had before |
| AC-HDF-012 | `\\par` ends a paragraph of a header or footer. A footnote has only one, so there it is a line break: `{\\footnote one\\par two\\par }` is "one", a line break and "two" |
| AC-HDF-013 | Headers, footers and footnotes have no tables. Each cell with text is a paragraph there |
| AC-HDF-014 | A picture in a header, footer or footnote is in the `embeddedContent` of a paragraph |
| AC-HDF-015 | A header, footer or footnote without its `}` keeps the text up to the end of the document |

---

## 15. Parser — Document Metadata

| ID | Expected Behavior |
|----|-------------------|
| AC-MTA-001 | `{\\info{\\title My Document}}` sets `RtfDocument.metadata.title` to `"My Document"` |
| AC-MTA-002 | `{\\info{\\author Jane Doe}}` sets `metadata.author` to `"Jane Doe"` |
| AC-MTA-003 | `{\\info{\\subject ...}}` sets `metadata.subject` |
| AC-MTA-004 | `{\\info{\\keywords ...}}` sets `metadata.keywords` |
| AC-MTA-005 | `{\\info{\\creatim\\yr2026\\mo12\\dy26\\hr13\\min5}}` sets `metadata.creationDate` to `"2026-12-26T13:05:00"`, the form of ISO 8601 without a time zone. A number that is missing or not valid is left out, and so is what would stand behind it: `"2026-12-26"` without a time. In a time, a missing number is 0, so `\\hr10` is `10:00:00`. Without a year, the text of the group is the date. Without a text there is none |
| AC-MTA-006 | `{\\info{\\revtim ...}}` sets `metadata.revisionDate` in the same form |
| AC-MTA-007 | A document with no `{\\info}` group has `metadata == nil` |
| AC-MTA-008 | Metadata fields are trimmed of leading/trailing whitespace |
| AC-MTA-009 | Metadata fields are written in the code page of the document. Where a field is there twice, `{\\upr{\\title ?}{\\*\\ud{\\title \\u1055 }}}`, the one in `\\ud` counts |
| AC-MTA-010 | The text of nested groups in a metadata field belongs to the field: `{\\title A {\\b bold} title}` is `"A bold title"`. A group that begins with `\\*` is left out |

---

## 16. Parser — Tables

| ID | Expected Behavior |
|----|-------------------|
| AC-TBL-001 | `\\trowd` begins a new table row definition |
| AC-TBL-002 | `\\cellx3000` defines a cell boundary at 3000 twips; multiple `\\cellx` values define column widths |
| AC-TBL-003 | `\\cell` terminates the current cell; text between cells is captured in cell paragraphs |
| AC-TBL-004 | `\\row` terminates the current row and adds it to the table |
| AC-TBL-005 | `\\trowd\\cellx3000\\cellx6000 Cell 1\\cell Cell 2\\cell\\row` produces a table with 1 row and 2 cells containing "Cell 1" and "Cell 2" |
| AC-TBL-006 | Two consecutive `\\trowd...\\row` sequences produce a single table with 2 rows |
| AC-TBL-007 | `\\trrh` sets the row height |
| AC-TBL-008 | Cell widths are converted from twips to points (divide by 20) |
| AC-TBL-009 | A table produces `RtfBlock.table` in the document body |
| AC-TBL-010 | Rows are one table until something else follows: a paragraph, a page or section break, a picture or a footnote. Line breaks in the source, `\\pard`, other formats and groups that are left out may stand between two rows. A row with `\\lastrow` is the last one of its table |
| AC-TBL-011 | A text in front of a row without a `\\par` belongs to the first cell, because the paragraph ends only with its `\\cell` |
| AC-TBL-012 | The definition of a row (`\\trowd`, `\\cellx`, `\\trrh`) can also stand behind its cells |
| AC-TBL-013 | A table inside of a cell (`\\itap2`) is text of this cell, with a line for each of its cells (`\\nestcell`). The definitions of its rows do not count for the row around it. `{\\nonesttables ...}` is left out |
| AC-TBL-014 | A table without its end keeps its texts. A cell without `\\cell` is the last one of its row. A paragraph after a `\\pard` without `\\intbl` is not in the table any more, if the table has marked its other paragraphs with `\\intbl` |

---

## 17. Parser — Characters and Control Symbols in Body Text

| ID | Expected Behavior |
|----|-------------------|
| AC-SYM-001 | `\\~` in body text produces a text run containing non-breaking space (U+00A0) |
| AC-SYM-002 | `\\_` in body text produces a text run containing non-breaking hyphen (U+2011) |
| AC-SYM-003 | `\\-` in body text produces a text run containing soft hyphen (U+00AD) |
| AC-SYM-004 | `\\{` in body text produces a text run containing literal `{` |
| AC-SYM-005 | `\\}` in body text produces a text run containing literal `}` |
| AC-SYM-006 | `\\\\` in body text produces a text run containing literal `\` |
| AC-SYM-007 | `\\'41` in body text produces a text run containing `A` (character from hex byte 0x41) |
| AC-SYM-008 | Control symbols inside non-body destinations do not produce body text runs |
| AC-SYM-009 | `\\uN` in body text produces the Unicode character N; a negative N is a signed 16-bit value. A number that stands for no character, such as half of a pair (AC-SYM-016), leaves the text for old readers behind it, or U+FFFD if there is none. A warning with code `undecodableCharacter` says so |
| AC-SYM-010 | `\\'hh` is a byte in the code page of the current font, or else of the document. From 0x80 on it is not the character with that number: `{\\rtf1\\ansi\\ansicpg1252 It\\'92s 5 \\'80 \\'96 x}` gives "It’s 5 € – x", and `{\\rtf1\\ansi\\ansicpg1251 \\'cf\\'f0\\'e8}` gives "При" |
| AC-SYM-011 | The code page of the document is the N of `\\ansicpgN`. If that is missing or 0, it is 1252 for `\\ansi`, 10000 for `\\mac`, 437 for `\\pc`, 850 for `\\pca`, and 1252 without any of them |
| AC-SYM-012 | The code page of a font comes from its `\\fcharsetN`. If that is missing or 1 (default), it is the N of `\\cpgN`, or else the one of the document. `\\fN` holds for its group, and `\\plain` goes back to the font of `\\deffN`. In front of the first of them the code page of the document counts |
| AC-SYM-013 | In the code pages 932, 936, 949 and 950 two bytes can make one character. The second may be written as a plain character or a symbol: with 932, `\\'83\\'41`, `\\'83A` and `\\'83\\\\` are "ア", "ア" and "ソ". The run is at the first byte. In 65001 (UTF-8) up to four `\\'hh` make one character |
| AC-SYM-014 | In a font with `\\fcharset2` each byte, also as a plain character, is a sign and not a letter. For the font Symbol it is a Unicode character: `m` is "μ" and `\\'b7` is "•". For other fonts, such as Wingdings, it is U+F000 + the byte, the place where these fonts have it. `\\uN` and spaces stay as they are |
| AC-SYM-015 | Behind `\\uN` stands a text for old readers, which is skipped. `\\ucN` gives its length for its group; without one it is 1. Each plain character, `\\'hh`, symbol of AC-SYM-001 to 006 and word of AC-SYM-017 counts as one. A brace and every other word end it, so nothing but text gets lost |
| AC-SYM-016 | A character beyond U+FFFF is a pair of numbers: `\\u-10179?\\u-8704?` is one run "😀". Between them may stand words and braces, but no text |
| AC-SYM-017 | These words produce a character: `\\lquote` ‘, `\\rquote` ’, `\\ldblquote` “, `\\rdblquote` ”, `\\endash` –, `\\emdash` —, `\\bullet` •, `\\enspace` U+2002, `\\emspace` U+2003, `\\qmspace` U+2005, `\\zwbo` U+200B, `\\zwnj` U+200C, `\\zwj` U+200D, `\\ltrmark` U+200E, `\\rtlmark` U+200F, `\\zwnbo` U+2060 |
| AC-SYM-018 | A byte that stands for no character produces U+FFFD and a warning with code `undecodableCharacter`. A code page that is not supported (708 to 711, 720, 1361) counts as missing; one warning with code `unsupportedCodePage` says so if a byte needs it |
| AC-SYM-019 | AC-SYM-001 to 018 hold in table cells, headers, footers, footnotes and metadata, and in the names of fonts and styles, too |

---

## 18. Parser — Page Breaks

| ID | Expected Behavior |
|----|-------------------|
| AC-PBK-001 | `\\page` produces an `RtfBlock.pageBreak` in the document body |
| AC-PBK-002 | Text before `\\page` is flushed as a paragraph before the page break |
| AC-PBK-003 | Text after `\\page` starts a new paragraph |

---

## 19. Parser — Destination Handling

| ID | Expected Behavior |
|----|-------------------|
| AC-DST-001 | `{\\fonttbl ...}` is recognized as a font table destination and parsed accordingly |
| AC-DST-002 | `{\\colortbl ...}` is recognized as a color table destination |
| AC-DST-003 | `{\\stylesheet ...}` is recognized as a stylesheet destination |
| AC-DST-004 | `{\\info ...}` is recognized as a metadata destination |
| AC-DST-005 | `{\\pict ...}` is recognized as an embedded picture destination |
| AC-DST-006 | `{\\object ...}` is recognized as an embedded object destination |
| AC-DST-007 | `{\\header ...}`, `{\\footer ...}`, `{\\headerf ...}`, etc. are recognized as header/footer destinations |
| AC-DST-008 | `{\\footnote ...}` is recognized as a footnote destination |
| AC-DST-009 | `{\\*\\unknowndest ...}` — unknown destinations prefixed with `\\*` are skipped gracefully with an info diagnostic with code `skippedUnknownDestination` |
| AC-DST-010 | Destination content does not leak into the document body (except footnotes, which become body blocks) |
| AC-DST-011 | Destination groups can contain nested sub-groups |
| AC-DST-012 | The group around a destination that is left out ends with its own `}`: in `{\\rtf1 {\\b a{\\*\\unknowndest x}}b}` only the "a" is bold, and there is no error |

---

## 20. Parser — Error Recovery

| ID | Expected Behavior |
|----|-------------------|
| AC-REC-001 | An unmatched `}` produces an error diagnostic with code `unmatchedClosingBrace`; the token is ignored and parsing continues |
| AC-REC-002 | An unclosed `{` at EOF produces an error diagnostic with code `unclosedGroup` for each unclosed group |
| AC-REC-003 | Nesting beyond 512 levels produces an error diagnostic with code `maxDepthExceeded`; the over-deep group is skipped |
| AC-REC-004 | All recovery scenarios still produce a non-nil `RtfDocument` — the parser never returns nil for the value |
| AC-REC-005 | Multiple errors in a single document are all collected — the parser does not stop at the first error |
| AC-REC-006 | A truncated document (e.g., `{\\rtf1 Hello{`) produces partial results with appropriate diagnostics |
| AC-REC-007 | Malformed font table entries do not prevent parsing of subsequent document content |
| AC-REC-008 | Malformed color table entries do not prevent parsing of subsequent document content. A group inside of the table does not end it: its colors count like the others, and a group that begins with `\\*` is left out. If no color follows a closing brace, it ends the table; each group that is still open there gives an `unclosedGroup` error |

---

## 21. Parser — Diagnostic Codes

| ID | Expected Behavior |
|----|-------------------|
| AC-DGN-001 | Every diagnostic produced by the RTF parser has a non-nil `code` field set to one of the `RtfDiagnosticCode` raw values |
| AC-DGN-002 | Every diagnostic has a `range` pointing to the source location of the issue |
| AC-DGN-003 | Every diagnostic has a human-readable `message` describing the issue |

### RtfDiagnosticCode Reference

| Code | Severity | Triggered By |
|------|----------|-------------|
| `unmatchedClosingBrace` | error | AC-GRP-007, AC-REC-001 |
| `unclosedGroup` | error | AC-GRP-008, AC-REC-002 |
| `maxDepthExceeded` | error | AC-GRP-006, AC-REC-003 |
| `malformedHexByte` | error | AC-LER-001, AC-LER-002, AC-LER-004 |
| `malformedBinaryData` | error | `\\bin` with invalid byte count or truncated data |
| `invalidFontTableEntry` | error | Unrecognizable entry in `\\fonttbl` |
| `invalidColorTableEntry` | error | Malformed `\\colortbl` entry |
| `truncatedDocument` | error | AC-LER-003, unexpected EOF mid-group |
| `unknownControlWord` | warning | Recognized as control word but not in RTF 1.9.1 spec |
| `malformedDestination` | warning | Destination group with unexpected structure |
| `unresolvedFontIndex` | warning | AC-FNT-007 |
| `unresolvedColorIndex` | warning | AC-CLR-008 |
| `unresolvedStyleIndex` | warning | `\\s` references index not in stylesheet |
| `duplicateFontTableEntry` | warning | AC-FNT-008 |
| `duplicateColorTableEntry` | warning | Same color index defined twice |
| `undecodableCharacter` | warning | AC-SYM-009, AC-SYM-018 |
| `unsupportedCodePage` | warning | AC-SYM-018 |
| `skippedUnknownDestination` | info | AC-DST-009 |
| `ignoredControlWord` | info | Known but unsupported in current context |

---

## 22. Text Run — Dual Resolution

| ID | Expected Behavior |
|----|-------------------|
| AC-TRN-001 | Each `RtfTextRun` contains both `format` (resolved values) and `formatIndices` (raw table indices) |
| AC-TRN-002 | `format.fontName` is resolved from the font table using `formatIndices.fontIndex` |
| AC-TRN-003 | `format.foregroundColor` is resolved from the color table using `formatIndices.foregroundColorIndex` |
| AC-TRN-004 | `format.backgroundColor` is resolved from the color table using `formatIndices.backgroundColorIndex` |
| AC-TRN-005 | If the font/color table hasn't been encountered yet when a text run is created, resolved fields are nil but indices are still set |
| AC-TRN-006 | After font/color tables are parsed, subsequent text runs resolve correctly |

---

## 23. Data Model Reference

### RtfDocument

```swift
public struct RtfDocument: Sendable, Equatable, Codable {
    public let metadata: RtfDocumentMetadata?
    public let fontTable: RtfFontTable
    public let colorTable: RtfColorTable
    public let stylesheet: RtfStylesheet
    public let defaultFontIndex: Int?
    public let body: [RtfBlock]
    public let headers: [RtfHeaderFooter]
    public let footers: [RtfHeaderFooter]
}
```

### RtfBlock

```swift
public indirect enum RtfBlock: Sendable, Equatable, Codable {
    case section(RtfSection)
    case paragraph(RtfParagraph)
    case table(RtfTable)
    case pageBreak
    case footnote(RtfParagraph)
    case annotation(RtfAnnotation)
}
```

### RtfTextRun

```swift
public struct RtfTextRun: Sendable, Equatable, Codable {
    public let text: String
    public let format: RtfCharacterFormat          // Resolved values
    public let formatIndices: RtfCharacterFormatIndices  // Raw table indices
}
```

### RtfToken

```swift
public struct RtfToken: TokenProtocol, Sendable, Equatable {
    public let kind: RtfTokenKind
    public let literal: String
    public let range: SourceRange
    public var isEOF: Bool
}
```

### RtfTokenKind

```swift
public enum RtfTokenKind: Sendable, Equatable {
    case groupOpen
    case groupClose
    case controlWord(String, Int?)
    case controlSymbol(Character)
    case text(String)
    case hexByte(UInt8)
    case binaryData(Int)
    case newline
    case eof
}
```

### RtfParseResult

```swift
public struct RtfParseResult: ParseResultProtocol, Sendable {
    public let value: RtfDocument?
    public let ast: RtfASTNode?
    public let tokens: [RtfToken]
    public let diagnostics: DiagnosticCollection
}
```

### RtfASTNode

```swift
public struct RtfASTNode: ASTNodeProtocol, Sendable, Equatable {
    public let kind: RtfASTNodeKind
    public let range: SourceRange
    public let children: [RtfASTNode]
}
```

---

## 24. Integration

| ID | Expected Behavior |
|----|-------------------|
| AC-INT-001 | A full RTF document with font table, color table, metadata, formatted paragraphs, and embedded images parses without errors — all components are accessible on the result |
| AC-INT-002 | `\\b Bold\\b0 not bold\\i italic` produces 3 text runs with correct bold/italic flags |
| AC-INT-003 | `\\plain` after `\\b\\i` resets both bold and italic |
| AC-INT-004 | Font resolution works end-to-end: font table parsed, `\\f0` applied, text run has resolved font name |
| AC-INT-005 | Color resolution works end-to-end: color table parsed, `\\cf1` applied, text run has resolved foreground color |
| AC-INT-006 | `\\qc Centered\\par\\qr Right-aligned` produces paragraphs with correct alignment |
| AC-INT-007 | Hex byte `\\'41` in body text produces a text run containing "A" |
| AC-INT-008 | Escaped braces `\\{` and `\\}` produce literal brace characters in text |
| AC-INT-009 | A document with recoverable errors still produces partial results with diagnostics |
| AC-INT-010 | The `tokenize()` API returns tokens independently of the `parse()` API |
| AC-INT-011 | The parser is stateless: parsing the same input twice produces identical results |

---

## 25. Performance

| ID | Expected Behavior |
|----|-------------------|
| AC-PRF-001 | Lexing a 1 MB RTF document completes in under 500ms on Apple M-series (release build) |
| AC-PRF-002 | Full parsing of 1 MB input completes in under 1000ms |
| AC-PRF-003 | The parser uses an explicit depth counter (not call-stack recursion) for group nesting; 512 levels cause no stack overflow |
| AC-PRF-004 | No global mutable state; multiple parser instances can parse concurrently without contention |
| AC-PRF-005 | Lexing time scales linearly O(n); doubling input produces no more than 2.5x increase |

---

## 26. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| GAP-01 | **No binary content decoding** — Hex payloads stored as strings, not decoded to `Data` | Consumers decode on demand using hex payload |
| GAP-02 | **No RTF generation/serialization** — No API to produce RTF from an `RtfDocument` | Write-back requires a separate serializer |
| GAP-03 | **No streaming/incremental parsing** — `parse(_:)` requires full source in memory | Very large RTF files require full memory allocation |
| GAP-04 | **No OLE object interpretation** — `\\object` groups are captured with metadata but OLE payload is not interpreted | OLE interpretation requires external tooling |
| GAP-05 | **No drawing shape rendering** — `\\shp` drawing shapes are recognized but not fully modeled | Drawing shapes may be added in a future module |
| GAP-06 | **No bidirectional text layout** — `\\rtlpar`, `\\ltrpar` recognized but layout not applied | Bidi layout is a rendering concern, not a parsing concern |
