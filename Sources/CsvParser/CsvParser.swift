import Foundation
import ParserCore

public struct CsvParser: StreamableParserProtocol, Sendable {
  public let configuration: CsvConfiguration

  public init() {
    self.configuration = CsvConfiguration()
  }

  public init(configuration: CsvConfiguration) {
    self.configuration = configuration
  }

  // MARK: - Core APIs

  /// Parse a CSV string and return a complete document. Never throws; issues reported via diagnostics.
  public func parse(_ source: String) -> CsvDocument {
    var diagnostics = DiagnosticCollection()

    // Validate configuration
    if let delim = configuration.delimiter, delim == configuration.quoteCharacter {
      diagnostics.append(Diagnostic.error(
        "Delimiter and quote character cannot be the same character '\(delim)'",
        at: .empty,
        code: CsvDiagnosticCode.invalidConfiguration.rawValue
      ))
      return CsvDocument(
        columnNames: nil, rows: [], delimiter: delim,
        diagnostics: diagnostics, columnCount: 0
      )
    }

    // Strip leading BOM (U+FEFF) from string input — file-based APIs
    // strip the BOM at the byte level in SourceFileReader, but
    // parse(_:) receives a Swift String that may start with a BOM character.
    var cleanedSource = source
    if cleanedSource.hasPrefix("\u{FEFF}") {
      cleanedSource = String(cleanedSource.dropFirst())
    }

    guard !cleanedSource.isEmpty else {
      let delim = configuration.delimiter ?? ","
      return CsvDocument(
        columnNames: configuration.hasHeaderRow ? [] : nil,
        rows: [], delimiter: delim,
        diagnostics: diagnostics, columnCount: 0
      )
    }

    let delimiter = configuration.delimiter ?? detectDelimiter(
      in: cleanedSource, diagnostics: &diagnostics
    )
    var parser = InternalParser(
      source: cleanedSource, delimiter: delimiter,
      configuration: configuration, diagnostics: &diagnostics
    )
    let result = parser.parseAll()

    var doc = CsvDocument(
      columnNames: result.columnNames, rows: result.rows,
      delimiter: delimiter, diagnostics: parser.diagnostics,
      columnCount: result.columnCount
    )

    if let schema = configuration.schema {
      validateSchema(document: &doc, schema: schema)
    }

    return doc
  }

  /// Parse a CSV string and return rows as an async stream. Never throws.
  public func parseStream(_ source: String) -> AsyncStream<CsvRow> {
    AsyncStream { continuation in
      // Validate configuration
      if let delim = configuration.delimiter, delim == configuration.quoteCharacter {
        continuation.finish()
        return
      }

      // Strip leading BOM (U+FEFF) from string input
      var cleanedSource = source
      if cleanedSource.hasPrefix("\u{FEFF}") {
        cleanedSource = String(cleanedSource.dropFirst())
      }

      guard !cleanedSource.isEmpty else {
        continuation.finish()
        return
      }

      var diagnostics = DiagnosticCollection()
      let delimiter = configuration.delimiter ?? detectDelimiter(
        in: cleanedSource, diagnostics: &diagnostics
      )
      var parser = InternalParser(
        source: cleanedSource, delimiter: delimiter,
        configuration: configuration, diagnostics: &diagnostics
      )

      parser.parseStream { row in
        continuation.yield(row)
      }
      continuation.finish()
    }
  }

  // MARK: - File-based APIs

  /// Parse a file at the given URL and return a complete document. Throws `SourceFileError` for IO failures.
  public func parseFile(at url: URL) throws -> CsvDocument {
    let content = try SourceFileReader().read(at: url)
    var doc = parse(content)
    doc = CsvDocument(
      columnNames: doc.columnNames, rows: doc.rows,
      delimiter: doc.delimiter, diagnostics: doc.diagnostics,
      columnCount: doc.columnCount, sourceURL: url
    )
    return doc
  }

  /// Parse a file at the given URL and return rows as an async stream. Throws `SourceFileError` for IO failures.
  public func parseFileStream(at url: URL) throws -> AsyncStream<CsvRow> {
    let content = try SourceFileReader().read(at: url)
    return parseStream(content)
  }

  // MARK: - Delimiter Auto-Detection

