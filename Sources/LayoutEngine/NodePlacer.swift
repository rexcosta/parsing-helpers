/// Places the vertices of a level across the flow.
enum NodePlacer {

  /// The middle of each vertex. In every row the order and the distances are kept.
  static func place(
    _ level: LayeredLevel, spacing: SpacingOptions, strategy: LayeredOptions.NodePlacementStrategy
  ) -> [Double] {
    switch strategy {
    case .brandesKoepf: return BrandesKoepf(level, spacing: spacing).places()
    case .simple, .linearSegments, .networkSimplex: return centred(level, spacing: spacing)
    }
  }

  /// The smallest distance between the middles of two neighbours.
  static func distance(from left: LayeredLevel.Vertex, to right: LayeredLevel.Vertex, spacing: SpacingOptions) -> Double {
    let margins = [left, right].map { $0.isLane ? spacing.edgeSpacing : spacing.nodeSpacing }
    return left.after + (margins[0] + margins[1]) / 2 + right.before
  }

  /// Packs each row and centres it.
  private static func centred(_ level: LayeredLevel, spacing: SpacingOptions) -> [Double] {
    var places = [Double](repeating: 0, count: level.vertices.count)
    for row in level.rows {
      guard let first = row.first, let last = row.last else { continue }
      for (left, right) in zip(row, row.dropFirst()) {
        places[right] = places[left] + distance(from: level.vertices[left], to: level.vertices[right], spacing: spacing)
      }
      let middle = (places[first] - level.vertices[first].before + places[last] + level.vertices[last].after) / 2
      for vertex in row { places[vertex] -= middle }
    }
    return places
  }
}

/// Brandes and Köpf, "Fast and Simple Horizontal Coordinate Assignment" (2001).
///
/// Lines each vertex up with the middle one of its neighbours, in four ways: from above and from below, from the left and
/// from the right. The result is the mean of the two middle ones of these four. Long arrows stay straight.
private struct BrandesKoepf {
  private let level: LayeredLevel
  private let spacing: SpacingOptions
  private var position: [Int]
  /// The segments above and below each vertex, from left to right.
  private var above: [[Int]]
  private var below: [[Int]]
  /// Segments that cross a long arrow. Nothing is lined up along them.
  private var isBlocked: [Bool]

  init(_ level: LayeredLevel, spacing: SpacingOptions) {
    self.level = level
    self.spacing = spacing
    let count = level.vertices.count
    var position = [Int](repeating: 0, count: count)
    for row in level.rows { for (place, vertex) in row.enumerated() { position[vertex] = place } }
    above = Array(repeating: [], count: count)
    below = Array(repeating: [], count: count)
    for (number, segment) in level.segments.enumerated() {
      above[segment.lower].append(number)
      below[segment.upper].append(number)
    }
    for vertex in 0..<count {
      above[vertex].sort { position[level.segments[$0].upper] < position[level.segments[$1].upper] }
      below[vertex].sort { position[level.segments[$0].lower] < position[level.segments[$1].lower] }
    }
    self.position = position
    isBlocked = Array(repeating: false, count: level.segments.count)
    markBlocked()
  }

  private func isInner(_ segment: Int) -> Bool {
    level.vertices[level.segments[segment].upper].isLane && level.vertices[level.segments[segment].lower].isLane
  }

  private mutating func markBlocked() {
    for (upperRow, row) in zip(level.rows, level.rows.dropFirst()) {
      var left = 0, scanned = 0
      for (place, vertex) in row.enumerated() {
        let inner = above[vertex].first(where: isInner)
        guard inner != nil || place == row.count - 1 else { continue }
        let right = inner.map { position[level.segments[$0].upper] } ?? upperRow.count
        for other in row[scanned...place] {
          for segment in above[other] where !isInner(segment) {
            let end = position[level.segments[segment].upper]
            if end < left || end > right { isBlocked[segment] = true }
          }
        }
        scanned = place + 1
        left = right
      }
    }
  }

