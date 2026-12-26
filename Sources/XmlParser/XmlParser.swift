import Foundation
import ParserCore

public struct XmlParser: ParserProtocol, Sendable {
  public typealias Result = XmlParseResult

  private static let maxDepth = 512
  private static let xmlNamespace = "http://www.w3.org/XML/1998/namespace"
  private static let xmlnsNamespace = "http://www.w3.org/2000/xmlns/"

  public init() {}
}

// MARK: - ParserProtocol

extension XmlParser {
  public func parse(_ source: String) -> XmlParseResult {
    var lexer = XmlLexer(source)
    let tokens = lexer.tokenize()
    var state = ParserState(
      tokens: tokens, diagnostics: lexer.diagnostics, references: lexer.unresolvedReferences
    )

    if let emptyResult = checkForEmptyDocument(&state, tokens: tokens) {
      return emptyResult
    }

    state.position = 0
    let docStart = state.currentToken.range.start

    let (xmlDecl, xmlDeclAST) = parseOptionalXmlDecl(&state)
    let prolog = parseProlog(&state)

    state.entities = XmlEntities(prolog.dtdDecl, documentSize: source.utf8.count)
    reportUndeclaredReferences(&state)

    let (rootValue, rootAST) = parseRootElement(
      &state, xmlDecl: xmlDecl, prologContent: prolog.content
    )
    let (epilogContent, epilogAST) = parseEpilog(&state)

    ensureNonEmptyDocument(
      &state, rootValue: rootValue, xmlDecl: xmlDecl,
      prologContent: prolog.content, epilogContent: epilogContent
    )

    let docValue = XmlValue.document(
      xmlDeclaration: xmlDecl, dtd: prolog.dtdDecl,
      prologContent: prolog.content, root: rootValue,
      epilogContent: epilogContent
    )

    var docChildren: [XmlASTNode] = []
    if let declAST = xmlDeclAST { docChildren.append(declAST) }
    docChildren.append(contentsOf: prolog.ast)
    if let dtdAST = prolog.doctypeAST { docChildren.append(dtdAST) }
    if let rootNode = rootAST { docChildren.append(rootNode) }
    docChildren.append(contentsOf: epilogAST)

    let docEnd = state.currentToken.range.end
    let docRange = SourceRange(start: docStart, end: docEnd)
    let docAST = XmlASTNode(
      kind: .document, range: docRange, children: docChildren
    )

    return XmlParseResult(
      value: docValue, ast: docAST,
      tokens: tokens, diagnostics: state.diagnostics
    )
  }

  /// Reports every entity that a quoted value refers to and the DTD does not declare.
  private func reportUndeclaredReferences(_ state: inout ParserState) {
    for reference in state.references where !state.entities.declares(reference.name) {
      state.diagnostics.append(Diagnostic.error(
        "Undeclared entity reference '\(reference.name)'",
        at: reference.range,
        code: XmlDiagnosticCode.undeclaredEntityReference.rawValue
      ))
    }
  }

  private func checkForEmptyDocument(
    _ state: inout ParserState, tokens: [XmlToken]
  ) -> XmlParseResult? {
    state.skipWhitespace()

    if state.currentKind == .eof {
      state.diagnostics.append(Diagnostic.error(
        "Empty document",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.emptyDocument.rawValue
      ))
      return XmlParseResult(
        value: nil, ast: nil, tokens: tokens,
        diagnostics: state.diagnostics
      )
    }

    if state.currentKind == .text {
      let text = state.currentToken.stringValue ?? state.currentToken.literal
      if text.allSatisfy({ $0.isWhitespace }) {
        state.advance()
        state.skipWhitespace()
        if state.currentKind == .eof {
          state.diagnostics.append(Diagnostic.error(
            "Empty document - no root element found",
            at: state.currentToken.range,
            code: XmlDiagnosticCode.emptyDocument.rawValue
          ))
          return XmlParseResult(
            value: nil, ast: nil, tokens: tokens,
            diagnostics: state.diagnostics
          )
        }
      }
    }

    return nil
  }

  private func parseOptionalXmlDecl(
    _ state: inout ParserState
  ) -> (XmlDeclaration?, XmlASTNode?) {
    state.skipWhitespace()
    var seenNonWhitespace = false

    if state.currentKind == .text {
      let text = state.currentToken.stringValue ?? state.currentToken.literal
      if !text.allSatisfy({ $0.isWhitespace }) {
        seenNonWhitespace = true
      }
    }

    if state.currentKind == .xmlDeclOpen && !seenNonWhitespace {
      return parseXmlDeclaration(&state)
    }

    return (nil, nil)
  }

  private func parseProlog(
    _ state: inout ParserState
  ) -> PrologResult {
    var prologContent: [XmlValue] = []
    var prologAST: [XmlASTNode] = []
    var doctypeAST: XmlASTNode?
    var dtdDecl: DoctypeDeclaration?

    state.skipWhitespace()

    while state.currentKind != .eof {
      if state.currentKind == .comment {
        let (val, ast) = parseComment(&state)
        prologContent.append(val)
        if let ast = ast { prologAST.append(ast) }
        state.skipWhitespace()
        continue
      }
      if state.currentKind == .processingInstruction {
        let (val, ast) = parsePI(&state)
        prologContent.append(val)
        if let ast = ast { prologAST.append(ast) }
        state.skipWhitespace()
        continue
      }
      if state.currentKind == .doctypeOpen {
        let (decl, ast) = parseDOCTYPE(&state)
        dtdDecl = decl
        doctypeAST = ast
        state.skipWhitespace()
        continue
      }
      if state.currentKind == .text {
        let text = state.currentToken.stringValue ?? state.currentToken.literal
        if text.allSatisfy({ $0.isWhitespace }) {
          state.advance()
          continue
        }
      }
      if state.currentKind == .xmlDeclOpen {
        state.diagnostics.append(Diagnostic.error(
          "XML declaration must appear at the start of the document",
          at: state.currentToken.range,
          code: XmlDiagnosticCode.xmlDeclNotAtStart.rawValue
        ))
        _ = parseXmlDeclaration(&state)
        state.skipWhitespace()
        continue
      }
      break
    }

    return PrologResult(
      content: prologContent, ast: prologAST, doctypeAST: doctypeAST,
      dtdDecl: dtdDecl
    )
  }

  private func parseRootElement(
    _ state: inout ParserState, xmlDecl: XmlDeclaration?,
    prologContent: [XmlValue]
  ) -> (XmlValue?, XmlASTNode?) {
    if state.currentKind == .leftAngleBracket {
      var namespaceContext = NamespaceContext()
      return parseElement(&state, namespaceContext: &namespaceContext)
    }

    if !prologContent.isEmpty || xmlDecl != nil {
      state.diagnostics.append(Diagnostic.error(
        "No root element found",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.emptyDocument.rawValue
      ))
    } else if state.currentKind != .eof {
      state.diagnostics.append(Diagnostic.error(
        "Expected root element",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.emptyDocument.rawValue
      ))
    }

    return (nil, nil)
  }

  private func parseEpilog(
    _ state: inout ParserState
  ) -> ([XmlValue], [XmlASTNode]) {
    var epilogContent: [XmlValue] = []
    var epilogAST: [XmlASTNode] = []

    state.skipWhitespace()

    while state.currentKind != .eof {
      if parseEpilogItem(&state, content: &epilogContent, ast: &epilogAST) {
        continue
      }
      break
    }

    return (epilogContent, epilogAST)
  }