  private func detectDelimiter(in source: String, diagnostics: inout DiagnosticCollection) -> Character {
    let candidates: [Character] = [",", "\t", ";", "|"]
    let sampleSize = max(1, configuration.autoDetectSampleSize)

    // Collect the first N non-comment raw lines (respecting quoting for line splitting)
    let sampleLines = collectSampleLines(from: source, count: sampleSize)

    guard !sampleLines.isEmpty else {
      return ","
    }

    // For each candidate, count how many times it appears outside quotes in each sample line
    var bestCandidate: Character = ","
    var bestConsistency = -1
    var bestCount = 0

    for candidate in candidates {
      var counts: [Int] = []
      for line in sampleLines {
        let count = countDelimiterOccurrences(candidate, in: line)
        counts.append(count)
      }

      // Skip candidates that never appear
      let totalCount = counts.reduce(0, +)
      if totalCount == 0 { continue }

      // Consistency: how many lines have the same count as the first line?
      // Use the mode (most common count) for consistency check
      let nonZeroCounts = counts.filter { $0 > 0 }
      guard !nonZeroCounts.isEmpty else { continue }

      let mode = findMode(nonZeroCounts)
      let consistency = nonZeroCounts.filter { $0 == mode }.count

      if consistency > bestConsistency || (consistency == bestConsistency && totalCount > bestCount) {
        bestConsistency = consistency
        bestCount = totalCount
        bestCandidate = candidate
      }
    }

    return bestCandidate
  }

  /// Collect sample lines for delimiter detection, skipping
  /// comment lines. Respects quoting for line splitting.
  private func collectSampleLines(
    from source: String, count: Int
  ) -> [String] {
    var lines: [String] = []
    let chars = Array(source.unicodeScalars)
    let quote = configuration.quoteCharacter.unicodeScalars.first!
    var idx = 0
    var inQuotes = false
    var currentLine = ""

    while idx < chars.count && lines.count < count {
      let char = chars[idx]

      if inQuotes {
        var state = (line: currentLine, inQuotes: inQuotes)
        idx = handleQuotedChar(
          chars: chars, idx: idx, state: &state
        )
        currentLine = state.line
        inQuotes = state.inQuotes
        continue
      }

      if char == quote {
        inQuotes = true
        currentLine.append(String(char))
        idx += 1
      } else if char == "\r" || char == "\n" {
        idx = consumeSampleNewline(
          chars: chars, idx: idx, char: char
        )
        appendSampleLine(
          currentLine, to: &lines
        )
        currentLine = ""
      } else {
        currentLine.append(String(char))
        idx += 1
      }
    }

    if lines.count < count && !currentLine.isEmpty {
      appendSampleLine(currentLine, to: &lines)
    }
    return lines
  }

  private func handleQuotedChar(
    chars: [UnicodeScalar], idx: Int,
    state: inout (line: String, inQuotes: Bool)
  ) -> Int {
    let char = chars[idx]
    let quote = configuration.quoteCharacter.unicodeScalars.first!
    if char == quote {
      if idx + 1 < chars.count && chars[idx + 1] == quote {
        state.line.append(String(char))
        state.line.append(String(chars[idx + 1]))
        return idx + 2
      } else {
        state.inQuotes = false
        state.line.append(String(char))
        return idx + 1
      }
    }
    state.line.append(String(char))
    return idx + 1
  }

  private func consumeSampleNewline(
    chars: [UnicodeScalar], idx: Int, char: UnicodeScalar
  ) -> Int {
    if char == "\r" && idx + 1 < chars.count
         && chars[idx + 1] == "\n" {
      return idx + 2
    }
    return idx + 1
  }

  private func appendSampleLine(
    _ line: String, to lines: inout [String]
  ) {
    if let prefix = configuration.commentPrefix,
       line.hasPrefix(prefix) {
      return
    }
    if !line.isEmpty || !configuration.skipBlankLines {
      lines.append(line)
    }
  }

  /// Count delimiter occurrences outside quoted fields.
  private func countDelimiterOccurrences(_ delimiter: Character, in line: String) -> Int {
    let quoteScalar = configuration.quoteCharacter.unicodeScalars.first!
    let delimScalar = delimiter.unicodeScalars.first!
    let chars = Array(line.unicodeScalars)
    var count = 0
    var inQuotes = false
    var idx = 0

    while idx < chars.count {
      let char = chars[idx]
      if inQuotes {
        if char == quoteScalar {
          if idx + 1 < chars.count && chars[idx + 1] == quoteScalar {
            idx += 2
            continue
          } else {
            inQuotes = false
          }
        }
      } else {
        if char == quoteScalar {
          inQuotes = true
        } else if char == delimScalar {
          count += 1
        }
      }
      idx += 1
    }
    return count
  }

