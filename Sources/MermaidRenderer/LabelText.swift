import Foundation

/// Turns a label of a Mermaid text into what is drawn: plain text, with a line break between its lines.
///
/// Labels can hold HTML, codes of characters, names of icons and, between `"`` ` ``  and `` ` ``"`, Markdown.
enum LabelText {

  static func plain(_ label: String) -> String {
    var reader = LabelReader(unquoted(label))
    return reader.read()
  }

  /// Stands for a character that a step must not see. Nobody uses this one: it is from the last private area of Unicode.
  private static let placeholder = "\u{10FFFD}"

  /// The label without the quotes around it. The marks of a Markdown string are gone too.
  private static func unquoted(_ label: String) -> String {
    let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    if label.count >= 4, label.hasPrefix("\"`"), label.hasSuffix("`\"") {
      return withoutMarkdown(String(label.dropFirst(2).dropLast(2)))
    }
    guard label.count >= 2, label.hasPrefix("\""), label.hasSuffix("\"") else { return label }
    let inner = label.dropFirst().dropLast().replacingOccurrences(of: "\\\"", with: placeholder)
    return inner.contains("\"") ? label : inner.replacingOccurrences(of: placeholder, with: "\"")
  }

  private static func withoutMarkdown(_ text: String) -> String {
    // Codes such as `&lt;` have to stay until the tags are gone.
    let text = text.replacingOccurrences(of: "&", with: placeholder)
    let options = AttributedString.MarkdownParsingOptions(
      interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible
    )
    let plain = (try? AttributedString(markdown: text, options: options)).map { String($0.characters) } ?? text
    return plain.replacingOccurrences(of: placeholder, with: "&")
  }
}

/// Goes through a label once, from its start to its end.
private struct LabelReader {
  private var rest: Substring.UnicodeScalarView
  /// The tags that the label closes somewhere.
  private let closedTags: Set<String>
  private var lines: [String] = []
  private var line = ""
  /// Whether there is a blank between the end of the line and the next character.
  private var hasBlank = false
  private var icons: [String] = []

  init(_ label: String) {
    rest = Substring(label).unicodeScalars
    closedTags = Self.closedTags(in: rest)
  }

  mutating func read() -> String {
    while let next = rest.first {
      switch next {
      case "<" where skipTag(): continue
      case "#" where skipCode(), "&" where skipCode(): continue
      case "f" where skipIcon(): continue
      case "\\" where rest.dropFirst().first == "n":
        rest = rest.dropFirst(2)
        breakLine()
      case "\r", "\n", "\u{85}", "\u{2028}", "\u{2029}":
        rest = rest.dropFirst(next == "\r" && rest.dropFirst().first == "\n" ? 2 : 1)
        breakLine()
      default:
        rest.removeFirst()
        add(next)
      }
    }
    breakLine()
    let text = lines.drop { $0.isEmpty }.reversed().drop { $0.isEmpty }.reversed().joined(separator: "\n")
    return text.isEmpty ? icons.joined(separator: " ") : text
  }

  private mutating func add(_ character: Unicode.Scalar) {
    if character == " " || character.properties.generalCategory == .control {
      hasBlank = !line.isEmpty
    } else {
      if hasBlank { line += " " }
      line.unicodeScalars.append(character)
      hasBlank = false
    }
  }

  private mutating func breakLine() {
    lines.append(line)
    line = ""
    hasBlank = false
  }

  // MARK: - Tags

  private static let blocks: Set<String> = [
    "blockquote", "center", "dd", "div", "dl", "dt", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "li", "ol", "p", "pre", "table",
    "tbody", "td", "th", "thead", "tr", "ul",
  ]
  private static let inlines: Set<String> = [
    "a", "abbr", "b", "big", "br", "cite", "code", "del", "em", "font", "i", "img", "ins", "kbd", "mark", "q", "s", "samp",
    "small", "span", "strike", "strong", "sub", "sup", "tt", "u", "var", "wbr",
  ]
  private static let empty: Set<String> = ["br", "hr", "img", "wbr"]

  private static func closedTags(in label: Substring.UnicodeScalarView) -> Set<String> {
    var found: Set<String> = []
    var rest = label
    while let start = rest.firstIndex(of: "<") {
      rest = rest[label.index(after: start)...]
      guard rest.first == "/" else { continue }
      found.insert(tagName(in: rest.dropFirst()))
    }
    return found
  }

