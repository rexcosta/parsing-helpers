public enum YamlTokenKind: String, Sendable, Equatable, Hashable, Codable {
  // Structure
  case documentStart       // ---
  case documentEnd         // ...
  case mappingValue        // :
  case sequenceEntry       // -
  case flowMappingStart    // {
  case flowMappingEnd      // }
  case flowSequenceStart   // [
  case flowSequenceEnd     // ]
  case comma               // ,

  // Scalars
  case plainScalar
  case singleQuotedScalar
  case doubleQuotedScalar
  case literalBlockScalar  // |
  case foldedBlockScalar   // >

  // References
  case anchor              // &name
  case alias               // *name

  // Other
  case comment             // # ...
  case newline
  case whitespace
  case eof
  case unknown
}
