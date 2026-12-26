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
  /// A directive that YAML does not allow like this, or a second one of the same kind.
  case invalidDirective
  /// A directive that YAML does not define, or a version of YAML that is newer than this parser.
  case unsupportedDirective
}
