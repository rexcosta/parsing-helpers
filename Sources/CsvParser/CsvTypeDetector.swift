import Foundation

/// Finds out what the text of a field stands for.
struct CsvTypeDetector {
  /// What a text can stand for. A `CsvValue` holds a type of Foundation, and handing that on takes longer.
  enum Finding {
    case nothing, text, flag(Bool), whole(Int), decimal(Double), date(secondsSince1970: Double)
    /// It looks like a number, but no type can hold it.
    case tooLarge(CsvDiagnosticCode)
  }

  // Not the whole configuration: it holds a type of Foundation too.
  private let isOn: Bool, nullMarkers: [String], boolMappings: [String: Bool]
  /// For each byte whether a null marker or a truth value can begin with it. Other texts need not be compared with them.
  private let canBeginWord: [Bool]
  private var dateFormats: [CsvDateFormat]

  init(_ configuration: CsvConfiguration) {
    isOn = configuration.typeInference
    nullMarkers = configuration.nullMarkers
    boolMappings = configuration.boolMappings ?? [:]
    dateFormats = configuration.dateFormats.map(CsvDateFormat.init)
    // Equal texts can have different bytes, but only outside of ASCII: `é` is one character, or `e` with an accent behind it.
    var isFirst = (0...255).map { $0 >= 0x80 }
    let words = nullMarkers + boolMappings.keys + ["true", "TRUE", "false", "FALSE"]
    for byte in words.compactMap(\.decomposedStringWithCanonicalMapping.utf8.first) { isFirst[Int(byte)] = true }
    canBeginWord = isFirst
  }

  mutating func find(in text: String, wasQuoted: Bool) -> Finding {
    if text.isEmpty && !wasQuoted { return .nothing }
    guard isOn else { return .text }
    if canBeginWord[Int(text.utf8.first ?? 0xFF)] {
      if !wasQuoted && nullMarkers.contains(text) { return .nothing }
      if let flag = flag(text) { return .flag(flag) }
    }
    if let number = number(text) { return number }
    for index in dateFormats.indices {
      if let date = dateFormats[index].date(from: text) { return .date(secondsSince1970: date) }
    }
    return .text
  }

  private func flag(_ text: String) -> Bool? {
    switch text.utf8.count {
    case 4 where text.lowercased() == "true": true
    case 5 where text.lowercased() == "false": false
    default: boolMappings[text]
    }
  }

  /// Reads `-12`, `.5` or `1.5e-3`. Nil if the text is no number in decimal digits.
  private func number(_ text: String) -> Finding? {
    let utf8 = text.utf8, bytes = utf8.span
    var digits = 0, isWhole = true, hasExponent = false, canHaveSign = true
    for place in bytes.indices {
      let byte = bytes[place]
      if UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte {
        digits += 1
        canHaveSign = false
      } else if canHaveSign && (byte == UInt8(ascii: "-") || byte == UInt8(ascii: "+")) {
        canHaveSign = false
      } else if isWhole && byte == UInt8(ascii: ".") {
        (isWhole, canHaveSign) = (false, false)
      } else if !hasExponent && digits > 0 && (byte == UInt8(ascii: "e") || byte == UInt8(ascii: "E")) {
        (digits, isWhole, hasExponent, canHaveSign) = (0, false, true, true)
      } else {
        return nil
      }
    }
    guard digits > 0 else { return nil }
    guard isWhole else {
      guard let number = Double(text), number.isFinite else { return .tooLarge(.doubleOverflow) }
      return .decimal(number)
    }
    if bytes[0] == UInt8(ascii: "+") { return nil }
    if digits > 1 && bytes[bytes.count - digits] == UInt8(ascii: "0") { return .text } // such as a postal code
    return Int(text).map { .whole($0) } ?? .tooLarge(.intOverflow)
  }
}
