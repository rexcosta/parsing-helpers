/// The arrows from a box to itself. They stand beside the box, one around the other, with their texts outside of them.
struct SelfLoops {

  struct Line {
    var edge: Int
    /// The line leaves and enters the side of the box at this distance from the middle.
    var halfSpan: Double
    /// How far it goes away from the box.
    var reach: Double
  }

  private(set) var lines: [Line] = []
  /// The middle of each text, from the middle of the side of the box, by edge.
  private(set) var texts: [Int: LayeredLevel.Texts<LayeredLevel.Spot>] = [:]
  /// The room that all of it needs: beside the box, and along the flow.
  private(set) var breadth = 0.0
  private(set) var depth = 0.0

  /// The texts at the ends of a loop follow each other along the flow, as these ends do. So it is clear where they belong.
  init(of box: LayeredLevel.Box, spacing: SpacingOptions, isVertical: Bool) {
    for (number, loop) in box.loops.enumerated() {
      let share = Double(number + 1) / Double(box.loops.count + 1)
      breadth = Double(number + 2) * spacing.edgeSpacing
      lines.append(Line(edge: loop.edge, halfSpan: box.loopReach * share, reach: breadth))
    }
    let loops = zip(box.loops, lines).filter { !$0.0.texts.all.isEmpty }
    guard !loops.isEmpty else { return }

    breadth += spacing.edgeSpacing / 2
    if isVertical {
      addColumn(of: loops.map(\.0), space: spacing.edgeSpacing)
    } else {
      for (loop, line) in loops {
        if !texts.isEmpty { breadth += spacing.edgeSpacing }
        addRows(of: loop, halfSpan: line.halfSpan, space: spacing.edgeSpacing)
      }
    }
  }

  /// All texts one below the other, beside the loops.
  /// - Parameter space: between the texts of two loops
  private mutating func addColumn(of loops: [LayeredLevel.Loop], space: Double) {
    let all = loops.flatMap(\.texts.all)
    depth = all.reduce(Double(loops.count - 1) * space) { $0 + $1.depth }
    var along = -depth / 2
    for loop in loops {
      texts[loop.edge] = loop.texts.map { text in
        along += text.depth
        return .init(across: breadth + text.breadth / 2, along: along - text.depth / 2)
      }
      along += space
    }
    breadth += all.map(\.breadth).max() ?? 0
  }

  /// Below the loops, the texts at the ends of one below its ends, and the one in the middle below them.
  /// - Parameter space: the least one between the two texts at the ends
  private mutating func addRows(of loop: LayeredLevel.Loop, halfSpan: Double, space: Double) {
    let ends = [loop.texts.start, loop.texts.end].compactMap { $0 }, height = ends.map(\.breadth).max() ?? 0
    let half = max(halfSpan, ends.reduce(space) { $0 + $1.depth / 2 } / 2)
    texts[loop.edge] = LayeredLevel.Texts(
      start: loop.texts.start.map { .init(across: breadth + $0.breadth / 2, along: -half) },
      middle: loop.texts.middle.map { .init(across: breadth + height + $0.breadth / 2, along: 0) },
      end: loop.texts.end.map { .init(across: breadth + $0.breadth / 2, along: half) }
    )
    depth = ends.reduce(max(depth, loop.texts.middle?.depth ?? 0)) { max($0, 2 * half + $1.depth) }
    breadth += height + (loop.texts.middle?.breadth ?? 0)
  }
}
