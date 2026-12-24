import Foundation
import ParserCore

package extension DiagnosticCollection {
  /// Warns that a diagram parser leaves these tokens out of the diagram, because it does not know what they mean.
  mutating func warnUnrecognized(_ tokens: ArraySlice<MermaidToken>) {
    guard let content = tokens.content else { return }
    append(.warning(
      "Unrecognized text '\(content.text)' is left out of the diagram",
      at: content.range,
      code: MermaidDiagnosticCode.unexpectedToken.rawValue
    ))
  }
}

package extension ArraySlice where Element == MermaidToken {
  /// The text of these tokens and where it stands, without the blanks, line breaks, `;`, comments and
  /// directives around it. Nil if there is nothing else.
  var content: (text: String, range: SourceRange)? {
    guard let first = firstIndex(where: \.isContent), let last = lastIndex(where: \.isContent) else { return nil }
    let text = self[first...last].map(\.lexeme).joined()
    return (text, SourceRange(start: self[first].range.start, end: self[last].range.end))
  }

  /// The position after an `accDescr { … }` that starts here. Its lines are text, not statements. Without a `}`
  /// it reaches to the end.
  var endOfDescriptionBlock: Int? {
    guard first?.kind == .kwAccDescr, let brace = dropFirst().firstIndex(where: \.isContent),
      self[brace].kind == .braceOpen
    else { return nil }
    return self[brace...].firstIndex { $0.lexeme.contains("}") }.map { $0 + 1 } ?? endIndex
  }

  /// The text of an `accTitle: …`, `accDescr: …` or `accDescr { … }` that starts here, and the position after it.
  var accessibilityStatement: (text: String, end: Int)? {
    guard let keyword = first?.kind, keyword == .kwAccTitle || keyword == .kwAccDescr,
      let mark = dropFirst().firstIndex(where: \.isContent)
    else { return nil }
    if let end = endOfDescriptionBlock {
      let lines = self[(mark + 1)..<end].map(\.lexeme).joined().prefix { $0 != "}" }.split(whereSeparator: \.isNewline)
      return (lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n"), end)
    }
    guard self[mark].kind == .colon else { return nil }
    let end = self[mark...].firstIndex { $0.kind == .newline } ?? endIndex
    return (self[(mark + 1)..<end].map(\.lexeme).joined().trimmingCharacters(in: .whitespaces), end)
  }
}

package extension MermaidToken {
  /// Whether something is lost when a parser skips this token.
  var isContent: Bool {
    switch kind {
    case .whitespace, .newline, .semicolon, .lineComment, .eof,
      .directiveOpen, .directiveContent, .directiveClose: return false
    default: return true
    }
  }
}
