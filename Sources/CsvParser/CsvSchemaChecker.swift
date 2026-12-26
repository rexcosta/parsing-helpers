import ParserCore

/// Compares a text with a schema.
struct CsvSchemaChecker {
  /// What is wrong with the header
  let headerProblems: [Diagnostic]
  /// What the schema says about each column of the text. Nil if it does not know the column.
  private let columns: [ColumnDef?]
  /// The places of the columns that need a value
  private let requiredColumns: [Int]

  /// - Parameter columnNames: The names in the header. Without one, the columns stand in the order of the schema.
  init(_ schema: CsvSchema, columnNames: [String]?) {
    let columns = columnNames?.map { name in schema.columns.first { $0.name == name } } ?? schema.columns
    self.columns = columns
    requiredColumns = columns.indices.filter { columns[$0]?.required == true }
    guard let columnNames else {
      headerProblems = []
      return
    }
    let missing = schema.columns.filter { !columnNames.contains($0.name) }.map {
      Diagnostic.error("Schema column '\($0.name)' not found in header", at: .empty, code: CsvDiagnosticCode.missingRequiredColumn.rawValue)
    }
    let extra = zip(columnNames, columns).filter { $0.1 == nil }.map {
      Diagnostic.warning("Header column '\($0.0)' not defined in schema", at: .empty, code: CsvDiagnosticCode.extraColumn.rawValue)
    }
    headerProblems = missing + extra
  }

  func problems(in fields: CsvRowFields, row: Int) -> [Diagnostic] {
    switch fields {
    case .whole(let fields): return zip(fields, columns).compactMap { problem(in: $0, $1, row: row) }
    case .short(let some, let count, _):
      // Of the columns that the row lacks, only those that need a value have a problem.
      let missing = requiredColumns.drop { $0 < some.count }.prefix { $0 < count }
      return zip(some, columns).compactMap { problem(in: $0, $1, row: row) } + missing.compactMap { problem(in: fields[$0], columns[$0], row: row) }
    }
  }

  private func problem(in field: CsvField, _ column: ColumnDef?, row: Int) -> Diagnostic? {
    guard let column else { return nil }
    if field.typedValue == .null {
      guard column.required else { return nil }
      let message = "Row \(row): required column '\(column.name)' is null"
      return .error(message, at: field.range, code: CsvDiagnosticCode.nullRequiredField.rawValue)
    }
    let type = field.typedValue.typeName
    guard type != column.type else { return nil }
    let message = "Row \(row): column '\(column.name)' expected type '\(column.type)' but got '\(type)' (value: '\(field.value)')"
    return .error(message, at: field.range, code: CsvDiagnosticCode.typeMismatch.rawValue)
  }
}
