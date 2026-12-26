# Mermaid State Diagram Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 9. State Diagram Parsing

### 9.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `StateDiagram` | `version: StateVersion`, `direction: MermaidDirection?`, `states: [StateDefinition]`, `transitions: [StateTransition]`, `notes: [StateNote]`, `styleDefinitions: [StyleDefinition]`, `classApplications: [ClassApplication]`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `StateVersion` | enum: `.v1`, `.v2` | Diagram version |
| `StateDefinition` | `id: String`, `description: String?`, `type: StateType`, `children: [StateDefinition]?`, `transitions: [StateTransition]?`, `concurrentRegions: [ConcurrentRegion]?`, `direction: MermaidDirection?`, `styleClasses: [String]`, `range: SourceRange` | State declaration |
| `StateType` | enum: `.simple`, `.composite`, `.choice`, `.fork`, `.join`, `.start`, `.end` | State kind |
| `StateTransition` | `from: String`, `to: String`, `label: String?`, `range: SourceRange` | Transition arrow |
| `ConcurrentRegion` | `states: [StateDefinition]`, `transitions: [StateTransition]`, `direction: MermaidDirection?`, `range: SourceRange` | Concurrent region |
| `StateNote` | `position: StateNotePosition`, `stateId: String`, `text: String`, `range: SourceRange` | State note |
| `StateNotePosition` | enum: `.rightOf`, `.leftOf` | Note placement |

| ID | Criteria |
|----|----------|
| STP-01 | The state parser produces a `StateDiagram` root node containing all states, transitions, notes, styles, and metadata |
| STP-02 | `stateDiagram-v2` sets `version: .v2`; `stateDiagram` sets `version: .v1` |
| STP-03 | All state diagram AST types conform to `Sendable`, `Equatable`, and `Codable` |
| STP-04 | Every AST node carries a `range` |
| STP-61 | Parsing time scales linearly (see PP-02) for unusual texts too, such as many notes without a state |

### 9.2 State Declaration Parsing

| ID | Criteria |
|----|----------|
| STP-05 | A bare identifier on its own line declares a simple state: `StateId` → `StateDefinition(id: "StateId", type: .simple)` |
| STP-06 | `state "Description text" as stateId` declares a state with a description and explicit ID |
| STP-07 | `stateId : Description text` declares a state with a description using colon syntax |
| STP-08 | `[*]` is parsed as a special state reference representing either the start state or end state, depending on transition direction |
| STP-09 | When `[*]` is the source of a transition (`[*] --> S1`), it represents the start state (`type: .start`) |
| STP-10 | When `[*]` is the target of a transition (`S1 --> [*]`), it represents the end state (`type: .end`) |
| STP-11 | `state stateId <<choice>>` declares a choice pseudo-state (`type: .choice`). Any other text in `<<…>>` is reported as EH-11 says, and so is an annotation on a composite state |
| STP-12 | `state stateId <<fork>>` declares a fork pseudo-state (`type: .fork`) |
| STP-13 | `state stateId <<join>>` declares a join pseudo-state (`type: .join`) |
| STP-14 | States appearing in transitions but not explicitly declared are implicitly declared as simple states |

#### State Declaration Edge Cases

| ID | Criteria |
|----|----------|
| STP-15 | State ID `end`: a name like any other in both versions, because a `}` closes a composite state. Only `end note` is a keyword |
| STP-16 | State ID `state`: when `state` appears followed by a name, `"` or `{`, it is the keyword of a declaration; otherwise, it is a state ID: `state --> a`, `a --> state`, `state : text`, or `state` alone |
| STP-17 | State description containing quotes: `state "He said \"hello\"" as s1` — escaped quotes within the description string |
| STP-18 | Empty description: `state "" as emptyState` is valid; the description is an empty string |
| STP-59 | Each list of states has a state once, at the place of its first use, with everything that the text says about it. Several descriptions become lines of one description, and several bodies of a composite state add up. The `range` is that of the last statement that says more than the name. The diagram, each composite state and each region have a list of their own, so a state that is named in two of them is in both. A composite state is not its own child, also if a transition or a note inside of it names it |
| STP-60 | A state ID reaches up to a blank, a `:`, a bracket or an arrow, and may have digits and signs: `1`, `2.5`, `s.1`, `a/b`, `R&D`. Keywords such as `click` are state IDs too, where the text expects one |

