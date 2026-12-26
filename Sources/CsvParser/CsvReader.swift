import Foundation
import ParserCore

/// Reads the UTF-8 bytes of a CSV text, one row after the other.
struct CsvReader {
  let delimiter: Character
  /// The names in the header, once it is read
  private(set) var columnNames: [String]?
  /// How many fields a row should have: as many as the header, or else as the first row
  private(set) var columnCount: Int?
  /// What there is to say about the header and the comments since the last row
  private(set) var messages: [Diagnostic] = []

  // Not the whole configuration: it holds a type of Foundation, and with that each access to the reader takes longer.
  private let hasHeaderRow: Bool, skipsBlankLines: Bool, trimsBlanks: Bool, maxFieldSize: Int?, countSeverity: Severity
  private var types: CsvTypeDetector
  private let schema: CsvSchema?
  private var checker: CsvSchemaChecker?
  /// The text, or the part of a file that is read just now
  private var bytes: [UInt8]
  /// Gives the next bytes of the file, and none at its end. Nil if all of them are read.
  private var readMore: (@Sendable () throws -> [UInt8])?
  /// How many bytes of the text are not kept any more
  private var forgottenCount = 0
  /// Whether the bytes come from a file. Then they may not be UTF-8, so each text is checked.
  private let isFile: Bool
  private let delimiterBytes: [UInt8], quoteBytes: [UInt8], commentBytes: [UInt8]
  /// For each byte whether a line break, the delimiter or a quote can begin with it. All others belong to a text for sure.
  private let canEndText: [Bool]
  /// The place of the next byte, the line that it is in, and where this line begins
  private var offset = 0, line = 0, lineStart = 0
  private var rowCount = 0
  /// What is wrong in the record that is read, and with its values
  private var problems: [Diagnostic] = [], valueProblems: [Diagnostic] = []
  /// Whether the record has a quote without an end, and whether the last text had bytes that are no UTF-8
  private var hasOpenQuote = false, hasInvalidBytes = false

  init(_ source: String, configuration: CsvConfiguration) {
    self.init(Array(source.utf8), configuration: configuration)
  }

  /// - Parameter readMore: Gives the next bytes of a file, and none at its end. Without it, `bytes` is the whole text.
  init(_ bytes: [UInt8], configuration: CsvConfiguration, readMore: (@Sendable () throws -> [UInt8])? = nil) {
    var bytes = bytes, readMore = readMore
    isFile = readMore != nil
    if let failure = Self.extend(&bytes, with: &readMore) { messages.append(failure) }
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { // the byte order mark
      bytes.removeFirst(3)
      // The ranges in a string count it. Those in a file do not, as `SourceFileReader` gives the text without it.
      if !isFile { (forgottenCount, lineStart) = (3, -3) }
    }
    var delimiter = configuration.delimiter
    if delimiter == nil && configuration.autoDetectSampleSize > 1000 {
      let message = "To find the delimiter, up to \(configuration.autoDetectSampleSize) lines are kept in memory"
      messages.append(.info(message, at: .empty, code: CsvDiagnosticCode.largeDetectionSample.rawValue))
    }
    while delimiter == nil {
      delimiter = detectDelimiter(in: bytes, isWhole: readMore == nil, configuration: configuration)
      if delimiter == nil, let failure = Self.extend(&bytes, with: &readMore) { messages.append(failure) }
    }
    self.delimiter = delimiter ?? ","
    (self.bytes, self.readMore) = (bytes, readMore)
    hasHeaderRow = configuration.hasHeaderRow
    skipsBlankLines = configuration.skipBlankLines
    trimsBlanks = configuration.trimWhitespace
    maxFieldSize = configuration.maxFieldSize.map { max(0, $0) }
    countSeverity = configuration.strictMode ? .error : .warning
    types = CsvTypeDetector(configuration)
    schema = configuration.schema
    checker = configuration.hasHeaderRow ? nil : configuration.schema.map { CsvSchemaChecker($0, columnNames: nil) }
    delimiterBytes = Array(String(self.delimiter).utf8)
    quoteBytes = Array(String(configuration.quoteCharacter).utf8)
    commentBytes = Array((configuration.commentPrefix ?? "").utf8)
    var ends = [Bool](repeating: false, count: 256)
    for byte in [0x0A, 0x0D, delimiterBytes[0], quoteBytes[0]] { ends[Int(byte)] = true }
    canEndText = ends
  }

