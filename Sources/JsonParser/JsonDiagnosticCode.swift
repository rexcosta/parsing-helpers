public enum JsonDiagnosticCode: String, Sendable, Equatable, Codable {
  case unterminatedString
  case invalidEscapeSequence
  case leadingZeros
  case unexpectedCharacter
  case invalidLiteral
  case loneSurrogate
  case trailingDot
  case emptyExponent
  case loneMinus
  case unescapedControlCharacter
  case leadingPlusSign
  case trailingComma
  case duplicateKey
  case depthLimitExceeded
  case emptyInput
  case trailingContent
  case precisionLoss
  case expectedColon
  case expectedComma
  case expectedValue
  case expectedClosingBrace
  case expectedClosingBracket
  case nonStringKey
}
