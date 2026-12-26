/// What `DbmlRenderer` reports besides the messages of the parser.
public enum DbmlRendererDiagnosticCode: String, Sendable, Equatable, Hashable, Codable {
  /// A relationship or a group names a table that is not in the text.
  case undefinedTable
}