  private func parseEpilogItem(
    _ state: inout ParserState,
    content: inout [XmlValue], ast: inout [XmlASTNode]
  ) -> Bool {
    switch state.currentKind {
    case .comment:
      let (val, node) = parseComment(&state)
      content.append(val)
      if let node = node { ast.append(node) }
      state.skipWhitespace()
      return true
    case .processingInstruction:
      let (val, node) = parsePI(&state)
      content.append(val)
      if let node = node { ast.append(node) }
      state.skipWhitespace()
      return true
    case .text:
      let text = state.currentToken.stringValue ?? state.currentToken.literal
      if text.allSatisfy({ $0.isWhitespace }) {
        state.advance()
        return true
      }
      return handleTrailingContent(&state)
    case .leftAngleBracket:
      state.diagnostics.append(Diagnostic.error(
        "Multiple root elements are not allowed",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.multipleRootElements.rawValue
      ))
      var dummyNS = NamespaceContext()
      _ = parseElement(&state, namespaceContext: &dummyNS)
      state.skipWhitespace()
      return true
    case .doctypeOpen:
      state.diagnostics.append(Diagnostic.error(
        "DOCTYPE must appear before the root element",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.trailingContent.rawValue
      ))
      let (_, _) = parseDOCTYPE(&state)
      state.skipWhitespace()
      return true
    default:
      return handleTrailingContent(&state)
    }
  }

  private func handleTrailingContent(_ state: inout ParserState) -> Bool {
    if state.currentKind != .eof {
      state.diagnostics.append(Diagnostic.error(
        "Unexpected content after root element",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.trailingContent.rawValue
      ))
      state.advance()
      state.skipWhitespace()
      return true
    }
    return false
  }

  private func ensureNonEmptyDocument(
    _ state: inout ParserState, rootValue: XmlValue?,
    xmlDecl: XmlDeclaration?,
    prologContent: [XmlValue], epilogContent: [XmlValue]
  ) {
    if rootValue == nil && prologContent.isEmpty
      && epilogContent.isEmpty && xmlDecl == nil {
      if !state.diagnostics.hasErrors {
        state.diagnostics.append(Diagnostic.error(
          "Empty document - no root element found",
          at: state.currentToken.range,
          code: XmlDiagnosticCode.emptyDocument.rawValue
        ))
      }
    }
  }

  public func tokenize(_ source: String) -> [XmlToken] {
    var lexer = XmlLexer(source)
    return lexer.tokenize()
  }
}

// MARK: - File-based convenience

extension XmlParser {
  /// Reads and parses a file. A byte order mark decides its encoding. Without one it is UTF-8, or else the encoding that it declares.
  ///
  /// If the file is not in the encoding that it declares, the result has a warning.
  public func parseFile(at url: URL) throws -> XmlParseResult {
    let reader = SourceFileReader()
    let source: String?
    do {
      source = try reader.read(at: url)
    } catch SourceFileError.invalidEncoding {
      source = nil
    }

    // ISO Latin 1 can read all bytes. Without a mark, the declaration has the same bytes in all encodings that it can name.
    let name = try declaredEncoding(of: source ?? reader.read(at: url, encoding: .isoLatin1))
    let declared = name.flatMap(Self.encoding(named:)).flatMap { try? reader.read(at: url, encoding: $0) }
    // A text in ASCII can be in another encoding too, such as ISO 2022. One with other signs is not UTF-8 by chance.
    if let declared, declaredEncoding(of: declared) == name, source == declared || source?.utf8.allSatisfy({ $0 < 0x80 }) ?? true {
      return parse(declared)
    }

    guard let source else { throw SourceFileError.invalidEncoding(url) }
    let result = parse(source)
    guard let name else { return result }
    let warning = Diagnostic.warning(
      "The file is not in its declared encoding '\(name)'",
      at: result.tokens.first { $0.kind == .attributeValue && $0.stringValue == name }?.range ?? .empty,
      code: XmlDiagnosticCode.encodingMismatch.rawValue
    )
    return XmlParseResult(
      value: result.value, ast: result.ast, tokens: result.tokens,
      diagnostics: DiagnosticCollection([warning] + result.diagnostics.all)
    )
  }

  /// The encoding that the XML declaration at the start of a text names.
  private func declaredEncoding(of source: String) -> String? {
    guard source.hasPrefix("<?xml"), let end = source.range(of: "?>") else { return nil }
    guard case .document(let declaration, _, _, _, _)? = parse(String(source[..<end.upperBound])).value else { return nil }
    return declaration?.encoding
  }

  private static func encoding(named name: String) -> String.Encoding? {
    let encoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
    guard encoding != kCFStringEncodingInvalidId else { return nil }
    return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
  }
}

// MARK: - XML Declaration & DOCTYPE

extension XmlParser {

  private func parseXmlDeclaration(
    _ state: inout ParserState
  ) -> (XmlDeclaration?, XmlASTNode?) {
    let startToken = state.currentToken
    state.advance() // consume xmlDeclOpen

    var attrs = DeclAttrs()
    var attrOrder: [String] = []

    while state.currentKind != .piClose && state.currentKind != .eof {
      state.skipWhitespace()
      if state.currentKind == .piClose || state.currentKind == .eof { break }

      guard let (attrName, attrValue) = parseDeclAttribute(&state) else {
        continue
      }

      attrOrder.append(attrName)
      applyDeclAttribute(
        &state, name: attrName, value: attrValue, attrs: &attrs
      )
    }

    validateDeclAttributeOrder(&state, attrOrder: attrOrder, startToken: startToken)

    if attrs.version == nil {
      state.diagnostics.append(Diagnostic.error(
        "XML declaration missing required 'version' attribute",
        at: startToken.range,
        code: XmlDiagnosticCode.invalidXmlDeclaration.rawValue
      ))
    }

    var endPos = state.currentToken.range.end
    if state.currentKind == .piClose {
      endPos = state.currentToken.range.end
      state.advance()
    }

    let range = SourceRange(start: startToken.range.start, end: endPos)
    let decl = XmlDeclaration(
      version: attrs.version ?? "1.0",
      encoding: attrs.encoding, standalone: attrs.standalone
    )
    let ast = XmlASTNode(kind: .xmlDeclaration, range: range)
    return (decl, ast)
  }

