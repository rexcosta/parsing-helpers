import ParserCore

/// Token kind enumeration for all Mermaid diagram token types.
///
/// The lexer produces tokens of these kinds. Context-sensitive tokens (arrows, keywords)
/// are resolved based on the active diagram mode. Associated values carry the exact lexeme
/// for variable-content tokens like arrows, identifiers, and strings.
public enum MermaidTokenKind: Sendable, Equatable, Codable {
  // MARK: - Diagram Declaration Keywords

  /// `flowchart` — flowchart diagram declaration.
  case kwFlowchart
  /// `graph` — flowchart alias declaration.
  case kwGraph
  /// `sequenceDiagram` — sequence diagram declaration.
  case kwSequenceDiagram
  /// `classDiagram` — class diagram declaration.
  case kwClassDiagram
  /// `classDiagram-v2` — class diagram v2 declaration.
  case kwClassDiagramV2
  /// `stateDiagram-v2` — state diagram v2 declaration.
  case kwStateDiagramV2
  /// `stateDiagram` — state diagram declaration.
  case kwStateDiagram
  /// `erDiagram` — entity-relationship diagram declaration.
  case kwErDiagram
  /// `gitGraph` — gitgraph diagram declaration.
  case kwGitGraph
  /// `timeline` — timeline diagram declaration.
  case kwTimeline
  /// `gantt` — gantt chart declaration.
  case kwGantt

  // MARK: - Shared Keywords

  /// `end` — block terminator.
  case kwEnd
  /// `direction` — direction statement.
  case kwDirection
  /// `subgraph` — subgraph block (flowchart).
  case kwSubgraph
  /// `style` — inline style statement.
  case kwStyle
  /// `classDef` — style class definition.
  case kwClassDef
  /// `class` — class application (flowchart) or class declaration (class diagram).
  case kwClass
  /// `click` — click interaction.
  case kwClick

  // MARK: - Accessibility Keywords

  /// `accTitle` — accessibility title.
  case kwAccTitle
  /// `accDescr` — accessibility description (single-line).
  case kwAccDescr
  /// `accDescr {` — accessibility description (multi-line open).
  case kwAccDescrMultiline

  // MARK: - Flowchart Keywords

  /// `linkStyle` — edge style statement.
  case kwLinkStyle
  /// `default` — default link style target.
  case kwDefault

  // MARK: - Sequence Diagram Keywords

  case kwParticipant
  case kwActor
  case kwBoundary
  case kwControl
  case kwEntity
  case kwDatabase
  case kwCollections
  case kwQueue
  case kwCreate
  case kwDestroy
  case kwActivate
  case kwDeactivate
  case kwNote
  case kwRightOf
  case kwLeftOf
  case kwOver
  case kwLoop
  case kwAlt
  case kwElse
  case kwOpt
  case kwPar
  case kwAnd
  case kwCritical
  case kwOption
  case kwBreak
  case kwRect
  case kwBox
  case kwAutonumber
  case kwAs
  case kwLink
  case kwLinks

  // MARK: - Class Diagram Keywords

  case kwNamespace

  // MARK: - State Diagram Keywords

  case kwState
  /// `<<choice>>` — choice pseudo-state annotation.
  case kwChoiceAnnotation
  /// `<<fork>>` — fork pseudo-state annotation.
  case kwForkAnnotation
  /// `<<join>>` — join pseudo-state annotation.
  case kwJoinAnnotation
  /// `end note` — multi-line note terminator.
  case kwEndNote
  /// `note` (lowercase) — state diagram note.
  case kwNoteLC
  /// `--` in state diagram composite state context.
  case kwConcurrentSeparator

  // MARK: - Gitgraph Keywords

  case kwCommit
  case kwBranch
  case kwCheckout
  case kwSwitch
  case kwMerge
  case kwCherryPick

  // MARK: - Timeline Keywords

  case kwSection
  case kwTitle

  // MARK: - Gantt Keywords

  case kwDateFormat
  case kwAxisFormat
  case kwTickInterval
  case kwExcludes
  case kwIncludes
  case kwInclusiveEndDates
  case kwTopAxis
  case kwTodayMarker
  case kwWeekday
  case kwWeekend
  case kwAfter
  case kwUntil

  // MARK: - Structural Tokens

  /// `\n`, `\r\n`, or `\r`.
  case newline
  /// `;`.
  case semicolon
  /// `:`.
  case colon
  /// `,`.
  case comma
  /// `|`.
  case pipe
  /// `&`.
  case ampersand
  /// `@`.
  case at
  /// `#`.
  case hash
  /// `~`.
  case tilde
  /// `+`.
  case plus
  /// `-`.
  case minus
  /// `*`.
  case asterisk
  /// `$`.
  case dollar

