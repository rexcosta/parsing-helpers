import ParserCore
import Foundation

public struct RtfParser: ParserProtocol, Sendable {
    public typealias Result = RtfParseResult

    static let maxDepth = 512

    public init() {}

    public func parse(_ source: String) -> RtfParseResult {
        var lexer = RtfLexer(source: source)
        let tokens = lexer.tokenize()
        var state = ParserState(tokens: tokens, diagnostics: lexer.diagnostics)
        let (document, ast) = parseDocument(&state)
        return RtfParseResult(value: document, ast: ast, tokens: tokens, diagnostics: state.diagnostics)
    }

    public func tokenize(_ source: String) -> [RtfToken] {
        var lexer = RtfLexer(source: source)
        return lexer.tokenize()
    }

    public func parseFile(at url: URL) throws -> RtfParseResult {
        let source = try SourceFileReader().read(at: url)
        return parse(source)
    }
}

// MARK: - Parser State

struct ParserState {
    let tokens: [RtfToken]
    var position: Int = 0
    var depth: Int = 0
    var diagnostics: DiagnosticCollection

    var currentToken: RtfToken { tokens[position] }
    var isAtEnd: Bool { tokens[position].isEOF }

    mutating func advance() {
        if position < tokens.count - 1 {
            position += 1
        }
    }
}