  private func findMode(_ values: [Int]) -> Int {
    var freq: [Int: Int] = [:]
    for val in values {
      freq[val, default: 0] += 1
    }
    return freq.max(by: { $0.value < $1.value })?.key ?? 0
  }

  // MARK: - Type Inference

  /// Infer a typed value from a raw string field value.
  /// Cascade order: null -> bool -> int -> double -> date -> string.
  func inferType(_ value: String, wasQuoted: Bool, config: CsvConfiguration, diagnostics: inout DiagnosticCollection, range: SourceRange) -> CsvValue {
    // When type inference is disabled, only infer null for empty unquoted fields
    if !config.typeInference {
      if value.isEmpty && !wasQuoted {
        return .null
      }
      return .string(value)
    }

    // 1. Null: empty unquoted field, or value matches nullMarkers
    if value.isEmpty && !wasQuoted {
      return .null
    }
    if !wasQuoted && config.nullMarkers.contains(value) {
      return .null
    }

    // 2. Bool: true/false case-insensitive, then custom boolMappings
    let lowered = value.lowercased()
    if lowered == "true" {
      return .bool(true)
    }
    if lowered == "false" {
      return .bool(false)
    }
    if let mappings = config.boolMappings, let boolVal = mappings[value] {
      return .bool(boolVal)
    }

    // 3. Int: ^-?[0-9]+$, no leading zeros (except "0" itself), fits Int range
    if isIntPattern(value) {
      // Check for leading zeros
      if hasLeadingZeros(value) {
        return .string(value)
      }
      // Check Int range
      if let intVal = Int(value) {
        return .int(intVal)
      } else {
        // Overflow
        diagnostics.append(Diagnostic.warning(
          "Integer value '\(value)' overflows Int range",
          at: range,
          code: CsvDiagnosticCode.intOverflow.rawValue
        ))
        return .string(value)
      }
    }

    // 4. Double: decimal or scientific notation
    if isDoublePattern(value) {
      if let doubleVal = Double(value) {
        return .double(doubleVal)
      }
    }

    // 5. Date: matches any dateFormats pattern
    for format in config.dateFormats {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.dateFormat = format
      if let date = formatter.date(from: value) {
        return .date(date)
      }
    }

    // 6. String: fallback
    return .string(value)
  }

  /// Check if value matches ^-?[0-9]+$
  private func isIntPattern(_ value: String) -> Bool {
    guard !value.isEmpty else { return false }
    var startIndex = value.startIndex
    if value[startIndex] == "-" {
      startIndex = value.index(after: startIndex)
      guard startIndex < value.endIndex else { return false }
    }
    for ch in value[startIndex...] {
      if !ch.isNumber { return false }
    }
    return true
  }

  /// Check if the value has leading zeros (two or more digits where the first is 0).
  private func hasLeadingZeros(_ value: String) -> Bool {
    var s = value[value.startIndex...]
    if s.first == "-" {
      s = s.dropFirst()
    }
    guard s.count >= 2 else { return false }
    return s.first == "0"
  }

  /// Check if value matches a double pattern: decimal or scientific notation.
  private func isDoublePattern(_ value: String) -> Bool {
    guard !value.isEmpty else { return false }
    // Must contain a decimal point or exponent indicator to be a double (not just digits)
    let hasDecimal = value.contains(".")
    let hasExponent = value.contains("e") || value.contains("E")
    guard hasDecimal || hasExponent else { return false }
    // Try to parse as Double - the actual parsing validates the format
    return Double(value) != nil
  }

  // MARK: - Schema Validation

