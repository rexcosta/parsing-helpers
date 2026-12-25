# Acceptance Criteria — JsonParser (Swift)

**Platform:** macOS 23+ / iOS 26+, Swift 6.2+, Swift Package Manager

## 1. Lexer

| ID | Use Case |
|----|----------|
| L-01 | Structural tokens `{ } [ ] : ,` are each recognized as their correct token kind, with an EOF token appended, and no diagnostics produced |
| L-02 | Structural token positions report the correct 0-based line and column for each token in a whitespace-separated input |
| L-03 | A simple quoted string `"hello world"` produces a `.string` token with `stringValue` equal to the unquoted content and `literal` including the quotes |
| L-04 | An empty string `""` produces a `.string` token with an empty `stringValue` |
| L-05 | Common escape sequences (`\n`, `\t`, `\\`, `\"`) inside a string are decoded to their literal character equivalents in `stringValue` |
| L-06 | All eight JSON escape sequences (`\b`, `\f`, `\n`, `\r`, `\t`, `\\`, `\/`, `\"`) are decoded correctly in a single string |
| L-07 | A basic Unicode escape `\u0041` is decoded to the character `A` in `stringValue` |
| L-08 | A surrogate pair `\uD83D\uDE00` is decoded to the grinning face emoji in `stringValue` |
| L-09 | A non-ASCII Unicode escape `\u00E9` is decoded to `e` with acute accent in `stringValue` |
| L-10 | An integer `42` produces a `.number` token with the correct literal |
| L-11 | A negative integer `-42` produces a `.number` token with the correct literal |
| L-12 | A decimal number `3.14` produces a `.number` token with the correct literal |
| L-13 | A number with exponent `-3.14e2` produces a `.number` token with the correct literal |
| L-14 | A number with explicit positive exponent sign `1.5E+10` produces a `.number` token with the correct literal |
| L-15 | Zero `0` produces a valid `.number` token |
| L-16 | Negative zero `-0` produces a valid `.number` token |
| L-17 | Keywords `true`, `false`, and `null` produce `.boolTrue`, `.boolFalse`, and `.null` tokens respectively |
| L-18 | Multiline input correctly tracks line and column numbers across newline boundaries |
| L-19 | Byte offsets are tracked correctly for each token in a sequence |
| L-20 | `\u0000` (escaped null) is a valid Unicode escape that decodes to U+0000. A raw 0x00 byte in string content produces an error diagnostic per LR-13 |

## 2. Lexer Edge Cases

| ID | Use Case |
|----|----------|
| LE-01 | Empty input produces only an EOF token with no diagnostics |
| LE-02 | Whitespace-only input (spaces, tabs, newlines, carriage returns) produces only an EOF token |
| LE-03 | Consecutive structural tokens with no whitespace `{}[]` are each recognized as separate tokens |
| LE-04 | CRLF (`\r\n`) line endings correctly increment the line counter |
| LE-05 | Multiple consecutive string tokens are each decoded with their own correct `stringValue` |
| LE-06 | Multiple number tokens with varied formats (integer, decimal, negative, exponent) are each recognized with the correct literal |
| LE-07 | A string containing only escape sequences (`\n\t\r`) decodes to the correct literal characters |
| LE-08 | A very large integer literal is accepted as a valid `.number` token |
| LE-09 | The literal `0.0` is accepted as a valid `.number` token |
| LE-10 | A number with a negative exponent `1e-10` is accepted as a valid `.number` token |

## 3. Lexer Error Handling

