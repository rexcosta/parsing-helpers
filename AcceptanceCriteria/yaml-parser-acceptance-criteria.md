# Acceptance Criteria — YamlParser (Swift)

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Subset:** YAML 1.2 (core schema), block and flow styles, multi-document, anchors/aliases

---

## 1. Lexer — Structural Tokens

| ID | Criteria |
|----|----------|
| L-01 | Document start `---` at column 0 followed by whitespace or newline produces a `.documentStart` token |
| L-02 | Document end `...` at column 0 followed by whitespace or newline produces a `.documentEnd` token |
| L-03 | `---` not at column 0 (e.g., inside a value) is treated as a plain scalar, not a document marker |
| L-04 | Mapping value indicator `:` followed by whitespace or end-of-input produces a `.mappingValue` token. Inside a flow collection it does so also before `,`, `[`, `]`, `{`, `}`, and behind a quoted scalar or a closing bracket (`{"a":1}`) |
| L-05 | `:` not followed by whitespace (e.g., `http://`, `:symbol`) is part of a plain scalar, not a mapping indicator |
| L-06 | Sequence entry indicator `-` followed by whitespace produces a `.sequenceEntry` token (block context only) |
| L-07 | `-` inside a flow collection is part of a plain scalar, not a sequence entry |
| L-08 | Flow indicators `{`, `}`, `[`, `]` each produce their corresponding token kind |
| L-09 | `,` inside a flow collection produces a `.comma` token |
| L-10 | `,` outside a flow collection is part of a plain scalar |
| L-11 | An EOF token is always appended as the last token |
| L-12 | Whitespace (spaces, tabs) between tokens produces `.whitespace` tokens |
| L-13 | Newlines (`\n`, `\r\n`, `\r`) produce `.newline` tokens |
| L-14 | A line that begins with `%` produces a `.directive` token if it stands before a document: at the beginning of the text or behind a `...`, with a `---` below it and nothing but comments, empty lines and other directives between. `%YAML` and `%TAG` need no `---` for that. The token ends before the blanks and the comment behind it, and its `stringValue` has no `%`. Everywhere else, `%` at the beginning of a line is part of a plain scalar |

## 2. Lexer — Scalars

| ID | Criteria |
|----|----------|
| L-19 | Texts, comments and names of anchors keep all characters of the source, also those outside of ASCII. The `literal` values of all tokens in a row are the source. Columns count bytes of UTF-8 |
| L-20 | A plain scalar `hello world` produces a `.plainScalar` token with `stringValue` equal to the trimmed text |
| L-21 | A plain scalar stops at `:` followed by whitespace (mapping value context) |
| L-22 | A plain scalar stops at `#` preceded by whitespace (comment context) |
| L-23 | A plain scalar in flow context stops at `,`, `[`, `]`, `{`, `}` |
| L-24 | A single-quoted string `'hello'` produces a `.singleQuotedScalar` token with `stringValue` equal to the unquoted content |
| L-25 | Escaped single quote `''` inside a single-quoted string decodes to a literal `'` in `stringValue` |
| L-26 | A double-quoted string `"hello"` produces a `.doubleQuotedScalar` token with `stringValue` equal to the unquoted content |
| L-27 | All escape sequences of YAML 1.2 in double-quoted strings decode to their characters in `stringValue`: `\0`, `\a`, `\b`, `\t`, `\n`, `\v`, `\f`, `\r`, `\e`, `\ `, `\"`, `\/`, `\\`, `\N`, `\_`, `\L`, `\P`, and the codes `\x41`, `\u00e9`, `\U0001F600`. As in JSON, two `\u` codes in a row can stand for one character (`\ud83d\ude00`). A backslash at the end of a line joins it with the next line, without a space |
| L-28 | An unrecognized escape sequence (e.g., `\q`, or `\x` without two hexadecimal digits) preserves the backslash and character literally in `stringValue`, and produces an error diagnostic with code `invalidEscapeSequence` |
| L-29 | Plain and quoted scalars can go on in the next lines. One line break, with the blanks around it, becomes a space; *n* line breaks become *n* − 1 `\n`. A plain scalar goes on as long as the lines are indented farther than the mapping or list around it (inside a flow collection: in any case). It ends before a comment, before a document marker, and before a line with a key of its own |

## 3. Lexer — Block Scalars

| ID | Criteria |
|----|----------|
| L-30 | Literal block scalar `|` followed by newline and indented content produces a `.literalBlockScalar` token |
| L-31 | The `stringValue` of a literal block scalar preserves newlines as-is |
| L-32 | Folded block scalar `>` followed by newline and indented content produces a `.foldedBlockScalar` token. Its lines are joined as in L-29, but line breaks before and behind a line that begins with a space or a tab stay as they are |
| L-33 | The header of a block scalar can have a chomping indicator (`+` or `-`), an indentation indicator (`1` to `9`), both in any order, and a comment. They are included in the literal |
| L-34 | The first line with text sets the indentation of the content. It has to be farther to the right than the mapping or list around it; otherwise the content is empty. An indentation indicator sets it to that many spaces more than the mapping or list has. The content ends before a line with less indentation |
| L-35 | Empty lines within a literal block scalar are preserved, also those before the first line with text |
| L-36 | Without a chomping indicator the content ends with one `\n`, if it has a line with text and a line break behind it; with `-` it ends without one; with `+` all line breaks at the end stay |

