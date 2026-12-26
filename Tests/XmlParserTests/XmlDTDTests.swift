import XCTest
import XmlParser
import ParserCore

// MARK: - DTD-01 through DTD-30: DOCTYPE, ELEMENT, ATTLIST, ENTITY, NOTATION

final class XmlDTDTests: XCTestCase {

    private let parser = XmlParser()

    private func extractDTD(_ result: XmlParseResult) -> DoctypeDeclaration? {
        guard case let .document(_, dtd, _, _, _) = result.value else { return nil }
        return dtd
    }

    // MARK: - DTD-01: Minimal DOCTYPE parses root element name
    func test_DTD01_minimalDoctype() {
        let result = parser.parse("<!DOCTYPE root><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.rootName, "root")
    }

    // MARK: - DTD-02: DOCTYPE with SYSTEM identifier
    func test_DTD02_doctypeWithSystemId() {
        let result = parser.parse("<!DOCTYPE root SYSTEM \"root.dtd\"><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.rootName, "root")
        XCTAssertEqual(dtd?.systemId, "root.dtd")
        XCTAssertNil(dtd?.publicId)
    }

    // MARK: - DTD-03: DOCTYPE with PUBLIC identifier
    func test_DTD03_doctypeWithPublicId() {
        let result = parser.parse("<!DOCTYPE root PUBLIC \"-//Example//DTD//EN\" \"root.dtd\"><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.publicId, "-//Example//DTD//EN")
        XCTAssertEqual(dtd?.systemId, "root.dtd")
    }

    // MARK: - DTD-03: The identifiers in single quotes
    func test_DTD03_singleQuotes() {
        let result = parser.parse("<!DOCTYPE root PUBLIC '-//Example//DTD//EN' 'root.dtd'><root/>")
        XCTAssertEqual(result.diagnostics.all, [])
        XCTAssertEqual(extractDTD(result)?.publicId, "-//Example//DTD//EN")
        XCTAssertEqual(extractDTD(result)?.systemId, "root.dtd")
    }

    // MARK: - DTD-04: DOCTYPE with internal subset
    func test_DTD04_doctypeWithInternalSubset() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT root (#PCDATA)> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.internalSubset.count, 1)
        guard case let .element(name, contentSpec) = dtd?.internalSubset[0] else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "root")
        XCTAssertTrue(contentSpec.lowercased().contains("pcdata"))
    }

    // MARK: - DTD-05: DOCTYPE with external ref and internal subset
    func test_DTD05_doctypeWithExternalAndInternal() {
        let result = parser.parse("<!DOCTYPE root SYSTEM \"root.dtd\" [ <!ENTITY extra \"value\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.systemId, "root.dtd")
        XCTAssertEqual(dtd?.internalSubset.count, 1)
        guard case let .entity(name, value, _, _, isParameter) = dtd?.internalSubset[0] else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(name, "extra")
        XCTAssertEqual(value, "value")
        XCTAssertFalse(isParameter)
    }

    // MARK: - DTD-06: ELEMENT with EMPTY content
    func test_DTD06_elementEmpty() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT br EMPTY> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "br")
        XCTAssertTrue(contentSpec.lowercased().contains("empty"))
    }

    // MARK: - DTD-07: ELEMENT with ANY content
    func test_DTD07_elementAny() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT container ANY> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "container")
        XCTAssertTrue(contentSpec.lowercased().contains("any"))
    }

    // MARK: - DTD-08: ELEMENT with #PCDATA
    func test_DTD08_elementPCDATA() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT title (#PCDATA)> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "title")
        XCTAssertTrue(contentSpec.contains("PCDATA") || contentSpec.contains("pcdata"))
    }

    // MARK: - DTD-09: ELEMENT with sequence content model
    func test_DTD09_elementSequence() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT person (name, age)> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "person")
        XCTAssertTrue(contentSpec.contains("name"))
        XCTAssertTrue(contentSpec.contains("age"))
    }

    // MARK: - DTD-10: ELEMENT with choice content model
    func test_DTD10_elementChoice() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT choice (a | b | c)> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "choice")
        XCTAssertTrue(contentSpec.contains("a"))
        XCTAssertTrue(contentSpec.contains("b"))
        XCTAssertTrue(contentSpec.contains("c"))
    }

    // MARK: - DTD-11: ELEMENT with occurrence indicators (+, *, ?)
    func test_DTD11_elementOccurrenceIndicators() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT items (item+)> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(_, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertTrue(contentSpec.contains("+"))
    }

    // MARK: - DTD-12: Mixed content model (#PCDATA | em | strong)*
    func test_DTD12_mixedContentModel() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT para (#PCDATA | em | strong)*> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .element(name, contentSpec) = dtd?.internalSubset.first else {
            XCTFail("Expected .element declaration"); return
        }
        XCTAssertEqual(name, "para")
        XCTAssertTrue(contentSpec.contains("PCDATA") || contentSpec.contains("pcdata"))
        XCTAssertTrue(contentSpec.contains("em"))
        XCTAssertTrue(contentSpec.contains("strong"))
    }

    // MARK: - DTD-13: ATTLIST declaration
    func test_DTD13_attlistDeclaration() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST img src CDATA #REQUIRED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(elementName, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(elementName, "img")
        XCTAssertEqual(attributes.count, 1)
        XCTAssertEqual(attributes[0].name, "src")
        XCTAssertEqual(attributes[0].type, "CDATA")
        XCTAssertTrue(attributes[0].defaultDecl.contains("REQUIRED"))
    }

    // MARK: - DTD-14: ATTLIST with multiple attributes
    func test_DTD14_attlistMultipleAttributes() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST input type CDATA #IMPLIED value CDATA #IMPLIED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(elementName, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(elementName, "input")
        XCTAssertEqual(attributes.count, 2)
        XCTAssertEqual(attributes[0].name, "type")
        XCTAssertEqual(attributes[1].name, "value")
    }

    // MARK: - DTD-15: ATTLIST with type ID
    func test_DTD15_attlistTypeID() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST elem id ID #REQUIRED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes[0].type, "ID")
    }

    // MARK: - DTD-16: ATTLIST with type IDREF / IDREFS
    func test_DTD16_attlistTypeIDREF() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST elem ref IDREF #IMPLIED refs IDREFS #IMPLIED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes.count, 2)
        XCTAssertEqual(attributes[0].type, "IDREF")
        XCTAssertEqual(attributes[1].type, "IDREFS")
    }

    // MARK: - DTD-17: ATTLIST with enumerated type
    func test_DTD17_attlistEnumeratedType() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST color value (red | green | blue) \"red\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes.count, 1)
        let attr = attributes[0]
        XCTAssertEqual(attr.name, "value")
        XCTAssertTrue(attr.type.contains("red"))
        XCTAssertTrue(attr.type.contains("green"))
        XCTAssertTrue(attr.type.contains("blue"))
        XCTAssertTrue(attr.defaultDecl.contains("red"))
    }

    // MARK: - DTD-18: ATTLIST default #FIXED
    func test_DTD18_attlistFixed() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST elem attr CDATA #FIXED \"value\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertTrue(attributes[0].defaultDecl.contains("FIXED"))
        XCTAssertTrue(attributes[0].defaultDecl.contains("value"))
    }

    // MARK: - DTD-19: General ENTITY declaration
    func test_DTD19_generalEntity() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY copyright \"Copyright 2024\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .entity(name, value, _, _, isParameter) = dtd?.internalSubset.first else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(name, "copyright")
        XCTAssertEqual(value, "Copyright 2024")
        XCTAssertFalse(isParameter)
    }

    func test_DTD19_replacementTextKeepsReferences() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY a \"x&#33; &amp; &b;\"> <!ENTITY b \"y\"> ]><root/>")
        XCTAssertTrue(result.diagnostics.isEmpty)
        guard case let .entity(_, value, _, _, _) = extractDTD(result)?.internalSubset.first else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(value, "x! &amp; &b;")
    }

    func test_DTD19_marksNextToTheQuotes() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY a \"\u{301}x\u{600}\"> ]><root/>")
        guard case let .entity(_, value, _, _, _) = extractDTD(result)?.internalSubset.first else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(value.map { Array($0.unicodeScalars) }, ["\u{301}", "x", "\u{600}"])
    }

    // MARK: - DTD-20: General ENTITY with external reference
    func test_DTD20_entityExternalRef() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY logo SYSTEM \"logo.xml\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .entity(name, _, _, systemId, isParameter) = dtd?.internalSubset.first else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(name, "logo")
        XCTAssertEqual(systemId, "logo.xml")
        XCTAssertFalse(isParameter)
    }

    // MARK: - DTD-21: Parameter ENTITY declaration
    func test_DTD21_parameterEntity() {
        let result = parser.parse("<!DOCTYPE root [ <!ENTITY % common \"id ID #REQUIRED\"> ]><root/>")
        let dtd = extractDTD(result)
        guard case let .entity(name, value, _, _, isParameter) = dtd?.internalSubset.first else {
            XCTFail("Expected .entity declaration"); return
        }
        XCTAssertEqual(name, "common")
        XCTAssertEqual(value, "id ID #REQUIRED")
        XCTAssertTrue(isParameter)
    }

    // MARK: - DTD-22: NOTATION with SYSTEM
    func test_DTD22_notationSystem() {
        let result = parser.parse("<!DOCTYPE root [ <!NOTATION gif SYSTEM \"image/gif\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .notation(name, publicId, systemId) = dtd?.internalSubset.first else {
            XCTFail("Expected .notation declaration"); return
        }
        XCTAssertEqual(name, "gif")
        XCTAssertNil(publicId)
        XCTAssertEqual(systemId, "image/gif")
    }

    // MARK: - DTD-23: NOTATION with PUBLIC identifier
    func test_DTD23_notationPublic() {
        let result = parser.parse("<!DOCTYPE root [ <!NOTATION html PUBLIC \"-//W3C//DTD HTML//EN\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .notation(name, publicId, _) = dtd?.internalSubset.first else {
            XCTFail("Expected .notation declaration"); return
        }
        XCTAssertEqual(name, "html")
        XCTAssertEqual(publicId, "-//W3C//DTD HTML//EN")
    }

    // MARK: - DTD-24: Unparsed entity with NDATA
    func test_DTD24_unparsedEntity() {
        let result = parser.parse("<!DOCTYPE root [ <!NOTATION gif SYSTEM \"image/gif\"> <!ENTITY logo SYSTEM \"logo.gif\" NDATA gif> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        let entities = dtd!.internalSubset.filter {
            if case .entity = $0 { return true } else { return false }
        }
        XCTAssertFalse(entities.isEmpty)
        guard case let .entity(name, _, _, systemId, _) = entities.first else {
            XCTFail("Expected .entity"); return
        }
        XCTAssertEqual(name, "logo")
        XCTAssertEqual(systemId, "logo.gif")
    }

    // MARK: - DTD-25: DTD is a distinct section in the AST
    func test_DTD25_dtdInAST() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT root EMPTY> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        XCTAssertNotNil(result.ast)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
    }

    // MARK: - DTD-26: AST preserves order of declarations
    func test_DTD26_declarationOrder() {
        let result = parser.parse("<!DOCTYPE root [ <!ELEMENT root EMPTY> <!ATTLIST root id ID #REQUIRED> <!ENTITY copy \"(C)\"> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        XCTAssertNotNil(dtd)
        XCTAssertEqual(dtd?.internalSubset.count, 3)
        guard case .element = dtd?.internalSubset[0] else { XCTFail("First should be element"); return }
        guard case .attlist = dtd?.internalSubset[1] else { XCTFail("Second should be attlist"); return }
        guard case .entity = dtd?.internalSubset[2] else { XCTFail("Third should be entity"); return }
    }

    // MARK: - DTD-27: ATTLIST with NMTOKEN / NMTOKENS
    func test_DTD27_attlistNMTOKEN() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST elem tok NMTOKEN #IMPLIED toks NMTOKENS #IMPLIED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes.count, 2)
        XCTAssertEqual(attributes[0].type, "NMTOKEN")
        XCTAssertEqual(attributes[1].type, "NMTOKENS")
    }

    // MARK: - DTD-28: ATTLIST with ENTITY / ENTITIES
    func test_DTD28_attlistENTITY() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST elem ent ENTITY #IMPLIED ents ENTITIES #IMPLIED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes.count, 2)
        XCTAssertEqual(attributes[0].type, "ENTITY")
        XCTAssertEqual(attributes[1].type, "ENTITIES")
    }

    // MARK: - DTD-29: ATTLIST with NOTATION enumeration
    func test_DTD29_attlistNotation() {
        let result = parser.parse("<!DOCTYPE root [ <!ATTLIST image format NOTATION (gif | jpeg) #REQUIRED> ]><root/>")
        XCTAssertFalse(result.hasErrors)
        let dtd = extractDTD(result)
        guard case let .attlist(_, attributes) = dtd?.internalSubset.first else {
            XCTFail("Expected .attlist declaration"); return
        }
        XCTAssertEqual(attributes.count, 1)
        let attr = attributes[0]
        XCTAssertEqual(attr.name, "format")
        XCTAssertTrue(attr.type.contains("NOTATION"))
    }

    // MARK: - A character that is out of place in the internal subset
    func test_strayNonASCIICharacterInTheInternalSubset() {
        let result = parser.parse("<!DOCTYPE note [é]><note/>")
        XCTAssertEqual(result.tokens.first { $0.kind == .unknown }?.literal, "é")
        XCTAssertEqual(result.tokens.map(\.literal).joined(), "<!DOCTYPE note [é]><note/>")
    }

    // MARK: - DTD-30: PUBLIC without SYSTEM URI produces error
    func test_DTD30_publicWithoutSystemProducesError() {
        let result = parser.parse("<!DOCTYPE root PUBLIC \"-//Example//DTD//EN\"><root/>")
        XCTAssertTrue(result.diagnostics.hasErrors)
        XCTAssertTrue(result.diagnostics.contains {
            $0.severity == .error && (
                $0.code == XmlDiagnosticCode.invalidDoctypeDeclaration.rawValue ||
                $0.message.lowercased().contains("system") ||
                $0.message.lowercased().contains("public")
            )
        })
    }
}
