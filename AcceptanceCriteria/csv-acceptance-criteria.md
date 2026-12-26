# Acceptance Criteria — CsvParser

**Architecture:** Single-pass parser (no separate lexer phase)
**Spec baseline:** RFC 4180 + real-world extensions
**Platform:** macOS 23+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Date:** 2026-03-31

**Terminology:** A "data row" is any non-comment, non-header record.

---

## 1. API Behavior

| ID | Expected Behavior |
|----|-------------------|
| AC-API-001 | `parse(_ source:)` accepts a `String` and returns a `CsvDocument` synchronously |
| AC-API-002 | `parseStream(_ source:)` accepts a `String` and returns an `AsyncStream<CsvRow>` |
| AC-API-003 | `parseFile(at:)` accepts a file URL and returns a `CsvDocument` synchronously; it is `throws` and throws `SourceFileError` for IO-level failures |
| AC-API-004 | `parseFileStream(at:)` accepts a file URL and returns an `AsyncStream<CsvRow>`; it is `throws` and throws `SourceFileError` for IO-level failures |
| AC-API-005 | Both `parse()` and `parseStream()` produce the same row sequence for identical input |
| AC-API-006 | `parseStream()` yields each row individually as it is fully parsed, then finishes the stream |
| AC-API-007 | `CsvParser` can be instantiated with no arguments via `init()` using default configuration |
| AC-API-008 | `CsvParser` can be instantiated with `init(configuration:)` accepting a `CsvConfiguration` |
| AC-API-009 | `CsvConfiguration` provides sensible defaults: `nil` delimiter (auto-detect; comma is the fallback per AC-DLM-007), `"` quote character, `#` comment prefix, header row enabled, whitespace trimming disabled, strict mode disabled |
| AC-API-010 | Setting `configuration.delimiter` to an explicit character disables auto-detection |
| AC-API-011 | Setting `configuration.commentPrefix` to `nil` disables comment-line detection |
| AC-API-012 | The parser is reusable — calling `parse()` multiple times with different input returns independent results |
| AC-API-013 | `parse(_: String)` and `parseStream(_: String)` are NOT throwing — all issues are reported via diagnostics |

---

## 2. Core Parsing (RFC 4180 Compliance)

### 2.1 Record Separation

| ID | Expected Behavior |
|----|-------------------|
| AC-REC-001 | CRLF (`\r\n`) terminates a record (RFC 4180 standard) |
| AC-REC-002 | LF (`\n`) alone terminates a record (extension) |
| AC-REC-003 | CR (`\r`) alone terminates a record (extension) |
| AC-REC-004 | Mixed line endings within a single file are handled correctly (each recognized independently) |
| AC-REC-005 | The last record in the file may or may not end with a line terminator; both cases parse correctly |
| AC-REC-006 | Multiple consecutive blank lines produce empty records (one per blank line) |

### 2.2 Field Separation

| ID | Expected Behavior |
|----|-------------------|
| AC-FLD-001 | The configured delimiter character separates fields within a record |
| AC-FLD-002 | Adjacent delimiters (e.g., `,,`) produce an empty field between them |
| AC-FLD-003 | A trailing delimiter at the end of a record produces a trailing empty field |
| AC-FLD-004 | A leading delimiter at the start of a record produces a leading empty field |
| AC-FLD-005 | A record with no delimiter characters is parsed as a single field |
| AC-FLD-006 | Whitespace surrounding delimiters is preserved in field values by default (not trimmed) |
| AC-FLD-007 | When `configuration.trimWhitespace` is `true`, leading and trailing whitespace is trimmed from unquoted fields |

### 2.3 Header Row

| ID | Expected Behavior |
|----|-------------------|
| AC-HDR-001 | When `configuration.hasHeaderRow` is `true`, the first non-comment record is consumed as column names (this record is not a data row) |
| AC-HDR-002 | Column names from the header are accessible on the returned `CsvDocument` |
| AC-HDR-003 | Data rows can be accessed by column name via the header mapping |
| AC-HDR-004 | When `configuration.hasHeaderRow` is `false`, no record is consumed as a header; all records are data rows |
| AC-HDR-005 | Duplicate column names in the header row are allowed but produce a warning diagnostic |

---

## 3. Quoting and Escaping

| ID | Expected Behavior |
|----|-------------------|
| AC-QUO-001 | A field enclosed in double quotes (`"..."`) preserves the literal content between the quotes |
| AC-QUO-002 | A quoted field containing the delimiter character preserves the delimiter as literal content |
| AC-QUO-003 | A quoted field containing a LF newline (`\n`) preserves the embedded newline as part of the field value |
| AC-QUO-004 | A quoted field containing a CRLF (`\r\n`) preserves the embedded CRLF as part of the field value |
| AC-QUO-005 | A quoted field containing a CR (`\r`) preserves the embedded CR as part of the field value |
| AC-QUO-006 | Two consecutive double quotes inside a quoted field (`""`) are unescaped to a single double quote (RFC 4180) |
| AC-QUO-007 | An empty quoted field (`""` with nothing between the quotes, i.e., four characters: `,"",`) produces an empty string |
| AC-QUO-008 | A quoted field containing only escaped quotes (`""""`) produces a single `"` character |
| AC-QUO-009 | Whitespace before the opening quote of a field is DISCARDED (not included in the field value); the field is still treated as quoted and its value starts from the character after the opening quote |
| AC-QUO-010 | Whitespace after the closing quote of a field before the next delimiter produces a warning diagnostic |
| AC-QUO-011 | An unquoted field containing a double quote character in the middle is treated as literal text with a warning diagnostic |
| AC-QUO-012 | An unterminated quoted field (no closing quote before EOF) returns the partial content with an error diagnostic |
| AC-QUO-013 | The quote character is configurable via `configuration.quoteCharacter` (e.g., single quote `'`) |
| AC-QUO-014 | A quoted field that spans multiple lines is correctly reassembled as a single field value |
| AC-QUO-015 | A quoted field containing only whitespace (spaces, tabs) preserves the whitespace literally |
| AC-QUO-016 | An unterminated quoted field (AC-QUO-012) has `wasQuoted` set to `true`. It ends with its line, not with a delimiter in it, and the next record begins on the next line. Content between the opening quote and the end of the line is the partial field value. |

