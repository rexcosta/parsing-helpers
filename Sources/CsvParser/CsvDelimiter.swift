/// Finds out which sign stands between the fields: comma, tab, semicolon or `|`.
///
/// It is the one that stands equally often in as many of the first lines as possible. If that is true of more than one, it is
/// the one that stands there most often, and then the first one in this order.
///
/// - Parameter isWhole: False if more bytes can follow.
/// - Returns: Nil if the first lines go on behind the bytes.
func detectDelimiter(in bytes: [UInt8], isWhole: Bool, configuration: CsvConfiguration) -> Character? {
  let candidates: [Character] = [",", "\t", ";", "|"], signs = candidates.compactMap(\.asciiValue)
  let quote = Array(String(configuration.quoteCharacter).utf8), comment = Array((configuration.commentPrefix ?? "").utf8)
  var lines: [[Int]] = [] // how often each sign stands in each line
  var offset = 0
  while offset < bytes.count && lines.count < max(1, configuration.autoDetectSampleSize) {
    let start = offset
    var counts = [0, 0, 0, 0], isQuoted = false
    while offset < bytes.count && (isQuoted || bytes[offset] != 0x0A && bytes[offset] != 0x0D) {
      if bytes[offset...].starts(with: quote) {
        isQuoted.toggle()
        offset += quote.count
      } else {
        if !isQuoted, let index = signs.firstIndex(of: bytes[offset]) { counts[index] += 1 }
        offset += 1
      }
    }
    let isComment = !comment.isEmpty && bytes[start...].starts(with: comment)
    if offset > start && !isComment { lines.append(counts) }
    offset += 1
  }
  if offset >= bytes.count && !isWhole { return nil }
  var best = (candidate: Character(","), lines: 0, total: 0)
  for (index, candidate) in candidates.enumerated() {
    var frequencies: [Int: Int] = [:]
    for line in lines where line[index] > 0 { frequencies[line[index], default: 0] += 1 }
    let equal = frequencies.values.max() ?? 0, total = lines.reduce(0) { $0 + $1[index] }
    if (equal, total) > (best.lines, best.total) { best = (candidate, equal, total) }
  }
  return best.candidate
}