  /// The next row. Nil at the end of the text.
  mutating func next() -> CsvRow? {
    while readMore != nil {
      let start = (offset, line, lineStart, rowCount, columnNames, columnCount, messages)
      let row = readNext()
      if offset < bytes.count && !hasOpenQuote { return row }
      // The bytes can end in the middle of a record. So there have to be more of them, and it is read again.
      (offset, line, lineStart, rowCount, columnNames, columnCount, messages) = start
      bytes.removeFirst(offset)
      (forgottenCount, lineStart, offset) = (forgottenCount + offset, lineStart - offset, 0)
      if let failure = Self.extend(&bytes, with: &readMore) { messages.append(failure) }
    }
    return readNext()
  }

  /// The next row, with what there is to say about the text in front of it.
  mutating func nextWithMessages() -> CsvRow? {
    guard let row = next() else { return nil }
    if messages.isEmpty { return row }
    return CsvRow(
      fields: row.fields, range: row.range, index: row.index, sourceLineNumber: row.sourceLineNumber,
      diagnostics: takeMessages() + row.diagnostics, columnNames: row.columnNames)
  }

  /// Adds at least as many bytes as there are already. So a long record is not read again too often.
  private static func extend(_ bytes: inout [UInt8], with readMore: inout (@Sendable () throws -> [UInt8])?) -> Diagnostic? {
    let count = max(3, bytes.count * 2)
    while bytes.count < count, let read = readMore {
      do {
        let part = try read()
        if part.isEmpty { readMore = nil }
        bytes += part
      } catch {
        readMore = nil
        return .error("The rest of the file cannot be read", at: .empty, code: CsvDiagnosticCode.fileReadFailed.rawValue)
      }
    }
    return nil
  }

  private mutating func readNext() -> CsvRow? {
    hasOpenQuote = false
    while offset < bytes.count {
      if !commentBytes.isEmpty && stands(commentBytes, at: offset) {
        skipComment()
      } else if skipsBlankLines && isLineBreak(at: offset) {
        skipLineBreak()
      } else if hasHeaderRow && columnNames == nil {
        readHeader()
      } else {
        return readRow()
      }
    }
    if hasHeaderRow && columnNames == nil { useHeader([]) }
    return nil
  }

  /// Gives the messages that belong to no row, and forgets them.
  mutating func takeMessages() -> [Diagnostic] {
    defer { messages = [] }
    return messages
  }

  // MARK: - Records

  private mutating func skipComment() {
    let start = position
    while offset < bytes.count && !isLineBreak(at: offset) { offset += 1 }
    messages.append(.info("Comment line skipped", at: range(from: start), code: CsvDiagnosticCode.commentLineSkipped.rawValue))
    skipLineBreak()
  }

  private mutating func readHeader() {
    let start = position
    var names: [String] = [], known: Set<String> = []
    problems = []
    repeat { names.append(readValue().text) } while skipDelimiter()
    skipLineBreak()
    if trimsBlanks { names = names.map { $0.trimmingCharacters(in: .whitespaces) } }
    for name in names where !known.insert(name).inserted {
      let message = "Duplicate column name '\(name)'"
      messages.append(.warning(message, at: range(from: start), code: CsvDiagnosticCode.duplicateColumnName.rawValue))
    }
    messages += problems
    useHeader(names)
  }

