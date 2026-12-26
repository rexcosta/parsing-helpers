# Acceptance Criteria — ParserCore

**Purpose:** Shared foundation types and protocols for all parser packages (JsonParser, CsvParser, XmlParser, YamlParser, SqlParser, MarkdownParser, DbmlParser, RtfParser, MermaidCore)
**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Date:** 2026-04-01

---

## 1. Context

ParserCore provides the common infrastructure that every parser in this workspace depends on. It eliminates duplication of source tracking, diagnostics, token contracts, result types, file reading, and streaming patterns. Each parser imports ParserCore and extends its protocols/types with format-specific behavior.

### Design Principles

- **Zero format-specific knowledge** — ParserCore knows nothing about JSON, XML, SQL, etc.
- **Protocol-oriented** — Define contracts (protocols), not implementations. Parsers conform; consumers program against protocols.
- **Value types** — All public types are structs or enums. No classes, no reference semantics, no inheritance.
- **Sendable everywhere** — Every public type conforms to `Sendable`. Parsers must be safe for concurrent use across isolation boundaries.

---

## 2. Source Position Tracking

### 2.1 SourcePosition

| ID | Expected Behavior |
|----|-------------------|
| AC-POS-001 | `SourcePosition` is a struct with `offset: Int` (UTF-8 byte offset, 0-based), `line: Int` (0-based), and `column: Int` (0-based) |
| AC-POS-002 | `SourcePosition` conforms to `Sendable`, `Equatable`, `Hashable`, `Comparable`, and `Codable` |
| AC-POS-003 | Comparison (`Comparable`) orders by `offset` only — `line` and `column` are informational |
| AC-POS-004 | A static `SourcePosition.zero` is available, representing `offset: 0, line: 0, column: 0` |
| AC-POS-005 | `SourcePosition` conforms to `CustomStringConvertible` with format `"line:column"` using **1-based** values for human readability (e.g., offset 0, line 0, column 0 displays as `"1:1"`) |

### 2.2 SourceRange

| ID | Expected Behavior |
|----|-------------------|
| AC-RNG-001 | `SourceRange` is a struct with `start: SourcePosition` and `end: SourcePosition` |
| AC-RNG-002 | `SourceRange` uses half-open interval semantics: `[start, end)` — the byte at `end.offset` is excluded |
| AC-RNG-003 | `SourceRange` conforms to `Sendable`, `Equatable`, `Hashable`, and `Codable` |
| AC-RNG-004 | `SourceRange` provides a computed `length: Int` property equal to `end.offset - start.offset` |
| AC-RNG-005 | `SourceRange` provides a computed `isEmpty: Bool` property (`true` when `start.offset == end.offset`) |
| AC-RNG-006 | `SourceRange` provides a `contains(_ position: SourcePosition) -> Bool` method (inclusive start, exclusive end) |
| AC-RNG-007 | `SourceRange` provides an `overlaps(_ other: SourceRange) -> Bool` method |
| AC-RNG-008 | `SourceRange` provides a `union(_ other: SourceRange) -> SourceRange` method returning the smallest range covering both |
| AC-RNG-009 | Given a `SourceRange` and the original input `String`, extracting the substring at `[start.offset ..< end.offset]` (as UTF-8 byte offsets) reproduces the original source text verbatim |
| AC-RNG-010 | A static `SourceRange.empty` is available, with both start and end at `SourcePosition.zero` |
| AC-RNG-011 | `SourceRange` provides `substring(from source: String) -> String` that extracts the covered text from the original input |
| AC-RNG-012 | `SourceRange` provides `intersection(_ other: SourceRange) -> SourceRange?` returning the overlapping region, or `nil` if the ranges do not overlap |
| AC-RNG-013 | In `substring(from:)`, an offset inside a character stands for the start of that character, as in Swift's own strings: of `é`, `0..<1` gives nothing and `1..<2` gives `é`. The reason: ranges side by side give the whole text, with nothing missing and nothing twice, and the result never has a character that is not in the text, such as U+FFFD |

---

## 3. Diagnostics

### 3.1 Severity

| ID | Expected Behavior |
|----|-------------------|
| AC-SEV-001 | `Severity` is an enum with cases: `.error`, `.warning`, `.info` |
| AC-SEV-002 | `Severity` conforms to `Sendable`, `Equatable`, `Hashable`, `Comparable`, and `Codable` |
| AC-SEV-003 | Ordering: `.error` > `.warning` > `.info` |

### 3.2 Diagnostic

