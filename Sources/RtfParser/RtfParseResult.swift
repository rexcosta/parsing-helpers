import ParserCore

public struct RtfParseResult: ParseResultProtocol, Sendable, Equatable, Codable {
    public typealias Value = RtfDocument
    public typealias Token = RtfToken
    public typealias ASTNode = RtfASTNode

    public let value: RtfDocument?
    public let ast: RtfASTNode?
    public let tokens: [RtfToken]
    public let diagnostics: DiagnosticCollection

    public init(value: RtfDocument?, ast: RtfASTNode?, tokens: [RtfToken], diagnostics: DiagnosticCollection) {
        self.value = value; self.ast = ast; self.tokens = tokens; self.diagnostics = diagnostics
    }
}
