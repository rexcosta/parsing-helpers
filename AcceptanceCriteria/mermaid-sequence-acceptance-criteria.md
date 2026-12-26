# Mermaid Sequence Diagram Parser — Acceptance Criteria

**Depends on:** mermaid-core-acceptance-criteria.md (shared lexer, error handling, styling types, frontmatter)

---

## 7. Sequence Diagram Parsing

### 7.1 AST Types

| AST Type | Fields | Purpose |
|---|---|---|
| `SequenceDiagram` | `participants: [SequenceParticipant]`, `messages: [SequenceMessage]`, `blocks: [SequenceBlock]`, `notes: [SequenceNote]`, `activationSpans: [ActivationSpan]`, `boxes: [BoxGroup]`, `links: [ActorLink]`, `autonumbers: [MermaidAutonumber]`, `title: String?`, `accessibilityTitle: String?`, `accessibilityDescription: String?`, `frontmatter: FrontmatterConfig?`, `directives: [Directive]`, `range: SourceRange` | Root AST node |
| `SequenceParticipant` | `name: String`, `alias: String?`, `participantType: ParticipantType`, `isCreated: Bool`, `isDestroyed: Bool`, `createdAtMessage: Int?`, `destroyedAtMessage: Int?`, `range: SourceRange` | Participant/actor declaration |
| `ParticipantType` | enum: `.participant`, `.actor`, `.boundary`, `.control`, `.entity`, `.database`, `.collections`, `.queue` | Participant visual type |
| `SequenceMessage` | `from: String`, `to: String`, `arrowType: SequenceArrowType`, `text: MermaidLabel`, `activateTarget: Bool`, `deactivateSource: Bool`, `range: SourceRange` | Message between participants. `+` activates **target**; `-` deactivates **source** (per jison) |
| `SequenceArrowType` | enum: `.solid`, `.dotted`, `.solidArrow`, `.dottedArrow`, `.solidCross`, `.dottedCross`, `.solidOpen`, `.dottedOpen`, `.solidBidirectional`, `.dottedBidirectional` | Line and end of an arrow in one (see the mapping in 7.3) |
| `SequenceBlock` | `kind: SequenceBlockKind`, `label: String?`, `messages: [SequenceMessage]`, `blocks: [SequenceBlock]?`, `alternatives: [SequenceBlock]?`, `range: SourceRange` | Control flow fragment or background rectangle. The block itself is its first section, and `alternatives` has the further ones |
| `SequenceBlockKind` | enum: `.loop`, `.alt`, `.opt`, `.par`, `.critical`, `.break`, `.rect` | Fragment type |
| `ControlFlowSection` | `label: MermaidLabel?`, `elements: [SequenceElement]` | Section within fragment (single polymorphic array preserves interleaving order) |
| `SequenceNote` | `position: NotePosition`, `participants: [String]`, `text: MermaidLabel`, `range: SourceRange` | Note annotation |
| `NotePosition` | enum: `.rightOf`, `.leftOf`, `.over` | Note placement |
| `ActivationSpan` | `participant: String`, `isStart: Bool`, `range: SourceRange` | An `activate` or a `deactivate` statement |
| `BoxGroup` | `name: MermaidLabel?`, `color: String?`, `participants: [String]`, `range: SourceRange` | Participant grouping |
| `ActorLink` | `actor: String`, `entries: [LinkEntry]`, `range: SourceRange` | Actor URL links |
| `LinkEntry` | `label: String`, `url: String` | Single link entry |
| `SequenceElement` | enum: `.message(SequenceMessage)`, `.note(SequenceNote)`, `.block(SequenceBlock)`, `.activation(String, Bool)` | Polymorphic child element |

| ID | Criteria |
|----|----------|
| SP-01 | The sequence parser produces a `SequenceDiagram` root node containing participants in order of first appearance, all messages, blocks, notes, and metadata |
| SP-02 | All sequence AST types conform to `Sendable`, `Equatable`, and `Codable` |
| SP-03 | Every AST node carries a `range` indicating its exact position in the source text |

### 7.2 Participant Parsing