  /// Validate a parsed document against a schema, appending diagnostics.
  func validateSchema(document: inout CsvDocument, schema: CsvSchema) {
    var schemaDiagnostics = DiagnosticCollection()

    // Column name matching
    let headerNames = document.columnNames
    let schemaNames = schema.columns.map(\.name)

    if let headerNames {
      // Check for missing schema columns (in schema but not in header)
      for schemaDef in schema.columns {
        if !headerNames.contains(schemaDef.name) {
          schemaDiagnostics.append(Diagnostic.error(
            "Schema column '\(schemaDef.name)' not found in header",
            at: .empty,
            code: CsvDiagnosticCode.missingRequiredColumn.rawValue
          ))
        }
      }
      // Check for extra header columns (in header but not in schema)
      for headerName in headerNames {
        if !schemaNames.contains(headerName) {
          schemaDiagnostics.append(Diagnostic.warning(
            "Header column '\(headerName)' not defined in schema",
            at: .empty,
            code: CsvDiagnosticCode.extraColumn.rawValue
          ))
        }
      }
    }

    // Type checking and required/nullable validation
    for row in document.rows {
      for (fieldIdx, field) in row.fields.enumerated() {
        // Determine which schema column this field maps to
        let colDef: ColumnDef?
        if let headerNames {
          guard fieldIdx < headerNames.count else { continue }
          let colName = headerNames[fieldIdx]
          colDef = schema.columns.first { $0.name == colName }
        } else {
          colDef = fieldIdx < schema.columns.count ? schema.columns[fieldIdx] : nil
        }

        guard let colDef else { continue }

        // Required/nullable check
        if colDef.required && field.typedValue == .null {
          schemaDiagnostics.append(Diagnostic.error(
            "Row \(row.index): required column '\(colDef.name)' is null",
            at: field.range,
            code: CsvDiagnosticCode.nullRequiredField.rawValue
          ))
        }

        // Type mismatch check (null values pass for non-required columns)
        if field.typedValue != .null {
          let actualType = field.typedValue.typeName
          if actualType != colDef.type {
            schemaDiagnostics.append(Diagnostic.error(
              "Row \(row.index): column '\(colDef.name)' expected type '\(colDef.type)' but got '\(actualType)' (value: '\(field.value)')",
              at: field.range,
              code: CsvDiagnosticCode.typeMismatch.rawValue
            ))
          }
        }
      }
    }

    // Merge schema diagnostics into the document
    var allDiags = document.diagnostics
    for diag in schemaDiagnostics {
      allDiags.append(diag)
    }
    document = CsvDocument(
      columnNames: document.columnNames, rows: document.rows,
      delimiter: document.delimiter, diagnostics: allDiags,
      columnCount: document.columnCount, sourceURL: document.sourceURL
    )
  }
}

// MARK: - Internal Result Types

struct ParseAllResult {
  let columnNames: [String]?
  let rows: [CsvRow]
  let columnCount: Int
}

struct RecordResult {
  let fields: [CsvField]
  let range: SourceRange
  let diagnostics: [Diagnostic]
}

// MARK: - Internal Parser

struct InternalParser {
  let source: String
  let utf8: String.UTF8View
  let delimiter: Character
  let delimScalar: UnicodeScalar
  let quoteScalar: UnicodeScalar
  let configuration: CsvConfiguration
  var diagnostics: DiagnosticCollection

  var currentIndex: String.UTF8View.Index
  var currentOffset: Int
  var currentLine: Int
  var currentColumn: Int

  init(source: String, delimiter: Character, configuration: CsvConfiguration, diagnostics: inout DiagnosticCollection) {
    self.source = source
    self.utf8 = source.utf8
    self.delimiter = delimiter
    self.delimScalar = delimiter.unicodeScalars.first!
    self.quoteScalar = configuration.quoteCharacter.unicodeScalars.first!
    self.configuration = configuration
    self.diagnostics = diagnostics
    self.currentIndex = source.utf8.startIndex
    self.currentOffset = 0
    self.currentLine = 0
    self.currentColumn = 0
  }

  var isAtEnd: Bool {
    currentIndex >= utf8.endIndex
  }

  mutating func peekByte() -> UInt8? {
    guard currentIndex < utf8.endIndex else { return nil }
    return utf8[currentIndex]
  }

  mutating func advanceByte() {
    guard currentIndex < utf8.endIndex else { return }
    let byte = utf8[currentIndex]
    currentIndex = utf8.index(after: currentIndex)
    currentOffset += 1
    if byte == 0x0A { // LF
      currentLine += 1
      currentColumn = 0
    } else if byte == 0x0D { // CR
      // Check if followed by LF -- handled separately
      currentLine += 1
      currentColumn = 0
    } else {
      currentColumn += 1
    }
  }

  func makePosition() -> SourcePosition {
    SourcePosition(offset: currentOffset, line: currentLine, column: currentColumn)
  }

  // MARK: - Full Parse