  // MARK: - Bracket and Delimiter Tokens

  /// `[`.
  case bracketOpen
  /// `]`.
  case bracketClose
  /// `(`.
  case parenOpen
  /// `)`.
  case parenClose
  /// `{`.
  case braceOpen
  /// `}`.
  case braceClose
  /// `[[`.
  case doubleBracketOpen
  /// `]]`.
  case doubleBracketClose
  /// `((`.
  case doubleParenOpen
  /// `))`.
  case doubleParenClose
  /// `(((`.
  case tripleParenOpen
  /// `)))`.
  case tripleParenClose
  /// `[(`.
  case bracketParenOpen
  /// `)]`.
  case bracketParenClose
  /// `([`.
  case parenBracketOpen
  /// `])`.
  case parenBracketClose
  /// `{{`.
  case doubleBraceOpen
  /// `}}`.
  case doubleBraceClose
  /// `>` — asymmetric/flag node start.
  case angleBracketOpen
  /// `[/` — parallelogram start.
  case slashBracketOpen
  /// `/]` — parallelogram end.
  case slashBracketClose
  /// `[\` — parallelogram alt start.
  case backslashBracketOpen
  /// `\]` — parallelogram alt end.
  case backslashBracketClose
  /// `<<` — annotation start (class diagram).
  case chevronOpen
  /// `>>` — annotation end (class diagram).
  case chevronClose
  /// `(-` — ellipse node start.
  case ellipseOpen
  /// `-)` — ellipse node end.
  case ellipseClose

  // MARK: - Flowchart Arrow Tokens

  /// Flowchart arrow token. The associated string is the exact lexeme (e.g., `-->`, `--->`, `-.->`, `==>`, `~~~`).
  case arrow(String)

  // MARK: - Sequence Diagram Arrow Tokens

  case seqArrowSolid           // ->
  case seqArrowDotted          // -->
  case seqArrowSolidFilled     // ->>
  case seqArrowDottedFilled    // -->>
  case seqArrowBidiSolid       // <<->>
  case seqArrowBidiDotted      // <<-->>
  case seqArrowSolidCross      // -x
  case seqArrowDottedCross     // --x
  case seqArrowSolidAsync      // -)
  case seqArrowDottedAsync     // --)

  // MARK: - Class Diagram Arrow Tokens

  case classArrowInherit       // <|--
  case classArrowComposition   // *--
  case classArrowAggregation   // o--
  case classArrowAssociation   // -->
  case classArrowLink          // --
  case classArrowDependency    // ..>
  case classArrowRealization   // ..|>
  case classArrowDashedLink    // ..
  case classLollipopLeft       // ()--
  case classLollipopRight      // --()

  // MARK: - State Diagram Arrow Tokens

  case stateArrow              // -->

  // MARK: - ER Diagram Cardinality Tokens

  case erCardZeroOrOneLeft     // |o
  case erCardZeroOrOneRight    // o|
  case erCardExactlyOne        // ||
  case erCardZeroOrMoreLeft    // }o
  case erCardZeroOrMoreRight   // o{
  case erCardOneOrMoreLeft     // }|
  case erCardOneOrMoreRight    // |{
  case erIdentifying           // --
  case erNonIdentifying        // ..

  // MARK: - Literal Tokens

  /// Double-quoted string literal including delimiters.
  case stringLiteral(String)
  /// Markdown string literal `` "`...`" `` including delimiters.
  case markdownStringLiteral(String)
  /// Integer literal (sequence of digits).
  case integerLiteral(String)
  /// Float literal (digits with decimal point).
  case floatLiteral(String)
  /// Color literal (`#hex`, `rgb(...)`, etc.).
  case colorLiteral(String)

  // MARK: - Identifier

  /// Node ID, participant name, class name, state name, entity name.
  case identifier(String)

  // MARK: - Text

  /// Unquoted text or label content.
  case text(String)

  // MARK: - Comment and Directive Tokens

  /// Line comment (`%% ...`).
  case lineComment(String)
  /// Directive opening `%%{`.
  case directiveOpen
  /// Directive closing `}%%`.
  case directiveClose
  /// Content between directive delimiters.
  case directiveContent(String)

  // MARK: - Frontmatter Tokens

  /// `---` frontmatter delimiter.
  case frontmatterDelimiter
  /// Content between frontmatter delimiters.
  case frontmatterContent(String)

  // MARK: - Whitespace

  /// Horizontal whitespace (spaces, tabs).
  case whitespace(String)

  // MARK: - Special

  /// Any character or sequence the lexer cannot classify.
  case unknown(String)
  /// End of input marker.
  case eof
}