### 9.3 Transition Parsing

| ID | Criteria |
|----|----------|
| STP-19 | Transitions use the `-->` arrow: `s1 --> s2` produces a `StateTransition(from: "s1", to: "s2")` |
| STP-20 | Transition labels follow a colon: `s1 --> s2 : On event` produces a transition with label `"On event"`. The label ends at the line break or at a `;` (GP-08), but not at the `;` of an entity code such as `#9829;` |
| STP-21 | `[*] --> s1` produces a transition from the start state to `s1` |
| STP-22 | `s1 --> [*]` produces a transition from `s1` to the end state |

#### Transition Edge Cases

| ID | Criteria |
|----|----------|
| STP-23 | `[*] --> [*]`: valid (start to end); produces a `semanticError` error ("Direct transition from start to end") and sets isValid = false, but the transition is accepted in the AST |
| STP-24 | Transition label containing `-->`: `s1 --> s2 : Use --> arrows` — the label is all text after the first colon; `-->` within is part of the label |
| STP-25 | Cross-composite transition: a transition between inner states of different composite states (e.g., `comp1.inner --> comp2.inner`) is not supported; the parser produces a `semanticError` diagnostic |
| STP-26 | Transition with no target: `s1 -->` at end of line produces a `syntaxError` diagnostic |

### 9.4 Composite State Parsing

| ID | Criteria |
|----|----------|
| STP-27 | `state CompositeId { ... }` declares a composite state containing child states and transitions. The closing `}` may follow a statement on the same line, except after a label, which reaches to the end of the line |
| STP-28 | The composite state body is parsed recursively using the same state parser rules |
| STP-29 | Child states and transitions within the composite are stored in the composite's `children` and `transitions` fields |
| STP-30 | Composite states are nestable to arbitrary depth |
| STP-31 | A `direction` statement within a composite overrides the parent's direction for that composite only. It is stored in `StateDefinition.direction`, for a region in `ConcurrentRegion.direction` |

#### Composite State Edge Cases

| ID | Criteria |
|----|----------|
| STP-32 | Missing closing `}`: the parser implicitly closes the composite at end of input, emits a `syntaxError` diagnostic, and produces a best-effort AST |
| STP-33 | Empty composite: `state Empty { }` is valid; produces a composite with no children |
| STP-34 | Composite containing only transitions and no explicit state declarations: states referenced in transitions are implicitly declared as children |
| STP-35 | Deeply nested composites (5+ levels): parsed correctly without depth limit. A block nested too deeply for the 384 KB of stack a parse may use is skipped with one `depthLimitExceeded` error |
| STP-36 | Composite state with `[*]` inside: `state Comp { [*] --> Inner \n Inner --> [*] }` — start/end markers are scoped to the composite |

#### Transition Scoping

| ID | Criteria |
|----|----------|
| STP-56 | `StateDiagram.transitions` contains ONLY root-level transitions (those not inside any composite state body). Transitions inside composite states are stored in the respective `StateDefinition.transitions` field of the composite |
| STP-57 | `StateDefinition.transitions` for a composite state contains the transitions declared directly within that composite's `{ ... }` body, including transitions between the composite's child states |
| STP-58 | This scoping matches Mermaid.js behavior, where each composite state maintains its own document with a local `relations` array. A transition never appears in both the root `transitions` and a composite's `transitions` |

### 9.5 Concurrent Region Parsing

