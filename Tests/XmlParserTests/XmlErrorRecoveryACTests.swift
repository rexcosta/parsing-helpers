import XCTest
import XmlParser
import ParserCore

// MARK: - PR-01 through PR-23: Parser Error Recovery

final class XmlErrorRecoveryACTests: XCTestCase {

    private let parser = XmlParser()

    private func extractRoot(_ result: XmlParseResult) -> XmlValue? {
        guard case let .document(_, _, _, root, _) = result.value else { return nil }
        return root
    }

    // MARK: - PR-01: Mismatched tags produce error and parser recovers
    func test_PR01_mismatchedTags() {
        let result = parser.parse("<a></b>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.mismatchedCloseTag.rawValue ||
                $0.message.lowercased().contains("mismatched") ||
                $0.message.lowercased().contains("mismatch")
            )
        })
    }

    // MARK: - PR-02: Unclosed tag at EOF produces error and partial AST
    func test_PR02_unclosedTagAtEOF() {
        let result = parser.parse("<root><child>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.unclosedElement.rawValue ||
                $0.message.lowercased().contains("unclosed")
            )
        })
        // Should still produce a partial AST
        XCTAssertNotNil(result.ast)
    }

    // MARK: - PR-03: Missing attribute value produces error
    func test_PR03_missingAttributeValue() {
        let result = parser.parse("<elem attr=></elem>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error || $0.severity == .warning
        })
    }

    /// The attributes of the root element, as `name=value`.
    private func attributes(_ result: XmlParseResult) -> [String] {
        guard case let .element(_, _, _, attributes, _) = extractRoot(result) else { return ["no element"] }
        return attributes.map { "\($0.localName)=\($0.value)" }
    }

    // MARK: - PR-03: An attribute without a value is dropped, and nothing else
    func test_PR03_attributeIsDropped() {
        let texts: [(String, [String])] = [
            ("<a b=/>", []), ("<a b=></a>", []), ("<a b = />", []), ("<a b= c=\"2\"/>", ["c=2"]), ("<a b=\n  c = '2' d='3'/>", ["c=2", "d=3"]),
            ("<a b= b='1'/>", ["b=1"]), ("<a b='1' c=/>", ["b=1"]), ("<a xmlns= b='1'/>", ["b=1"]),
        ]
        for (text, attributes) in texts {
            let result = parser.parse(text)
            XCTAssertEqual(self.attributes(result), attributes, text)
            XCTAssertEqual(result.diagnostics.map(\.code), [XmlDiagnosticCode.expectedAttributeValue.rawValue], text)
            XCTAssertEqual(result.diagnostics.all.first?.message.hasPrefix("Expected attribute value"), true, text)
            XCTAssertEqual(result.ast?.children.first?.children.count, attributes.count, text)
        }
    }

    // MARK: - PR-04: Duplicate attribute produces error
    func test_PR04_duplicateAttribute() {
        let result = parser.parse("<elem a=\"1\" a=\"2\"/>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.code == XmlDiagnosticCode.duplicateAttribute.rawValue ||
            $0.message.lowercased().contains("duplicate")
        })
    }

    // MARK: - PR-05: Invalid nesting produces mismatched tag error
    func test_PR05_invalidNesting() {
        let result = parser.parse("<b><i></b></i>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.mismatchedCloseTag.rawValue ||
                $0.message.lowercased().contains("mismatched") ||
                $0.message.lowercased().contains("mismatch")
            )
        })
    }

    // MARK: - PR-06: No root element produces error
    func test_PR06_noRootElement() {
        let result = parser.parse("<!-- comment --><?pi?>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.message.lowercased().contains("root") ||
                $0.message.lowercased().contains("empty") ||
                $0.code == XmlDiagnosticCode.emptyDocument.rawValue
            )
        })
    }

    // MARK: - PR-07: Multiple root elements produces error
    func test_PR07_multipleRootElements() {
        let result = parser.parse("<a/><b/>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.multipleRootElements.rawValue ||
                $0.code == XmlDiagnosticCode.trailingContent.rawValue ||
                $0.message.lowercased().contains("multiple root") ||
                $0.message.lowercased().contains("trailing")
            )
        })
    }

    // MARK: - PR-08: Trailing content after root produces error
    func test_PR08_trailingContent() {
        let result = parser.parse("<root/>extra text")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.trailingContent.rawValue ||
                $0.message.lowercased().contains("trailing")
            )
        })
    }

    // MARK: - PR-09: Missing > in close tag produces error
    func test_PR09_missingCloseAngle() {
        let result = parser.parse("<root></root")
        XCTAssertTrue(result.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.expectedClosingAngleBracket.rawValue ||
                $0.code == XmlDiagnosticCode.unclosedElement.rawValue ||
                $0.code == XmlDiagnosticCode.unexpectedEndOfInput.rawValue ||
                $0.message.contains(">") ||
                $0.message.lowercased().contains("expected")
            )
        })
    }

    // MARK: - PR-10: Unquoted attribute value produces warning
    func test_PR10_unquotedAttributeValue() {
        let result = parser.parse("<elem attr=value></elem>")
        XCTAssertTrue(result.diagnostics.contains {
            ($0.severity == .warning || $0.severity == .error) && (
                $0.message.lowercased().contains("not quoted") ||
                $0.message.lowercased().contains("unquoted") ||
                $0.message.lowercased().contains("attribute value") ||
                $0.code == XmlDiagnosticCode.expectedAttributeValue.rawValue
            )
        })
    }

    // MARK: - PR-10: An unquoted value goes up to the next space or the end of the tag
    func test_PR10_unquotedValues() {
        let texts: [(String, [String], unquoted: [String])] = [
            ("<a b=1 c=\"2\"/>", ["b=1", "c=2"], ["1"]), ("<a b=x-1/>", ["b=x-1"], ["x-1"]), ("<a b=x></a>", ["b=x"], ["x"]),
            ("<a b = x\n c='2' ></a>", ["b=x", "c=2"], ["x"]), ("<a b=1 c=2 d=3/>", ["b=1", "c=2", "d=3"], ["1", "2", "3"]),
            ("<a b=http://x.org/?c=1&amp;d=2 e='3'/>", ["b=http://x.org/?c=1&d=2", "e=3"], ["http://x.org/?c=1&amp;d=2"]),
            ("<a b=gr\u{f6}\u{df}e\"' c='2'/>", ["b=gr\u{f6}\u{df}e\"'", "c=2"], ["gr\u{f6}\u{df}e\"'"]), ("<a b==/>", ["b=="], ["="]),
            ("<a b=c=\"2\"/>", ["b=c=\"2\""], ["c=\"2\""]), ("<a b=/x/y/>", ["b=/x/y"], ["/x/y"]), ("<a b= 1=2/>", ["b=1=2"], ["1=2"]),
        ]
        for (text, attributes, unquoted) in texts {
            let result = parser.parse(text)
            XCTAssertEqual(self.attributes(result), attributes, text)
            XCTAssertEqual(result.diagnostics.map(\.message), unquoted.map { _ in "Attribute value not quoted" }, text)
            XCTAssertEqual(result.diagnostics.map { $0.range.substring(from: text) }, unquoted, text)
            XCTAssertEqual(result.tokens.map(\.literal).joined(), text)
        }
    }

    /// A closing tag and a DOCTYPE have no attributes, so a `=` begins no value there.
    func test_PR10_noUnquotedValuesElsewhere() {
        for text in ["<a></a b=c>", "<a/><!DOCTYPE b c=d>", "<?xml version='1.0'?><!DOCTYPE b c=d><b/>"] {
            let result = parser.parse(text)
            XCTAssertFalse(result.diagnostics.contains { $0.code == XmlDiagnosticCode.expectedAttributeValue.rawValue }, text)
            XCTAssertTrue(result.hasErrors, text)
        }
    }

    func test_PR10_unquotedValuesInTheDeclaration() {
        let result = parser.parse("<?xml version=1.0 encoding=UTF-8?><a/>")
        guard case let .document(declaration, _, _, root, _) = result.value else { return XCTFail("No document") }
        XCTAssertEqual(declaration, XmlDeclaration(version: "1.0", encoding: "UTF-8", standalone: nil))
        XCTAssertNotNil(root)
        XCTAssertEqual(result.diagnostics.map(\.message), ["Attribute value not quoted", "Attribute value not quoted"])
    }

    // MARK: - PR-11: Unescaped & in text produces error
    func test_PR11_unescapedAmpersand() {
        let result = parser.parse("<root>a & b</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.unescapedAmpersand.rawValue ||
                $0.message.lowercased().contains("unescaped") ||
                $0.message.contains("&")
            )
        })
    }

    // MARK: - PR-12: Unescaped < in text produces error
    func test_PR12_unescapedLessThan() {
        let result = parser.parse("<root>a < b</root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.unescapedLessThan.rawValue ||
                $0.message.lowercased().contains("unescaped") ||
                $0.message.contains("<")
            )
        })
    }

    // MARK: - PR-13: Error position accuracy on line 5
    func test_PR13_errorPositionAccuracy() {
        let input = "<root>\n<a/>\n<b/>\n<c/>\n<d></e>\n</root>"
        let result = parser.parse(input)
        XCTAssertTrue(result.hasErrors)
        // The mismatch is on line 5 (0-indexed: line 4)
        let errorOnLine5 = result.diagnostics.contains {
            $0.severity == .error && ($0.range.start.line == 4)
        }
        XCTAssertTrue(errorOnLine5, "Expected error on line 5 (0-indexed: 4)")
    }

    // MARK: - PR-14: Multiple errors in single document (at least 3)
    func test_PR14_multipleErrors() {
        // mismatched tag, duplicate attribute, unescaped ampersand
        let input = "<root a=\"1\" a=\"2\">a & b<x></y></root>"
        let result = parser.parse(input)
        XCTAssertGreaterThanOrEqual(result.diagnostics.errors.count, 3)
    }

    // MARK: - PR-15: Unclosed root with children produces partial AST
    func test_PR15_unclosedRootWithChildren() {
        let result = parser.parse("<root><a/><b/>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertNotNil(result.ast)
        // Should still contain the parsed children
        let root = extractRoot(result)
        if case let .element(_, _, _, _, children) = root {
            XCTAssertGreaterThanOrEqual(children.count, 2)
        }
    }

    // MARK: - PR-16: Close tag with attributes produces error
    func test_PR16_closeTagWithAttributes() {
        let result = parser.parse("<root></root attr=\"val\">")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.attributeNotAllowedOnCloseTag.rawValue ||
                $0.message.lowercased().contains("attribute") ||
                $0.message.lowercased().contains("close tag")
            )
        })
    }

    // MARK: - PR-17: XML declaration with unknown attributes produces error
    func test_PR17_xmlDeclUnknownAttributes() {
        let result = parser.parse("<?xml version=\"1.0\" foo=\"bar\"?><root/>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.unknownXmlDeclAttribute.rawValue ||
                $0.message.lowercased().contains("unknown") ||
                $0.message.lowercased().contains("foo")
            )
        })
    }

    // MARK: - PR-18: DTD with syntax errors produces partial DTD and diagnostics
    func test_PR18_dtdSyntaxErrors() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT ]><root/>")
        XCTAssertTrue(result.hasErrors)
        // Should still produce some result (partial DTD or at least parse continues)
        XCTAssertNotNil(result.ast)
    }

    // MARK: - PR-19: Well-formed fragment (no root) produces diagnostics and partial AST
    func test_PR19_noRootFragment() {
        let result = parser.parse("<!-- comment -->text<?pi?>")
        XCTAssertTrue(result.hasErrors)
        XCTAssertNotNil(result.ast)
    }

    // MARK: - PR-20: Undeclared namespace prefix produces error
    func test_PR20_undeclaredNamespacePrefix() {
        let result = parser.parse("<ns:a/><b xmlns:ns=\"uri\"/>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.undeclaredNamespacePrefix.rawValue ||
                $0.message.lowercased().contains("undeclared namespace") ||
                $0.message.lowercased().contains("undeclared prefix")
            )
        })
    }

    // MARK: - PR-21: Whitespace tokens in tag reproduce exact source
    func test_PR21_whitespaceTokensInTag() {
        let input = "<root  attr = \"val\" ></root>"
        let result = parser.parse(input)
        // Concatenate all token literals to reproduce original source
        let reconstructed = result.tokens.map { $0.literal }.joined()
        XCTAssertEqual(reconstructed, input)
    }

    // MARK: - PR-22: XML declaration inside element content produces error
    func test_PR22_xmlDeclInsideContent() {
        let result = parser.parse("<root><?xml version=\"1.0\"?></root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.xmlDeclNotAtStart.rawValue ||
                $0.code == XmlDiagnosticCode.reservedPITarget.rawValue ||
                $0.message.lowercased().contains("xml declaration") ||
                $0.message.lowercased().contains("xml")
            )
        })
    }

    // MARK: - PR-23: DOCTYPE after root element produces error
    func test_PR23_doctypeAfterRoot() {
        let result = parser.parse("<root/><!DOCTYPE root>")
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.trailingContent.rawValue ||
                $0.code == XmlDiagnosticCode.invalidDoctypeDeclaration.rawValue ||
                $0.message.lowercased().contains("doctype") ||
                $0.message.lowercased().contains("trailing")
            )
        })
    }
}