  private mutating func useHeader(_ names: [String]) {
    columnNames = names
    columnCount = names.count
    checker = schema.map { CsvSchemaChecker($0, columnNames: names) }
    messages += checker?.headerProblems ?? []
  }

  private mutating func readRow() -> CsvRow {
    let start = position
    var fields: [CsvField] = []
    fields.reserveCapacity(columnCount ?? 0)
    problems = []
    valueProblems = []
    repeat { fields.append(readField(fields.count)) } while skipDelimiter()
    skipLineBreak()
    let range = range(from: start), expected = columnCount ?? fields.count
    if fields.count != expected {
      let message = "Row \(rowCount) has \(fields.count) fields, expected \(expected) (\(fields.count < expected ? "too few" : "too many"))"
      report(message, .inconsistentFieldCount, from: start, severity: countSeverity)
      while fields.count < expected {
        let end = SourceRange(start: range.end, end: range.end)
        fields.append(CsvField(value: "", range: end, wasQuoted: false, columnIndex: fields.count, typedValue: .null))
      }
    }
    columnCount = expected
    defer { rowCount += 1 }
    let messages = problems + valueProblems + (checker?.problems(in: fields, row: rowCount) ?? [])
    return CsvRow(
      fields: fields, range: range, index: rowCount, sourceLineNumber: start.line, diagnostics: messages, columnNames: columnNames)
  }

  // MARK: - Fields

  private typealias Value = (text: String, range: SourceRange, wasQuoted: Bool)

  private mutating func readField(_ index: Int) -> CsvField {
    var (text, range, wasQuoted) = readValue()
    if let limit = maxFieldSize, text.utf8.count > limit, text.count > limit {
      text = String(text.prefix(limit))
      let message = "Field at column \(index) truncated to \(limit) characters"
      valueProblems.append(.warning(message, at: range, code: CsvDiagnosticCode.fieldSizeLimitExceeded.rawValue))
    }
    let value: CsvValue
    switch types.find(in: text, wasQuoted: wasQuoted) {
    case .nothing: value = .null
    case .text: value = .string(text)
    case .flag(let flag): value = .bool(flag)
    case .whole(let number): value = .int(number)
    case .decimal(let number): value = .double(number)
    case .date(let seconds): value = .date(Date(timeIntervalSince1970: seconds))
    case .tooLarge(let code):
      value = .string(text)
      let message = code == .intOverflow ? "Integer value '\(text)' overflows Int range" : "Number '\(text)' overflows Double range"
      valueProblems.append(.warning(message, at: range, code: code.rawValue))
    }
    return CsvField(value: text, range: range, wasQuoted: wasQuoted, columnIndex: index, typedValue: value)
  }

  private mutating func readValue() -> Value {
    let start = position, first = offset
    var next = offset // Blanks before a quote do not belong to the text.
    while next < bytes.count && (bytes[next] == 0x20 || bytes[next] == 0x09) && !isDelimiter(at: next) { next += 1 }
    hasInvalidBytes = false
    let wasQuoted = isQuote(at: next)
    if wasQuoted {
      offset = next + quoteBytes.count
      let text = readQuotedText(from: start)
      return finish(text, start, wasQuoted)
    }
    while skipPlainText() {
      if isDelimiter(at: offset) || isLineBreak(at: offset) {
        break
      } else if isQuote(at: offset) {
        let quote = position
        offset += quoteBytes.count
        report("Unquoted field contains quote character", .unquotedFieldContainsQuote, from: quote)
      } else {
        offset += 1
      }
    }
    let text = text(from: first, to: offset)
    return finish(trimsBlanks ? text.trimmingCharacters(in: .whitespaces) : text, start, wasQuoted)
  }

  private mutating func finish(_ text: String, _ start: SourcePosition, _ wasQuoted: Bool) -> Value {
    if hasInvalidBytes { report("Bytes that are not in UTF-8 are replaced", .invalidEncoding, from: start) }
    return (text, range(from: start), wasQuoted)
  }