| ID | Expected Behavior |
|----|-------------------|
| AC-DIA-001 | `Diagnostic` is a struct with `severity: Severity`, `message: String`, `range: SourceRange`, and `code: String?` (machine-readable diagnostic code, defaults to `nil`) |
| AC-DIA-002 | `Diagnostic` conforms to `Sendable`, `Equatable`, and `Codable` |
| AC-DIA-003 | `Diagnostic` conforms to `CustomStringConvertible` with format `"severity: message (at line:column)"` when code is nil; format `"severity: message (at line:column) [code]"` when code is non-nil |
| AC-DIA-004 | Convenience initializers: `Diagnostic.error(_:at:code:)`, `Diagnostic.warning(_:at:code:)`, `Diagnostic.info(_:at:code:)` create diagnostics with the given severity, message, range, and optional code (defaulting to `nil`) |

### 3.3 DiagnosticCollection

| ID | Expected Behavior |
|----|-------------------|
| AC-DCL-001 | `DiagnosticCollection` is a struct that accumulates diagnostics during parsing |
| AC-DCL-002 | `append(_ diagnostic: Diagnostic)` adds a diagnostic to the collection |
| AC-DCL-003 | `hasErrors: Bool` returns `true` if any diagnostic has severity `.error` |
| AC-DCL-004 | `hasWarnings: Bool` returns `true` if any diagnostic has severity `.warning` |
| AC-DCL-005 | `errors: [Diagnostic]` filters to error-severity diagnostics only |
| AC-DCL-006 | `warnings: [Diagnostic]` filters to warning-severity diagnostics only |
| AC-DCL-007 | `all: [Diagnostic]` returns all diagnostics in insertion order |
| AC-DCL-008 | `DiagnosticCollection` conforms to `Sendable`, `Equatable`, `Sequence`, and `Codable` (iterates over all diagnostics in order) |
| AC-DCL-009 | `DiagnosticCollection` can be initialized empty via `init()` or from an array via `init(_ diagnostics: [Diagnostic])` |
| AC-DCL-010 | `DiagnosticCollection` provides `count: Int` returning the total number of diagnostics |
| AC-DCL-011 | `DiagnosticCollection` provides `isEmpty: Bool` returning `true` when count is zero |

---

## 4. Token Protocol

| ID | Expected Behavior |
|----|-------------------|
| AC-TOK-001 | `TokenProtocol` is a protocol requiring `range: SourceRange` (source position of the token) |
| AC-TOK-002 | `TokenProtocol` requires `literal: String` (raw source text as it appears in the input, including delimiters) |
| AC-TOK-003 | `TokenProtocol` requires `isEOF: Bool` (whether this token represents end of input) |
| AC-TOK-004 | `TokenProtocol` requires conformance to `Sendable` and `Equatable` |
| AC-TOK-005 | Each parser defines its own concrete token type (e.g., `JsonToken`, `XmlToken`) conforming to `TokenProtocol` |
| AC-TOK-006 | For tokens with decoded content (strings, identifiers), parsers define a `stringValue: String?` property on their concrete type — this is NOT part of `TokenProtocol` since not all formats have decoded string content |

---

## 5. AST Node Protocol

| ID | Expected Behavior |
|----|-------------------|
| AC-AST-001 | `ASTNodeProtocol` is a protocol requiring `range: SourceRange` (source extent of the node) |
| AC-AST-002 | `ASTNodeProtocol` requires conformance to `Sendable` and `Equatable` |
| AC-AST-003 | Each parser defines its own concrete AST node types conforming to `ASTNodeProtocol` |

---

## 6. Parse Result Protocol

| ID | Expected Behavior |
|----|-------------------|
| AC-RES-001 | `ParseResultProtocol` is a protocol parameterized by associated types `Value: Sendable`, `Token: TokenProtocol`, and `ASTNode: ASTNodeProtocol` |
| AC-RES-002 | `ParseResultProtocol` requires `value: Value?` — the parsed semantic value (`nil` on fatal error) |
| AC-RES-003 | `ParseResultProtocol` requires `ast: ASTNode?` — the syntax tree root (`nil` on fatal error) |
| AC-RES-004 | `ParseResultProtocol` requires `tokens: [Token]` — all tokens from the lexer, always populated (at minimum an EOF token) |
| AC-RES-005 | `ParseResultProtocol` requires `diagnostics: DiagnosticCollection` — all issues from all phases |
| AC-RES-006 | `ParseResultProtocol` provides a default `hasErrors: Bool` computed property delegating to `diagnostics.hasErrors` |
| AC-RES-007 | `ParseResultProtocol` requires conformance to `Sendable` |
| AC-RES-008 | Each parser defines its own concrete result type (e.g., `JsonParseResult`, `XmlParseResult`) conforming to `ParseResultProtocol` — this allows format-specific convenience accessors |
| AC-RES-009 | When `hasErrors == true` and the parser recovered, `value` is non-nil (best-effort partial result) and `ast` is non-nil (may contain error/placeholder nodes) |
| AC-RES-010 | When `hasErrors == true` and the error is catastrophic (unrecoverable), `value` is `nil` and `ast` is `nil` |
| AC-RES-011 | `tokens` is always non-empty regardless of error state — at minimum contains an EOF token |

