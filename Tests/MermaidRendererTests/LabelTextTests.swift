import DiagramRenderer
import LayoutEngine
import XCTest
@testable import MermaidRenderer

/// What a label of a Mermaid text looks like in the picture.
final class LabelTextTests: XCTestCase {

    private func check(_ cases: [(String, String)], file: StaticString = #filePath, line: UInt = #line) {
        for (label, text) in cases { XCTAssertEqual(LabelText.plain(label), text, label.debugDescription, file: file, line: line) }
    }

    func test_MR10_quotes() {
        check([
            ("a", "a"), ("\"a\"", "a"), ("\" a (b) \"", "a (b)"), ("say \"yes\"", "say \"yes\""), ("\"yes\" or \"no\"", "\"yes\" or \"no\""),
            ("\"", "\""), ("\"\"", ""), ("", ""), ("\"`a`\"", "a"), ("\"`\"", "`"), ("`a`", "`a`"),
            ("\"a \\\"b\\\" c\"", "a \"b\" c"),
            // A quote at one end only
            ("ab\"", "ab\""), ("\"ab", "\"ab"), ("ab`\"", "ab`\""), ("\"`ab\"", "`ab"),
        ])
    }

    func test_MR11_lines() {
        check([
            ("a<br/>b", "a\nb"), ("a<br>b<BR />c<br  />d", "a\nb\nc\nd"), ("a\\nb", "a\nb"), ("a\nb", "a\nb"), ("a\r\nb\rc", "a\nb\nc"),
            ("a <br/> b", "a\nb"), ("a <br/>b", "a\nb"), ("<br/>a<br/><br/>b<br/>", "a\n\nb"), ("\"a\n  b\"", "a\nb"), ("a\u{2028}b", "a\nb"),
            ("<br/>", ""), ("a<br class=\"x\">b", "a\nb"),
        ])
    }

    func test_MR11_blanks() {
        check([("  a  ", "a"), ("a \t  b", "a b"), ("a\u{0}b", "a b"), (" \t", ""), ("a\u{A0}\u{A0}b", "a\u{A0}\u{A0}b")])
    }

    func test_MR12_tags() {
        check([
            ("<b>a</b>", "a"), ("<span style=\"color:red\">a</span> b", "a b"), ("<I>a</I>", "a"), ("<strong>a</strong>b", "ab"),
            ("<img src='x.png' width='40' />", ""), ("a <span class=x>b", "a b"),
            ("<a href=\"u\">a</a>", "a"), ("Set<S>", "Set<S>"), ("<S>a</S>", "a"), ("Set<a>", "Set<a>"), ("a</b>", "a"),
            ("<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>", "a b\nc"),
            ("<p>a</p><p>b</p>", "a\nb"), ("<ul><li>a</li><li>b</li></ul>", "a\nb"), ("a<div>b</div>c", "a\nb\nc"), ("<h1>a</h1>b", "a\nb"),
            ("List<int>", "List<int>"), ("a < b", "a < b"), ("a <b", "a <b"), ("a<b && c>d", "a<b && c>d"), ("<", "<"), ("</>", "</>"),
            ("Map<String, List<int>>", "Map<String, List<int>>"), ("<<b>a</b>>", "<a>"), ("<brown>", "<brown>"), ("1<2<br>3>2", "1<2\n3>2"),
            ("<table><tr><th>a</th><th>b</th></tr></table>", "a b"), ("<span style=\"color: red\">a</span>", "a"), ("<ol reversed><li>a</li></ol>", "a"),
            ("<b-tree>", "<b-tree>"), ("a <b = c> d", "a <b = c> d"), ("Set<ab>, Set<b>", "Set<ab>, Set<b>"),
        ])
    }

    func test_MR13_entities() {
        check([
            ("#lt;b#gt;", "<b>"), ("#9829;", "♥"), ("#x2665;", "♥"), ("#X2665;", "♥"), ("&amp;", "&"), ("&#38;", "&"), ("&#x26;", "&"),
            ("#quot;a#quot;", "\"a\""), ("#35;", "#"), ("#amp;lt;", "&lt;"), ("a#nbsp;b", "a\u{A0}b"), ("#hearts; #infin; #eacute;", "♥ ∞ é"),
            ("#nothing;", "#nothing;"), ("#;", "#;"), ("&;", "&;"), ("#1114112;", "#1114112;"), ("#0;", "#0;"), ("#xD800;", "#xD800;"),
            ("a & b; c", "a & b; c"), ("C#; F#", "C#; F#"), ("#99999999999999999999999;", "#99999999999999999999999;"), ("#lt", "#lt"),
        ])
    }

    func test_MR14_icons() {
        check([
            ("fa:fa-car Car", "Car"), ("fab:fa-github", "github"), ("B fas:fa-spinner", "B"), ("fa:fa-car fa:fa-user", "car user"),
            ("a fa:fa-car b", "a b"), ("fa:x", "fa:x"), ("alfa:fa-car", "alfa:fa-car"), ("fa:fa-", "fa:fa-"),
            ("fa:fa-address-book Book", "Book"), ("fak:fa-my_icon a", "a"), ("foo:fa-car", "foo:fa-car"), ("fas:spinner", "fas:spinner"),
        ])
    }

    func test_MR15_markdownStrings() {
        check([
            ("\"`a **b** *c* _d_ __e__`\"", "a b c d e"), ("\"`**a\n b**`\"", "a\nb"), ("\"`2 * 3 * 4`\"", "2 * 3 * 4"), ("\"`a_b_c`\"", "a_b_c"),
            ("\"`a<br/>**b**`\"", "a\nb"), ("\"`#lt;b#gt;`\"", "<b>"), ("\"`\\*a\\*`\"", "*a*"),
            ("\"`&lt;b&gt;a&lt;/b&gt;`\"", "<b>a</b>"),
            ("2*3*4", "2*3*4"), ("a **b**", "a **b**"), ("\"a **b**\"", "a **b**"), ("a_b_c", "a_b_c"),
        ])
    }

    func test_MR16_longLabels() {
        for piece in ["a ", "<", "<b", "<b>", "#", "&", "#lt;", "**", "*a", "fa:", "\n", "<br/>", "\"", "`", "[a](", "_"] {
            let label = String(repeating: piece, count: 50_000 / piece.count)
            for text in [label, "\"`\(label)`\""] {
                let start = Date()
                _ = LabelText.plain(text)
                XCTAssertLessThan(Date().timeIntervalSince(start), 3, piece.debugDescription)
            }
        }
    }

    // MARK: - Sizes

    func test_MR17_textsHaveTheSizeOfTheirFont() throws {
        var style = DiagramStyle.mermaid
        (style.nodeFontSize, style.edgeFontSize) = (20, 9)
        let drawing = MermaidDrawing("---\ntitle: The title\n---\nflowchart\nA -- one<br>more --> B", style: style)
        let label = try XCTUnwrap(drawing.edge("0").label), title = try XCTUnwrap(drawing.nodes.last)
        XCTAssertEqual(Size(width: label.width, height: label.height), TextSize.of("one\nmore", fontSize: 9))
        XCTAssertEqual(Size(width: title.width, height: title.height), TextSize.of("The title", fontSize: 20))
    }
}