## 4. Lexer — Anchors, Aliases, Comments

| ID | Criteria |
|----|----------|
| L-40 | Anchor `&name` produces an `.anchor` token with `stringValue` equal to `name` (without the `&` prefix) |
| L-41 | Alias `*name` produces an `.alias` token with `stringValue` equal to `name` (without the `*` prefix) |
| L-42 | Anchor/alias names stop at whitespace, `,`, `[`, `]`, `{`, `}`, `:`, `#`. Without a name, `&` and `*` are part of a plain scalar |
| L-43 | Comment `# text` produces a `.comment` token containing the full comment text including `#` |
| L-44 | Comments extend to end of line but do not consume the newline |

## 5. Lexer — Error Handling

| ID | Criteria |
|----|----------|
| LR-01 | An unterminated single-quoted string ends at the next document marker or at the end of the input. It produces the partial token and an error diagnostic with code `unterminatedString` |
| LR-02 | An unterminated double-quoted string ends at the next document marker or at the end of the input. It produces the partial token and an error diagnostic with code `unterminatedString` |
| LR-03 | An empty line before the first line with text of a block scalar that has more spaces than that line produces an error diagnostic with code `invalidIndentation`; the content is kept |

## 6. Parser — Scalar Values

| ID | Criteria |
|----|----------|
| P-01 | A plain scalar `hello` parses to `.scalar("hello", .plain)` in a single document |
| P-02 | A single-quoted scalar `'hello'` parses to `.scalar("hello", .singleQuoted)` |
| P-03 | A double-quoted scalar `"hello\nworld"` parses to `.scalar("hello\nworld", .doubleQuoted)` with decoded escape |
| P-04 | Null values `~`, `null`, `Null`, `NULL`, and empty value after `:` all parse to `.null` |
| P-05 | Plain scalars `true`, `false`, `yes`, `no` (and case variants) parse as `.scalar` with `.plain` style (type interpretation is deferred to consumers) |
| P-06 | Numeric plain scalars `42`, `3.14`, `-1` parse as `.scalar` with `.plain` style |
| P-07 | Literal block scalar `|` parses to `.scalar(content, .literal)` with preserved newlines |
| P-08 | Folded block scalar `>` parses to `.scalar(content, .folded)` |

## 7. Parser — Block Collections

| ID | Criteria |
|----|----------|
| P-10 | A simple block mapping `key: value` parses to `.mapping([("key", .scalar("value", .plain))])` |
| P-11 | A block mapping with multiple keys at the same indentation parses all key-value pairs in order |
| P-12 | Nested block mappings (value on next line at greater indentation) are parsed into nested `.mapping` values |
| P-13 | A block sequence `- a\n- b\n- c` parses to `.sequence([.scalar("a", .plain), .scalar("b", .plain), .scalar("c", .plain)])` |
| P-14 | A block mapping containing a block sequence as a value parses the sequence as the value |
| P-15 | A block sequence containing block mappings parses each mapping as a sequence item |
| P-16 | Indentation determines nesting — items at the same column are siblings, items at greater indentation are children |
| P-17 | A value stands behind the `:` or the `-` that it belongs to, or below it and farther to the right than the key or the `-`. Only a block sequence may begin right below its key, in the same column. Without a value it is `.null` |

## 8. Parser — Flow Collections

| ID | Criteria |
|----|----------|
| P-20 | A flow mapping `{a: 1, b: 2}` parses to `.mapping([("a", .scalar("1", .plain)), ("b", .scalar("2", .plain))])` |
| P-21 | A flow sequence `[1, 2, 3]` parses to `.sequence` with three scalar items |
| P-22 | Nested flow collections `{a: [1, 2], b: {c: 3}}` parse to the correct nested structure |
| P-23 | Empty flow mapping `{}` parses to `.mapping([])` |
| P-24 | Empty flow sequence `[]` parses to `.sequence([])` |
| P-25 | Trailing comma in flow collection `[1, 2,]` does not produce an error |
| P-26 | A key without a value (`{a, b: }`) has the value `.null`. An entry `a: 1` of a flow sequence is a mapping with this pair, if the key and its `:` stand in one line |

## 9. Parser — Multi-Document

| ID | Criteria |
|----|----------|
| P-30 | A single document without explicit `---` marker produces one `YamlDocument` in the result |
| P-31 | Multiple documents separated by `---` produce multiple `YamlDocument` entries |
| P-32 | Document end marker `...` terminates the current document |
| P-33 | Anchors are scoped per document — an anchor defined in document 1 is not available in document 2 |
| P-34 | Each `---` begins a document. If nothing follows, its value is `.null`. `...` alone is no document, nor is a comment: a text with nothing else gives an empty list |
| P-35 | The `range` of a document goes from its first to its last token, without the blanks and comments around it |
| P-36 | Directives such as `%YAML 1.2` are no document and no part of one. They do not change how the document behind them is read |

