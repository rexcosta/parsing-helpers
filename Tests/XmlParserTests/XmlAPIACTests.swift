// XmlAPIACTests.swift
// AC: API-01 through API-10 (API Surface) and DM-01 through DM-10 (Data Model Reference)

import Foundation
import Testing

@testable import ParserCore
@testable import XmlParser

// MARK: - API Surface Tests (API-01 through API-10)

@Suite("API Surface AC Tests")
struct XmlAPIACTests {

  // MARK: - API-01: tokenize converts raw XML into an ordered token array synchronously

  @Test("API-01: XmlParser.tokenize converts raw XML into an ordered token array synchronously")
  func api01_tokenize() {
    let parser = XmlParser()
    let tokens = parser.tokenize("<root>text</root>")
    #expect(!tokens.isEmpty)
    // Should be ordered by offset
    for i in 1..<tokens.count {
      #expect(tokens[i].range.start.offset >= tokens[i - 1].range.start.offset)
    }
    // Should end with EOF
    #expect(tokens.last?.isEOF == true)
  }

  // MARK: - API-02: parse executes the full pipeline synchronously without throwing

  @Test("API-02: XmlParser.parse executes the full pipeline synchronously without throwing")
  func api02_parseSynchronous() {
    let parser = XmlParser()
    // This call should never throw - it always returns a result
    let result = parser.parse("<root/>")
    #expect(result.value != nil)
  }

  // MARK: - API-03: parseFile reads file, detects encoding, delegates to parse

