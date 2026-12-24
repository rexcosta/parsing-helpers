public enum YamlDiagnosticCode: String, Sendable, Equatable, Codable {
  case unexpectedCharacter
  case unterminatedString
  case invalidEscapeSequence
  case unexpectedToken
  case expectedValue
  case expectedMappingValue
  case duplicateKey
  case depthLimitExceeded
  case invalidIndentation
  case undefinedAlias
  case duplicateAnchor
  case circularReference
  case emptyInput
  case unterminatedBlockScalar
}