---

## 4. Delimiter Auto-Detection and Configuration

| ID | Expected Behavior |
|----|-------------------|
| AC-DLM-001 | When `configuration.delimiter` is `nil`, the parser auto-detects the delimiter from the input |
| AC-DLM-002 | Auto-detection inspects the first N rows (configurable, default 10) to determine the delimiter. Empty lines and comments do not count |
| AC-DLM-003 | Comma (`,`) is detected as the delimiter when it is the most frequent candidate separator |
| AC-DLM-004 | Tab (`\t`) is detected as the delimiter when it is the most frequent candidate separator |
| AC-DLM-005 | Semicolon (`;`) is detected as the delimiter when it is the most frequent candidate separator |
| AC-DLM-006 | Pipe (`\|`) is detected as the delimiter when it is the most frequent candidate separator |
| AC-DLM-007 | When auto-detection finds no candidate separators, the parser defaults to comma |
| AC-DLM-008 | Auto-detection ignores delimiter candidates that appear inside quoted fields |
| AC-DLM-009 | Auto-detection selects the candidate that produces the most consistent column count across sampled rows |
| AC-DLM-010 | An explicitly configured delimiter overrides auto-detection entirely |
| AC-DLM-011 | The detected delimiter is accessible on the returned `CsvDocument` |
| AC-DLM-012 | When auto-detection encounters ambiguous input (equal frequency/consistency among candidates), the parser falls back to priority order: comma > tab > semicolon > pipe |
| AC-CFG-001 | Setting `delimiter` to the same character as `quoteCharacter`, or one of them to a line break, emits an `.error` diagnostic with code `.invalidConfiguration` at parse time (before any rows are processed) and returns a `CsvDocument` with zero rows. A stream has no rows then either. `configuration.problem` gives the diagnostic |

---

## 5. Encoding and BOM Handling

| ID | Expected Behavior |
|----|-------------------|
| AC-ENC-001 | UTF-8 input without BOM is parsed correctly (default encoding) |
| AC-ENC-002 | UTF-8 BOM (`EF BB BF`) at the start of the file is stripped and does not appear in the first field. In a string, U+FEFF at the start is left out too, but the ranges count it, so that they fit the string. In a file they do not, as `SourceFileReader` returns the text without it |
| AC-ENC-003 | UTF-16 LE BOM (`FF FE`) is detected and the file content is transcoded to a string (applies ONLY to file-based APIs: `parseFile`, `parseFileStream`) |
| AC-ENC-004 | UTF-16 BE BOM (`FE FF`) is detected and the file content is transcoded to a string (applies ONLY to file-based APIs: `parseFile`, `parseFileStream`) |
| AC-ENC-005 | UTF-32 LE BOM (`FF FE 00 00`) is detected and the file content is transcoded to a string |
| AC-ENC-006 | UTF-32 BE BOM (`00 00 FE FF`) is detected and the file content is transcoded to a string |
| AC-ENC-007 | A BOM appearing mid-file (not at byte offset 0) is treated as regular content, not stripped |
| AC-ENC-008 | Bytes of a file that are no UTF-8 produce a replacement character and a warning diagnostic at the field (`invalidEncoding`) |
| AC-ENC-009 | A configurable encoding override (`configuration.encoding`) forces a specific decoding, bypassing BOM detection. A file that cannot be read like this throws `SourceFileError.invalidEncoding(URL)` |
| AC-ENC-010 | A file containing only a BOM and no data produces an empty document with zero rows |

---

## 6. Comment Lines

| ID | Expected Behavior |
|----|-------------------|
| AC-CMT-001 | A line starting with the comment prefix character (`#` by default) is skipped entirely and not parsed as a data row |
| AC-CMT-002 | The comment prefix character is configurable via `configuration.commentPrefix` |
| AC-CMT-003 | A comment character appearing inside a quoted field does **not** trigger comment-line behavior; the field content is preserved |
| AC-CMT-004 | A line containing only the comment character (with optional trailing whitespace) is treated as a comment |
| AC-CMT-005 | Comment lines do not count toward the logical data row index |
| AC-CMT-006 | Comment lines can appear before the header row, between data rows, or after the last data row |
| AC-CMT-007 | Skipped comment lines are recorded in diagnostics as info-severity entries so consumers know they existed |
| AC-CMT-008 | When `configuration.commentPrefix` is `nil`, comment detection is disabled and all lines are parsed as data |

---

## 7. Type Inference

### 7.1 String

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-001 | Any field that does not match a more specific type is inferred as `string` |
| AC-TYP-002 | A quoted field is always initially parsed as a raw string before type inference is applied |

### 7.2 Int

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-003 | A field matching the pattern `^-?[0-9]+$` (optional leading minus, the digits `0` to `9` only) is inferred as `int`. Digits of other scripts (`٣`) are a `string` |
| AC-TYP-004 | A field with leading zeros is inferred as `string`, not `int`, to preserve semantics (zip codes, IDs). "Leading zero" means two or more digits where the first is `0` (e.g., `007`, `0123`). The single digit `0` alone is inferred as `int`. |
| AC-TYP-005 | An integer value exceeding the platform's `Int` range is inferred as `string` with a warning diagnostic |

