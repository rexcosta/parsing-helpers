import XCTest
@testable import XmlParser
import ParserCore

final class XmlLexerTests: XCTestCase {

    private func tokenize(_ source: String) -> [XmlToken] {
        var lexer = XmlLexer(source)
        return lexer.tokenize()
    }

    private func tokenizeWithDiagnostics(_ source: String) -> ([XmlToken], DiagnosticCollection) {
        var lexer = XmlLexer(source)
        let tokens = lexer.tokenize()
        return (tokens, lexer.diagnostics)
    }

    // MARK: - L-01: Open tag tokens
    func test_openTag() {
        let tokens = tokenize("<root>")
        let kinds = tokens.map(\.kind)
        XCTAssertEqual(kinds, [.leftAngleBracket, .name, .rightAngleBracket, .eof])
        XCTAssertEqual(tokens[1].literal, "root")
    }

    // MARK: - L-02: Close tag tokens
    func test_closeTag() {
        let tokens = tokenize("</root>")
        let kinds = tokens.map(\.kind)
        XCTAssertEqual(kinds, [.leftAngleBracketSlash, .name, .rightAngleBracket, .eof])
        XCTAssertEqual(tokens[1].literal, "root")
    }

    // MARK: - L-03: Self-closing tag
    func test_selfClosingTag() {
        let tokens = tokenize("<br/>")
        let kinds = tokens.map(\.kind)
        XCTAssertEqual(kinds, [.leftAngleBracket, .name, .slashRightAngleBracket, .eof])
        XCTAssertEqual(tokens[1].literal, "br")
    }

    // MARK: - L-04: Attribute with double quotes
    func test_attributeDoubleQuotes() {
        let tokens = tokenize("<e key=\"value\"/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertEqual(names.count, 2) // e, key
        XCTAssertEqual(names[1].literal, "key")
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertEqual(vals[0].stringValue, "value")
        XCTAssertTrue(vals[0].literal.contains("\""))
    }

    // MARK: - L-05: Attribute with single quotes
    func test_attributeSingleQuotes() {
        let tokens = tokenize("<e key='value'/>")
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertEqual(vals[0].stringValue, "value")
    }

    // MARK: - L-06: Text content
    func test_textContent() {
        let tokens = tokenize("<r>Hello World</r>")
        let textTokens = tokens.filter { $0.kind == .text }
        XCTAssertEqual(textTokens.count, 1)
        XCTAssertEqual(textTokens[0].stringValue, "Hello World")
    }

    // MARK: - L-07: CDATA section
    func test_cdataSection() {
        let tokens = tokenize("<![CDATA[content]]>")
        let cdata = tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdata.count, 1)
        XCTAssertEqual(cdata[0].stringValue, "content")
        XCTAssertTrue(cdata[0].literal.hasPrefix("<![CDATA["))
        XCTAssertTrue(cdata[0].literal.hasSuffix("]]>"))
    }

