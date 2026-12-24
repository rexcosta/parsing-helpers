import Foundation

public struct CsvSchema: Sendable, Equatable, Codable {
  public let columns: [ColumnDef]

  public init(columns: [ColumnDef]) {
    self.columns = columns
  }
}

public struct ColumnDef: Sendable, Equatable, Codable {
  public let name: String
  public let type: String
  public let required: Bool

  public init(name: String, type: String, required: Bool = false) {
    self.name = name
    self.type = type
    self.required = required
  }
}
