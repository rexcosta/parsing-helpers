# Acceptance Criteria — DbmlParser (Swift)

**Platform:** macOS 26+ / iOS 26+, Swift 6.2+, Swift Package Manager
**Date:** 2026-04-02
**Spec baseline:** [DBML Language Definition](https://dbml.dbdiagram.io/docs/)

---

## 1. Context

We are building a DBML (Database Markup Language) parser in Swift that produces both lexer tokens and an Abstract Syntax Tree (AST). DBML is a domain-specific language for defining relational database schemas, created by the team behind dbdiagram.io and dbdocs.io. The primary consumers are IDE/editor tooling (syntax highlighting, autocomplete, linting), schema visualization, and code generation pipelines (SQL DDL output, documentation).

The parser must be resilient — recovering from errors to produce partial results. It conforms to the ParserCore protocols (`TokenProtocol`, `ASTNodeProtocol`, `ParseResultProtocol`, `ParserProtocol`) and follows the project-wide conventions: value types only, `Sendable` everywhere, UTF-8 byte offset tracking, and diagnostic collection.

### Design Principles

- **Syntax-only parsing** — The parser validates DBML syntax and produces an AST. It does NOT perform semantic validation (e.g., verifying that a `Ref` target table exists) or SQL generation.
- **Protocol-oriented** — Conforms to ParserCore contracts. Consumers program against protocols.
- **Value types** — All public types are structs or enums. No classes, no reference semantics, no inheritance.
- **Sendable everywhere** — Every public type conforms to `Sendable`. Parser instances are safe for concurrent use across isolation boundaries.
- **Error resilience** — Invalid input produces partial ASTs with diagnostics, never crashes or throws.

### Architecture

```
Source String → DbmlLexer (tokens) → DbmlParser (AST) → DbmlSchema (semantic model)
                    ↓                      ↓                      ↓
              [DbmlToken]           DbmlASTNode            DbmlSchema
                    ↓                      ↓                      ↓
              DiagnosticCollection  DiagnosticCollection   (combined)
```

---

## 2. Lexer / Tokenization

### AC-TOK: Token Types

| ID | Expected Behavior |
|----|-------------------|
| AC-TOK-001 | The lexer MUST produce keyword tokens, in any case (`Table`, `table`, `TABLE`), for: `Project`, `Table`, `Enum`, `Ref`, `TableGroup`, `TablePartial`, `Note`, `indexes`, `checks`, `Records`, `as`, `not`, `unique`, `pk`, `primary`, `key`, `increment`, `default`, `ref`, `note`, `type`, `name`, `cascade`, `restrict`, `set`, `no`, `action`, `delete`, `update`, `headercolor`, `color`, `btree`, `hash` (`null`, `true`, and `false` are recognized as literal tokens per AC-TOK-012/AC-TOK-013, not as `.keyword` tokens). `ref` and `note` in small letters have a kind of their own |
| AC-TOK-002 | Structural punctuation tokens MUST be recognized: `{`, `}`, `[`, `]`, `(`, `)`, `:`, `,`, `.`, `;`, `~`, `+` |
| AC-TOK-003 | Relationship operator tokens MUST be recognized: `<` (one-to-many), `>` (many-to-one), `-` (one-to-one), `<>` (many-to-many), and `?` for an optional side of an operator |
| AC-TOK-004 | Single-quoted strings `'hello world'` MUST produce a `.stringLiteral` token; `stringValue` equals the unquoted content, with its escapes replaced (AC-TOK-038) |
| AC-TOK-005 | Double-quoted identifiers `"my column"` MUST produce a `.quotedIdentifier` token; `stringValue` equals the unquoted content, with its escapes replaced (AC-TOK-038) |
| AC-TOK-006 | Backtick expressions `` `NOW()` `` MUST produce an `.expressionLiteral` token; `stringValue` equals the unquoted content. It can have several lines, and a backslash in it stays as it is |
| AC-TOK-007 | Multi-line strings delimited by triple single quotes (`'''...'''`) MUST produce a `.multiLineString` token with content between delimiters; leading indentation common to all lines is stripped per DBML rules, and so are the lines without a text at both ends, also the one in front of the closing quotes |
| AC-TOK-008 | Unquoted identifiers (alphanumeric + underscore) MUST produce `.identifier` tokens. They can start with a digit, if they are no number: `2fa_secret`, `1st` |
| AC-TOK-009 | Single-line comments `// ...` MUST consume all characters to end of line and produce a `.comment` token |
| AC-TOK-010 | Integer literals (`42`, `0`, `99999`) MUST produce `.integerLiteral` tokens |
| AC-TOK-011 | Decimal literals (`3.14`, `.5`, `5.`, `1e10`, `1.5E-3`) MUST produce `.decimalLiteral` tokens. A dot behind or in front of a name is a `.dot` token: `users.5`, `5.id` |
| AC-TOK-012 | Boolean literals `true` and `false`, in any case, MUST produce `.boolLiteral` tokens; their `stringValue` is in small letters |
| AC-TOK-013 | The null literal `null`, in any case, MUST produce a `.nullLiteral` token |
| AC-TOK-014 | Hex color literals (`#FF0000`, `#3498db`) MUST produce `.hexColorLiteral` tokens |
| AC-TOK-015 | The dot `.` MUST produce a `.dot` token for schema-qualified names (`schema.table.column`) |
| AC-TOK-016 | Newline characters (`\n`, `\r\n`, `\r`) MUST produce `.newline` tokens; each newline increments the line counter by exactly one |
| AC-TOK-017 | Whitespace (spaces, tabs) between tokens MUST be consumed; the lexer MAY emit whitespace tokens or attach whitespace as trivia to adjacent tokens, as long as full source reconstruction is possible |
| AC-TOK-018 | An `.eof` token MUST be appended at the end of every token stream |

### AC-TOK: Source Position Tracking

| ID | Expected Behavior |
|----|-------------------|
| AC-TOK-019 | Every token MUST carry a `SourceRange` with correct 0-based line, 0-based column, and UTF-8 byte offset |
| AC-TOK-020 | Given a token's `SourceRange`, extracting the substring from the original input MUST produce the token's text verbatim |
| AC-TOK-021 | Byte offsets MUST be tracked correctly across multi-line input; each line's first token starts at column 0 |
| AC-TOK-022 | The tilde `~` MUST be recognized as a `.tilde` token for TablePartial injection syntax |

### AC-TOK: Lexer Edge Cases

| ID | Expected Behavior |
|----|-------------------|
| AC-TOK-023 | Empty input produces only an `.eof` token with no diagnostics |
| AC-TOK-024 | Whitespace-only input produces whitespace/newline tokens and an `.eof` token with no diagnostics |
| AC-TOK-025 | CRLF (`\r\n`) line endings correctly increment the line counter by one (not two) |
| AC-TOK-026 | Bare CR (`\r`) line endings are treated as line breaks |
| AC-TOK-027 | A UTF-8 BOM (`EF BB BF`) at the start of input is silently consumed and does not appear in token content; byte offsets are adjusted accordingly |
| AC-TOK-028 | Unicode content in identifiers and strings (CJK characters, emoji, accented characters) is tokenized with correct byte offsets |
| AC-TOK-029 | A very long string literal (10,000+ characters) is tokenized without error or truncation |
| AC-TOK-030 | Consecutive single-line comments on separate lines each produce their own `.comment` token |
| AC-TOK-038 | In `'...'`, `'''...'''` and `"..."`, a backslash starts an escape: `\n`, `\t`, `\r`, `\0`, `\b`, `\v`, `\f`, `\uXXXX`. A line break behind the backslash is left out, and any other character stands for itself: `\'`, `\"`, `\\`. A `\u` without four hexadecimal digits and a backslash in front of a space stay as they are |

### AC-TOK: Lexer Error Recovery

| ID | Expected Behavior |
|----|-------------------|
| AC-TOK-031 | An unterminated single-quoted string `'hello` produces a `.stringLiteral` token with partial content and an error diagnostic (`unterminatedString`) |
| AC-TOK-032 | An unterminated double-quoted identifier `"hello` produces a `.quotedIdentifier` token with partial content and an error diagnostic (`unterminatedQuotedIdentifier`) |
| AC-TOK-033 | An unterminated backtick expression `` `expr `` (no closing backtick in the whole text) produces an `.expressionLiteral` token with the content up to the end of its line and an error diagnostic (`unterminatedExpression`) |
| AC-TOK-034 | An unterminated multi-line string `'''hello` (no closing `'''`) produces a `.multiLineString` token with partial content and an error diagnostic (`unterminatedMultiLineString`) |
| AC-TOK-035 | An unexpected character (e.g., `@`, `$`, `\`) produces an `.unknown` token and an error diagnostic (`unexpectedCharacter`) |
| AC-TOK-036 | Input containing multiple distinct lexer errors collects all error diagnostics in a single pass; subsequent tokens after each error are still lexed |
| AC-TOK-037 | An invalid hex color `#ZZZZZZ` produces an `.unknown` token and an error diagnostic (`invalidHexColor`) |

---

## 3. Project Definitions

### AST Types

| AST Type | Fields |
|----------|--------|
| `ProjectDefinition` | `name: String?`, `settings: [ProjectSetting]`, `note: NoteContent?`, `range: SourceRange` |
| `ProjectSetting` | `key: String`, `value: DbmlValue`, `range: SourceRange` |

### AC-PRJ: Project Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-PRJ-001 | `Project project_name { }` parses to a `ProjectDefinition` with `name == "project_name"` and empty settings |
| AC-PRJ-002 | `Project project_name { database_type: 'PostgreSQL' }` parses with a `database_type` setting value of `"PostgreSQL"` |
| AC-PRJ-003 | `Project project_name { Note: 'description' }` parses with note content `"description"` |
| AC-PRJ-004 | `Project project_name { Note { 'multi-line note' } }` (block note form) parses the note correctly |
| AC-PRJ-005 | `Project project_name { database_type: 'PostgreSQL'\n Note: 'desc' }` parses multiple settings separated by newlines |
| AC-PRJ-006 | `Project { }` (unnamed project) parses with `name == nil` |
| AC-PRJ-007 | The AST `range` spans from the `Project` keyword through the closing `}` |
| AC-PRJ-008 | Multi-line string notes with `'''...'''` in project definitions are parsed with indentation stripping applied |
| AC-PRJ-009 | Multiple `Project` blocks in a single file produce a `duplicateDefinition` warning diagnostic; the last definition wins |
| AC-PRJ-010 | The keys of settings are in small letters in the AST: `Database_Type: "PostgreSQL"` parses with the key `database_type`. A text can have any kind of quotes, and a number can have a sign |

---

## 4. Table Definitions

### AST Types

| AST Type | Fields |
|----------|--------|
| `TableDefinition` | `schema: String?`, `name: String`, `alias: String?`, `settings: [TableSetting]`, `columns: [ColumnDefinition]`, `partialInjections: [PartialInjection]`, `indexes: [IndexDefinition]`, `checkConstraints: [CheckConstraint]`, `records: RecordBlock?`, `note: NoteContent?`, `range: SourceRange` |
| `TableSetting` | `key: String`, `value: DbmlValue`, `range: SourceRange` |

### AC-TBL: Table Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-TBL-001 | `Table users { id int }` parses to a `TableDefinition` with `name == "users"` and one column |
| AC-TBL-002 | `Table schema1.users { id int }` parses with `schema == "schema1"` and `name == "users"` |
| AC-TBL-003 | `Table users as U { id int }` parses with `alias == "U"` |
| AC-TBL-004 | `Table users [headercolor: #3498db] { id int }` parses with the `headercolor` table setting |
| AC-TBL-005 | `Table users [note: 'User accounts'] { id int }` parses with the table-level note setting |
| AC-TBL-006 | A table with multiple columns parses all columns in declaration order |
| AC-TBL-007 | A table containing an `indexes { }` block parses the indexes as children of the table |
| AC-TBL-008 | A table containing check constraints parses them within the table scope |
| AC-TBL-009 | A table containing a `Records { }` block parses sample data rows |
| AC-TBL-010 | The AST `range` spans from the `Table` keyword through the closing `}` |
| AC-TBL-011 | A table with all features (columns, indexes, checks, records, notes, settings, alias, schema) parses completely with all children present |
| AC-TBL-012 | Table name using double-quoted identifier `Table "my table" { }` parses with `name == "my table"` |
| AC-TBL-013 | Multiple tables in a single DBML file parse as separate `TableDefinition` entries in the AST |
| AC-TBL-014 | Table with standalone `Note` block (inside table body) parses the note as the table's note content |
| AC-TBL-015 | `indexes`, `checks`, `Records` and `Note` start a part of the table only in front of a `{` (`Records` also in front of a `(` or `[`, `Note` also in front of a `:`). In all other places they are names: `note varchar` is a column |
| AC-TBL-016 | The keys of table settings are in small letters in the AST: `[HeaderColor: #FFF]` parses with the key `headercolor`. A text can have any kind of quotes, and a number can have a sign |

---

## 5. Column Definitions

### AST Types

| AST Type | Fields |
|----------|--------|
| `ColumnDefinition` | `name: String`, `type: ColumnType`, `settings: [ColumnSetting]`, `range: SourceRange` |
| `ColumnType` | `schema: String?`, `name: String`, `args: [String]?`, `range: SourceRange` |
| `ColumnSetting` | Enum: `.primaryKey`, `.notNull`, `.null`, `.unique`, `.increment`, `.default(DefaultValue)`, `.note(NoteContent)`, `.ref(InlineRef)`, `.check(String)` |
| `DefaultValue` | Enum: `.string(String)`, `.number(Double)`, `.boolean(Bool)`, `.expression(String)`, `.null` |

### AC-COL: Column Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-COL-001 | `id integer` parses a column with `name == "id"` and `type.name == "integer"` |
| AC-COL-002 | `id integer [pk]` parses with `.primaryKey` setting |
| AC-COL-003 | `name varchar [not null]` parses with `.notNull` setting, and so does `[not NULL]` |
| AC-COL-004 | `email varchar [unique]` parses with `.unique` setting |
| AC-COL-005 | `id integer [increment]` parses with `.increment` setting |
| AC-COL-006 | `status varchar [default: 'draft']` parses with `.default(.string("draft"))` |
| AC-COL-007 | `` created_at timestamp [default: `now()`] `` parses with `.default(.expression("now()"))` |
| AC-COL-008 | `count integer [default: 0]` parses with `.default(.number(0))` |
| AC-COL-009 | `active boolean [default: true]` parses with `.default(.boolean(true))` |
| AC-COL-010 | `description text [default: null]` parses with `.default(.null)` |
| AC-COL-011 | `id integer [note: 'primary identifier']` parses with `.note(...)` setting containing `"primary identifier"` |
| AC-COL-012 | `user_id integer [ref: > users.id]` parses with `.ref(InlineRef)` containing a many-to-one reference to `users.id` |
| AC-COL-013 | `id integer [pk, not null, increment]` parses all three settings from a single settings block |
| AC-COL-014 | `amount decimal(10,2)` parses with `type.name == "decimal"` and `type.args == ["10", "2"]` |
| AC-COL-015 | `"my column" varchar` (quoted column name) parses with `name == "my column"` |
| AC-COL-016 | Column settings are order-independent; `[not null, pk]` and `[pk, not null]` produce equivalent settings |
| AC-COL-017 | The AST `range` for each column spans from the column name through the end of its settings block (or type if no settings) |
| AC-COL-018 | `id integer [primary key]` (two-word form) parses as `.primaryKey` |
| AC-COL-019 | `column_name "double precision"` (quoted type name with spaces) parses with `type.name == "double precision"` |
| AC-COL-020 | `column_name varchar [null]` explicitly parses with `.null` setting |
| AC-COL-021 | `` column_name int [check: `amount > 0`] `` parses with `.check("amount > 0")` setting |
| AC-COL-022 | `status v2.job_status [not null]` parses with `type.schema == "v2"`, `type.name == "job_status"` and its settings |
| AC-COL-023 | Array types keep their brackets, and then their arguments too, in the name: `text[]`, `int[3][3]`, `varchar(10)[]`. These brackets are empty or have a number inside, and there is no space in front of them. All others hold settings: `id int[pk]` |
| AC-COL-024 | Each entry of `type.args` is the text between two commas as it is written: `numeric(10, -2)` has `["10", "-2"]`, `enum('a', 'b')` has `["'a'", "'b'"]` |
| AC-COL-025 | A number as default can have signs in front: `[default: -5]` parses with `.default(.number(-5))` |
| AC-COL-026 | A default in double quotes parses as `.string`, and so does a value of an enum, without the names in front of it: `[default: status.active]` parses with `.default(.string("active"))` |
| AC-COL-027 | `pk` and `unique` can stand behind the type without brackets, as in old DBML files: `id integer pk` |

---

## 6. Indexes

### AST Types

| AST Type | Fields |
|----------|--------|
| `IndexDefinition` | `columns: [IndexColumn]`, `settings: [IndexSetting]`, `range: SourceRange` |
| `IndexColumn` | Enum: `.column(String)`, `.expression(String)` |
| `IndexSetting` | Enum: `.name(String)`, `.unique`, `.pk`, `.type(IndexType)`, `.note(NoteContent)` |
| `IndexType` | Enum: `.btree`, `.hash` |

### AC-IDX: Index Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-IDX-001 | `indexes { id }` parses a single-column index on column `"id"` |
| AC-IDX-002 | `indexes { (col1, col2) }` parses a composite index on two columns |
| AC-IDX-003 | `` indexes { (`col1 * 2`) } `` parses an expression-based index with expression `"col1 * 2"` |
| AC-IDX-004 | `indexes { (col1, col2) [name: 'idx_name'] }` parses with `.name("idx_name")` setting |
| AC-IDX-005 | `indexes { id [unique] }` parses with `.unique` setting |
| AC-IDX-006 | `indexes { id [pk] }` parses with `.pk` setting |
| AC-IDX-007 | `indexes { id [type: btree] }` parses with `.type(.btree)` |
| AC-IDX-008 | `indexes { id [type: hash] }` parses with `.type(.hash)` |
| AC-IDX-009 | `indexes { id [unique, name: 'idx_id', type: btree] }` parses multiple settings on a single index |
| AC-IDX-010 | `indexes { id [note: 'fast lookup'] }` parses with `.note(...)` setting |
| AC-IDX-011 | Multiple index entries within a single `indexes { }` block are parsed in declaration order |
| AC-IDX-012 | The `indexes` block `range` spans from the `indexes` keyword through the closing `}` |
| AC-IDX-013 | `` indexes { (col1, (`lower(col2)`)) } `` parses a composite index mixing column and expression entries |
| AC-IDX-014 | `indexes { (id [asc], name [desc]) }` parses a composite index on two columns; the sort order is not in the AST |
| AC-IDX-015 | Names in one line are one index, also without parentheses: `indexes { id name [unique] }` parses as `(id, name) [unique]` does |

---

## 7. Check Constraints

### AST Types

| AST Type | Fields |
|----------|--------|
| `CheckConstraint` | `expression: String`, `name: String?`, `range: SourceRange` |

### AC-CHK: Check Constraint Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-CHK-001 | `` `amount > 0` `` inside a table body parses as a `CheckConstraint` with `expression == "amount > 0"` |
| AC-CHK-002 | `` `amount > 0` [name: 'positive_amount'] `` parses with `name == "positive_amount"` |
| AC-CHK-003 | Multiple check constraints within a table are parsed in declaration order |
| AC-CHK-004 | The `range` spans from the opening backtick through the end of the optional settings block |
| AC-CHK-005 | A `checks { }` block inside a table body holds check constraints, one or more. They are in `checkConstraints` together with those of the table body, in declaration order |

---

## 8. Relationships / References

### AST Types

| AST Type | Fields |
|----------|--------|
| `RelationshipDefinition` | `name: String?`, `form: RelationshipForm`, `leftEndpoint: RelEndpoint`, `rightEndpoint: RelEndpoint`, `operator: RelOperator`, `settings: [RelSetting]`, `range: SourceRange` |
| `RelEndpoint` | `schema: String?`, `table: String`, `columns: [String]`, `isOptional: Bool`, `range: SourceRange` |
| `InlineRef` | `operator: RelOperator`, `endpoint: RelEndpoint`, `isOptional: Bool` (the side of the column), `range: SourceRange` |
| `RelOperator` | Enum: `.oneToMany` (`<`), `.manyToOne` (`>`), `.oneToOne` (`-`), `.manyToMany` (`<>`) |
| `RelationshipForm` | Enum: `.longBlock`, `.shortLine`, `.inline` |
| `RelSetting` | Enum: `.onDelete(ReferentialAction)`, `.onUpdate(ReferentialAction)` |
| `ReferentialAction` | Enum: `.cascade`, `.restrict`, `.noAction`, `.setNull`, `.setDefault` |

### AC-REL: Relationship Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-REL-001 | Long form block: `Ref name_fk {\n  users.id < posts.user_id\n}` parses as a `RelationshipDefinition` with `form == .longBlock`, `name == "name_fk"`, and `.oneToMany` operator |
| AC-REL-002 | Short form: `Ref: users.id < posts.user_id` parses as a `RelationshipDefinition` with `form == .shortLine` and `.oneToMany` operator |
| AC-REL-003 | Inline form: `user_id integer [ref: > users.id]` parses with `form == .inline` and `.manyToOne` operator |
| AC-REL-004 | Operator `<` produces `.oneToMany`: the left side is the "one" and the right side is the "many" |
| AC-REL-005 | Operator `>` produces `.manyToOne`: the left side is the "many" and the right side is the "one" |
| AC-REL-006 | Operator `-` produces `.oneToOne` |
| AC-REL-007 | Operator `<>` produces `.manyToMany` |
| AC-REL-008 | Composite key reference: `Ref: table_a.(col1, col2) > table_b.(col1, col2)` parses with `columns == ["col1", "col2"]` on each endpoint |
| AC-REL-009 | Schema-qualified reference: `Ref: schema1.users.id < schema2.posts.user_id` parses with `schema == "schema1"` on the left and `schema == "schema2"` on the right endpoint |
| AC-REL-010 | Delete referential action: `Ref: users.id < posts.user_id [delete: cascade]` parses with `.onDelete(.cascade)` |
| AC-REL-011 | Update referential action: `Ref: users.id < posts.user_id [update: restrict]` parses with `.onUpdate(.restrict)` |
| AC-REL-012 | Both actions: `[delete: cascade, update: set null]` parses with `.onDelete(.cascade)` and `.onUpdate(.setNull)` |
| AC-REL-013 | All 5 referential actions (`cascade`, `restrict`, `no action`, `set null`, `set default`) MUST parse correctly |
| AC-REL-014 | Named reference in short form: `Ref name_fk: users.id < posts.user_id` parses with `name == "name_fk"` |
| AC-REL-015 | Unnamed reference: `Ref: users.id < posts.user_id` parses with `name == nil` |
| AC-REL-016 | Multiple inline refs on a single column: `[ref: > t1.id, ref: < t2.id]` produce separate `RelationshipDefinition` entries |
| AC-REL-017 | The AST `range` for long-form spans from the `Ref` keyword through the closing `}` |
| AC-REL-018 | The AST `range` for short-form spans from `Ref` through the end of the settings block (or last endpoint if no settings) |
| AC-REL-019 | A `?` beside an operator makes this side optional: `Ref: posts.user_id >? users.id` parses with `rightEndpoint.isOptional == true` (a post can be without a user), `Ref: posts.user_id ?> users.id` with `leftEndpoint.isOptional == true` (a user can be without a post). This is so in all three forms |
| AC-REL-020 | A long form block has one relationship. Each further one in it produces a `malformedRelationship` error diagnostic at its line; it is still parsed, with this line as its `range` |
| AC-REL-021 | An endpoint has a table, a column, and maybe a schema. One with more names, such as `s.t.x.id`, produces a `malformedRelationship` error diagnostic at the whole endpoint, and no relationship |
| AC-REL-022 | An inline reference with only one name is to a column of the same table: in `Table users { id int\n boss int [ref: > id] }`, the right endpoint is `users.id`. In a `TablePartial`, `table` is the name of the partial; it stands for each table that uses it. In the other forms, an endpoint without a column produces a `malformedRelationship` error diagnostic; the relationship is kept, with empty `columns` |

---

## 9. Enums

### AST Types

| AST Type | Fields |
|----------|--------|
| `EnumDefinition` | `schema: String?`, `name: String`, `alias: String?`, `values: [EnumValue]`, `range: SourceRange` |
| `EnumValue` | `name: String`, `settings: [EnumValueSetting]`, `range: SourceRange` |
| `EnumValueSetting` | Enum: `.note(NoteContent)` |

### AC-ENM: Enum Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-ENM-001 | `enum status {\n  draft\n  published\n  archived\n}` parses with three `EnumValue` entries |
| AC-ENM-002 | `enum schema1.status { draft }` parses with `schema == "schema1"` and `name == "status"` |
| AC-ENM-003 | Enum value with note: `draft [note: 'initial state']` parses with `.note(...)` setting containing `"initial state"` |
| AC-ENM-004 | Enum value with spaces in double quotes: `"work in progress"` parses with `name == "work in progress"` |
| AC-ENM-005 | Empty enum `enum status { }` parses with zero values |
| AC-ENM-006 | The AST `range` spans from the `enum` keyword through the closing `}` |
| AC-ENM-007 | Multiple enum definitions in a file parse as separate `EnumDefinition` entries |
| AC-ENM-008 | Enum values separated by newlines (no explicit separators) parse correctly |
| AC-ENM-009 | `enum v2.job_status as JobStatus { created }` parses with `alias == "JobStatus"` |

---

## 10. Table Groups

### AST Types

| AST Type | Fields |
|----------|--------|
| `TableGroupDefinition` | `name: String`, `settings: [TableGroupSetting]`, `tables: [TableReference]`, `note: NoteContent?`, `range: SourceRange` |
| `TableGroupSetting` | Enum: `.color(String)` |
| `TableReference` | `schema: String?`, `name: String`, `range: SourceRange` |

### AC-GRP: Table Group Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-GRP-001 | `TableGroup ecommerce {\n  users\n  orders\n  products\n}` parses with three `TableReference` entries |
| AC-GRP-002 | `TableGroup ecommerce [color: #FF0000] { users }` parses with `.color("#FF0000")` setting |
| AC-GRP-003 | Table references with schema: `schema1.users` inside a group parse with `schema == "schema1"` |
| AC-GRP-004 | `TableGroup name {\n  users\n  Note: 'description'\n}` parses with note content alongside the table list |
| AC-GRP-005 | Empty table group `TableGroup empty { }` parses with zero table references |
| AC-GRP-006 | The AST `range` spans from the `TableGroup` keyword through the closing `}` |
| AC-GRP-007 | Multiple table groups in a file parse as separate `TableGroupDefinition` entries |
| AC-GRP-008 | `TableGroup name [note: 'description'] { }` parses the setting as the note of the group. A `Note` in the body comes before it |

---

## 11. TablePartial / Templates

### AST Types

| AST Type | Fields |
|----------|--------|
| `TablePartialDefinition` | `name: String`, `settings: [TableSetting]`, `columns: [ColumnDefinition]`, `indexes: [IndexDefinition]`, `checkConstraints: [CheckConstraint]`, `note: NoteContent?`, `range: SourceRange` |
| `PartialInjection` | `partialName: String`, `range: SourceRange` |

### AC-PRT: TablePartial Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-PRT-001 | `TablePartial base_columns {\n  id integer [pk]\n  created_at timestamp\n}` parses with two `ColumnDefinition` entries |
| AC-PRT-002 | `~base_columns` inside a table body parses as a `PartialInjection` with `partialName == "base_columns"` |
| AC-PRT-003 | The partial definition's column definitions are structurally identical to table column definitions |
| AC-PRT-004 | Multiple partial injections (`~partial_a` and `~partial_b`) in a single table are parsed in declaration order |
| AC-PRT-005 | A `TablePartialDefinition` MAY include an `indexes { }` block, parsed identically to table indexes |
| AC-PRT-006 | The `range` for the partial definition spans from the `TablePartial` keyword through the closing `}` |
| AC-PRT-007 | The `range` for an injection spans from the `~` through the partial name |
| AC-PRT-008 | A `~name` without a `TablePartial` of this name, before or after the table, produces an `undefinedPartial` warning diagnostic at the injection; the injection stays in the AST |
| AC-PRT-009 | A `TablePartialDefinition` MAY include check constraints and a note, as a setting or in its body, parsed identically to those of a table |

> **Note:** Partial injection expansion (replacing `~partial_name` with the partial's columns) is NOT performed by the parser. The AST stores injections as-is; consumers must resolve them. See AC-GAP-004.

---

## 12. Notes

### AST Types

| AST Type | Fields |
|----------|--------|
| `NoteContent` | `name: String?`, `text: String`, `style: NoteStyle`, `range: SourceRange` |
| `NoteStyle` | Enum: `.inlineSetting`, `.standaloneShort`, `.standaloneBlock`, `.multiLine` |

### AC-NTE: Note Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-NTE-001 | Inline setting note `[note: 'text']` parses with `style == .inlineSetting` and `text == "text"` |
| AC-NTE-002 | Standalone short note `Note: 'text'` parses with `style == .standaloneShort` and `text == "text"` |
| AC-NTE-003 | Standalone block note `Note { 'text' }` parses with `style == .standaloneBlock` and `text == "text"` |
| AC-NTE-004 | Multi-line note `Note: '''line1\nline2\nline3'''` parses with `style == .multiLine`; content preserves internal newlines |
| AC-NTE-005 | Multi-line note with leading indentation: the minimum indentation common to all non-empty lines is stripped per DBML rules, and so are the lines without a text at both ends |
| AC-NTE-006 | Empty note `Note: ''` parses with `text == ""` |
| AC-NTE-007 | Note containing escaped single quotes: `Note: 'it\'s a note'` and `Note: 'it''s a note'` parse with `text == "it's a note"` |
| AC-NTE-008 | Notes can appear inside: `Project`, `Table` (body-level), column settings, enum value settings, index settings, `TableGroup`, and `TablePartial` |
| AC-NTE-009 | A standalone `Note` at the file top level (outside any construct) parses as a file-level note in `DbmlSchema.notes` |
| AC-NTE-010 | Multi-line string `'''...'''` inside a `Note { ... }` block parses the multi-line content with indentation stripping |
| AC-NTE-011 | A file-level note can have a name and settings: `Note reminder [color: #F4D03F] { 'text' }` parses with `name == "reminder"`. The settings are not in the AST |
| AC-NTE-012 | Empty block note `Note { }` parses with `text == ""` |

---

## 13. Records / Sample Data

### AST Types

| AST Type | Fields |
|----------|--------|
| `RecordBlock` | `table: TableReference?`, `columns: [String]?`, `rows: [RecordRow]`, `range: SourceRange` |
| `RecordRow` | `values: [RecordValue]`, `range: SourceRange` |
| `RecordValue` | Enum: `.string(String)`, `.number(Double)`, `.boolean(Bool)`, `.null`, `.expression(String)` |

### AC-REC: Record Parsing

| ID | Expected Behavior |
|----|-------------------|
| AC-REC-001 | A `Records { }` block inside a table parses each comma-separated row with the correct number of values |
| AC-REC-002 | String values `'hello'` in records parse as `.string("hello")` |
| AC-REC-003 | Numeric values `42` and `3.14` in records parse as `.number(42)` and `.number(3.14)` |
| AC-REC-004 | Boolean values `true` / `false` in records parse as `.boolean(true)` / `.boolean(false)` |
| AC-REC-005 | Null values `null` in records parse as `.null` |
| AC-REC-006 | Expression values `` `now()` `` in records parse as `.expression("now()")` |
| AC-REC-007 | An empty `Records { }` block parses with zero rows |
| AC-REC-008 | Records with inconsistent column count (different number of values per row) produce a `raggedRecords` warning diagnostic; rows are still parsed. A row is compared with the column list of the block, or with the first row, if there is no list |
| AC-REC-009 | `Records (id, name) { }` inside a table parses with `columns == ["id", "name"]`. Outside a table, the block names its table too, `Records schema1.users(id, name) { }`, and is in `DbmlSchema.records`. The setting `[example]` is not in the AST |
| AC-REC-010 | Numbers can have signs, strings can have any kind of quotes, and a value of an enum is its last name: `status.active` in records parses as `.string("active")` |
| AC-REC-011 | Each line is a row. A field without a value parses as `.null`: `1, , 3` has three values |
| AC-REC-012 | A token that is no value, such as a word without quotes, produces an `unexpectedToken` error diagnostic; its field is `.null`, and the other values of the row keep their places |

---

## 14. Comments

### AC-CMT: Comment Handling

| ID | Expected Behavior |
|----|-------------------|
| AC-CMT-001 | Single-line comment `// text` is consumed by the lexer and does not produce AST nodes |
| AC-CMT-002 | Comments can appear between any top-level definitions without affecting parsing |
| AC-CMT-003 | Comments can appear between column definitions inside a table body without affecting parsing |
| AC-CMT-004 | Comments inside a block construct (table, enum, etc.) do not terminate the block |
| AC-CMT-005 | A trailing comment on the same line after a definition (e.g., `id integer [pk] // primary key`) does not affect parsing of that definition |
| AC-CMT-006 | `//` inside a single-quoted string literal `'http://example.com'` does NOT start a comment; the full URL is part of the string value |
| AC-CMT-007 | A block comment `/* text */` produces a `.comment` token and no AST node. It can stand wherever a blank can, also inside a line: `id /* key */ integer [pk]`. One over several lines is a line break too. It ends at the first `*/` |
| AC-CMT-008 | A block comment without its `*/` reaches to the end of the text and produces an error diagnostic (`unterminatedComment`) |

---

## 15. Error Recovery and Diagnostics

### AC-ERR: Error Recovery

| ID | Expected Behavior |
|----|-------------------|
| AC-ERR-001 | The parser MUST NOT crash or throw an unrecoverable error on any input; all issues are communicated via diagnostics |
| AC-ERR-002 | Given invalid DBML input, the parser MUST produce a partial AST containing all successfully parsed definitions |
| AC-ERR-003 | An unclosed table body `Table users { id int` produces an `unclosedBlock` error diagnostic mentioning "Expected `}`" and the parser implicitly closes the block |
| AC-ERR-004 | An unclosed enum body `enum status { draft` produces an `unclosedBlock` error diagnostic and the parser implicitly closes the block |
| AC-ERR-005 | An unclosed indexes block `indexes { id` produces an `unclosedBlock` error diagnostic and implicit close |
| AC-ERR-006 | An unknown top-level keyword (e.g., `View users { }`) produces one `unexpectedToken` error diagnostic; the parser leaves out its whole block and continues with the next definition |
| AC-ERR-007 | A malformed column definition (e.g., missing type: `id [pk]`, or more than two names in the type: `id a.b.c`) produces a `malformedColumn` error diagnostic; the rest of its line is left out, and subsequent columns in the same table are still parsed. The type is in the line of the column name |
| AC-ERR-008 | A malformed relationship (e.g., missing operator: `Ref: users.id posts.user_id`) produces a `malformedRelationship` error diagnostic; subsequent definitions are still parsed |
| AC-ERR-009 | Duplicate table names produce a `duplicateDefinition` warning diagnostic identifying both table definitions. A name without a schema is in the schema `public`, so `users` and `public.users` are duplicates. `"a.b"` (a dot in the name) and `a.b` are not |
| AC-ERR-010 | Duplicate enum names produce a `duplicateDefinition` warning diagnostic, and so do duplicate `TablePartial` names |
| AC-ERR-011 | Error position accuracy: a diagnostic for an error on line 5 MUST report `range.start.line == 4` (0-based) |
| AC-ERR-012 | Input containing multiple distinct errors collects all diagnostics in source order |
| AC-ERR-013 | Malformed input with recoverable errors still produces a `DbmlSchema` containing all successfully parsed definitions |
| AC-ERR-014 | An invalid column setting (e.g., `[unknown_setting]`) produces an `unknownSetting` warning diagnostic; the column itself is still parsed with other valid settings. The value of the unknown setting is left out |
| AC-ERR-015 | Missing comma between settings `[pk not null]` produces a `missingSeparator` error diagnostic at the second setting, in every settings list; both settings are still parsed. It is the same for names in parentheses: `(id name)` |
| AC-ERR-016 | An invalid referential action value (e.g., `[delete: invalid]`) produces an `invalidReferentialAction` error diagnostic |
| AC-ERR-017 | Trailing content after a complete DBML file (e.g., random text after the last closing `}`) produces a diagnostic about unexpected trailing content |
| AC-ERR-018 | A list without its `]` or `)` produces an `unclosedBlock` error diagnostic where it ends: in front of the next bracket, or at the end of its line. Behind a comma it goes on in the next line, if this one starts like a setting (`note: 'x'`, `pk,`, `not null`). So a list takes nothing from the next column or table |
| AC-ERR-019 | A block without its `}` ends where the next definition starts in a new line. It produces an `unclosedBlock` error diagnostic there, and both definitions are parsed |
| AC-ERR-020 | A token that does not fit into a block produces an `unexpectedToken` error diagnostic and is left out. If it is a bracket, everything up to its closing bracket is left out |
| AC-ERR-021 | Duplicate column names in a table or a `TablePartial` produce a `duplicateColumnName` warning diagnostic at the later column; both columns are in the AST |
| AC-ERR-022 | A known setting without its `:` or its value (`[default: , pk]`) produces an `expectedToken` error diagnostic, and a `ref` without its operator or endpoint a `malformedRelationship` error diagnostic. The setting is left out; the other ones are still parsed |
| AC-ERR-023 | There is at most one `unexpectedToken` error diagnostic for each line: `Enum status { draft, published, archived }` has one, and three values |

### DbmlDiagnosticCode

Every diagnostic produced by the parser has a non-nil `code` field set to one of the following `DbmlDiagnosticCode` values:

| Code | Severity | Triggered By | Description |
|------|----------|-------------|-------------|
| `unterminatedString` | error | AC-TOK-031 | Single-quoted string literal not closed |
| `unterminatedQuotedIdentifier` | error | AC-TOK-032 | Double-quoted identifier not closed |
| `unterminatedExpression` | error | AC-TOK-033 | Backtick expression not closed |
| `unterminatedMultiLineString` | error | AC-TOK-034 | Triple-quoted multi-line string not closed |
| `unterminatedComment` | error | AC-CMT-008 | Block comment `/* */` not closed |
| `unexpectedCharacter` | error | AC-TOK-035 | Character cannot be classified into any token |
| `invalidHexColor` | error | AC-TOK-037 | Malformed hex color literal |
| `unexpectedToken` | error | AC-ERR-006/020/023, AC-REC-012 | Token not expected in current context |
| `expectedToken` | error | AC-ERR-022 | A definition starts without its name, `:` or `{`, or a setting has no `:` or no value |
| `unclosedBlock` | error | AC-ERR-003/004/005/018/019 | Block construct `{ }` or list in `[ ]` or `( )` not closed |
| `malformedColumn` | error | AC-ERR-007 | Column definition missing required elements |
| `malformedRelationship` | error | AC-ERR-008/022, AC-REL-020/021/022 | Relationship definition missing required elements, or with too many of them |
| `duplicateDefinition` | warning | AC-ERR-009/010, AC-PRJ-009 | Two definitions share the same name |
| `duplicateColumnName` | warning | AC-ERR-021 | Two columns of one table share the same name |
| `unknownSetting` | warning | AC-ERR-014 | Unrecognized setting key in a settings block |
| `missingSeparator` | error | AC-ERR-015 | Missing comma between settings, or between names in parentheses |
| `invalidReferentialAction` | error | AC-ERR-016 | Invalid value for `delete:` or `update:` action |
| `undefinedPartial` | warning | AC-PRT-008 | `~partial_name` references a partial not defined in this file |
| `raggedRecords` | warning | AC-REC-008 | Record rows have inconsistent column counts |
| `emptyInput` | info | AC-EDG-001 | Input string is empty |
| `depthLimitExceeded` | error | — | Never produced, because no DBML text can nest deeply (AC-PERF-004) |
| `duplicateTableName`, `duplicateEnumName`, `invalidRelationshipOperator`, `invalidColumnSetting` | — | — | Never produced |

---

## 16. Swift API Surface

### AC-API: Public API

| ID | Expected Behavior |
|----|-------------------|
| AC-API-001 | `DbmlParser` conforms to `ParserProtocol` from ParserCore |
| AC-API-002 | `DbmlParser.parse(_ source: String) -> DbmlParseResult` is the primary entry point; accepts a Swift `String`, returns synchronously without throwing |
| AC-API-003 | `DbmlParser.tokenize(_ source: String) -> [DbmlToken]` is a lexer-only entry point; returns all tokens including `.eof` |
| AC-API-004 | `DbmlParser.parseFile(at url: URL) throws -> DbmlParseResult` reads a file, handles UTF-8 BOM stripping, and throws `SourceFileError` on IO failure |
| AC-API-005 | `DbmlParser` is instantiated via `init()` with no arguments |
| AC-API-006 | Each call to `parse(_:)` or `tokenize(_:)` is stateless and independent; no state carries between calls |
| AC-API-007 | `parse(_:)` never throws; all issues are communicated via `DbmlParseResult.diagnostics` |
| AC-API-008 | `DbmlParseResult.hasErrors` returns `true` if any diagnostic has severity `.error` |
| AC-API-009 | `DbmlParseResult.tokens` is always populated (at minimum contains an `.eof` token) |
| AC-API-010 | `DbmlParser` and all public API types conform to `Sendable` |
| AC-API-011 | All public value types conform to `Equatable` and `Hashable` |
| AC-API-012 | All public types are structs or enums (value semantics; no classes) |
| AC-API-013 | `DbmlParseResult.schema` returns the `DbmlSchema?` root semantic value; `nil` when input is empty or entirely unparseable |
| AC-API-014 | `DbmlParseResult.ast` returns the `DbmlASTNode?` root syntax node |
| AC-API-015 | `parseFile(at:)` with a non-existent path throws `SourceFileError.fileNotFound` |
| AC-API-016 | `parseFile(at:)` with non-UTF-8 content throws `SourceFileError.invalidEncoding` |
| AC-API-017 | Every diagnostic has a non-nil `code` field from the `DbmlDiagnosticCode` enum |

```swift
// Entry Points
let parser = DbmlParser()
let result: DbmlParseResult = parser.parse(source)
// result.schema: DbmlSchema?
// result.ast: DbmlASTNode?
// result.tokens: [DbmlToken]
// result.diagnostics: DiagnosticCollection
// result.hasErrors: Bool

// Lexer-only
let tokens: [DbmlToken] = parser.tokenize(source)

// File I/O
let fileResult: DbmlParseResult = try parser.parseFile(at: fileURL)
```

---

## 17. Performance

### AC-PERF: Benchmarks and Constraints

| ID | Expected Behavior |
|----|-------------------|
| AC-PERF-001 | **Hardware baseline:** Apple Silicon (M1 or later), Swift compiler `-O` (optimized) release build, median of 3 runs |
| AC-PERF-002 | Lexing a 1 MB DBML file MUST complete in under 500ms |
| AC-PERF-003 | Full parsing (lex + parse + schema construction) of a 1 MB DBML file MUST complete in under 1000ms |
| AC-PERF-004 | No text can overflow the stack: the parser has no function that calls itself once per nesting level, and the depth of the AST does not depend on the text. So 100,000 brackets of one kind can be parsed on a thread with 512 KB of stack |
| AC-PERF-005 | Memory allocated during parsing MUST NOT exceed 10x input byte size |
| AC-PERF-006 | Lexing time scales linearly O(n); doubling input size produces no more than 2.5x increase in time |
| AC-PERF-007 | No global mutable state; multiple `DbmlParser` instances parse concurrently without contention |
| AC-PERF-008 | Fuzz testing with random byte sequences up to 64 KB MUST NOT crash, hang, or exceed 1 second per input |

---

## 18. Edge Cases

### AC-EDG: Edge Case Behavior

| ID | Expected Behavior |
|----|-------------------|
| AC-EDG-001 | Empty string input produces `DbmlParseResult` with `schema == nil`, `ast == nil`, `tokens == [.eof]`, and an `emptyInput` info diagnostic |
| AC-EDG-002 | Whitespace-only input produces `schema == nil` with no error diagnostic (whitespace and EOF tokens only) |
| AC-EDG-003 | Comment-only input produces `schema == nil` with no error diagnostic (comment and EOF tokens only) |
| AC-EDG-004 | A file with only a `Project` block and no tables parses successfully with `schema.tables == []` |
| AC-EDG-005 | Unicode characters in table names, column names, and string values parse correctly with correct UTF-8 byte offsets |
| AC-EDG-006 | A table with zero columns `Table empty { }` parses as a valid `TableDefinition` with empty `columns` array |
| AC-EDG-007 | Very long identifiers (1000+ characters) parse without error or truncation |
| AC-EDG-008 | A fully qualified 3-part name `schema.table.column` parses all three segments correctly |
| AC-EDG-009 | A self-referencing relationship `Ref: users.id < users.parent_id` parses without error |
| AC-EDG-010 | A column type with parenthesized arguments `varchar(255)` parses with `type.args == ["255"]` |
| AC-EDG-011 | A column type that resembles a keyword (e.g., column type `table`) parses correctly in column context |
| AC-EDG-012 | DBML keywords used as identifiers when quoted: `"Table"` as a column name parses with `name == "Table"` |
| AC-EDG-013 | Mixed line endings (CRLF, LF, CR) within a single file produce accurate per-token positions |
| AC-EDG-014 | Enum values that look like keywords: `enum status { null\n default }` — `null` and `default` parse as enum value names in this context |
| AC-EDG-015 | Composite foreign key with 3+ columns: `Ref: t1.(a, b, c) > t2.(x, y, z)` parses all three columns per endpoint |
| AC-EDG-016 | Empty string default: `[default: '']` parses as `.default(.string(""))` |
| AC-EDG-017 | Backtick expression containing single quotes: `` `CONCAT('a', 'b')` `` parses with expression `"CONCAT('a', 'b')"` |
| AC-EDG-018 | Keywords, the names of settings and their values can be in any case, as in the parser of the DBML project: a text all in small letters and the same text all in capital letters produce the same schema |
| AC-EDG-019 | Every keyword can be a name: `Table table as enum { ref note }`. A definition starts only with its keyword, its name and a `{` (or `:` for a `Ref`) |

---

## 19. Integration and End-to-End

### AC-E2E: Integration Tests

| ID | Expected Behavior |
|----|-------------------|
| AC-E2E-001 | A valid DBML string round-trips through `parse(_:)` producing a non-nil schema, non-nil AST, and `hasErrors == false` |
| AC-E2E-002 | The AST root node `range` covers the entire input from offset 0 to the input's UTF-8 byte length |
| AC-E2E-003 | The non-EOF tokens span from offset 0 to the input's UTF-8 byte length, covering the entire input with no gaps |
| AC-E2E-004 | The `DbmlSchema` tree and `DbmlASTNode` tree are structurally consistent — every schema entity maps to a corresponding AST node |
| AC-E2E-005 | A complex DBML file with multiple tables, enums, relationships, groups, partials, project, and notes parses with all values accessible |
| AC-E2E-006 | Malformed input with recoverable errors produces a partial `DbmlSchema` containing successfully parsed definitions alongside diagnostics |
| AC-E2E-007 | Parsing fixture `simple_schema.dbml` (2 tables, 1 ref) returns correct structure with no errors |
| AC-E2E-008 | Parsing fixture `full_schema.dbml` (all features exercised) returns complete schema with no errors |
| AC-E2E-009 | Parsing fixture `multi_schema.dbml` (dot-notation schemas) returns schema-qualified entities |
| AC-E2E-010 | Parsing fixture `error_recovery.dbml` (alternating valid/invalid constructs) produces partial results with diagnostics |
| AC-E2E-011 | `tokenize(_:)` on a simple table definition returns correct token kinds and count |
| AC-E2E-012 | `parse(_:)` returns `hasErrors == false` for valid input |
| AC-E2E-013 | `parse(_:)` returns `hasErrors == true` for input containing syntax errors |
| AC-E2E-014 | `parseFile(at:)` with a non-existent path throws `SourceFileError.fileNotFound` |

---

## 20. File Reader

### AC-FIL: File I/O

| ID | Expected Behavior |
|----|-------------------|
| AC-FIL-001 | A valid UTF-8 `.dbml` file is read and parsed successfully via `parseFile(at:)` |
| AC-FIL-002 | Non-existent path throws `SourceFileError.fileNotFound` |
| AC-FIL-003 | File containing invalid UTF-8 byte sequences throws `SourceFileError.invalidEncoding` |
| AC-FIL-004 | UTF-8 BOM (`EF BB BF`) is silently stripped; the first token starts at byte offset 3 |
| AC-FIL-005 | Zero-byte (empty) file produces `DbmlParseResult` with `schema == nil` and an `emptyInput` info diagnostic |
| AC-FIL-006 | UTF-16 BOM file throws `SourceFileError.invalidEncoding` (no transcoding performed) |
| AC-FIL-007 | `parseFile(at:)` produces identical `DbmlParseResult` to `parse(_:)` for the same content (accounting for BOM stripping) |

---

## 21. Data Model Reference

### Root Types

```swift
/// The semantic model produced by parsing a DBML file.
public struct DbmlSchema: Sendable, Equatable {
    public let project: ProjectDefinition?
    public let tables: [TableDefinition]
    public let enums: [EnumDefinition]
    public let relationships: [RelationshipDefinition]
    public let tableGroups: [TableGroupDefinition]
    public let tablePartials: [TablePartialDefinition]
    public let notes: [NoteContent]  // file-level standalone notes
    public let records: [RecordBlock]  // records outside of the tables
}
```

```swift
/// The parse result returned by DbmlParser.parse(_:).
/// Conforms to ParseResultProtocol from ParserCore.
public struct DbmlParseResult: Sendable {
    public let value: DbmlSchema?         // ParseResultProtocol
    public var schema: DbmlSchema?        // Another name of `value`
    public let ast: DbmlASTNode?
    public let tokens: [DbmlToken]
    public let diagnostics: DiagnosticCollection

    public var hasErrors: Bool { diagnostics.hasErrors }
}
```

### Token Types

```swift
/// A single lexer token from DBML source.
/// Conforms to TokenProtocol from ParserCore.
public struct DbmlToken: Sendable, Equatable {
    public let kind: DbmlTokenKind
    public let range: SourceRange         // TokenProtocol
    public let literal: String            // TokenProtocol — raw source text
    public var isEOF: Bool                // TokenProtocol
    public var stringValue: String?       // Decoded content for strings/identifiers/expressions
}

public enum DbmlTokenKind: String, Sendable, Equatable, Hashable, Codable {
    // Keywords, in any case, with their text as the raw value
    case kwProject, kwTable, kwEnum, kwRef, kwTableGroup, kwTablePartial, kwNote
    case kwIndexes, kwChecks, kwRecords, kwAs
    case kwNull, kwNot, kwUnique, kwPk, kwPrimary, kwKey, kwIncrement, kwDefault
    case kwRefLower, kwNoteLower    // ref, note in small letters
    case kwType, kwName, kwHeadercolor, kwColor, kwBtree, kwHash, kwCheck
    case kwCascade, kwRestrict, kwSet, kwNo, kwAction, kwDelete, kwUpdate
    case kwTrue, kwFalse

    // Literals
    case stringLiteral              // 'hello'
    case multiLineString            // '''...'''
    case integerLiteral             // 42
    case decimalLiteral             // 3.14
    case boolLiteral                // true, false
    case nullLiteral                // null
    case hexColorLiteral            // #FF0000
    case expressionLiteral          // `NOW()`

    // Identifiers
    case identifier                 // unquoted_name
    case quotedIdentifier           // "quoted name"

    // Punctuation
    case leftBrace                  // {
    case rightBrace                 // }
    case leftBracket                // [
    case rightBracket               // ]
    case leftParen                  // (
    case rightParen                 // )
    case colon                      // :
    case comma                      // ,
    case dot                        // .
    case semicolon                  // ;
    case tilde                      // ~
    case plus                       // +

    // Relationship Operators
    case lessThan                   // <  (one-to-many)
    case greaterThan                // >  (many-to-one)
    case dash                       // -  (one-to-one)
    case manyToMany                 // <> (many-to-many)
    case questionMark               // ?  (an optional side)

    // Whitespace & Comments
    case newline                    // \n, \r\n, \r
    case whitespace                 // spaces, tabs
    case comment                    // // ... and /* ... */

    // Special
    case eof                        // end of input
    case unknown                    // unrecognized character
}
```

### Project Types

```swift
public struct ProjectDefinition: Sendable, Equatable {
    public let name: String?
    public let settings: [ProjectSetting]
    public let note: NoteContent?
    public let range: SourceRange
}

public struct ProjectSetting: Sendable, Equatable {
    public let key: String
    public let value: DbmlValue
    public let range: SourceRange
}
```

### Table Types

```swift
public struct TableDefinition: Sendable, Equatable {
    public let schema: String?
    public let name: String
    public let alias: String?
    public let settings: [TableSetting]
    public let columns: [ColumnDefinition]
    public let partialInjections: [PartialInjection]
    public let indexes: [IndexDefinition]
    public let checkConstraints: [CheckConstraint]
    public let records: RecordBlock?
    public let note: NoteContent?
    public let range: SourceRange
}

public struct TableSetting: Sendable, Equatable {
    public let key: String
    public let value: DbmlValue
    public let range: SourceRange
}
```

### Column Types

```swift
public struct ColumnDefinition: Sendable, Equatable {
    public let name: String
    public let type: ColumnType
    public let settings: [ColumnSetting]
    public let range: SourceRange
}

public struct ColumnType: Sendable, Equatable {
    public let schema: String?
    public let name: String
    public let args: [String]?
    public let range: SourceRange
}

public enum ColumnSetting: Sendable, Equatable {
    case primaryKey
    case notNull
    case null
    case unique
    case increment
    case `default`(DefaultValue)
    case note(NoteContent)
    case ref(InlineRef)
    case check(String)
}

public enum DefaultValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case boolean(Bool)
    case expression(String)
    case null
}

public struct InlineRef: Sendable, Equatable {
    public let `operator`: RelOperator
    public let endpoint: RelEndpoint
    public let isOptional: Bool     // the side of the column
    public let range: SourceRange
}
```

### Index Types

```swift
public struct IndexDefinition: Sendable, Equatable {
    public let columns: [IndexColumn]
    public let settings: [IndexSetting]
    public let range: SourceRange
}

public enum IndexColumn: Sendable, Equatable {
    case column(String)
    case expression(String)
}

public enum IndexSetting: Sendable, Equatable {
    case name(String)
    case unique
    case pk
    case type(IndexType)
    case note(NoteContent)
}

public enum IndexType: Sendable, Equatable {
    case btree
    case hash
}
```

### Check Constraint Types

```swift
public struct CheckConstraint: Sendable, Equatable {
    public let expression: String
    public let name: String?
    public let range: SourceRange
}
```

### Relationship Types

```swift
public struct RelationshipDefinition: Sendable, Equatable {
    public let name: String?
    public let form: RelationshipForm
    public let leftEndpoint: RelEndpoint
    public let rightEndpoint: RelEndpoint
    public let `operator`: RelOperator
    public let settings: [RelSetting]
    public let range: SourceRange
}

public struct RelEndpoint: Sendable, Equatable {
    public let schema: String?
    public let table: String
    public let columns: [String]
    public let isOptional: Bool
    public let range: SourceRange
}

public enum RelOperator: Sendable, Equatable {
    case oneToMany      // <
    case manyToOne      // >
    case oneToOne       // -
    case manyToMany     // <>
}

public enum RelationshipForm: Sendable, Equatable {
    case longBlock      // Ref name { ... }
    case shortLine      // Ref: ...
    case inline         // [ref: > table.col]
}

public enum RelSetting: Sendable, Equatable {
    case onDelete(ReferentialAction)
    case onUpdate(ReferentialAction)
}

public enum ReferentialAction: Sendable, Equatable {
    case cascade
    case restrict
    case noAction
    case setNull
    case setDefault
}
```

### Enum Types

```swift
public struct EnumDefinition: Sendable, Equatable {
    public let schema: String?
    public let name: String
    public let alias: String?
    public let values: [EnumValue]
    public let range: SourceRange
}

public struct EnumValue: Sendable, Equatable {
    public let name: String
    public let settings: [EnumValueSetting]
    public let range: SourceRange
}

public enum EnumValueSetting: Sendable, Equatable {
    case note(NoteContent)
}
```

### Table Group Types

```swift
public struct TableGroupDefinition: Sendable, Equatable {
    public let name: String
    public let settings: [TableGroupSetting]
    public let tables: [TableReference]
    public let note: NoteContent?
    public let range: SourceRange
}

public enum TableGroupSetting: Sendable, Equatable {
    case color(String)
}

public struct TableReference: Sendable, Equatable {
    public let schema: String?
    public let name: String
    public let range: SourceRange
}
```

### TablePartial Types

```swift
public struct TablePartialDefinition: Sendable, Equatable {
    public let name: String
    public let settings: [TableSetting]
    public let columns: [ColumnDefinition]
    public let indexes: [IndexDefinition]
    public let checkConstraints: [CheckConstraint]
    public let note: NoteContent?
    public let range: SourceRange
}

public struct PartialInjection: Sendable, Equatable {
    public let partialName: String
    public let range: SourceRange
}
```

### Note Types

```swift
public struct NoteContent: Sendable, Equatable {
    public let name: String?
    public let text: String
    public let style: NoteStyle
    public let range: SourceRange
}

public enum NoteStyle: Sendable, Equatable {
    case inlineSetting      // [note: 'text']
    case standaloneShort    // Note: 'text'
    case standaloneBlock    // Note { 'text' }
    case multiLine          // Note: '''...'''
}
```

### Record Types

```swift
public struct RecordBlock: Sendable, Equatable {
    public let table: TableReference?
    public let columns: [String]?
    public let rows: [RecordRow]
    public let range: SourceRange
}

public struct RecordRow: Sendable, Equatable {
    public let values: [RecordValue]
    public let range: SourceRange
}

public enum RecordValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case boolean(Bool)
    case null
    case expression(String)
}
```

### Value and Diagnostic Types

```swift
/// General-purpose value type for settings (e.g., database_type: 'PostgreSQL', headercolor: #FF0000).
public enum DbmlValue: Sendable, Equatable {
    case string(String)
    case number(Double)
    case boolean(Bool)
    case null
    case expression(String)
    case hexColor(String)
    case identifier(String)
}

/// Machine-readable diagnostic codes for all parser errors, warnings, and info messages.
public enum DbmlDiagnosticCode: String, Sendable, Equatable {
    case unterminatedString
    case unterminatedQuotedIdentifier
    case unterminatedExpression
    case unterminatedMultiLineString
    case unterminatedComment
    case unexpectedCharacter
    case invalidHexColor
    case expectedToken
    case unexpectedToken
    case unclosedBlock
    case malformedColumn
    case malformedRelationship
    case duplicateDefinition
    case duplicateTableName
    case duplicateEnumName
    case duplicateColumnName
    case invalidRelationshipOperator
    case invalidColumnSetting
    case unknownSetting
    case missingSeparator
    case invalidReferentialAction
    case undefinedPartial
    case raggedRecords
    case emptyInput
    case depthLimitExceeded
}
```

---

## 22. Identified Gaps / Out of Scope

| ID | Description | Impact |
|----|-------------|--------|
| AC-GAP-001 | **No DBML serialization** — Parser only; no API to serialize `DbmlSchema` back to DBML text | Producing DBML output requires a separate serializer module |
| AC-GAP-002 | **No SQL DDL generation** — No API to convert parsed schema to `CREATE TABLE` statements | SQL output requires a separate code generator |
| AC-GAP-003 | **No semantic validation** — Parser validates syntax only; no cross-reference validation (e.g., verifying a `Ref` target table exists, column types match, etc.) | Full schema validation requires a post-parse semantic analysis pass |
| AC-GAP-004 | **No partial injection expansion** — `~partial_name` is stored as a `PartialInjection` AST node, not expanded inline into the table's column list | Consumers must resolve partial injections themselves by looking up `TablePartialDefinition` entries |
| AC-GAP-005 | **No incremental / re-parse support** — The full input is processed from scratch on each `parse(_:)` call | IDE-style incremental reparsing is not supported; the entire file must be re-parsed on edit |
| AC-GAP-006 | **No multi-file support** — Single `String` input only; no `import` or `include` directive | Multi-file DBML projects require pre-assembly of files before parsing |
| AC-GAP-007 | **No streaming / async parsing** — `parse(_:)` requires the full source string in memory | Very large DBML files require full memory allocation |
| AC-GAP-008 | **No custom type validation** — Column types are stored as raw `ColumnType` with string name; no dialect-specific type checking | Type validity checking (e.g., "is `BIGSERIAL` valid for PostgreSQL?") requires external rules |
| AC-GAP-009 | **No block comments in each other** — As in DBML, the first `*/` ends a comment (AC-CMT-007) | The text behind it is read as DBML: `/* a /* b */ c */` leaves `c */` |
| AC-GAP-010 | **Records column-name mapping not validated** — Record values are not validated against the table's column names, types, or count (beyond the `raggedRecords` warning) | Consumers must correlate record row positions with column definitions manually |
| AC-GAP-011 | **No DBML version detection** — No version field or syntax version negotiation | Future DBML syntax changes may require a version-aware parser |
| AC-GAP-012 | **Not all of DBML** — Not supported are `Dep` and `[dep: ...]`, `Metadata` and settings with free names (`[owner: 'x']` of a column), `DiagramView`, `use` and `reuse`, definitions inside a `Project`, and the settings `inactive`, `color` and `note` of a relationship | An unsupported definition produces an `unexpectedToken` error diagnostic, an unsupported column setting an `unknownSetting` warning diagnostic. Unsupported settings of an index, a check, an enum value, a relationship or a table group are left out without a message |

---

## 23. Summary of Priorities (Phased Delivery)

| Phase | Scope |
|-------|-------|
| **P0** | Lexer with all token types, source positions, string/identifier/expression literals, multi-line strings, comment handling, error tokens |
| **P1** | Parser for `Table` definitions, `ColumnDefinition` (all settings), `Enum` definitions, basic `Ref` (short form and inline), single-schema |
| **P2** | Full relationship support (long form, composite keys, referential actions), `Indexes`, `CheckConstraint`, multi-schema dot notation |
| **P3** | `Project` definitions, `TableGroup`, `TablePartial` (definition and injection), `Note` (all forms including multi-line), `Records` |
| **P4** | Error recovery (partial AST production, multi-error diagnostic collection), all `DbmlDiagnosticCode` values, edge case handling |
| **P5** | Integration fixtures, end-to-end validation, file reader, performance benchmarks, fuzz testing |
