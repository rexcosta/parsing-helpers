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
}

package extension [MermaidToken] {
  /// The source from the token at `start` to the one before `end`, without the blanks and comments at its end.
  func range(from start: Int, to end: Int) -> SourceRange {
    let first = self[start].range.start
    // A `;` can be the end of an entity code
    let last = self[start..<end].last { $0.isContent || $0.kind == .semicolon }
    return SourceRange(start: first, end: last?.range.end ?? first)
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
