import Foundation
import MermaidCore
import MermaidFlowchart
import MermaidSequence
import MermaidClass
import MermaidState
import MermaidER
import MermaidGitgraph
import MermaidTimeline
import MermaidGantt
import ParserCore

/// Top-level Mermaid parser that routes source text to the appropriate diagram-specific parser.
///
/// `MermaidParser` provides a unified entry point for parsing any Mermaid diagram. It:
/// 1. Tokenizes the source via `MermaidLexer`
/// 2. Reads frontmatter (YAML between `---` markers) and directives (`%%{init: ...}%%`) from the tokens
/// 3. Detects the diagram type from the first keyword token
/// 4. Dispatches to the diagram-specific parser
/// 5. Attaches frontmatter and directives to the result
/// 6. Returns a `MermaidParseResult`
public struct MermaidParser: Sendable {

  public init() {}

  // MARK: - Public API

  /// Parse a Mermaid diagram source string into a `MermaidParseResult`.
  ///
  /// - Parameter source: The Mermaid diagram source text.
  /// - Returns: A `MermaidParseResult` containing the parsed diagram, tokens, and diagnostics.
  public func parse(_ source: String) -> MermaidParseResult {
    let tokens = MermaidLexer().tokenize(source)
    var diagnostics = DiagnosticCollection()
    let frontmatter = readFrontmatter(from: tokens, diagnostics: &diagnostics)
    let directives = readDirectives(from: tokens, diagnostics: &diagnostics)

    // Check for empty input
    let significantTokens = tokens.filter { token in
      switch token.kind {
      case .whitespace, .newline, .lineComment, .eof, .semicolon,
          .frontmatterDelimiter, .frontmatterContent,
          .directiveOpen, .directiveClose, .directiveContent:
        return false
      default:
        return true
      }
    }

    if significantTokens.isEmpty {
      diagnostics.append(.error(
        "Empty input: no diagram content found",
        at: tokens.first?.range ?? .empty,
        code: MermaidDiagnosticCode.emptyInput.rawValue
      ))
      return MermaidParseResult(diagram: nil, tokens: tokens, diagnostics: diagnostics)
    }

    // Detect diagram type from the first significant keyword
    guard let diagramType = detectDiagramType(from: significantTokens) else {
      let firstToken = significantTokens.first ?? tokens.first!
      diagnostics.append(.error(
        "Unknown diagram type '\(firstToken.lexeme)': expected flowchart, sequenceDiagram, classDiagram, stateDiagram, erDiagram, gitGraph, timeline, or gantt",
        at: firstToken.range,
        code: MermaidDiagnosticCode.unknownDiagramType.rawValue
      ))
      return MermaidParseResult(diagram: nil, tokens: tokens, diagnostics: diagnostics)
    }

    // Dispatch to the appropriate parser
    let (diagram, diagramDiagnostics) = dispatch(
      diagramType: diagramType,
      tokens: tokens.map(commentIfBlock),
      source: source,
      frontmatter: frontmatter,
      directives: directives
    )

    return MermaidParseResult(
      diagram: diagram, tokens: tokens, diagnostics: merge(diagnostics, into: diagramDiagnostics)
    )
  }

  /// Tokenize a Mermaid source string without parsing.
  ///
  /// - Parameter source: The Mermaid diagram source text.
  /// - Returns: An array of `MermaidToken`s.
  public func tokenize(_ source: String) -> [MermaidToken] {
    MermaidLexer().tokenize(source)
  }

  /// Parse a Mermaid diagram from a file URL.
  ///
  /// - Parameter url: The file URL to read.
  /// - Returns: A `MermaidParseResult` containing the parsed diagram, tokens, and diagnostics.
  /// - Throws: `SourceFileError` if the file cannot be read.
  public func parseFile(at url: URL) throws -> MermaidParseResult {
    let reader = SourceFileReader()
    let source = try reader.read(at: url)
    return parse(source)
  }

  // MARK: - Diagram Type Detection

  /// The detected diagram type for routing.
  private enum DiagramKind {
    case flowchart
    case sequence
    case classDiagram
    case stateDiagram
    case erDiagram
    case gitgraph
    case timeline
    case gantt
  }

  private func detectDiagramType(from significantTokens: [MermaidToken]) -> DiagramKind? {
    guard let first = significantTokens.first else { return nil }

    switch first.kind {
    case .kwFlowchart, .kwGraph:
      return .flowchart
    case .kwSequenceDiagram:
      return .sequence
    case .kwClassDiagram, .kwClassDiagramV2:
      return .classDiagram
    case .kwStateDiagram, .kwStateDiagramV2:
      return .stateDiagram
    case .kwErDiagram:
      return .erDiagram
    case .kwGitGraph:
      return .gitgraph
    case .kwTimeline:
      return .timeline
    case .kwGantt:
      return .gantt
    default:
      return nil
    }
  }

  // MARK: - Dispatch

  private func dispatch(
    diagramType: DiagramKind,
    tokens: [MermaidToken],
    source: String,
    frontmatter: FrontmatterConfig?,
    directives: [Directive]
  ) -> (Diagram?, DiagnosticCollection) {
    switch diagramType {
    case .flowchart:
      let parser = FlowchartParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.flowchart(d), diagnostics)
      }
      return (nil, diagnostics)

