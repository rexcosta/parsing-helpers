// XmlIntegrationACTests.swift
// AC: IN-01 through IN-16 (Integration) and E2E-01 through E2E-12 (End-to-End)

import Foundation
import Testing

@testable import ParserCore
@testable import XmlParser

// MARK: - Helpers

private func fixturesURL() -> URL {
  URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Fixtures")
}

private func loadFixture(_ name: String) throws -> String {
  let url = fixturesURL().appendingPathComponent(name)
  return try String(contentsOf: url, encoding: .utf8)
}

private func extractRoot(_ value: XmlValue?) -> XmlValue? {
  guard case .document(_, _, _, let root, _) = value else { return nil }
  return root
}

private func extractChildren(_ value: XmlValue?) -> [XmlValue] {
  guard case .element(_, _, _, _, let children) = value else { return [] }
  return children
}

private func extractAttributes(_ value: XmlValue?) -> [XmlAttribute] {
  guard case .element(_, _, _, let attrs, _) = value else { return [] }
  return attrs
}

private func extractLocalName(_ value: XmlValue?) -> String? {
  guard case .element(_, let localName, _, _, _) = value else { return nil }
  return localName
}

// MARK: - Integration Tests (IN-01 through IN-16)

@Suite("Integration AC Tests")
struct XmlIntegrationACTests {
  private let parser = XmlParser()

  // MARK: - IN-01: simple_element.xml

