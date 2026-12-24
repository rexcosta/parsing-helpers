package extension String {
  /// Writes `List~List~int~~` as `List<List<int>>`. A `~` opens a type if a letter or digit follows, and else closes
  /// one. If only as many are left as are open, each of them closes one.
  var withAngleBrackets: String {
    var parts = split(separator: "~", omittingEmptySubsequences: false)
    var result = String(parts.removeFirst())
    var open = 0
    for (index, part) in parts.enumerated() {
      let left = parts.count - index // this `~` and those behind it
      let opensType = left > open + 1 && part.first.map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false
      if opensType {
        open += 1
        result += "<"
      } else if open > 0 {
        open -= 1
        result += ">"
      } else {
        result += "~"
      }
      result += part
    }
    return result
  }
}