---

## 7. Parser Protocol

| ID | Expected Behavior |
|----|-------------------|
| AC-PAR-001 | `ParserProtocol` is a protocol parameterized by an associated `Result: ParseResultProtocol` type |
| AC-PAR-002 | `ParserProtocol` requires `func parse(_ source: String) -> Result` — synchronous full parse |
| AC-PAR-003 | `ParserProtocol` requires `func tokenize(_ source: String) -> [Result.Token]` — lexer-only entry point |
| AC-PAR-004 | `ParserProtocol` requires conformance to `Sendable` |
| AC-PAR-005 | `ParserProtocol` requires `init()` — all parsers are instantiable with no arguments for default behavior |
| AC-PAR-006 | Each call to `parse(_:)` or `tokenize(_:)` is stateless and independent; identical input produces identical results |
| AC-PAR-007 | `parse(_:)` never throws — all issues are communicated via `Result.diagnostics` |

---

## 8. File Reading

| ID | Expected Behavior |
|----|-------------------|
| AC-FIL-001 | `SourceFileReader` is a struct that reads file content from disk |
| AC-FIL-002 | `read(at url: URL, encoding: String.Encoding? = nil) throws -> String` reads a file URL and returns its content. Without an `encoding`, a file without a BOM is read as UTF-8 |
| AC-FIL-003 | Attempting to read a non-existent file throws `SourceFileError.fileNotFound(URL)` |
| AC-FIL-004 | Attempting to read a file whose bytes do not fit to the encoding throws `SourceFileError.invalidEncoding(URL)` |
| AC-FIL-005 | A UTF-8 BOM (`EF BB BF`) at the start of the file is silently stripped before returning the string |
| AC-FIL-006 | `SourceFileError` is an enum with cases `.fileNotFound(URL)`, `.invalidEncoding(URL)`, `.permissionDenied(URL)`, and `.readFailed(URL)` |
| AC-FIL-007 | `SourceFileError` conforms to `Error`, `Sendable`, `Equatable`, and `Codable` |
| AC-FIL-008 | A zero-byte file returns an empty string `""` |
| AC-FIL-009 | A file containing only a UTF-8 BOM returns an empty string `""` |
| AC-FIL-010 | `SourceFileReader` conforms to `Sendable` |
| AC-FIL-011 | Attempting to read a file without read permission, or a file in a folder that may not be opened, throws `SourceFileError.permissionDenied(URL)` |
| AC-FIL-012 | Without an `encoding`, a BOM of UTF-16 (`FF FE`, `FE FF`) or UTF-32 (`FF FE 00 00`, `00 00 FE FF`) names the encoding of the file. The BOM is no part of the returned string |
| AC-FIL-013 | With an `encoding`, the file is read in this encoding, whatever its first bytes are. Only a BOM of this same encoding is left out. A parser whose format allows only UTF-8, such as `JsonParser`, passes `.utf8` |
| AC-FIL-014 | Attempting to read what is there but cannot be read, such as a folder, throws `SourceFileError.readFailed(URL)`. Every `parseFile(at:)` and `parseFileStream(at:)` passes on this error and all the others |
| AC-FIL-015 | A URL that is no file URL (`https://…`, or one without a scheme) names no file: it throws `SourceFileError.fileNotFound(URL)`, also if there is a file with its path. Nothing is read, neither from disk nor from the network |
| AC-FIL-016 | The returned string is stored as UTF-8 (`isContiguousUTF8`), whatever the encoding of the file is. Foundation gives some texts stored as UTF-16, where the way to a byte goes through all characters before it |

---

## 9. Streaming Support