| ID | Criteria |
|----|----------|
| STP-37 | Within a composite state body, `--` on its own line separates concurrent (orthogonal) regions. A comment, `;` or `}` may follow it. Braces and `--` inside labels and notes do not count |
| STP-38 | Each region between `--` separators is parsed as an independent sub-diagram with its own states and transitions |
| STP-39 | The resulting `ConcurrentRegion` AST nodes are stored in the parent composite's `concurrentRegions` field |

#### Concurrent Region Edge Cases

| ID | Criteria |
|----|----------|
| STP-40 | `--` at the very start of a composite body: the first region is empty; produces a `warning` diagnostic |
| STP-41 | `--` at the very end of a composite body (before `}`): the last region is empty; produces a `warning` diagnostic |
| STP-42 | Multiple consecutive `--` separators: each pair creates an empty region between them; produces `warning` diagnostics |
| STP-43 | `--` outside a composite state context: in state diagram context, `--` is not a valid transition arrow; produces a `syntaxError` diagnostic |
| STP-44 | Distinguishing `--` from edge syntax: in state diagram mode, the lexer produces `kwConcurrentSeparator` only inside composite `{}` blocks; outside, `--` is not a valid state diagram token and produces a diagnostic |

### 9.6 Note Parsing (State Diagram)

| ID | Criteria |
|----|----------|
| STP-45 | `note right of stateId : text` is parsed into a `StateNote` with single-line content. `StateDiagram.notes` also holds the notes inside composite states |
| STP-46 | `note left of stateId : text` is parsed similarly with position `.leftOf`. Other positions do not exist; a note with one is reported as EH-11 says |
| STP-47 | Multi-line notes: `note right of stateId \n line1 \n line2 \n end note` — all lines between `note` and `end note` are concatenated as the note content |
| STP-48 | `end note` terminates a multi-line note block; it is recognized as a two-word keyword. A comment, `;` or `}` may follow it. Without it the note ends with the input and produces an `unclosedBlock` error |

#### Note Edge Cases

| ID | Criteria |
|----|----------|
| STP-49 | `end note` without matching `note`: produces a `syntaxError` diagnostic; the tokens are skipped |
| STP-50 | Note body containing the text `end note` as content: in multi-line note mode, `end note` on its own line always terminates the note; to include the literal text, it would need to be on a line with other content |
| STP-51 | Note referencing nonexistent state: the state is implicitly declared, in the list of the diagram, composite state or region that the note is in |

### 9.7 Styling (State Diagram)

| ID | Criteria |
|----|----------|
| STP-52 | `classDef` and `class` statements are supported with same syntax as flowchart. Not supported yet: they are reported as EH-11 says |
| STP-53 | `:::` applies styles inline to state references. Not supported yet: it is reported as EH-11 says, and the rest of the statement is read. Blanks may stand before it |
| STP-54 | Known limitation: `classDef` styles cannot be applied to `[*]` start/end markers; the parser accepts the syntax but emits a `warning` diagnostic |
| STP-55 | Known limitation: `classDef` styles cannot be applied to states within composite states from outside the composite; the parser emits a `warning` diagnostic |

---


### 9.8 State Diagram Test Cases

#### TC-ST-01: Minimal State Diagram

```mermaid
stateDiagram-v2
    [*] --> Active
    Active --> [*]
```

**Expected AST:** `StateDiagram(version: .v2)`. States: `[* (start), Active (simple), * (end)]`. Transitions: `[*→Active, Active→*]`.
**Expected Diagnostics:** None

---

#### TC-ST-02: State with Descriptions

```mermaid
stateDiagram-v2
    state "Waiting for input" as waiting
    processing : Processing data
    waiting --> processing
```

**Expected AST:** `waiting(description: "Waiting for input")`, `processing(description: "Processing data")`. One transition.
**Expected Diagnostics:** None

---

#### TC-ST-03: Composite States (Nested)

```mermaid
stateDiagram-v2
    state Outer {
        state Inner {
            A --> B
        }
        Inner --> C
    }
```