  private func parseDeclAttribute(
    _ state: inout ParserState
  ) -> (String, String)? {
    guard state.currentKind == .name else {
      state.diagnostics.append(Diagnostic.error(
        "Expected attribute name in XML declaration",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.invalidXmlDeclaration.rawValue
      ))
      state.advance()
      return nil
    }

    let attrName = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    guard state.currentKind == .equals else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '=' after attribute name '\(attrName)' in XML declaration",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.invalidXmlDeclaration.rawValue
      ))
      return nil
    }
    state.advance()
    state.skipWhitespace()

    guard state.currentKind == .attributeValue else {
      state.diagnostics.append(Diagnostic.error(
        "Expected attribute value in XML declaration",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.expectedAttributeValue.rawValue
      ))
      return nil
    }

    let attrValue = state.currentToken.stringValue ?? ""
    state.advance()
    return (attrName, attrValue)
  }

  private func applyDeclAttribute(
    _ state: inout ParserState,
    name: String, value: String,
    attrs: inout DeclAttrs
  ) {
    switch name {
    case "version":
      attrs.version = value
      if !value.hasPrefix("1.") || value.count < 3
        || !value.dropFirst(2).allSatisfy({ $0.isNumber }) {
        state.diagnostics.append(Diagnostic.error(
          "Invalid XML version '\(value)' - must match '1.x'",
          at: state.tokens[state.position - 1].range,
          code: XmlDiagnosticCode.invalidVersionNumber.rawValue
        ))
      }
    case "encoding":
      attrs.encoding = value
    case "standalone":
      attrs.standalone = value
      if value != "yes" && value != "no" {
        state.diagnostics.append(Diagnostic.error(
          "Invalid standalone value '\(value)' - must be 'yes' or 'no'",
          at: state.tokens[state.position - 1].range,
          code: XmlDiagnosticCode.invalidStandaloneValue.rawValue
        ))
      }
    default:
      state.diagnostics.append(Diagnostic.error(
        "Unknown attribute '\(name)' in XML declaration",
        at: state.tokens[state.position - 1].range,
        code: XmlDiagnosticCode.unknownXmlDeclAttribute.rawValue
      ))
    }
  }

  private func validateDeclAttributeOrder(
    _ state: inout ParserState,
    attrOrder: [String], startToken: XmlToken
  ) {
    let validOrder = ["version", "encoding", "standalone"]
    let knownAttrs = attrOrder.filter { validOrder.contains($0) }
    if knownAttrs.count >= 2 {
      for idx in 0..<(knownAttrs.count - 1) {
        let idxA = validOrder.firstIndex(of: knownAttrs[idx]) ?? 0
        let idxB = validOrder.firstIndex(of: knownAttrs[idx + 1]) ?? 0
        if idxA >= idxB {
          state.diagnostics.append(Diagnostic.error(
            "XML declaration attributes must be in order: version, encoding, standalone",
            at: startToken.range,
            code: XmlDiagnosticCode.xmlDeclAttributeOrder.rawValue
          ))
          break
        }
      }
    }
  }

  // MARK: - DOCTYPE

  private func parseDOCTYPE(_ state: inout ParserState) -> (DoctypeDeclaration?, XmlASTNode) {
    let startToken = state.currentToken
    state.advance() // consume doctypeOpen
    state.skipWhitespace()

    // Root name
    var rootName = ""
    if state.currentKind == .name {
      rootName = state.currentToken.literal
      state.advance()
    }
    state.skipWhitespace()

    // External identifiers
    var publicId: String?
    var systemId: String?

    if state.currentKind == .systemKeyword
      || (state.currentKind == .name && state.currentToken.literal == "SYSTEM") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
    } else if state.currentKind == .publicKeyword
      || (state.currentKind == .name && state.currentToken.literal == "PUBLIC") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        publicId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      } else {
        // PUBLIC without SYSTEM URI -- error per DTD-30
        state.diagnostics.append(Diagnostic.error(
          "PUBLIC external ID requires a system literal",
          at: state.currentToken.range,
          code: XmlDiagnosticCode.invalidDoctypeDeclaration.rawValue
        ))
      }
    }

    state.skipWhitespace()

    // Internal subset
    var internalSubset: [DTDDeclaration] = []
    var dtdASTChildren: [XmlASTNode] = []

    if state.currentKind == .leftBracket {
      state.advance() // consume [
      state.skipWhitespace()

      while state.currentKind != .rightBracket && state.currentKind != .eof {
        state.skipWhitespace()
        if state.currentKind == .rightBracket || state.currentKind == .eof { break }

        let declStart = state.currentToken.range.start

        switch state.currentKind {
        case .elementDecl:
          if let decl = parseElementDecl(&state) {
            internalSubset.append(decl)
            let declRange = SourceRange(start: declStart, end: state.previousEnd)
            dtdASTChildren.append(XmlASTNode(kind: .dtdDeclaration, range: declRange))
          }
        case .attlistDecl:
          if let decl = parseAttlistDecl(&state) {
            internalSubset.append(decl)
            let declRange = SourceRange(start: declStart, end: state.previousEnd)
            dtdASTChildren.append(XmlASTNode(kind: .dtdDeclaration, range: declRange))
          }
        case .entityDecl:
          if let decl = parseEntityDecl(&state) {
            internalSubset.append(decl)
            let declRange = SourceRange(start: declStart, end: state.previousEnd)
            dtdASTChildren.append(XmlASTNode(kind: .dtdDeclaration, range: declRange))
          }
        case .notationDecl:
          if let decl = parseNotationDecl(&state) {
            internalSubset.append(decl)
            let declRange = SourceRange(start: declStart, end: state.previousEnd)
            dtdASTChildren.append(XmlASTNode(kind: .dtdDeclaration, range: declRange))
          }
        case .parameterEntityReference:
          state.diagnostics.append(Diagnostic.warning(
            "Parameter entity expansion not supported",
            at: state.currentToken.range,
            code: XmlDiagnosticCode.parameterEntityNotSupported.rawValue
          ))
          state.advance()
        case .comment:
          state.advance() // skip comments in DTD
        default:
          state.diagnostics.append(Diagnostic.error(
            "Unexpected token in DTD internal subset",
            at: state.currentToken.range,
            code: XmlDiagnosticCode.invalidDoctypeDeclaration.rawValue
          ))
          state.advance()
        }
        state.skipWhitespace()
      }

      if state.currentKind == .rightBracket {
        state.advance() // consume ]
      }
    }

    state.skipWhitespace()

    var endPos = state.currentToken.range.end
    if state.currentKind == .rightAngleBracket {
      endPos = state.currentToken.range.end
      state.advance() // consume >
    }

    let range = SourceRange(start: startToken.range.start, end: endPos)
    let dtd = DoctypeDeclaration(
      rootName: rootName, publicId: publicId,
      systemId: systemId, internalSubset: internalSubset
    )
    let ast = XmlASTNode(kind: .doctype, range: range, children: dtdASTChildren)
    return (dtd, ast)
  }

  // MARK: - DTD Declaration Parsing

  private func parseElementDecl(_ state: inout ParserState) -> DTDDeclaration? {
    state.advance() // consume elementDecl token
    state.skipWhitespace()

    guard state.currentKind == .name else {
      skipToClosingAngle(&state)
      return nil
    }
    let name = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    // Capture content spec as string until >
    var contentSpec = ""
    while state.currentKind != .rightAngleBracket && state.currentKind != .eof {
      switch state.currentKind {
      case .emptyKeyword: contentSpec += "EMPTY"
      case .anyKeyword: contentSpec += "ANY"
      case .pcdataKeyword: contentSpec += "#PCDATA"
      case .leftParen: contentSpec += "("
      case .rightParen: contentSpec += ")"
      case .pipeOperator: contentSpec += "|"
      case .commaOperator: contentSpec += ","
      case .questionMark: contentSpec += "?"
      case .asteriskOperator: contentSpec += "*"
      case .plusOperator: contentSpec += "+"
      case .name: contentSpec += state.currentToken.literal
      case .whitespace: contentSpec += " "
      default: contentSpec += state.currentToken.literal
      }
      state.advance()
    }
    if state.currentKind == .rightAngleBracket { state.advance() }

    return .element(name: name, contentSpec: contentSpec.trimmingCharacters(in: .whitespaces))
  }

  private func parseAttlistDecl(_ state: inout ParserState) -> DTDDeclaration? {
    state.advance() // consume attlistDecl token
    state.skipWhitespace()

    guard state.currentKind == .name else {
      skipToClosingAngle(&state)
      return nil
    }
    let elementName = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    var attributes: [AttlistAttribute] = []

    while state.currentKind != .rightAngleBracket && state.currentKind != .eof {
      guard state.currentKind == .name else { break }
      let attrName = state.currentToken.literal
      state.advance()
      state.skipWhitespace()

      // Type
      var attrType = ""
      if state.currentKind == .leftParen {
        // Enumeration
        attrType = "("
        state.advance()
        while state.currentKind != .rightParen && state.currentKind != .eof {
          if state.currentKind == .whitespace {
            state.advance()
            continue
          }
          attrType += state.currentToken.literal
          state.advance()
        }
        if state.currentKind == .rightParen {
          attrType += ")"
          state.advance()
        }
      } else if state.currentKind == .name {
        attrType = state.currentToken.literal
        state.advance()
        // NOTATION followed by enumeration
        if attrType == "NOTATION" {
          state.skipWhitespace()
          if state.currentKind == .leftParen {
            attrType += " ("
            state.advance()
            while state.currentKind != .rightParen && state.currentKind != .eof {
              if state.currentKind == .whitespace {
                state.advance()
                continue
              }
              attrType += state.currentToken.literal
              state.advance()
            }
            if state.currentKind == .rightParen {
              attrType += ")"
              state.advance()
            }
          }
        }
      }
      state.skipWhitespace()

      // Default
      var defaultDecl = ""
      if state.currentKind == .requiredKeyword {
        defaultDecl = "#REQUIRED"
        state.advance()
      } else if state.currentKind == .impliedKeyword {
        defaultDecl = "#IMPLIED"
        state.advance()
      } else if state.currentKind == .fixedKeyword {
        defaultDecl = "#FIXED"
        state.advance()
        state.skipWhitespace()
        if state.currentKind == .attributeValue {
          let fixedVal = state.currentToken.stringValue ?? state.currentToken.literal
          defaultDecl += " \"\(fixedVal)\""
          state.advance()
        }
      } else if state.currentKind == .attributeValue {
        let defaultVal = state.currentToken.stringValue ?? state.currentToken.literal
        defaultDecl = "\"\(defaultVal)\""
        state.advance()
      }

      attributes.append(AttlistAttribute(name: attrName, type: attrType, defaultDecl: defaultDecl))
      state.skipWhitespace()
    }

    if state.currentKind == .rightAngleBracket { state.advance() }

    return .attlist(elementName: elementName, attributes: attributes)
  }

  private func parseEntityDecl(_ state: inout ParserState) -> DTDDeclaration? {
    state.advance() // consume entityDecl token
    state.skipWhitespace()

    // Check for parameter entity (%)
    var isParameter = false
    if state.currentKind == .name && state.currentToken.literal == "%" {
      isParameter = true
      state.advance()
      state.skipWhitespace()
    } else if state.currentKind == .parameterEntityReference {
      // The lexer scanned "% name" as a parameterEntityReference token
      // with empty stringValue when followed by whitespace
      let tokenName = state.currentToken.stringValue ?? ""
      if tokenName.isEmpty {
        isParameter = true
        state.advance()
        state.skipWhitespace()
      } else {
        // The lexer captured "%name;" as a parameter entity reference
        // In declaration context this means it's a parameter entity declaration
        isParameter = true
        state.advance()
        state.skipWhitespace()
      }
    }

    guard state.currentKind == .name else {
      skipToClosingAngle(&state)
      return nil
    }
    let name = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    var value: String?
    var publicId: String?
    var systemId: String?

    if state.currentKind == .attributeValue {
      // Internal entity with replacement text
      value = XmlReplacementText.declared(by: state.currentToken.literal)
      state.advance()
    } else if state.currentKind == .systemKeyword
      || (state.currentKind == .name && state.currentToken.literal == "SYSTEM") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
    } else if state.currentKind == .publicKeyword
      || (state.currentKind == .name && state.currentToken.literal == "PUBLIC") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        publicId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
    }

    state.skipWhitespace()

    // NDATA for unparsed entities
    if state.currentKind == .ndataKeyword
      || (state.currentKind == .name && state.currentToken.literal == "NDATA") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .name {
        state.advance() // notation name
      }
    }

    if state.currentKind == .rightAngleBracket { state.advance() }

    return .entity(name: name, value: value, publicId: publicId, systemId: systemId, isParameter: isParameter)
  }

  private func parseNotationDecl(_ state: inout ParserState) -> DTDDeclaration? {
    state.advance() // consume notationDecl token
    state.skipWhitespace()

    guard state.currentKind == .name else {
      skipToClosingAngle(&state)
      return nil
    }
    let name = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    var publicId: String?
    var systemId: String?

    if state.currentKind == .systemKeyword
      || (state.currentKind == .name && state.currentToken.literal == "SYSTEM") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
    } else if state.currentKind == .publicKeyword
      || (state.currentKind == .name && state.currentToken.literal == "PUBLIC") {
      state.advance()
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        publicId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
      state.skipWhitespace()
      if state.currentKind == .attributeValue {
        systemId = state.currentToken.stringValue ?? state.currentToken.literal
        state.advance()
      }
    }

    if state.currentKind == .rightAngleBracket { state.advance() }

    return .notation(name: name, publicId: publicId, systemId: systemId)
  }

  private func skipToClosingAngle(_ state: inout ParserState) {
    while state.currentKind != .rightAngleBracket && state.currentKind != .eof {
      state.advance()
    }
    if state.currentKind == .rightAngleBracket { state.advance() }
  }

}

