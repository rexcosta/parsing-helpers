public protocol ParserProtocol: Sendable {
  associatedtype Result: ParseResultProtocol

  init()
  func parse(_ source: String) -> Result
  func tokenize(_ source: String) -> [Result.Token]
}
