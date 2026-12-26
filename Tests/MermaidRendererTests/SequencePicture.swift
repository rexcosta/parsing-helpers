import CoreGraphics
import DiagramRenderer
import Foundation
import LayoutEngine
@testable import MermaidRenderer

/// Looks at the picture of a sequence diagram as a reader does.
extension MermaidDrawing {

    /// The ids of what has no name in the text, by their first word.
    func helpers(_ word: String) -> [PositionedNode] { nodes.filter { $0.id.hasPrefix("\n\(word) ") } }
    func helperLines(_ word: String) -> [PositionedEdge] { edges.filter { $0.id.hasPrefix("\n\(word) ") } }

    /// The messages, from the first to the last.
    var messages: [PositionedEdge] { edges.filter { !$0.id.hasPrefix("\n") } }

    /// Where the lifeline of a participant is.
    func lifeline(_ name: String) -> Double { nodes.first { $0.id == name }.map { $0.middle.x } ?? .nan }

    /// What is wrong in the picture: something lies on something else, sticks out, or ends in the wrong place.
    var sequenceProblems: [String] {
        guard let layout else { return [] }
        var found: [String] = []
        let bars = helpers("bar"), frames = helpers("frame")
        let behind = Set((bars + frames).map(\.id))
        for id in behind where style.nodeStyles[id]?.isBehindLines != true { found.append("\(id) hides the lines") }
        for ids in [layout.nodes.map(\.id), edges.map(\.id)] where Set(ids).count < ids.count { found.append("two things have one id") }
        for (id, text) in nodeLabels where text.isEmpty { found.append("\(id) has an empty text") }

        // Texts and boxes in front of the lines
        var front = layout.nodes.filter { !behind.contains($0.id) }.map { (id: $0.id, frame: $0.frame) }
        for edge in edges { if let label = edge.label { front.append(("text of \(edge.id)", label.frame)) } }
        // The margin is as wide as it should be, and not wider.
        let picture = CGRect(x: 0, y: 0, width: layout.size.width, height: layout.size.height)
        let extent = (front + bars.map { ($0.id, $0.frame) } + frames.map { ($0.id, $0.frame) }).map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let ends = messages.flatMap(\.points).map(\.x), left = min(extent.minX, ends.min() ?? .infinity), right = max(extent.maxX, ends.max() ?? 0)
        for (side, margin) in [("left", left), ("right", picture.maxX - right), ("upper", extent.minY), ("lower", picture.maxY - extent.maxY)] where abs(margin - 8) > 0.01 {
            found.append("the \(side) margin is \(margin) points wide")
        }
        for (number, one) in front.enumerated() {
            for other in front[(number + 1)...] where one.frame.insetBy(dx: 0.01, dy: 0.01).intersects(other.frame) {
                found.append("\(one.id) lies on \(other.id)")
            }
        }

        // A note hides nothing of the bars beside it.
        for note in helpers("note") {
            for bar in bars where note.frame.intersects(bar.frame) && !(note.x < bar.x && bar.frame.maxX < note.frame.maxX) {
                found.append("\(note.id) hides a part of \(bar.id)")
            }
        }

        // A bar that begins on another one ends on it too.
        for (number, bar) in bars.enumerated() {
            for other in bars[(number + 1)...] where bar.frame.intersects(other.frame) && other.frame.maxY > bar.frame.maxY + 0.01 {
                found.append("\(other.id) reaches below \(bar.id)")
            }
        }

        // Everything is in a frame or beside it.
        for (number, frame) in frames.enumerated() {
            let inside = frame.frame.insetBy(dx: 0.01, dy: 0.01), around = frame.frame.insetBy(dx: -0.01, dy: -0.01)
            for (id, other) in front + frames[(number + 1)...].map({ ($0.id, $0.frame) }) where inside.intersects(other) && !around.contains(other) {
                found.append("\(id) crosses the border of \(frame.id)")
            }
        }

        var last = 0.0
        for edge in messages {
            // One below the other, and through no text
            if edge.points[0].y <= last { found.append("\(edge.id) is not below the message before it") }
            last = edge.points[0].y
            for (one, other) in zip(edge.points, edge.points.dropFirst()) {
                if one.x != other.x, one.y != other.y { found.append("\(edge.id) is slanted") }
                let line = CGRect(x: min(one.x, other.x), y: min(one.y, other.y), width: abs(one.x - other.x), height: abs(one.y - other.y)).insetBy(dx: 0, dy: -0.01)
                for (id, frame) in front where id != "\nnumber \(edge.id)" && line.intersects(frame.insetBy(dx: 0.01, dy: 0.01)) {
                    found.append("\(edge.id) goes through \(id)")
                }
            }
            // From lifeline to lifeline, or to the outer side of a bar there
            for (name, end, next) in [(edge.source, edge.points[0], edge.points[1]), (edge.target, edge.points.last!, edge.points[edge.points.count - 2])] {
                let place = lifeline(name), isRight = next.x > end.x
                let here = bars.filter { $0.id.hasSuffix(" \(name)") && $0.y - 0.01 <= end.y && end.y <= $0.frame.maxY + 0.01 }
                var side = here.isEmpty ? place : isRight ? here.map(\.frame.maxX).max()! : here.map(\.frame.minX).min()!
                // The head of a line with two of them stands beside the number.
                if end == edge.points[0], style.edgeStyles[edge.id]?.sourceArrowStyle != nil, let number = front.first(where: { $0.id == "\nnumber \(edge.id)" }) {
                    side = isRight ? number.frame.maxX : number.frame.minX
                }
                if abs(side - end.x) > 0.01 { found.append("\(edge.id) ends \(end.x - side) points beside \(name)") }
            }
        }

        // A lifeline goes from the upper box to the lower one, and only bars and notes interrupt it.
        for (name, pieces) in Dictionary(grouping: helperLines("lifeline"), by: \.source) {
            guard let top = layout.nodes.first(where: { $0.id == name }), let end = layout.nodes.first(where: { $0.id == pieces[0].target }) else {
                found.append("no box at \(name)")
                continue
            }
            var y = top.frame.maxY
            let hiding = (bars + helpers("note")).map(\.frame).filter { $0.minX < top.middle.x && top.middle.x < $0.maxX }.sorted { $0.minY < $1.minY }
            for piece in pieces {
                for frame in hiding where frame.minY <= y + 0.01 { y = max(y, frame.maxY) }
                if hiding.contains(where: { piece.points[0].y < $0.maxY - 0.01 && $0.minY < piece.points[1].y - 0.01 }) {
                    found.append("the lifeline of \(name) goes through something")
                }
                if abs(piece.points[0].y - y) > 0.01 { found.append("a gap in the lifeline of \(name)") }
                if piece.points.contains(where: { abs($0.x - top.middle.x) > 0.01 }) { found.append("the lifeline of \(name) is somewhere else") }
                y = piece.points[1].y
            }
            for frame in hiding where frame.minY <= y + 0.01 { y = max(y, frame.maxY) }
            if abs(end.y - y) > 0.01 { found.append("the lifeline of \(name) ends too early") }
        }
        return found
    }
}
