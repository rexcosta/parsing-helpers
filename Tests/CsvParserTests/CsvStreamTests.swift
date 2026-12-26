@testable import CsvParser
import Foundation
import Synchronization
import ParserCore
import ParserTestUtilities
import Testing

/// Rows that are made when they are asked for, from a text and from a file.
struct CsvStreamTests {
  private func rows(_ text: String, _ configuration: CsvConfiguration = CsvConfiguration()) async -> [CsvRow] {
    var rows: [CsvRow] = []
    for await row in CsvParser(configuration: configuration).parseStream(text) { rows.append(row) }
    return rows
  }

  /// Runs the code with a file that holds these bytes.
  private func withFile<Result>(_ bytes: some Sequence<UInt8>, _ body: (URL) async throws -> Result) async throws -> Result {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
    try Data(bytes).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    return try await body(url)
  }

  private func codes(_ messages: some Sequence<Diagnostic>) -> [String] { messages.map { $0.code ?? "" } }

  // MARK: - From a text

  @Test("AC-STR-001: the first row does not wait for the last one")
  func firstRow() async throws {
    let text = "a,b\n" + String(repeating: "1,\"two\"\n", count: 200_000), clock = ContinuousClock()
    // The shortest of five times, because each of them can be longer on a busy Mac.
    var firstTime = Duration.seconds(60)
    for _ in 0..<5 {
      let start = clock.now
      var stream = CsvParser().parseStream(text).makeAsyncIterator()
      let row = try #require(await stream.next())
      firstTime = min(firstTime, clock.now - start)
      #expect(row.fields.map(\.value) == ["1", "two"])
    }
    let start = clock.now
    var count = 0
    for await _ in CsvParser().parseStream(text) { count += 1 }
    #expect(count == 200_000)
    #expect(firstTime * 10 < clock.now - start)
  }

  @Test("AC-STR-005: a stream stops when its task is cancelled")
  func cancelledTask() async {
    let text = String(repeating: "1,2\n", count: 100)
    let count = await Task {
      var count = 0
      for await _ in CsvParser().parseStream(text) {
        count += 1
        if count == 3 { withUnsafeCurrentTask { $0?.cancel() } }
      }
      return count
    }.value
    #expect(count == 3)
  }