### 7.3 Double

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-006 | A field matching decimal format (e.g., `3.14`, `-0.5`, `.5`, `10.0`) is inferred as `double`. Hexadecimal numbers (`0x1.8`), `inf` and `nan` are a `string` |
| AC-TYP-007 | A field in scientific notation (e.g., `1.5e10`, `2E-3`, `-3.0e+2`) is inferred as `double`. A number that is too large for a `Double` (`1e400`) is a `string` with a warning diagnostic (`doubleOverflow`) |
| AC-TYP-008 | Locale-specific decimal separators (e.g., comma as decimal point) are **not** auto-inferred; they require explicit configuration |

### 7.4 Bool

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-009 | `true` and `false` (case-insensitive) are inferred as `bool` |
| AC-TYP-010 | `yes`/`no`, `1`/`0` as boolean values are **not** auto-inferred by default (to avoid ambiguity with integers and plain text) |
| AC-TYP-011 | Additional boolean mappings (e.g., `Y`/`N`, `on`/`off`, `1`/`0`) are configurable via `configuration.boolMappings` |

### 7.5 Date

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-012 | ISO 8601 date strings (e.g., `2026-03-31`) are inferred as `date` when date inference is enabled. It is midnight in UTC, on every device. The year needs four digits |
| AC-TYP-013 | ISO 8601 datetime strings (e.g., `2026-03-31T14:30:00Z`) are inferred as `date`. The zone is `Z`, `+01:00`, `+0100` or `+01` |
| AC-TYP-014 | Non-ISO date formats are supported via configurable date format patterns in `configuration.dateFormats`. A date without a zone is in UTC |

### 7.6 Null

| ID | Expected Behavior |
|----|-------------------|
| AC-TYP-015 | An empty unquoted field is inferred as `null` |
| AC-TYP-016 | The literal strings `null`, `NULL`, `NA`, `N/A`, `NaN` are inferred as `null` (configurable via `configuration.nullMarkers`). Note: `NaN` mapping to `null` is a deliberate design decision; IEEE 754 `NaN` semantics are lost. If distinct NaN representation is needed, a `CsvValue.nan` case should be added in a future revision. |
| AC-TYP-017 | An explicitly quoted empty field (`""`) is inferred as an empty `string`, **not** `null` |
| AC-TYP-018 | The null marker list is configurable — markers can be added or removed via `configuration.nullMarkers` |

---

## 8. Ragged Rows and Row Validation

| ID | Expected Behavior |
|----|-------------------|
| AC-ROW-001 | A row with fewer fields than the expected column count is padded with `null` values to match the expected width |
| AC-ROW-002 | Padding a short row produces a warning diagnostic identifying the row number and the number of missing fields |
| AC-ROW-003 | A row with more fields than the expected column count preserves the extra fields and produces a warning diagnostic |
| AC-ROW-004 | When no header row exists, the first data row establishes the expected column count |
| AC-ROW-005 | A completely empty row (blank line, no fields) is treated as a row containing a single empty field. This is intentional behavior. When `configuration.skipBlankLines` is `true`, blank lines are discarded instead. |
| AC-ROW-006 | When `configuration.strictMode` is `true`, ragged-row warnings are promoted to error-severity diagnostics |
| AC-ROW-007 | Row numbering in diagnostics is 0-based and accounts for skipped comment lines |
| AC-ROW-008 | Each `CsvRow` tracks both the logical row index (data rows only, 0-based) and the original source line number (0-based, including comments and blanks) |
| AC-ROW-009 | When headers are absent and the first data row is ragged relative to subsequent rows, the first data row's field count establishes the canonical `columnCount`. Later rows are padded/truncated per AC-ROW-001/AC-ROW-003. |
| AC-ROW-010 | A row that lacks more than half of its fields keeps only those that the text has. So a short row needs at most about twice the memory of its own fields, and the memory of a document grows with its text, and not with columns times rows: 3,000 rows of one field below a header with 3,000 commas take about 3 MB. `fields` makes the missing fields of such a row each time it is read, so a loop over its columns should read it once. For every other row, reading `fields` copies nothing |
| AC-ROW-011 | A short row is equal to a row that is made from all of its fields, and both encode to the same JSON. The range of a missing field is empty and stands at the end of the row. `field(named:)` finds these fields too |

---

## 9. Schema Validation

| ID | Expected Behavior |
|----|-------------------|
| AC-SCH-001 | A schema definition can specify expected column names and their types |
| AC-SCH-002 | When schema validation is enabled, the header row column names are checked against the schema |
| AC-SCH-003 | A column present in the schema but missing from the header produces an error diagnostic |
| AC-SCH-004 | A column present in the header but not in the schema produces a warning diagnostic |
| AC-SCH-005 | Each field value is checked against the declared column type after type inference |
| AC-SCH-006 | A type mismatch produces a diagnostic with the row number, column name, expected type, and actual value |
| AC-SCH-007 | Schema validation is optional and disabled by default |
| AC-SCH-008 | The schema supports marking columns as required (non-nullable) or optional (nullable) |
| AC-SCH-009 | A required column containing a `null` value produces an error diagnostic, also if a short row lacks the column |
| AC-SCH-010 | Schema validation runs after type inference, comparing inferred types against declared types |
| AC-SCH-011 | Schema column matching uses COLUMN NAME when headers are present, and POSITIONAL INDEX when headers are absent. `ColumnDef.name` is used for display in diagnostics when matching by index. |

---

## 10. Streaming