  mutating func parseAll() -> ParseAllResult {
    var columnNames: [String]?
    var rows: [CsvRow] = []
    var logicalRowIndex = 0
    var expectedColumnCount: Int?

    while !isAtEnd {
      guard let row = processNextRow(
        logicalRowIndex: &logicalRowIndex,
        expectedColumnCount: &expectedColumnCount,
        columnNames: &columnNames,
        appendDiagnostics: true
      ) else {
        continue
      }
      rows.append(row)
      logicalRowIndex += 1
    }

    if configuration.hasHeaderRow && columnNames == nil {
      columnNames = []
    }

    return ParseAllResult(
      columnNames: columnNames,
      rows: rows,
      columnCount: expectedColumnCount ?? 0
    )
  }

  // MARK: - Stream Parse

  mutating func parseStream(yield: (CsvRow) -> Void) {
    var columnNames: [String]?
    var logicalRowIndex = 0
    var expectedColumnCount: Int?

    while !isAtEnd {
      guard let row = processNextRow(
        logicalRowIndex: &logicalRowIndex,
        expectedColumnCount: &expectedColumnCount,
        columnNames: &columnNames,
        appendDiagnostics: false
      ) else {
        continue
      }
      yield(row)
      logicalRowIndex += 1
    }
  }

  // MARK: - Shared Row Processing

  /// Process the next row from input. Returns nil if the row was a comment,
  /// blank line, or header row (consumed but not yielded as data).
  private mutating func processNextRow(
    logicalRowIndex: inout Int,
    expectedColumnCount: inout Int?,
    columnNames: inout [String]?,
    appendDiagnostics: Bool
  ) -> CsvRow? {
    // Skip comment lines
    if let prefix = configuration.commentPrefix,
       isCommentLine(prefix: prefix) {
      skipCommentLine()
      return nil
    }

    // Skip blank lines
    if isBlankLine() && configuration.skipBlankLines {
      skipToEndOfLine()
      return nil
    }

    let sourceLine = currentLine
    let record = parseRecord()

    // Handle header row
    if configuration.hasHeaderRow && columnNames == nil {
      columnNames = processHeaderRow(
        record: record,
        appendDiagnostics: appendDiagnostics
      )
      expectedColumnCount = columnNames?.count
      return nil
    }

    if expectedColumnCount == nil {
      expectedColumnCount = record.fields.count
    }

    var rowDiags = record.diagnostics
    if appendDiagnostics {
      for diag in record.diagnostics {
        diagnostics.append(diag)
      }
    }

    checkRaggedRow(
      fields: record.fields, rowRange: record.range,
      expected: expectedColumnCount, rowIndex: logicalRowIndex,
      rowDiags: &rowDiags
    )

    // Apply type inference and maxFieldSize to fields
    let parser = CsvParser(configuration: configuration)
    var processedFields = record.fields.map { field -> CsvField in
      var fieldValue = field.value
      var fieldDiags: [Diagnostic] = []

      // maxFieldSize truncation
      if let maxSize = configuration.maxFieldSize, fieldValue.count > maxSize {
        fieldValue = String(fieldValue.prefix(maxSize))
        let diag = Diagnostic.warning(
          "Field at column \(field.columnIndex) truncated to \(maxSize) characters",
          at: field.range,
          code: CsvDiagnosticCode.fieldSizeLimitExceeded.rawValue
        )
        fieldDiags.append(diag)
        rowDiags.append(diag)
        if appendDiagnostics {
          diagnostics.append(diag)
        }
      }

      let typedValue = parser.inferType(
        fieldValue, wasQuoted: field.wasQuoted,
        config: configuration, diagnostics: &diagnostics,
        range: field.range
      )

      return CsvField(
        value: fieldValue, range: field.range,
        wasQuoted: field.wasQuoted, columnIndex: field.columnIndex,
        typedValue: typedValue
      )
    }

    // Row padding: when a row has fewer fields than expectedColumnCount,
    // append CsvField entries with empty value and .null typedValue
    if let expected = expectedColumnCount, processedFields.count < expected {
      let pos = record.range.end
      let emptyRange = SourceRange(start: pos, end: pos)
      for colIdx in processedFields.count..<expected {
        processedFields.append(CsvField(
          value: "", range: emptyRange, wasQuoted: false,
          columnIndex: colIdx, typedValue: .null
        ))
      }
    }

    return CsvRow(
      fields: processedFields,
      range: record.range,
      index: logicalRowIndex,
      sourceLineNumber: sourceLine,
      diagnostics: rowDiags,
      columnNames: columnNames
    )
  }

  private mutating func skipCommentLine() {
    let startPos = makePosition()
    skipToEndOfLine()
    let endPos = makePosition()
    diagnostics.append(Diagnostic.info(
      "Comment line skipped",
      at: SourceRange(start: startPos, end: endPos),
      code: CsvDiagnosticCode.commentLineSkipped.rawValue
    ))
  }

