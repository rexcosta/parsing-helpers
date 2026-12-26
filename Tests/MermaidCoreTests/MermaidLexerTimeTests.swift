import MermaidCore
import ParserTestUtilities
import XCTest

/// Twice the text takes about twice the time, whatever stands in it.
final class MermaidLexerTimeTests: XCTestCase {

    // MARK: - PP-11

    /// A row that is no arrow is not read again for each of its signs.
    func test_PP11_longRowsOfOneSign() {
        for (sign, end) in [(".", ""), (".", "--)"), ("-", ")"), ("=", ")")] {
            assertTimeGrowsWithLength(of: sign, behind: "flowchart LR\nA", before: end) { _ = MermaidLexer().tokenize($0) }
        }
    }

    /// The search for the end of a string in the next lines does not begin again in each line.
    func test_PP11_stringsWithoutAnEnd() {
        for end in ["\"", "\" x"] {
            assertTimeGrowsWithLength(of: "A[\\\"x\n", behind: "flowchart LR\n", before: end) { _ = MermaidLexer().tokenize($0) }
        }
        assertTimeGrowsWithLength {
            "flowchart LR\n" + String(repeating: "A[\\\"x\n", count: $0 / 10) + "\"" + String(repeating: " ", count: $0 / 2)
        } parse: {
            _ = MermaidLexer().tokenize($0)
        }
    }

    /// The last `"` does not end the string that begins with the first one, but the string in the second line. To a Markdown
    /// string it means nothing if another `"` stands in front of it.
    func test_PP11_stringsThatFindTheSameEnd() {
        for (text, strings) in [("A[\"x\nB[\\\"y\nz\"\\]", ["\"x", "\"y\nz\""]), ("A[\"x\nB[\\\"`y\n\\\" z\nw`\"", ["\"x", "\"`y"])] {
            let found = MermaidLexer().tokenize("flowchart LR\n" + text).compactMap { token in
                switch token.kind {
                case .stringLiteral(let text), .markdownStringLiteral(let text): text
                default: nil
                }
            }
            XCTAssertEqual(Array(found.prefix(2)), strings, text)
        }
    }

    /// Only a `"` behind a backtick ends a Markdown string. Without one, the string ends with its line.
    func test_PP11_quotesInAMarkdownString() {
        for (text, string) in [
            ("\"`a \"b\" c`\"]", "\"`a \"b\" c`\""), ("\"`a\nb`\"]", "\"`a\nb`\""), ("\"`a \"b\"]\nc", "\"`a \"b\"]"), ("\"`a\nb\"]", "\"`a"),
        ] {
            let strings = MermaidLexer().tokenize("flowchart LR\nA[" + text).compactMap { token in
                if case .markdownStringLiteral(let text) = token.kind { text } else { nil }
            }
            XCTAssertEqual(strings, [string], text)
        }
    }
}
