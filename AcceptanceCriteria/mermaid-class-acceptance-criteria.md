# Mermaid Class Diagram Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 8. Class Diagram Parsing

### 8.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `ClassDiagramAST` | `direction: Direction?`, `classes: [ClassDefinition]`, `relationships: [ClassRelationship]`, `namespaces: [Namespace]`, `notes: [ClassNote]`, `styleDefinitions: [StyleDefinition]`, `inlineStyles: [InlineStyle]`, `classApplications: [ClassApplication]`, `clickActions: [ClickAction]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `ClassDefinition` | `id: String`, `label: String?`, `generic: Generic?`, `members: [ClassMember]`, `annotations: [ClassAnnotation]`, `styleClasses: [String]`, `range: SourceRange` | Class declaration |
| `ClassMember` | `visibility: Visibility?`, `name: String`, `type: String?`, `parameters: [MethodParameter]?`, `returnType: String?`, `classifier: MemberClassifier`, `isMethod: Bool`, `range: SourceRange` | Class member (attribute or method) |
| `Visibility` | enum: `.public` (+), `.private` (-), `.protected` (#), `.packageInternal` (~) | Access level |
| `MemberClassifier` | enum: `.none`, `.abstract` (*), `.static` ($) | Method/field classifier |
| `MethodParameter` | `name: String?`, `type: String` | Method parameter |
| `ClassRelationship` | `from: String`, `to: String`, `type: RelationshipType`, `direction: RelationshipDirection`, `startMarker: ClassRelationshipMarker`, `endMarker: ClassRelationshipMarker`, `isDashed: Bool`, `label: String?`, `fromCardinality: String?`, `toCardinality: String?`, `range: SourceRange` | Relationship between classes |
| `RelationshipType` | enum: `.inheritance`, `.composition`, `.aggregation`, `.association`, `.link`, `.dependency`, `.realization`, `.dashedLink`, `.lollipop` | Relationship kind |
| `RelationshipDirection` | enum: `.leftToRight`, `.rightToLeft`, `.bidirectional` | Arrow direction |
| `ClassRelationshipMarker` | enum: `.none`, `.arrow`, `.hollowTriangle`, `.filledDiamond`, `.hollowDiamond`, `.circle` | What a relationship has at one end |
| `Namespace` | `name: String`, `classes: [ClassDefinition]`, `range: SourceRange` | Namespace grouping |
| `ClassAnnotation` | `text: String`, `range: SourceRange` | UML annotation (e.g., `<<interface>>`) |
| `ClassNote` | `text: MermaidLabel`, `forClass: String?`, `range: SourceRange` | Note annotation |
| `Generic` | `baseType: String`, `typeParameter: String` | Generic type representation |

| ID | Criteria |
|----|----------|
| CP-01 | The class diagram parser produces a `ClassDiagramAST` root node containing all parsed classes, relationships, namespaces, notes, styles, and metadata |
| CP-02 | All class diagram AST types conform to `Sendable`, `Equatable`, and `Codable` |
| CP-03 | Every AST node carries a `range` |

### 8.2 Class Declaration Parsing

| ID | Criteria |
|----|----------|
| CP-04 | `class ClassName` explicitly declares a class with no members |
| CP-05 | `class ClassName["Display Label"]` declares a class with a display label different from its ID |
| CP-06 | Classes are implicitly declared when they appear in a relationship statement; the class is added with no members and default label |
| CP-07 | Members can be defined using curly-brace block syntax: `class ClassName { +String name \n +getName() String }` |
| CP-08 | Members can be defined using colon syntax (one at a time): `ClassName : +String name` |
| CP-09 | Both block and colon syntaxes can be used for the same class; members from all sources are merged |
| CP-10 | If a class is declared explicitly and also appears in a relationship, the explicit declaration (with any members/annotations) takes precedence |
| CP-65 | `classes` lists each class once, in the order of their first use in the text, with everything that the text says about it. The `range` is that of the first `class` statement, or else of the first use |
| CP-66 | A class body without its `}` reaches to the end of the input, with an `unclosedBlock` error (see EH-37) |

#### Class Declaration Edge Cases

| ID | Criteria |
|----|----------|
| CP-11 | Class name containing only underscores or hyphens: valid identifier per lexer rules |
| CP-64 | A class name reaches up to a blank, a bracket, a `:` or an arrow, and may have digits, dots and hyphens: `1`, `a.b`, `a-b`. Keywords such as `end` are class names too, where the text expects one. Between backticks a name can be any text on one line: `` `Animal class!` `` |
| CP-12 | Class with generics: `class List~int~` — the `~int~` is parsed as a generic type parameter; the AST stores `id: "List"` with a `Generic` field `{baseType: "List", typeParameter: "int"}`. The type reaches to the last `~` in front of a `{`, a `:`, a quoted text, an arrow or the end of the statement, so it can have brackets and other types in it (`List~int[]~`, `Map~K, List~V~~`). A relationship, a note or an annotation can name the class like this too |
| CP-12a | `ClassDefinition.generic` field — `class List~T~` produces `ClassDefinition(id: "List", generic: Generic(baseType: "List", typeParameter: "T"))` |
| CP-13 | Empty class body: `class Foo { }` is valid; produces a class with zero members |
| CP-14 | Class with only methods: all lines containing `()` are parsed as methods |
| CP-15 | Class with only attributes: lines without `()` are parsed as attributes |
| CP-16 | Class body with blank lines: blank lines within `{ ... }` are ignored |

### 8.3 Member Parsing

| ID | Criteria |
|----|----------|
| CP-17 | A member line containing `()` (parentheses) is classified as a method (`isMethod: true`); all other member lines are attributes (`isMethod: false`) |
| CP-18 | Visibility prefixes are parsed from the first character: `+` → `.public`, `-` → `.private`, `#` → `.protected`, `~` → `.packageInternal`. A `#` is a sign in front of any name, also in `#deposit()`, where `#de` could be a colour |
| CP-19 | If no visibility prefix is present, `visibility` is `nil` (unspecified) |
| CP-20 | Method parameters are parsed from the content between `(` and `)`: `+doSomething(String name, int count)` produces two `MethodParameter` entries |
| CP-21 | Return type is parsed from content after the closing `)`: `+getName() String` has return type `"String"`, and so has `+getName(): String` |
| CP-22 | Classifier suffix `*` marks the member as abstract (`classifier: .abstract`); rendered in italic by consumers |
| CP-23 | Classifier suffix `$` marks the member as static (`classifier: .static`); rendered underlined by consumers |
| CP-24 | Generic types in members use tilde syntax: `List~int~` is parsed as `"List<int>"` in the type string |
| CP-25 | Nested generics: `Map~String, List~int~~` is parsed as `"Map<String, List<int>>"`. A blank inside of `<…>` does not separate a type from a name |

#### Member Parsing Edge Cases

| ID | Criteria |
|----|----------|
| CP-26 | Method with no parameters: `+doSomething()` — parameters list is empty, `isMethod: true` |
| CP-27 | Method with complex parameters: `+method(List~int~ param)` — the generic type is resolved within the parameter |
| CP-28 | Member name containing special characters: the parser accepts the member text as a raw string if it doesn't match standard member syntax |
| CP-29 | Both `*` and `$` on a member: `+method()$ *` — both classifiers are applied; the parser stores the last or combines them (define precedence: `abstract` wins if both present, or store as compound) |
| CP-30 | Member line with only whitespace inside a class body: ignored (no AST node produced). A line without a name, such as `+`, `*` or `+(int a) int`, is no member either; it is reported as EH-11 says |
| CP-31 | Member with no visibility prefix and no type: `memberName` — parsed as attribute with `visibility: nil`, `type: nil`, `name: "memberName"` |

### 8.4 Relationship Parsing

| ID | Criteria |
|----|----------|
| CP-32 | All 9 relationship arrow types are recognized in both left-to-right and right-to-left directions |
| CP-33 | `classA <\|-- classB` is parsed as inheritance from `classB` to `classA` (direction `.rightToLeft`) |
| CP-34 | `classA --\|> classB` is parsed as inheritance from `classA` to `classB` (direction `.leftToRight`) |
| CP-35 | Bidirectional syntax: `classA <\|--\|> classB` is parsed with `direction: .bidirectional` |
| CP-36 | Relationship labels: `classA --> classB : uses` — the label `"uses"` is parsed from the text after the colon |
| CP-37 | Cardinality: `Customer "1" --> "*" Order : places` — `fromCardinality: "1"`, `toCardinality: "*"` are parsed from quoted strings before and after the arrow |
| CP-38 | Lollipop interface: `bar ()-- foo` is parsed as a lollipop relationship with type `.lollipop` |
| CP-39 | Lollipop interface (reverse): `foo --() bar` is parsed as lollipop with reversed direction |
| CP-63 | In front of `--` or `..` can stand `<\|`, `<`, `*`, `o`, `()` or nothing, and behind it `\|>`, `>`, `*`, `o`, `()` or nothing, in any combination. `startMarker`, `endMarker` and `isDashed` say what the text has. `type` follows from the most telling of the two markers, in the order triangle, filled diamond, hollow diamond, circle, arrow, and `direction` from the end that has it: `*-->` is a composition with `.rightToLeft`. An `o` directly in front of a letter or digit belongs to the name: `A --order` |

#### Relationship Type Arrow Mapping

| Arrow Syntax | Relationship Type | Line | End Marker |
|---|---|---|---|
| `<\|--` / `--\|>` | `.inheritance` | Solid | Hollow triangle |
| `*--` / `--*` | `.composition` | Solid | Filled diamond |
| `o--` / `--o` | `.aggregation` | Solid | Hollow diamond |
| `-->` / `<--` | `.association` | Solid | Arrow |
| `--` | `.link` | Solid | None |
| `..>` / `<..` | `.dependency` | Dashed | Arrow |
| `..\|>` / `<\|..` | `.realization` | Dashed | Hollow triangle |
| `..` | `.dashedLink` | Dashed | None |
| `()--` / `--()` | `.lollipop` | Solid | Circle |

#### Relationship Edge Cases

| ID | Criteria |
|----|----------|
| CP-40 | Self-referencing relationship: `ClassA --> ClassA : recursive` is valid; `from` and `to` are the same |
| CP-41 | Cardinality strings containing special characters: `"0..*"`, `"1..n"` are parsed as-is |
| CP-42 | Relationship label containing `--` or `..`: `classA --> classB : has--link` — the label is text after the colon, so `--` is part of the label |
| CP-43 | Multiple relationships between same classes: each produces a separate `ClassRelationship` AST node |
| CP-44 | Relationship referencing undeclared class: implicitly declares the class with no members |
| CP-45 | Relationship arrow with a missing class: `-->` alone, `A -->` and `--> B` produce a `syntaxError` diagnostic that covers the statement, and no class |

### 8.5 Namespace Parsing

| ID | Criteria |
|----|----------|
| CP-46 | `namespace NamespaceName { ... }` is parsed into a `Namespace` AST node containing the classes declared within, and those that a relationship in it names first. The closing `}` may follow a statement on the same line, except after a label, which reaches to the end of the line |
| CP-47 | Classes within a namespace are children of the `Namespace` node and also appear in the root `classes` array, both times with everything that the text says about them. Several blocks with one name are one namespace |
| CP-48 | Empty namespace: `namespace Empty { }` is valid; produces a namespace with no classes |
| CP-49 | Unclosed namespace block: implicitly closed at end of input with a `syntaxError` diagnostic |
| CP-62 | Nested namespaces: parsed correctly without nesting depth limit. The inner one comes first in `namespaces`, and the outer one has its classes too. A namespace nested too deeply for the 384 KB of stack a parse may use is skipped with one `depthLimitExceeded` error |

### 8.6 Annotation Parsing

| ID | Criteria |
|----|----------|
| CP-50 | `<<interface>>` annotation is parsed as a `ClassAnnotation` with text `"interface"` |
| CP-51 | `<<Abstract>>` annotation is parsed with text `"Abstract"` (case-preserved) |
| CP-52 | `<<Enumeration>>` annotation is parsed with text `"Enumeration"` |
| CP-53 | Custom annotations are accepted: `<<CustomAnnotation>>` produces `ClassAnnotation` with text `"CustomAnnotation"` |
| CP-54 | Annotations are associated with the class named behind them (`<<interface>> Shape`), the class declared on the next line or the class currently being defined. `Shape : <<interface>>` works too |
| CP-54a | Orphaned class annotation (no following class declaration) produces a `.warning` diagnostic ("Annotation has no associated class") and is discarded from the AST |

### 8.7 Note Parsing (Class Diagram)

| ID | Criteria |
|----|----------|
| CP-55 | `note "Note text"` creates a general note not associated with a specific class |
| CP-56 | `note for ClassName "Note text"` creates a note associated with the specified class |
| CP-57 | `\n` within note text is parsed as a line break marker |
| CP-58 | Note referencing an undeclared class: the class is implicitly declared. A note without a text is reported as EH-11 says |

### 8.8 Styling and Interaction (Class Diagram)

| ID | Criteria |
|----|----------|
| CP-59 | `classDef` and `style` statements follow the same parsing rules as flowchart (see GP-27, GP-28) |
| CP-60 | `:::` applies style classes to class nodes, same as flowchart (see GP-30), also where a relationship names the class |
| CP-61 | `click` statements follow the same parsing rules as flowchart (see GP-33, GP-34, GP-35) |

---


### 19.3 Class Diagram Test Cases

#### TC-CD-01: Minimal Class Diagram

```mermaid
classDiagram
    class Animal
```

**Expected AST:** One class: `ClassDefinition(id: "Animal", members: [])`.
**Expected Diagnostics:** None

---

#### TC-CD-02: Full Class with Members

```mermaid
classDiagram
    class BankAccount {
        +String owner
        -int balance
        #String id
        ~String type
        +getBalance() int
        +deposit(int amount)
        -validate()$ void
        +toString()* String
    }
```

**Expected AST:** Class `BankAccount` with 4 attributes and 4 methods. Visibility: public, private, protected, packageInternal. Classifiers: validate is static, toString is abstract.
**Expected Diagnostics:** None

---

#### TC-CD-03: All Relationship Types

```mermaid
classDiagram
    Animal <|-- Dog
    Vehicle *-- Engine
    University o-- Student
    Order --> Product
    Class1 -- Class2
    Shape ..> Renderer
    Interface ..|> Concrete
    Util .. Helper
    Bar ()-- Foo
```

**Expected AST:** 9 relationships with types: inheritance, composition, aggregation, association, link, dependency, realization, dashedLink, lollipop.
**Expected Diagnostics:** None

---

#### TC-CD-04: Cardinality

```mermaid
classDiagram
    Customer "1" --> "*" Order : places
    Order "1" --> "1..*" LineItem : contains
```

**Expected AST:** Two relationships with `fromCardinality` and `toCardinality` strings.
**Expected Diagnostics:** None

---

#### TC-CD-05: Generics with Tilde Syntax

```mermaid
classDiagram
    class List~T~ {
        +add(T item)
        +get(int index) T
    }
    class Map~String, List~int~~ {
        +put(String key, List~int~ value)
    }
```

**Expected AST:** `List` with generic type parameter `T`. `Map` with nested generic `String, List<int>`.
**Expected Diagnostics:** None

---

#### TC-CD-06: Namespace

```mermaid
classDiagram
    namespace com.example {
        class Foo
        class Bar
    }
    Foo --> Bar
```

**Expected AST:** Namespace `"com.example"` containing classes Foo, Bar. Relationship Foo→Bar.
**Expected Diagnostics:** None

---

#### TC-CD-07: Annotations

```mermaid
classDiagram
    class Shape {
        <<interface>>
        +draw() void
    }
    class Color {
        <<Enumeration>>
        RED
        GREEN
        BLUE
    }
```

**Expected AST:** Shape with annotation `"interface"`, Color with annotation `"Enumeration"`.
**Expected Diagnostics:** None

---

#### TC-CD-08: Notes

```mermaid
classDiagram
    class Animal
    note "This is a general note"
    note for Animal "Animals are living things\nThey move"
```

**Expected AST:** One general note, one class-specific note with line break.
**Expected Diagnostics:** None

---

#### TC-CD-09: Bidirectional Relationship

```mermaid
classDiagram
    Dog <|--|> Animal
```

**Expected AST:** Relationship with `direction: .bidirectional`, type `.inheritance`.
**Expected Diagnostics:** None

---

#### TC-CD-10: Lollipop Interface

```mermaid
classDiagram
    bar ()-- foo
    baz --() qux
```

**Expected AST:** Two lollipop relationships with opposite directions.
**Expected Diagnostics:** None

---

#### TC-CD-11: Implicit Class Declaration from Relationship

```mermaid
classDiagram
    Cat --> Mouse : chases
```

**Expected AST:** Two implicitly declared classes (`Cat`, `Mouse`) and one association relationship.
**Expected Diagnostics:** None

---

#### TC-CD-12: Error Recovery — Malformed Member

```mermaid
classDiagram
    class Foo {
        +valid() void
        !!!invalid line!!!
        -alsoValid int
    }
```

**Expected AST:** Class `Foo` with two valid members. Malformed line skipped.
**Expected Diagnostics:** `[syntaxError: "Invalid class member syntax at line 4"]`

---

#### TC-CD-13: Colon Syntax for Members

```mermaid
classDiagram
    Animal : +String name
    Animal : +makeSound() void
```

**Expected AST:** Class `Animal` with one attribute and one method defined via colon syntax.
**Expected Diagnostics:** None

---

#### TC-CD-14: `classDiagram-v2` Declaration

```mermaid
classDiagram-v2
    class Animal
    Animal <|-- Dog
```

**Expected AST:** `ClassDiagramAST` (identical behavior to `classDiagram`). Two classes (`Animal`, `Dog`), one inheritance relationship.
**Expected Diagnostics:** None

---