| ID | Criteria |
|----|----------|
| SP-04 | Participants are implicitly declared on their first appearance in a message; they are added to the `participants` array in order of first appearance |
| SP-05 | `participant Alice` explicitly declares a participant of type `.participant` |
| SP-06 | `actor Bob` explicitly declares a participant of type `.actor` |
| SP-07 | Participant type keywords (`boundary`, `control`, `entity`, `database`, `collections`, `queue`) declare participants of the corresponding `ParticipantType` |
| SP-08 | `participant A as Alice` declares participant with ID `A` and alias `Alice` |
| SP-09 | JSON-style participant config `participant A {"type": "actor", "alias": "Alice"}` is parsed; the `type` and `alias` fields are extracted |
| SP-10 | When both inline JSON `alias` and external `as` alias are present, the `as` alias takes precedence |
| SP-11 | Explicit `participant`/`actor` declarations set the participant's order; if mixed with implicit declarations, explicit ones maintain their declared position. A declaration after the first use adds its alias and type and keeps the place of that first use |
| SP-12 | `create participant Alice` sets `isCreated: true` on the participant and records the message index at which creation occurs |
| SP-13 | `destroy Bob` sets `isDestroyed: true` and records the destruction message index; an X marker is implied at that point |

#### Participant Parsing Edge Cases

| ID | Criteria |
|----|----------|
| SP-14 | A participant name goes up to an arrow, a colon, a comma or the end of the statement, as in Mermaid. So it can contain spaces and signs: `Web Browser->>api.example.com: go`. Quotes around the whole name are not part of it |
| SP-15 | Participant name matching a keyword (`Note`, `loop`, `end`, `alt`): treated as a participant name in a declaration, and before and after an arrow. A keyword that takes a text (`loop`, `else`, `title`, …) is a name only if the arrow follows it at once: `loop->>B: x` is a message, and `loop A->>B fails` is a loop. An alias can contain an arrow too |
| SP-16 | Duplicate `participant` declarations for the same ID: second declaration is ignored; a `duplicateParticipant` warning is emitted |
| SP-17 | `destroy` for an undeclared participant: the parser implicitly declares the participant, marks it destroyed, and emits a `warning` diagnostic |
| SP-18 | `create` for an already-existing participant: the parser emits a `semanticError` diagnostic ("Participant '<id>' already exists before 'create' directive") |
| SP-19 | Participant with empty alias `participant A as ""`: valid; the alias is an empty string |

### 7.3 Message Parsing

| ID | Criteria |
|----|----------|
| SP-20 | A message statement has the form: `<from> <arrow> <to> : <text>` |
| SP-21 | The `from` and `to` fields are participant IDs; if not previously declared, they are implicitly declared |
| SP-22 | The arrow token determines the `SequenceArrowType` of the message, which stands for its line, end marker and direction |
| SP-23 | Message text follows the first colon (`:`) on the line; all remaining text to end of line is the message content |
| SP-24 | `<br>` and `<br/>` in message text are parsed as line break markers in the `MermaidLabel` structure |
| SP-25 | `()` beside an arrow, as in `Alice->>()John` and `Alice()->>John`, is no part of the name. Mermaid ends the line on the lifeline itself there. This is not supported yet: a warning names the `()`. A participant that is there already can have such a name: `participant main()` |

#### Arrow Type Mapping

| Arrow Token | `SequenceArrowType` | Line Style | End Marker | Direction |
|---|---|---|---|---|
| `->` | `.solid` | solid | none | forward |
| `-->` | `.dotted` | dotted | none | forward |
| `->>` | `.solidArrow` | solid | filled arrow | forward |
| `-->>` | `.dottedArrow` | dotted | filled arrow | forward |
| `<<->>` | `.solidBidirectional` | solid | filled arrow | both |
| `<<-->>` | `.dottedBidirectional` | dotted | filled arrow | both |
| `-x` | `.solidCross` | solid | cross | forward |
| `--x` | `.dottedCross` | dotted | cross | forward |
| `-)` | `.solidOpen` | solid | open arrow | forward |
| `--)` | `.dottedOpen` | dotted | open arrow | forward |

Half-arrow mapping. `SequenceArrowType` has no cases for these yet (SP-27):