| ID | Use Case |
|----|----------|
| LR-01 | An unterminated string `"hello` produces a `.string` token with the partial content and an error diagnostic mentioning "Unterminated" |
| LR-02 | An invalid escape sequence `\x` produces an error diagnostic mentioning "Invalid escape" with the sequence, and the escaped character is included literally in `stringValue`. That is the whole character, also one of several bytes as in `\é`, and a line break behind the backslash counts as a line |
| LR-03 | Leading zeros in a number `007` produce an error diagnostic mentioning "Leading zeros". The number keeps its value |
| LR-04 | An unexpected character `@` produces an `.unknown` token and an error diagnostic mentioning "Unexpected character". A character that cannot be seen, such as a non-breaking space, is named by its number: "U+00A0" |
| LR-05 | Multiple unexpected characters `@#$` each produce their own `.unknown` token and error diagnostic |
| LR-06 | An incomplete keyword `tru` produces an `.unknown` token and an error diagnostic mentioning "Invalid literal". This is so for every word that JSON does not have, such as `True` or `undefined`. A word is all letters, digits, `_` and `.` in a row, so `0x1F`, `10px`, `1.2.3` and `.5` are one token each, too |
| LR-07 | A lone high surrogate `\uD800` produces a replacement character U+FFFD in `stringValue` and an error diagnostic mentioning "surrogate". What comes behind it is read for itself: `\uD83D\uD83D\uDE00` is U+FFFD and the grinning face emoji |
| LR-08 | An invalid Unicode escape `\uZZZZ` produces an error diagnostic mentioning "Unicode escape" |
| LR-09 | A number with a trailing dot `3.` produces an error diagnostic about a missing digit after the decimal point. The number keeps its value |
| LR-10 | A number with an empty exponent `3e` produces an error diagnostic about a missing digit in the exponent. It has no value |
| LR-11 | A lone minus sign `- ` produces an error diagnostic about a missing digit after the minus. It has no value |
| LR-12 | Input `@#` produces exactly 2 error diagnostics (one for each unknown character), collected in a single pass |
| LR-13 | A control character (code point < U+0020) inside a string literal produces an error diagnostic mentioning "Control character" |
| LR-14 | `+42` is rejected with an error diagnostic mentioning "Leading plus sign not permitted in JSON numbers" |
| LR-15 | `NaN`, `Infinity`, and `-Infinity` are not valid JSON values; each produces an `.unknown` token and error diagnostic |

## 4. Parser

| ID | Use Case |
|----|----------|
| P-01 | An empty object `{}` parses to `.object([])` with an AST range spanning from the opening to closing brace |
| P-02 | An empty array `[]` parses to `.array([])` with a matching AST node |
| P-03 | A simple key-value object `{"key":"value"}` parses to the correct `JsonValue` and produces an AST with one member whose key is `"key"` |
| P-04 | An object with multiple keys `{"a":1,"b":2,"c":3}` parses all key-value pairs into the correct dictionary |
| P-05 | A nested structure `{"a":[1,{"b":true}]}` parses to the correct deeply-nested `JsonValue` tree |
| P-06 | Duplicate keys `{"a":1,"a":2}` resolve to the last value (last-wins semantics as an implementation choice; RFC 8259 §4 states names SHOULD be unique but does not prescribe behavior for duplicates). A `.warning` diagnostic is produced with code `duplicateKey`. The last member stands at its own place, and the ones before it are left out, in the AST too. A member that cannot be read does not count |
| P-07 | A simple array `[1,2,3]` parses to the correct array of number values |
| P-08 | An array containing all six JSON value types `[1,2.5,"hi",true,false,null]` parses each element to its correct `JsonValue` case |
| P-09 | Nested arrays `[[1,2],[3,4]]` parse to the correct nested array structure |
| P-10 | A standalone string `"hello"` parses as a root `JsonValue.string` |
| P-11 | A standalone integer `42` parses as a root `JsonValue.number` |
| P-12 | A standalone decimal with exponent `-3.14e2` parses to the correct `Double` value (-314.0) |
| P-13 | A standalone `true` parses as `JsonValue.bool(true)` |
| P-14 | A standalone `false` parses as `JsonValue.bool(false)` |
| P-15 | A standalone `null` parses as `JsonValue.null` |
| P-16 | The AST node for `{}` has `range.start.offset == 0` and `range.end.offset == 2` |
| P-17 | The AST for `{"key":"value"}` contains member ranges with the correct key `range.start.offset` and colon `range.start.offset` |
| P-18 | `1e309` (overflow) parses to `Double.infinity`. `5e-325` (underflow) parses to `0.0`. `-1e309` parses to `-Double.infinity`. An `.info` diagnostic is produced for values outside IEEE 754 representable range |

## 5. Parser Edge Cases

