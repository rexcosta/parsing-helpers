import ParserTestUtilities
import SwiftUI

extension Pixels {
    /// The lines of a text from the top, each with its left and right end. With a colour, only what has this colour counts.
    func rows(in part: CGRect? = nil, color: String? = nil) -> [(top: Double, left: Double, right: Double)] {
        var rows: [(top: Double, left: Double, right: Double)] = []
        var last = -Double.infinity
        let drawn = drawn(in: part).filter { color == nil || self[Int($0.x), Int($0.y)] == color }
        for (y, spots) in Dictionary(grouping: drawn, by: \.y).sorted(by: { $0.key < $1.key }) {
            let ends = (spots.map(\.x).min()!, spots.map(\.x).max()!)
            if y - last > 1.5 { rows.append((y, ends.0, ends.1)) }
            rows[rows.count - 1].left = min(rows[rows.count - 1].left, ends.0)
            rows[rows.count - 1].right = max(rows[rows.count - 1].right, ends.1)
            last = y
        }
        return rows
    }
}
