import Foundation
import ParserCore
import Synchronization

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
    document(CsvReader(source, configuration: configuration))
  }

  /// Parse a CSV string and return rows as an async stream. Never throws.
  ///
  /// A row is made when it is asked for. What there is to say about the text in front of a row, such as about the header, stands
  /// in its `diagnostics`. With a wrong configuration there are no rows.
  ///
  /// A loop over many rows is much faster outside of the main actor, because the thread changes for each row there.
  public func parseStream(_ source: String) -> AsyncStream<CsvRow> {
    stream(CsvReader(source, configuration: configuration))
  }

  // MARK: - File-based APIs

  /// Parse a file at the given URL and return a complete document. Throws `SourceFileError` for IO failures.
  public func parseFile(at url: URL) throws -> CsvDocument {
    document(try reader(for: url), url: url)
  }

  /// Parse a file at the given URL and return rows as an async stream. Throws `SourceFileError` for IO failures.
  ///
  /// The file is read while the rows are asked for, as far as they need it. Only a file in another encoding than UTF-8 is read
  /// as a whole.
  public func parseFileStream(at url: URL) throws -> AsyncStream<CsvRow> {
    stream(try reader(for: url))
  }

  // MARK: - Reading

  private func reader(for url: URL) throws -> CsvReader {
    let files = SourceFileReader(), file = try files.parts(of: url, size: 1 << 18)
    let encoding = configuration.encoding ?? file.encoding ?? .utf8
    guard encoding == .utf8 else {
      return CsvReader(try files.read(at: url, encoding: configuration.encoding), configuration: configuration)
    }
    return CsvReader(Array(file.first), configuration: configuration) { Array(try file.next()) }
  }

  private func document(_ reader: CsvReader, url: URL? = nil) -> CsvDocument {
    if let problem = configuration.problem {
      return CsvDocument(
        columnNames: nil, rows: [], delimiter: reader.delimiter, diagnostics: DiagnosticCollection([problem]), columnCount: 0, sourceURL: url)
    }
    var reader = reader, rows: [CsvRow] = [], messages: [Diagnostic] = []
    while let row = reader.next() {
      messages += reader.takeMessages() + row.diagnostics
      rows.append(row)
    }
    messages += reader.takeMessages()
    return CsvDocument(
      columnNames: reader.columnNames, rows: rows, delimiter: reader.delimiter, diagnostics: DiagnosticCollection(messages),
      columnCount: reader.columnCount ?? 0, sourceURL: url)
  }

  private func stream(_ reader: CsvReader) -> AsyncStream<CsvRow> {
    guard configuration.problem == nil else { return AsyncStream { $0.finish() } }
    let reader = Mutex(reader)
    return AsyncStream { reader.withLock { $0.nextWithMessages() } }
  }
}