| ID | Use Case |
|----|----------|
| PE-01 | Empty input produces `nil` for both value and AST, with an error diagnostic "Empty input" |
| PE-02 | Whitespace-only input produces `nil` value with an error diagnostic |
| PE-03 | Deeply nested input (100 levels of `[`) parses successfully without errors |
| PE-04 | Excessively nested input (513 levels of `[`) triggers a depth-limit error diagnostic mentioning "nesting depth". The object or array that lies too deep becomes an error node, and the parser goes on behind it |
| PE-05 | A large array with 1000 elements parses to an array of the correct length |
| PE-05a | Deeply nested objects — 100 levels of `{"a":{"a":...}}` parses successfully, mirroring PE-03 for arrays |
| PE-06 | Unicode keys (`"日本語"`, `"émoji"`) and Unicode string values are parsed correctly |
| PE-07 | A standalone `null` is accepted as a valid root-level JSON value |
| PE-08 | The `JsonParseResult.tokens` array is populated with the tokens from the lexer |

## 6. Parser Error Recovery

| ID | Use Case |
|----|----------|
| PR-01 | Trailing content after a complete value `{} []` parses the first value and produces a diagnostic about unexpected trailing content |
| PR-02 | A trailing comma in an object `{"a":1,}` still parses the valid member and produces a warning diagnostic about the trailing comma |
| PR-03 | A trailing comma in an array `[1,2,3,]` still parses all elements and produces a warning diagnostic about the trailing comma |
| PR-04 | A missing colon in an object `{"a" 1}` produces an error diagnostic mentioning "Expected ':'" |
| PR-05 | A missing value in an object `{"a":,"b":2}` recovers and still parses the subsequent valid member `"b":2` |
| PR-06 | Multiple missing colons `{"a" 1,"b" 2,"c":3}` produce exactly 2 error diagnostics mentioning "Expected ':'", and the valid member `"c":3` is still parsed |
| PR-07 | An unexpected closing brace `}` as the first token produces an error diagnostic and `nil` value |
| PR-08 | An unexpected comma `,` as the first token produces an error diagnostic and `nil` value |
| PR-09 | An unexpected colon `:` as the first token produces an error diagnostic and `nil` value |
| PR-10 | An unclosed object `{"a":1` produces an error diagnostic mentioning "Expected '}'" |
| PR-11 | An unclosed array `[1,2` produces an error diagnostic mentioning "Expected ']'" |
| PR-12 | Error position accuracy: a missing colon on line 2 of multiline input reports the error on line 2 |
| PR-13 | A trailing comma in an object issues a warning-severity diagnostic, not an error |
| PR-14 | Array trailing comma — `[1, 2, 3,]` produces the array `[1, 2, 3]` with a `.warning` diagnostic mentioning "Trailing comma in array". (Mirrors PR-03 explicitly for arrays.) |
| PR-15 | Missing value in array — `[1,,2]` produces an error diagnostic mentioning "Expected value" at the position of the second comma. Recovery: the parser skips the empty slot and produces `[1, 2]` |
| PR-16 | Non-string key — `{1: "value"}` produces an error diagnostic mentioning "Object key must be a string". Recovery: the parser skips the invalid member entirely |
| PR-17 | Missing comma — `[1 2, 3]` and `{"a":1 "b":2}` produce an error diagnostic mentioning "Expected ','". All elements and members are read |
| PR-18 | Wrong closing bracket — `[1, 2}` produces one error diagnostic mentioning "Expected ']'". The bracket ends the array. If there is an object around it, as in `{"a": [1, 2}`, it ends both |
| PR-19 | Unreadable value — `{"a": tru, "b": 2}` has the diagnostic of the lexer only. The parser skips this member and still parses `"b": 2` |
| PR-20 | Unreadable signs beside an item — `[1, @ 2]` or a comment such as `// x` have the diagnostics of the lexer only. The parser leaves them out, and reads all items |
| PR-21 | The parser reports at most one error for each token: `[[[[` has one diagnostic at its end, not four |

## 7. File Reader