| ID | Expected Behavior |
|----|-------------------|
| AC-STR-001 | `parseStream()` yields rows one at a time as each row is fully parsed |
| AC-STR-002 | A quoted field spanning multiple lines is buffered internally until the closing quote before the row is yielded |
| AC-STR-003 | Streaming a large file (100,000+ rows) does not require loading the entire file content into memory. A file in another encoding than UTF-8 is read as a whole |
| AC-STR-004 | When `hasHeaderRow` is `true`, the header is parsed first and available on each yielded row's context |
| AC-STR-005 | Cancelling the task that reads the `AsyncStream` ends it. Rows are made only when they are asked for, so nothing goes on behind a stream that nobody reads |
| AC-STR-006 | Streaming handles embedded newlines in quoted fields correctly — the row is not yielded prematurely |
| AC-STR-007 | When auto-detection is enabled during streaming, the first N rows are sampled, then all rows (including sampled ones) are yielded in order |
| AC-STR-008 | Diagnostics are accessible during streaming (emitted alongside rows), not only after completion. Those about the text in front of a row, such as the header or a comment, stand in the `diagnostics` of this row. Those behind the last row are left out |
| AC-STR-009 | `parseFileStream()` uses incremental file reads and does not load all bytes up front. If the file cannot be read any more, the row that needs the bytes has an `.error` diagnostic (`fileReadFailed`), and the stream ends |
| AC-STR-010 | Streaming produces identical row data to batch `parse()` for the same input |
| AC-STR-011 | The auto-detection sample buffer is bounded at `autoDetectSampleSize` effective rows. If `autoDetectSampleSize` exceeds 1000, the parser emits an `.info` diagnostic noting potential memory impact on streaming (`largeDetectionSample`). |

---

## 11. Diagnostics

| ID | Expected Behavior |
|----|-------------------|
| AC-DIA-001 | Each diagnostic carries a severity level: `error`, `warning`, or `info` |
| AC-DIA-002 | Each diagnostic carries a `range: SourceRange` (byte-offset span, conforming to ParserCore) and convenience fields: `row: Int?` (0-based source row) and `column: Int?` (0-based field index) |
| AC-DIA-003 | An unterminated quoted field produces an error-severity diagnostic |
| AC-DIA-004 | A ragged row (too few or too many fields) produces a warning-severity diagnostic |
| AC-DIA-005 | Duplicate header column names produce a warning-severity diagnostic |
| AC-DIA-006 | Invalid byte sequences in the input produce a warning-severity diagnostic |
| AC-DIA-007 | Schema validation failures produce error-severity diagnostics |
| AC-DIA-008 | Diagnostics are collected on the `CsvDocument` in batch mode and emitted alongside rows in streaming mode |
| AC-DIA-009 | Multiple diagnostics from a single parse run are all collected (not just the first) |
| AC-DIA-010 | Each diagnostic includes a human-readable message describing the issue |

---

## 12. Edge Cases

| ID | Expected Behavior |
|----|-------------------|
| AC-EDG-001 | Empty string input `""` returns an empty document with zero rows and zero columns |
| AC-EDG-002 | Input containing only a single LF (`\n`) returns a document with one empty row |
| AC-EDG-003 | Input containing only a single CRLF (`\r\n`) returns a document with one empty row |
| AC-EDG-004 | A file with only a header row and no data rows returns a document with column names but zero data rows |
| AC-EDG-005 | A single-column file (no delimiters in any row) parses each line as a one-field row |
| AC-EDG-006 | A field containing only whitespace (spaces, tabs) is preserved as-is when trimming is disabled |
| AC-EDG-007 | A field containing an unescaped double quote in the middle of unquoted content produces a warning diagnostic |
| AC-EDG-008 | Fields containing Unicode characters (emoji, CJK, combining characters, RTL text) are preserved correctly, also when a field starts with a combining character |
| AC-EDG-009 | A field containing null bytes (`\0`) is preserved in the output (or produces a diagnostic depending on configuration) |
| AC-EDG-010 | Very large fields (1 MB+) are parsed without crash or truncation |
| AC-EDG-011 | Very wide rows (1,000+ columns) are parsed without crash |
| AC-EDG-012 | Very long files (1,000,000+ rows) are parsed without crash in batch mode |
| AC-EDG-013 | A file where every field is quoted parses correctly |
| AC-EDG-014 | A file where no fields are quoted parses correctly |
| AC-EDG-015 | Mixed quoted and unquoted fields within the same row parse correctly |
| AC-EDG-016 | An empty quoted field adjacent to delimiters (`,"",`) produces an empty string field |
| AC-EDG-017 | Three consecutive delimiters (`,,,`) produce three empty fields (four fields total in that span) |
| AC-EDG-018 | A file ending without a final newline parses the last row correctly |
| AC-EDG-019 | A file ending with multiple trailing newlines produces one empty row per trailing newline |
| AC-EDG-020 | A single row containing a quoted field with both embedded newlines and escaped quotes is parsed as one row with correct field content |
| AC-EDG-021 | Input with Windows-style CRLF mixed with Unix-style LF on different lines is handled correctly |
| AC-EDG-022 | A header row with trailing whitespace in column names: whitespace is preserved by default, trimmed when `trimWhitespace` is enabled |
| AC-EDG-023 | A BOM immediately followed by a quote character: the BOM is stripped and the quote is processed normally |
| AC-EDG-024 | A comment prefix character appearing inside a multi-line quoted field is treated as field content, not as a comment |
| AC-EDG-025 | Auto-detection with a file whose first rows are comment lines: comments are skipped and detection uses the first non-comment rows |

---

