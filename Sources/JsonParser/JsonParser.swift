import Foundation
import ParserCore

public struct JsonParser: ParserProtocol, Sendable {
  public typealias Result = JsonParseResult

  static let maxDepth = 512

  public init() {}

  // MARK: - ParserProtocol

  public func parse(_ source: String) -> JsonParseResult {
    var lexer = JsonLexer(source)
    let tokens = lexer.tokenize()
    var state = ParserState(tokens: tokens, diagnostics: lexer.diagnostics)

    let parsed = parseValue(&state)
    if parsed != nil {
      if state.currentKind != .eof { state.expected("Unexpected content after top-level value", .trailingContent) }
    } else if state.currentKind == .eof {
      state.expected("Empty input", .emptyInput)
    } else {
      state.expected("Unexpected token '\(state.currentToken.literal)'", .expectedValue)
    }
    return JsonParseResult(value: parsed?.value, ast: parsed?.node, tokens: tokens, diagnostics: state.diagnostics)
  }

  public func tokenize(_ source: String) -> [JsonToken] {
    var lexer = JsonLexer(source)
    return lexer.tokenize()
  }

  // MARK: - File-based convenience

  /// Reads a file. JSON is always UTF-8 (RFC 8259, 8.1), so a file in UTF-16 or UTF-32 throws `SourceFileError.invalidEncoding`.
  public func parseFile(at url: URL) throws -> JsonParseResult {
    parse(try SourceFileReader().read(at: url, encoding: .utf8))
  }
}
