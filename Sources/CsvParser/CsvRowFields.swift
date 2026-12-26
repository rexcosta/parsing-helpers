import ParserCore

/// The fields of a row. If a row lacks more than half of them, those are counted, but not kept: a few kilobytes of text can
/// have millions.
///
/// A `ContiguousArray` leaves room for the kind of the row, so this is as small as an array alone. An `Array` does not.
enum CsvRowFields: Sendable, Equatable, Codable {
  case whole(ContiguousArray<CsvField>)
  /// The fields that the text has, how many there should be, and where the row ends. For a row that lacks more than half.
  indirect case short(ContiguousArray<CsvField>, count: Int, end: SourcePosition)

  /// - Parameter count: How many fields there should be. The array can have room for all of them.
  init(_ fields: consuming ContiguousArray<CsvField>, count: Int, end: SourcePosition) {
    guard count > 2 * fields.count else {
      // Rows like this are in many files. With all fields, a loop with `row.fields[index]` is fast.
      while fields.count < count { fields.append(Self.missingField(fields.count, end)) }
      self = .whole(fields)
      return
    }
    self = .short(ContiguousArray(fields.map { $0 }), count: count, end: end) // `map` makes an array without room for the others.
  }

  var count: Int {
    switch self {
    case .whole(let fields): fields.count
    case .short(_, let count, _): count
    }
  }

  /// All fields. For `short`, this is a new array each time. For `whole`, nothing is copied.
  var all: [CsvField] {
    switch self {
    case .whole(let fields): Array(fields)
    case .short(let fields, let count, let end): Self.fill(fields, count, end)
    }
  }

  subscript(index: Int) -> CsvField {
    switch self {
    case .whole(let fields): fields[index]
    case .short(let fields, _, let end): index < fields.count ? fields[index] : Self.missingField(index, end)
    }
  }

  // Inside of the functions above, these two would take time for whole rows too.

  @inline(never)
  private static func fill(_ fields: ContiguousArray<CsvField>, _ count: Int, _ end: SourcePosition) -> [CsvField] {
    var all: [CsvField] = []
    all.reserveCapacity(count)
    all += fields
    for index in fields.count..<count { all.append(missingField(index, end)) }
    return all
  }

  @inline(never)
  private static func missingField(_ index: Int, _ end: SourcePosition) -> CsvField {
    CsvField(value: "", range: SourceRange(start: end, end: end), wasQuoted: false, columnIndex: index, typedValue: .null)
  }

  // Outside of this type, a short row is the same as a whole one that has all of the fields.

  static func == (left: CsvRowFields, right: CsvRowFields) -> Bool {
    if case .whole(let left) = left, case .whole(let right) = right { return left == right }
    if case .short(let some, let count, let end) = left, case .short(let others, count, end) = right, some.count == others.count {
      return some == others
    }
    return left.count == right.count && (0..<left.count).allSatisfy { left[$0] == right[$0] }
  }

  init(from decoder: Decoder) throws {
    self = .whole(try ContiguousArray(from: decoder))
  }

  func encode(to encoder: Encoder) throws {
    try all.encode(to: encoder)
  }
}