| Arrow Token | Line Style | End Marker | Direction |
|---|---|---|---|
| `-\|\` | solid | halfArrowTop | forward |
| `--\|\` | dotted | halfArrowTop | forward |
| `-\|/` | solid | halfArrowBottom | forward |
| `--\|/` | dotted | halfArrowBottom | forward |
| `/\|-` | solid | halfArrowTop | reverse |
| `/\|--` | dotted | halfArrowTop | reverse |
| `\\|-` | solid | halfArrowBottom | reverse |
| `\\|--` | dotted | halfArrowBottom | reverse |
| `-\` | solid | stickTop | forward |
| `--\` | dotted | stickTop | forward |
| `-//` | solid | stickBottom | forward |
| `--//` | dotted | stickBottom | forward |
| `//-` | solid | stickTop | reverse |
| `//--` | dotted | stickTop | reverse |
| `\\-` | solid | stickBottom | reverse |
| `\\--` | dotted | stickBottom | reverse |

| ID | Criteria |
|----|----------|
| SP-26 | All 10 standard arrow types are correctly mapped to their `SequenceArrowType` |
| SP-27 | All 16 half-arrow types are correctly mapped to their `SequenceArrowType`. Note: Half-arrow tokens are deferred to P2; in P1 they emit `.unknown` tokens, and the message is left out with a warning (see AC-GAP-010) |
| SP-28 | Unrecognized arrow syntax produces a `syntaxError` diagnostic; the parser falls back to solid/none/forward. This is an arrow with more signs than Mermaid allows (`->>>`, `--->`, `<->`), and in a statement with a colon also other signs that begin with `<` or end with `>` (`=>`, `<--`, `~>`) |

#### Message Parsing Edge Cases

| ID | Criteria |
|----|----------|
| SP-29 | Empty message text: `Alice->>Bob:` (colon with nothing after) is valid; the message label is empty |
| SP-30 | Message text containing colons: `Alice->>Bob: Time is 12:30` — only the first colon is the delimiter; `Time is 12:30` is the message text |
| SP-31 | Message text containing arrow-like characters: `Alice->>Bob: Use --> for arrows` — the text after the first colon is not parsed for arrows |
| SP-32 | Self-message: `Alice->>Alice: Self note` is valid; `from` and `to` are the same participant ID |
| SP-33 | Message with activation shorthand: `Alice->>+Bob: Hello` sets `activateTarget: true` (activates the **target** actor Bob); `Alice->>-Bob: Bye` sets `deactivateSource: true` (deactivates the **source** actor Alice — per Mermaid jison grammar, `-` shorthand deactivates the sender, not the receiver) |
| SP-34 | Message referencing undeclared participant: the participant is implicitly declared at the position of first appearance |

### 7.4 Activation Parsing

| ID | Criteria |
|----|----------|
| SP-35 | `activate Alice` creates an activation start marker at the current message position: an `ActivationSpan` with `isStart: true`. Its `range` gives the place |
| SP-36 | `deactivate Alice` creates an activation end marker at the current message position: an `ActivationSpan` with `isStart: false` |
| SP-37 | Shorthand `+` suffix on target (e.g., `->>+Bob`) is equivalent to `activate Bob` after the message |
| SP-38 | Shorthand `-` suffix on target (e.g., `Alice->>-Bob: Bye`) is equivalent to `deactivate Alice` after the message — the **source** (sender) actor is deactivated, not the target. This matches the Mermaid jison grammar where `-` shorthand uses `$1.actor` (source) for `ACTIVE_END` |
| SP-39 | Multiple concurrent activations on the same actor are stacked; each `activate` pushes, each `deactivate` pops |
| SP-40 | `deactivate` without matching `activate` produces a `semanticError` diagnostic; no activation span is created |
| SP-41 | `activate` without matching `deactivate` at end of diagram: the activation is implicitly closed at the last message; a `warning` diagnostic is emitted |

### 7.5 Control Flow Block Parsing

