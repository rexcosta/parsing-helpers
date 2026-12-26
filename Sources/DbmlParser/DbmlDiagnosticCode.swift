public enum DbmlDiagnosticCode: String, Sendable, Equatable, Hashable, Codable {
  case unterminatedString
  case unterminatedQuotedIdentifier
  case unterminatedExpression
  case unterminatedMultiLineString
  case unterminatedComment
  case unexpectedCharacter
  case invalidHexColor
  case expectedToken
  case unexpectedToken
  case unclosedBlock
  case malformedColumn
  case malformedRelationship
  case duplicateDefinition
  case duplicateTableName
  case duplicateEnumName
  case duplicateColumnName
  case invalidRelationshipOperator
  case invalidColumnSetting
  case unknownSetting
  case missingSeparator
  case invalidReferentialAction
  case undefinedPartial
  case raggedRecords
  case emptyInput
  case depthLimitExceeded
}