  @Test("API-03: XmlParser.parseFile(at:) reads file, detects encoding, delegates to parse")
  func api03_parseFile() throws {
    let parser = XmlParser()
    let xml = "<root>file content</root>"
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("test_\(UUID()).xml")
    try Data(xml.utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let result = try parser.parseFile(at: url)
    #expect(result.value != nil)
    #expect(!result.hasErrors)
  }

  @Test("API-03: XmlParser.parseFile(at:) throws readFailed for a folder")
  func api03_folder() {
    let folder = FileManager.default.temporaryDirectory
    #expect(throws: SourceFileError.readFailed(folder)) { try XmlParser().parseFile(at: folder) }
  }

  // MARK: - API-04: XmlParser is stateless; each call is independent and concurrency-safe

  @Test("API-04: XmlParser is stateless; each call is independent and concurrency-safe")
  func api04_stateless() {
    let parser = XmlParser()
    let result1 = parser.parse("<a/>")
    let result2 = parser.parse("<b/>")

    // Results should be independent
    if case .document(_, _, _, let root1, _) = result1.value,
       case .document(_, _, _, let root2, _) = result2.value {
      if case .element(_, let name1, _, _, _) = root1,
         case .element(_, let name2, _, _, _) = root2 {
        #expect(name1 == "a")
        #expect(name2 == "b")
      }
    }

    // Multiple parses should not affect each other
    let result3 = parser.parse("<a/>")
    #expect(result1.value == result3.value)
  }

  // MARK: - API-05: Both types and all produced types conform to Sendable

  @Test("API-05: Both types and all produced types conform to Sendable")
  func api05_sendable() {
    // Verify Sendable conformance by passing across concurrency boundaries
    let parser = XmlParser()
    let result = parser.parse("<root/>")

    // These assignments verify Sendable conformance at compile time
    let _: any Sendable = parser
    let _: any Sendable = result
    let _: any Sendable = result.tokens
    let _: any Sendable = result.diagnostics

    // XmlValue, XmlToken, XmlASTNode, XmlAttribute, XmlDeclaration all Sendable
    func acceptSendable<T: Sendable>(_: T) {}
    if let value = result.value {
      acceptSendable(value)
    }
    if let ast = result.ast {
      acceptSendable(ast)
    }
    if case .document(let decl, _, _, let root, _) = result.value {
      if let d = decl { acceptSendable(d) }
      if case .element(_, _, _, let attrs, _) = root {
        acceptSendable(attrs)
      }
    }
  }

  // MARK: - API-06: XmlParseResult has value, ast, tokens, diagnostics, hasErrors

  @Test("API-06: XmlParseResult has value, ast, tokens, diagnostics, hasErrors")
  func api06_parseResultFields() {
    let parser = XmlParser()
    let result = parser.parse("<root/>")

    // Verify all fields exist and are accessible
    let _: XmlValue? = result.value
    let _: XmlASTNode? = result.ast
    let _: [XmlToken] = result.tokens
    let _: DiagnosticCollection = result.diagnostics
    let _: Bool = result.hasErrors

    #expect(result.value != nil)
    #expect(result.ast != nil)
    #expect(!result.tokens.isEmpty)
    #expect(!result.hasErrors)
  }

  // MARK: - API-07: XmlParser instantiated via init() with no required arguments

  @Test("API-07: XmlParser instantiated via init() with no required arguments")
  func api07_initNoArgs() {
    let parser = XmlParser()
    let result = parser.parse("<root/>")
    #expect(result.value != nil)
  }

  // MARK: - API-08: tokenize is callable independently of XmlParser

  @Test("API-08: tokenize is callable independently via XmlParser")
  func api08_tokenizeIndependent() {
    let parser = XmlParser()
    // tokenize should work without needing to call parse
    let tokens = parser.tokenize("<root/>")
    #expect(!tokens.isEmpty)
    // Should produce valid tokens
    let kinds = tokens.map(\.kind)
    #expect(kinds.contains(.leftAngleBracket))
    #expect(kinds.contains(.name))
    #expect(kinds.contains(.slashRightAngleBracket))
    #expect(kinds.contains(.eof))
  }

  // MARK: - API-09: All public types importable via single import XmlParser statement

  @Test("API-09: All public types importable via single import XmlParser statement")
  func api09_singleImport() {
    // This test verifies that all public types are accessible via import XmlParser
    // (which is already imported at the top of this file)
    let _: XmlParser.Type = XmlParser.self
    let _: XmlParseResult.Type = XmlParseResult.self
    let _: XmlValue.Type = XmlValue.self
    let _: XmlASTNode.Type = XmlASTNode.self
    let _: XmlASTNodeKind.Type = XmlASTNodeKind.self
    let _: XmlAttribute.Type = XmlAttribute.self
    let _: XmlDeclaration.Type = XmlDeclaration.self
    let _: DoctypeDeclaration.Type = DoctypeDeclaration.self
    let _: DTDDeclaration.Type = DTDDeclaration.self
    let _: XmlToken.Type = XmlToken.self
    let _: XmlTokenKind.Type = XmlTokenKind.self
    let _: XmlDiagnosticCode.Type = XmlDiagnosticCode.self
  }

  // MARK: - API-10: All public types conform to Equatable; two results from same input are equal

  @Test("API-10: All public types conform to Equatable; two XmlParseResult values from same input are equal")
  func api10_equatable() {
    let parser = XmlParser()
    let source = "<root attr=\"val\">text</root>"
    let result1 = parser.parse(source)
    let result2 = parser.parse(source)

    #expect(result1 == result2)
    #expect(result1.value == result2.value)
    #expect(result1.ast == result2.ast)
    #expect(result1.tokens == result2.tokens)
    #expect(result1.diagnostics == result2.diagnostics)
  }
}

// MARK: - Data Model Reference Tests (DM-01 through DM-10)

@Suite("Data Model AC Tests")
struct XmlDataModelACTests {

  // MARK: - DM-01: XmlValue has exactly six cases

  @Test("DM-01: XmlValue has exactly six cases: document, element, text, cdata, comment, processingInstruction")
  func dm01_xmlValueCases() {
    let parser = XmlParser()

    // document
    let docResult = parser.parse("<?xml version=\"1.0\"?><root/>")
    if case .document = docResult.value {
      // OK
    } else {
      Issue.record("Expected .document case")
    }

    // element
    let elemResult = parser.parse("<root/>")
    if case .document(_, _, _, let root, _) = elemResult.value {
      if case .element = root {
        // OK
      } else {
        Issue.record("Expected .element case for root")
      }
    }

    // text
    let textResult = parser.parse("<root>hello</root>")
    if case .document(_, _, _, let root, _) = textResult.value,
       case .element(_, _, _, _, let children) = root {
      let hasText = children.contains { if case .text = $0 { return true }; return false }
      #expect(hasText)
    }

    // cdata
    let cdataResult = parser.parse("<root><![CDATA[data]]></root>")
    if case .document(_, _, _, let root, _) = cdataResult.value,
       case .element(_, _, _, _, let children) = root {
      let hasCdata = children.contains { if case .cdata = $0 { return true }; return false }
      #expect(hasCdata)
    }

    // comment
    let commentResult = parser.parse("<root><!-- c --></root>")
    if case .document(_, _, _, let root, _) = commentResult.value,
       case .element(_, _, _, _, let children) = root {
      let hasComment = children.contains { if case .comment = $0 { return true }; return false }
      #expect(hasComment)
    }

    // processingInstruction
    let piResult = parser.parse("<root><?pi data?></root>")
    if case .document(_, _, _, let root, _) = piResult.value,
       case .element(_, _, _, _, let children) = root {
      let hasPI = children.contains { if case .processingInstruction = $0 { return true }; return false }
      #expect(hasPI)
    }
  }