## 13. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| AC-GAP-001 | **No multi-character delimiters** — Only single-character delimiters are supported (e.g., `::` or `\|\|` are not valid delimiters) | Files using multi-character separators must be preprocessed |
| AC-GAP-002 | **No fixed-width column format** — Only delimited formats are supported; fixed-width positional columns are not recognized | Fixed-width files require a separate parser |
| AC-GAP-003 | **No backslash escape mode** — Only RFC 4180 doubled-quote escaping (`""`) is supported; backslash escaping (`\"`) is not an option | Files using backslash escaping need preprocessing or a different parser |
| AC-GAP-004 | **No locale-aware number parsing** — European decimal format (e.g., `1.234,56`) is not auto-detected; requires explicit configuration | Users with locale-specific data must configure parsing manually |
| AC-GAP-005 | **No automatic charset detection beyond BOM** — Encoding is inferred from BOM only; content-based charset sniffing (e.g., detecting Shift-JIS) is not performed | Files without BOM in non-UTF-8 encodings require explicit encoding configuration |
| AC-GAP-006 | **No CSV writing/serialization** — This is a parser only; no functionality to produce CSV output from structured data | Writing CSV requires a separate serializer |
| AC-GAP-007 | **No nested/hierarchical data support** — Fields containing structured data (e.g., JSON objects, arrays) are treated as plain strings | Embedded structured data must be parsed separately by the consumer |
| AC-GAP-008 | **An open quote makes a stream read ahead** — Only the end of the file shows that a quoted field has no closing quote. Up to there, all bytes behind the quote are kept in memory | A broken file can need as much memory as with `parseFile` |

---

## 14. Data Model Reference

### CsvDocument

| Field | Type | Description |
|-------|------|-------------|
| `columnNames` | `[String]?` | Column names from the header row; `nil` if no header row |
| `rows` | `[CsvRow]` | Parsed data rows (excludes the header row) |
| `delimiter` | `Character` | The delimiter that was used (detected or configured) |
| `diagnostics` | `[Diagnostic]` | All diagnostics collected during parsing |
| `rowCount` | `Int` | Number of data rows |
| `columnCount` | `Int` | Number of columns (from header or first data row) |
| `sourceURL` | `URL?` | The file URL when created via `parseFile(at:)` or `parseFileStream(at:)`; `nil` when created via string-based APIs |

### CsvRow

| Field | Type | Description |
|-------|------|-------------|
| `index` | `Int` | Logical row index (0-based, data rows only) |
| `sourceLineNumber` | `Int` | 0-based line number in the original source file |
| `fields` | `[CsvField]` | Ordered field values for this row, with a `null` field for each column that a short row lacks (AC-ROW-010) |
| `range` | `SourceRange` | Byte-offset span of the entire row in the source |
| `columnNames` | `[String]?` | Header names, populated from document header (for streaming ergonomics) |
| `diagnostics` | `[Diagnostic]` | Per-row diagnostics for streaming inspection |

### CsvField

| Field | Type | Description |
|-------|------|-------------|
| `value` | `String` | Raw string content of the field |
| `range` | `SourceRange` | Byte-offset span in the source |
| `wasQuoted` | `Bool` | Whether the field was enclosed in quote characters |
| `typedValue` | `CsvValue` | Type-inferred value |
| `columnIndex` | `Int` | 0-based column position |

### CsvValue (Sum Type)

| Case | Payload | Description |
|------|---------|-------------|
| `string` | `String` | Text value |
| `int` | `Int` | Integer value (no leading zeros) |
| `double` | `Double` | Floating-point value |
| `bool` | `Bool` | Boolean value |
| `date` | `Date` | Date or datetime value |
| `null` | — | Absent or explicitly null value |

### CsvConfiguration

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `delimiter` | `Character?` | `nil` (auto-detect) | Field separator; `nil` enables auto-detection |
| `quoteCharacter` | `Character` | `"` | Character used to enclose quoted fields |
| `commentPrefix` | `String?` | `#` | Lines starting with this string are skipped; `nil` disables comments |
| `hasHeaderRow` | `Bool` | `true` | Whether the first non-comment row is a header |
| `nullMarkers` | `[String]` | `["null", "NULL", "NA", "N/A", "NaN"]` | Strings treated as null (in addition to empty unquoted fields) |
| `dateFormats` | `[String]` | `["yyyy-MM-dd", "yyyy-MM-dd'T'HH:mm:ssZ"]` | Date format patterns for type inference |
| `boolMappings` | `[String: Bool]?` | `nil` | Additional boolean string mappings (e.g., `["Y": true, "N": false]`) |
| `trimWhitespace` | `Bool` | `false` | Trim leading/trailing whitespace from unquoted fields |
| `encoding` | `Encoding?` | `nil` (auto-detect from BOM) | Force a specific character encoding |
| `maxFieldSize` | `Int?` | `nil` (unlimited) | Maximum allowed field size in characters; fields exceeding this are truncated and produce a warning diagnostic |
| `strictMode` | `Bool` | `false` | When `true`, ragged-row warnings are promoted to errors |
| `autoDetectSampleSize` | `Int` | `10` | Number of rows to sample for delimiter auto-detection |
| `skipBlankLines` | `Bool` | `false` | When `true`, completely blank lines are discarded instead of producing empty rows |
| `typeInference` | `Bool` | `true` | When `false`, all fields remain raw strings (no type inference is applied) |

### Diagnostic

| Field | Type | Description |
|-------|------|-------------|
| `severity` | `Severity` | One of: `error`, `warning`, `info` |
| `message` | `String` | Human-readable description of the issue |
| `range` | `SourceRange` | Byte-offset span in the source (conforms to ParserCore) |
| `code` | `String?` | Machine-readable diagnostic code (converted from `CsvDiagnosticCode` enum) |
| `row` | `Int?` | 0-based source row number (convenience, if applicable) |
| `column` | `Int?` | 0-based field/column index (convenience, if applicable) |

### CsvSchema (for Schema Validation)

| Field | Type | Description |
|-------|------|-------------|
| `columns` | `[ColumnDef]` | Ordered column definitions |