| ID | Expected Behavior |
|----|-------------------|
| AC-STR-001 | `StreamableParserProtocol` is a standalone protocol with an associated `StreamElement` type; it does not refine `ParserProtocol`, so parsers without tokens or an AST can adopt it |
| AC-STR-002 | `StreamableParserProtocol` requires `func parseStream(_ source: String) -> AsyncStream<StreamElement>` |
| AC-STR-003 | `StreamableParserProtocol` does not require a `parse(_:)`. A parser that has both functions gives the same elements in the same order with each of them |
| AC-STR-004 | `parseStream(_:)` yields each element individually as it is fully parsed, then finishes the stream |
| AC-STR-005 | Stream implementations make each element only when it is asked for, or call `Task.yield()` at least once per 1,000 yielded elements to cooperate with structured concurrency |
| AC-STR-006 | Stream cancellation is respected — if the consuming task is cancelled, the stream terminates without completing all work |
| AC-STR-007 | `StreamableParserProtocol` requires of `StreamElement` only that it is `Sendable`. An element of a format that has errors carries the diagnostics that belong to it, such as `CsvRow`. A `MarkdownBlock` carries none, because the Markdown parser reports none |
| AC-STR-008 | If the elements carry diagnostics, those encountered before the first element is yielded (e.g., about the header of a CSV text) are attached to the first yielded element |

---

## 10. Source Text Utilities

| ID | Expected Behavior |
|----|-------------------|
| AC-UTL-001 | `SourceLineIndex` is a struct that pre-computes line start offsets from a source string for efficient offset-to-line/column lookup |
| AC-UTL-002 | `SourceLineIndex.init(_ source: String)` scans the input once and records the byte offset of every line start |
| AC-UTL-003 | `position(at offset: Int) -> SourcePosition` returns the `SourcePosition` (line, column, offset) for a given UTF-8 byte offset in O(log n) time via binary search |
| AC-UTL-004 | Line endings `\n`, `\r\n`, and `\r` are all recognized as line terminators |
| AC-UTL-005 | A CRLF (`\r\n`) pair increments the line counter by one (not two) |
| AC-UTL-006 | `lineCount: Int` returns the total number of lines in the source |
| AC-UTL-007 | `lineRange(for line: Int) -> Range<Int>` returns the byte offset range for a given 0-based line number |
| AC-UTL-008 | `SourceLineIndex` conforms to `Sendable`, `Equatable`, and `Codable` |
| AC-UTL-009 | Decoding a `SourceLineIndex` throws a `DecodingError` unless there is a line, the first one starts at 0, none starts before the one in front of it or behind the end of the text, and each has a terminator that is not longer than the line. So no decoded content can stop the process in `position(at:)` or `lineRange(for:)` |

---

## 11. Conformance Requirements

| ID | Expected Behavior |
|----|-------------------|
| AC-CNF-001 | All public types conform to `Sendable` — parsers are safe for concurrent use across isolation boundaries |
| AC-CNF-002 | All public value types conform to `Equatable` and `Codable` — enables assertion-based testing and serialization |
| AC-CNF-003 | `SourcePosition`, `SourceRange`, and `Severity` conform to `Hashable` — usable as dictionary keys or set members |
| AC-CNF-004 | No public type uses `class` or reference semantics — all are struct or enum |
| AC-CNF-005 | No global mutable state — multiple parser instances operate concurrently without contention |
| AC-CNF-006 | The package has zero external dependencies — only Swift standard library and Foundation |

---

## 12. Edge Cases

| ID | Expected Behavior |
|----|-------------------|
| AC-EDG-001 | `SourcePosition(offset: 0, line: 0, column: 0)` is the canonical position for the start of any input |
| AC-EDG-002 | `SourceRange` with `start == end` (empty range) is valid and represents a zero-width position (e.g., insertion point) |
| AC-EDG-003 | `SourceLineIndex` on an empty string reports `lineCount == 1` (a single empty line) |
| AC-EDG-004 | `SourceLineIndex` on a string ending with `\n` counts the trailing newline as ending the last line, not starting a new one — `"a\n"` has `lineCount == 1` |
| AC-EDG-005 | `SourceLineIndex.position(at:)` with an offset beyond the source length returns a position at the end of the last line |
| AC-EDG-006 | `SourceRange.substring(from:)` with a range covering multi-byte UTF-8 characters (emoji, CJK) returns the correct substring |
| AC-EDG-007 | `DiagnosticCollection` with zero diagnostics has `hasErrors == false` and `hasWarnings == false` |
| AC-EDG-008 | `SourceRange.union` of two non-overlapping ranges returns a range that covers the gap between them |
| AC-EDG-009 | `SourceRange.substring(from:)` never stops the process. Offsets before the text count as its start, offsets behind it as its end, and a range that ends before it starts gives an empty string |
| AC-EDG-010 | Any two results of a parser can be compared with `==` on a thread with 512 KB of stack, as a `Task` has it, also if they are equal down to the deepest level. Where `==` needs more stack than there is, it goes on on a new thread, and the caller waits for that one. The reason: `==` can need many times as much stack for a level as the parser did, so the depth limit of the parser does not help. Any number of tasks can do this at the same time, because the new thread is not one of those that run tasks |

