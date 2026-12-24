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

    // Empty input check
    if state.currentKind == .eof {
      state.diagnostics.append(Diagnostic.error(
        "Empty input",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.emptyInput.rawValue
      ))
      return JsonParseResult(value: nil, ast: nil, tokens: tokens, diagnostics: state.diagnostics)
    }

    // Check for unexpected first token
    switch state.currentKind {
    case .rightBrace, .rightBracket, .comma, .colon:
      state.diagnostics.append(Diagnostic.error(
        "Unexpected token '\(state.currentToken.literal)'",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.expectedValue.rawValue
      ))
      return JsonParseResult(
        value: nil, ast: nil, tokens: tokens, diagnostics: state.diagnostics
      )
    default:
      break
    }

    let (value, ast) = parseValue(&state)

    // Check for trailing content
    if state.currentKind != .eof {
      state.diagnostics.append(Diagnostic.error(
        "Unexpected content after top-level value",
        at: state.currentToken.range,
        code: JsonDiagnosticCode.trailingContent.rawValue
      ))
    }

    return JsonParseResult(
      value: value, ast: ast, tokens: tokens, diagnostics: state.diagnostics
    )
  }

  public func tokenize(_ source: String) -> [JsonToken] {
    var lexer = JsonLexer(source)
    return lexer.tokenize()
  }

  // MARK: - File-based convenience

  public func parseFile(at url: URL) throws -> JsonParseResult {
    let reader = SourceFileReader()
    let source = try reader.read(at: url)
    return parse(source)
  }
}

// MARK: - Parser State

struct ParserState {
  let tokens: [JsonToken]
  var position: Int = 0
  var depth: Int = 0
  var diagnostics: DiagnosticCollection

  var currentToken: JsonToken {
    tokens[position]
  }

  var currentKind: JsonTokenKind {
    tokens[position].kind
  }

  mutating func advance() {
    if position < tokens.count - 1 {
      position += 1
    }
  }
}