### ColumnDef

| Field | Type | Description |
|-------|------|-------------|
| `name` | `String` | Expected column name |
| `type` | `CsvValue type` | Expected value type (`string`, `int`, `double`, `bool`, `date`) |
| `required` | `Bool` | If `true`, null values in this column produce an error |
| `dateFormats` | `[String]?` | Optional per-column date format override; falls back to `configuration.dateFormats` when `nil` |

---

## 15. Lexer / Tokenization

> Note: This parser uses a single-pass architecture with no separate lexer phase. This section documents the token-level scanning contract used internally.

| ID | Expected Behavior |
|----|-------------------|
| AC-LEX-001 | The scanner recognizes four field classes: `quotedField`, `unquotedField`, `delimiter`, and `lineTerminator`; each is associated with the source byte offset at which it begins |
| AC-LEX-002 | A `quotedField` token spans from the opening quote through the closing quote (inclusive); the raw literal includes quote characters, the decoded `value` excludes them |
| AC-LEX-003 | An `unquotedField` token spans from after the preceding delimiter (or start of record) up to but not including the next delimiter or line terminator |
| AC-LEX-004 | A `delimiter` token is a single character matching the configured or detected delimiter; its source byte offset is tracked |
| AC-LEX-005 | A `lineTerminator` token covers the full terminator sequence: `\n`, `\r`, or `\r\n`; its byte length is correctly reported |
| AC-LEX-006 | An unterminated quoted field produces an `errorToken` with partial content, the opening quote offset, and `CsvDiagnosticCode.unterminatedQuotedField` |
| AC-LEX-007 | A comment line produces a `commentLine` token spanning from the comment prefix through end of line (exclusive of terminator) |
| AC-LEX-008 | A BOM at byte offset 0 is consumed as a zero-length `bom` token; it does not become part of any field token. A `.bomDetected` info-severity diagnostic is emitted when a BOM is encountered. |
| AC-LEX-009 | The scanner tracks a `sourceByteOffset` counter that advances correctly for multi-byte UTF-8 sequences |
| AC-LEX-010 | Scanning the same input twice produces identical token sequences with identical source offsets |

---

## 16. File Reader

| ID | Expected Behavior |
|----|-------------------|
| AC-FR-001 | A valid UTF-8 CSV file on disk is read and parsed; no diagnostic is produced for a well-formed file |
| AC-FR-002 | A non-existent file path throws `SourceFileError.fileNotFound(URL)` before any parsing begins |
| AC-FR-003 | A file lacking read permission throws `SourceFileError.permissionDenied(URL)` before any parsing begins |
| AC-FR-004 | A UTF-8 BOM (`EF BB BF`) at the start of a file is stripped; the first field value does not contain BOM bytes |
| AC-FR-005 | A UTF-16 LE file (BOM `FF FE`) is detected via BOM, transcoded to UTF-8, and parsed identically to equivalent UTF-8 input |
| AC-FR-006 | A UTF-16 BE file (BOM `FE FF`) is detected via BOM, transcoded to UTF-8, and parsed |
| AC-FR-007 | A file containing only a BOM and no data produces an empty `CsvDocument` with zero rows |
| AC-FR-008 | CRLF line endings are preserved for the parser's record-separation logic |
| AC-FR-009 | When `configuration.encoding` is set explicitly, that encoding is used unconditionally and BOM detection is skipped. Only a BOM of this same encoding is left out |
| AC-FR-010 | `CsvDocument.sourceURL` is set to the file URL when created via `parseFile(at:)`; `nil` when created via `parse(_ source: String)` |

---

## 17. Integration

| ID | Expected Behavior |
|----|-------------------|
| AC-IN-001 | Fixture `simple.csv` (comma-delimited, header, 3 columns, 5 rows) returns correct column names and all 15 field values with no diagnostics |
| AC-IN-002 | Fixture `quoted_fields.csv` (embedded commas, newlines, escaped quotes) returns each field correctly unescaped |
| AC-IN-003 | Fixture `all_types.csv` (integer, double, bool, date, null, string) returns correct inferred `CsvValue` for every field |
| AC-IN-004 | Fixture `unicode.csv` (CJK, emoji, RTL, combining characters) returns correct Unicode string values |
| AC-IN-005 | Fixture `ragged_rows.csv` returns correct diagnostics for each short/long row with padding applied |
| AC-IN-006 | Fixture `comments.csv` returns only data rows; skipped comment lines produce `info` diagnostics |
| AC-IN-007 | Fixture `semicolon_delimited.csv` with auto-detection correctly identifies `;` as delimiter |
| AC-IN-008 | `parseFile(at:)` with non-existent path throws `SourceFileError.fileNotFound` |
| AC-IN-009 | `parse(_ source:)` returns complete `CsvDocument` with populated `columnNames`, `rows`, `delimiter`, and `diagnostics` for valid input |
| AC-IN-010 | `parse(_ source:)` returns `CsvDocument` with error-severity diagnostic for unterminated quoted field; document is still fully populated |

---

## 18. End-to-End

| ID | Expected Behavior |
|----|-------------------|
| AC-E2E-001 | Valid CSV parsed via `parse(_:)` produces zero error-severity diagnostics, non-nil `columnNames` (when `hasHeaderRow`), and correct row count |
| AC-E2E-002 | Every `CsvRow.sourceLineNumber` correctly maps to the physical line in the original input |
| AC-E2E-003 | Every `CsvField.columnIndex` is in range `[0, columnCount - 1]` |
| AC-E2E-004 | Every `Diagnostic` has non-empty `message`, valid `severity`, and `row` referencing an actual source line |
| AC-E2E-005 | `parse(_:)` and `parseStream(_:)` with identical input produce identical row sequences (fields, index, sourceLineNumber) |
| AC-E2E-006 | A CSV exercising every feature simultaneously (BOM, header, comments, quoted fields, mixed line endings, auto-detected semicolons, type inference, ragged row) parses correctly at every level |
| AC-E2E-007 | `parse(_:)` and `parseFile(at:)` on identical content produce structurally identical `CsvDocument` instances |
| AC-E2E-008 | `parseFileStream(at:)` produces the same row sequence as `parseFile(at:)` on the same file |

