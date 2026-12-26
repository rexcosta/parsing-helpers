# Mermaid ER Diagram Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 10. ER Diagram Parsing

### 10.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `ERDiagram` | `direction: MermaidDirection?`, `entities: [EREntity]`, `relationships: [ERRelationship]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `EREntity` | `id: String`, `alias: String?`, `attributes: [ERAttribute]`, `range: SourceRange` | Entity declaration |
| `ERAttribute` | `type: String`, `name: String`, `keys: [ERKey]`, `comment: String?`, `range: SourceRange` | Entity attribute |
| `ERKey` | enum: `.primaryKey` (PK), `.foreignKey` (FK), `.uniqueKey` (UK) | Attribute key designation |
| `ERRelationship` | `from: String`, `to: String`, `fromCardinality: ERCardinality`, `toCardinality: ERCardinality`, `identification: ERIdentification`, `label: String`, `range: SourceRange` | Relationship between entities |
| `ERCardinality` | enum: `.zeroOrOne`, `.exactlyOne`, `.zeroOrMore`, `.oneOrMore` | Cardinality constraint |
| `ERIdentification` | enum: `.identifying`, `.nonIdentifying` | Relationship identification |

| ID | Criteria |
|----|----------|
| EP-01 | The ER parser produces an `ERDiagram` root node containing all entities, relationships, and metadata |
| EP-02 | All ER diagram AST types conform to `Sendable`, `Equatable`, and `Codable` |
| EP-03 | Every AST node carries a `range` |

### 10.2 Entity Declaration Parsing

| ID | Criteria |
|----|----------|
| EP-04 | An entity is implicitly declared when it appears in a relationship statement |
| EP-05 | An entity is explicitly declared by its name on its own line (no relationship or attribute). A line with other text behind the name declares nothing and is reported as EH-11 says, among them `style`, `class` and `classDef` |
| EP-06 | An entity name reaches up to a blank, a bracket, a `:` or a cardinality marker, and may have digits, dots and hyphens: `ORDER`, `LINE-ITEM`, `1.5`. Keywords such as `end` are entity names too |
| EP-07 | Entity names containing spaces must be enclosed in double quotes: `"Order Item"` |
| EP-08 | Entity display alias uses square brackets: `EntityName["Display Name"]` or `EntityName[Name]`; the alias is stored in the `alias` field. The first one counts |
| EP-09 | An entity declared multiple times: attributes from all declarations are merged; duplicate attributes produce a `deprecatedSyntax` diagnostic. `entities` lists each entity once, in the order of their first use in the text. The `range` is that of the first statement that declares the entity, or else of its first use |

### 10.3 Attribute Parsing

| ID | Criteria |
|----|----------|
| EP-10 | Attributes are defined within an entity block: `EntityName { type name KEY "comment" }` |
| EP-11 | Each attribute line has the form: `type name [KEY[,KEY]] ["comment"]` |
| EP-12 | The `type` is the first word on the attribute line; the `name` is the second. A word reaches up to a blank or a comma, but both belong to it inside of `(…)`, `[…]` and `~…~`: `string[]`, `string(99)`, `decimal(10, 2)`, `*id` |
| EP-13 | Key designations follow the name: `PK` (primary key), `FK` (foreign key), `UK` (unique key) |
| EP-14 | Multiple key designations are comma-separated: `PK,FK` or `PK, FK` produces `keys: [.primaryKey, .foreignKey]`. They can be in lower case |
| EP-15 | An optional comment follows the keys, enclosed in double quotes: `"This is a comment"` |
| EP-16 | Attributes with no keys and no comment are valid: `string name` produces `keys: []`, `comment: nil` |

#### Attribute Parsing Edge Cases

| ID | Criteria |
|----|----------|
| EP-17 | Attribute type containing generic syntax: `List~int~` — parsed as the literal type string `"List~int~"` (generic resolution is not performed for ER attributes) |
| EP-18 | Attribute name matching a key designation: `string PK` — `PK` in the name position is treated as the name, not a key; keys must follow the name |
| EP-19 | Attribute with multiple keys: `string id PK,FK,UK` — all three key designations are parsed |
| EP-20 | Attribute comment containing quotes: `string name PK "He said \"hello\""` — escaped quotes within the comment |
| EP-21 | Attribute line with only whitespace inside entity body: ignored (no AST node produced) |
| EP-22 | Entity with no attributes: `EntityName { }` is valid; produces an entity with empty `attributes` |
| EP-41 | Attributes can stand on one line, with or without a `;` between them: `A { int x PK string y }`. The closing `}` ends the statement |
| EP-43 | Attribute without a type or a name: an `expectedToken` error that covers the rest of the line; the next line is read again |
| EP-44 | An entity body without its `}` reaches to the end of the input, with an `unclosedBlock` error (see EH-37) |

