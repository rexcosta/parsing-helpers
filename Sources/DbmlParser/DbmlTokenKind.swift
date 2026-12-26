public enum DbmlTokenKind: String, Sendable, Equatable, Hashable, Codable {
  // Keywords, in any case. Only `ref` and `note` have a kind of their own in small letters.
  case kwProject = "Project"
  case kwTable = "Table"
  case kwEnum = "Enum"
  case kwRef = "Ref"
  case kwTableGroup = "TableGroup"
  case kwTablePartial = "TablePartial"
  case kwNote = "Note"
  case kwIndexes = "indexes"
  case kwChecks = "checks"
  case kwRecords = "Records"
  case kwAs = "as"
  case kwNull = "null"
  case kwNot = "not"
  case kwUnique = "unique"
  case kwPk = "pk"
  case kwPrimary = "primary"
  case kwKey = "key"
  case kwIncrement = "increment"
  case kwDefault = "default"
  case kwRefLower = "ref"
  case kwNoteLower = "note"
  case kwType = "type"
  case kwName = "name"
  case kwCascade = "cascade"
  case kwRestrict = "restrict"
  case kwSet = "set"
  case kwNo = "no"
  case kwAction = "action"
  case kwDelete = "delete"
  case kwUpdate = "update"
  case kwHeadercolor = "headercolor"
  case kwColor = "color"
  case kwTrue = "true"
  case kwFalse = "false"
  case kwBtree = "btree"
  case kwHash = "hash"
  case kwCheck = "check"

  // Punctuation
  case leftBrace = "{"
  case rightBrace = "}"
  case leftBracket = "["
  case rightBracket = "]"
  case leftParen = "("
  case rightParen = ")"
  case colon = ":"
  case comma = ","
  case dot = "."
  case semicolon = ";"
  case tilde = "~"
  case plus = "+"

  // Relationship operators
  case lessThan = "<"
  case greaterThan = ">"
  case dash = "-"
  case manyToMany = "<>"
  case questionMark = "?"

  // Literals
  case stringLiteral
  case quotedIdentifier
  case expressionLiteral
  case multiLineString
  case integerLiteral
  case decimalLiteral
  case boolLiteral
  case nullLiteral
  case hexColorLiteral

  // Other
  case identifier
  case comment
  case newline
  case whitespace
  case unknown
  case eof
}
