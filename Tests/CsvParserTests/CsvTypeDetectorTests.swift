import CsvParser
import Foundation
import ParserCore
import ParserTestUtilities
import Testing

/// What the text of a field stands for, beyond the simple cases.
struct CsvTypeDetectorTests {
  /// The value of a field with this text, and the codes of the messages about it.
  private func read(_ text: String, dateFormats: [String]? = nil) throws -> (value: CsvValue, codes: [String?]) {
    var configuration = CsvConfiguration(delimiter: "|", commentPrefix: nil, hasHeaderRow: false)
    if let dateFormats { configuration.dateFormats = dateFormats }
    let document = CsvParser(configuration: configuration).parse(text)
    return (try #require(document.rows.first?.fields.first).typedValue, document.diagnostics.map(\.code))
  }

  @Test("AC-TYP-003, AC-TYP-006, AC-TYP-007: numbers", arguments: [
    ("0", .int(0)), ("-0", .int(0)), ("-12", .int(-12)), ("9223372036854775807", .int(.max)), ("-9223372036854775808", .int(.min)),
    (".5", .double(0.5)), ("-.5", .double(-0.5)), ("1.", .double(1)), ("+1.5", .double(1.5)), ("00.5", .double(0.5)), ("1e5", .double(100_000)),
    ("1E-3", .double(0.001)), ("-3.0e+2", .double(-300)), ("1.e2", .double(100)), ("1e-400", .double(0)),
    ("0.1000000000000000055511151231257827", .double(0.1)),
  ] as [(String, CsvValue)])
  func numbers(text: String, value: CsvValue) throws {
    let field = try read(text)
    #expect(field.value == value)
    #expect(field.codes == [])
  }

  @Test("AC-TYP-003, AC-TYP-006: what is no number in decimal digits is a text", arguments: [
    "٣", "１２", "٣.٥", "1٣", "0x1.8", "0xe", "0x1p3", "1_000", "1,5", ".", "-", "+", "-.", "e5", ".e5", "1e", "1e+", "1.2.3", "1e5.5", "1e5e5", "--1", "-+1",
    "+5", "1 ", " 1.5", "1.5 ", "555-1234", "007", "-007", "inf", "-infinity", "nane", "1e5\u{301}",
  ])
  func noNumbers(text: String) throws {
    let field = try read(text)
    #expect(field.value == .string(text))
    #expect(field.codes == [])
  }

  @Test("AC-TYP-005, AC-TYP-007: a number that is too large is a text with a warning", arguments: [
    ("9223372036854775808", .intOverflow), ("-9223372036854775809", .intOverflow), ("1e400", .doubleOverflow), ("-1.5e999", .doubleOverflow),
  ] as [(String, CsvDiagnosticCode)])
  func tooLargeNumbers(text: String, code: CsvDiagnosticCode) throws {
    let field = try read(text)
    #expect(field.value == .string(text))
    #expect(field.codes == [code.rawValue])
    let rows = CsvParser(configuration: CsvConfiguration(hasHeaderRow: false)).parse("\(text)\n1").rows
    #expect(rows.map { $0.diagnostics.map(\.code) } == [[code.rawValue], []])
  }

  @Test("AC-CFG-001: without type inference, each value is its text")
  func withoutTypeInference() {
    let text = "a,b,c,d,e,f\n1,true,NULL,2026-07-01,1e400,", document = CsvParser(configuration: CsvConfiguration(typeInference: false)).parse(text)
    #expect(document.rows.first?.fields.map(\.typedValue) == [
      .string("1"), .string("true"), .string("NULL"), .string("2026-07-01"), .string("1e400"), .null,
    ])
    #expect(document.diagnostics.isEmpty)
  }

  @Test("AC-TYP-012, AC-TYP-013: dates are in UTC, or in the zone that they name", arguments: [
    ("2026-07-01", 1_782_864_000), ("1970-01-01", 0), ("1969-12-31", -86_400), ("2024-02-29", 1_709_164_800), ("2000-02-29", 951_782_400), ("9999-12-31", 253_402_214_400),
    ("2026-07-01T12:30:05Z", 1_782_909_005), ("2026-07-01T12:30:05+0100", 1_782_905_405), ("2026-07-01T12:30:05+01:00", 1_782_905_405),
    ("2026-07-01T12:30:05-05:30", 1_782_928_805), ("2026-07-01T00:00:00-0000", 1_782_864_000), ("2026-07-01T12:30:05-01", 1_782_912_605),
  ] as [(String, Double)])
  func dates(text: String, seconds: Double) throws {
    #expect(try read(text).value == .date(Date(timeIntervalSince1970: seconds)))
  }

  @Test("AC-TYP-012, AC-TYP-013: what is no date in ISO 8601 is a text", arguments: [
    "26-07-01", "2026-7-1", "2026-07-1", "2026-13-01", "2026-00-01", "2026-07-00", "2026-06-31", "2026-02-29", "1900-02-29", "2026-07-01 ", " 2026-07-01", "2026-07-01x",
    "2026/07/01", "2026/07-01", "2026-07/01", "2026-0:-01", "02026-07-01", "2026-07", "2026-07-01T12:30:05", "2026-07-01 12:30:05Z", "2026-07-01T24:00:00Z", "2026-07-01T12:60:00Z", "2026-07-01T12:30:60Z",
    "2026-07-01T12:30Z", "2026-07-01T12:30:05Zx", "2026-07-01T12:30:05+1", "2026-07-01T12:30:05.5Z", "2026-07-0１", "1.2.3", "1-2-3", "2026-07-01T12:30:05z",
    "2026-07-01T12:30:05+100", "2026-07-01T12:30:05+24:00", "2026-07-01T12:30:05+01:60", "2026-07-01T12:30:05+01.00", "2026-07-01T12:30:05 0100", "2026-07-01 12:30:05+0100",
    "2026-07-01T12-30:05Z", "2026-07-01T12:30-05Z",
  ])
  func noDates(text: String) throws {
    #expect(try read(text).value == .string(text))
  }

  @Test("AC-TYP-014: other formats, in UTC as well", arguments: [
    ("dd/MM/yyyy", "01/07/2026", 1_782_864_000), ("MMM d, yyyy", "Jul 1, 2026", 1_782_864_000), ("yyyyMMdd'T'HHmm", "20260701T0130", 1_782_869_400),
    ("'on' yyyy-MM-dd", "on 2026-07-01", 1_782_864_000), ("HH:mm yyyy-MM-dd xxx", "12:00 2026-07-01 +02:00", 1_782_900_000),
  ] as [(String, String, Double)])
  func otherFormats(format: String, text: String, seconds: Double) throws {
    #expect(try read(text, dateFormats: [format]).value == .date(Date(timeIntervalSince1970: seconds)))
    #expect(try read("7 dwarfs", dateFormats: [format]).value == .string("7 dwarfs"))
    #expect(try read("2026-07-01", dateFormats: [format, "yyyy-MM-dd"]).value == .date(Date(timeIntervalSince1970: 1_782_864_000)))
  }

  @Test("AC-TYP-010, AC-TYP-011: a marker or a word for a truth value can begin with any character", arguments: [
    ("0", .null), ("-999", .null), ("-", .null), ("\u{e9}", .null), ("e\u{301}", .null), ("—", .null), ("Kein Wert", .null), ("1", .bool(true)), ("ñ", .bool(false)),
    ("n\u{303}", .bool(false)), ("00", .bool(false)), ("-9990", .int(-9990)), ("e", .string("e")), ("N/A", .string("N/A")), ("01", .string("01")),
    ("TRUE", .bool(true)), ("fAlse", .bool(false)), ("tru", .string("tru")), ("truex", .string("truex")), ("4rue", .string("4rue")),
  ] as [(String, CsvValue)])
  func words(text: String, value: CsvValue) {
    let configuration = CsvConfiguration(
      delimiter: "|", commentPrefix: nil, hasHeaderRow: false, nullMarkers: ["0", "-999", "-", "\u{e9}", "—", "Kein Wert"],
      boolMappings: ["1": true, "ñ": false, "00": false])
    #expect(CsvParser(configuration: configuration).parse(text).rows.first?.fields.first?.typedValue == value)
    let quoted = CsvParser(configuration: configuration).parse("\"\(text)\"").rows.first?.fields.first?.typedValue
    #expect(quoted == (value == .null ? CsvParser().parse("a\n\"\(text)\"").rows.first?.fields.first?.typedValue : value))
  }

  @Test("AC-TYP-004: digits behind a zero are a text, also with a format for dates that they would fit")
  func leadingZeros() throws {
    #expect(try read("01072026", dateFormats: ["ddMMyyyy"]).value == .string("01072026"))
    #expect(try read("11072026", dateFormats: ["ddMMyyyy"]).value == .int(11_072_026))
  }

  @Test("AC-TYP-014: a year with four letters in the format has four digits")
  func shortYears() throws {
    for text in ["1.2.3", "01.07.26", "1.7.226"] {
      #expect(try read(text, dateFormats: ["dd.MM.yyyy"]).value == .string(text))
    }
    #expect(try read("1.7.0026", dateFormats: ["dd.MM.yyyy"]).value != .string("1.7.0026"))
    #expect(try read("01.07.26", dateFormats: ["dd.MM.yy"]).value == .date(Date(timeIntervalSince1970: 1_782_864_000)))
    #expect(try read(" 01.07.26", dateFormats: ["dd.MM.yy"]).value == .string(" 01.07.26"))
  }

  @Test("AC-TYP-012: a date before 1583 is the day that a DateFormatter gives")
  func oldDates() throws {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .gmt
    formatter.dateFormat = "yyyy-MM-dd"
    for text in ["1500-02-29", "0001-01-01", "1582-10-04", "1582-10-15", "1583-01-01"] {
      #expect(try read(text).value == .date(try #require(formatter.date(from: text))), "\(text)")
    }
  }

  @Test("AC-PER-010: many texts take no longer than their length asks for")
  func manyTexts() {
    let text = String(repeating: "Some text,7 dwarfs,2026-07-0x,a.b,12:30\n", count: 4000)
    let time = computingTime { _ = CsvParser().parse(text) }
    #expect(time < .seconds(2))
  }
}
