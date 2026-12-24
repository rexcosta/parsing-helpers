import DiagramRenderer
import LayoutEngine
import SwiftUI
import XCTest
@testable import MermaidRenderer

/// Quick ways to look at a drawing.
extension MermaidDrawing {
    init(_ text: String, style: DiagramStyle = .mermaid) {
        self = MermaidRenderer(style: style).render(text)
    }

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
        try XCTUnwrap(edges.first { $0.id == id }, "no arrow '\(id)'", file: file, line: line)
    }

    /// The boxes as text: `A`, and `one(A B)` for a group.
    var tree: String {
        func names(_ nodes: [PositionedNode]) -> String {
            nodes.map { $0.children.isEmpty ? $0.id : "\($0.id)(\(names($0.children)))" }.joined(separator: " ")
        }
        return names(layout?.nodes ?? [])
    }

    /// The arrows as text, in the order of their ids: `A>B`.
    var arrows: [String] { edges.map { "\($0.source)>\($0.target)" } }

    /// The distances between the places where arrows go down from a box.
    func distancesOfArrows(below id: String) -> [Double] {
        let places = Set(edges.filter { $0.source == id }.compactMap(\.points.first?.x)).sorted()
        return zip(places.dropFirst(), places).map { $0 - $1 }
    }
}

extension PositionedNode {
    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    var middle: Point { Point(x: x + width / 2, y: y + height / 2) }
}

extension PositionedLabel {
    var frame: CGRect { CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height) }
}
