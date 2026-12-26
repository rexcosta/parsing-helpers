import DiagramRenderer
import LayoutEngine
import ParserCore
import SwiftUI
import XCTest
@testable import DbmlRenderer

/// The drawing of a text without mistakes.
func draw(_ lines: String..., file: StaticString = #filePath, line: UInt = #line) -> DbmlDrawing {
    let drawing = DbmlRenderer().render(lines.joined(separator: "\n"))
    XCTAssertEqual(drawing.diagnostics.map(\.message), [], file: file, line: line)
    return drawing
}

/// What stands in the box of a table: its name, and the texts of each row.
func table(_ name: String, _ rows: [String]...) -> NodeTable {
    NodeTable(title: [.init(name, isBold: true)], blocks: rows.isEmpty ? [] : [rows.map { $0.map { .init($0) } }])
}

/// Quick ways to look at a drawing.
extension DbmlDrawing {

    /// All boxes and groups. A group comes before its content.
    var nodes: [PositionedNode] {
        func all(_ nodes: [PositionedNode]) -> [PositionedNode] { nodes.flatMap { [$0] + all($0.children) } }
        return all(layout?.nodes ?? [])
    }

    var edges: [PositionedEdge] { layout?.edges ?? [] }

    func node(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> PositionedNode {
        try XCTUnwrap(nodes.first { $0.id == id }, "no box '\(id)'", file: file, line: line)
    }

    func edge(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> PositionedEdge {
        try XCTUnwrap(edges.first { $0.id == id }, "no line '\(id)'", file: file, line: line)
    }

    /// The boxes as text: `a`, and `one(a b)` for a group.
    var tree: String {
        func names(_ nodes: [PositionedNode]) -> String {
            nodes.map { $0.children.isEmpty ? $0.id : "\($0.id)(\(names($0.children)))" }.joined(separator: " ")
        }
        return names(layout?.nodes ?? [])
    }

    /// The lines as text, with the marks and texts at their ends: `users.id 1 -- 1+ posts.user_id`. The name stands behind a colon.
    var lines: [String] {
        edges.map { edge in
            func mark(_ end: ArrowStyle?) -> String {
                switch end {
                case .one: "1"
                case .zeroOrOne: "0-1"
                case .oneOrMore: "1+"
                case .zeroOrMore: "0+"
                default: String(describing: end)
                }
            }
            let look = style.edgeStyles[edge.id], name = edgeLabels[edge.id].map { ": \($0)" } ?? ""
            let source = "\(edge.source).\(sourceLabels[edge.id] ?? "")", target = "\(edge.target).\(targetLabels[edge.id] ?? "")"
            return "\(source) \(mark(look?.sourceArrowStyle)) -- \(mark(look?.arrowStyle)) \(target)\(name)"
        }
    }
}

extension PositionedNode {
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension PositionedLabel {
    var frame: CGRect { CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height) }
}