### 10.4 Relationship Parsing

| ID | Criteria |
|----|----------|
| EP-23 | Relationship statements follow the pattern: `EntityA <cardinality><identification><cardinality> EntityB : label` |
| EP-24 | The left cardinality marker, relationship line, and right cardinality marker are parsed as a composite relationship expression |

#### Cardinality Marker Parsing

| Left Marker | Meaning | Right Marker | Meaning |
|---|---|---|---|
| `\|o` | Zero or one | `o\|` | Zero or one |
| `\|\|` | Exactly one | `\|\|` | Exactly one |
| `}o` | Zero or more | `o{` | Zero or more |
| `}\|` | One or more | `\|{` | One or more |

| ID | Criteria |
|----|----------|
| EP-25 | All four cardinality types are recognized from both left-side and right-side marker syntax |
| EP-26 | The relationship line between cardinality markers determines identification: `--` is `.identifying`, `..` is `.nonIdentifying` |

#### Text Alias Parsing

| ID | Criteria |
|----|----------|
| EP-27 | Text aliases for cardinality are recognized as multi-word sequences, in upper or lower case: `one or more`, `one or many`, `many(1)` and `1+`; `zero or more`, `zero or many`, `many(0)`, `0+` and `many`; `zero or one` and `one or zero`; `only one`, `one` and `1` |
| EP-28 | Text alias `to` maps to `.identifying` relationship; `optionally to` maps to `.nonIdentifying` |
| EP-29 | Text aliases require multi-token lookahead: the parser tries the longest matching alias first |
| EP-30 | Mixed symbol and text alias syntax is not allowed on the same relationship; the parser emits a `syntaxError` if symbol and text markers are mixed |

#### Full Relationship Expression

| ID | Criteria |
|----|----------|
| EP-31 | A complete relationship: `Customer \|\|--o{ Order : places` → `from: "Customer"`, `fromCardinality: .exactlyOne`, `identification: .identifying`, `toCardinality: .zeroOrMore`, `to: "Order"`, `label: "places"` |
| EP-32 | The label following the colon is required; if missing, the parser stores an empty string and emits a `warning` diagnostic. It reaches up to the end of the line or a `;` |

#### Relationship Edge Cases

| ID | Criteria |
|----|----------|
| EP-33 | Self-referencing entity: `Employee \|\|--o{ Employee : "manages"` is valid |
| EP-34 | All 16 cardinality combinations (4 left × 4 right) are parsed correctly |
| EP-35 | Relationship with empty label `""`: valid; label is empty string |
| EP-36 | Entity names with spaces in relationships: `"Order Item" \|\|--o{ "Line Detail" : contains` — quoted entity names are resolved to their entity IDs |
| EP-37 | Relationship referencing undeclared entity: the entity is implicitly declared with no attributes |
| EP-38 | Malformed cardinality marker (e.g., `\|}`, `{o`), or a missing marker or entity: produces a `syntaxError` diagnostic that covers the statement; the parser skips the line and declares no entity |

### 10.5 Direction

| ID | Criteria |
|----|----------|
| EP-42 | `direction TB`, `TD`, `BT`, `LR` or `RL`, in upper or lower case, is stored in `ERDiagram.direction`; the last one counts. With anything else behind it, `direction` is an entity name |

### 10.6 Unicode and Markdown (ER Diagram)

| ID | Criteria |
|----|----------|
| EP-39 | Entity names, relationship labels, and attribute names/types support Unicode characters |
| EP-40 | Markdown formatting in labels using double-quote backtick syntax (`` "`text`" ``) is parsed and stored with the Markdown flag |

---


### 19.5 ER Diagram Test Cases

#### TC-ER-01: Minimal ER Diagram

```mermaid
erDiagram
    CUSTOMER ||--o{ ORDER : places
```