// MARK: - Element (Iterative)

extension XmlParser {
  /// Iterative element parser using an explicit stack to avoid stack overflow.
  private func parseElement(
    _ state: inout ParserState, namespaceContext: inout NamespaceContext
  ) -> (XmlValue?, XmlASTNode?) {
    var stack: [OpenTagFrame] = []
    var currentNS = namespaceContext
    var resultValue: XmlValue?
    var resultAST: XmlASTNode?

    while true {
      let tagResult = parseOpenTag(&state, namespaceContext: &currentNS)
      if let earlyReturn = handleTagResult(
        &state, tagResult: tagResult, stack: &stack
      ) {
        return earlyReturn
      }

      contentLoop: while !stack.isEmpty {
        if state.currentKind == .leftAngleBracket {
          break contentLoop
        }
        if let result = processContentItem(
          &state, stack: &stack, currentNS: &currentNS,
          resultValue: &resultValue, resultAST: &resultAST
        ) {
          return result
        }
      }
    }
  }

  private func handleTagResult(
    _ state: inout ParserState,
    tagResult: OpenTagResult,
    stack: inout [OpenTagFrame]
  ) -> (XmlValue?, XmlASTNode?)? {
    switch tagResult {
    case .selfClosing(let value, let ast):
      state.depth -= 1
      if stack.isEmpty { return (value, ast) }
      if let val = value { stack[stack.count - 1].children.append(val) }
      if let astNode = ast { stack[stack.count - 1].childASTNodes.append(astNode) }
    case .open(let frame):
      stack.append(frame)
    case .error:
      if stack.isEmpty { return (nil, nil) }
    }
    return nil
  }