  /// The name that starts here, in lower case. The longest one that counts has ten letters.
  private static func tagName(in text: Substring.UnicodeScalarView) -> String {
    String(String.UnicodeScalarView(text.prefix(11).prefix(while: isLetterOrDigit))).lowercased()
  }

  private static func isLetterOrDigit(_ character: Unicode.Scalar) -> Bool {
    switch character {
    case "a"..."z", "A"..."Z", "0"..."9": true
    default: false
    }
  }

  /// Leaves out a tag. A tag without its end stays, because it can be the `<T>` of a type, except if it has attributes.
  private mutating func skipTag() -> Bool {
    var after = rest.dropFirst()
    if after.first == "/" { after.removeFirst() }
    let name = Self.tagName(in: after)
    guard Self.blocks.contains(name) || Self.inlines.contains(name) else { return false }
    after = after.dropFirst(name.count)
    guard let attributes = Self.skipAttributes(in: &after) else { return false }
    guard attributes > 0 || Self.empty.contains(name) || closedTags.contains(name) else { return false }

    rest = after
    if name == "br" {
      breakLine()
    } else if name == "td" || name == "th" {
      hasBlank = !line.isEmpty
    } else if Self.blocks.contains(name), !line.isEmpty {
      breakLine()
    }
    return true
  }

  /// Goes behind the `>` of a tag. Returns the number of its attributes, or nil if this is no tag.
  private static func skipAttributes(in rest: inout Substring.UnicodeScalarView) -> Int? {
    func isBlank(_ character: Unicode.Scalar) -> Bool { character.properties.isWhitespace }
    func isName(_ character: Unicode.Scalar) -> Bool {
      character.properties.isAlphabetic || character.properties.numericType != nil || "-_:.@".unicodeScalars.contains(character)
    }
    var count = 0
    while true {
      let hasBlank = rest.first.map(isBlank) ?? false
      rest = rest.drop(while: isBlank)
      if rest.first == "/" { rest.removeFirst() }
      if rest.first == ">" {
        rest.removeFirst()
        return count
      }
      let name = rest.prefix(while: isName)
      guard hasBlank, !name.isEmpty else { return nil }
      count += 1
      rest = rest[name.endIndex...]
      let value = rest.drop(while: isBlank)
      guard value.first == "=" else { continue }
      rest = value.dropFirst().drop(while: isBlank)
      if let quote = rest.first, quote == "\"" || quote == "'" {
        guard let end = rest.dropFirst().firstIndex(of: quote) else { return nil }
        rest = rest[rest.index(after: end)...]
      } else {
        rest = rest.drop { !isBlank($0) && $0 != ">" && $0 != "<" }
      }
    }
  }

  // MARK: - Codes and icons

  /// Puts the character in place of a code: `#lt;`, `&lt;`, `#60;`, `&#60;` or `&#x3C;`.
  private mutating func skipCode() -> Bool {
    var name = rest.dropFirst().prefix(33)
    guard let end = name.firstIndex(of: ";") else { return false }
    name = name[..<end]
    let hasMark = rest.first == "&" && name.first == "#"
    if hasMark { name.removeFirst() }
    let text = Substring(name)
    let character: Unicode.Scalar? = if let first = name.first, first == "x" || first == "X", rest.first == "#" || hasMark {
      UInt32(text.dropFirst(), radix: 16).flatMap(Unicode.Scalar.init)
    } else if rest.first == "#" || hasMark, let number = UInt32(text) {
      Unicode.Scalar(number)
    } else {
      hasMark ? nil : EntityNames.characters[text]
    }
    guard let character, character != "\0" else { return false }
    rest = rest[rest.index(after: end)...]
    add(character)
    return true
  }

  /// Leaves out the name of an icon, such as `fa:fa-car`.
  private mutating func skipIcon() -> Bool {
    guard hasBlank || line.unicodeScalars.last.map({ !$0.properties.isAlphabetic }) ?? true else { return false }
    let start = rest.prefix(8)
    guard let colon = start.firstIndex(of: ":"), ["fa", "fab", "fak", "fal", "far", "fas", "fad", "fat"].contains(String(start[..<colon])) else { return false }
    let after = rest[rest.index(after: colon)...]
    guard after.starts(with: "fa-".unicodeScalars) else { return false }
    let name = after.dropFirst(3).prefix { $0 == "-" || $0 == "_" || Self.isLetterOrDigit($0) }
    guard !name.isEmpty else { return false }
    icons.append(String(String.UnicodeScalarView(name)))
    rest = rest[name.endIndex...]
    return true
  }
}