  // MARK: - DM-02: XmlValue.document carries xmlDeclaration, dtd, prologContent, root, epilogContent

  @Test("DM-02: XmlValue.document carries xmlDeclaration, dtd, prologContent, root, epilogContent")
  func dm02_documentFields() {
    let parser = XmlParser()
    let source = """
    <?xml version="1.0"?>
    <!DOCTYPE root [<!ELEMENT root (#PCDATA)>]>
    <!-- prolog comment -->
    <root/>
    <!-- epilog comment -->
    """
    let result = parser.parse(source)
    if case .document(let xmlDeclaration, let dtd, let prologContent, let root, let epilogContent) = result.value {
      #expect(xmlDeclaration != nil)
      #expect(dtd != nil)
      #expect(root != nil)
      // Prolog and epilog content are arrays
      let _: [XmlValue] = prologContent
      let _: [XmlValue] = epilogContent
    } else {
      Issue.record("Expected .document case")
    }
  }

  // MARK: - DM-03: XmlValue.element carries prefix, localName, namespaceURI, attributes, children

  @Test("DM-03: XmlValue.element carries prefix, localName, namespaceURI, attributes, children")
  func dm03_elementFields() {
    let parser = XmlParser()
    let source = "<root xmlns:ns=\"http://example.com\"><ns:child attr=\"val\">text</ns:child></root>"
    let result = parser.parse(source)
    if case .document(_, _, _, let root, _) = result.value,
       case .element(_, _, _, _, let children) = root {
      let nsChild = children.first {
        if case .element(let prefix, _, _, _, _) = $0, prefix == "ns" { return true }
        return false
      }
      if case .element(let prefix, let localName, let namespaceURI, let attributes, let children) = nsChild {
        #expect(prefix == "ns")
        #expect(localName == "child")
        #expect(namespaceURI == "http://example.com")
        let _: [XmlAttribute] = attributes
        let _: [XmlValue] = children
      } else {
        Issue.record("Expected ns:child element")
      }
    }
  }

  // MARK: - DM-04: XmlAttribute carries prefix, localName, namespaceURI, value (entities resolved)

  @Test("DM-04: XmlAttribute carries prefix, localName, namespaceURI, value (entities resolved)")
  func dm04_attributeFields() {
    let parser = XmlParser()
    let source = "<root xmlns:ns=\"http://example.com\" ns:key=\"a&amp;b\"/>"
    let result = parser.parse(source)
    if case .document(_, _, _, let root, _) = result.value,
       case .element(_, _, _, let attributes, _) = root {
      let nsAttr = attributes.first { $0.localName == "key" }
      #expect(nsAttr != nil)
      #expect(nsAttr?.prefix == "ns")
      #expect(nsAttr?.localName == "key")
      #expect(nsAttr?.namespaceURI == "http://example.com")
      #expect(nsAttr?.value == "a&b") // entities resolved
    }
  }

  // MARK: - DM-05: XmlASTNode carries kind, range (half-open UTF-8 byte offsets), children

  @Test("DM-05: XmlASTNode carries kind, range (half-open UTF-8 byte offsets), children")
  func dm05_astNodeFields() {
    let parser = XmlParser()
    let source = "<root/>"
    let result = parser.parse(source)
    let ast = result.ast
    #expect(ast != nil)

    let _: XmlASTNodeKind = ast!.kind
    let _: SourceRange = ast!.range
    let _: [XmlASTNode] = ast!.children

    // For <root/> the root element AST node should span [0, 7)
    let rootElement = ast?.children.first {
      if case .element = $0.kind { return true }
      return false
    }
    #expect(rootElement != nil)
    #expect(rootElement?.range.start.offset == 0)
    #expect(rootElement?.range.end.offset == source.utf8.count) // 7
  }

  // MARK: - DM-06: SourcePosition has offset (0-based UTF-8), line (0-based), column (0-based)

