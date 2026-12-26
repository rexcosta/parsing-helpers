/// The name of a table or an enum.
struct SchemaName {
  /// Nil if the text gives none. That means `public`.
  let schema: String?
  let name: String

  init(_ schema: String?, _ name: String) {
    self.schema = schema
    self.name = name
  }

  /// The name as DBML writes it, without `public`: `users`, `core.users`, `"order items"`. So two names have the same ID
  /// exactly if they mean the same.
  var id: String {
    [schema == "public" ? nil : schema, name].compactMap { $0?.quotedIfNeeded }.joined(separator: ".")
  }

  /// The name as a person reads it, with the schema if the text gives one. A name with a dot has quotes, because it would
  /// look like a schema and a name.
  var title: String {
    [schema, name].compactMap { $0?.quoted(ifItHas: ".") }.joined(separator: ".")
  }
}

extension String {
  /// A name with quotes, if it has the sign that stands between two names.
  func quoted(ifItHas separator: Character) -> String { contains(separator) ? "\"\(self)\"" : self }

  /// A name with the quotes that DBML needs around everything but letters, digits and `_`.
  var quotedIfNeeded: String {
    !isEmpty && allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" } ? self : "\"\(self)\""
  }
}
