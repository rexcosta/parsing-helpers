import XCTest
import ParserCore
@testable import CsvParser

/// AC-TYP-001 through AC-TYP-018: Type inference acceptance criteria.
final class CsvTypeInferenceACTests: XCTestCase {

    // =========================================================================
    // MARK: - String (AC-TYP-001, AC-TYP-002)
    // =========================================================================

    // MARK: - AC-TYP-001
    /// Any field that does not match a more specific type is inferred as `string`.
    func test_AC_TYP_001_defaultInferenceIsString() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("hello\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .string("hello"))
    }

    // MARK: - AC-TYP-002
    /// A quoted field is always initially parsed as a raw string before type inference is applied.
    func test_AC_TYP_002_quotedFieldParsedAsStringFirst() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"42\"\n")
        // Even though "42" looks like an int, the field was quoted.
        // Type inference may still infer int from the raw string value.
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
        // The raw value should be "42"
        XCTAssertEqual(doc.rows[0].fields[0].value, "42")
    }

    // =========================================================================
    // MARK: - Int (AC-TYP-003, AC-TYP-004, AC-TYP-005)
    // =========================================================================

    // MARK: - AC-TYP-003
    /// A field matching `^-?[0-9]+$` is inferred as `int`.
    func test_AC_TYP_003_intInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("42,-7,0\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .int(42))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .int(-7))
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .int(0))
    }

    // MARK: - AC-TYP-004
    /// A field with leading zeros is inferred as `string`, not `int`. Single `0` is still `int`.
    func test_AC_TYP_004_leadingZerosInferredAsString() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("007,0123,0\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .string("007"),
                        "Leading zeros should prevent int inference")
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .string("0123"),
                        "Leading zeros should prevent int inference")
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .int(0),
                        "Single digit 0 should be inferred as int")
    }

    // MARK: - AC-TYP-005
    /// An integer value exceeding the platform's `Int` range is inferred as `string` with a warning diagnostic.
    func test_AC_TYP_005_intOverflowInferredAsString() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let hugeNumber = "99999999999999999999999999999999"
        let doc = parser.parse("\(hugeNumber)\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .string(hugeNumber),
                        "Overflow int should be inferred as string")
        let overflowWarning = doc.diagnostics.warnings.first {
            $0.code == CsvDiagnosticCode.intOverflow.rawValue
        }
        XCTAssertNotNil(overflowWarning, "Expected an intOverflow warning diagnostic")
    }

    // =========================================================================
    // MARK: - Double (AC-TYP-006, AC-TYP-007, AC-TYP-008)
    // =========================================================================

    // MARK: - AC-TYP-006
    /// A field matching decimal format is inferred as `double`.
    func test_AC_TYP_006_doubleInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("3.14,-0.5,.5,10.0\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .double(3.14))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .double(-0.5))
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .double(0.5))
        XCTAssertEqual(doc.rows[0].fields[3].typedValue, .double(10.0))
    }

    // MARK: - AC-TYP-007
    /// A field in scientific notation is inferred as `double`.
    func test_AC_TYP_007_scientificNotationInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("1.5e10,2E-3,-3.0e+2\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .double(1.5e10))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .double(2e-3))
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .double(-3.0e+2))
    }

    // MARK: - AC-TYP-008
    /// Locale-specific decimal separators are not auto-inferred.
    func test_AC_TYP_008_localeDecimalSeparatorNotAutoInferred() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ";", hasHeaderRow: false))
        // "1,5" with semicolon delimiter should be treated as string, not double
        let doc = parser.parse("1,5\n")
        // With comma delimiter, "1,5" would be two fields. With semicolon, it's one field "1,5"
        // but comma-as-decimal is NOT auto-inferred, so it stays string
        XCTAssertNotEqual(doc.rows[0].fields[0].typedValue, .double(1.5))
    }

    // =========================================================================
    // MARK: - Bool (AC-TYP-009, AC-TYP-010, AC-TYP-011)
    // =========================================================================

    // MARK: - AC-TYP-009
    /// `true` and `false` (case-insensitive) are inferred as `bool`.
    func test_AC_TYP_009_boolInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("true,false,TRUE,False\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .bool(true))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .bool(false))
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .bool(true))
        XCTAssertEqual(doc.rows[0].fields[3].typedValue, .bool(false))
    }

    // MARK: - AC-TYP-010
    /// `yes`/`no`, `1`/`0` as boolean values are not auto-inferred by default.
    func test_AC_TYP_010_yesNoOneZeroNotAutoInferred() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("yes,no,1,0\n")
        // "yes" and "no" should be strings, not bools
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .string("yes"))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .string("no"))
        // "1" and "0" should be ints, not bools
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .int(1))
        XCTAssertEqual(doc.rows[0].fields[3].typedValue, .int(0))
    }

    // MARK: - AC-TYP-011
    /// Additional boolean mappings are configurable via `configuration.boolMappings`.
    func test_AC_TYP_011_configurableBoolMappings() {
        let config = CsvConfiguration(
            delimiter: ",",
            hasHeaderRow: false,
            boolMappings: ["Y": true, "N": false, "on": true, "off": false]
        )
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("Y,N,on,off\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .bool(true))
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .bool(false))
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .bool(true))
        XCTAssertEqual(doc.rows[0].fields[3].typedValue, .bool(false))
    }

    // =========================================================================
    // MARK: - Date (AC-TYP-012, AC-TYP-013, AC-TYP-014)
    // =========================================================================

    // MARK: - AC-TYP-012
    /// ISO 8601 date strings are inferred as `date`.
    func test_AC_TYP_012_isoDateInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("2026-03-31\n")
        if case .date = doc.rows[0].fields[0].typedValue {
            // Successfully inferred as date
        } else {
            XCTFail("Expected .date, got \(doc.rows[0].fields[0].typedValue)")
        }
    }

    // MARK: - AC-TYP-013
    /// ISO 8601 datetime strings are inferred as `date`.
    func test_AC_TYP_013_isoDatetimeInference() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("2026-03-31T14:30:00Z\n")
        if case .date = doc.rows[0].fields[0].typedValue {
            // Successfully inferred as date
        } else {
            XCTFail("Expected .date, got \(doc.rows[0].fields[0].typedValue)")
        }
    }

    // MARK: - AC-TYP-014
    /// Non-ISO date formats are supported via configurable date format patterns.
    func test_AC_TYP_014_configurableDateFormats() {
        let config = CsvConfiguration(
            delimiter: ",",
            hasHeaderRow: false,
            dateFormats: ["dd/MM/yyyy"]
        )
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("31/03/2026\n")
        if case .date = doc.rows[0].fields[0].typedValue {
            // Successfully inferred as date using custom format
        } else {
            XCTFail("Expected .date with custom format, got \(doc.rows[0].fields[0].typedValue)")
        }
    }

    // =========================================================================
    // MARK: - Null (AC-TYP-015, AC-TYP-016, AC-TYP-017, AC-TYP-018)
    // =========================================================================

    // MARK: - AC-TYP-015
    /// An empty unquoted field is inferred as `null`.
    func test_AC_TYP_015_emptyUnquotedFieldIsNull() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("a,,c\n")
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .null)
    }

    // MARK: - AC-TYP-016
    /// The literal strings `null`, `NULL`, `NA`, `N/A`, `NaN` are inferred as `null`.
    func test_AC_TYP_016_nullMarkerLiterals() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("null,NULL,NA,N/A,NaN\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .null)
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .null)
        XCTAssertEqual(doc.rows[0].fields[2].typedValue, .null)
        XCTAssertEqual(doc.rows[0].fields[3].typedValue, .null)
        XCTAssertEqual(doc.rows[0].fields[4].typedValue, .null)
    }

    // MARK: - AC-TYP-017
    /// An explicitly quoted empty field (`""`) is inferred as an empty `string`, not `null`.
    func test_AC_TYP_017_quotedEmptyFieldIsString() {
        let parser = CsvParser(configuration: CsvConfiguration(delimiter: ",", hasHeaderRow: false))
        let doc = parser.parse("\"\",b\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .string(""),
                        "Quoted empty field should be empty string, not null")
        XCTAssertTrue(doc.rows[0].fields[0].wasQuoted)
    }

    // MARK: - AC-TYP-018
    /// The null marker list is configurable — markers can be added or removed.
    func test_AC_TYP_018_configurableNullMarkers() {
        // Use a custom list that includes "MISSING" but excludes "NA"
        let config = CsvConfiguration(
            delimiter: ",",
            hasHeaderRow: false,
            nullMarkers: ["MISSING", "null"]
        )
        let parser = CsvParser(configuration: config)
        let doc = parser.parse("MISSING,null,NA\n")
        XCTAssertEqual(doc.rows[0].fields[0].typedValue, .null,
                        "Custom null marker 'MISSING' should be null")
        XCTAssertEqual(doc.rows[0].fields[1].typedValue, .null,
                        "'null' should still be null")
        XCTAssertNotEqual(doc.rows[0].fields[2].typedValue, .null,
                           "'NA' should not be null when removed from custom markers")
    }
}
