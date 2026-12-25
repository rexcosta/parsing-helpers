import LayoutEngine
import ParserTestUtilities
import SwiftUI
import XCTest
@testable import DiagramRenderer

/// Boxes with a title and rows, as classes and tables of a database have them.
final class NodeTableTests: XCTestCase {

    private typealias Cell = NodeTable.Cell

    /// The box stands 10 points away from the edge of the picture. Its lines are blue, and its texts black.
    private struct Drawn {
        var pixels: Pixels
        var frame: CGRect

        /// The lines of all texts, or of those in a part of the box.
        func rows(from left: Double = 0, to right: Double = .infinity) -> [(top: Double, left: Double, right: Double)] {
            pixels.rows(in: CGRect(x: left, y: 0, width: min(right, 10_000) - left, height: 10_000), color: "black")
        }

        /// Where a line goes from one side of the box to the other.
        var lines: [Double] {
            (0..<pixels.height).filter { y in (Int(frame.minX)..<Int(frame.maxX)).allSatisfy { pixels[$0, y] == "blue" } }.map { Double($0) + 0.5 - frame.minY }
        }
    }

    @MainActor
    private func draw(_ table: NodeTable?, _ size: CGSize? = nil, fontSize: Double = 14, text: String? = nil) throws -> Drawn {
        let own = table?.size(fontSize: fontSize) ?? Size(width: 0, height: 0)
        let frame = CGRect(origin: CGPoint(x: 10, y: 10), size: size ?? CGSize(width: own.width, height: own.height))
        let node = PositionedNode(id: "n", x: 10, y: 10, width: frame.width, height: frame.height, shape: .rectangle, children: [])
        let style = DiagramStyle(nodeStrokeColor: Pixels.blue, nodeStrokeWidth: 2, nodeFontSize: fontSize)
        let result = LayoutResult(nodes: [node], edges: [], size: Size(width: frame.maxX + 10, height: frame.maxY + 10))
        let view = DiagramView(result: result, style: style, nodeLabels: text.map { ["n": $0] } ?? [:], nodeTables: table.map { ["n": $0] } ?? [:])
        return Drawn(pixels: try Pixels(view, width: Int(frame.maxX.rounded(.up)) + 10, height: Int(frame.maxY.rounded(.up)) + 10), frame: frame)
    }

    private func table(_ title: String, _ blocks: [[[String]]] = []) -> NodeTable {
        NodeTable(title: [Cell(title)], blocks: blocks.map { $0.map { $0.map { Cell($0) } } })
    }

    // MARK: - Size

    func test_DR18_sizeGrowsWithTheTexts() {
        func size(_ table: NodeTable) -> Size { table.size(fontSize: 14) }
        func width(_ text: String) -> Double { TextSize.of(text, fontSize: 14).width }
        let line = TextSize.of("H", fontSize: 14).height

        let title = size(table("Customer"))
        XCTAssertGreaterThan(title.width, width("Customer") + 16)
        XCTAssertGreaterThan(title.height, line + 8)
        XCTAssertEqual(size(table("Customers")).width - title.width, width("Customers") - width("Customer"))
        XCTAssertEqual(size(NodeTable(title: [Cell("Customer"), Cell("H")])).height, title.height + line)

        // The widest part counts, and in a column the widest cell.
        let one = size(table("H", [[["one", "two"]]]))
        XCTAssertEqual(size(table("H", [[["longest", "two"]]])).width - one.width, width("longest") - width("one"))
        XCTAssertEqual(size(table("H", [[["one", "longest"]]])).width - one.width, width("longest") - width("two"))
        XCTAssertEqual(size(table("H", [[["one", "two"], ["longest", "2"], ["1", "longer"]]])).width - one.width, width("longest") + width("longer") - width("one") - width("two"))
        XCTAssertEqual(size(table("H", [[["one", "two"]], [["1", "longest"]]])).width - one.width, width("1") + width("longest") - width("one") - width("two"))
        XCTAssertGreaterThan(one.width, width("one") + width("two") + 24)
        XCTAssertEqual(size(table("A very long title for this box", [[["one", "two"]]])).width, size(table("A very long title for this box")).width)

        // Each row adds the same, and each block too.
        let heights = (1...4).map { count in size(table("H", [Array(repeating: ["one"], count: count)])).height }
        XCTAssertGreaterThan(heights[1] - heights[0], line)
        for (first, second) in zip(heights, heights.dropFirst()) { XCTAssertEqual(second - first, heights[1] - heights[0], accuracy: 1e-9) }
        XCTAssertEqual(size(table("H", [[["one"]], [["one"]]])).height - heights[0], heights[0] - size(table("H")).height, accuracy: 1e-9)
        XCTAssertGreaterThan(size(table("H", [[["one\ntwo", "1"]]])).height, heights[0] + line - 1)
    }