## 10. Parser — Anchors and Aliases

| ID | Criteria |
|----|----------|
| P-40 | An anchored value `&name value` stores the value under the anchor name and returns the value normally |
| P-41 | An alias `*name` resolves to the value stored by the corresponding anchor |
| P-42 | An undefined alias produces an error diagnostic with code `undefinedAlias` and resolves to `.null` |
| P-43 | Anchors can be attached to any value type (scalars, mappings, sequences) |
| P-44 | An anchor before a key, in its line, belongs to the key: in `&x a: 1` it is that of `a`. In a line above, it belongs to the whole mapping. An alias of a scalar can be a key. Any other alias as a key produces an error diagnostic, and the key is its text (`*x`) |

## 11. Parser — Error Handling

| ID | Criteria |
|----|----------|
| PR-01 | Empty or whitespace-only input returns an empty document list with an info diagnostic with code `emptyInput` |
| PR-02 | Nesting depth exceeding 64 levels produces an error diagnostic with code `depthLimitExceeded` and returns `.null` for the over-deep value |
| PR-03 | A mistake inside a flow collection produces an error diagnostic with code `unexpectedToken`: a missing comma or closing bracket, two commas in a row, a token that cannot begin an entry. The entries around it are kept. Only the first mistake of each collection is reported, as further ones can follow from it |
| PR-04 | An alias whose value would make the document more than 512 levels deep produces an error diagnostic with code `depthLimitExceeded` and resolves to `.null` |
| PR-05 | What stands behind a value in its line and does not belong to it produces an error diagnostic with code `unexpectedToken`, and is left out up to the end of the line. A block collection that begins in the line of its key (`a: b: c`, `a: - b`) or of a `---` produces this error too, but is read |
| PR-06 | A line that belongs to no entry of the block collection around it is left out: one that is indented farther than the entries produces an error diagnostic with code `invalidIndentation`, one of another kind (`- x` between keys, or a key between `-` entries) `unexpectedToken`. Several of them in a row produce one error, and the entries behind them are read |
| PR-07 | A key without a `:` in its line produces an error diagnostic with code `expectedMappingValue`. Its value is what stands below it and farther to the right or behind a `:`, or `.null` |
| PR-08 | A value below a document without a `---` between them is a document of its own, and produces an error diagnostic with code `unexpectedToken`. Several of them in a row produce one error. Text behind `...` produces this error too, and is left out |
| PR-09 | A plain scalar cannot begin with `@`, `` ` ``, `,`, `%` (except at the beginning of a line inside of a document), with `&` or `*` without a name, with `|` or `>` that begins no block scalar, and inside a flow collection not with a `-` and a blank (`[- a]`). It is read as it stands, and produces an error diagnostic with code `unexpectedCharacter` |
| PR-10 | Directives follow chapter 6.8 of YAML 1.2.2. An unknown one and a version above 1.2 (`%YAML 1.3`) produce a warning with code `unsupportedDirective`, a version above 1 (`%YAML 2.0`) an error with this code. A second `%YAML` for the same document, a second `%TAG` with the same handle, `%YAML` without a version, `%TAG` without a handle and a prefix, and `%` without a name produce an error with code `invalidDirective`. If the `---` behind the directives is missing, what stands there instead produces an error with code `unexpectedToken`. The document is read in any case |

## 12. API and Protocol Conformance

| ID | Criteria |
|----|----------|
| API-01 | `YamlParser` conforms to `ParserProtocol` with `Result = YamlParseResult` |
| API-02 | `parse(_:)` returns `YamlParseResult` with `value: [YamlDocument]?`, `ast: YamlASTNode?`, `tokens: [YamlToken]`, `diagnostics: DiagnosticCollection` |
| API-03 | `tokenize(_:)` returns `[YamlToken]` without parsing |
| API-04 | `YamlToken` conforms to `TokenProtocol` with `kind`, `literal`, `range`, `isEOF` |
| API-05 | `YamlParseResult` conforms to `ParseResultProtocol` |
| API-06 | `YamlASTNode` conforms to `ASTNodeProtocol` with `kind`, `range`, `children` |
| API-07 | All public types (`YamlToken`, `YamlTokenKind`, `YamlValue`, `YamlDocument`, `YamlASTNode`, `YamlParseResult`, `YamlDiagnosticCode`) conform to `Sendable`, `Equatable`, `Codable` |
| API-08 | `parseFile(at:)` reads through `SourceFileReader` (BOM detection for UTF-8, UTF-16 and UTF-32) and throws `SourceFileError` for a missing file, an unreadable file or invalid encoding |

## 13. Scope Exclusions (v1)

The following YAML 1.2 features are not supported in v1:

- Tags (`!type`, `!!str`, custom tags). So `%TAG` has no effect
- Merge keys (`<<`)
- Complex mapping keys (keys that are mappings or sequences)
- Ordered mappings (`!!omap`)
- Sets (`!!set`)

These features, if encountered, are treated as plain scalars or ignored.