---

## 13. Performance

| ID | Expected Behavior |
|----|-------------------|
| AC-PERF-001 | `SourceLineIndex` construction is O(n) in the size of the input — single pass, no backtracking |
| AC-PERF-002 | `SourceLineIndex.position(at:)` is O(log n) — binary search over pre-computed line starts |
| AC-PERF-003 | `SourceRange.substring(from:)` is O(k) where k is the length of the extracted substring. For a text stored as UTF-16, as `NSString` can give it to Swift, the first call goes once through the whole text. The next ones for the same string are O(k) too |
| AC-PERF-004 | `DiagnosticCollection.append` is amortized O(1) |
| AC-PERF-005 | `SourceLineIndex` for a 1 MB source string constructs in under 10ms on Apple M-series (release build) |
| AC-PERF-006 | All types use value semantics with copy-on-write behavior where appropriate (no unnecessary allocations on read-only access) |
| AC-PERF-007 | A text that is stored as UTF-16, as `NSString` can give it to Swift, has the same result as the same text stored as UTF-8, and its time grows with the size in the same way, not with the square of it. This holds for each parser, with all functions that take a text, and for `SourceLineIndex`. The reason: in UTF-16, the way to a byte goes through all characters before it. So a parser must not look for each token, or for each byte of a long one, from the beginning |

---

## 14. Data Model Reference

```swift
// MARK: - Source Tracking

public struct SourcePosition: Sendable, Equatable, Hashable, Comparable, Codable, CustomStringConvertible {
    public let offset: Int    // UTF-8 byte offset, 0-based
    public let line: Int      // 0-based line number
    public let column: Int    // 0-based column number

    public static let zero = SourcePosition(offset: 0, line: 0, column: 0)

    public var description: String { "\(line + 1):\(column + 1)" }  // 1-based for human readability

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.offset < rhs.offset
    }
}

public struct SourceRange: Sendable, Equatable, Hashable, Codable {
    public let start: SourcePosition
    public let end: SourcePosition

    public var length: Int { end.offset - start.offset }
    public var isEmpty: Bool { start.offset == end.offset }

    public static let empty = SourceRange(
        start: .zero,
        end: .zero
    )

    public func contains(_ position: SourcePosition) -> Bool
    public func overlaps(_ other: SourceRange) -> Bool
    public func union(_ other: SourceRange) -> SourceRange
    public func intersection(_ other: SourceRange) -> SourceRange?
    public func substring(from source: String) -> String
}

// MARK: - Diagnostics

public enum Severity: Sendable, Equatable, Hashable, Comparable, Codable {
    case info
    case warning
    case error
}

public struct Diagnostic: Sendable, Equatable, Codable, CustomStringConvertible {
    public let severity: Severity
    public let message: String
    public let range: SourceRange
    public let code: String?              // machine-readable diagnostic code (e.g., "unterminatedString")
    // NOTE: Each parser defines a typed DiagnosticCode enum (e.g., JsonDiagnosticCode, SqlDiagnosticCode)
    // with String raw values. The parser passes `code.rawValue` as this String? field.
    // This design allows ParserCore to remain parser-agnostic while each parser enforces
    // that every diagnostic carries a non-nil code from its own enum.

    public static func error(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic
    public static func warning(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic
    public static func info(_ message: String, at range: SourceRange, code: String? = nil) -> Diagnostic
}

public struct DiagnosticCollection: Sendable, Equatable, Sequence, Codable {
    public init()
    public init(_ diagnostics: [Diagnostic])

    public mutating func append(_ diagnostic: Diagnostic)

    public var count: Int { get }
    public var isEmpty: Bool { get }
    public var hasErrors: Bool { get }
    public var hasWarnings: Bool { get }
    public var errors: [Diagnostic] { get }
    public var warnings: [Diagnostic] { get }
    public var all: [Diagnostic] { get }
}

// MARK: - Token Protocol

public protocol TokenProtocol: Sendable, Equatable {
    var range: SourceRange { get }
    var literal: String { get }
    var isEOF: Bool { get }
}

// MARK: - AST Node Protocol

public protocol ASTNodeProtocol: Sendable, Equatable {
    var range: SourceRange { get }
}

// MARK: - Parse Result Protocol

public protocol ParseResultProtocol: Sendable {
    associatedtype Value: Sendable
    associatedtype Token: TokenProtocol
    associatedtype ASTNode: ASTNodeProtocol

    var value: Value? { get }
    var ast: ASTNode? { get }
    var tokens: [Token] { get }
    var diagnostics: DiagnosticCollection { get }
}

extension ParseResultProtocol {
    public var hasErrors: Bool { diagnostics.hasErrors }
}

// MARK: - Parser Protocol

public protocol ParserProtocol: Sendable {
    associatedtype Result: ParseResultProtocol

    init()
    func parse(_ source: String) -> Result
    func tokenize(_ source: String) -> [Result.Token]
}

// MARK: - Streaming Parser Protocol

public protocol StreamableParserProtocol: Sendable {
    associatedtype StreamElement: Sendable

    func parseStream(_ source: String) -> AsyncStream<StreamElement>
}

// MARK: - File Reading

public enum SourceFileError: Error, Sendable, Equatable, Codable {
    case fileNotFound(URL)
    case invalidEncoding(URL)
    case permissionDenied(URL)
    case readFailed(URL)
}

public struct SourceFileReader: Sendable {
    public init()
    public func read(at url: URL, encoding: String.Encoding? = nil) throws -> String
}

// MARK: - Source Utilities

public struct SourceLineIndex: Sendable, Equatable, Codable {
    public init(_ source: String)

    public var lineCount: Int { get }

    public func position(at offset: Int) -> SourcePosition
    public func lineRange(for line: Int) -> Range<Int>
}
```