    // MARK: - L-08: Comment
    func test_comment() {
        let tokens = tokenize("<!-- comment text -->")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 1)
        XCTAssertEqual(comments[0].stringValue, " comment text ")
    }

    // MARK: - L-09: Processing instruction
    func test_processingInstruction() {
        let tokens = tokenize("<?target data?>")
        let pis = tokens.filter { $0.kind == .processingInstruction }
        XCTAssertEqual(pis.count, 1)
        // stringValue encodes "target\0data"
        let combined = pis[0].stringValue ?? ""
        XCTAssertTrue(combined.hasPrefix("target"))
    }

    // MARK: - L-10: XML declaration
    func test_xmlDeclaration() {
        let tokens = tokenize("<?xml version=\"1.0\"?>")
        XCTAssertEqual(tokens[0].kind, .xmlDeclOpen)
        XCTAssertTrue(tokens.contains(where: { $0.kind == .piClose }))
    }

    // MARK: - L-11: Namespace-prefixed name
    func test_namespacePrefixedName() {
        let tokens = tokenize("<ns:local/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "ns:local" }))
    }

    // MARK: - L-14/L-15: Built-in entity references
    func test_builtinEntityReferences() {
        let source = "<r>&amp;&lt;&gt;&apos;&quot;</r>"
        let tokens = tokenize(source)
        let refs = tokens.filter { $0.kind == .entityReference }
        XCTAssertEqual(refs.count, 5)
        XCTAssertEqual(refs[0].stringValue, "&")
        XCTAssertEqual(refs[0].literal, "&amp;")
        XCTAssertEqual(refs[1].stringValue, "<")
        XCTAssertEqual(refs[2].stringValue, ">")
        XCTAssertEqual(refs[3].stringValue, "'")
        XCTAssertEqual(refs[4].stringValue, "\"")
    }

    // MARK: - L-16: Decimal character reference
    func test_decimalCharRef() {
        let tokens = tokenize("<r>&#65;</r>")
        let refs = tokens.filter { $0.kind == .charReference }
        XCTAssertEqual(refs.count, 1)
        XCTAssertEqual(refs[0].stringValue, "A")
    }

    // MARK: - L-17: Hex character reference
    func test_hexCharRef() {
        let tokens = tokenize("<r>&#x41;</r>")
        let refs = tokens.filter { $0.kind == .charReference }
        XCTAssertEqual(refs.count, 1)
        XCTAssertEqual(refs[0].stringValue, "A")
    }

    // MARK: - L-18: User-defined entity reference
    func test_userDefinedEntityRef() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<r>&myEntity;</r>")
        let refs = tokens.filter { $0.kind == .entityReference }
        XCTAssertEqual(refs.count, 1)
        XCTAssertEqual(refs[0].literal, "&myEntity;")
        // The lexer does not report undeclared entity errors for non-builtin
        // entities; the parser handles that after checking the DTD entity map.
        XCTAssertFalse(diagnostics.hasErrors)
    }

    // MARK: - L-20: DOCTYPE token
    func test_doctypeOpen() {
        let tokens = tokenize("<!DOCTYPE root>")
        XCTAssertTrue(tokens.contains(where: { $0.kind == .doctypeOpen }))
    }

    // MARK: - L-28: Whitespace tokens preserve source
    func test_whitespaceTokensConcatenation() {
        let source = "<root  attr = \"val\" >"
        let tokens = tokenize(source)
        let reconstructed = tokens.filter { !$0.isEOF }.map(\.literal).joined()
        XCTAssertEqual(reconstructed, source)
    }

    // MARK: - L-29: Multiline position tracking
    func test_multilinePositionTracking() {
        let source = "<a>\n<b/>\n</a>"
        let tokens = tokenize(source)
        // Find the <b/> — the name token for b should be on line 1
        let bName = tokens.first(where: { $0.kind == .name && $0.literal == "b" })
        XCTAssertNotNil(bName)
        XCTAssertEqual(bName?.range.start.line, 1)
    }

    // MARK: - L-30: Byte offset correctness
    func test_byteOffsetsCorrect() {
        let source = "<root/>"
        let tokens = tokenize(source)
        for token in tokens where !token.isEOF {
            let extracted = token.range.substring(from: source)
            XCTAssertEqual(extracted, token.literal, "Token \(token.kind) literal mismatch")
        }
    }

    // MARK: - L-31: EOF token
    func test_eofToken() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<root/>")
        XCTAssertEqual(tokens.last?.kind, .eof)
        XCTAssertFalse(diagnostics.hasErrors)
    }

    // MARK: - L-33: Euro sign char reference
    func test_euroSignCharRef() {
        let tokens = tokenize("<r>&#x20AC;</r>")
        let refs = tokens.filter { $0.kind == .charReference }
        XCTAssertEqual(refs.count, 1)
        XCTAssertEqual(refs[0].stringValue, "\u{20AC}")
    }

    // MARK: - LE-01: Empty input
    func test_emptyInput() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("")
        XCTAssertEqual(tokens.count, 1)
        XCTAssertEqual(tokens[0].kind, .eof)
        XCTAssertFalse(diagnostics.hasErrors)
    }

    // MARK: - LE-02: Whitespace-only input
    func test_whitespaceOnlyInput() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("   \n\t  ")
        // Should have text (whitespace) and EOF
        let nonEof = tokens.filter { !$0.isEOF }
        XCTAssertTrue(nonEof.count >= 1)
        XCTAssertFalse(diagnostics.hasErrors)
    }

    // MARK: - LE-03: CRLF line endings
    func test_crlfLineEndings() {
        let source = "<a>\r\n<b/>\r\n</a>"
        let tokens = tokenize(source)
        let bName = tokens.first(where: { $0.kind == .name && $0.literal == "b" })
        XCTAssertNotNil(bName)
        XCTAssertEqual(bName?.range.start.line, 1)
    }

    // MARK: - LE-04: CDATA with ]] inside
    func test_cdataWithDoubleBrackets() {
        let tokens = tokenize("<![CDATA[a]]b]]>")
        let cdata = tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdata.count, 1)
        XCTAssertEqual(cdata[0].stringValue, "a]]b")
    }

    // MARK: - LE-05: CDATA preserves markup characters
    func test_cdataPreservesMarkup() {
        let tokens = tokenize("<![CDATA[<foo> & bar]]>")
        let cdata = tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdata[0].stringValue, "<foo> & bar")
    }

    // MARK: - LE-06: Comment with -- inside
    func test_commentWithDoubleDash() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<!-- a -- b -->")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 1)
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.first?.message.contains("not allowed") ?? false)
    }

    // MARK: - LE-07: PI with no data
    func test_piNoData() {
        let tokens = tokenize("<?target?>")
        let pis = tokens.filter { $0.kind == .processingInstruction }
        XCTAssertEqual(pis.count, 1)
    }

    // MARK: - LE-09: Name starting with underscore
    func test_nameStartingWithUnderscore() {
        let tokens = tokenize("<_root/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "_root" }))
    }

    // MARK: - LE-11: Name with digits
    func test_nameWithDigits() {
        let tokens = tokenize("<h1/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "h1" }))
    }

    // MARK: - LE-12: Name with hyphens and dots
    func test_nameWithHyphensAndDots() {
        let tokens = tokenize("<my-element.v2/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "my-element.v2" }))
    }

    // MARK: - LE-13: Very long text
    func test_veryLongText() {
        let longText = String(repeating: "a", count: 10_000)
        let source = "<r>\(longText)</r>"
        let tokens = tokenize(source)
        let textTokens = tokens.filter { $0.kind == .text }
        XCTAssertEqual(textTokens.count, 1)
        XCTAssertEqual(textTokens[0].stringValue?.count, 10_000)
    }

    // MARK: - LE-14: Very long attribute value
    func test_veryLongAttributeValue() {
        let longVal = String(repeating: "x", count: 10_000)
        let source = "<e attr=\"\(longVal)\"/>"
        let (tokens, diagnostics) = tokenizeWithDiagnostics(source)
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertEqual(vals[0].stringValue?.count, 10_000)
        XCTAssertFalse(diagnostics.hasErrors)
    }

    // MARK: - LE-15: Text separated by entity references
    func test_textSeparatedByEntityRefs() {
        let tokens = tokenize("<r>hello&amp;world</r>")
        // Should be: <, name(r), >, text(hello), entityRef(&), text(world), </,...
        let contentTokens = tokens.filter { $0.kind == .text || $0.kind == .entityReference }
        XCTAssertEqual(contentTokens.count, 3)
        XCTAssertEqual(contentTokens[0].kind, .text)
        XCTAssertEqual(contentTokens[0].stringValue, "hello")
        XCTAssertEqual(contentTokens[1].kind, .entityReference)
        XCTAssertEqual(contentTokens[1].stringValue, "&")
        XCTAssertEqual(contentTokens[2].kind, .text)
        XCTAssertEqual(contentTokens[2].stringValue, "world")
    }

    // MARK: - LE-17: Self-closing with whitespace before slash
    func test_selfClosingWithWhitespace() {
        let tokens = tokenize("<br />")
        let kinds = tokens.map(\.kind)
        XCTAssertTrue(kinds.contains(.slashRightAngleBracket))
    }

    // MARK: - LE-18: Multiple adjacent comments
    func test_multipleAdjacentComments() {
        let tokens = tokenize("<!-- a --><!-- b -->")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 2)
        XCTAssertEqual(comments[0].stringValue, " a ")
        XCTAssertEqual(comments[1].stringValue, " b ")
    }

    // MARK: - LE-20: BOM is skipped
    func test_bomSkipped() {
        let source = "\u{FEFF}<root/>"
        let (tokens, diagnostics) = tokenizeWithDiagnostics(source)
        XCTAssertFalse(diagnostics.hasErrors)
        XCTAssertTrue(tokens.contains(where: { $0.kind == .leftAngleBracket }))
    }

    // MARK: - LR-01: Unterminated comment
    func test_unterminatedComment() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<!-- no end")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 1)
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.first?.message.contains("Unterminated") ?? false)
    }

    // MARK: - LR-02: Unterminated CDATA
    func test_unterminatedCDATA() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<![CDATA[no end")
        let cdata = tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdata.count, 1)
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.first?.message.contains("Unterminated") ?? false)
    }

    // MARK: - LR-03: Unterminated attribute value
    func test_unterminatedAttributeValue() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<e key=\"no end")
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.first?.message.contains("Unterminated") ?? false)
    }

    // MARK: - LR-04: Unterminated PI
    func test_unterminatedPI() {
        let (tokens, diagnostics) = tokenizeWithDiagnostics("<?target no end")
        XCTAssertTrue(tokens.contains(where: { $0.kind == .processingInstruction }))
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.first?.message.contains("Unterminated") ?? false)
    }

    // MARK: - LR-08: Missing semicolon in entity ref
    func test_missingSemicolonEntityRef() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&amp</r>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("';'") }))
    }

    // MARK: - LR-09: Invalid character reference with non-digits
    func test_invalidCharRefNonDigits() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&#xyz;</r>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("Invalid character reference") }))
    }

    // MARK: - LR-10: Invalid hex char ref
    func test_invalidHexCharRef() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&#xZZZZ;</r>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("Invalid character reference") }))
    }

    // MARK: - LR-11: Char reference to null
    func test_charRefToNull() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&#0;</r>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("Invalid XML character") }))
    }

    // MARK: - LR-12: Surrogate char reference
    func test_surrogateCharRef() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&#xD800;</r>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("Invalid") }))
    }

    // MARK: - LR-14: Invalid <! markup
    func test_invalidBangMarkup() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<!INVALID>")
        XCTAssertTrue(diagnostics.hasErrors)
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("Invalid markup") }))
    }

    // MARK: - LR-15: Multiple errors
    func test_multipleErrors() {
        // Use actual lexer-level errors: missing semicolons
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&#xZZ;&#0;&amp</r>")
        XCTAssertTrue(diagnostics.errors.count >= 3)
    }

    // MARK: - LR-17: Empty entity reference
    func test_emptyEntityReference() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<r>&;</r>")
        XCTAssertTrue(diagnostics.hasErrors)
    }

    // MARK: - LR-18: Double dash in comment
    func test_doubleDashInCommentDiagnostic() {
        let (_, diagnostics) = tokenizeWithDiagnostics("<!-- a -- b -->")
        XCTAssertTrue(diagnostics.errors.contains(where: { $0.message.contains("not allowed") }))
    }

    // MARK: - Entity resolution in attribute values
    func test_entityResolutionInAttributeValue() {
        let tokens = tokenize("<e attr=\"a&amp;b\"/>")
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertEqual(vals[0].stringValue, "a&b")
    }

    // MARK: - Character reference in attribute value
    func test_charRefInAttributeValue() {
        let tokens = tokenize("<e attr=\"&#60;value&#62;\"/>")
        let vals = tokens.filter { $0.kind == .attributeValue }
        XCTAssertEqual(vals.count, 1)
        XCTAssertEqual(vals[0].stringValue, "<value>")
    }

    // MARK: - Empty comment
    func test_emptyComment() {
        let tokens = tokenize("<!---->")
        let comments = tokens.filter { $0.kind == .comment }
        XCTAssertEqual(comments.count, 1)
        XCTAssertEqual(comments[0].stringValue, "")
    }

    // MARK: - Empty CDATA
    func test_emptyCDATA() {
        let tokens = tokenize("<![CDATA[]]>")
        let cdata = tokens.filter { $0.kind == .cdataSection }
        XCTAssertEqual(cdata.count, 1)
        XCTAssertEqual(cdata[0].stringValue, "")
    }

    // MARK: - Whitespace character references
    func test_whitespaceCharRefs() {
        let tokens = tokenize("<r>&#9;&#10;&#13;</r>")
        let refs = tokens.filter { $0.kind == .charReference }
        XCTAssertEqual(refs.count, 3)
        XCTAssertEqual(refs[0].stringValue, "\t")
        XCTAssertEqual(refs[1].stringValue, "\n")
        XCTAssertEqual(refs[2].stringValue, "\r")
    }

    // MARK: - PI close token
    func test_piCloseToken() {
        let tokens = tokenize("<?xml version=\"1.0\"?>")
        XCTAssertTrue(tokens.contains(where: { $0.kind == .piClose }))
        XCTAssertEqual(tokens.first(where: { $0.kind == .piClose })?.literal, "?>")
    }

    // MARK: - xmlns attribute tokens
    func test_xmlnsAttributeTokens() {
        let tokens = tokenize("<root xmlns:prefix=\"uri\"/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "xmlns:prefix" }))
    }

    // MARK: - Default xmlns attribute
    func test_defaultXmlnsTokens() {
        let tokens = tokenize("<root xmlns=\"uri\"/>")
        let names = tokens.filter { $0.kind == .name }
        XCTAssertTrue(names.contains(where: { $0.literal == "xmlns" }))
    }
}
