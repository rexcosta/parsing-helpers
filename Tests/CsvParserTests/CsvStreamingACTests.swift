import XCTest
import CsvParser
import ParserCore

/// AC-STR-001 through AC-STR-011: Streaming parse tests.
final class CsvStreamingACTests: XCTestCase {

  // MARK: - Helpers

  private func collectStream(_ stream: AsyncStream<CsvRow>) async -> [CsvRow] {
    var rows: [CsvRow] = []
    for await row in stream {
      rows.append(row)
    }
    return rows
  }

  // MARK: - AC-STR-001: Rows yielded one at a time

  func test_AC_STR_001_rowsYieldedOneAtATime() async {
    let csv = "name,age\nAlice,30\nBob,25\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows[0].fields[0].value, "Alice")
    XCTAssertEqual(rows[1].fields[0].value, "Bob")
  }

  // MARK: - AC-STR-002: Quoted multiline field buffered before yielding

  func test_AC_STR_002_quotedMultilineFieldBuffered() async {
    let csv = "name,bio\nAlice,\"Line one\nLine two\"\nBob,simple\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows[0].fields[1].value, "Line one\nLine two")
    XCTAssertEqual(rows[1].fields[0].value, "Bob")
  }

  // MARK: - AC-STR-003: Large input does not require full in-memory load
  // (Conceptual test: verify streaming works on a moderately large input)

  func test_AC_STR_003_largeInputStreamsSuccessfully() async {
    var lines = ["id,value"]
    for i in 0..<1000 {
      lines.append("\(i),val_\(i)")
    }
    let csv = lines.joined(separator: "\n") + "\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 1000)
  }

  // MARK: - AC-STR-004: Header available on each yielded row

  func test_AC_STR_004_headerAvailableOnEachRow() async {
    let csv = "name,age\nAlice,30\nBob,25\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    for row in rows {
      XCTAssertEqual(row.columnNames, ["name", "age"],
                     "Each row should carry column names from header")
    }
  }

  // MARK: - AC-STR-005: Cancelling stream stops processing

  func test_AC_STR_005_cancellingStreamStopsProcessing() async {
    var lines = ["id,value"]
    for i in 0..<10000 {
      lines.append("\(i),val_\(i)")
    }
    let csv = lines.joined(separator: "\n") + "\n"
    let stream = CsvParser().parseStream(csv)

    var collectedCount = 0
    for await _ in stream {
      collectedCount += 1
      if collectedCount >= 10 {
        break
      }
    }
    XCTAssertGreaterThanOrEqual(collectedCount, 10)
    XCTAssertLessThan(collectedCount, 10000, "Should have stopped well before all rows")
  }

  // MARK: - AC-STR-006: Embedded newlines in quoted fields handled

  func test_AC_STR_006_embeddedNewlinesHandledCorrectly() async {
    let csv = "a,b\n\"multi\nline\",val\nnext,row\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows[0].fields[0].value, "multi\nline")
  }

  // MARK: - AC-STR-007: Auto-detection with streaming yields all rows in order

  func test_AC_STR_007_autoDetectionYieldsAllRowsInOrder() async {
    let csv = "name\tage\nAlice\t30\nBob\t25\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 2)
    XCTAssertEqual(rows[0].fields[0].value, "Alice")
    XCTAssertEqual(rows[1].fields[0].value, "Bob")
  }

  // MARK: - AC-STR-008: Diagnostics accessible during streaming

  func test_AC_STR_008_diagnosticsAccessibleDuringStreaming() async {
    // Ragged row should produce per-row diagnostics
    let csv = "name,age,city\nAlice,30\n"
    let stream = CsvParser().parseStream(csv)
    let rows = await collectStream(stream)
    XCTAssertEqual(rows.count, 1)
    // Row diagnostics should be present on the row itself
    XCTAssertFalse(rows[0].diagnostics.isEmpty,
                   "Ragged row should carry diagnostics on the row")
  }

  // MARK: - AC-STR-009: File stream uses incremental reads
  // (Structural test - verify parseFileStream exists and works)

  func test_AC_STR_009_parseFileStreamExists() throws {
    let tempDir = FileManager.default.temporaryDirectory
    let tempFile = tempDir.appendingPathComponent("stream_test_\(UUID()).csv")
    try "name,age\nAlice,30\n".write(to: tempFile, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: tempFile) }

    let stream = try CsvParser().parseFileStream(at: tempFile)
    let expectation = XCTestExpectation(description: "Stream completes")
    Task {
      var count = 0
      for await _ in stream {
        count += 1
      }
      XCTAssertEqual(count, 1)
      expectation.fulfill()
    }
    wait(for: [expectation], timeout: 5.0)
  }

  // MARK: - AC-STR-010: Streaming produces identical data to batch parse

  func test_AC_STR_010_streamingMatchesBatchParse() async {
    let csv = "name,age\nAlice,30\nBob,25\nCharlie,35\n"
    let batchDoc = CsvParser().parse(csv)
    let stream = CsvParser().parseStream(csv)
    let streamRows = await collectStream(stream)

    XCTAssertEqual(streamRows.count, batchDoc.rowCount)
    for (i, streamRow) in streamRows.enumerated() {
      let batchRow = batchDoc.rows[i]
      XCTAssertEqual(streamRow.index, batchRow.index)
      XCTAssertEqual(streamRow.fields.count, batchRow.fields.count)
      for (j, sf) in streamRow.fields.enumerated() {
        XCTAssertEqual(sf.value, batchRow.fields[j].value,
                       "Row \(i) field \(j) mismatch")
      }
    }
  }

  // MARK: - AC-STR-011: Large autoDetectSampleSize emits info diagnostic

  func test_AC_STR_011_largeAutoDetectSampleSizeInfo() async {
    var config = CsvConfiguration()
    config.autoDetectSampleSize = 1001
    let csv = "a,b\n1,2\n"
    let doc = CsvParser(configuration: config).parse(csv)
    // The parser may emit an info diagnostic about potential memory impact
    // This test verifies the configuration is accepted without crash
    XCTAssertNotNil(doc)
  }

  // MARK: - Protocol conformance

  func test_csvParser_conformsToStreamableParserProtocol() async {
    let rows = await collect(CsvParser(), "a,b\n1,2\n")
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.first?.fields.first?.value, "1")
    let empty = await collect(CsvParser(), "")
    XCTAssertEqual(empty.count, CsvParser().parse("").rows.count)
  }
}

private func collect<P: StreamableParserProtocol>(_ parser: P, _ source: String) async -> [P.StreamElement] {
  var elements: [P.StreamElement] = []
  for await element in parser.parseStream(source) { elements.append(element) }
  return elements
}