  func places() -> [Double] {
    let candidates = [(true, true), (true, false), (false, true), (false, false)].map { downwards, fromLeft in
      let blocks = blocks(downwards: downwards, fromLeft: fromLeft)
      return (fromLeft: fromLeft, places: compact(blocks, fromLeft: fromLeft))
    }
    let ends = candidates.map { ends(of: $0.places) }
    let narrowest = ends.indices.min { ends[$0].right - ends[$0].left < ends[$1].right - ends[$1].left }!
    let shifts = candidates.indices.map {
      candidates[$0].fromLeft ? ends[narrowest].left - ends[$0].left : ends[narrowest].right - ends[$0].right
    }
    return level.vertices.indices.map { vertex in
      let four = candidates.indices.map { candidates[$0].places[vertex] + shifts[$0] }.sorted()
      return (four[1] + four[2]) / 2
    }
  }

  private func ends(of places: [Double]) -> (left: Double, right: Double) {
    var ends = (left: Double.infinity, right: -Double.infinity)
    for (vertex, place) in zip(level.vertices, places) {
      ends.left = min(ends.left, place - vertex.before)
      ends.right = max(ends.right, place + vertex.after)
    }
    return ends
  }

  /// Vertices that shall stand on one line.
  private struct Blocks {
    /// The first vertex of the block of each vertex.
    var root: [Int]
    /// The place of each vertex from that of its root. Not zero if the line does not meet the middle of a box.
    var shift: [Double]
  }

  private func blocks(downwards: Bool, fromLeft: Bool) -> Blocks {
    var root = Array(level.vertices.indices)
    var shift = [Double](repeating: 0, count: root.count)
    var isJoined = [Bool](repeating: false, count: root.count)
    let rows = downwards ? level.rows : level.rows.reversed()
    for (previousRow, row) in zip(rows, rows.dropFirst()) {
      var last = -1
      for vertex in fromLeft ? row : row.reversed() {
        var neighbours = downwards ? above[vertex] : below[vertex]
        guard !neighbours.isEmpty else { continue }
        if !fromLeft { neighbours.reverse() }
        let middles = (neighbours.count - 1) / 2...neighbours.count / 2
        for number in neighbours[middles] where !isJoined[vertex] && !isBlocked[number] {
          let segment = level.segments[number]
          let neighbour = downwards ? segment.upper : segment.lower
          let place = fromLeft ? position[neighbour] : previousRow.count - 1 - position[neighbour]
          guard place > last else { continue }
          let offset = (segment.upperPort ?? 0) - (segment.lowerPort ?? 0)
          root[vertex] = root[neighbour]
          shift[vertex] = shift[neighbour] + (downwards ? offset : -offset)
          isJoined[vertex] = true
          last = place
        }
      }
    }
    return Blocks(root: root, shift: shift)
  }

  /// Puts the blocks as close together as the distances allow.
  private func compact(_ blocks: Blocks, fromLeft: Bool) -> [Double] {
    let root = blocks.root
    var next = [[(block: Int, distance: Double)]](repeating: [], count: root.count)
    var previous = next
    var open = [Int](repeating: 0, count: root.count)
    for row in level.rows {
      let ordered = fromLeft ? row : row.reversed()
      for (a, b) in zip(ordered, ordered.dropFirst()) {
        let (left, right) = fromLeft ? (a, b) : (b, a)
        let distance = NodePlacer.distance(from: level.vertices[left], to: level.vertices[right], spacing: spacing)
          + blocks.shift[left] - blocks.shift[right]
        next[root[a]].append((root[b], distance))
        previous[root[b]].append((root[a], distance))
        open[root[b]] += 1
      }
    }
    // From one side to the other, so that every block comes after those before it.
    var order = root.indices.filter { root[$0] == $0 && open[$0] == 0 }
    var done = 0
    while done < order.count {
      for (block, _) in next[order[done]] {
        open[block] -= 1
        if open[block] == 0 { order.append(block) }
      }
      done += 1
    }
    var place = [Double](repeating: 0, count: root.count)
    for block in order { place[block] = previous[block].reduce(0) { max($0, place[$1.block] + $1.distance) } }
    // Close the gaps that are left on the other side.
    for block in order.reversed() {
      if let limit = next[block].map({ place[$0.block] - $0.distance }).min() { place[block] = max(place[block], limit) }
    }
    return root.indices.map { (fromLeft ? place[root[$0]] : -place[root[$0]]) + blocks.shift[$0] }
  }
}
