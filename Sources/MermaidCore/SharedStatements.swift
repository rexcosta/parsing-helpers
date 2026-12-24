import Foundation

/// Statements that several diagrams have.
package extension ArraySlice where Element == MermaidToken {
  /// The text of an `accTitle: …`, `accDescr: …` or `accDescr { … }` that starts here, and the position after it.
  /// The lines between the braces are text, not statements. Without a `}` they reach to the end.
  var accessibilityStatement: (text: String, end: Int)? {
    guard let keyword = first?.kind, keyword == .kwAccTitle || keyword == .kwAccDescr,
      let mark = dropFirst().firstIndex(where: \.isContent)
    else { return nil }
    switch self[mark].kind {
    case .colon:
      let end = self[mark...].firstIndex { $0.kind == .newline } ?? endIndex
      return (self[(mark + 1)..<end].map(\.lexeme).joined().trimmingCharacters(in: .whitespaces), end)
    case .braceOpen where keyword == .kwAccDescr:
      let end = self[mark...].firstIndex { $0.lexeme.contains("}") }.map { $0 + 1 } ?? endIndex
      let lines = self[(mark + 1)..<end].map(\.lexeme).joined().prefix { $0 != "}" }.split(whereSeparator: \.isNewline)
      return (lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n"), end)
    default:
      return nil
    }
  }

  /// What stands behind the name in a `click` line: `"url"`, `href "url"`, `callback` or `call callback()`, each with
  /// or without a `"tooltip"`. And the position after it.
  var clickAction: (action: ClickActionType, tooltip: String?, end: Int)? {
    var rest = self
    func withoutBlanks() -> Self {
      rest.drop { if case .whitespace = $0.kind { true } else { false } }
    }
    func string() -> String? {
      let next = withoutBlanks()
      guard case .stringLiteral(let text)? = next.first?.kind else { return nil }
      rest = next.dropFirst()
      return text.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    func name() -> String? {
      let next = withoutBlanks()
      guard let first = next.first, first.isWord else { return nil }
      let name = next.prefix { $0.isPartOfName }
      rest = next.dropFirst(name.count)
      return name.map(\.lexeme).joined()
    }

    let action: ClickActionType
    if let url = string() {
      action = .url(url)
    } else if let word = name() {
      if word == "href", let url = string() {
        action = .url(url)
      } else if word == "call", let callback = name() {
        action = .callback(callback)
        if rest.first?.kind == .parenOpen, rest.dropFirst().first?.kind == .parenClose { rest = rest.dropFirst(2) }
      } else {
        action = .callback(word)
      }
    } else {
      return nil
    }
    let tooltip = string()
    return (action, tooltip, rest.startIndex)
  }
}