  private func processContentItem(
    _ state: inout ParserState,
    stack: inout [OpenTagFrame],
    currentNS: inout NamespaceContext,
    resultValue: inout XmlValue?, resultAST: inout XmlASTNode?
  ) -> (XmlValue?, XmlASTNode?)? {
    switch state.currentKind {
    case .leftAngleBracketSlash:
      return handleCloseTag(&state, stack: &stack, currentNS: &currentNS)
    case .eof:
      handleEOFUnclosed(
        &state, stack: &stack,
        resultValue: &resultValue, resultAST: &resultAST
      )
      return (resultValue, resultAST)
    default:
      handleContentToken(&state, stack: &stack)
      return nil
    }
  }

  private func handleCloseTag(
    _ state: inout ParserState,
    stack: inout [OpenTagFrame],
    currentNS: inout NamespaceContext
  ) -> (XmlValue?, XmlASTNode?)? {
    let frame = stack.removeLast()
    let closeStart = state.currentToken.range.start
    state.advance() // consume </
    state.skipWhitespace()

    let element = parseCloseTagBody(
      &state, frame: frame, closeStart: closeStart
    )
    state.depth -= 1
    currentNS = frame.namespaceContext

    if stack.isEmpty { return (element.value, element.ast) }
    stack[stack.count - 1].children.append(element.value)
    stack[stack.count - 1].childASTNodes.append(element.ast)
    return nil
  }

  private func parseCloseTagBody(
    _ state: inout ParserState,
    frame: OpenTagFrame, closeStart: SourcePosition
  ) -> FinalizedElement {
    if state.currentKind == .name {
      return parseNamedCloseTag(&state, frame: frame, closeStart: closeStart)
    }

    state.diagnostics.append(Diagnostic.error(
      "Expected element name in closing tag",
      at: state.currentToken.range,
      code: XmlDiagnosticCode.invalidName.rawValue
    ))
    while state.currentKind != .rightAngleBracket && state.currentKind != .eof {
      state.advance()
    }
    if state.currentKind == .rightAngleBracket { state.advance() }

    let endPos = state.currentToken.range.start
    return finalizeFrame(frame, endPos: endPos)
  }

  private func parseNamedCloseTag(
    _ state: inout ParserState,
    frame: OpenTagFrame, closeStart: SourcePosition
  ) -> FinalizedElement {
    let closeQName = state.currentToken.literal
    state.advance()
    state.skipWhitespace()

    if state.currentKind == .name {
      state.diagnostics.append(Diagnostic.error(
        "Attributes are not allowed on closing tags",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.attributeNotAllowedOnCloseTag.rawValue
      ))
      while state.currentKind != .rightAngleBracket && state.currentKind != .eof {
        state.advance()
      }
    }

    if closeQName != frame.qualifiedName {
      state.diagnostics.append(Diagnostic.error(
        "Mismatched closing tag: expected '</\(frame.qualifiedName)>' but found '</\(closeQName)>'",
        at: SourceRange(start: closeStart, end: state.currentToken.range.end),
        code: XmlDiagnosticCode.mismatchedCloseTag.rawValue
      ))
    }

    state.skipWhitespace()
    var endPos = state.currentToken.range.end
    if state.currentKind == .rightAngleBracket {
      endPos = state.currentToken.range.end
      state.advance()
    } else {
      state.diagnostics.append(Diagnostic.error(
        "Expected '>' to close tag '</\(closeQName)>'",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.expectedClosingAngleBracket.rawValue
      ))
    }

    return finalizeFrame(frame, endPos: endPos)
  }

  private func finalizeFrame(
    _ frame: OpenTagFrame, endPos: SourcePosition
  ) -> FinalizedElement {
    let range = SourceRange(start: frame.startPos, end: endPos)
    let value = XmlValue.element(
      prefix: frame.elemPrefix,
      localName: frame.elemLocalName,
      namespaceURI: frame.elemNSURI,
      attributes: frame.resolvedAttrs,
      children: frame.children
    )
    var allChildNodes = frame.attrASTNodes
    allChildNodes.append(contentsOf: frame.childASTNodes)
    let ast = XmlASTNode(
      kind: .element(prefix: frame.elemPrefix, localName: frame.elemLocalName, isSelfClosing: false),
      range: range,
      children: allChildNodes
    )
    return FinalizedElement(value: value, ast: ast, endPos: endPos)
  }

  private func handleEOFUnclosed(
    _ state: inout ParserState,
    stack: inout [OpenTagFrame],
    resultValue: inout XmlValue?, resultAST: inout XmlASTNode?
  ) {
    while let frame = stack.popLast() {
      state.diagnostics.append(Diagnostic.error(
        "Unclosed element '<\(frame.qualifiedName)>'",
        at: SourceRange(start: frame.startPos, end: state.currentToken.range.start),
        code: XmlDiagnosticCode.unclosedElement.rawValue
      ))
      state.depth -= 1

      let element = finalizeFrame(
        frame, endPos: state.currentToken.range.start
      )

      if stack.isEmpty {
        resultValue = element.value
        resultAST = element.ast
      } else {
        stack[stack.count - 1].children.append(element.value)
        stack[stack.count - 1].childASTNodes.append(element.ast)
      }
    }
  }

  private func handleContentToken(
    _ state: inout ParserState, stack: inout [OpenTagFrame]
  ) {
    let top = stack.count - 1
    switch state.currentKind {
    case .text, .entityReference, .charReference:
      appendTextContent(&state, stack: &stack, top: top)
    case .cdataSection:
      let token = state.currentToken
      stack[top].children.append(.cdata(token.stringValue ?? ""))
      stack[top].childASTNodes.append(XmlASTNode(kind: .cdata, range: token.range))
      state.advance()
    case .comment, .processingInstruction:
      appendMiscContent(&state, stack: &stack, top: top)
    case .xmlDeclOpen:
      state.diagnostics.append(Diagnostic.error(
        "XML declaration is not allowed inside element content",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.xmlDeclNotAtStart.rawValue
      ))
      _ = parseXmlDeclaration(&state)
    default:
      state.advance()
    }
  }

  private func appendTextContent(
    _ state: inout ParserState,
    stack: inout [OpenTagFrame], top: Int
  ) {
    let token = state.currentToken
    if state.currentKind == .cdataSection {
      let text = token.stringValue ?? token.literal
      stack[top].children.append(.cdata(text))
      stack[top].childASTNodes.append(XmlASTNode(kind: .cdata, range: token.range))
      state.advance()
    } else if state.currentKind == .entityReference {
      // Try user-defined entity resolution
      let entityName = extractEntityName(from: token)
      stack[top].childASTNodes.append(XmlASTNode(kind: .entityReference(name: entityName), range: token.range))

      if let resolved = state.entities.text(of: entityName, at: token.range, diagnostics: &state.diagnostics) {
        stack[top].children.append(.text(resolved))
      } else {
        // Preserve literal for unresolved
        let text = token.stringValue ?? token.literal
        stack[top].children.append(.text(text))
      }
      state.advance()
    } else {
      let text = token.stringValue ?? token.literal
      stack[top].children.append(.text(text))
      stack[top].childASTNodes.append(XmlASTNode(kind: .text, range: token.range))
      state.advance()
    }
  }