| ID | Criteria |
|----|----------|
| SP-42 | `loop [label] ... end` is parsed into a `SequenceBlock` with kind `.loop` and a single section containing the enclosed messages |
| SP-43 | `alt [label] ... else [label] ... end` is parsed into a `SequenceBlock` with kind `.alt` and two or more sections (one per `alt`/`else` branch) |
| SP-44 | `opt [label] ... end` is parsed into a `SequenceBlock` with kind `.opt` and a single section |
| SP-45 | `par [label] ... and [label] ... end` is parsed into a `SequenceBlock` with kind `.par` and two or more sections (one per `par`/`and` branch). `par_over` is read as `par` (AC-GAP-014) |
| SP-46 | `critical [label] ... option [label] ... end` is parsed into a `SequenceBlock` with kind `.critical` and sections for the main body and each `option` fallback |
| SP-47 | `break [label] ... end` is parsed into a `SequenceBlock` with kind `.break` and a single section |
| SP-48 | Control flow blocks are nestable to arbitrary depth; the parser recurses to parse inner blocks |
| SP-49 | Messages, notes, and nested blocks within a control flow section are children of that section's AST node. `SequenceBlock.blocks` holds the blocks nested in a block or branch, `alternatives` only its further branches |
| SP-49a | `ControlFlowSection.elements` preserves interleaving order — a loop containing `Alice->>Bob: msg1`, `Note right of Bob: info`, `Bob->>Alice: msg2` produces `elements: [.message(msg1), .note(info), .message(msg2)]` in order |

#### Control Flow Edge Cases

| ID | Criteria |
|----|----------|
| SP-50 | `alt` without `else`: valid; produces a block with a single section |
| SP-51 | `par` without `and`: valid; produces a block with a single section (parallel with one branch) |
| SP-52 | `critical` without `option`: valid; produces a block with only the main body section |
| SP-53 | Empty block body: `loop Check \n end` is valid; the section has no messages |
| SP-54 | Block label containing keywords: `loop end check` — `end` in the label text is part of the label, not the block terminator; the label extends to end of line |
| SP-55 | Unclosed block: `loop Check \n Alice->>Bob: Hi` at end of input — the parser implicitly closes the block, emits a `syntaxError` diagnostic ("Unclosed 'loop' block started at line X"), and produces a best-effort AST |
| SP-56 | `end` matching: each `end` closes the innermost open block; the parser tracks a block stack |
| SP-57 | Deeply nested blocks (10+ levels): parsed correctly without nesting depth limit. A block nested too deeply for the 384 KB of stack a parse may use is skipped with one `depthLimitExceeded` error |

### 7.6 Note Parsing

| ID | Criteria |
|----|----------|
| SP-58 | `Note right of Alice: text` is parsed into a `SequenceNote` with position `.rightOf`, participants `["Alice"]`, and text content. The word `of` can be missing |
| SP-59 | `Note left of Bob: text` is parsed into a `SequenceNote` with position `.leftOf`, participants `["Bob"]`, and text content. The word `of` can be missing |
| SP-60 | `Note over Alice: text` is parsed into a `SequenceNote` with position `.over` and participants `["Alice"]` |
| SP-61 | `Note over Alice,Bob: text` is parsed into a `SequenceNote` with position `.over` and participants `["Alice", "Bob"]` spanning between them |
| SP-62 | Note text supports `<br>` and `<br/>` for line breaks within the label |

#### Note Edge Cases

| ID | Criteria |
|----|----------|
| SP-63 | `Note over` with 3+ actors: `Note over Alice,Bob,Charlie: text` — the parser accepts comma-separated actor lists of any length |
| SP-64 | Note referencing an undeclared participant: the participant is implicitly declared |
| SP-65 | Note text containing `end note`: the text `end note` within a single-line note is part of the content (multi-line note syntax is not used here); only when `Note` begins a multi-line note block does `end note` terminate it |

### 7.7 Autonumber, Links, Rect, and Box Parsing

