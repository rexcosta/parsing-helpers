import MermaidCore
import ParserCore
import XCTest

/// The statements beside nodes and edges: `class`, `classDef`, `linkStyle` and `click`.
final class FlowchartStatementTests: XCTestCase {

    func test_FP59_class() {
        let applications = parseFlowchart("class A red\nclass A,B red\nclass A, 1.b blue; X").diagram?.classApplications
        XCTAssertEqual(applications?.map(\.nodeIds), [["A"], ["A", "B"], ["A", "1.b"]])
        XCTAssertEqual(applications?.map(\.className), ["red", "red", "blue"])
    }

    func test_FP64_FP65_click() {
        for (text, action) in [
            ("\"u\"", ClickActionType.url("u")), ("href \"u\"", .url("u")), ("go", .callback("go")), ("call go()", .callback("go")), ("call go", .callback("go")),
            ("href", .callback("href")), ("call", .callback("call")),
        ] {
            for (tooltip, expected) in [("", nil), (" \"a tip\"", "a tip")] where !(text == "href" && expected != nil) {
                let (diagram, diagnostics) = parseFlowchart("click A \(text)\(tooltip) ; X")
                XCTAssertEqual(diagram?.clickActions.map(\.action), [action], text + tooltip)
                XCTAssertEqual(diagram?.clickActions.map(\.tooltip), [expected], text + tooltip)
                XCTAssertEqual(diagram?.clickActions.map(\.range.end.column), ["click A \(text)\(tooltip)".count], text + tooltip)
                XCTAssertEqual(diagram?.nodes.map(\.id), ["X"], text + tooltip)
                XCTAssertTrue(diagnostics.isEmpty, text + tooltip)
            }
        }
    }

    func test_EH11_leftoversAreReported() {
        for (line, text) in [
            ("class", "class"), ("class A", "class A"), ("class A,B", "class A,B"), ("class A, red", "class A, red"), ("class A| red", "class A| red"),
            ("class A red blue", "blue"), ("class A red,blue", ",blue"), ("classDef", "classDef"), ("classDef red", "classDef red"),
            ("linkStyle fill:red", "linkStyle fill:red"), ("linkStyle 0", "linkStyle 0"), ("linkStyle 0 interpolate basis", "linkStyle 0 interpolate basis"),
            ("click", "click"), ("click A", "click A"), ("click A \"u\" \"a tip\" _blank", "_blank"), ("click A call go(1) \"a tip\"", "(1) \"a tip\""),
        ] {
            let (diagram, diagnostics) = parseFlowchart("  \(line)\nX --> Y")
            XCTAssertEqual(diagram?.nodes.map(\.id), ["X", "Y"], line)
            XCTAssertEqual(diagnostics.map(\.message), ["Unrecognized text '\(text)' is left out of the diagram"], line)
        }
    }
}