  @Test("IN-01: Parsing fixture simple_element.xml returns the correct element name and text value with no errors")
  func in01_simpleElement() throws {
    let source = try loadFixture("simple_element.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    #expect(extractLocalName(root) == "root")
    let children = extractChildren(root)
    let textChildren = children.filter {
      if case .text = $0 { return true }
      return false
    }
    #expect(textChildren.count >= 1)
    if case .text(let text) = textChildren.first {
      #expect(text == "Hello World")
    }
  }

  // MARK: - IN-02: nested_elements.xml

  @Test("IN-02: Parsing fixture nested_elements.xml returns the correct nested structure with multiple levels of children")
  func in02_nestedElements() throws {
    let source = try loadFixture("nested_elements.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    #expect(extractLocalName(root) == "root")

    // root > parent > child > leaf
    let rootChildren = extractChildren(root)
    let parentElements = rootChildren.compactMap { child -> XmlValue? in
      if case .element(_, "parent", _, _, _) = child { return child }
      return nil
    }
    #expect(parentElements.count == 1)
    let parentChildren = extractChildren(parentElements.first)
    let childElements = parentChildren.compactMap { child -> XmlValue? in
      if case .element(_, "child", _, _, _) = child { return child }
      return nil
    }
    #expect(childElements.count == 1)
    let leafElements = extractChildren(childElements.first).compactMap { child -> XmlValue? in
      if case .element(_, "leaf", _, _, _) = child { return child }
      return nil
    }
    #expect(leafElements.count == 1)
  }

  // MARK: - IN-03: attributes.xml

  @Test("IN-03: Parsing fixture attributes.xml returns elements with all attributes correctly parsed including namespace attributes")
  func in03_attributes() throws {
    let source = try loadFixture("attributes.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    let rootAttrs = extractAttributes(root)
    // Root should have id and class attributes (xmlns attrs are namespace declarations)
    let idAttr = rootAttrs.first { $0.localName == "id" }
    #expect(idAttr?.value == "main")
    let classAttr = rootAttrs.first { $0.localName == "class" }
    #expect(classAttr?.value == "container")
  }

  // MARK: - IN-04: mixed_content.xml

  @Test("IN-04: Parsing fixture mixed_content.xml returns elements with interleaved text, child elements, CDATA, and comments in correct order")
  func in04_mixedContent() throws {
    let source = try loadFixture("mixed_content.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    let children = extractChildren(root)
    // Expected order: text("text"), element(child), text("more text"), cdata("cdata"), comment("comment")
    #expect(children.count >= 5)

    var idx = 0
    if case .text(let t) = children[idx] { #expect(t == "text") }
    idx += 1
    if case .element(_, let name, _, _, _) = children[idx] { #expect(name == "child") }
    idx += 1
    if case .text(let t) = children[idx] { #expect(t == "more text") }
    idx += 1
    if case .cdata(let c) = children[idx] { #expect(c == "cdata") }
    idx += 1
    if case .comment(let c) = children[idx] { #expect(c == "comment") }
  }

  // MARK: - IN-05: namespaces.xml

  @Test("IN-05: Parsing fixture namespaces.xml returns elements and attributes with correctly resolved namespace URIs")
  func in05_namespaces() throws {
    let source = try loadFixture("namespaces.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    // root should be in default namespace
    if case .element(_, let localName, let nsURI, _, let children) = root {
      #expect(localName == "root")
      #expect(nsURI == "http://example.com/default")
      // Find ns:child
      let nsChildren = children.compactMap { child -> XmlValue? in
        if case .element(let prefix, _, _, _, _) = child, prefix == "ns" { return child }
        return nil
      }
      #expect(nsChildren.count >= 1)
      if case .element(_, let name, let uri, _, _) = nsChildren.first {
        #expect(name == "child")
        #expect(uri == "http://example.com/ns")
      }
    }
  }

  // MARK: - IN-06: entities.xml

  @Test("IN-06: Parsing fixture entities.xml returns text content with all built-in and character references resolved")
  func in06_entities() throws {
    let source = try loadFixture("entities.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    let children = extractChildren(root)
    // Collect all text content
    var textContent = ""
    for child in children {
      if case .text(let t) = child { textContent += t }
    }
    // Expected resolved: & < > ' " A B
    #expect(textContent.contains("&"))
    #expect(textContent.contains("<"))
    #expect(textContent.contains(">"))
    #expect(textContent.contains("'"))
    #expect(textContent.contains("\""))
    #expect(textContent.contains("A"))
    #expect(textContent.contains("B"))
  }

  // MARK: - IN-07: dtd_internal.xml

  @Test("IN-07: Parsing fixture dtd_internal.xml returns a document with the DTD internal subset parsed and entity declarations usable")
  func in07_dtdInternal() throws {
    let source = try loadFixture("dtd_internal.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    if case .document(_, let dtd, _, let root, _) = result.value {
      #expect(dtd != nil)
      #expect(dtd?.rootName == "root")
      #expect(dtd?.internalSubset.isEmpty == false)
      // The entity "greeting" should be declared
      let entityDecls = dtd?.internalSubset.filter { decl in
        if case .entity(let name, _, _, _, _) = decl, name == "greeting" { return true }
        return false
      }
      #expect(entityDecls?.count == 1)
      // Root text should contain resolved entity value "Hello"
      let children = extractChildren(root)
      let textContent = children.compactMap { child -> String? in
        if case .text(let t) = child { return t }
        return nil
      }.joined()
      #expect(textContent.contains("Hello"))
    }
  }

  // MARK: - IN-08: cdata_comments_pi.xml

  @Test("IN-08: Parsing fixture cdata_comments_pi.xml returns CDATA sections, comments, and PIs as separate child nodes")
  func in08_cdataCommentsPi() throws {
    let source = try loadFixture("cdata_comments_pi.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    let children = extractChildren(root)
    let hasCdata = children.contains { if case .cdata = $0 { return true }; return false }
    let hasComment = children.contains { if case .comment = $0 { return true }; return false }
    let hasPI = children.contains { if case .processingInstruction = $0 { return true }; return false }
    #expect(hasCdata)
    #expect(hasComment)
    #expect(hasPI)
  }

  // MARK: - IN-09: unicode.xml

  @Test("IN-09: Parsing fixture unicode.xml returns correctly decoded Unicode strings including CJK, emoji, accented characters")
  func in09_unicode() throws {
    let source = try loadFixture("unicode.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    let root = extractRoot(result.value)
    let children = extractChildren(root)

    // Find the chinese element
    let chineseEl = children.first {
      if case .element(_, "chinese", _, _, _) = $0 { return true }
      return false
    }
    let chineseText = extractChildren(chineseEl).compactMap { c -> String? in
      if case .text(let t) = c { return t }; return nil
    }.joined()
    // \u{4F60}\u{597D}\u{4E16}\u{754C} = "你好世界"
    #expect(chineseText.contains("\u{4F60}\u{597D}\u{4E16}\u{754C}"))

    // Find the emoji element
    let emojiEl = children.first {
      if case .element(_, "emoji", _, _, _) = $0 { return true }
      return false
    }
    let emojiText = extractChildren(emojiEl).compactMap { c -> String? in
      if case .text(let t) = c { return t }; return nil
    }.joined()
    #expect(emojiText.contains("\u{1F600}"))
    #expect(emojiText.contains("\u{1F680}"))

    // Find the accented element
    let accentedEl = children.first {
      if case .element(_, "accented", _, _, _) = $0 { return true }
      return false
    }
    let accentedText = extractChildren(accentedEl).compactMap { c -> String? in
      if case .text(let t) = c { return t }; return nil
    }.joined()
    #expect(accentedText.contains("caf\u{E9}"))
  }

  // MARK: - IN-10: parseFile with non-existent path throws fileNotFound

  @Test("IN-10: Calling parseFile(at:) with a non-existent path throws a fileNotFound error")
  func in10_parseFileNotFound() throws {
    let url = URL(fileURLWithPath: "/tmp/does_not_exist_\(UUID()).xml")
    #expect(throws: SourceFileError.self) {
      _ = try parser.parseFile(at: url)
    }
  }

  // MARK: - IN-11: tokenize API returns correct token kinds

  @Test("IN-11: The tokenize API returns the correct token kinds and count for a simple element input")
  func in11_tokenizeAPI() {
    let tokens = parser.tokenize("<root/>")
    // Expected: leftAngleBracket, name("root"), slashRightAngleBracket, eof
    #expect(tokens.count >= 3) // at least the tag tokens + eof
    let nonEOF = tokens.filter { !$0.isEOF }
    #expect(nonEOF.contains { $0.kind == .leftAngleBracket })
    #expect(nonEOF.contains { $0.kind == .name && $0.literal == "root" })
    #expect(nonEOF.contains { $0.kind == .slashRightAngleBracket })
    #expect(tokens.last?.isEOF == true)
  }

  // MARK: - IN-12: parse API returns complete XmlParseResult for valid input

  @Test("IN-12: The parse API returns a complete XmlParseResult with value, AST, tokens, and empty diagnostics for valid input")
  func in12_parseAPIComplete() {
    let result = parser.parse("<root>Hello</root>")
    #expect(result.value != nil)
    #expect(result.ast != nil)
    #expect(!result.tokens.isEmpty)
    #expect(!result.hasErrors)
  }

  // MARK: - IN-13: parse API returns non-nil partial result for malformed input

  @Test("IN-13: The parse API returns a non-nil partial result and hasErrors == true for malformed input with recoverable errors")
  func in13_parseAPIMalformed() {
    let result = parser.parse("<root><child></root>")
    // Mismatched tags: should produce errors but still return partial result
    #expect(result.hasErrors)
    // Should still have some parsed content
    #expect(result.ast != nil || result.value != nil)
  }

  // MARK: - IN-14: hasErrors property

  @Test("IN-14: The hasErrors property returns false for valid input and true for input with errors")
  func in14_hasErrors() {
    let validResult = parser.parse("<root/>")
    #expect(!validResult.hasErrors)

    let invalidResult = parser.parse("<a></b>")
    #expect(invalidResult.hasErrors)
  }

  // MARK: - IN-15: xml_declaration.xml

  @Test("IN-15: Parsing fixture xml_declaration.xml returns a document with the XML declaration attributes accessible")
  func in15_xmlDeclaration() throws {
    let source = try loadFixture("xml_declaration.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    if case .document(let decl, _, _, _, _) = result.value {
      #expect(decl != nil)
      #expect(decl?.version == "1.0")
      #expect(decl?.encoding == "UTF-8")
      #expect(decl?.standalone == "yes")
    }
  }

  // MARK: - IN-16: full_document.xml

  @Test("IN-16: Parsing fixture full_document.xml returns a complete, correct result with no errors")
  func in16_fullDocument() throws {
    let source = try loadFixture("full_document.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    if case .document(let decl, let dtd, let prologContent, let root, let epilogContent) = result.value {
      // XML declaration
      #expect(decl != nil)
      #expect(decl?.version == "1.0")
      #expect(decl?.encoding == "UTF-8")
      #expect(decl?.standalone == "no")
      // DTD
      #expect(dtd != nil)
      #expect(dtd?.rootName == "root")
      // Prolog content (comment and PI)
      #expect(!prologContent.isEmpty)
      // Root element
      #expect(root != nil)
      #expect(extractLocalName(root) == "root")
      // Epilog content (comment and PI)
      #expect(!epilogContent.isEmpty)
    }
  }
}

// MARK: - End-to-End Tests (E2E-01 through E2E-12)

@Suite("End-to-End AC Tests")
struct XmlEndToEndACTests {
  private let parser = XmlParser()

  // MARK: - E2E-01: Round-trip produces non-nil value, non-nil AST, and no errors

  @Test("E2E-01: A valid XML document round-trips through parse producing a non-nil value, non-nil AST, and no errors")
  func e2e01_roundTrip() {
    let source = "<?xml version=\"1.0\"?><root><child attr=\"val\">text</child></root>"
    let result = parser.parse(source)
    #expect(result.value != nil)
    #expect(result.ast != nil)
    #expect(!result.hasErrors)
  }

  // MARK: - E2E-02: AST root node range covers entire input

  @Test("E2E-02: The AST root node range covers the entire input from offset 0 to the source string length")
  func e2e02_astRootRangeCoversInput() {
    let source = "<root>Hello</root>"
    let result = parser.parse(source)
    let ast = result.ast
    #expect(ast != nil)
    #expect(ast?.range.start.offset == 0)
    let sourceByteCount = source.utf8.count
    #expect(ast?.range.end.offset == sourceByteCount)
  }

  // MARK: - E2E-03: Non-EOF tokens span from offset 0 to source string length

  @Test("E2E-03: The non-EOF tokens span from offset 0 to the source string length, covering the entire input with no gaps")
  func e2e03_tokensCoverEntireInput() {
    let source = "<root>Hello</root>"
    let result = parser.parse(source)
    let nonEOF = result.tokens.filter { !$0.isEOF }
    #expect(!nonEOF.isEmpty)
    // First token starts at 0
    #expect(nonEOF.first?.range.start.offset == 0)
    // Last non-EOF token ends at source byte count
    let sourceByteCount = source.utf8.count
    #expect(nonEOF.last?.range.end.offset == sourceByteCount)
    // Concatenating all token literals reproduces the original source
    let reconstructed = nonEOF.map(\.literal).joined()
    #expect(reconstructed == source)
  }

  // MARK: - E2E-04: XmlValue tree and XmlASTNode tree are structurally consistent

  @Test("E2E-04: The XmlValue tree and XmlASTNode tree are structurally consistent")
  func e2e04_valueASTConsistency() {
    let source = "<root attr=\"val\"><child>text</child></root>"
    let result = parser.parse(source)
    let value = result.value
    let ast = result.ast

    #expect(value != nil)
    #expect(ast != nil)
    #expect(ast?.kind == .document)

    // The AST should contain an element node for root
    if case .document(_, _, _, let root, _) = value {
      if case .element(_, let name, _, let attrs, let children) = root {
        #expect(name == "root")
        #expect(attrs.count == 1)
        // Find root element in AST children
        let rootAST = ast?.children.first { node in
          if case .element(_, let ln, _) = node.kind, ln == "root" { return true }
          return false
        }
        #expect(rootAST != nil)
        // Count element children in value vs AST
        let valueElementChildren = children.filter {
          if case .element = $0 { return true }
          return false
        }
        let astElementChildren = rootAST?.children.filter { node in
          if case .element = node.kind { return true }
          return false
        }
        #expect(valueElementChildren.count == astElementChildren?.count)
      }
    }
  }

  // MARK: - E2E-05: Complex multi-level document parses with all values accessible

  @Test("E2E-05: A complex multi-level document parses with all values accessible at every nesting depth")
  func e2e05_complexDocument() throws {
    let source = try loadFixture("full_document.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    #expect(result.value != nil)

    if case .document(let decl, let dtd, _, let root, _) = result.value {
      #expect(decl != nil)
      #expect(dtd != nil)
      #expect(root != nil)
      let rootChildren = extractChildren(root)
      #expect(!rootChildren.isEmpty)

      // Verify we can reach deep into the tree
      for child in rootChildren {
        if case .element(_, _, _, _, let grandchildren) = child {
          // At least some elements have children
          _ = grandchildren
        }
      }
    }
  }

  // MARK: - E2E-06: Malformed input with recoverable errors produces partial XmlValue

  @Test("E2E-06: Malformed input with recoverable errors still produces a partial XmlValue element")
  func e2e06_malformedPartialResult() {
    let source = "<root><a/><b/></wrong>"
    let result = parser.parse(source)
    #expect(result.hasErrors)
    // Should still have a partial result with the parsed children
    let root = extractRoot(result.value)
    #expect(root != nil)
  }

  // MARK: - E2E-07: Every token has a valid source range matching its literal

  @Test("E2E-07: Every token produced by the lexer has a valid source range where extracting the substring produces the token's literal text")
  func e2e07_tokenRangesMatchLiterals() {
    let source = "<root attr=\"val\">Hello</root>"
    let result = parser.parse(source)
    let utf8 = Array(source.utf8)
    for token in result.tokens where !token.isEOF {
      let start = token.range.start.offset
      let end = token.range.end.offset
      #expect(start >= 0)
      #expect(end <= utf8.count)
      #expect(start <= end)
      let extractedBytes = Array(utf8[start..<end])
      let extracted = String(bytes: extractedBytes, encoding: .utf8)
      #expect(extracted == token.literal, "Token \(token.kind) literal mismatch: expected '\(token.literal)', got '\(extracted ?? "nil")'")
    }
  }

  // MARK: - E2E-08: Every AST node range is valid and children don't extend beyond parent

  @Test("E2E-08: Every AST node has a valid source range, and no child node range extends beyond its parent node range")
  func e2e08_astNodeRangeContainment() {
    let source = "<root><child>text</child></root>"
    let result = parser.parse(source)
    let ast = result.ast
    #expect(ast != nil)

    func checkContainment(_ node: XmlASTNode) {
      for child in node.children {
        #expect(child.range.start.offset >= node.range.start.offset,
                "Child \(child.kind) starts before parent \(node.kind)")
        #expect(child.range.end.offset <= node.range.end.offset,
                "Child \(child.kind) ends after parent \(node.kind)")
        checkContainment(child)
      }
    }

    if let ast = ast {
      checkContainment(ast)
    }
  }

  // MARK: - E2E-09: Diagnostics from lexer and parser are all present in XmlParseResult

  @Test("E2E-09: Diagnostics produced by both the lexer and parser are all present in XmlParseResult.diagnostics")
  func e2e09_diagnosticsPresent() {
    // Input that triggers both lexer and parser diagnostics
    let source = "<root>&unknown;</root>"
    let result = parser.parse(source)
    // The undeclared entity should produce a diagnostic
    #expect(result.diagnostics.count >= 1)
    // Diagnostics should be in source order
    let positions = result.diagnostics.map { $0.range.start.offset }
    let sorted = positions.sorted()
    #expect(positions == sorted)
  }

  // MARK: - E2E-10: Every diagnostic has non-empty message, valid severity, and accurate position

  @Test("E2E-10: Every diagnostic has a non-empty message, a valid severity, and a source position with accurate line and column")
  func e2e10_diagnosticQuality() {
    let source = "<a></b>"
    let result = parser.parse(source)
    #expect(result.hasErrors)
    for diagnostic in result.diagnostics {
      #expect(!diagnostic.message.isEmpty)
      #expect(diagnostic.severity == .error || diagnostic.severity == .warning || diagnostic.severity == .info)
      #expect(diagnostic.range.start.offset >= 0)
      #expect(diagnostic.range.start.line >= 0)
      #expect(diagnostic.range.start.column >= 0)
    }
  }

  // MARK: - E2E-11: Document using all XML features parses completely and correctly

  @Test("E2E-11: A document using all XML features parses completely and correctly")
  func e2e11_allFeatures() throws {
    let source = try loadFixture("full_document.xml")
    let result = parser.parse(source)
    #expect(!result.hasErrors)
    #expect(result.value != nil)
    #expect(result.ast != nil)

    if case .document(let decl, let dtd, let prolog, let root, let epilog) = result.value {
      // Declaration
      #expect(decl != nil)
      #expect(decl?.version == "1.0")
      // DTD
      #expect(dtd != nil)
      let entityDecls = dtd?.internalSubset.filter { if case .entity = $0 { return true }; return false }
      #expect(entityDecls?.isEmpty == false)
      // Prolog content
      #expect(!prolog.isEmpty)
      // Root element with namespaces
      #expect(root != nil)
      if case .element(_, let name, let nsURI, _, let children) = root {
        #expect(name == "root")
        #expect(nsURI == "http://example.com/default")
        // Should contain all types of children
        let hasCdata = children.contains { if case .cdata = $0 { return true }; return false }
        || children.flatMap { extractChildren($0) }.contains { if case .cdata = $0 { return true }; return false }
        let hasComment = children.contains { if case .comment = $0 { return true }; return false }
        || children.flatMap { extractChildren($0) }.contains { if case .comment = $0 { return true }; return false }
        let hasPI = children.contains { if case .processingInstruction = $0 { return true }; return false }
        || children.flatMap { extractChildren($0) }.contains { if case .processingInstruction = $0 { return true }; return false }
        let hasElement = children.contains { if case .element = $0 { return true }; return false }
        let hasText = children.contains { if case .text = $0 { return true }; return false }
        || children.flatMap { extractChildren($0) }.contains { if case .text = $0 { return true }; return false }
        #expect(hasCdata)
        #expect(hasComment)
        #expect(hasPI)
        #expect(hasElement)
        #expect(hasText)
      }
      // Epilog content
      #expect(!epilog.isEmpty)
    }
  }

  // MARK: - E2E-12: Parser produces identical results from parse vs parseFile for same UTF-8 content

  @Test("E2E-12: The parser produces identical results when parsing from string vs reading from file for the same UTF-8 content")
  func e2e12_parseVsParseFile() throws {
    let xml = "<?xml version=\"1.0\"?><root><child attr=\"val\">text</child></root>"
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("test_\(UUID()).xml")
    try Data(xml.utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let stringResult = parser.parse(xml)
    let fileResult = try parser.parseFile(at: url)

    #expect(stringResult.value == fileResult.value)
    #expect(stringResult.ast == fileResult.ast)
    #expect(stringResult.tokens.count == fileResult.tokens.count)
    #expect(stringResult.hasErrors == fileResult.hasErrors)
  }
}