---

## 19. Performance

| ID | Expected Behavior |
|----|-------------------|
| AC-PER-001 | Batch parsing of a 50 MB CSV achieves minimum 150 MB/s throughput on Apple M-series (release build, no type inference, no schema) |
| AC-PER-002 | Streaming parsing of the same 50 MB file achieves minimum 100 MB/s throughput |
| AC-PER-003 | Peak memory during batch parsing does not exceed 3x input size |
| AC-PER-004 | Streaming peak memory is bounded regardless of file size (500 MB file uses no more memory than 10 MB file within constant factor) |
| AC-PER-005 | 1,000,000+ row file parses without crash, stack overflow, or unbounded memory growth |
| AC-PER-006 | 1,000+ column row parses without crash or quadratic-time behavior |
| AC-PER-007 | Single 1 MB+ field parses without crash or truncation |
| AC-PER-008 | `parseFileStream(at:)` uses incremental I/O and does not load entire file before yielding first row |
| AC-PER-009 | Delimiter auto-detection on a 500 MB file has constant-time sampling overhead relative to file size |
| AC-PER-010 | Type inference adds no more than 20% overhead compared to raw string mode for the same input |

---

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above.

### 1. Corrections

- **AC-API-009:** Clarify that the default delimiter is `nil` (auto-detect), not comma. Comma is the fallback of auto-detection per AC-DLM-007.
- **AC-QUO-009:** Specify that whitespace before the opening quote is DISCARDED (not included in field value). The field value starts from the character after the opening quote.
- **AC-TYP-004:** Clarify that `0` alone is inferred as `int`. "Leading zero" means two or more digits where the first is `0` (e.g., `007`, `0123`).
- **AC-TYP-016:** `NaN` maps to `.null` — document this as a deliberate design decision. Note: IEEE 754 `NaN` semantics are lost. If distinct NaN representation is needed, a `CsvValue.nan` case should be added in a future revision.
- **AC-REC-006 / AC-ROW-005:** Document that blank lines producing empty rows is INTENTIONAL behavior per this parser's design. Add a new configuration option `skipBlankLines: Bool = false` to `CsvConfiguration` for consumers who want to suppress this.
- **AC-HDR-001 / AC-ROW-004:** Unify terminology — define "data row" as "any non-comment, non-header record" in a new terminology note.

### 2. Missing Definitions

Add the following type definitions:

```swift
/// File-based APIs (parseFile, parseFileStream) throw SourceFileError from ParserCore.
/// SourceFileError cases: .fileNotFound(URL), .invalidEncoding(URL), .permissionDenied(URL), .readFailed(URL)
/// No CSV-specific error type is needed — parse(_:) and parseStream(_:) never throw.

/// Machine-readable diagnostic codes
public enum CsvDiagnosticCode: String, Sendable, Equatable, Codable {
    case unterminatedQuotedField
    case invalidCharacterAfterQuote
    case unquotedFieldContainsQuote
    case duplicateColumnName
    case inconsistentFieldCount
    case ambiguousDelimiter
    case commentLineSkipped
    case invalidConfiguration
    case typeMismatch
    case schemaMismatch
    case missingRequiredColumn
    case extraColumn
    case nullRequiredField
    case fieldSizeLimitExceeded
    case intOverflow
    case doubleOverflow
    case invalidEncoding
    case largeDetectionSample
    case fileReadFailed
}
// Not built yet: bomDetected (AC-LEX-008), nullByteDetected (AC-EDG-009). No diagnostic uses ambiguousDelimiter.

/// Updated Diagnostic struct — conforms to ParserCore model with CSV convenience fields
public struct Diagnostic: Sendable, Equatable {
    public let severity: Severity // .error, .warning, .info
    public let message: String
    public let range: SourceRange         // byte-offset span (ParserCore conformance)
    public let code: String?              // machine-readable code (from CsvDiagnosticCode enum)
    public let row: Int?                  // 0-based source row (convenience)
    public let column: Int?               // 0-based field/column index (convenience)
}

/// Updated CsvConfiguration additions
extension CsvConfiguration {
    public var skipBlankLines: Bool // default: false
    public var typeInference: Bool // default: true — set false for raw string mode
    public var maxFieldSize: Int? // default: nil (unlimited)
}

/// CsvRow addition for streaming ergonomics
extension CsvRow {
    public var columnNames: [String]? // Header names, populated from document header
}

/// Separate type descriptor for schema definitions
public enum CsvValueType: String, Sendable, Codable {
    case string, int, double, bool, date, null
}
```

### 3. Clarifications

**Position Indexing Convention:**
All position indices are 0-based, matching the ParserCore `SourcePosition` convention:
- `sourceLineNumber`, `Diagnostic.row`, `index`, `columnIndex`, and `Diagnostic.column` are all 0-based
- Display layers add 1 when presenting positions to humans

**throws Contract:**
- `parseFile(at:)` and `parseFileStream(at:)` are `throws` — they throw `SourceFileError` for IO-level failures
- `parse(_: String)` and `parseStream(_: String)` are NOT throwing — all issues are reported via diagnostics

