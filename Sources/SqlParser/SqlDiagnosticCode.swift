public enum SqlDiagnosticCode: String, Sendable, Equatable, Codable {
  case unexpectedToken
  case missingToken
  case unterminatedString
  case unterminatedComment
  case unterminatedQuotedIdentifier
  case invalidEscapeSequence
  case invalidNumericLiteral
  case dialectNotSupported
  case deprecatedSyntax
  case nullComparisonWarning
  case implicitCrossJoin
  case incompleteInput
  case duplicateColumn
  case ambiguousColumnReference
  case unknownDialectFeature
  case emptyInput
  case depthLimitExceeded
}