  /// Reads up to the quote at the end, and what stands wrongly behind it.
  ///
  /// - Parameter start: Where the field begins.
  private mutating func readQuotedText(from start: SourcePosition) -> String {
    let first = (offset: offset, line: line, lineStart: lineStart)
    var text = "", piece = offset
    while skipPlainText() {
      if isLineBreak(at: offset) {
        skipLineBreak()
      } else if !isQuote(at: offset) {
        offset += 1
      } else if isQuote(at: offset + quoteBytes.count) { // two of them stand for one
        offset += quoteBytes.count
        text += self.text(from: piece, to: offset)
        offset += quoteBytes.count
        piece = offset
      } else {
        text += self.text(from: piece, to: offset)
        offset += quoteBytes.count
        let end = position
        while offset < bytes.count && !isDelimiter(at: offset) && !isLineBreak(at: offset) { offset += 1 }
        if position > end { report("Invalid characters after closing quote", .invalidCharacterAfterQuote, from: end) }
        return text
      }
    }
    // There is no quote at the end. So the field ends with its line, and the lines below are read on their own.
    (offset, line, lineStart) = first
    (hasOpenQuote, hasInvalidBytes) = (true, false)
    while offset < bytes.count && !isLineBreak(at: offset) { offset += 1 }
    report("Unterminated quoted field", .unterminatedQuotedField, from: start, severity: .error)
    let quote = String(decoding: quoteBytes, as: UTF8.self)
    return self.text(from: first.offset, to: offset).replacing(quote + quote, with: quote)
  }

  // MARK: - Bytes

  private var position: SourcePosition { SourcePosition(offset: forgottenCount + offset, line: line, column: offset - lineStart) }

  private func range(from start: SourcePosition) -> SourceRange { SourceRange(start: start, end: position) }

  private mutating func text(from start: Int, to end: Int) -> String {
    if isFile && !Self.isUTF8(bytes.span.extracting(start..<end)) { hasInvalidBytes = true }
    return String(decoding: bytes[start..<end], as: UTF8.self)
  }

  private static func isUTF8(_ bytes: Span<UInt8>) -> Bool {
    do {
      _ = try UTF8Span(validating: bytes)
      return true
    } catch {
      return false
    }
  }

  private mutating func report(
    _ message: String, _ code: CsvDiagnosticCode, from start: SourcePosition, severity: Severity = .warning
  ) {
    problems.append(Diagnostic(severity: severity, message: message, range: range(from: start), code: code.rawValue))
  }

  @inline(__always) private func stands(_ sign: [UInt8], at start: Int) -> Bool {
    guard start + sign.count <= bytes.count, bytes[start] == sign[0] else { return false }
    return sign.count == 1 || sign.indices.allSatisfy { bytes[start + $0] == sign[$0] }
  }

  @inline(__always) private func isDelimiter(at offset: Int) -> Bool { stands(delimiterBytes, at: offset) }

  @inline(__always) private func isQuote(at offset: Int) -> Bool { stands(quoteBytes, at: offset) }

  @inline(__always) private func isLineBreak(at offset: Int) -> Bool { bytes[offset] == 0x0A || bytes[offset] == 0x0D }

  /// Goes on to the next byte that can be more than a part of a text. False if there is none.
  private mutating func skipPlainText() -> Bool {
    var next = offset
    while next < bytes.count && !canEndText[Int(bytes[next])] { next += 1 }
    offset = next
    return next < bytes.count
  }

  private mutating func skipDelimiter() -> Bool {
    guard isDelimiter(at: offset) else { return false }
    offset += delimiterBytes.count
    return true
  }

  /// Skips CR, LF, or both.
  private mutating func skipLineBreak() {
    guard offset < bytes.count else { return }
    offset += bytes[offset] == 0x0D && offset + 1 < bytes.count && bytes[offset + 1] == 0x0A ? 2 : 1
    line += 1
    lineStart = offset
  }
}