    case .sequence:
      let parser = SequenceParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.sequence(d), diagnostics)
      }
      return (nil, diagnostics)

    case .classDiagram:
      let parser = ClassDiagramParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.classDiagram(d), diagnostics)
      }
      return (nil, diagnostics)

    case .stateDiagram:
      let parser = StateDiagramParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.state(d), diagnostics)
      }
      return (nil, diagnostics)

    case .erDiagram:
      let parser = ERDiagramParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.erDiagram(d), diagnostics)
      }
      return (nil, diagnostics)

    case .gitgraph:
      let parser = GitgraphParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.gitgraph(d), diagnostics)
      }
      return (nil, diagnostics)

    case .timeline:
      let parser = TimelineParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.timeline(d), diagnostics)
      }
      return (nil, diagnostics)

    case .gantt:
      let parser = GanttParser()
      let (diagram, diagnostics) = parser.parse(tokens: tokens, source: source)
      if var d = diagram {
        d.frontmatter = frontmatter
        d.directives = directives
        return (.gantt(d), diagnostics)
      }
      return (nil, diagnostics)
    }
  }

  // MARK: - Frontmatter and Directives

  /// Turns a frontmatter or directive token into a comment. Every diagram parser already skips
  /// comments wherever they stand, so it needs no rules of its own for these blocks.
  private func commentIfBlock(_ token: MermaidToken) -> MermaidToken {
    switch token.kind {
    case .frontmatterDelimiter, .frontmatterContent, .directiveOpen, .directiveContent, .directiveClose:
      return MermaidToken(kind: .lineComment(token.lexeme), lexeme: token.lexeme, range: token.range)
    default:
      return token
    }
  }

  /// Puts each diagnostic about a block before the first one of the diagram that starts after it.
  private func merge(_ blocks: DiagnosticCollection, into diagram: DiagnosticCollection) -> DiagnosticCollection {
    var merged = DiagnosticCollection()
    var waiting = blocks.all[...]
    for diagnostic in diagram {
      while let next = waiting.first, next.range.start.offset <= diagnostic.range.start.offset {
        merged.append(waiting.removeFirst())
      }
      merged.append(diagnostic)
    }
    for next in waiting { merged.append(next) }
    return merged
  }

  /// Builds the frontmatter from its tokens, or returns `nil` when the source has none.
  private func readFrontmatter(
    from tokens: [MermaidToken], diagnostics: inout DiagnosticCollection
  ) -> FrontmatterConfig? {
    let fences = tokens.indices.filter { tokens[$0].kind == .frontmatterDelimiter }
    guard let first = fences.first else { return nil }
    let opening = tokens[first]

    var yaml = ""
    for case .frontmatterContent(let text) in tokens.lazy.map(\.kind) { yaml = text }
    if fences.count < 2 {
      diagnostics.append(.error(
        "Unterminated frontmatter; expected closing `---`",
        at: opening.range,
        code: MermaidDiagnosticCode.syntaxError.rawValue
      ))
    }
    let end = tokens[fences.count < 2 ? tokens.count - 1 : fences[1]].range.end
    return FrontmatterConfig(
      title: title(in: yaml), rawYAML: yaml, range: SourceRange(start: opening.range.start, end: end)
    )
  }

  /// The value of the top-level `title` key, without surrounding quotes. The first key shows the indentation
  /// of all top-level keys.
  private func title(in yaml: String) -> String? {
    let isBlank: (Character) -> Bool = { $0 == " " || $0 == "\t" }
    let lines = yaml.split(whereSeparator: \.isNewline)
    let firstKey = lines.first { line in line.first { !isBlank($0) }.map { $0 != "#" } ?? false }
    let indent = String((firstKey ?? "").prefix(while: isBlank))
    for line in lines where line.lowercased().hasPrefix(indent + "title:") {
      var value = line.dropFirst(indent.count + 6).trimmingCharacters(in: .whitespaces)
      if value.count >= 2, let quote = value.first, quote == "\"" || quote == "'", value.last == quote {
        value = String(value.dropFirst().dropLast())
      }
      return value.isEmpty ? nil : value
    }
    return nil
  }

  /// Builds one `Directive` for each closed `%%{ … }%%`, wherever it stands in the source.
  private func readDirectives(
    from tokens: [MermaidToken], diagnostics: inout DiagnosticCollection
  ) -> [Directive] {
    var directives: [Directive] = []
    for (index, open) in tokens.enumerated() where open.kind == .directiveOpen {
      var content = ""
      var next = index + 1
      if case .directiveContent(let text) = tokens[next].kind {
        content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        next += 1
      }
      guard tokens[next].kind == .directiveClose else {
        diagnostics.append(.error(
          "Unterminated directive; expected `}%%`",
          at: open.range,
          code: MermaidDiagnosticCode.syntaxError.rawValue
        ))
        continue
      }
      if content.lowercased().hasPrefix("init:") {
        content = content.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      directives.append(Directive(
        type: .initialize, // the only type so far
        content: content,
        range: SourceRange(start: open.range.start, end: tokens[next].range.end)
      ))
    }
    return directives
  }
}