| ID | Criteria |
|----|----------|
| SP-66 | Each `autonumber` statement adds a `MermaidAutonumber` to the `autonumbers` of the root `SequenceDiagram` node: `autonumber` one with `isEnabled: true, start: nil, step: nil`; `autonumber <start> <step>` one with `isEnabled: true, start: <start>, step: <step>`; `autonumber <start>` (single arg) one with `isEnabled: true, start: <start>, step: nil`; `autonumber off` one with `isEnabled: false, start: nil, step: nil` (per RQ-5). `SequenceDiagram.autonumber` is true if one of them is enabled |
| SP-67 | `link actor: label @ url` is parsed into an `ActorLink` with a single `LinkEntry` |
| SP-68 | `links actor: {"label1": "url1", "label2": "url2"}` is parsed into an `ActorLink` with multiple `LinkEntry` items (JSON object) |
| SP-69 | `rect rgb(200, 150, 255) ... end` is parsed into a `SequenceBlock` with kind `.rect`, the color string as its label, and the enclosed messages and blocks |
| SP-70 | `rect rgba(200, 150, 255, 0.5) ... end` is parsed with rgba color format |
| SP-71 | `box "Group Name" ... end` is parsed into a `BoxGroup` with name label and participant IDs. Not supported yet: a warning names the `box`, and everything up to its `end` counts as if it stood outside |
| SP-72 | `box transparent "Name" ... end` — the color `transparent` is stored; named colors are accepted |
| SP-73 | `box rgb(100,100,100) "Name" ... end` — color comes before name |
| SP-74 | HTML entity codes in message text are preserved: `#amp;`, `#lt;`, `#gt;`, `#quot;`, numeric entities |
| SP-74a | `wrap:` and `nowrap:` in front of the text of a message, a note, a block or an alias are no part of it. They say whether Mermaid breaks a long text into lines, and are not in the AST |

### 7.8 Sequence Numbers

| ID | Criteria |
|----|----------|
| SP-75 | When `autonumber` is active, each message AST node does not carry the number itself; the consumer derives sequence numbers from message order in the AST. Messages without a number count too, as in Mermaid |
| SP-76 | The `autonumber` statements are a property of the diagram, not of a message. Each one counts for the messages behind it: its `range` gives the place |
| SP-76a | `autonumber 10 5` produces `MermaidAutonumber(isEnabled: true, start: 10, step: 5)`: the next message has the number 10, and each further one 5 more. Behind a start without a step, each further one has 1 more |
| SP-77 | `SequenceDiagram.title` stores the value from a `title` statement (e.g., `title My Diagram`) if present. This is distinct from `FrontmatterConfig.title` which comes from YAML frontmatter. The older form `title: My Diagram` gives the same title |

### 7.9 Keywords

| ID | Criteria |
|----|----------|
| SP-78 | Capital letters make no difference in keywords, as in Mermaid: `Loop`, `END`, `note right of A`, `participant A As Alice` |

---


### 19.2 Sequence Diagram Test Cases

#### TC-SD-01: Minimal Sequence Diagram

```mermaid
sequenceDiagram
    Alice->>Bob: Hello
```

**Expected AST:** Participants: `[Alice, Bob]`. Messages: `[Alice→Bob(.solidArrow): "Hello"]`.
**Expected Diagnostics:** None

---

#### TC-SD-02: All Standard Arrow Types

```mermaid
sequenceDiagram
    participant A
    participant B
    A->B: solid open
    A-->B: dotted open
    A->>B: solid filled
    A-->>B: dotted filled
    A<<->>B: bidi solid
    A<<-->>B: bidi dotted
    A-xB: solid cross
    A--xB: dotted cross
    A-)B: solid async
    A--)B: dotted async
```

**Expected AST:** 10 messages, each with the `SequenceArrowType` of its arrow.
**Expected Diagnostics:** None

---

#### TC-SD-03: Participants with Aliases

```mermaid
sequenceDiagram
    participant A as Alice
    actor B as Bob
    A->>B: Hello
```

**Expected AST:** Participant `A(alias: "Alice", participantType: .participant)`, `B(alias: "Bob", participantType: .actor)`.
**Expected Diagnostics:** None

---

#### TC-SD-04: All Participant Types

```mermaid
sequenceDiagram
    participant P
    actor A
    boundary B
    control C
    entity E
    database D
    collections Co
    queue Q
    P->>A: msg
```

**Expected AST:** 8 participants with types: `.participant`, `.actor`, `.boundary`, `.control`, `.entity`, `.database`, `.collections`, `.queue`.
**Expected Diagnostics:** None

---

#### TC-SD-05: Activation Shorthand

```mermaid
sequenceDiagram
    Alice->>+Bob: Request
    Bob-->>-Alice: Response
```

**Expected AST:** Message 1: `activateTarget: true`. Message 2: `deactivateSource: true` (the `-` shorthand deactivates the **source** actor Bob, not the target Alice).
**Expected Diagnostics:** None