    func test_DR18_sizeGrowsWithTheFont() {
        let table = table("Customer", [[["int", "id"], ["string", "name"]], [["one"]]])
        let (small, large) = (table.size(fontSize: 14), table.size(fontSize: 28))
        XCTAssertEqual(large.width / small.width, 2, accuracy: 0.1)
        XCTAssertEqual(large.height / small.height, 2, accuracy: 0.1)
        // Bold and italic texts have a width of their own.
        for cell in [Cell("Customer number", isBold: true), Cell("Customer number", isItalic: true)] {
            let text = TextSize.of(cell.text, fontSize: 14, isBold: cell.isBold, isItalic: cell.isItalic).width
            let plain = NodeTable(title: [Cell("Customer number")]).size(fontSize: 14).width - TextSize.of("Customer number", fontSize: 14).width
            XCTAssertEqual(NodeTable(title: [cell]).size(fontSize: 14).width - text, plain, accuracy: 1e-9)
            XCTAssertEqual(NodeTable(title: [], blocks: [[[cell]]]).size(fontSize: 14).width - text, plain, accuracy: 1e-9)
        }
    }

    // MARK: - Drawing

    /// The title stands in the middle, and the cells of a block in columns.
    @MainActor
    func test_DR18_placesOfTheTexts() throws {
        let drawn = try draw(table("HHHHHH", [[["HH", "HHHHH"], ["HHHHHHHHHHHH", "H"], ["H", "HHH"]], [["HHHHHHHHHHHHHHHHHHHHHHHHHHHHH"], ["HH"]]]))
        let rows = drawn.rows()
        guard rows.count == 6 else { return XCTFail("\(rows)") }
        XCTAssertEqual((rows[0].left + rows[0].right) / 2, drawn.frame.midX, accuracy: 1.1)
        for row in rows[1...] { XCTAssertEqual(row.left, rows[1].left, accuracy: 0.6) }
        // The second column begins behind the widest cell of the first one.
        let end = drawn.rows()[2].left + TextSize.of("HHHHHHHHHHHH", fontSize: 14).width
        let second = drawn.rows(from: end + 3)[1...3]
        XCTAssertEqual(Set(second.map(\.left)).count, 1, "\(second)")
        XCTAssertGreaterThan(second[1].left - end, 8)
        XCTAssertEqual(rows[1...3].map(\.right), second.map(\.right))
    }

    /// A line stands above each block. Each text has room around it.
    @MainActor
    func test_DR18_linesBetweenTheParts() throws {
        for fontSize in [9.0, 14, 30] {
            let drawn = try draw(table("HHHHHH", [[["HH", "HHHHH"], ["HHHH", "H"]], [["HHH"]]]), fontSize: fontSize), rows = drawn.rows()
            guard rows.count == 4 else { return XCTFail("\(rows)") }
            let letterHeight = fontSize * 0.7
            func lineBetween(_ upper: Int, _ lower: Int) -> Double? {
                drawn.lines.map { $0 + 10 }.first { $0 > rows[upper].top + letterHeight && $0 < rows[lower].top }
            }
            XCTAssertNil(lineBetween(1, 2), "\(fontSize)")
            // More than the text itself has above its letters
            for (upper, lower) in [(0, 1), (2, 3)] {
                guard let line = lineBetween(upper, lower) else { return XCTFail("\(fontSize) \(drawn.lines)") }
                XCTAssertGreaterThan(rows[lower].top - line, fontSize * 0.6, "\(fontSize)")
            }
            // The border is there too, and nothing is near it.
            let free = drawn.frame.insetBy(dx: fontSize * 0.6, dy: fontSize * 0.4)
            XCTAssertTrue(rows.allSatisfy { $0.left > free.minX && $0.right < free.maxX && $0.top > free.minY && $0.top + letterHeight < free.maxY }, "\(fontSize) \(rows)")
        }
        XCTAssertEqual(try draw(table("HHHHHH")).lines.filter { (4.0...20).contains($0) }, [], "no blocks, no lines")
    }