**Expected AST:** Composite `Outer` containing composite `Inner` (with states A, B and edge A→B) and state C. Transition Inner→C.
**Expected Diagnostics:** None

---

#### TC-ST-04: Concurrent Regions

```mermaid
stateDiagram-v2
    state Parallel {
        [*] --> A
        A --> B
        --
        [*] --> C
        C --> D
    }
```

**Expected AST:** Composite `Parallel` with two `ConcurrentRegion` nodes. Region 1: states A, B. Region 2: states C, D.
**Expected Diagnostics:** None

---

#### TC-ST-05: Choice Pseudo-State

```mermaid
stateDiagram-v2
    state check <<choice>>
    [*] --> check
    check --> Active : Yes
    check --> Inactive : No
```

**Expected AST:** State `check` with `type: .choice`. Three transitions.
**Expected Diagnostics:** None

---

#### TC-ST-06: Fork and Join Pseudo-States

```mermaid
stateDiagram-v2
    state fork1 <<fork>>
    state join1 <<join>>
    [*] --> fork1
    fork1 --> A
    fork1 --> B
    A --> join1
    B --> join1
    join1 --> [*]
```

**Expected AST:** `fork1(type: .fork)`, `join1(type: .join)`. Six transitions.
**Expected Diagnostics:** None

---

#### TC-ST-07: Notes

```mermaid
stateDiagram-v2
    Active : System is active
    note right of Active : This is a note
    note left of Active
        Multi-line
        note content
    end note
```

**Expected AST:** Two notes. First: single-line, position `.rightOf`. Second: multi-line, position `.leftOf`.
**Expected Diagnostics:** None

---

#### TC-ST-08: Direction Override in Composite

```mermaid
stateDiagram-v2
    state Horizontal {
        direction LR
        A --> B
        B --> C
    }
```

**Expected AST:** Composite `Horizontal` with `direction: .leftToRight`.
**Expected Diagnostics:** None

---

#### TC-ST-09: v1 Declaration

```mermaid
stateDiagram
    [*] --> Active
```

**Expected AST:** `StateDiagram(version: .v1)`. One transition.
**Expected Diagnostics:** None (v1 is deprecated but supported)

---

#### TC-ST-10: Transition Labels

```mermaid
stateDiagram-v2
    Idle --> Processing : Start job
    Processing --> Complete : Job done
```

**Expected AST:** Two transitions with labels `"Start job"` and `"Job done"`.
**Expected Diagnostics:** None

---

#### TC-ST-11: Error Recovery — Unclosed Composite

```mermaid
stateDiagram-v2
    state Missing {
        A --> B
```

**Expected AST:** Composite `Missing` with children A, B and edge A→B. Implicitly closed.
**Expected Diagnostics:** `[syntaxError: "Unclosed composite state 'Missing' started at line 2; implicitly closed at end of input"]`

---

#### TC-ST-12: `--` Ambiguity

```mermaid
stateDiagram-v2
    state Comp {
        A --> B
        --
        C --> D
    }
```

**Expected AST:** Two concurrent regions within `Comp`. `--` is correctly parsed as concurrent separator, not as edge syntax.
**Expected Diagnostics:** None

---

#### TC-ST-13: Start to End Direct

```mermaid
stateDiagram-v2
    [*] --> [*]
```

**Expected AST:** One transition from start to end.
**Expected Diagnostics:** `[error(semanticError): "Direct transition from start to end state"]`

---

#### TC-ST-14: Transition Scoping in Composites

```mermaid
stateDiagram-v2
    [*] --> A
    A --> B
    state A {
        [*] --> Inner1
        Inner1 --> Inner2
    }
```

**Expected AST:** `StateDiagram.transitions: [[*]→A, A→B]` (root-level only). `StateDefinition("A").transitions: [[*]→Inner1, Inner1→Inner2]` (scoped to composite). Composite `A` has type `.composite`.
**Expected Diagnostics:** None

---