  private func appendMiscContent(
    _ state: inout ParserState,
    stack: inout [OpenTagFrame], top: Int
  ) {
    if state.currentKind == .comment {
      let (val, ast) = parseComment(&state)
      stack[top].children.append(val)
      if let ast = ast { stack[top].childASTNodes.append(ast) }
    } else {
      let (val, ast) = parsePI(&state)
      stack[top].children.append(val)
      if let ast = ast { stack[top].childASTNodes.append(ast) }
    }
  }

}

// MARK: - Open Tag Parsing

extension XmlParser {
  /// Result of parsing an open tag.
  private enum OpenTagResult {
    case selfClosing(XmlValue?, XmlASTNode?)
    case open(OpenTagFrame)
    case error
  }

  /// Parse the open tag (< name attrs [/>|>]) and return the result.
  private func parseOpenTag(
    _ state: inout ParserState,
    namespaceContext: inout NamespaceContext
  ) -> OpenTagResult {
    let startToken = state.currentToken
    if state.depth >= XmlParser.maxDepth {
      return handleDepthExceeded(&state, startToken: startToken)
    }
    state.depth += 1
    state.advance() // consume <

    state.skipWhitespace()

    guard state.currentKind == .name else {
      return handleMissingElementName(&state)
    }

    let qualifiedName = state.currentToken.literal
    let (elemPrefix, elemLocalName) = splitQualifiedName(qualifiedName)
    state.advance()

    var childNS = namespaceContext.child()
    let (rawAttrs, attrASTNodes) = parseOpenTagAttributes(
      &state, childNS: &childNS
    )

    let elemNSURI = resolveElementNamespace(
      &state, elemPrefix: elemPrefix, childNS: childNS,
      startToken: startToken
    )

    let resolvedAttrs = resolveAttributeNamespaces(
      &state, rawAttrs: rawAttrs, childNS: childNS
    )

    checkNamespaceAwareDuplicates(&state, attrs: resolvedAttrs, startToken: startToken)

    let info = ElementInfo(
      startPos: startToken.range.start,
      qualifiedName: qualifiedName,
      elemPrefix: elemPrefix, elemLocalName: elemLocalName,
      elemNSURI: elemNSURI, resolvedAttrs: resolvedAttrs,
      attrASTNodes: attrASTNodes
    )

    return finalizeOpenTag(
      &state, namespaceContext: &namespaceContext,
      info: info, childNS: childNS
    )
  }

  private func handleDepthExceeded(
    _ state: inout ParserState, startToken: XmlToken
  ) -> OpenTagResult {
    state.diagnostics.append(Diagnostic.error(
      "Maximum element nesting depth exceeded (\(XmlParser.maxDepth))",
      at: startToken.range,
      code: XmlDiagnosticCode.depthLimitExceeded.rawValue
    ))
    skipElement(&state)
    return .error
  }

  /// Goes behind the element that begins here, with everything in it.
  private func skipElement(_ state: inout ParserState) {
    var level = 0
    repeat {
      switch state.currentKind {
      case .leftAngleBracket:
        level += 1
        state.advance()
      case .leftAngleBracketSlash:
        level -= 1
        skipToTagEnd(&state)
      case .slashRightAngleBracket:
        level -= 1
        state.advance()
      default:
        state.advance()
      }
    } while level > 0 && state.currentKind != .eof
  }

  private func handleMissingElementName(
    _ state: inout ParserState
  ) -> OpenTagResult {
    state.diagnostics.append(Diagnostic.error(
      "Expected element name after '<'",
      at: state.currentToken.range,
      code: XmlDiagnosticCode.invalidName.rawValue
    ))
    state.depth -= 1
    skipToTagEnd(&state)
    return .error
  }

  private func skipToTagEnd(_ state: inout ParserState) {
    while state.currentKind != .rightAngleBracket
      && state.currentKind != .slashRightAngleBracket
      && state.currentKind != .eof {
      state.advance()
    }
    if state.currentKind == .rightAngleBracket
      || state.currentKind == .slashRightAngleBracket {
      state.advance()
    }
  }

  private func parseOpenTagAttributes(
    _ state: inout ParserState,
    childNS: inout NamespaceContext
  ) -> ([RawAttribute], [XmlASTNode]) {
    var rawAttrs: [RawAttribute] = []
    var attrASTNodes: [XmlASTNode] = []
    var seenAttrNames = Set<String>()

    state.skipWhitespace()

    while state.currentKind == .name {
      let attrStart = state.currentToken.range.start
      let attrQName = state.currentToken.literal
      let (attrPrefix, attrLocalName) = splitQualifiedName(attrQName)
      state.advance()
      state.skipWhitespace()

      guard state.currentKind == .equals else {
        state.diagnostics.append(Diagnostic.error(
          "Expected '=' after attribute name '\(attrQName)'",
          at: state.currentToken.range,
          code: XmlDiagnosticCode.expectedAttributeValue.rawValue
        ))
        state.skipWhitespace()
        continue
      }
      state.advance()
      state.skipWhitespace()

      guard let (attrValue, attrEnd) = parseAttributeValue(&state, attrQName: attrQName) else { continue }
      let attrRange = SourceRange(start: attrStart, end: attrEnd)

      validateAndRecordAttribute(
        &state, qname: attrQName, seenNames: &seenAttrNames, range: attrRange
      )
      processNamespaceDeclaration(
        &state, qname: attrQName, attr: RawAttribute(
          prefix: attrPrefix, localName: attrLocalName,
          value: attrValue, range: attrRange
        ), childNS: &childNS
      )

      rawAttrs.append(RawAttribute(
        prefix: attrPrefix, localName: attrLocalName,
        value: attrValue, range: attrRange
      ))
      attrASTNodes.append(XmlASTNode(
        kind: .attribute(prefix: attrPrefix, localName: attrLocalName, rawValue: attrValue),
        range: attrRange
      ))
      state.skipWhitespace()
    }

    return (rawAttrs, attrASTNodes)
  }

  /// Reads the value behind the `=`. Nil if it is missing; then the element does not have the attribute.
  private func parseAttributeValue(
    _ state: inout ParserState, attrQName: String
  ) -> (String, SourcePosition)? {
    guard state.currentKind == .attributeValue else {
      state.diagnostics.append(Diagnostic.error(
        "Expected attribute value for '\(attrQName)'",
        at: state.currentToken.range,
        code: XmlDiagnosticCode.expectedAttributeValue.rawValue
      ))
      return nil
    }
    let value = resolvedValue(&state)
    let end = state.currentToken.range.end
    state.advance()
    return (value, end)
  }

  /// The value of the current token, with the text of the entities that the lexer left standing.
  private func resolvedValue(_ state: inout ParserState) -> String {
    let token = state.currentToken
    let value = token.stringValue ?? ""
    let references = state.references(in: token.range)
    if references.isEmpty { return value }

    var result = ""
    var copied = value.startIndex
    for reference in references where state.entities.declares(reference.name) {
      let start = value.utf8.index(value.startIndex, offsetBy: reference.valueOffset)
      guard let text = state.entities.text(
        of: reference.name, at: reference.range, diagnostics: &state.diagnostics
      ) else { continue }
      result += value[copied..<start]
      result += text
      copied = value.utf8.index(start, offsetBy: reference.name.utf8.count + 2) // and `&` and `;`
    }
    return result + value[copied...]
  }

