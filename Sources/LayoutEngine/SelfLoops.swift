/// The arrows from a box to itself. They stand beside the box, one around the other, with their texts outside of them.
struct SelfLoops {

  struct Line {
    var edge: Int
    /// The line leaves and enters the side of the box at this distance from the middle.
    var halfSpan: Double
    /// How far it goes away from the box.
    var reach: Double
  }

  struct Text {
    var edge: Int
    /// The middle of the text, from the middle of the side of the box.
    var place: LayeredLevel.Spot
  }

  private(set) var lines: [Line] = []
  private(set) var texts: [Text] = []
  /// The room that all of it needs: beside the box, and along the flow.
  private(set) var breadth = 0.0
  private(set) var depth = 0.0

  /// - Parameter stacksAlong: whether the texts follow each other along the flow. They always stand one above the other.
  init(of box: LayeredLevel.Box, spacing: SpacingOptions, stacksAlong: Bool) {
    for (number, loop) in box.loops.enumerated() {
      let share = Double(number + 1) / Double(box.loops.count + 1)
      breadth = Double(number + 2) * spacing.edgeSpacing
      lines.append(Line(edge: loop.edge, halfSpan: box.extent.depth / 2 * share, reach: breadth))
    }
    let labels = box.loops.compactMap { loop in loop.text.map { (edge: loop.edge, extent: $0) } }
    guard !labels.isEmpty else { return }

    breadth += spacing.edgeSpacing / 2
    if stacksAlong {
      depth = labels.reduce(0) { $0 + $1.extent.depth }
      var along = -depth / 2
      for (edge, extent) in labels {
        texts.append(Text(edge: edge, place: .init(across: breadth + extent.breadth / 2, along: along + extent.depth / 2)))
        along += extent.depth
      }
      breadth += labels.map(\.extent.breadth).max() ?? 0
    } else {
      depth = labels.map(\.extent.depth).max() ?? 0
      for (edge, extent) in labels {
        texts.append(Text(edge: edge, place: .init(across: breadth + extent.breadth / 2, along: 0)))
        breadth += extent.breadth
      }
    }
  }
}