---

## 15. Migration Notes for Existing Parsers

The migration is done. No parser defines its own `SourceRange`, `SourcePosition`, `Diagnostic` or `Severity` any more. This is what they use from ParserCore:

| Parser | Types from ParserCore |
|--------|-----------------------|
| JsonParser, XmlParser, YamlParser, SqlParser, DbmlParser, RtfParser | `ParserProtocol`, `TokenProtocol`, `ASTNodeProtocol`, `ParseResultProtocol`, source locations, diagnostics, `SourceFileReader` |
| CsvParser | `StreamableParserProtocol`, source locations, diagnostics, `SourceFileReader` |
| MarkdownParser | `StreamableParserProtocol`, `SourceFileReader`. It has no tokens, no source locations and no diagnostics |
| MermaidCore, MermaidParser | `TokenProtocol`, source locations, diagnostics, `SourceFileReader`. `MermaidParseResult` does not conform to `ParseResultProtocol`, because it has one `diagram` instead of a value and an AST |

### What ParserCore Does NOT Replace

- **Token kinds** — Each parser keeps its own `TokenKind` enum (`.leftBrace` for JSON, `.leftAngleBracket` for XML, etc.)
- **AST node types** — Each parser keeps its own AST node types and structure
- **Value types** — `JsonValue`, `XmlValue`, `YamlValue`, etc. remain parser-specific
- **Configuration** — `CsvConfiguration`, `SqlDialect`, etc. remain parser-specific
- **Parse logic** — All lexing/parsing algorithms remain in their respective packages

---

## 16. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| GAP-001 | **No incremental/edit-aware source tracking** — `SourceRange` references static input; no support for mapping ranges after edits | IDE consumers needing incremental updates must manage range translation externally |
| GAP-002 | **No source-map output** — No API to produce V3 source maps from `SourceRange` data | Downstream source-map generation must be built by consumers |
| GAP-003 | **No diagnostic formatting** — No built-in pretty-printer for diagnostics with source-line context and carets | Consumers must build their own diagnostic renderer using `SourceLineIndex` |
| GAP-004 | **No guessing of encodings** — Without a BOM and without an `encoding`, `SourceFileReader` takes every file for UTF-8. A UTF-16 file without a BOM throws `invalidEncoding`, or gives a text with null characters | Consumers who know the encoding pass it to `read(at:encoding:)`, or to `CsvConfiguration` |
| GAP-005 | **No visitor/walker protocol** — AST traversal patterns are left to each parser since AST structures are format-specific | Each parser defines its own visitor pattern independently |
