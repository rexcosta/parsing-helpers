import XCTest
import XmlParser
import ParserCore

final class XmlDeclarationACTests: XCTestCase {

  private let parser = XmlParser()

  // MARK: - Helpers

  private func extractDeclaration(_ result: XmlParseResult) -> XmlDeclaration? {
    guard case let .document(xmlDecl, _, _, _, _) = result.value else { return nil }
    return xmlDecl
  }

  // ============================================================================
  // MARK: - XD-01 through XD-13: XML Declaration
  // ============================================================================

  // MARK: XD-01
  func test_AC_XD_001_minimalDeclaration() {
    let result = parser.parse("<?xml version=\"1.0\"?><root/>")
    XCTAssertFalse(result.hasErrors)
    let decl = extractDeclaration(result)
    XCTAssertNotNil(decl)
    XCTAssertEqual(decl?.version, "1.0")
    XCTAssertNil(decl?.encoding)
    XCTAssertNil(decl?.standalone)
  }

  // MARK: XD-02
  func test_AC_XD_002_declarationWithEncoding() {
    let result = parser.parse("<?xml version=\"1.0\" encoding=\"UTF-8\"?><root/>")
    XCTAssertFalse(result.hasErrors)
    let decl = extractDeclaration(result)
    XCTAssertNotNil(decl)
    XCTAssertEqual(decl?.version, "1.0")
    XCTAssertEqual(decl?.encoding, "UTF-8")
  }

  // MARK: XD-03
  func test_AC_XD_003_declarationWithStandalone() {
    let result = parser.parse("<?xml version=\"1.0\" standalone=\"yes\"?><root/>")
    XCTAssertFalse(result.hasErrors)
    let decl = extractDeclaration(result)
    XCTAssertNotNil(decl)
    XCTAssertEqual(decl?.version, "1.0")
    XCTAssertEqual(decl?.standalone, "yes")
  }

  // MARK: XD-04
  func test_AC_XD_004_fullDeclaration() {
    let result = parser.parse("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?><root/>")
    XCTAssertFalse(result.hasErrors)
    let decl = extractDeclaration(result)
    XCTAssertNotNil(decl)
    XCTAssertEqual(decl?.version, "1.0")
    XCTAssertEqual(decl?.encoding, "UTF-8")
    XCTAssertEqual(decl?.standalone, "no")
  }

  // MARK: XD-05
  func test_AC_XD_005_astNodeForDeclaration() {
    let result = parser.parse("<?xml version=\"1.0\"?><root/>")
    XCTAssertNotNil(result.ast)
    let declNodes = result.ast?.children.filter {
      if case .xmlDeclaration = $0.kind { return true } else { return false }
    }
    XCTAssertEqual(declNodes?.count, 1)
    if let declNode = declNodes?.first {
      XCTAssertGreaterThan(declNode.range.length, 0)
    }
  }

  // MARK: XD-06
  func test_AC_XD_006_singleQuotesInDeclaration() {
    let result = parser.parse("<?xml version='1.0'?><root/>")
    XCTAssertFalse(result.hasErrors)
    let decl = extractDeclaration(result)
    XCTAssertNotNil(decl)
    XCTAssertEqual(decl?.version, "1.0")
  }

  // MARK: XD-07
  func test_AC_XD_007_missingVersionAttribute() {
    let result = parser.parse("<?xml encoding=\"UTF-8\"?><root/>")
    XCTAssertTrue(result.hasErrors)
    let errors = Array(result.diagnostics).filter { $0.severity == .error }
    XCTAssertTrue(
      errors.contains { $0.message.lowercased().contains("version") },
      "Expected error mentioning 'version' as required"
    )
  }

  // MARK: XD-08
  func test_AC_XD_008_wrongAttributeOrder() {
    let result = parser.parse("<?xml encoding=\"UTF-8\" version=\"1.0\"?><root/>")
    XCTAssertTrue(result.hasErrors)
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.message.lowercased().contains("order") || $0.message.lowercased().contains("version") },
      "Expected error about attribute order"
    )
  }

  // MARK: XD-09
  func test_AC_XD_009_declarationNotAtStart() {
    let result = parser.parse(" <?xml version=\"1.0\"?><root/>")
    let allDiags = Array(result.diagnostics)
    XCTAssertTrue(
      allDiags.contains { $0.severity == .error },
      "Expected error diagnostic when XML declaration is not at start"
    )
  }

  // MARK: XD-10
  func test_AC_XD_010_unsupportedVersion() {
    let result = parser.parse("<?xml version=\"2.0\"?><root/>")
    XCTAssertTrue(result.hasErrors)
    let errors = Array(result.diagnostics).filter { $0.severity == .error }
    XCTAssertFalse(errors.isEmpty, "Expected error about unsupported version")
  }

  // MARK: XD-11
  func test_AC_XD_011_invalidStandaloneValue() {
    let result = parser.parse("<?xml version=\"1.0\" standalone=\"maybe\"?><root/>")
    XCTAssertTrue(result.hasErrors)
    let errors = Array(result.diagnostics).filter { $0.severity == .error }
    XCTAssertFalse(errors.isEmpty, "Expected error about invalid standalone value")
  }

  // MARK: XD-12
  func test_AC_XD_012_noDeclaration() {
    let result = parser.parse("<root/>")
    XCTAssertFalse(result.hasErrors)
    // Should parse successfully with defaults (version 1.0 implied)
    XCTAssertNotNil(result.value)
  }

  // MARK: XD-13
  func test_AC_XD_013_emptyStandaloneValue() {
    let result = parser.parse("<?xml version='1.0' standalone=''?><root/>")
    XCTAssertTrue(result.hasErrors)
    let errors = Array(result.diagnostics).filter { $0.severity == .error }
    XCTAssertTrue(
      errors.contains { $0.message.lowercased().contains("standalone") || $0.message.lowercased().contains("invalid") },
      "Expected error mentioning invalid standalone value"
    )
  }
}