---

#### TC-SD-06: Explicit Activations (Stacked)

```mermaid
sequenceDiagram
    activate Alice
    Alice->>Bob: First
    activate Alice
    Alice->>Bob: Second
    deactivate Alice
    deactivate Alice
```

**Expected AST:** Two activation spans on Alice (stacked). Two messages.
**Expected Diagnostics:** None

---

#### TC-SD-07: Nested Control Flow Blocks

```mermaid
sequenceDiagram
    Alice->>Bob: Hello
    alt Option A
        Bob->>Alice: A reply
        opt Maybe
            Alice->>Bob: Follow up
        end
    else Option B
        Bob->>Alice: B reply
    end
```

**Expected AST:** One `alt` block with two sections. First section contains a nested `opt` block.
**Expected Diagnostics:** None

---

#### TC-SD-08: Notes in All Positions

```mermaid
sequenceDiagram
    participant Alice
    participant Bob
    Note right of Alice: Right note
    Note left of Bob: Left note
    Note over Alice: Over one
    Note over Alice,Bob: Over both
```

**Expected AST:** Four notes with positions `.rightOf`, `.leftOf`, `.over`, `.over` and participants `["Alice"]`, `["Bob"]`, `["Alice"]`, `["Alice", "Bob"]`.
**Expected Diagnostics:** None

---

#### TC-SD-09: Autonumber

```mermaid
sequenceDiagram
    autonumber
    Alice->>Bob: First
    Bob->>Alice: Second
```

**Expected AST:** `autonumbers: [MermaidAutonumber(isEnabled: true)]`. Two messages (sequence numbers derived from order).
**Expected Diagnostics:** None

---

#### TC-SD-10: Rect and Box Grouping

```mermaid
sequenceDiagram
    box transparent "Group A"
        participant Alice
        participant Bob
    end
    rect rgb(200, 150, 255)
        Alice->>Bob: Inside rect
    end
```

**Expected AST:** BoxGroup `"Group A"` with color `"transparent"` and participants `["Alice", "Bob"]`. A `SequenceBlock` of kind `.rect` with the label `"rgb(200, 150, 255)"`, containing one message.
**Expected Diagnostics:** None

---

#### TC-SD-11: Create and Destroy

```mermaid
sequenceDiagram
    Alice->>Bob: Hello
    create participant Charlie
    Bob->>Charlie: Create
    Charlie->>Bob: Response
    destroy Charlie
    Charlie->>Bob: Goodbye
```

**Expected AST:** Charlie with `isCreated: true`, `isDestroyed: true`.
**Expected Diagnostics:** None

---

#### TC-SD-12: Self-Message

```mermaid
sequenceDiagram
    Alice->>Alice: Talk to myself
```

**Expected AST:** One message: `from: "Alice"`, `to: "Alice"`.
**Expected Diagnostics:** None

---

#### TC-SD-13: Message with Line Breaks

```mermaid
sequenceDiagram
    Alice->>Bob: Line 1<br>Line 2<br/>Line 3
```

**Expected AST:** Message text as structured label: `[.text("Line 1"), .lineBreak, .text("Line 2"), .lineBreak, .text("Line 3")]`.
**Expected Diagnostics:** None

---

#### TC-SD-14: Error Recovery — Unclosed Loop

```mermaid
sequenceDiagram
    loop Checking
        Alice->>Bob: Check
```

**Expected AST:** Loop block with one message, implicitly closed.
**Expected Diagnostics:** `[syntaxError: "Unclosed 'loop' block started at line 2; implicitly closed at end of input"]`

---

#### TC-SD-15: Links

```mermaid
sequenceDiagram
    participant Alice
    link Alice: Dashboard @ https://dashboard.example.com
```

**Expected AST:** ActorLink for Alice with one LinkEntry `{label: "Dashboard", url: "https://dashboard.example.com"}`.
**Expected Diagnostics:** None

---

#### TC-SD-16: Message Text Containing Colons

```mermaid
sequenceDiagram
    Alice->>Bob: Time is 12:30:00
```

**Expected AST:** Message text: `"Time is 12:30:00"` (only the first colon is the delimiter).
**Expected Diagnostics:** None

---