  private mutating func processHeaderRow(
    record: RecordResult,
    appendDiagnostics: Bool
  ) -> [String] {
    var names = record.fields.map(\.value)
    if configuration.trimWhitespace {
      names = names.map {
        $0.trimmingCharacters(in: .whitespaces)
      }
    }
    var seen: Set<String> = []
    for name in names {
      if seen.contains(name) {
        diagnostics.append(Diagnostic.warning(
          "Duplicate column name '\(name)'",
          at: record.range,
          code: CsvDiagnosticCode.duplicateColumnName.rawValue
        ))
      }
      seen.insert(name)
    }
    if appendDiagnostics {
      for diag in record.diagnostics {
        diagnostics.append(diag)
      }
    }
    return names
  }

  private mutating func checkRaggedRow(
    fields: [CsvField], rowRange: SourceRange,
    expected: Int?, rowIndex: Int,
    rowDiags: inout [Diagnostic]
  ) {
    guard let expected = expected,
          fields.count != expected else { return }
    let severity: Severity = configuration.strictMode
      ? .error : .warning
    let direction = fields.count < expected
      ? "too few" : "too many"
    let message = "Row \(rowIndex) has \(fields.count) "
      + "fields, expected \(expected) (\(direction))"
    let diag = Diagnostic(
      severity: severity, message: message,
      range: rowRange,
      code: CsvDiagnosticCode.inconsistentFieldCount.rawValue
    )
    rowDiags.append(diag)
    diagnostics.append(diag)
  }

  // MARK: - Record Parsing

  /// Parse a single record (row).
  mutating func parseRecord() -> RecordResult {
    var fields: [CsvField] = []
    var rowDiagnostics: [Diagnostic] = []
    let recordStart = makePosition()
    var columnIndex = 0

    while true {
      let (field, fieldDiags) = parseField(
        columnIndex: columnIndex
      )
      fields.append(field)
      rowDiagnostics.append(contentsOf: fieldDiags)
      columnIndex += 1

      if isAtEnd { break }
      guard let byte = peekByte() else { break }

      let delimByte = UInt8(ascii: delimScalar)
      if byte == delimByte {
        advanceByte()
        if isAtEnd || peekByte().map(isNewlineByte) == true {
          let pos = makePosition()
          fields.append(CsvField(
            value: "", range: SourceRange(start: pos, end: pos),
            wasQuoted: false, columnIndex: columnIndex
          ))
          if !isAtEnd { consumeNewline() }
          break
        }
        continue
      } else if isNewlineByte(byte) {
        consumeNewline()
        break
      } else {
        break
      }
    }

    let recordEnd = makePosition()
    return RecordResult(
      fields: fields,
      range: SourceRange(start: recordStart, end: recordEnd),
      diagnostics: rowDiagnostics
    )
  }

  // MARK: - Helpers

  func isNewlineByte(_ byte: UInt8) -> Bool {
    byte == 0x0A || byte == 0x0D
  }

  mutating func consumeNewline() {
    guard let byte = peekByte() else { return }
    if byte == 0x0D {
      advanceByte()
      if let next = peekByte(), next == 0x0A {
        // CRLF - but we already incremented the line in advanceByte() for CR
        // We need to NOT increment line again for LF after CR
        currentIndex = utf8.index(after: currentIndex)
        currentOffset += 1
        // Don't change line/column since it was already handled by CR
      }
    } else if byte == 0x0A {
      advanceByte()
    }
  }

  mutating func isCommentLine(prefix: String) -> Bool {
    guard !isAtEnd else { return false }
    let prefixUTF8 = Array(prefix.utf8)
    guard prefixUTF8.count > 0 else { return false }

    var lookahead = currentIndex
    for prefixByte in prefixUTF8 {
      guard lookahead < utf8.endIndex else { return false }
      if utf8[lookahead] != prefixByte { return false }
      lookahead = utf8.index(after: lookahead)
    }
    return true
  }

  mutating func isBlankLine() -> Bool {
    guard !isAtEnd else { return false }
    guard let byte = peekByte() else { return false }
    return isNewlineByte(byte)
  }

  mutating func skipToEndOfLine() {
    while !isAtEnd {
      guard let byte = peekByte() else { break }
      if isNewlineByte(byte) {
        consumeNewline()
        return
      }
      advanceByte()
    }
  }
}
