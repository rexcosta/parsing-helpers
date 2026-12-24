import ParserCore

/// The entities that a document's DTD declares, and the text each one stands for.
///
/// An entity is worked out once, in a loop, the first time it is used. So a long chain of entities needs no
/// stack, and one that is used thousands of times costs no more than the text it adds, which is limited.
struct XmlEntities: Sendable {
  /// The most text entities may add to this document, in UTF-8 bytes: 10 MB, or ten times the size of the
  /// document if that is more. If every entity uses the one before it twice, 30 short declarations ask for a
  /// billion characters; but a large file can use a short entity hundreds of thousands of times.
  private let textLimit: Int

  /// The replacement text of every entity that has one.
  private var declared: [String: String] = [:]
  /// Entities whose text is in another file, which is never read.
  private var external: Set<String> = []
  /// The text of the entities used so far, with the entities inside them put in.
  private var finished: [String: String] = [:]
  private var addedText = 0

  /// - Parameter documentSize: The size of the whole document in UTF-8 bytes.
  init(_ dtd: DoctypeDeclaration? = nil, documentSize: Int = 0) {
    textLimit = max(10_000_000, 10 * documentSize)
    for case .entity(let name, let text, _, let systemId, false) in dtd?.internalSubset ?? [] {
      if declares(name) { continue } // XML 1.0, 4.2: the first declaration counts
      if let text { declared[name] = text } else if systemId != nil { external.insert(name) }
    }
  }

  func declares(_ name: String) -> Bool { declared[name] != nil || external.contains(name) }

  /// The text that `&name;` stands for, or `nil` after a report if the reference has to stay as it is.
  mutating func text(of name: String, at range: SourceRange, diagnostics: inout DiagnosticCollection) -> String? {
    if let text = XmlLexer.builtInEntity(name) { return text }
    guard declared[name] != nil else {
      report(name, at: range, diagnostics: &diagnostics)
      return nil
    }
    guard addedText <= textLimit else { return nil } // reported at the first reference past the limit

    if finished[name] == nil { finish(name, at: range, diagnostics: &diagnostics) }
    guard let text = finished[name], add(text) else {
      diagnostics.append(Diagnostic.error(
        "Entities add more than \(textLimit / 1_000_000) MB of text; '&\(name);' and all later ones are kept as they are",
        at: range,
        code: XmlDiagnosticCode.entityTextLimitExceeded.rawValue
      ))
      return nil
    }
    return text
  }

  /// Works out `name` and every entity it needs. Leaves `name` unfinished if that takes too much text.
  private mutating func finish(_ name: String, at range: SourceRange, diagnostics: inout DiagnosticCollection) {
    var open = [(name: name, text: XmlReplacementText(declared[name] ?? ""))]
    var openNames: Set<String> = [name]
    while let top = open.indices.last {
      guard let reference = open[top].text.nextReference() else {
        let done = open.removeLast()
        openNames.remove(done.name)
        finished[done.name] = done.text.result
        continue
      }
      if let text = XmlLexer.builtInEntity(reference) ?? XmlLexer.character(forReference: reference) {
        open[top].text.replaceReference(with: text)
      } else if let text = finished[reference] {
        guard add(text) else { return }
        open[top].text.replaceReference(with: text)
      } else if openNames.contains(reference) {
        diagnostics.append(Diagnostic.error(
          "Recursive entity reference '\(reference)'",
          at: range,
          code: XmlDiagnosticCode.recursiveEntityReference.rawValue
        ))
        open[top].text.keepReference()
      } else if let text = declared[reference] {
        openNames.insert(reference)
        open.append((reference, XmlReplacementText(text))) // comes back to the same reference once it is finished
      } else {
        report(reference, at: range, diagnostics: &diagnostics)
        open[top].text.keepReference()
      }
    }
  }

  private mutating func add(_ text: String) -> Bool {
    addedText += text.utf8.count
    return addedText <= textLimit
  }

  /// Reports a reference that stands for nothing this parser knows.
  private func report(_ name: String, at range: SourceRange, diagnostics: inout DiagnosticCollection) {
    if external.contains(name) {
      diagnostics.append(Diagnostic.warning(
        "External entity not supported: '\(name)'", at: range,
        code: XmlDiagnosticCode.externalEntityNotSupported.rawValue
      ))
    } else if name.utf8.first == UInt8(ascii: "#") {
      diagnostics.append(Diagnostic.error(
        "Invalid character reference '&\(name);'", at: range,
        code: XmlDiagnosticCode.invalidCharacterReference.rawValue
      ))
    } else {
      diagnostics.append(Diagnostic.error(
        "Undeclared entity '\(name)'", at: range,
        code: XmlDiagnosticCode.undeclaredEntity.rawValue
      ))
    }
  }
}

/// Reads the text of an entity from one reference to the next, and builds the text with the references replaced.
struct XmlReplacementText {
  private let source: String
  private var position: String.Index
  private var referenceEnd: String.Index
  private(set) var result = ""

  init(_ source: String) {
    self.source = source
    position = source.startIndex
    referenceEnd = source.startIndex
  }

  /// The replacement text that a quoted entity value declares. XML resolves the character references in it
  /// at once, and leaves the references to entities for when the entity is used.
  static func declared(by literal: String) -> String {
    var content = literal.utf8.dropFirst() // bytes: a combining mark after a quote belongs to the text
    if content.last == literal.utf8.first { content = content.dropLast() }
    var text = XmlReplacementText(String(Substring(content)))
    while let reference = text.nextReference() {
      if let character = XmlLexer.character(forReference: reference) {
        text.replaceReference(with: character)
      } else {
        text.keepReference()
      }
    }
    return text.result
  }

  /// Copies the text before the next reference and returns its name. Stays there until it is replaced or kept.
  mutating func nextReference() -> String? {
    let bytes = source.utf8
    while let ampersand = bytes[position...].firstIndex(of: UInt8(ascii: "&")) {
      result += source[position..<ampersand]
      position = ampersand
      let nameStart = bytes.index(after: ampersand)
      let nameEnd = bytes[nameStart...].firstIndex { $0 == UInt8(ascii: ";") || $0 == UInt8(ascii: "&") } ?? bytes.endIndex
      if nameEnd > nameStart, nameEnd < bytes.endIndex, bytes[nameEnd] == UInt8(ascii: ";") {
        referenceEnd = bytes.index(after: nameEnd)
        return String(source[nameStart..<nameEnd])
      }
      result += "&" // no reference; the lexer has reported it
      position = nameStart
    }
    result += source[position...]
    position = source.endIndex
    return nil
  }

  mutating func replaceReference(with text: String) {
    result += text
    position = referenceEnd
  }

  mutating func keepReference() {
    result += source[position..<referenceEnd]
    position = referenceEnd
  }
}