    /// The layout can make a box larger, so that its arrows have room. Then the lines still go from side to side.
    @MainActor
    func test_DR18_largerBox() throws {
        let table = table("HHHHHH", [[["HH"], ["HHHH"]], [["HHH"]]]), own = try draw(table), size = table.size(fontSize: 14)
        let wide = try draw(table, CGSize(width: size.width + 80, height: size.height))
        XCTAssertEqual(wide.lines, own.lines)
        XCTAssertEqual((wide.rows()[0].left + wide.rows()[0].right) / 2, wide.frame.midX, accuracy: 1.1)
        XCTAssertEqual(wide.rows()[1...].map(\.left), own.rows()[1...].map(\.left))

        let high = try draw(table, CGSize(width: size.width, height: size.height + 80))
        XCTAssertEqual(high.rows().map(\.top), own.rows().map(\.top))
        XCTAssertEqual(high.lines.filter { $0 < size.height - 2 }, own.lines.filter { $0 < size.height - 2 })

        // A title alone looks like the text of any other box.
        for height in [37.0, 80, 101] {
            let box = CGSize(width: 200, height: height)
            XCTAssertEqual(try draw(self.table("HHH\nH"), box).pixels.drawn(), try draw(nil, box, text: "HHH\nH").pixels.drawn(), "\(height)")
        }
    }

    @MainActor
    func test_DR18_looksOfTheTexts() throws {
        func ink(_ cell: Cell) throws -> [CGPoint] { try draw(NodeTable(title: [], blocks: [[[cell]]]), CGSize(width: 160, height: 40)).pixels.drawn().filter { $0.x > 15 && $0.x < 165 && $0.y > 15 && $0.y < 45 } }
        let plain = try ink(Cell("HHHHHH")), bold = try ink(Cell("HHHHHH", isBold: true)), italic = try ink(Cell("HHHHHH", isItalic: true))
        XCTAssertGreaterThan(Double(bold.count), 1.2 * Double(plain.count))
        // The letters of a plain text have upright bars.
        func columns(_ ink: [CGPoint]) -> Int { Dictionary(grouping: ink, by: \.x).values.filter { $0.count > 8 }.count }
        XCTAssertGreaterThanOrEqual(columns(plain), 12)
        XCTAssertEqual(columns(italic), 0)
        // A line below the text
        let underlined = Set(try ink(Cell("HHHHHH", isUnderlined: true)).map { [$0.x, $0.y] }), extra = underlined.subtracting(plain.map { [$0.x, $0.y] })
        XCTAssertGreaterThan(extra.filter { $0[1] > plain.map(\.y).max()! }.count, Int(TextSize.of("HHHHHH", fontSize: 14).width) - 3)
    }

    /// A cell can have several lines. The others of its row begin at the top.
    @MainActor
    func test_DR18_cellsWithSeveralLines() throws {
        let drawn = try draw(table("H", [[["HH\nHHHH\nH", "HHH"], ["HH", "HH"]]])), rows = drawn.rows()
        guard rows.count == 5 else { return XCTFail("\(rows)") }
        XCTAssertEqual(Set(rows[1...].map(\.left)).count, 1, "\(rows)")
        let second = drawn.rows(from: rows[2].right + 4).filter { $0.top > rows[0].top + 5 }
        XCTAssertEqual(second.map(\.top), [rows[1].top, rows[4].top])
    }

    /// A table counts more than a text.
    @MainActor
    func test_DR18_tableAndText() throws {
        let table = table("HH", [[["HH"]]])
        XCTAssertEqual(try draw(table, text: "HHHHHHHH").pixels.drawn(), try draw(table).pixels.drawn())
    }

    @MainActor
    func test_DR18_emptyParts() throws {
        let nothing = NodeTable(title: [])
        XCTAssertGreaterThan(nothing.size(fontSize: 14).height, 0)
        XCTAssertEqual(try draw(nothing, CGSize(width: 40, height: 40)).rows().count, 0)
        XCTAssertEqual(try draw(table("")).rows().count, 0)
        // Rows without cells, blocks without rows, and rows of different lengths
        let odd = NodeTable(title: [Cell("H")], blocks: [[], [[]], [[Cell("H")], [], [Cell(""), Cell("HH")], [Cell("H"), Cell("H"), Cell("HHH")]]])
        XCTAssertEqual(try draw(odd).rows().count, 4)
        // Without a title the first line lies on the border.
        let rows = try draw(NodeTable(title: [], blocks: [[[Cell("HH")]], [[Cell("HH")]]])), height = rows.frame.height
        XCTAssertEqual(rows.rows().count, 2)
        XCTAssertEqual(Set(rows.lines.map { $0 < 4 ? "top" : $0 > height - 4 ? "bottom" : abs($0 - height / 2) < 2 ? "middle" : "\($0)" }), ["top", "middle", "bottom"])
    }

    func test_DR18_codable() throws {
        let table = NodeTable(title: [Cell("a", isBold: true), Cell("b", isItalic: true)], blocks: [[[Cell("c", isUnderlined: true), Cell("d")]], []])
        XCTAssertEqual(try JSONDecoder().decode(NodeTable.self, from: JSONEncoder().encode(table)), table)
    }
}