  @Test("AC-STR-008: what there is to say before a row stands in front of the messages of this row")
  func messagesBeforeRows() async {
    let rows = await rows("a,a\n# one\n# two\n1\n2,3\n# three\n4,5,6\n# four\n")
    #expect(rows.map { codes($0.diagnostics) } == [
      ["duplicateColumnName", "commentLineSkipped", "commentLineSkipped", "inconsistentFieldCount"], [], ["commentLineSkipped", "inconsistentFieldCount"],
    ])
    #expect(rows.map(\.index) == [0, 1, 2])
  }

  @Test("RQ-7: the messages of a schema stand at the row that they are about")
  func schemaMessages() async {
    let schema = CsvSchema(columns: [ColumnDef(name: "id", type: "int", required: true), ColumnDef(name: "day", type: "date")])
    let configuration = CsvConfiguration(schema: schema)
    let text = "id,name\n1,x\n,y\nz,z\n4\n"
    let stream = await rows(text, configuration), document = CsvParser(configuration: configuration).parse(text)
    #expect(stream.map { codes($0.diagnostics) } == [
      ["missingRequiredColumn", "extraColumn"], ["nullRequiredField"], ["typeMismatch"], ["inconsistentFieldCount"],
    ])
    #expect(document.rows.map { codes($0.diagnostics) } == [[], ["nullRequiredField"], ["typeMismatch"], ["inconsistentFieldCount"]])
    #expect(codes(document.diagnostics) == stream.flatMap { codes($0.diagnostics) })
  }

  @Test("AC-SCH-008: a column that is not required can be empty")
  func optionalColumn() {
    let schema = CsvSchema(columns: [ColumnDef(name: "a", type: "int"), ColumnDef(name: "b", type: "int", required: true)])
    let document = CsvParser(configuration: CsvConfiguration(schema: schema)).parse("a,b\n,1\n1,\nNULL,2")
    #expect(document.rows.map { codes($0.diagnostics) } == [[], ["nullRequiredField"], []])
  }

  @Test("AC-SCH-003: a text without a header has none of the columns", arguments: ["", "# nothing\n", "\u{feff}"])
  func schemaWithoutHeader(text: String) {
    let schema = CsvSchema(columns: [ColumnDef(name: "id", type: "int")])
    let document = CsvParser(configuration: CsvConfiguration(schema: schema)).parse(text)
    #expect(codes(document.diagnostics).last == "missingRequiredColumn")
    #expect(document.columnNames == [])
    let positional = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false, schema: schema)).parse(text)
    #expect(!codes(positional.diagnostics).contains("missingRequiredColumn"))
    #expect(positional.columnNames == nil)
  }

  @Test("AC-STR-011: it is worth a hint if the delimiter is looked for in more than 1000 lines")
  func largeSample() async {
    let text = "a;b\n1;2\n"
    for (delimiter, size, expected) in [(nil, 1000, []), (nil, 1001, ["largeDetectionSample"]), (";", 1001, [])] as [(Character?, Int, [String])] {
      let configuration = CsvConfiguration(delimiter: delimiter, autoDetectSampleSize: size), document = CsvParser(configuration: configuration).parse(text)
      #expect(codes(document.diagnostics) == expected)
      #expect(document.diagnostics.allSatisfy { $0.severity == .info && $0.message == "To find the delimiter, up to 1001 lines are kept in memory" })
      #expect(await rows(text, configuration).map { codes($0.diagnostics) } == [expected])
    }
  }

  // MARK: - From a file

  @Test("AC-STR-009, AC-PER-008: a file is read part by part")
  func fileInParts() async throws {
    let name = String(repeating: "Anna", count: 50), text = "name,number\n" + String(repeating: "\(name),1\n", count: 20_000)
    try await withFile(text.utf8) { url in
      var stream = try CsvParser().parseFileStream(at: url).makeAsyncIterator()
      let first = try #require(await stream.next())
      #expect(first.fields.map(\.value) == [name, "1"])
      // The end of the file changes after the first row is read.
      let file = try FileHandle(forWritingTo: url)
      try file.seek(toOffset: UInt64(text.utf8.count - 2))
      try file.write(contentsOf: Data("2".utf8))
      try file.close()
      var last = first, count = 1
      while let row = await stream.next() { (last, count) = (row, count + 1) }
      #expect(count == 20_000)
      #expect(last.fields.map(\.value) == [name, "2"])
      #expect(last.range.start == SourcePosition(offset: text.utf8.count - 203, line: 20_000, column: 0))
    }
  }

  @Test("AC-ENC-001 to 006, AC-E2E-008: a file with any byte order mark gives the same rows as a text", arguments: [
    ([], .utf8), ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE], .utf16LittleEndian), ([0xFE, 0xFF], .utf16BigEndian),
    ([0xFF, 0xFE, 0, 0], .utf32LittleEndian), ([0, 0, 0xFE, 0xFF], .utf32BigEndian),
  ] as [([UInt8], String.Encoding)])
  func byteOrderMarks(mark: [UInt8], encoding: String.Encoding) async throws {
    let text = "Straße,Größe\r\n\"a\r\nb\",1\r\n😀,2\r\n"
    try await withFile(mark + #require(text.data(using: encoding))) { url in
      let document = try CsvParser().parseFile(at: url)
      #expect(document.rows == CsvParser().parse(text).rows)
      #expect(document.columnNames == ["Straße", "Größe"])
      #expect(document.sourceURL == url)
      var rows: [CsvRow] = []
      for await row in try CsvParser().parseFileStream(at: url) { rows.append(row) }
      #expect(rows == document.rows)
    }
  }

  @Test("AC-ENC-009, AC-FR-009: the configuration can name the encoding", arguments: [
    (.isoLatin1, [0x47, 0xF6, 0x2C, 0x78], "Gö"), (.windowsCP1252, [0x80, 0x2C, 0x78], "€"), (.utf16LittleEndian, [0x41, 0, 0x2C, 0, 0x78, 0], "A"),
    (.utf16BigEndian, [0, 0x41, 0, 0x2C, 0, 0x78], "A"), (.utf16LittleEndian, [0xFF, 0xFE, 0x41, 0, 0x2C, 0, 0x78, 0], "A"),
    (.isoLatin1, [0xFF, 0xFE, 0x2C, 0x78], "ÿþ"), (.utf8, [0xEF, 0xBB, 0xBF, 0x41, 0x2C, 0x78], "A"),
  ] as [(String.Encoding, [UInt8], String)])
  func namedEncoding(encoding: String.Encoding, bytes: [UInt8], value: String) async throws {
    let parser = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false, encoding: encoding))
    try await withFile(bytes) { url in
      #expect(try parser.parseFile(at: url).rows.map { $0.fields.map(\.value) } == [[value, "x"]])
      var stream = try parser.parseFileStream(at: url).makeAsyncIterator()
      #expect(await stream.next()?.fields.map(\.value) == [value, "x"])
    }
  }

  @Test("AC-ENC-009: a file that is not in the named encoding cannot be read", arguments: [String.Encoding.ascii, .utf32BigEndian])
  func wrongEncoding(encoding: String.Encoding) async throws {
    let parser = CsvParser(configuration: CsvConfiguration(encoding: encoding))
    try await withFile("Straße".utf8) { url in
      #expect(throws: SourceFileError.invalidEncoding(url)) { try parser.parseFile(at: url) }
      #expect(throws: SourceFileError.invalidEncoding(url)) { try parser.parseFileStream(at: url) }
    }
  }

  @Test("AC-ENC-008: bytes that are no UTF-8 are replaced, with a warning at the field")
  func invalidBytes() async throws {
    let bytes = Array("a,Stra".utf8) + [0xDF] + Array("e\n1,2\nx".utf8) + [0xFF, 0xFE] + Array(",\"".utf8) + [0xC3] + Array("\"\"".utf8) + [0x80] + Array("\"\n".utf8)
    try await withFile(bytes) { url in
      let document = try CsvParser().parseFile(at: url)
      #expect(document.columnNames == ["a", "Stra\u{fffd}e"])
      #expect(document.rows.map { $0.fields.map(\.value) } == [["1", "2"], ["x\u{fffd}\u{fffd}", "\u{fffd}\"\u{fffd}"]])
      #expect(document.rows.map { codes($0.diagnostics) } == [[], ["invalidEncoding", "invalidEncoding"]])
      #expect(codes(document.diagnostics) == ["invalidEncoding", "invalidEncoding", "invalidEncoding"])
      #expect(document.diagnostics.allSatisfy { $0.severity == .warning })
      #expect(document.diagnostics.map(\.range.start.offset) == [2, 13, 17])
      var rows: [CsvRow] = []
      for await row in try CsvParser().parseFileStream(at: url) { rows.append(row) }
      #expect(rows.map(\.fields) == document.rows.map(\.fields))
      #expect(rows.map { codes($0.diagnostics) } == [["invalidEncoding"], ["invalidEncoding", "invalidEncoding"]])
    }
  }

  /// Reads the bytes in parts of this size, and gives all rows and messages.
  private func readInParts(_ bytes: [UInt8], size: Int, _ configuration: CsvConfiguration) -> (rows: [CsvRow], messages: [Diagnostic], reader: CsvReader) {
    let place = Mutex(0)
    var reader = CsvReader([], configuration: configuration) {
      place.withLock { place in
        defer { place = min(bytes.count, place + size) }
        return Array(bytes[place..<min(bytes.count, place + size)])
      }
    }
    var rows: [CsvRow] = [], messages: [Diagnostic] = []
    while let row = reader.next() {
      messages += reader.takeMessages() + row.diagnostics
      rows.append(row)
    }
    return (rows, messages + reader.takeMessages(), reader)
  }

  @Test("AC-STR-010, AC-E2E-008: where a part of a file ends makes no difference", arguments: [
    "", "\u{feff}", "a", "a,b", "a,b\n1,2\n", "a,b\r\n1,2\r\n\r\n3,4\r\n", "a;b\r1;\"2\r\n3\"\r", "\u{feff}a\tb\n\"1\"\t \"2\"\n", "# x\r\na,a\r\n# y\n1\n# z", "a,b\n\"1\"\"\"\"\",2\n\"\"\"\"",
    "Größe,Straße\n\u{fffd},😀\n\"😀\"\"é\",\"\r\n\"\r\n", "a,b\n1,\"2\n3,4\n5,\"\"6\n7,8\n", "a|b|c\n1|2\n1|2|3|4\n", "\n\n\na;b\n\n1;2\n", "a,\"b\"x\n\"1\" ,\"2\" \"3\"\n",
  ])
  func smallParts(text: String) {
    var strict = CsvConfiguration(skipBlankLines: true)
    strict.autoDetectSampleSize = 2
    let others = CsvConfiguration(delimiter: ",", quoteCharacter: "“", commentPrefix: "a,", hasHeaderRow: false, trimWhitespace: true)
    let schema = CsvConfiguration(delimiter: ",", schema: CsvSchema(columns: [ColumnDef(name: "a", type: "int", required: true)]))
    for (index, configuration) in [CsvConfiguration(), strict, others, schema].enumerated() {
      let text = index == 2 ? text.replacing("\"", with: "“") : text
      // The text of a file has no byte order mark, so the ranges do not count it.
      let document = CsvParser(configuration: configuration).parse(text.replacing("\u{feff}", with: ""))
      for size in [1, 2, 3, 4, 7, 1000] {
        let parts = readInParts(Array(text.utf8), size: size, configuration)
        #expect(parts.rows == document.rows, "configuration \(index), parts of \(size) bytes")
        #expect(parts.messages == Array(document.diagnostics), "configuration \(index), parts of \(size) bytes")
        #expect(parts.reader.delimiter == document.delimiter && parts.reader.columnNames == document.columnNames)
      }
    }
  }

  @Test("AC-ENC-008: bytes that are no UTF-8 are found in each part of a file")
  func invalidBytesInLaterParts() {
    let bytes = Array("a,b\n1,é\n3,4\n5,".utf8) + [0xDF] + Array("\n7,é\n".utf8)
    for size in 1...10 {
      let parts = readInParts(bytes, size: size, CsvConfiguration(delimiter: ","))
      #expect(parts.rows.map { codes($0.diagnostics) } == [[], [], ["invalidEncoding"], []], "parts of \(size) bytes")
    }
  }

  @Test("AC-STR-009: a file is read only as far as the next row needs it")
  func partsForEachRow() {
    let bytes = Array(("a,b\n1,2\n\"x\ny\",3\n" + String(repeating: "4,5\n", count: 100)).utf8), place = Mutex(0)
    var reader = CsvReader([], configuration: CsvConfiguration(autoDetectSampleSize: 1)) {
      place.withLock { place in
        defer { place += 10 }
        return Array(bytes[place..<(place + 10)])
      }
    }
    #expect(reader.next()?.fields.map(\.value) == ["1", "2"])
    #expect(place.withLock(\.self) == 10)
    #expect(reader.next()?.fields.map(\.value) == ["x\ny", "3"]) // The first part ends inside of the quotes.
    #expect(place.withLock(\.self) == 20)
  }

  @Test("AC-STR-002: a long record in small parts takes no longer than its length asks for")
  func longRecordInSmallParts() {
    let text = "a,b\n1,\"" + String(repeating: "one line\n", count: 20_000) + "\"\n3,\"" + String(repeating: "one line\n", count: 20_000)
    var rows: [CsvRow] = []
    let time = computingTime { rows = readInParts(Array(text.utf8), size: 100, CsvConfiguration()).rows }
    #expect(rows.count == 20_001)
    #expect(time < .seconds(5))
  }

  @Test("AC-STR-008: when the rest of a file cannot be read, the row that needs it says so", arguments: ["a,b\n1,2\n3,4\n", "a,b\n1,2\n3,4"])
  func unreadableRest(text: String) {
    // To find the delimiter, the reader looks at the first ten lines.
    for (delimiter, codes) in [(",", [[], ["fileReadFailed"]]), (nil, [["fileReadFailed"], []])] as [(Character?, [[String]])] {
      let parts = Mutex([Array(text.utf8)])
      var reader = CsvReader([], configuration: CsvConfiguration(delimiter: delimiter)) {
        try parts.withLock { parts in
          guard !parts.isEmpty else { throw CocoaError(.fileReadUnknown) }
          return parts.removeFirst()
        }
      }
      let rows = [reader.nextWithMessages(), reader.nextWithMessages()].compactMap(\.self), end = reader.nextWithMessages()
      #expect(rows.map { $0.fields.map(\.value) } == [["1", "2"], ["3", "4"]])
      #expect(rows.map { self.codes($0.diagnostics) } == codes)
      #expect(rows.flatMap(\.diagnostics).allSatisfy { $0.severity == .error })
      #expect(end == nil)
    }
  }

  @Test("AC-FR-002, AC-API-004: what is no file cannot be read")
  func noFile() async throws {
    let folder = FileManager.default.temporaryDirectory, missing = folder.appending(path: "\(UUID().uuidString).csv")
    for (url, error) in [(folder, SourceFileError.readFailed(folder)), (missing, .fileNotFound(missing))] {
      #expect(throws: error) { try CsvParser().parseFile(at: url) }
      #expect(throws: error) { try CsvParser().parseFileStream(at: url) }
    }
    try await withFile([]) { url in
      #expect(try CsvParser().parseFile(at: url).rows.isEmpty)
      var stream = try CsvParser().parseFileStream(at: url).makeAsyncIterator()
      #expect(await stream.next() == nil)
    }
  }
}
