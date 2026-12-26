import XCTest
@testable import CsvParser
import ParserCore

/// AC-ROW-001 through AC-ROW-011: Ragged rows, padding, blank lines, strict mode.
final class CsvRowACTests: XCTestCase {

  // MARK: - AC-ROW-001: Short row padded with null

  func test_AC_ROW_001_shortRowPaddedWithNull() {
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    let row = doc.rows[0]
    XCTAssertEqual(row.fields.count, 3, "Short row should be padded to 3 fields")
    XCTAssertEqual(row.fields[2].typedValue, .null, "Padded field should be .null")
  }

  // MARK: - AC-ROW-002: Padding produces warning diagnostic

  func test_AC_ROW_002_paddingProducesWarningDiagnostic() {
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "Short row should produce an inconsistentFieldCount warning"
    )
  }

  // MARK: - AC-ROW-003: Extra fields preserved with warning

  func test_AC_ROW_003_extraFieldsPreservedWithWarning() {
    let csv = "name,age,city\nAlice,30,NYC,extra\n"
    let doc = CsvParser().parse(csv)
    let row = doc.rows[0]
    XCTAssertEqual(row.fields.count, 4, "Extra field should be preserved")
    XCTAssertEqual(row.fields[3].value, "extra")
    let warnings = doc.diagnostics.warnings
    XCTAssertTrue(
      warnings.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "Extra fields should produce a warning"
    )
  }

  // MARK: - AC-ROW-004: First data row establishes column count when no header

  func test_AC_ROW_004_firstDataRowEstablishesColumnCount() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b,c\n1,2\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.columnCount, 3, "First row should set column count to 3")
    XCTAssertEqual(doc.rows[1].fields.count, 3, "Second row should be padded to 3")
  }

  // MARK: - AC-ROW-005: Blank line treated as single empty field row

  func test_AC_ROW_005_blankLineProducesEmptyRow() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\n\nc,d\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // Row 0: a,b  Row 1: blank line (single empty field)  Row 2: c,d
    XCTAssertEqual(doc.rowCount, 3)
    let blankRow = doc.rows[1]
    XCTAssertEqual(blankRow.fields.count, 2, "Blank row padded to expected width")
    XCTAssertEqual(blankRow.fields[0].value, "")
  }

  // MARK: - AC-ROW-005b: skipBlankLines discards blank lines

  func test_AC_ROW_005b_skipBlankLinesDiscardsBlankLines() {
    var config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    config.skipBlankLines = true
    let csv = "a,b\n\nc,d\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.rowCount, 2, "Blank lines should be skipped")
  }

  // MARK: - AC-ROW-006: Strict mode promotes ragged-row warnings to errors

  func test_AC_ROW_006_strictModePromotesWarningsToErrors() {
    var config = CsvConfiguration(delimiter: ",")
    config.strictMode = true
    let csv = "name,age,city\nAlice,30\n"
    let doc = CsvParser(configuration: config).parse(csv)
    let errors = doc.diagnostics.errors
    XCTAssertTrue(
      errors.contains { $0.code == CsvDiagnosticCode.inconsistentFieldCount.rawValue },
      "In strict mode, ragged rows should produce errors"
    )
  }

  // MARK: - AC-ROW-007: Row numbering is 0-based and accounts for comments

  func test_AC_ROW_007_rowNumberingAccountsForComments() {
    let csv = "# comment\nname,age\nAlice,30\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rowCount, 1)
    let row = doc.rows[0]
    XCTAssertEqual(row.index, 0, "Logical row index should be 0-based")
  }

  // MARK: - AC-ROW-008: CsvRow tracks logical index and source line number

  func test_AC_ROW_008_rowTracksLogicalAndSourceLineNumber() {
    let csv = "# comment\nname,age\nAlice,30\nBob,25\n"
    let doc = CsvParser().parse(csv)
    XCTAssertEqual(doc.rows[0].index, 0)
    XCTAssertEqual(doc.rows[0].sourceLineNumber, 2, "Source line should account for comment + header")
    XCTAssertEqual(doc.rows[1].index, 1)
    XCTAssertEqual(doc.rows[1].sourceLineNumber, 3)
  }

  // MARK: - AC-ROW-009: First data row field count is canonical when no headers

  func test_AC_ROW_009_firstDataRowIsCanonicalColumnCount() {
    let config = CsvConfiguration(delimiter: ",", hasHeaderRow: false)
    let csv = "a,b\n1,2,3\n4\n"
    let doc = CsvParser(configuration: config).parse(csv)
    XCTAssertEqual(doc.columnCount, 2, "First data row (2 fields) sets canonical count")
    // Row 1 has extra field (3 fields) -> warning
    XCTAssertEqual(doc.rows[1].fields.count, 3, "Extra fields preserved")
    // Row 2 has too few (1 field) -> padded
    XCTAssertEqual(doc.rows[2].fields.count, 2, "Short row padded")
  }

  // MARK: - AC-ROW-010: No memory for the fields that a short row lacks

  /// How much memory this process uses, in bytes. Other programs make no difference.
  private func usedMemory() -> Int {
    var statistics = malloc_statistics_t()
    malloc_zone_statistics(nil, &statistics)
    return Int(statistics.size_in_use)
  }

  func test_AC_ROW_010_shortRowsNeedNoMemoryForMissingFields() async throws {
    // With all 1,000 fields of each row, this takes more than 100 MB.
    let csv = String(repeating: ",", count: 999) + "\n" + String(repeating: "# a\n1\n", count: 1_000)
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
    try csv.write(to: url, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: url) }
    let ways: [(name: String, read: () async throws -> [CsvRow])] = [
      ("parse", { CsvParser().parse(csv).rows }), ("parseFile", { try CsvParser().parseFile(at: url).rows }),
      ("parseStream", { await CsvParser().parseStream(csv).reduce(into: []) { $0.append($1) } }),
      ("parseFileStream", { try await CsvParser().parseFileStream(at: url).reduce(into: []) { $0.append($1) } }),
    ]
    for way in ways {
      let before = usedMemory(), rows = try await way.read(), memory = usedMemory() - before
      XCTAssertLessThan(memory, 5_000_000, way.name)
      XCTAssertEqual(rows.count, 1_000, way.name)
      XCTAssertTrue(rows.allSatisfy { $0.fields.count == 1_000 }, way.name)
    }
  }

  /// Also a row that lacks up to half of its fields has all of them. So `row.fields[i]` is fast in a loop.
  func test_AC_ROW_010_readingFieldsCopiesNothing() {
    let doc = CsvParser().parse("a,b,c,d,e,f\n1,2,3,4,5,6\n1,2,3,4,5,6,7\n1,2,3,4,5\n1,2,3\n")
    for row in doc.rows {
      let first = row.fields, second = row.fields
      XCTAssertGreaterThanOrEqual(first.count, 6)
      XCTAssertEqual(first.withUnsafeBufferPointer(\.baseAddress), second.withUnsafeBufferPointer(\.baseAddress), "\(row.index)")
    }
    // The six properties, and nothing that says whether the row is short.
    XCTAssertEqual(MemoryLayout<CsvRow>.size, MemoryLayout<SourceRange>.size + 5 * MemoryLayout<Int>.size)
  }

  // MARK: - AC-ROW-011: A short row is equal to a row with all fields

  /// In a row "1,x" below the first header, half of the fields are missing. Below the second one, it is more than half.
  private let headers = ["a,b,c,d", "a,b,c,d,e"]

  /// The same row, made by hand from its fields.
  private func copy(of row: CsvRow, fields: [CsvField]) -> CsvRow {
    CsvRow(
      fields: fields, range: row.range, index: row.index, sourceLineNumber: row.sourceLineNumber, diagnostics: row.diagnostics,
      columnNames: row.columnNames)
  }

  func test_AC_ROW_011_shortRowEqualsRowWithAllFields() throws {
    let csv = "a,b,c,d\n1,x\n\n2,3,4,\n5,6,7,8,9\n1\n1,x"
    for hasHeaderRow in [true, false] {
      let doc = CsvParser(configuration: CsvConfiguration(hasHeaderRow: hasHeaderRow)).parse(csv)
      XCTAssertEqual(doc.rows.map(\.fields.count), (hasHeaderRow ? [] : [4]) + [4, 4, 4, 5, 4, 4])
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      for row in doc.rows {
        let made = copy(of: row, fields: row.fields), json = try encoder.encode(row)
        XCTAssertEqual(row, made)
        XCTAssertEqual(made, row)
        XCTAssertEqual(json, try encoder.encode(made))
        XCTAssertEqual(try JSONDecoder().decode(CsvRow.self, from: json), row)
      }
      XCTAssertEqual(try JSONDecoder().decode(CsvDocument.self, from: try encoder.encode(doc)), doc)
    }
  }

  func test_AC_ROW_011_missingFieldsStandAtTheEndOfTheRow() {
    for header in headers {
      let row = CsvParser().parse(header + "\n1,x\n").rows[0], names = header.split(separator: ",").map(String.init)
      let end = SourcePosition(offset: header.count + 5, line: 2, column: 0)
      let missing = (2..<names.count).map {
        CsvField(value: "", range: SourceRange(start: end, end: end), wasQuoted: false, columnIndex: $0, typedValue: .null)
      }
      XCTAssertEqual(Array(row.fields.dropFirst(2)), missing)
      XCTAssertEqual(names.map { row.field(named: $0) }, row.fields)
      let others = ["x", "z", "z", "y"] + Array(repeating: "z", count: names.count - 4) + ["w"]
      XCTAssertEqual(row.field(named: "y", columnNames: others), missing[1])
      XCTAssertNil(row.field(named: "w", columnNames: others))
    }
  }

  func test_AC_ROW_011_shortRowDiffersFromOtherRows() {
    for header in headers {
      let row = CsvParser().parse(header + "\n1,x\n").rows[0], fields = row.fields
      var others = [Array(fields.dropLast()), fields + [fields[3]]]
      for index in fields.indices {
        let field = fields[index]
        var changed = fields
        changed[index] = CsvField(value: field.value, range: field.range, wasQuoted: true, columnIndex: index, typedValue: field.typedValue)
        others.append(changed)
      }
      for other in others {
        XCTAssertNotEqual(row, copy(of: row, fields: other))
        XCTAssertNotEqual(copy(of: row, fields: other), row)
      }
      // The same fields, but there should be more of them, or the row ends at another place.
      for csv in ["\(header),f\n1,x\n", "\(header)\n1,x", "\(header)\n1,y\n", "\(header)\n1\n", "a,b\n1,x\n"] {
        XCTAssertNotEqual(row.fields, CsvParser().parse(csv).rows[0].fields)
        XCTAssertNotEqual(copy(of: row, fields: row.fields), copy(of: row, fields: CsvParser().parse(csv).rows[0].fields))
        XCTAssertNotEqual(row, CsvParser().parse(csv).rows[0])
      }
    }
  }

  /// Two rows that keep only the fields of the text. What they lack is not the same.
  func test_AC_ROW_011_shortRowsThatLackOtherFields() {
    let fields = ContiguousArray(CsvParser().parse("a\n1\n").rows[0].fields), end = SourcePosition(offset: 4, line: 2, column: 0)
    let row = CsvRowFields(fields, count: 5, end: end)
    XCTAssertEqual(row, CsvRowFields(fields, count: 5, end: end))
    XCTAssertNotEqual(row, CsvRowFields(fields, count: 6, end: end))
    XCTAssertNotEqual(row, CsvRowFields(fields, count: 5, end: .zero))
    // The first field that is missing in one row stands in the other one, and is the same.
    XCTAssertEqual(row, CsvRowFields(fields + [row[1]], count: 5, end: end))
  }
}