  private func validateAndRecordAttribute(
    _ state: inout ParserState,
    qname: String, seenNames: inout Set<String>,
    range: SourceRange
  ) {
    if seenNames.contains(qname) {
      state.diagnostics.append(Diagnostic.error(
        "Duplicate attribute '\(qname)'",
        at: range,
        code: XmlDiagnosticCode.duplicateAttribute.rawValue
      ))
    } else {
      seenNames.insert(qname)
    }
  }

  private func processNamespaceDeclaration(
    _ state: inout ParserState,
    qname: String, attr: RawAttribute,
    childNS: inout NamespaceContext
  ) {
    if qname == "xmlns" {
      childNS.setDefault(attr.value)
    } else if attr.prefix == "xmlns" {
      applyNamespaceBinding(
        &state, localName: attr.localName, value: attr.value,
        range: attr.range, childNS: &childNS
      )
    }
  }

  private func applyNamespaceBinding(
    _ state: inout ParserState,
    localName: String, value: String,
    range: SourceRange,
    childNS: inout NamespaceContext
  ) {
    if value.isEmpty {
      state.diagnostics.append(Diagnostic.error(
        "Empty namespace URI for prefixed namespace 'xmlns:\(localName)' is not allowed",
        at: range,
        code: XmlDiagnosticCode.emptyNamespacePrefix.rawValue
      ))
    } else if localName == "xml" && value != XmlParser.xmlNamespace {
      state.diagnostics.append(Diagnostic.error(
        "The 'xml' prefix must not be bound to any namespace other than '\(XmlParser.xmlNamespace)'",
        at: range,
        code: XmlDiagnosticCode.xmlPrefixRebinding.rawValue
      ))
    } else if localName == "xmlns" {
      state.diagnostics.append(Diagnostic.error(
        "The xmlns prefix itself must not be re-declared",
        at: range,
        code: XmlDiagnosticCode.undeclaredNamespacePrefix.rawValue
      ))
    } else if value == XmlParser.xmlnsNamespace {
      state.diagnostics.append(Diagnostic.error(
        "No prefix may be bound to the namespace '\(XmlParser.xmlnsNamespace)'",
        at: range,
        code: XmlDiagnosticCode.xmlnsURIBinding.rawValue
      ))
    } else {
      childNS.bind(prefix: localName, to: value)
    }
  }

  private func resolveElementNamespace(
    _ state: inout ParserState,
    elemPrefix: String?, childNS: NamespaceContext,
    startToken: XmlToken
  ) -> String? {
    guard let prefix = elemPrefix else {
      return childNS.defaultURI
    }
    if prefix == "xml" { return XmlParser.xmlNamespace }
    if let uri = childNS.resolve(prefix: prefix) { return uri }
    state.diagnostics.append(Diagnostic.error(
      "Undeclared namespace prefix '\(prefix)'",
      at: SourceRange(
        start: startToken.range.start, end: state.currentToken.range.start
      ),
      code: XmlDiagnosticCode.undeclaredNamespacePrefix.rawValue
    ))
    return nil
  }

  private func resolveAttributeNamespaces(
    _ state: inout ParserState,
    rawAttrs: [RawAttribute], childNS: NamespaceContext
  ) -> [XmlAttribute] {
    rawAttrs.map { attr in
      if attr.prefix == "xmlns"
        || (attr.prefix == nil && attr.localName == "xmlns") {
        return XmlAttribute(
          prefix: attr.prefix, localName: attr.localName,
          namespaceURI: XmlParser.xmlnsNamespace, value: attr.value
        )
      }
      let nsURI = resolveAttrPrefix(
        &state, prefix: attr.prefix,
        range: attr.range, childNS: childNS
      )
      return XmlAttribute(
        prefix: attr.prefix, localName: attr.localName,
        namespaceURI: nsURI, value: attr.value
      )
    }
  }

  /// Check for namespace-aware duplicate attributes: two attributes with the
  /// same local name and the same (non-nil) namespace URI are duplicates even
  /// if their prefixes differ.
  private func checkNamespaceAwareDuplicates(
    _ state: inout ParserState,
    attrs: [XmlAttribute], startToken: XmlToken
  ) {
    var seen = Set<String>()
    for attr in attrs {
      // Skip xmlns declarations from this check
      if attr.prefix == "xmlns" || (attr.prefix == nil && attr.localName == "xmlns") {
        continue
      }
      guard let uri = attr.namespaceURI, !uri.isEmpty else { continue }
      let key = "\(uri)|\(attr.localName)"
      if seen.contains(key) {
        state.diagnostics.append(Diagnostic.error(
          "Duplicate attribute '\(attr.localName)' in namespace '\(uri)'",
          at: startToken.range,
          code: XmlDiagnosticCode.duplicateAttribute.rawValue
        ))
      } else {
        seen.insert(key)
      }
    }
  }

  private func resolveAttrPrefix(
    _ state: inout ParserState,
    prefix: String?, range: SourceRange,
    childNS: NamespaceContext
  ) -> String? {
    guard let prefix = prefix else { return nil }
    if prefix == "xml" { return XmlParser.xmlNamespace }
    if let uri = childNS.resolve(prefix: prefix) { return uri }
    state.diagnostics.append(Diagnostic.error(
      "Undeclared namespace prefix '\(prefix)'",
      at: range,
      code: XmlDiagnosticCode.undeclaredNamespacePrefix.rawValue
    ))
    return nil
  }

  private func finalizeOpenTag(
    _ state: inout ParserState,
    namespaceContext: inout NamespaceContext,
    info: ElementInfo, childNS: NamespaceContext
  ) -> OpenTagResult {
    if state.currentKind == .slashRightAngleBracket {
      let endPos = state.currentToken.range.end
      state.advance()
      return makeSelfClosing(info: info, endPos: endPos)
    }

    if state.currentKind == .rightAngleBracket {
      state.advance()
    } else if state.currentKind == .eof {
      state.diagnostics.append(Diagnostic.error(
        "Unterminated open tag '<\(info.qualifiedName)'",
        at: SourceRange(
          start: info.startPos, end: state.currentToken.range.start
        ),
        code: XmlDiagnosticCode.unterminatedOpenTag.rawValue
      ))
      state.depth -= 1
      return makeSelfClosing(
        info: info, endPos: state.currentToken.range.start
      )
    } else {
      if let result = handleUnexpectedTagContent(&state, info: info) {
        return result
      }
    }

    let parentNS = namespaceContext
    namespaceContext = childNS

    return .open(OpenTagFrame(
      startPos: info.startPos,
      qualifiedName: info.qualifiedName,
      elemPrefix: info.elemPrefix,
      elemLocalName: info.elemLocalName,
      elemNSURI: info.elemNSURI,
      resolvedAttrs: info.resolvedAttrs,
      attrASTNodes: info.attrASTNodes,
      children: [],
      childASTNodes: [],
      namespaceContext: parentNS
    ))
  }