| ID | Use Case |
|----|----------|
| FR-01 | A valid UTF-8 JSON file on disk is read and its content is returned as a string |
| FR-02 | Attempting to read a non-existent file path throws a `fileNotFound` error |
| FR-03 | Attempting to read a file with invalid UTF-8 encoding throws an `invalidEncoding` error |
| FR-04 | A file beginning with the UTF-8 BOM (U+FEFF, bytes `EF BB BF`) has the BOM silently stripped before parsing (by ParserCore's `SourceFileReader`, per AC-FIL-005). No diagnostic is emitted. The first token's range starts at byte offset 0 (the BOM is removed from the source string before the lexer sees it, so offsets are relative to the post-strip content) |
| FR-05 | A zero-byte file produces `JsonParseResult(value: nil, ast: nil, tokens: [eof], diagnostics: [error: "Empty input"])` |

## 8. Integration

| ID | Use Case |
|----|----------|
| IN-01 | Parsing fixture `simple_object.json` returns the correct field values (`name`, `version`, `active`) with no errors |
| IN-02 | Parsing fixture `nested.json` returns the correct nested structure including `users` array and `metadata: null` |
| IN-03 | Parsing fixture `all_types.json` returns the correct value for each of the six JSON types plus empty containers |
| IN-04 | Parsing fixture `unicode.json` returns correctly decoded Unicode strings including CJK characters, emoji, and `\u`-escaped values |
| IN-05 | Parsing fixture `empty_object.json` returns `.object([])` with no errors |
| IN-06 | Parsing fixture `empty_array.json` returns `.array([])` with no errors |
| IN-07 | Calling `parseFile(at:)` with a non-existent path throws a `fileNotFound` error |
| IN-08 | The `tokenize(_:)` API returns the correct token kinds and count for a simple object input |
| IN-09 | The `parse(_:)` API returns a complete `JsonParseResult` with value, AST, and tokens for valid input |
| IN-10 | The `parse(_:)` API returns a non-nil partial result and `hasErrors == true` for malformed input |
| IN-11 | The `hasErrors` property returns `false` for valid input and `true` for empty input |

## 9. End-to-End

| ID | Use Case |
|----|----------|
| E2E-01 | A valid JSON string round-trips through `parse(_:)` producing a non-nil value, non-nil AST, and no errors |
| E2E-02 | The AST root node range covers the entire input from offset 0 to the source string length |
| E2E-03 | The non-EOF tokens span from offset 0 to the source string length, covering the entire input |
| E2E-04 | The `JsonValue` tree and `JsonASTNode` tree are structurally consistent (matching nesting, keys, element counts) |
| E2E-05 | A complex multi-level nested JSON object with arrays, strings, numbers, booleans, and null parses with all values accessible at every nesting depth |
| E2E-06 | Malformed input with recoverable errors still produces a partial `JsonValue` object containing the successfully parsed members |
| E2E-07 | Surrogate pair round-trip — Parsing a file containing `{"emoji": "\uD83D\uDE00"}` via `parseFile(at:)` produces `JsonValue.string` with Swift `String` value equal to the grinning face emoji (U+1F600) |

## 10. API Surface

| ID | Expected Behavior |
|----|-------------------|
| AS-01 | `JsonParser.parse(_: String) -> JsonParseResult` is the primary entry point; accepts a Swift `String`, returns `JsonParseResult` synchronously without throwing |
| AS-02 | `JsonParser.tokenize(_: String) -> [JsonToken]` is a lexer-only entry point; returns all tokens including EOF without parsing |
| AS-03 | `JsonParser.parseFile(at: URL) throws -> JsonParseResult` throws `SourceFileError.fileNotFound` or `.invalidEncoding` on IO failure |
| AS-04 | `JsonParser` is instantiated via `init()` with no arguments; all entry points are instance methods |
| AS-05 | Each call to `parse(_:)` or `tokenize(_:)` is stateless and independent; identical input produces identical results |
| AS-06 | `parse(_:)` never throws; all issues are communicated via `JsonParseResult.diagnostics` |
| AS-07 | `JsonParseResult.hasErrors` returns `true` if any diagnostic has severity `.error` (aggregates lexer + parser phases) |
| AS-08 | `JsonParseResult.tokens` is always populated (at minimum an EOF token) regardless of parse success |
| AS-09 | `JsonParser` and all public API types conform to `Sendable` |
| AS-10 | `parseFile(at:)` with a UTF-16 BOM file throws `SourceFileError.invalidEncoding`; no partial result produced |

## 11. Data Model Reference

| ID | Expected Behavior |
|----|-------------------|
| DM-01 | `JsonValue` is an enum with exactly six cases: `object`, `array`, `string`, `number`, `bool`, `null` |
| DM-02 | `JsonValue.object` stores ordered `[(key: String, value: JsonValue)]` preserving source document order (not `Dictionary`) |
| DM-03 | `JsonValue.number` wraps `Double`; `9007199254740993` produces nearest IEEE 754 value; `JsonToken.literal` preserves full source string |
| DM-04 | `JsonASTNode.range` uses half-open UTF-8 byte offsets `[range.start.offset, range.end.offset)`; `{}` has `range.start.offset == 0` and `range.end.offset == 2` |
| DM-05 | A `JsonASTNodeKind.error` node stands for each element or member that has no value; its range covers the tokens of this item; surrounding valid nodes remain intact |
| DM-06 | `JsonToken.literal` contains raw source text including delimiters (e.g., `"hello"` has `literal == "\"hello\""`) |
| DM-07 | `Diagnostic.range` uses the same `range.start.offset`/`range.end.offset` UTF-8 byte offset convention as `JsonToken.range` and `JsonASTNode.range` |
| DM-08 | `JsonParseResult.hasErrors` is computed: `true` iff at least one diagnostic has `severity == .error` |
| DM-09 | `Severity` uses ParserCore's 3-case enum (`.error`, `.warning`, `.info`); JSON parser emits `.error`, `.warning`, and `.info`; duplicate keys produce `.warning`; missing colons produce `.error`; precision loss (P-18) produces `.info` |
| DM-10 | All public types conform to both `Sendable` and `Equatable` |
| DM-11 | Every diagnostic produced by the JSON parser has a non-nil `code` field set to one of the `JsonDiagnosticCode` values |

### JsonDiagnosticCode Enum

| Code | Severity | Triggered By |
|------|----------|-------------|
| unterminatedString | error | LR-01 |
| invalidEscapeSequence | error | LR-02 (invalid escape `\x`), LR-08 (invalid Unicode escape `\uZZZZ`) |
| leadingZeros | error | LR-03 |
| unexpectedCharacter | error | LR-04 (single `@`), LR-05 (multiple `@#$`) |
| invalidLiteral | error | LR-06 (incomplete keyword `tru`, other words), LR-15 |
| loneSurrogate | error | LR-07 |
| trailingDot | error | LR-09 |
| emptyExponent | error | LR-10 |
| loneMinus | error | LR-11 |
| unescapedControlCharacter | error | LR-13 |
| leadingPlusSign | error | LR-14 |
| trailingComma | warning | PR-02, PR-03, PR-14 |
| duplicateKey | warning | P-06 |
| depthLimitExceeded | error | PE-04, PF-06 |
| emptyInput | error | PE-01, PE-02 |
| trailingContent | error | PR-01 |
| expectedColon | error | PR-04, PR-06 |
| expectedComma | error | PR-17 |
| expectedValue | error | PR-05, PR-07, PR-08, PR-09, PR-15 |
| expectedClosingBrace | error | PR-10, PR-18 |
| expectedClosingBracket | error | PR-11, PR-18, PR-21 |
| nonStringKey | error | PR-16 |
| precisionLoss | info | P-18 |

## 12. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| GAP-01 | **No lossless large-integer representation** — `Double` wraps all numbers; integers >2^53 lose precision; `JsonToken.literal` is the escape hatch | Consumers needing exact large integers must use `JsonToken.literal` |
| GAP-02 | **No UTF-16/UTF-32 transcoding** — Non-UTF-8 files rejected with `invalidEncoding` per RFC 8259 §8.1 | Legacy non-UTF-8 JSON must be transcoded externally |
| GAP-03 | **No streaming/incremental parsing** — `parse(_:)` requires full source in memory | Very large JSON files require full memory allocation |
| GAP-04 | **No JSON serialization** — No API to serialize `JsonValue` back to JSON text | Use `Foundation.JSONSerialization` for output |
| GAP-05 | **No JSON Schema validation** — Parser enforces RFC 8259 syntax only | Schema validation requires a separate layer |
| GAP-06 | **No JSON Pointer/Path support** — No query API for navigating `JsonValue` by path | Manual tree traversal required |
| GAP-07 | **No direct `Diagnostic.line`/`column` properties** — Line/column are accessible via `Diagnostic.range.start.line`/`.column` (from `SourcePosition`) | Consumers use `diagnostic.range.start.line` and `.column` for human-readable positions |
| GAP-08 | **No comment support (strict spec)** — `//` and `/* */` produce error diagnostics; no lenient mode. What stands around a comment is read all the same (PR-20) | JSON5/JSONC input must be preprocessed |

## 13. Performance

| ID | Expected Behavior |
|----|-------------------|
| PF-01 | Lexing a 1 MB JSON string completes in under 500ms on Apple M-series (release build) |
| PF-02 | Full parsing of 1 MB input completes in under 1000ms |
| PF-03 | Memory allocated during parsing does not exceed 10x input byte size |
| PF-04 | Parser uses explicit depth counter (not call-stack recursion) for nesting; 512 levels cause no stack overflow |
| PF-05 | Lexing time scales linearly O(n); doubling input produces no more than 2.5x increase. So does the time for an object with many keys, also if all of them come twice |
| PF-06 | 512-level nested input parses without stack overflow; 513th level produces depth-limit diagnostic |
| PF-07 | No global mutable state; multiple instances parse concurrently without contention |
| PF-08 | `parse(_:)` is single-pass over tokens; no second pass or backtracking beyond LL(1) lookahead |

## Review Findings & Amendments

> **Note:** All corrections and new criteria below have been integrated into their respective sections above.

### 1. Corrections

- **P-06 (Duplicate Keys):** Change attribution from "per RFC 8259" to "as an implementation choice; RFC 8259 §4 states names SHOULD be unique but does not prescribe behavior for duplicates." Add: duplicate keys emit a `.warning` severity diagnostic with the key name and both positions.
- **LR-07 (Lone Surrogate):** Clarify that U+FFFD substitution is this parser's chosen recovery strategy, not an RFC mandate. RFC 8259 requires valid Unicode but does not specify recovery behavior.
- **LR-02 (Invalid Escape):** Specify that for `\x`, the `stringValue` contains the literal character `x` WITHOUT the backslash. The backslash is consumed as the escape introducer and is not preserved.
- **PE-03/PE-04 (Depth Limit):** The exact nesting depth limit is **512**. PE-03 updated: "100 levels of nesting parses successfully (well under the 512 limit)." PE-04 updated: "513 levels of nesting produces an error diagnostic mentioning 'nesting depth'."
- **LR-12:** Strengthen from "at least 2" to: "Input `@#` produces exactly 2 error diagnostics (one for each unknown character), collected in a single pass."

### 2. Missing Definitions — Formal Data Model

```swift
/// The parsed JSON value tree (semantic representation)
public enum JsonValue: Sendable, Equatable {
    case object([(key: String, value: JsonValue)])  // Ordered array of pairs (preserves insertion order)
    case array([JsonValue])
    case string(String)
    case number(Double)  // Note: integers >2^53 lose precision — see Limitations
    case bool(Bool)
    case null
}

/// A syntax node preserving source positions (lossless representation)
public struct JsonASTNode: Sendable, Equatable {
    public let kind: JsonASTNodeKind
    public let range: SourceRange       // Half-open UTF-8 byte offset range [start, end)
    public let children: [JsonASTNode]
}

public enum JsonASTNodeKind: Sendable, Equatable {
    case object
    case array
    case member(key: String)
    case string
    case number
    case bool
    case null
    case error  // An element or member without a value
}

/// SourceRange is defined in ParserCore with `start: SourcePosition` and `end: SourcePosition`.
/// Half-open interval [start, end) using UTF-8 byte offsets via SourcePosition.offset.
public struct SourceRange: Sendable, Equatable {
    public let start: SourcePosition  // start.offset is UTF-8 byte offset, 0-based
    public let end: SourcePosition    // end.offset is UTF-8 byte offset, exclusive
}

/// A lexer token
public struct JsonToken: Sendable, Equatable {
    public let kind: JsonTokenKind
    public let literal: String           // Raw source text including delimiters
    public let range: SourceRange        // Position in source
    public var stringValue: String? { }  // Decoded content (strings only)
}

public enum JsonTokenKind: Sendable, Equatable {
    case leftBrace, rightBrace           // { }
    case leftBracket, rightBracket       // [ ]
    case colon, comma                    // : ,
    case string                          // "..."
    case number                          // numeric literal
    case boolTrue, boolFalse             // true, false
    case null                            // null
    case eof                             // end of input
    case unknown                         // unrecognized character or word
}

/// A diagnostic message from lexing or parsing (uses ParserCore's Diagnostic type)
/// Note: `code` is String? (from ParserCore). The JSON parser always populates it with
/// a JsonDiagnosticCode raw value. See ParserCore AC for the shared Diagnostic contract.
public struct Diagnostic: Sendable, Equatable {
    public let severity: Severity
    public let message: String
    public let range: SourceRange
    public let code: String?              // Always non-nil; set to JsonDiagnosticCode.rawValue
}

public enum Severity: Sendable, Equatable, Hashable, Comparable {
    case info
    case warning
    case error
}
// Note: JSON parser uses ParserCore's 3-case Severity and emits .error, .warning, and .info

/// The complete result of parsing
public struct JsonParseResult: Sendable {
    public let value: JsonValue?         // nil on fatal parse error
    public let ast: JsonASTNode?         // Root AST node
    public let tokens: [JsonToken]       // All tokens from lexer
    public let diagnostics: DiagnosticCollection // All issues from lexer + parser
    public var hasErrors: Bool {         // true if any diagnostic has severity .error
        diagnostics.contains { $0.severity == .error }
    }
}
```

### 3. Clarifications

**Offset Convention:**
All positions in this parser use **UTF-8 byte offsets** with **half-open ranges** `[start, end)`. For ASCII-only input, byte offset equals character index. For multi-byte characters (e.g., PE-06 Unicode keys), the offset advances by the character's UTF-8 byte count. This convention is chosen for compatibility with source-map tools and RFC 8259 §8.1's UTF-8 encoding mandate.

**Number Precision Limitation:**
`JsonValue.number` wraps Swift `Double` (IEEE 754 binary64). Integers larger than 2^53 (9,007,199,254,740,992) lose precision silently. This is a known limitation consistent with JavaScript's `Number` type. Consumers requiring exact large-integer representation should use `JsonToken.literal` to access the raw numeric string.

**Object Member Order:**
`JsonValue.object` uses an ordered array of `(key, value)` pairs, preserving source document order. Standard Swift `Dictionary` is NOT used because it does not guarantee order. `JsonASTNode` children for object members also preserve source order.

**AST Error Nodes:**
An element or member that has no value (e.g., because its colon is missing, or its value is no JSON) becomes a `JsonASTNodeKind.error` node in the array or object. The `range` of this node goes from the first to the last token of the item, without the comma behind it. Between two commas it covers the second one. Surrounding valid nodes are preserved. An item with a mistake that still has a value, such as an unterminated string, is a normal node. If the text has no value at all, `ast` is `nil`.

**Parser Approach:**
The parser uses a loop with an explicit stack of open containers and a depth counter. It does NOT rely on the call stack for depth limiting. The depth counter increments on `{` and `[`, decrements on `}` and `]`. When the counter reaches 512, the next `{` or `[` produces an error diagnostic, and the parser skips everything up to its closing bracket.

**CR Handling:**
A standalone `\r` (not followed by `\n`) increments the line counter by 1, consistent with treating `\r`, `\n`, and `\r\n` as line terminators.

**hasErrors Aggregation:**
`hasErrors` aggregates diagnostics from BOTH lexer and parser phases. Empty input produces zero lexer diagnostics but one parser diagnostic ("Empty input"), so `hasErrors` returns `true` for empty input.

### 4. New Criteria

**PR-14:** Array trailing comma — `[1, 2, 3,]` produces the array `[1, 2, 3]` with a `.warning` diagnostic mentioning "Trailing comma in array". (Mirrors PR-03 explicitly for arrays.)

**PR-15:** Missing value in array — `[1,,2]` produces an error diagnostic mentioning "Expected value" at the position of the second comma. Recovery: the parser skips the empty slot and produces `[1, 2]`.

**PR-16:** Non-string key — `{1: "value"}` produces an error diagnostic mentioning "Object key must be a string". Recovery: the parser skips the invalid member entirely.

**FR-04:** UTF-8 BOM — A file beginning with the UTF-8 BOM (U+FEFF, bytes `EF BB BF`) has the BOM silently stripped before parsing (by ParserCore's `SourceFileReader`, per AC-FIL-005). No diagnostic is emitted. The first token's range starts at byte offset 0 (the BOM is removed from the source string before the lexer sees it, so offsets are relative to the post-strip content).

**FR-05:** Empty file — A zero-byte file produces `JsonParseResult(value: nil, ast: nil, tokens: [eof], diagnostics: [error: "Empty input"])`.

**E2E-07:** Surrogate pair round-trip — Parsing a file containing `{"emoji": "\uD83D\uDE00"}` via `parseFile(at:)` produces `JsonValue.string` with Swift `String` value equal to the grinning face emoji (U+1F600).

**PE-05a:** Deeply nested objects — 100 levels of `{"a":{"a":...}}` parses successfully, mirroring PE-03 for arrays.

### 5. Resolved Questions

**RQ-1: Should `JsonValue.number` be changed to `Decimal` or `JsonNumber` for lossless representation?**
**Decision:** No. Keep `JsonValue.number(Double)`. The spec already commits to this throughout. `JsonToken.literal` is the sanctioned escape hatch for consumers requiring lossless representation of integers >2^53. Add AC: a very large integer literal (e.g., `9007199254740993`) is accepted as a valid `.number` token; `JsonToken.literal` equals the full source string; `JsonValue.number`'s `Double` value is the nearest representable IEEE 754 double; no diagnostic is emitted.

**RQ-2: Should the parser reject or transcode UTF-16/UTF-32 encoded files?**
**Decision:** Reject with `invalidEncoding` error. Do not attempt transcoding. RFC 8259 §8.1 mandates UTF-8. Transcoding would silently accept non-conformant input and break the UTF-8 byte-offset position contract used by all source ranges. Add AC: a file beginning with a UTF-16 BOM (`FE FF` or `FF FE`) or UTF-32 BOM throws `invalidEncoding`. No partial parse result is produced.

**RQ-3: Should `JsonParseResult.value` for `{} []` (trailing content) be `{}` or `nil`?**
**Decision:** First value `{}` (non-nil), with an `.error` diagnostic about unexpected trailing content. PR-01 already says "parses the first value." Returning `nil` would be stricter than the parser's stance on missing colons or trailing commas, which is inconsistent. The diagnostic severity is `.error` because extra root-level content is not valid JSON per RFC 8259.

**RQ-4: What does the partially-recovered object contain for PR-06 (multiple missing colons)?**
**Decision:** `JsonValue` contains only valid members (semantic representation). `JsonASTNode` contains error nodes at invalid member positions (lossless representation). For `{"a" 1,"b" 2,"c":3}`: `JsonValue` = `.object([("c", .number(3))])`, `JsonASTNode` = object with two error nodes + one valid member, diagnostics = exactly 2 `.error` diagnostics mentioning "Expected ':'".

**RQ-5: Should diagnostic ranges cover exact offending tokens, or is line/column sufficient?**
**Decision:** Full `SourceRange` with UTF-8 byte offsets (half-open `[start, end)`). Line/column is derivable from byte offsets but must not be stored separately on `Diagnostic`. Byte offsets are already the canonical representation across all tokens and AST nodes, and are required for source-map tool compatibility.
