import XCTest

/// Fails if the time to parse a text grows much faster than its length. `text` makes a text of about so many bytes.
///
/// 32 times the text takes about 32 times as long, or 1,024 times if the parser reads the rest of the text again for each
/// part of it. The limit of 200 lies between them. So it does not matter if the computer is busy, or changes to a slower core.
public func assertTimeGrowsWithLength(
    from bytes: Int = 1_000,
    file: StaticString = #filePath,
    line: UInt = #line,
    text: (_ bytes: Int) -> String,
    parse: (String) -> Void
) {
    func time(_ text: String) -> Duration { computingTime { parse(text) } }

    let shortText = text(bytes), longText = text(32 * bytes)
    let short = (0..<5).map { _ in time(shortText) }.min()!
    var long = time(longText)
    if long > short * 200 { long = min(long, time(longText)) }
    let start = shortText.prefix(40).debugDescription
    XCTAssertLessThanOrEqual(long, short * 200, "\(start)…: \(short), but \(long) for 32 times the text", file: file, line: line)
}

/// The same for a text that has `part` again and again.
public func assertTimeGrowsWithLength(
    of part: String,
    behind start: String = "",
    before end: String = "",
    file: StaticString = #filePath,
    line: UInt = #line,
    parse: (String) -> Void
) {
    assertTimeGrowsWithLength(
        file: file, line: line, text: { start + String(repeating: part, count: $0 / part.utf8.count) + end }, parse: parse
    )
}
