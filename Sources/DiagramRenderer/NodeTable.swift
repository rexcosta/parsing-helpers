import LayoutEngine

/// What stands in a box with rows, such as a class with its members or a table of a database with its columns.
///
/// ```swift
/// let table = NodeTable(title: [.init("Customer", isBold: true)], blocks: [[[.init("int"), .init("id")], [.init("string"), .init("name")]]])
/// ```
public struct NodeTable: Sendable, Equatable, Codable {
  /// A text, of one line or several.
  public struct Cell: Sendable, Equatable, Codable {
    public var text: String
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderlined: Bool

    public init(_ text: String, isBold: Bool = false, isItalic: Bool = false, isUnderlined: Bool = false) {
      self.text = text
      self.isBold = isBold
      self.isItalic = isItalic
      self.isUnderlined = isUnderlined
    }
  }

  public typealias Row = [Cell]

  /// The texts at the top, one below the other, each in the middle.
  public var title: [Cell]
  /// Rows in blocks. A line is between each block and what is above it. The cells of a block stand in columns.
  public var blocks: [[Row]]

  public init(title: [Cell], blocks: [[Row]] = []) {
    self.title = title
    self.blocks = blocks
  }

  /// A box with one block of rows. Columns without any text are left out.
  package init(title: [Cell], rows: [[String]]) {
    let columns = (rows.first ?? []).indices.filter { column in rows.contains { !$0[column].isEmpty } }
    self.init(title: title, blocks: rows.isEmpty ? [] : [rows.map { row in columns.map { Cell(row[$0]) } }])
  }

  /// The size of a box with room for everything. In a larger one, the rows stay on the left and at the top.
  public func size(fontSize: Double) -> Size { contents(fontSize: fontSize).size }

  /// The texts and lines in a box of this size, from its upper left corner.
  struct Contents {
    /// The texts in the middle, with their upper ends.
    var title: [(cell: Cell, top: Double)] = []
    /// The other texts, with their upper left corners.
    var cells: [(cell: Cell, left: Double, top: Double)] = []
    /// Where the blocks begin. Without a title, the first of these lines lies on the border.
    var lines: [Double] = []
    var size = Size(width: 0, height: 0)
  }

  func contents(fontSize: Double) -> Contents {
    let side = 0.8 * fontSize, columnGap = fontSize, rowGap = 0.2 * fontSize
    let lineHeight = TextSize.of(" ", fontSize: fontSize).height
    var contents = Contents(), width = 0.0, height = 0.0

    if !title.isEmpty || blocks.isEmpty {
      height += fontSize * 5 / 7
      for cell in title {
        let size = cell.size(fontSize: fontSize)
        contents.title.append((cell, height))
        width = max(width, size.width)
        height += size.height
      }
      height += fontSize * 5 / 7
    }
    for block in blocks {
      contents.lines.append(height)
      height += 2 * rowGap
      let sizes = block.map { row in row.map { $0.size(fontSize: fontSize) } }
      let columns = (0..<(block.map(\.count).max() ?? 0)).map { column in
        sizes.reduce(0) { max($0, column < $1.count ? $1[column].width : 0) }
      }
      for (row, sizes) in zip(block, sizes) {
        var left = side
        for (cell, column) in zip(row, columns) {
          contents.cells.append((cell, left, height))
          left += column + columnGap
        }
        height += sizes.reduce(lineHeight) { max($0, $1.height) } + rowGap
      }
      width = max(width, columns.reduce(0, +) + Double(columns.count - 1) * columnGap)
      height += rowGap
    }
    contents.size = Size(width: width + 2 * side, height: height)
    return contents
  }
}

private extension NodeTable.Cell {
  func size(fontSize: Double) -> Size { TextSize.of(text, fontSize: fontSize, isBold: isBold, isItalic: isItalic) }
}
