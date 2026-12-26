import XCTest
import ParserTestUtilities
@testable import MarkdownParser

/// AC-PERF-009: Twice the text takes about twice the time, whatever stands in it.
final class MarkdownPerformanceACTests: XCTestCase {

    private let parser = MarkdownParser()

    /// The rest of the paragraph is not read again for each sign that could open a span.
    func test_AC_PERF_009_spansWithoutAnEnd() {
        for part in ["[", "![", "[a](", "**\\", "*[a", "\\``"] {
            assertTimeGrowsWithLength(of: part) { _ = parser.parseInline($0) }
        }
    }

    /// The signs that could be the end belong to other spans, or a code span hides them from one sign, but not from the next.
    func test_AC_PERF_009_spansBesideOtherSpans() {
        for (part, end) in [("a****", ""), ("***a\\*** ", ""), ("*[\\``](u)", "`a"), ("**[\\``](u)", "`a"), ("~~[\\``](u)", "`a")] {
            assertTimeGrowsWithLength(of: part, before: end) { _ = parser.parseInline($0) }
        }
    }

    /// Only the last ones of these brackets belong to a link.
    func test_AC_PERF_009_linksInLinks() {
        assertTimeGrowsWithLength {
            String(repeating: "[", count: $0 / 2) + String(repeating: "](u)", count: $0 / 8)
        } parse: {
            _ = parser.parseInline($0)
        }
    }

    func test_AC_PERF_009_longRowsOfOneSign() {
        for sign in [" ", "*"] {
            assertTimeGrowsWithLength(of: sign, behind: "a", before: "b") { _ = parser.parseInline($0) }
        }
    }

    func test_AC_PERF_009_endOfAHeading() {
        for sign in [" ", "#"] {
            assertTimeGrowsWithLength(of: sign, behind: "# a ", before: "#") { _ = parser.parse($0) }
        }
    }

    /// The nesting depth has a limit, so the time never grew with the square of the length here. But each level took long.
    func test_AC_PERF_009_quotesInOneLine() {
        func time(_ sign: String) -> Duration {
            let line = String(repeating: sign, count: 64_000)
            return (0..<3).map { _ in computingTime { _ = parser.parse(line) } }.min()!
        }
        let quotes = time(">"), letters = time("a")
        XCTAssertLessThan(quotes, letters * 20, "a line of quotes: \(quotes), a line of letters: \(letters)")
    }

    // MARK: - Results