  private func makeSelfClosing(
    info: ElementInfo, endPos: SourcePosition
  ) -> OpenTagResult {
    let range = SourceRange(start: info.startPos, end: endPos)
    let value = XmlValue.element(
      prefix: info.elemPrefix, localName: info.elemLocalName,
      namespaceURI: info.elemNSURI,
      attributes: info.resolvedAttrs, children: []
    )
    let ast = XmlASTNode(
      kind: .element(prefix: info.elemPrefix, localName: info.elemLocalName, isSelfClosing: true),
      range: range, children: info.attrASTNodes
    )
    return .selfClosing(value, ast)
  }

  private func handleUnexpectedTagContent(
    _ state: inout ParserState, info: ElementInfo
  ) -> OpenTagResult? {
    state.diagnostics.append(Diagnostic.error(
      "Expected '>' to close open tag",
      at: state.currentToken.range,
      code: XmlDiagnosticCode.expectedClosingAngleBracket.rawValue
    ))
    while state.currentKind != .rightAngleBracket
      && state.currentKind != .slashRightAngleBracket
      && state.currentKind != .eof {
      state.advance()
    }
    if state.currentKind == .slashRightAngleBracket {
      let endPos = state.currentToken.range.end
      state.advance()
      return makeSelfClosing(info: info, endPos: endPos)
    }
    if state.currentKind == .rightAngleBracket {
      state.advance()
    }
    return nil
  }

  // MARK: - Comment

  private func parseComment(_ state: inout ParserState) -> (XmlValue, XmlASTNode?) {
    let token = state.currentToken
    let body = token.stringValue ?? ""
    let ast = XmlASTNode(kind: .comment, range: token.range)
    state.advance()
    return (.comment(body), ast)
  }

  // MARK: - Processing Instruction

  private func parsePI(_ state: inout ParserState) -> (XmlValue, XmlASTNode?) {
    let token = state.currentToken
    let combined = token.stringValue ?? ""
    // The lexer encodes target\0data in stringValue
    let parts = combined.split(separator: "\0", maxSplits: 1, omittingEmptySubsequences: false)
    let target = parts.count > 0 ? String(parts[0]) : ""
    let data: String? = parts.count > 1 ? String(parts[1]) : nil

    let ast = XmlASTNode(kind: .processingInstruction(target: target), range: token.range)
    state.advance()
    return (.processingInstruction(target: target, data: data), ast)
  }

  // MARK: - Helpers

  private func splitQualifiedName(_ qname: String) -> (prefix: String?, localName: String) {
    if let colonIdx = qname.firstIndex(of: ":") {
      let prefix = String(qname[qname.startIndex..<colonIdx])
      let localName = String(qname[qname.index(after: colonIdx)...])
      if prefix.isEmpty {
        return (nil, qname)
      }
      return (prefix, localName)
    }
    return (nil, qname)
  }

  // MARK: - Entity Resolution

  private func extractEntityName(from token: XmlToken) -> String {
    // Entity reference literal is like "&name;", extract "name"
    let lit = token.literal
    if lit.hasPrefix("&") && lit.hasSuffix(";") && lit.count > 2 {
      return String(lit.dropFirst().dropLast())
    }
    return lit
  }
}

// MARK: - Parser State

private struct ParserState {
  let tokens: [XmlToken]
  var position: Int = 0
  var depth: Int = 0
  var diagnostics: DiagnosticCollection
  /// References in quoted values that the lexer could not resolve, in source order.
  let references: [XmlEntityReference]
  private var nextReference = 0
  var entities = XmlEntities()

  init(tokens: [XmlToken], diagnostics: DiagnosticCollection, references: [XmlEntityReference]) {
    self.tokens = tokens
    self.diagnostics = diagnostics
    self.references = references
  }

  /// The references that stand in `range`. Ranges have to be asked for in source order.
  mutating func references(in range: SourceRange) -> ArraySlice<XmlEntityReference> {
    while nextReference < references.count, references[nextReference].range.start.offset < range.start.offset {
      nextReference += 1
    }
    let first = nextReference
    while nextReference < references.count, references[nextReference].range.start.offset < range.end.offset {
      nextReference += 1
    }
    return references[first..<nextReference]
  }

  var currentToken: XmlToken {
    guard position < tokens.count else {
      return tokens[tokens.count - 1] // EOF
    }
    return tokens[position]
  }

  var currentKind: XmlTokenKind {
    currentToken.kind
  }

  /// The end position of the token before the current one.
  var previousEnd: SourcePosition {
    if position > 0 {
      return tokens[position - 1].range.end
    }
    return currentToken.range.start
  }

  mutating func advance() {
    if position < tokens.count - 1 {
      position += 1
    }
  }

  mutating func skipWhitespace() {
    while currentKind == .whitespace {
      advance()
    }
  }
}

// MARK: - Namespace Context

private struct NamespaceContext {
  private var prefixBindings: [String: String] = [:]
  private var defaultNS: String?
  private var parent: NamespaceContextRef?

  init() {}

  private init(parent: NamespaceContextRef) {
    self.parent = parent
  }

  func child() -> NamespaceContext {
    NamespaceContext(parent: NamespaceContextRef(self))
  }

  var defaultURI: String? {
    if let uri = defaultNS { return uri.isEmpty ? nil : uri }
    return parent?.value.defaultURI
  }

  mutating func setDefault(_ uri: String) {
    defaultNS = uri
  }

  mutating func bind(prefix: String, to uri: String) {
    prefixBindings[prefix] = uri
  }

  func resolve(prefix: String) -> String? {
    if prefix == "xml" {
      return "http://www.w3.org/XML/1998/namespace"
    }
    if let uri = prefixBindings[prefix] {
      return uri
    }
    return parent?.value.resolve(prefix: prefix)
  }
}

/// Indirection that lets a `NamespaceContext` hold its parent without a class.
private indirect enum NamespaceContextRef {
  case wrapped(NamespaceContext)

  init(_ value: NamespaceContext) {
    self = .wrapped(value)
  }

  var value: NamespaceContext {
    switch self {
    case .wrapped(let value): return value
    }
  }
}

// MARK: - Raw Attribute

private struct OpenTagFrame {
  let startPos: SourcePosition
  let qualifiedName: String
  let elemPrefix: String?
  let elemLocalName: String
  let elemNSURI: String?
  let resolvedAttrs: [XmlAttribute]
  let attrASTNodes: [XmlASTNode]
  var children: [XmlValue]
  var childASTNodes: [XmlASTNode]
  var namespaceContext: NamespaceContext
}

// MARK: - Raw Attribute

private struct RawAttribute {
  let prefix: String?
  let localName: String
  let value: String
  let range: SourceRange
}

// MARK: - Prolog Result

private struct PrologResult {
  let content: [XmlValue]
  let ast: [XmlASTNode]
  let doctypeAST: XmlASTNode?
  let dtdDecl: DoctypeDeclaration?
}

// MARK: - Finalized Element

private struct FinalizedElement {
  let value: XmlValue
  let ast: XmlASTNode
  let endPos: SourcePosition
}

// MARK: - Declaration Attributes

private struct DeclAttrs {
  var version: String?
  var encoding: String?
  var standalone: String?
}

// MARK: - Element Info

private struct ElementInfo {
  let startPos: SourcePosition
  let qualifiedName: String
  let elemPrefix: String?
  let elemLocalName: String
  let elemNSURI: String?
  let resolvedAttrs: [XmlAttribute]
  let attrASTNodes: [XmlASTNode]
}