  @Test("DM-06: SourcePosition has offset (0-based UTF-8), line (0-based), column (0-based)")
  func dm06_sourcePositionFields() {
    let parser = XmlParser()
    let source = "<root/>"
    let result = parser.parse(source)
    let firstToken = result.tokens.first
    #expect(firstToken != nil)

    let pos = firstToken!.range.start
    let _: Int = pos.offset
    let _: Int = pos.line
    let _: Int = pos.column

    // First token should start at offset 0, line 0, column 0
    #expect(pos.offset == 0)
    #expect(pos.line == 0)
    #expect(pos.column == 0)
  }

  // MARK: - DM-07: Diagnostic has severity, message (non-empty, human-readable), range, code

  @Test("DM-07: Diagnostic has severity, message, range, code")
  func dm07_diagnosticFields() {
    let parser = XmlParser()
    let result = parser.parse("<a></b>")
    #expect(!result.diagnostics.isEmpty)

    let diag = result.diagnostics.first(where: { $0.severity == .error })
    #expect(diag != nil)
    let _: Severity = diag!.severity
    let _: String = diag!.message
    let _: SourceRange = diag!.range
    let _: String? = diag!.code

    #expect(!diag!.message.isEmpty)
    #expect(diag!.severity == .error)
  }

  // MARK: - DM-08: Severity has .error, .warning, .info

  @Test("DM-08: Severity has .error (well-formedness), .warning (recoverable), .info (informational)")
  func dm08_severityLevels() {
    // Verify all three severity levels exist
    let error: Severity = .error
    let warning: Severity = .warning
    let info: Severity = .info

    #expect(error != warning)
    #expect(warning != info)
    #expect(error != info)

    // Verify ordering: error > warning > info
    #expect(error > warning)
    #expect(warning > info)
  }

  // MARK: - DM-09: XmlASTNodeKind.error(String) is the recovery node

  @Test("DM-09: XmlASTNodeKind.error(String) is the recovery node; always paired with at least one .error diagnostic")
  func dm09_errorRecoveryNode() {
    let parser = XmlParser()
    let result = parser.parse("<a></b>")
    #expect(result.hasErrors)

    // Check if AST contains error nodes
    func findErrorNodes(_ node: XmlASTNode) -> [XmlASTNode] {
      var errors: [XmlASTNode] = []
      if case .error = node.kind {
        errors.append(node)
      }
      for child in node.children {
        errors.append(contentsOf: findErrorNodes(child))
      }
      return errors
    }

    if let ast = result.ast {
      // When there are error recovery nodes, they should be paired with diagnostics
      let errorNodes = findErrorNodes(ast)
      if !errorNodes.isEmpty {
        #expect(result.diagnostics.errors.count >= errorNodes.count)
      }
    }
    // At minimum, the mismatched tag error must be present as a diagnostic
    #expect(result.diagnostics.errors.count >= 1)
  }

  // MARK: - DM-10: DoctypeDeclaration.internalSubset covers element, attlist, entity, notation

  @Test("DM-10: DoctypeDeclaration.internalSubset covers element, attlist, entity, notation declarations")
  func dm10_dtdDeclarations() {
    let parser = XmlParser()
    let source = """
    <?xml version="1.0"?>
    <!DOCTYPE root [
      <!ELEMENT root (#PCDATA)>
      <!ATTLIST root id ID #REQUIRED>
      <!ENTITY greeting "Hello">
      <!NOTATION gif SYSTEM "image/gif">
    ]>
    <root id="x">&greeting;</root>
    """
    let result = parser.parse(source)
    if case .document(_, let dtd, _, _, _) = result.value {
      #expect(dtd != nil)
      let subset = dtd!.internalSubset

      let hasElement = subset.contains { if case .element = $0 { return true }; return false }
      let hasAttlist = subset.contains { if case .attlist = $0 { return true }; return false }
      let hasEntity = subset.contains { if case .entity = $0 { return true }; return false }
      let hasNotation = subset.contains { if case .notation = $0 { return true }; return false }

      #expect(hasElement, "DTD should contain an ELEMENT declaration")
      #expect(hasAttlist, "DTD should contain an ATTLIST declaration")
      #expect(hasEntity, "DTD should contain an ENTITY declaration")
      #expect(hasNotation, "DTD should contain a NOTATION declaration")
    } else {
      Issue.record("Expected .document case")
    }
  }
}
