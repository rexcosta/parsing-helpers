import Foundation

/// Reads the dates of one format. Those without a zone are in UTC.
struct CsvDateFormat {
  private enum Kind { case isoDate, isoDateAndTime, other }

  private let pattern: String, kind: Kind
  /// How a date in this format looks: it begins with a digit, or it has a year of four digits.
  private let beginsWithDigit: Bool, hasLongYear: Bool
  /// It takes much longer to make one than to use it. So there is one for the whole text, once it is needed.
  private var formatter: DateFormatter?

  init(_ pattern: String) {
    self.pattern = pattern
    kind = pattern == "yyyy-MM-dd" ? .isoDate : pattern == "yyyy-MM-dd'T'HH:mm:ssZ" ? .isoDateAndTime : .other
    let first = pattern.first ?? "'", isShort = pattern.prefix { $0 == first }.count < 3
    beginsWithDigit = "yYuDdHhKkmsSA".contains(first) || isShort && "MLQqec".contains(first)
    hasLongYear = pattern.contains("yyyy")
  }

  /// The seconds since 1970, or nil if the text is no date in this format.
  mutating func date(from text: String) -> Double? {
    switch kind {
    case .isoDate: text.utf8.count == 10 ? isoDate(text) : nil
    case .isoDateAndTime: 20...25 ~= text.utf8.count ? isoDate(text) : nil
    case .other: canBeDate(text) ? read(text) : nil
    }
  }

  /// Most texts are no dates, and a `DateFormatter` needs long to find that out. With `dd.MM.yyyy` it also takes `1.2.3` for a
  /// day in the year 3.
  private func canBeDate(_ text: String) -> Bool {
    if beginsWithDigit, !(text.utf8.first.map(Self.isDigit) ?? false) { return false }
    return !hasLongYear || text.utf8.split(omittingEmptySubsequences: true) { !Self.isDigit($0) }.contains { $0.count >= 4 }
  }

  private mutating func read(_ text: String) -> Double? {
    if formatter == nil {
      let new = DateFormatter()
      new.locale = Locale(identifier: "en_US_POSIX")
      new.timeZone = .gmt
      new.dateFormat = pattern
      formatter = new
    }
    return formatter?.date(from: text)?.timeIntervalSince1970
  }

  fileprivate static func isDigit(_ byte: UInt8) -> Bool { UInt8(ascii: "0")...UInt8(ascii: "9") ~= byte }

  // MARK: - ISO 8601

  /// Reads `2026-07-01`, or with a time `2026-07-01T12:30:05Z`, `…+01:00`, `…+0100` or `…+01`.
  private mutating func isoDate(_ text: String) -> Double? {
    let utf8 = text.utf8, bytes = utf8.span
    guard bytes.has("-", at: 4), bytes.has("-", at: 7), let year = bytes.number(at: 0, count: 4, in: 0...9999) else { return nil }
    // Before 1583, a `DateFormatter` counts the days in the Julian calendar.
    guard year > 1582 else { return read(text) }
    guard let month = bytes.number(at: 5, in: 1...12), let day = bytes.number(at: 8, in: 1...31) else { return nil }
    let isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
    guard day <= (month == 2 ? (isLeapYear ? 29 : 28) : 30 + (month + month / 8) % 2) else { return nil }
    // The days since 1970. Each year begins in March here, so that a leap day is its last one.
    let march = month > 2 ? year : year - 1
    let days = march * 365 + march / 4 - march / 100 + march / 400 + ((month + 9) % 12 * 153 + 2) / 5 + day - 719_469
    guard kind == .isoDateAndTime else { return Double(days * 86_400) }

    guard bytes.has("T", at: 10), bytes.has(":", at: 13), bytes.has(":", at: 16), let hour = bytes.number(at: 11, in: 0...23),
      let minute = bytes.number(at: 14, in: 0...59), let second = bytes.number(at: 17, in: 0...59)
    else { return nil }
    var zone = 0
    switch bytes.count {
    case 20:
      guard bytes.has("Z", at: 19) else { return nil }
    case 22, 24, 25:
      guard bytes.has("+", at: 19) || bytes.has("-", at: 19), bytes.count != 25 || bytes.has(":", at: 22),
        let hours = bytes.number(at: 20, in: 0...23), let minutes = bytes.count == 22 ? 0 : bytes.number(at: bytes.count - 2, in: 0...59)
      else { return nil }
      zone = (hours * 60 + minutes) * (bytes.has("-", at: 19) ? -60 : 60)
    default:
      return nil
    }
    return Double(days * 86_400 + hour * 3600 + minute * 60 + second - zone)
  }
}

extension Span<UInt8> {
  fileprivate func has(_ sign: Unicode.Scalar, at place: Int) -> Bool { self[place] == UInt8(ascii: sign) }

  /// The number in the digits from a place on. Nil if other characters stand there, or if it is not in the range.
  fileprivate func number(at start: Int, count: Int = 2, in range: ClosedRange<Int>) -> Int? {
    var value = 0
    for place in start..<(start + count) {
      guard CsvDateFormat.isDigit(self[place]) else { return nil }
      value = value * 10 + Int(self[place] - UInt8(ascii: "0"))
    }
    return range ~= value ? value : nil
  }
}