    /// The ends of all spans are found in one go. What hides an end from one sign may not hide it from another one.
    func test_AC_PERF_009_sameEndsAsASearchForEachSign() {
        let expected: [(String, [InlineContent])] = [
            // Inside of a link text, a backtick has no partner behind the link
            ("[`a](u) ` b", [.link(text: [.text("`a")], url: "u"), .text(" ` b")]),
            ("*[`*](u)` b*", [.italic([.link(text: [.text("`*")], url: "u"), .text("` b")])]),
            ("**a [**b](u) c**", [.bold([.text("a [")]), .text("b](u) c**")]),
            // Only the second backtick is not escaped
            ("\\``a` b`", [.text("`"), .code("a"), .text(" b`")]),
            ("``a` b`` c`", [.code("a` b"), .text(" c`")]),
            ("~~a `~~` b~~", [.strikethrough([.text("a "), .code("~~"), .text(" b")])]),
            // Italic text goes on behind bold text, and there has to be something between the stars
            ("*a **b* c** d*", [.italic([.text("a "), .bold([.text("b* c")]), .text(" d")])]),
            ("***a** b*", [.bold([.text("*a")]), .text(" b*")]),
            ("****a****", [.bold([.italic([.text("*a")])]), .text("*")]),
            ("*****", [.bold([.text("*")])]),
            // A bracket belongs to the last open one, and a `)` ends each link that waits for it
            ("[a [b](u) c](v) ]", [.link(text: [.text("a "), .link(text: [.text("b")], url: "u"), .text(" c")], url: "v"), .text(" ]")]),
            ("[a](u [b](v)", [.link(text: [.text("a")], url: "u [b](v")]),
            ("*a  \nb*", [.italic([.text("a"), .hardBreak, .text("b")])]),
            ("a  \n*b*", [.text("a"), .hardBreak, .italic([.text("b")])]),
            // The last sign of a text, or of a span, can still open something, and there is nothing behind it
            ("a!", [.text("a!")]),
            ("a ~", [.text("a ~")]),
            ("[a]", [.text("[a]")]),
            ("a***", [.text("a***")]),
            // One `~` is none, and neither is a `]` without a `(`
            ("a~b", [.text("a~b")]),
            ("~a ~~", [.text("~a ~~")]),
            ("~~a~", [.text("~~a~")]),
            ("!`a`b`", [.text("!"), .code("a"), .text("b`")]),
            ("[a] (b)", [.text("[a] (b)")]),
            // An escaped sign closes nothing
            ("*a\\*", [.text("*a*")]),
            ("*a\\*b*", [.italic([.text("a*b")])]),
            ("***a\\***", [.bold([.text("*a*")])]),
            ("***a\\*** ", [.bold([.text("*a*")]), .text(" ")]),
            ("[a\\](b)", [.text("[a](b)")]),
            ("[a \\[ b](c)", [.link(text: [.text("a [ b")], url: "c")]),
            // As many stars as there are at the end, with something between them
            ("*a*", [.italic([.text("a")])]),
            ("**a*", [.text("*"), .italic([.text("a")])]),
            ("*a***", [.text("*a***")]),
            ("*****a*", [.bold([.text("*")]), .text("a*")]),
            ("******a", [.bold([.text("*")]), .text("*a")]),
            ("*`*`", [.text("*"), .code("*")]),
            // Backticks without a partner in the same span are text, and a span can end behind them
            ("[`](b)", [.link(text: [.text("`")], url: "b")]),
            ("~~``~~`", [.strikethrough([.text("``")]), .text("`")]),
            ("*``*`", [.italic([.text("``")]), .text("`")]),
            ("[*`*](b)`", [.link(text: [.italic([.text("`")])], url: "b"), .text("`")]),
            // A link that ends behind the span is no link in it
            ("*a [b](c* d)", [.italic([.text("a [b](c")]), .text(" d)")]),
            // Swift takes a sign with an accent for another character, and this Greek one for a backtick
            ("*\u{301}a*", [.text("*\u{301}a*")]),
            ("\u{1FEF}a\u{1FEF}", [.code("a")]),
        ]
        for (text, content) in expected {
            XCTAssertEqual(parser.parseInline(text), content, text)
        }
    }

    /// The `#` at the end of a heading belong to it if no blank stands in front of them.
    func test_AC_PERF_009_sameEndsOfHeadings() {
        for (text, content) in [("# a#", "a#"), ("# a #b#", "a #b#"), ("# a #", "a"), ("# a  ## ", "a")] {
            XCTAssertEqual(parser.parse(text), [.heading(level: 1, content: [.text(content)])], text)
        }
        for text in ["# #", "#  ## "] { XCTAssertEqual(parser.parse(text), [.heading(level: 1, content: [])], text) }
    }

    /// Only three signs of a line are looked for: `-`, `*` and `_`.
    func test_AC_PERF_009_sameRules() {
        for text in ["---", "* * *", "__ _"] { XCTAssertEqual(parser.parse(text), [.horizontalRule], text) }
        for text in ["...", "aaa"] { XCTAssertEqual(parser.parse(text), [.paragraph([.text(text)])], text) }
    }

    /// Blank lines at the end of a quote: the last one has no newline behind it, so it is none.
    func test_AC_PERF_009_sameLinesInAQuote() {
        XCTAssertEqual(parser.parse(">"), [.blockquote([])])
        XCTAssertEqual(parser.parse("> \n>"), [.blockquote([.blank])])
        XCTAssertEqual(parser.parse("> a\n>\n>\nb"), [.blockquote([.paragraph([.text("a")]), .blank]), .paragraph([.text("b")])])
        XCTAssertEqual(parser.parse("> > a\n> >\n> b"), [.blockquote([.blockquote([.paragraph([.text("a")])]), .paragraph([.text("b")])])])
    }
}