**BOM Detection Scope:**
BOM detection (AC-ENC-003 through AC-ENC-006) applies ONLY to file-based APIs (`parseFile`, `parseFileStream`). String-based APIs receive already-decoded Swift `String` values where encoding is resolved.

**maxFieldSize Exceeded Behavior:**
When `maxFieldSize` is exceeded, the field is TRUNCATED to the limit, a `.fieldSizeLimitExceeded` diagnostic (severity: `.warning`) is emitted, and parsing continues. The truncated field's `value` contains only the first `maxFieldSize` characters. A negative limit counts as 0.

**Error Recovery Strategy:**
The parser uses BEST-EFFORT recovery — it NEVER stops on error-severity diagnostics. `CsvDocument` is always fully populated. The `diagnostics` array on the document contains all issues encountered. Callers should check `diagnostics.contains(where: { $0.severity == .error })` to determine if the result is trustworthy.

**autoDetectSampleSize Counting:**
`autoDetectSampleSize` counts EFFECTIVE data rows (non-comment, non-blank rows). Comment lines and blank lines consumed during sampling do not count toward the sample size.

**Streaming Diagnostic Emission:**
During streaming with auto-detection, diagnostics generated during the sampling phase are emitted as part of the first yielded row's context. They are NOT interleaved with subsequent rows.

**Null Byte Handling (AC-EDG-009):**
Add `controlCharacterHandling: ControlCharacterHandling = .preserve` to `CsvConfiguration`:

```swift
public enum ControlCharacterHandling: Sendable {
    case preserve    // Keep null bytes and control characters as-is
    case strip       // Remove silently
    case diagnostic  // Replace with empty string and emit .info diagnostic
}
```

### 4. New Criteria

**AC-CFG-001:** Setting `delimiter` to the same character as `quoteCharacter`, or one of them to a line break, emits an `.error` diagnostic with code `.invalidConfiguration` at parse time (before any rows are processed) and returns a `CsvDocument` with zero rows.

**AC-QUO-016:** An unterminated quoted field (AC-QUO-012) has `wasQuoted` set to `true`. It ends with its line, and the next record begins on the next line. Content between the opening quote and the end of the line is the partial field value.

**AC-STR-011:** The auto-detection sample buffer is bounded at `autoDetectSampleSize` effective rows. If `autoDetectSampleSize` exceeds 1000, the parser emits an `.info` diagnostic noting potential memory impact on streaming.

**AC-ROW-009:** When headers are absent and the first data row is ragged relative to subsequent rows, the first data row's field count establishes the canonical `columnCount`. Later rows are padded/truncated per AC-ROW-001/AC-ROW-003.

**AC-SCH-011:** Schema column matching uses COLUMN NAME when headers are present, and POSITIONAL INDEX when headers are absent. `ColumnDef.name` is used for display in diagnostics when matching by index.

**AC-DOC-001:** `CsvDocument` includes `sourceURL: URL?`, populated when created via `parseFile(at:)` or `parseFileStream(at:)`, `nil` when created via string-based APIs.

### 5. Resolved Questions

**RQ-1: Per-column `dateFormats` in schema definitions.**
**Decision:** Yes. Add `dateFormats: [String]?` to `ColumnDef` as an optional override. The global `configuration.dateFormats` remains the default when no column-level override is present. Real-world CSVs routinely mix date formats across columns (e.g., `order_date` as `MM/dd/yyyy` alongside `created_at` as ISO 8601). Per-column overrides eliminate ambiguity when the global list contains multiple patterns.

**RQ-2: `.decimal` case in `CsvValue` for financial use cases.**
**Decision:** Yes, opt-in. Add `.decimal(Decimal)` to `CsvValue`, gated behind `configuration.useDecimalForNumbers: Bool = false`. When enabled, fields that would have been inferred as `.double` become `.decimal` instead. `.int` inference is unaffected. This avoids IEEE 754 precision loss for financial amounts while preserving backward compatibility and avoiding performance overhead for the default case.

**RQ-3: `.url` case in `CsvValue` for URL-typed fields.**
**Decision:** No. URLs lack unambiguous lexical patterns — bare hostnames, `mailto:` addresses, path strings, and template variables would produce false positives. URL fields remain `.string`. Consumer-side conversion via `URL(string:)` is trivial and domain-appropriate.

**RQ-4: Timezone preservation in date fields.**
**Decision:** Collapse to UTC `Foundation.Date`. The original timezone offset string is always recoverable from `CsvField.value`, which is populated regardless of type inference. Introducing a `CsvDate` wrapper type would add complexity without sufficient benefit given the existing escape hatch.

**RQ-5: Throughput benchmark target.**
**Decision:** Yes. Minimum targets: 150 MB/s for batch parsing (`parse(_: String)`) and 100 MB/s for streaming (`parseFileStream(at:)`). Measured on Apple M-series hardware, release build (`-O`), UTF-8 without BOM, comma-delimited, no type inference, no schema validation. These are non-regression baselines for developer use, not CI pass/fail gates.

**RQ-6: `metadata` dictionary on `CsvDocument`.**
**Decision:** No. Parser-owned types should not carry consumer-written data. `[String: Any]` is not `Sendable`, conflicting with the concurrency-safe design. Consumers should use a domain-specific wrapper (e.g., `struct ParsedFile { let document: CsvDocument; let annotation: MyType }`).

**RQ-7: Streaming schema validation per-row.**
**Decision:** Yes, with non-blocking emission. Validation errors are side-channel diagnostics attached to the individual `CsvRow` that triggered them, consistent with the best-effort recovery model. Row emission is never blocked. Add `diagnostics: [Diagnostic]` field to `CsvRow` for per-row inspection. This is consistent with AC-STR-008 (diagnostics accessible during streaming) and the error recovery strategy (parser never stops on error-severity diagnostics).
