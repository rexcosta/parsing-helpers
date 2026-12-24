public enum XmlTokenKind: String, Sendable, Equatable, Hashable, Codable {
  case leftAngleBracket = "<"
  case rightAngleBracket = ">"
  case leftAngleBracketSlash = "</"
  case slashRightAngleBracket = "/>"
  case name = "name"
  case equals = "="
  case attributeValue = "attributeValue"
  case text = "text"
  case cdataSection = "cdataSection"
  case comment = "comment"
  case processingInstruction = "processingInstruction"
  case xmlDeclOpen = "xmlDeclOpen"
  case piClose = "piClose"
  case doctypeOpen = "doctypeOpen"
  case entityReference = "entityReference"
  case charReference = "charReference"
  case whitespace = "whitespace"
  case eof = "eof"
  case unknown = "unknown"

  // DTD Declaration Openers
  case elementDecl = "elementDecl"           // <!ELEMENT
  case attlistDecl = "attlistDecl"           // <!ATTLIST
  case entityDecl = "entityDecl"             // <!ENTITY
  case notationDecl = "notationDecl"         // <!NOTATION

  // DTD References
  case parameterEntityReference = "parameterEntityReference"  // %name;

  // DTD Keywords
  case systemKeyword = "systemKeyword"       // SYSTEM
  case publicKeyword = "publicKeyword"       // PUBLIC
  case ndataKeyword = "ndataKeyword"         // NDATA
  case emptyKeyword = "emptyKeyword"         // EMPTY
  case anyKeyword = "anyKeyword"             // ANY
  case pcdataKeyword = "pcdataKeyword"       // #PCDATA
  case requiredKeyword = "requiredKeyword"   // #REQUIRED
  case impliedKeyword = "impliedKeyword"     // #IMPLIED
  case fixedKeyword = "fixedKeyword"         // #FIXED

  // DTD Delimiters
  case leftBracket = "leftBracket"           // [
  case rightBracket = "rightBracket"         // ]
  case leftParen = "leftParen"              // (
  case rightParen = "rightParen"            // )

  // DTD Operators
  case pipeOperator = "pipeOperator"         // |
  case commaOperator = "commaOperator"       // ,
  case questionMark = "questionMark"         // ?
  case asteriskOperator = "asteriskOperator" // *
  case plusOperator = "plusOperator"          // +
}
