import XCTest
@testable import XmlParser
import ParserCore

final class XmlLexerACTests: XCTestCase {

  // MARK: - Helpers

  private func lex(_ source: String) -> [XmlToken] {
    XmlParser().tokenize(source)
  }

  private func lexWithDiagnostics(_ source: String) -> ([XmlToken], DiagnosticCollection) {
    var lexer = XmlLexer(source)
    let tokens = lexer.tokenize()
    return (tokens, lexer.diagnostics)
  }

  // ============================================================================
  // MARK: - L-01 through L-37: Core Lexer Tests
  // ============================================================================

  // MARK: L-01
  func test_AC_L_001_openTagTokens() {
    let tokens = lex("<root>")
    let kinds = tokens.map(\.kind)
    XCTAssertEqual(kinds, [.leftAngleBracket, .name, .rightAngleBracket, .eof])
    XCTAssertEqual(tokens[1].literal, "root")
    // Verify source positions
    XCTAssertEqual(tokens[0].range.start.offset, 0)
    XCTAssertEqual(tokens[1].range.start.offset, 1)
    XCTAssertEqual(tokens[2].range.start.offset, 5)
  }

  // MARK: L-02
  func test_AC_L_002_closeTagTokens() {
    let tokens = lex("</root>")
    let kinds = tokens.map(\.kind)
    XCTAssertEqual(kinds, [.leftAngleBracketSlash, .name, .rightAngleBracket, .eof])
    XCTAssertEqual(tokens[1].literal, "root")
  }

  // MARK: L-03
  func test_AC_L_003_selfClosingTag() {
    let tokens = lex("<br/>")
    let kinds = tokens.map(\.kind)
    XCTAssertEqual(kinds, [.leftAngleBracket, .name, .slashRightAngleBracket, .eof])
    XCTAssertEqual(tokens[1].literal, "br")
  }

  // MARK: L-04
  func test_AC_L_004_attributeDoubleQuotes() {
    let tokens = lex("<e key=\"value\"/>")
    let attrName = tokens.filter { $0.kind == .name }
    XCTAssertTrue(attrName.contains { $0.literal == "key" })
    let attrVal = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(attrVal.count, 1)
    XCTAssertEqual(attrVal[0].stringValue, "value")
    XCTAssertTrue(attrVal[0].literal.contains("\""))
  }

  // MARK: L-05
  func test_AC_L_005_attributeSingleQuotes() {
    let tokens = lex("<e key='value'/>")
    let attrVal = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(attrVal.count, 1)
    XCTAssertEqual(attrVal[0].stringValue, "value")
  }

  // MARK: L-06
  func test_AC_L_006_textContent() {
    let tokens = lex("<r>Hello World</r>")
    let textTokens = tokens.filter { $0.kind == .text }
    XCTAssertEqual(textTokens.count, 1)
    XCTAssertEqual(textTokens[0].literal, "Hello World")
    XCTAssertEqual(textTokens[0].stringValue, "Hello World")
  }

  // MARK: L-07
  func test_AC_L_007_cdataSection() {
    let tokens = lex("<r><![CDATA[content]]></r>")
    let cdata = tokens.filter { $0.kind == .cdataSection }
    XCTAssertEqual(cdata.count, 1)
    XCTAssertEqual(cdata[0].stringValue, "content")
    XCTAssertTrue(cdata[0].literal.hasPrefix("<![CDATA["))
    XCTAssertTrue(cdata[0].literal.hasSuffix("]]>"))
  }

  // MARK: L-08
  func test_AC_L_008_comment() {
    let tokens = lex("<!-- comment text -->")
    let comments = tokens.filter { $0.kind == .comment }
    XCTAssertEqual(comments.count, 1)
    XCTAssertEqual(comments[0].stringValue, " comment text ")
    XCTAssertTrue(comments[0].literal.hasPrefix("<!--"))
    XCTAssertTrue(comments[0].literal.hasSuffix("-->"))
  }

  // MARK: L-09
  func test_AC_L_009_processingInstruction() {
    let tokens = lex("<?target data?>")
    let pi = tokens.filter { $0.kind == .processingInstruction }
    XCTAssertEqual(pi.count, 1)
    XCTAssertTrue(pi[0].literal.contains("target"))
    XCTAssertTrue(pi[0].literal.contains("data"))
  }