**Expected AST:** Entities: `[CUSTOMER, ORDER]`. Relationship: `fromCardinality: .exactlyOne`, `identification: .identifying`, `toCardinality: .zeroOrMore`, `label: "places"`.
**Expected Diagnostics:** None

---

#### TC-ER-02: All Cardinality Combinations

```mermaid
erDiagram
    A ||--|| B : "one-to-one"
    C ||--o{ D : "one-to-many"
    E |o--o{ F : "zero-one-to-zero-many"
    G }|--|{ H : "many-to-many"
```

**Expected AST:** Four relationships with cardinality pairs: `(exactlyOne, exactlyOne)`, `(exactlyOne, zeroOrMore)`, `(zeroOrOne, zeroOrMore)`, `(oneOrMore, oneOrMore)`.
**Expected Diagnostics:** None

---

#### TC-ER-03: Entity with Attributes

```mermaid
erDiagram
    PRODUCT {
        string name PK "Product name"
        int price
        string category FK
        string sku PK,UK "Stock keeping unit"
    }
```

**Expected AST:** Entity `PRODUCT` with 4 attributes. Attribute `name`: type `"string"`, keys `[.primaryKey]`, comment `"Product name"`. Attribute `sku`: keys `[.primaryKey, .uniqueKey]`.
**Expected Diagnostics:** None

---

#### TC-ER-04: Identifying vs. Non-Identifying

```mermaid
erDiagram
    A ||--o{ B : "identifying"
    C ||..o{ D : "non-identifying"
```

**Expected AST:** First relationship: `identification: .identifying`. Second: `identification: .nonIdentifying`.
**Expected Diagnostics:** None

---

#### TC-ER-05: Text Alias Cardinality

```mermaid
erDiagram
    A only one to one or more B : "text alias"
    C zero or more optionally to zero or one D : "text alias 2"
    E one or more to only one F : "text alias 3"
    G zero or one to zero or more H : "text alias 4"
```

**Expected AST:** Four relationships: `(exactlyOne, oneOrMore, .identifying)`, `(zeroOrMore, zeroOrOne, .nonIdentifying)`, `(oneOrMore, exactlyOne, .identifying)`, `(zeroOrOne, zeroOrMore, .identifying)`.
**Expected Diagnostics:** None

---

#### TC-ER-06: Entity Display Alias

```mermaid
erDiagram
    p["Product"] {
        string name PK
    }
    c["Customer"] ||--o{ p : buys
```

**Expected AST:** Entity `p` with alias `"Product"`, entity `c` with alias `"Customer"`.
**Expected Diagnostics:** None

---

#### TC-ER-07: Unicode Entity Names

```mermaid
erDiagram
    "注文" ||--o{ "商品" : contains
```

**Expected AST:** Entities with Unicode names `"注文"` and `"商品"`.
**Expected Diagnostics:** None

---

#### TC-ER-08: Entity with Quoted Name (Spaces)

```mermaid
erDiagram
    "Order Item" ||--|| "Order" : "belongs to"
```

**Expected AST:** Entities `"Order Item"` and `"Order"` with label `"belongs to"`.
**Expected Diagnostics:** None

---

#### TC-ER-09: Self-Referencing Entity

```mermaid
erDiagram
    EMPLOYEE ||--o{ EMPLOYEE : manages
```

**Expected AST:** Relationship where `from` and `to` are both `"EMPLOYEE"`.
**Expected Diagnostics:** None

---

#### TC-ER-10: Error Recovery — Malformed Cardinality

```mermaid
erDiagram
    A |{--}| B : invalid
    C ||--o{ D : valid
```

**Expected AST:** Second relationship parsed successfully. First line skipped.
**Expected Diagnostics:** `[syntaxError: "Invalid cardinality marker at line 2"]`

---

#### TC-ER-11: Entity with No Attributes

```mermaid
erDiagram
    SIMPLE_ENTITY
```

**Expected AST:** Entity `SIMPLE_ENTITY` with empty attributes array.
**Expected Diagnostics:** None

---

#### TC-ER-12: Empty ER Diagram

```mermaid
erDiagram
```

**Expected AST:** `ERDiagram(entities: [], relationships: [])`.
**Expected Diagnostics:** None

---

#### TC-ER-13: Missing Relationship Label

```mermaid
erDiagram
    A ||--o{ B :
```

**Expected AST:** Relationship with empty label.
**Expected Diagnostics:** `[warning: "Missing relationship label at line 2"]`

---

