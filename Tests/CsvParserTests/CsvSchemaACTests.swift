import XCTest
import CsvParser
import ParserCore

/// AC-SCH-001 through AC-SCH-011: Schema validation tests.
final class CsvSchemaACTests: XCTestCase {

  // MARK: - AC-SCH-001: Schema specifies expected column names and types

  func test_AC_SCH_001_schemaSpecifiesColumnsAndTypes() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "name", type: "string"),
      ColumnDef(name: "age", type: "int"),
    ])
    XCTAssertEqual(schema.columns.count, 2)
    XCTAssertEqual(schema.columns[0].name, "name")
    XCTAssertEqual(schema.columns[0].type, "string")
    XCTAssertEqual(schema.columns[1].name, "age")
    XCTAssertEqual(schema.columns[1].type, "int")
  }

  // MARK: - AC-SCH-002: Header column names checked against schema

  func test_AC_SCH_002_headerNamesCheckedAgainstSchema() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "name", type: "string"),
      ColumnDef(name: "age", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "name,age\nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // No missing/extra column diagnostics expected
    let schemaErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.missingRequiredColumn.rawValue
    }
    XCTAssertTrue(schemaErrors.isEmpty, "Matching columns should produce no schema errors")
  }

  // MARK: - AC-SCH-003: Missing schema column produces error

  func test_AC_SCH_003_missingSchemaColumnProducesError() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "name", type: "string"),
      ColumnDef(name: "email", type: "string"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "name,age\nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let errors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.missingRequiredColumn.rawValue
    }
    XCTAssertTrue(
      errors.contains { $0.message.contains("email") },
      "Missing schema column 'email' should produce an error"
    )
  }

  // MARK: - AC-SCH-004: Extra header column produces warning

  func test_AC_SCH_004_extraHeaderColumnProducesWarning() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "name", type: "string"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "name,age\nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let warnings = doc.diagnostics.warnings.filter {
      $0.code == CsvDiagnosticCode.extraColumn.rawValue
    }
    XCTAssertTrue(
      warnings.contains { $0.message.contains("age") },
      "Extra header column 'age' should produce a warning"
    )
  }

  // MARK: - AC-SCH-005: Field values checked against declared column type

  func test_AC_SCH_005_fieldValuesCheckedAgainstType() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "name", type: "string"),
      ColumnDef(name: "age", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "name,age\nAlice,notAnInt\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let typeErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
    }
    XCTAssertFalse(typeErrors.isEmpty, "Type mismatch should produce error diagnostic")
  }

  // MARK: - AC-SCH-006: Type mismatch includes row, column, expected, actual

  func test_AC_SCH_006_typeMismatchDiagnosticContainsDetails() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "value", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "value\nhello\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let typeErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
    }
    XCTAssertEqual(typeErrors.count, 1)
    let msg = typeErrors[0].message
    XCTAssertTrue(msg.contains("value"), "Message should reference column name")
    XCTAssertTrue(msg.contains("int"), "Message should reference expected type")
    XCTAssertTrue(msg.contains("string"), "Message should reference actual type")
  }

  // MARK: - AC-SCH-007: Schema validation disabled by default

  func test_AC_SCH_007_schemaValidationDisabledByDefault() {
    let config = CsvConfiguration(delimiter: ",")
    XCTAssertNil(config.schema, "Schema should be nil by default")
    let csv = "name,age\nAlice,notAnInt\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let schemaErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
        || $0.code == CsvDiagnosticCode.missingRequiredColumn.rawValue
    }
    XCTAssertTrue(schemaErrors.isEmpty, "No schema errors when schema is nil")
  }

  // MARK: - AC-SCH-008: Required vs optional columns

  func test_AC_SCH_008_requiredVsOptionalColumns() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "id", type: "int", required: true),
      ColumnDef(name: "note", type: "string", required: false),
    ])
    XCTAssertTrue(schema.columns[0].required)
    XCTAssertFalse(schema.columns[1].required)
  }

  // MARK: - AC-SCH-009: Required column with null produces error

  func test_AC_SCH_009_requiredNullProducesError() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "id", type: "int", required: true),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "id\n\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let nullErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.nullRequiredField.rawValue
    }
    XCTAssertFalse(nullErrors.isEmpty, "Required null field should produce error")
  }

  func test_AC_SCH_009_requiredColumnsThatShortRowLacks() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "a", type: "int", required: true), ColumnDef(name: "b", type: "int"), ColumnDef(name: "c", type: "int", required: true),
      ColumnDef(name: "d", type: "int"), ColumnDef(name: "e", type: "int", required: true), ColumnDef(name: "f", type: "int", required: true),
    ])
    let missing = CsvDiagnosticCode.nullRequiredField.rawValue
    // With a header, the columns are found by name. Without one, there are as many as in the first row, so 'f' is none of them.
    for (hasHeaderRow, csv, names) in [(true, "f,x,e,d,c,b,a\n1\n", ["e", "c", "a"]), (false, "1,2,3,4,5\n1\n", ["c", "e"])] {
      let doc = CsvParser(configuration: CsvConfiguration(hasHeaderRow: hasHeaderRow, schema: schema)).parse(csv)
      let row = doc.rows[doc.rowCount - 1], messages = row.diagnostics.filter { $0.code == missing }
      XCTAssertEqual(messages.map(\.message), names.map { "Row \(row.index): required column '\($0)' is null" })
      XCTAssertTrue(messages.allSatisfy { $0.range == SourceRange(start: row.range.end, end: row.range.end) })
      XCTAssertEqual(row.diagnostics.map(\.code), [CsvDiagnosticCode.inconsistentFieldCount.rawValue] + names.map { _ in missing })
    }
    // A field without a value that the row has gets its message once, at its own place. The others stand at the end of the row.
    let row = CsvParser(configuration: CsvConfiguration(schema: schema)).parse("a,b,c,d,e,f\n,1\n").rows[0]
    XCTAssertEqual(row.diagnostics.filter { $0.code == missing }.map(\.range.start.offset), [12, 15, 15, 15])
  }

  // MARK: - AC-SCH-010: Schema validation runs after type inference

  func test_AC_SCH_010_schemaRunsAfterTypeInference() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "val", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",")
    config.schema = schema
    let csv = "val\n42\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // 42 should be inferred as int, matching schema -> no type mismatch
    let typeErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
    }
    XCTAssertTrue(typeErrors.isEmpty, "Correctly inferred int should match schema")
    XCTAssertEqual(doc.rows[0].fields[0].typedValue, .int(42))
  }

  // MARK: - AC-SCH-011: Positional matching when headers absent

  func test_AC_SCH_011_positionalMatchingWithoutHeaders() {
    let schema = CsvSchema(columns: [
      ColumnDef(name: "col0", type: "string"),
      ColumnDef(name: "col1", type: "int"),
    ])
    var config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    config.schema = schema
    let csv = "hello,notAnInt\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let typeErrors = doc.diagnostics.errors.filter {
      $0.code == CsvDiagnosticCode.typeMismatch.rawValue
    }
    XCTAssertFalse(typeErrors.isEmpty, "Positional type mismatch should be detected")
    XCTAssertTrue(
      typeErrors[0].message.contains("col1"),
      "Diagnostic should use schema column name for display"
    )
  }
}