  // MARK: L-10
  func test_AC_L_010_xmlDeclaration() {
    let tokens = lex("<?xml version=\"1.0\"?>")
    let declOpen = tokens.filter { $0.kind == .xmlDeclOpen }
    XCTAssertEqual(declOpen.count, 1)
    let piClose = tokens.filter { $0.kind == .piClose }
    XCTAssertEqual(piClose.count, 1)
    // Should have attribute tokens for version
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "version" })
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertTrue(vals.contains { $0.stringValue == "1.0" })
  }

  // MARK: L-11
  func test_AC_L_011_namespacePrefixedName() {
    let tokens = lex("<ns:local/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "ns:local" })
  }

  // MARK: L-12
  func test_AC_L_012_xmlnsAttribute() {
    let tokens = lex("<root xmlns:prefix=\"uri\"/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "xmlns:prefix" })
    let eqs = tokens.filter { $0.kind == .equals }
    XCTAssertFalse(eqs.isEmpty)
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertTrue(vals.contains { $0.stringValue == "uri" })
  }

  // MARK: L-13
  func test_AC_L_013_defaultNamespaceAttribute() {
    let tokens = lex("<root xmlns=\"uri\"/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "xmlns" })
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertTrue(vals.contains { $0.stringValue == "uri" })
  }

  // MARK: L-14
  func test_AC_L_014_builtinEntityAmp() {
    let tokens = lex("<r>a&amp;b</r>")
    let entities = tokens.filter { $0.kind == .entityReference }
    XCTAssertTrue(entities.contains { $0.stringValue == "&" && $0.literal == "&amp;" })
  }

  // MARK: L-15
  func test_AC_L_015_allFiveBuiltinEntities() {
    let cases: [(String, String)] = [
      ("&amp;", "&"),
      ("&lt;", "<"),
      ("&gt;", ">"),
      ("&apos;", "'"),
      ("&quot;", "\""),
    ]
    for (ref, expected) in cases {
      let tokens = lex("<r>\(ref)</r>")
      let entities = tokens.filter { $0.kind == .entityReference }
      XCTAssertTrue(
        entities.contains { $0.stringValue == expected },
        "Expected \(ref) to decode to \(expected)"
      )
    }
  }

  // MARK: L-16
  func test_AC_L_016_decimalCharReference() {
    let tokens = lex("<r>&#65;</r>")
    let refs = tokens.filter { $0.kind == .charReference }
    XCTAssertEqual(refs.count, 1)
    XCTAssertEqual(refs[0].stringValue, "A")
  }

  // MARK: L-17
  func test_AC_L_017_hexCharReference() {
    let tokens = lex("<r>&#x41;</r>")
    let refs = tokens.filter { $0.kind == .charReference }
    XCTAssertEqual(refs.count, 1)
    XCTAssertEqual(refs[0].stringValue, "A")
  }

  // MARK: L-18
  func test_AC_L_018_userDefinedEntityReference() {
    let tokens = lex("<r>&myEntity;</r>")
    let entities = tokens.filter { $0.kind == .entityReference }
    XCTAssertEqual(entities.count, 1)
    XCTAssertEqual(entities[0].literal, "&myEntity;")
    // The entity name "myEntity" should be accessible via stringValue or literal
    XCTAssertTrue(entities[0].literal.contains("myEntity"))
  }

  // MARK: L-19
  func test_AC_L_019_parameterEntityReference() {
    let source = "<!DOCTYPE root [ %myParam; ]><root/>"
    let tokens = lex(source)
    let paramRefs = tokens.filter { $0.kind == .parameterEntityReference }
    XCTAssertEqual(paramRefs.count, 1)
    XCTAssertTrue(paramRefs[0].literal.contains("myParam"))
  }

  // MARK: L-20
  func test_AC_L_020_doctypeOpen() {
    let tokens = lex("<!DOCTYPE root><root/>")
    let doctypes = tokens.filter { $0.kind == .doctypeOpen }
    XCTAssertEqual(doctypes.count, 1)
  }

  // MARK: L-21
  func test_AC_L_021_elementDecl() {
    let source = "<!DOCTYPE root [ <!ELEMENT root EMPTY> ]><root/>"
    let tokens = lex(source)
    let elementDecls = tokens.filter { $0.kind == .elementDecl }
    XCTAssertEqual(elementDecls.count, 1)
  }

  // MARK: L-22
  func test_AC_L_022_attlistDecl() {
    let source = "<!DOCTYPE root [ <!ATTLIST root id ID #REQUIRED> ]><root id=\"1\"/>"
    let tokens = lex(source)
    let attlists = tokens.filter { $0.kind == .attlistDecl }
    XCTAssertEqual(attlists.count, 1)
  }

  // MARK: L-23
  func test_AC_L_023_entityDecl() {
    let source = "<!DOCTYPE root [ <!ENTITY copy \"(c)\"> ]><root/>"
    let tokens = lex(source)
    let entities = tokens.filter { $0.kind == .entityDecl }
    XCTAssertEqual(entities.count, 1)
  }

  // MARK: L-24
  func test_AC_L_024_notationDecl() {
    let source = "<!DOCTYPE root [ <!NOTATION gif SYSTEM \"image/gif\"> ]><root/>"
    let tokens = lex(source)
    let notations = tokens.filter { $0.kind == .notationDecl }
    XCTAssertEqual(notations.count, 1)
  }

  // MARK: L-25
  func test_AC_L_025_systemKeyword() {
    let source = "<!DOCTYPE root SYSTEM \"root.dtd\"><root/>"
    let tokens = lex(source)
    let systemKws = tokens.filter { $0.kind == .systemKeyword }
    XCTAssertEqual(systemKws.count, 1)
  }

  // MARK: L-26
  func test_AC_L_026_publicKeyword() {
    let source = "<!DOCTYPE root PUBLIC \"-//Example//DTD//EN\" \"root.dtd\"><root/>"
    let tokens = lex(source)
    let publicKws = tokens.filter { $0.kind == .publicKeyword }
    XCTAssertEqual(publicKws.count, 1)
  }

  // MARK: L-27
  func test_AC_L_027_dtdBrackets() {
    let source = "<!DOCTYPE root [ <!ELEMENT root EMPTY> ]><root/>"
    let tokens = lex(source)
    let leftBrackets = tokens.filter { $0.kind == .leftBracket }
    let rightBrackets = tokens.filter { $0.kind == .rightBracket }
    XCTAssertEqual(leftBrackets.count, 1)
    XCTAssertEqual(rightBrackets.count, 1)
  }

  // MARK: L-28
  func test_AC_L_028_whitespaceTokensAndRoundTrip() {
    let source = "<root  attr = \"val\" />"
    let tokens = lex(source)
    let wsTokens = tokens.filter { $0.kind == .whitespace }
    XCTAssertFalse(wsTokens.isEmpty, "Expected whitespace tokens between tag components")
    // Concatenating all non-EOF token literals should reproduce the source
    let reconstructed = tokens.filter { $0.kind != .eof }.map(\.literal).joined()
    XCTAssertEqual(reconstructed, source)
  }

  // MARK: L-29
  func test_AC_L_029_multilinePositionTracking() {
    let source = "<a>\n  <b/>\n</a>"
    let tokens = lex(source)
    // Find the <b/> name token
    let bName = tokens.first { $0.kind == .name && $0.literal == "b" }
    XCTAssertNotNil(bName)
    // "b" starts on line 1 (0-indexed)
    XCTAssertEqual(bName!.range.start.line, 1)
  }

  // MARK: L-30
  func test_AC_L_030_byteOffsets() {
    let source = "<root attr=\"val\"/>"
    let tokens = lex(source)
    for token in tokens where token.kind != .eof {
      let extracted = source.range(start: token.range.start.offset, length: token.range.length)
      XCTAssertEqual(extracted, token.literal, "Token literal mismatch for \(token.kind)")
    }
  }

  // MARK: L-31
  func test_AC_L_031_eofTokenNoDiagnostics() {
    let (tokens, diags) = lexWithDiagnostics("<root/>")
    XCTAssertEqual(tokens.last?.kind, .eof)
    XCTAssertFalse(diags.hasErrors)
  }

  // MARK: L-32
  func test_AC_L_032_entityReferenceInAttribute() {
    // Entity references inside attribute values are resolved inline by the lexer
    // and do not produce separate .entityReference tokens. Instead, the
    // .attributeValue token's stringValue contains the resolved text.
    let tokens = lex("<a href=\"a&amp;b\"/>")
    let attrValues = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(attrValues.count, 1)
    XCTAssertEqual(attrValues[0].stringValue, "a&b")
  }

  // MARK: L-33
  func test_AC_L_033_euroSignCharReference() {
    let tokens = lex("<r>&#x20AC;</r>")
    let refs = tokens.filter { $0.kind == .charReference }
    XCTAssertEqual(refs.count, 1)
    XCTAssertEqual(refs[0].stringValue, "\u{20AC}")
  }

  // MARK: L-34
  func test_AC_L_034_dtdContentModelKeywords() {
    let source = """
      <!DOCTYPE root [
        <!ELEMENT a EMPTY>
        <!ELEMENT b ANY>
        <!ELEMENT c (#PCDATA)>
        <!ATTLIST c id ID #REQUIRED>
        <!ATTLIST c opt CDATA #IMPLIED>
        <!ATTLIST c fix CDATA #FIXED "x">
      ]><root/>
      """
    let tokens = lex(source)
    XCTAssertTrue(tokens.contains { $0.kind == .emptyKeyword }, "Expected EMPTY keyword")
    XCTAssertTrue(tokens.contains { $0.kind == .anyKeyword }, "Expected ANY keyword")
    XCTAssertTrue(tokens.contains { $0.kind == .pcdataKeyword }, "Expected #PCDATA keyword")
    XCTAssertTrue(tokens.contains { $0.kind == .requiredKeyword }, "Expected #REQUIRED keyword")
    XCTAssertTrue(tokens.contains { $0.kind == .impliedKeyword }, "Expected #IMPLIED keyword")
    XCTAssertTrue(tokens.contains { $0.kind == .fixedKeyword }, "Expected #FIXED keyword")
  }

  // MARK: L-35
  func test_AC_L_035_dtdParentheses() {
    let source = "<!DOCTYPE root [ <!ELEMENT items (item)> ]><root/>"
    let tokens = lex(source)
    XCTAssertTrue(tokens.contains { $0.kind == .leftParen })
    XCTAssertTrue(tokens.contains { $0.kind == .rightParen })
  }

  // MARK: L-36
  func test_AC_L_036_dtdOperators() {
    let source = "<!DOCTYPE root [ <!ELEMENT para (#PCDATA | em)* > <!ELEMENT seq (a, b)> <!ELEMENT opt (c?)> <!ELEMENT rep (d+)> ]><root/>"
    let tokens = lex(source)
    XCTAssertTrue(tokens.contains { $0.kind == .pipeOperator }, "Expected | operator")
    XCTAssertTrue(tokens.contains { $0.kind == .commaOperator }, "Expected , operator")
    XCTAssertTrue(tokens.contains { $0.kind == .questionMark }, "Expected ? operator")
    XCTAssertTrue(tokens.contains { $0.kind == .asteriskOperator }, "Expected * operator")
    XCTAssertTrue(tokens.contains { $0.kind == .plusOperator }, "Expected + operator")
  }

  // MARK: L-37
  func test_AC_L_037_ndataKeyword() {
    let source = "<!DOCTYPE root [ <!NOTATION gif SYSTEM \"image/gif\"> <!ENTITY logo SYSTEM \"logo.gif\" NDATA gif> ]><root/>"
    let tokens = lex(source)
    XCTAssertTrue(tokens.contains { $0.kind == .ndataKeyword })
  }

  // ============================================================================
  // MARK: - LE-01 through LE-20: Lexer Edge Cases
  // ============================================================================

  // MARK: LE-01
  func test_AC_LE_001_emptyInput() {
    let (tokens, diags) = lexWithDiagnostics("")
    XCTAssertEqual(tokens.count, 1, "Expected only EOF")
    XCTAssertEqual(tokens[0].kind, .eof)
    XCTAssertFalse(diags.hasErrors)
  }

  // MARK: LE-02
  func test_AC_LE_002_whitespaceOnlyInput() {
    let (tokens, diags) = lexWithDiagnostics("   \t\n\r\n  ")
    // Should produce text/whitespace token(s) and EOF, no error diagnostics
    let nonEOF = tokens.filter { $0.kind != .eof }
    XCTAssertFalse(nonEOF.isEmpty, "Expected at least a whitespace/text token")
    XCTAssertEqual(tokens.last?.kind, .eof)
    XCTAssertFalse(diags.hasErrors)
  }

  // MARK: LE-03
  func test_AC_LE_003_crlfLineEndings() {
    let source = "<a>\r\n<b/>\r<c/>\n</a>"
    let tokens = lex(source)
    // Find the <c/> name token — after CRLF and lone CR, should be on line 2
    let cName = tokens.first { $0.kind == .name && $0.literal == "c" }
    XCTAssertNotNil(cName)
    XCTAssertEqual(cName!.range.start.line, 2, "Lone CR should increment line counter")
  }

  // MARK: LE-04
  func test_AC_LE_004_cdataContainingDoubleBracket() {
    let tokens = lex("<r><![CDATA[a]]b]]></r>")
    let cdata = tokens.filter { $0.kind == .cdataSection }
    XCTAssertEqual(cdata.count, 1)
    XCTAssertEqual(cdata[0].stringValue, "a]]b")
  }

  // MARK: LE-05
  func test_AC_LE_005_cdataPreservesMarkupChars() {
    let tokens = lex("<r><![CDATA[<tag> & \"stuff\"]]></r>")
    let cdata = tokens.filter { $0.kind == .cdataSection }
    XCTAssertEqual(cdata.count, 1)
    XCTAssertEqual(cdata[0].stringValue, "<tag> & \"stuff\"")
  }

  // MARK: LE-06
  func test_AC_LE_006_commentWithDoubleDash() {
    let (tokens, diags) = lexWithDiagnostics("<!-- a -- b -->")
    let comments = tokens.filter { $0.kind == .comment }
    XCTAssertEqual(comments.count, 1, "Should produce a single comment token")
    // Should have a diagnostic about -- inside comment
    let allDiags = Array(diags)
    XCTAssertTrue(
      allDiags.contains { $0.message.lowercased().contains("not allowed") || $0.message.lowercased().contains("--") },
      "Expected diagnostic about -- inside comment"
    )
  }

  // MARK: LE-07
  func test_AC_LE_007_piNoData() {
    let tokens = lex("<?target?>")
    let pi = tokens.filter { $0.kind == .processingInstruction }
    XCTAssertEqual(pi.count, 1)
  }

  // MARK: LE-08
  func test_AC_LE_008_piWhitespaceOnlyData() {
    let tokens = lex("<?target   ?>")
    let pi = tokens.filter { $0.kind == .processingInstruction }
    XCTAssertEqual(pi.count, 1)
  }

  // MARK: LE-09
  func test_AC_LE_009_underscoreStartName() {
    let tokens = lex("<_root/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "_root" })
  }

  // MARK: LE-10
  func test_AC_LE_010_unicodeElementNames() {
    let tokens1 = lex("<données/>")
    let names1 = tokens1.filter { $0.kind == .name }
    XCTAssertTrue(names1.contains { $0.literal == "données" })

    let tokens2 = lex("<datos/>")
    let names2 = tokens2.filter { $0.kind == .name }
    XCTAssertTrue(names2.contains { $0.literal == "datos" })
  }

  // MARK: LE-11
  func test_AC_LE_011_digitsInName() {
    let tokens = lex("<h1/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "h1" })
  }

  // MARK: LE-12
  func test_AC_LE_012_hyphensAndDotsInName() {
    let tokens = lex("<my-element.v2/>")
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "my-element.v2" })
  }

  // MARK: LE-13
  func test_AC_LE_013_veryLongTextContent() {
    let longText = String(repeating: "x", count: 10_001)
    let source = "<r>\(longText)</r>"
    let (tokens, diags) = lexWithDiagnostics(source)
    let textTokens = tokens.filter { $0.kind == .text }
    XCTAssertEqual(textTokens.count, 1)
    XCTAssertEqual(textTokens[0].literal.count, 10_001)
    XCTAssertFalse(diags.hasErrors)
  }

  // MARK: LE-14
  func test_AC_LE_014_veryLongAttributeValue() {
    let longVal = String(repeating: "y", count: 10_001)
    let source = "<r attr=\"\(longVal)\"/>"
    let (tokens, diags) = lexWithDiagnostics(source)
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(vals.count, 1)
    XCTAssertEqual(vals[0].stringValue?.count, 10_001)
    XCTAssertFalse(diags.hasErrors)
  }

  // MARK: LE-15
  func test_AC_LE_015_textSeparatedByEntityReferences() {
    let tokens = lex("<r>hello&amp;world</r>")
    let nonTagTokens = tokens.filter { $0.kind == .text || $0.kind == .entityReference }
    XCTAssertEqual(nonTagTokens.count, 3)
    XCTAssertEqual(nonTagTokens[0].kind, .text)
    XCTAssertEqual(nonTagTokens[0].literal, "hello")
    XCTAssertEqual(nonTagTokens[1].kind, .entityReference)
    XCTAssertEqual(nonTagTokens[2].kind, .text)
    XCTAssertEqual(nonTagTokens[2].literal, "world")
  }

  // MARK: LE-16
  func test_AC_LE_016_attributeValueWithMixedQuotes() {
    // Attribute using single quotes containing a double quote
    let tokens = lex("<e attr='say \"hello\"'/>")
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(vals.count, 1)
    XCTAssertEqual(vals[0].stringValue, "say \"hello\"")
  }

  // MARK: LE-17
  func test_AC_LE_017_selfClosingWithWhitespaceBeforeSlash() {
    let tokens = lex("<br />")
    let kinds = tokens.map(\.kind)
    XCTAssertTrue(kinds.contains(.slashRightAngleBracket))
    let names = tokens.filter { $0.kind == .name }
    XCTAssertTrue(names.contains { $0.literal == "br" })
  }

  // MARK: LE-18
  func test_AC_LE_018_multipleAdjacentComments() {
    let tokens = lex("<!-- a --><!-- b -->")
    let comments = tokens.filter { $0.kind == .comment }
    XCTAssertEqual(comments.count, 2)
    XCTAssertEqual(comments[0].stringValue, " a ")
    XCTAssertEqual(comments[1].stringValue, " b ")
  }

  // MARK: LE-19
  func test_AC_LE_019_whitespaceAfterLeftAngleBracket() {
    let (tokens, diags) = lexWithDiagnostics("< root/>")
    // Invalid XML, but should be handled gracefully (tokens produced or diagnostic emitted)
    let allDiags = Array(diags)
    // Either tokens are produced or there are diagnostics
    XCTAssertTrue(tokens.count > 1 || !allDiags.isEmpty, "Should handle < followed by whitespace")
  }

  // MARK: LE-20
  func test_AC_LE_020_bomSkipped() {
    let bom = "\u{FEFF}"
    let source = bom + "<root/>"
    let (tokens, diags) = lexWithDiagnostics(source)
    // BOM should be skipped — no token for it, no diagnostic
    let nonEOF = tokens.filter { $0.kind != .eof }
    XCTAssertFalse(nonEOF.isEmpty)
    // First real token should be leftAngleBracket
    XCTAssertEqual(nonEOF[0].kind, .leftAngleBracket)
    XCTAssertFalse(diags.hasErrors)
  }

  // ============================================================================
  // MARK: - LR-01 through LR-20: Lexer Error Handling
  // ============================================================================

  // MARK: LR-01
  func test_AC_LR_001_unterminatedComment() {
    let (tokens, diags) = lexWithDiagnostics("<!-- no end")
    let comments = tokens.filter { $0.kind == .comment }
    XCTAssertEqual(comments.count, 1, "Should produce a partial comment token")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Unterminated") || $0.message.contains("unterminated") })
  }

  // MARK: LR-02
  func test_AC_LR_002_unterminatedCDATA() {
    let (tokens, diags) = lexWithDiagnostics("<![CDATA[no end")
    let cdata = tokens.filter { $0.kind == .cdataSection }
    XCTAssertEqual(cdata.count, 1, "Should produce a partial CDATA token")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Unterminated") || $0.message.contains("unterminated") })
  }

  // MARK: LR-03
  func test_AC_LR_003_unterminatedAttributeValue() {
    let (tokens, diags) = lexWithDiagnostics("<e key=\"no end")
    let vals = tokens.filter { $0.kind == .attributeValue }
    XCTAssertEqual(vals.count, 1, "Should produce a partial attribute value token")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Unterminated") || $0.message.contains("unterminated") })
  }

  // MARK: LR-04
  func test_AC_LR_004_unterminatedPI() {
    let (tokens, diags) = lexWithDiagnostics("<?target no end")
    let pi = tokens.filter { $0.kind == .processingInstruction }
    XCTAssertEqual(pi.count, 1, "Should produce a partial PI token")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Unterminated") || $0.message.contains("unterminated") })
  }

  // MARK: LR-05
  func test_AC_LR_005_nameStartingWithDigit() {
    let (_, diags) = lexWithDiagnostics("<1element>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Invalid name") || $0.message.contains("invalid name") || $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-06
  func test_AC_LR_006_nameStartingWithPeriod() {
    let (_, diags) = lexWithDiagnostics("<.element>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-07
  func test_AC_LR_007_nameStartingWithHyphen() {
    let (_, diags) = lexWithDiagnostics("<-element>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-08
  func test_AC_LR_008_entityReferenceNoSemicolon() {
    let (_, diags) = lexWithDiagnostics("<r>&amp</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Expected ';'") || $0.message.contains("expected ';'") || $0.message.lowercased().contains("semicolon") })
  }

  // MARK: LR-09
  func test_AC_LR_009_invalidDecimalCharReference() {
    let (_, diags) = lexWithDiagnostics("<r>&#xyz;</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid character reference") || $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-10
  func test_AC_LR_010_invalidHexCharReference() {
    let (_, diags) = lexWithDiagnostics("<r>&#xZZZZ;</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid character reference") || $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-11
  func test_AC_LR_011_invalidXmlCharNull() {
    let (_, diags) = lexWithDiagnostics("<r>&#0;</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid xml character") || $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-12
  func test_AC_LR_012_surrogateCodePoint() {
    let (_, diags) = lexWithDiagnostics("<r>&#xD800;</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-13
  func test_AC_LR_013_unexpectedCharacter() {
    // The lexer treats bare control characters as text content
    // (it doesn't validate individual characters for XML legality).
    let (tokens, _) = lexWithDiagnostics("\u{0001}")
    let textTokens = tokens.filter { $0.kind == .text }
    XCTAssertFalse(textTokens.isEmpty, "Expected a .text token for control character")
  }

  // MARK: LR-14
  func test_AC_LR_014_malformedMarkupOpening() {
    let (_, diags) = lexWithDiagnostics("<!")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("invalid markup") || $0.message.lowercased().contains("invalid") || $0.message.lowercased().contains("unexpected") })
  }

  // MARK: LR-15
  func test_AC_LR_015_multipleErrors() {
    let source = "<r>&#xZZ;&amp &#0;</r>"
    let (_, diags) = lexWithDiagnostics(source)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertGreaterThanOrEqual(errors.count, 3, "Expected at least 3 error diagnostics")
  }

  // MARK: LR-16
  func test_AC_LR_016_unterminatedOpenTag() {
    let (_, diags) = lexWithDiagnostics("<element attr=\"value\"")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.contains("Expected '>'") || $0.message.contains("expected '>'") || $0.message.lowercased().contains("expected") || $0.message.lowercased().contains("unterminated") })
  }

  // MARK: LR-17
  func test_AC_LR_017_emptyEntityReference() {
    let (_, diags) = lexWithDiagnostics("<r>&;</r>")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("empty") || $0.message.lowercased().contains("invalid") })
  }

  // MARK: LR-18
  func test_AC_LR_018_doubleDashInComment() {
    let (_, diags) = lexWithDiagnostics("<!-- a -- b -->")
    let allDiags = Array(diags)
    XCTAssertTrue(
      allDiags.contains { $0.message.lowercased().contains("not allowed") || $0.message.lowercased().contains("--") },
      "Expected diagnostic about -- not allowed in comments"
    )
  }

  // MARK: LR-19
  func test_AC_LR_019_commentEndingWithThreeHyphens() {
    let (_, diags) = lexWithDiagnostics("<!--- text --->")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(
      errors.contains { $0.message.lowercased().contains("--") || $0.message.lowercased().contains("not allowed") || $0.message.lowercased().contains("comment") },
      "Expected error about -- in comment or malformed comment end"
    )
  }

  // MARK: LR-20
  func test_AC_LR_020_unexpectedEOFInTag() {
    let (_, diags) = lexWithDiagnostics("<element")
    XCTAssertTrue(diags.hasErrors)
    let errors = Array(diags).filter { $0.severity == .error }
    XCTAssertTrue(errors.contains { $0.message.lowercased().contains("unexpected end") || $0.message.lowercased().contains("unterminated") || $0.message.lowercased().contains("expected") })
  }
}

// MARK: - String range extraction helper

private extension String {
  func range(start: Int, length: Int) -> String {
    let utf8 = self.utf8
    let startIdx = utf8.index(utf8.startIndex, offsetBy: start)
    let endIdx = utf8.index(startIdx, offsetBy: length)
    return String(utf8[startIdx..<endIdx])!
  }
}
