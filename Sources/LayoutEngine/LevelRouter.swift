/// Places the rows of a level along the flow, and draws its lines.
///
/// A line runs straight through every row, in the place of its box or lane, and bends only between the rows. So it cannot
/// meet a box that it does not belong to.
struct LevelRouter {
  typealias Spot = LayeredLevel.Spot

  private enum Side {
    case upper, lower
  }

  /// How close lines may come to each other if one of them gets the place that it needs: the share of the usual distance.
  private static let closeness = 0.7

  private let level: LayeredLevel
  private let spacing: SpacingOptions
  private let routing: EdgeRouting
  /// The middle of each vertex, across the flow.
  private var places: [Double]
  /// The number of each vertex in its row.
  private var position: [Int]
  /// The middle of the title, if there is one.
  private var titlePlace: Double?
  private var rowOfVertex: [Int]
  private var rowStarts: [Double] = []
  /// Where each segment leaves the upper row, and where it enters the lower one.
  private var upperEnds: [Double]
  private var lowerEnds: [Double]
  /// Where these ends could be for a straight line. An end at a lane or at a border, or one that several lines share, has
  /// only one place.
  private var upperRanges: [ClosedRange<Double>]
  private var lowerRanges: [ClosedRange<Double>]
  /// The bends of each segment.
  private var bends: [[Spot]]

  init(_ level: LayeredLevel, places: [Double], spacing: SpacingOptions, routing: EdgeRouting) {
    self.level = level
    self.places = places
    self.spacing = spacing
    self.routing = routing
    rowOfVertex = Array(repeating: 0, count: level.vertices.count)
    position = rowOfVertex
    for (row, vertices) in level.rows.enumerated() {
      for (place, vertex) in vertices.enumerated() {
        rowOfVertex[vertex] = row
        position[vertex] = place
      }
    }
    upperEnds = Array(repeating: 0, count: level.segments.count)
    lowerEnds = upperEnds
    upperRanges = Array(repeating: 0...0, count: level.segments.count)
    lowerRanges = upperRanges
    bends = Array(repeating: [], count: level.segments.count)
  }

  mutating func route() -> LayeredLevel.Result {
    placeEnds()
    straightenLanes()
    if let title = level.title { keepClear(of: title) }
    placeEnds()
    var along = 0.0
    for (row, vertices) in level.rows.enumerated() {
      rowStarts.append(along)
      along += vertices.map { level.vertices[$0].depth }.max() ?? 0
      if row < level.rows.count - 1 { along += drawGap(below: row, from: along) }
    }
    return result(depth: along)
  }

  // MARK: - Title

  /// The room across the flow that all vertices need. With a title, its middle is also the middle of the title.
  private func bounds() -> (left: Double, right: Double) {
    var left = Double.infinity, right = -Double.infinity
    for (vertex, place) in zip(level.vertices, places) {
      left = min(left, place - vertex.before)
      right = max(right, place + vertex.after)
    }
    guard let middle = titlePlace else { return (left, right) }
    let half = max(middle - left, right - middle)
    return (middle - half, middle + half)
  }

  /// Moves arrows that go through the border to the sides of the title.
  private mutating func keepClear(of title: LayeredLevel.Title) {
    let row = title.isAtStart ? 0 : level.rows.count - 1
    guard level.kinds[row] == .border else { return }
    let bounds = bounds(), middle = (bounds.left + bounds.right) / 2
    var limit = middle - title.breadth / 2
    for lane in level.rows[row].reversed() where places[lane] < middle {
      places[lane] = min(places[lane], limit - spacing.edgeSpacing - level.vertices[lane].after)
      limit = places[lane] - level.vertices[lane].before
    }
    limit = middle + title.breadth / 2
    for lane in level.rows[row] where places[lane] >= middle {
      places[lane] = max(places[lane], limit + spacing.edgeSpacing + level.vertices[lane].before)
      limit = places[lane] + level.vertices[lane].after
    }
    titlePlace = middle
  }

  // MARK: - Lanes

  /// Moves lanes in line with the ends above and below them, or with one of them, if their neighbours leave room for it.
  private mutating func straightenLanes() {
    for cable in level.cables {
      let path = level.paths[cable[0]]
      var first = 0
      while first < path.count {
        guard level.vertices[path[first]].isLane else {
          first += 1
          continue
        }
        let own = places[path[first]]
        var last = first
        while last + 1 < path.count, level.vertices[path[last + 1]].isLane, abs(places[path[last + 1]] - own) < 1e-6 { last += 1 }

        func nearest(in range: ClosedRange<Double>, margin: Double = 0) -> Double {
          let margin = min(margin, (range.upperBound - range.lowerBound) / 2)
          return max(range.lowerBound + margin, min(range.upperBound - margin, own))
        }
        func isNearer(_ a: Double, _ b: Double) -> Bool { abs(a - own) < abs(b - own) }
        let ends = [first > 0 ? target(of: cable, first - 1, .upper) : nil, last < path.count - 1 ? target(of: cable, last, .lower) : nil]
          .compactMap { $0 }
        var wishes: [Double] = []
        if ends.count == 2, ends[0].range.overlaps(ends[1].range) {
          // Near the corner of a box only if there is no other place for a straight line.
          let common = ends[0].range.clamped(to: ends[1].range)
          wishes = [nearest(in: common, margin: 4), nearest(in: common)]
        }
        wishes += ends.map(\.place).sorted(by: isNearer) + ends.map { nearest(in: $0.range) }.sorted(by: isNearer)
        let place = wishes.first { wish in abs(wish - own) < 1e-6 || path[first...last].allSatisfy { hasRoom($0, at: wish) } }
        if let place { for step in first...last { move(cable, step, to: place) } }
        first = last + 1
      }
    }
  }

  /// Where the lanes of a cable have to be for a straight line to its next vertex: its place, and the places that would do.
  private func target(of cable: [Int], _ step: Int, _ side: Side) -> (place: Double, range: ClosedRange<Double>) {
    var place = 0.0, range = -Double.infinity...Double.infinity
    for link in cable {
      let part = level.segmentsOfLink[link][step], segment = level.segments[part]
      let offset = (side == .upper ? segment.lowerPort : segment.upperPort) ?? 0
      let own = side == .upper ? upperRanges[part] : lowerRanges[part]
      place += (end(of: part, side) - offset) / Double(cable.count)
      let shifted = (own.lowerBound - offset)...(own.upperBound - offset)
      range = range.overlaps(shifted) ? range.clamped(to: shifted) : shifted
    }
    return (place, range)
  }

  private mutating func move(_ cable: [Int], _ step: Int, to place: Double) {
    places[level.paths[cable[0]][step]] = place
    for link in cable {
      let parts = level.segmentsOfLink[link]
      if step > 0 {
        let end = place + level.segments[parts[step - 1]].lowerPort!
        (lowerEnds[parts[step - 1]], lowerRanges[parts[step - 1]]) = (end, end...end)
      }
      if step < parts.count {
        let end = place + level.segments[parts[step]].upperPort!
        (upperEnds[parts[step]], upperRanges[parts[step]]) = (end, end...end)
      }
    }
  }

  /// Whether a lane can move there. A straight line may pass boxes and other lines more closely than others do.
  private func hasRoom(_ vertex: Int, at place: Double) -> Bool {
    let row = level.rows[rowOfVertex[vertex]], number = position[vertex]
    func distance(_ left: Int, _ right: Int) -> Double {
      let (left, right) = (level.vertices[left], level.vertices[right])
      let close = left.after + (left.isLane && right.isLane ? Self.closeness : 1.5) * spacing.edgeSpacing + right.before
      return min(NodePlacer.distance(from: left, to: right, spacing: spacing), close) - 1e-6
    }
    if number > 0, place - places[row[number - 1]] < distance(row[number - 1], vertex) { return false }
    if number < row.count - 1, places[row[number + 1]] - place < distance(vertex, row[number + 1]) { return false }
    return true
  }

  // MARK: - Ends

  private func end(of part: Int, _ side: Side) -> Double {
    side == .upper ? upperEnds[part] : lowerEnds[part]
  }

  private mutating func setEnd(of part: Int, _ side: Side, to place: Double, range: ClosedRange<Double>) {
    if side == .upper { (upperEnds[part], upperRanges[part]) = (place, range) } else { (lowerEnds[part], lowerRanges[part]) = (place, range) }
  }

  /// Decides where the lines meet the boxes.
  private mutating func placeEnds() {
    var above = [[Int]](repeating: [], count: level.boxes.count), below = above
    for (part, segment) in level.segments.enumerated() {
      let upper = places[segment.upper] + (segment.upperPort ?? 0), lower = places[segment.lower] + (segment.lowerPort ?? 0)
      setEnd(of: part, .upper, to: upper, range: upper...upper)
      setEnd(of: part, .lower, to: lower, range: lower...lower)
      if segment.upper < level.boxes.count { below[segment.upper].append(part) }
      if segment.lower < level.boxes.count { above[segment.lower].append(part) }
    }
    for box in level.boxes.indices {
      placeEnds(of: above[box], .lower, at: box)
      placeEnds(of: below[box], .upper, at: box)
    }
  }

  /// Lines that meet one side of a box at the same place.
  private struct Bundle {
    var parts: [Int]
    /// Where the lines come from. The places on the side follow this order, so that no lines cross there.
    var origin: Double
    var wanted: Double
    /// How far from the middle of the side it can be for a straight line.
    var tolerance: Double
    /// Bundles with a low rank are placed first.
    var rank: Int
  }

  /// Lines with the flow meet the middle of the side together, except if another line comes in between them, or if they look
  /// different there. Lines against the flow meet it beside them, and lines between the same two boxes side by side. A
  /// single line that can be straight, or almost is, gets the place for it.
  private mutating func placeEnds(of parts: [Int], _ side: Side, at box: Int) {
    guard !parts.isEmpty else { return }
    let middle = places[box], otherSide = side == .upper ? Side.lower : .upper
    let reach = level.boxes[box].reach, nearCorner = reach - min(reach / 8, 1), almost = min(nearCorner, 1.5 * spacing.edgeSpacing)
    var fixed: [(origin: Double, place: Double)] = []
    var forward: [Int] = [], backward: [Int] = [], bundles: [Bundle] = []

    func add(_ parts: [Int], straightWithin tolerance: Double, wanted: Double, rank: Int) {
      let origin = parts.reduce(0) { $0 + end(of: $1, otherSide) } / Double(parts.count)
      let isStraight = parts.count == 1 && abs(origin - middle) <= tolerance
      let inner = limits(of: box)
      let wanted = isStraight ? origin : max(inner.lowerBound, min(inner.upperBound, wanted))
      bundles.append(Bundle(parts: parts, origin: origin, wanted: wanted, tolerance: tolerance, rank: isStraight ? 0 : rank))
    }

    for part in parts {
      let segment = level.segments[part]
      if (side == .upper ? segment.upperPort : segment.lowerPort) != nil {
        fixed.append((end(of: part, otherSide), end(of: part, side)))
      } else if level.isTwin[segment.link] {
        add([part], straightWithin: nearCorner, wanted: end(of: part, otherSide), rank: 2)
      } else if level.links[segment.link].isReversed {
        backward.append(part)
      } else {
        forward.append(part)
      }
    }
    let isAlone = fixed.isEmpty && bundles.isEmpty && forward.isEmpty
    for group in groups(of: backward, side) {
      if isAlone {
        add(group, straightWithin: almost, wanted: middle, rank: 1)
      } else {
        let isLeft = group.reduce(0) { $0 + end(of: $1, otherSide) - middle } < 0
        add(group, straightWithin: nearCorner, wanted: middle + (isLeft ? -1 : 1) * min(reach / 2, 2 * spacing.edgeSpacing), rank: 2)
      }
    }
    for group in groups(of: forward, side, cutAt: bundles.map(\.origin)) { add(group, straightWithin: almost, wanted: middle, rank: 1) }
    for (bundle, place) in arrange(bundles, around: fixed, in: (middle - nearCorner)...(middle + nearCorner)) {
      let range = bundle.parts.count == 1 ? (middle - bundle.tolerance)...(middle + bundle.tolerance) : place...place
      for part in bundle.parts { setEnd(of: part, side, to: place, range: range) }
    }
  }

  /// The lines that can meet a side of a box together: they look the same there, and no other line comes in between them.
  private func groups(of parts: [Int], _ side: Side, cutAt origins: [Double] = []) -> [[Int]] {
    func origin(_ part: Int) -> Double { end(of: part, side == .upper ? .lower : .upper) }
    var groups: [[Int]] = []
    var last: (cuts: Int, kind: String?)?
    for part in parts.sorted(by: { (origin($0), $0) < (origin($1), $1) }) {
      let link = level.links[level.segments[part].link]
      let next = (cuts: origins.count { $0 < origin(part) }, kind: (side == .upper) == link.isReversed ? link.targetKind : link.sourceKind)
      if let last, last == next { groups[groups.count - 1].append(part) } else { groups.append([part]) }
      last = next
    }
    return groups
  }

  /// The room on a side of a box between two fixed places, or between a fixed place and the corner.
  private struct Room {
    var low: Double
    var high: Double
    var hasLeftNeighbour: Bool
    var hasRightNeighbour: Bool
    var bundles: [Bundle] = []

    /// The distance between lines if this many bundles stand here.
    func step(for count: Int, spacing: Double) -> Double {
      let steps = count - 1 + (hasLeftNeighbour ? 1 : 0) + (hasRightNeighbour ? 1 : 0)
      return steps > 0 ? min(spacing, max(high - low, 0) / Double(steps)) : spacing
    }
  }

  /// Gives each bundle a place between the fixed ones.
  private func arrange(
    _ bundles: [Bundle], around fixed: [(origin: Double, place: Double)], in limits: ClosedRange<Double>
  ) -> [(Bundle, Double)] {
    let fixed = fixed.sorted { $0.place < $1.place }
    var rooms = (0...fixed.count).map { number in
      Room(
        low: number == 0 ? limits.lowerBound : fixed[number - 1].place,
        high: number == fixed.count ? limits.upperBound : fixed[number].place,
        hasLeftNeighbour: number > 0, hasRightNeighbour: number < fixed.count
      )
    }
    for bundle in bundles.sorted(by: { $0.rank < $1.rank }) {
      func cost(_ number: Int) -> (crossings: Int, distance: Double) {
        let crossings = fixed[..<number].count { $0.origin > bundle.origin } + fixed[number...].count { $0.origin < bundle.origin }
        return (crossings, max(rooms[number].low - bundle.wanted, bundle.wanted - rooms[number].high, 0))
      }
      rooms[rooms.indices.min { cost($0) < cost($1) }!].bundles.append(bundle)
    }
    return rooms.flatMap(arrange)
  }

  /// Places the bundles of a room side by side in the order of their origins. The ones with the lowest rank get nearest to
  /// their wish, the others keep room beside them.
  private func arrange(_ room: Room) -> [(Bundle, Double)] {
    let bundles = room.bundles.sorted { ($0.origin, $0.parts[0]) < ($1.origin, $1.parts[0]) }
    let step = room.step(for: bundles.count, spacing: spacing.edgeSpacing)
    var places = [Double?](repeating: nil, count: bundles.count)
    for number in bundles.indices.sorted(by: { (bundles[$0].rank, $0) < (bundles[$1].rank, $1) }) {
      let before = places[..<number].lastIndex { $0 != nil }, after = places[number...].firstIndex { $0 != nil }
      func limits(_ step: Double) -> (least: Double, most: Double) {
        let left = number + (room.hasLeftNeighbour ? 1 : 0), right = bundles.count - 1 - number + (room.hasRightNeighbour ? 1 : 0)
        return (
          before.map { places[$0]! + Double(number - $0) * step } ?? room.low + Double(left) * step,
          after.map { places[$0]! - Double($0 - number) * step } ?? room.high - Double(right) * step
        )
      }
      let wanted = bundles[number].wanted, close = limits(Self.closeness * step)
      var (least, most) = limits(step)
      if least > most || (close.least <= wanted && wanted <= close.most) { (least, most) = close }
      places[number] = max(least, min(most, wanted))
    }
    return zip(bundles, places).map { ($0, $1!) }
  }

  /// Where lines can meet a side of a box and still are clear of the corners.
  private func limits(of box: Int) -> ClosedRange<Double> {
    let reach = level.boxes[box].reach
    let inner = reach - min(reach / 4, 5)
    return (places[box] - inner)...(places[box] + inner)
  }

  /// The place that is nearest to the wanted one and keeps its distance to the others.
  private func freePlace(near wanted: Double, in limits: ClosedRange<Double>, taken: [Double]) -> Double? {
    let sorted = taken.sorted() + [.infinity]
    var distance = max(spacing.edgeSpacing, 2 * TrackAssigner.nearness)
    while distance > TrackAssigner.nearness {
      var best: Double?
      var from = limits.lowerBound
      for next in sorted {
        let to = min(next - distance, limits.upperBound)
        if from <= to {
          let candidate = min(max(wanted, from), to)
          if best == nil || abs(candidate - wanted) < abs(best! - wanted) { best = candidate }
        }
        from = max(from, next + distance)
      }
      if let best { return best }
      distance *= 0.7
    }
    return nil
  }

  // MARK: - Gaps

  /// Draws the lines between two rows. Returns the height that they need.
  private mutating func drawGap(below row: Int, from top: Double) -> Double {
    let kinds = (level.kinds[row], level.kinds[row + 1])
    let height = switch kinds {
    case (.border, _), (_, .border): 0.0
    case (.boxes, .boxes): spacing.rankSpacing
    default: spacing.rankSpacing / 2
    }
    let parts = level.gaps[row]
    guard parts.contains(where: needsBend) else { return height }
    switch routing {
    case .orthogonal:
      return drawTracks(parts, from: top, height: height)
    case .polyline:
      // Long lines need height too. Lines that are almost flat lie on each other, although their ends are apart.
      let longest = parts.reduce(0) { max($0, abs(upperEnds[$1] - lowerEnds[$1])) }
      let height = max(height, spacing.rankSpacing / 2, 2 * spacing.edgeSpacing, longest / 8)
      for part in parts where needsBend(part) {
        bends[part] = [Spot(across: upperEnds[part], along: top), Spot(across: lowerEnds[part], along: top + height)]
      }
      return height
    }
  }

  private func needsBend(_ part: Int) -> Bool {
    abs(upperEnds[part] - lowerEnds[part]) > 1e-6
  }

  private mutating func drawTracks(_ parts: [Int], from top: Double, height: Double) -> Double {
    /// Segments with two horizontal parts, and the place between them.
    var joints: [Int: Double] = [:]
    while true {
      let wires = wires(parts, joints: joints)
      let assigner = TrackAssigner(wires, spacing: spacing.edgeSpacing)
      if solve(assigner.conflicts, wires: wires, parts: parts, joints: &joints) { continue }

      let count = Double(assigner.count), margin = 1.5 * spacing.edgeSpacing
      let height = max(height, 2 * margin + (count - 1) * spacing.edgeSpacing)
      let step = count > 1 ? min(height / (count + 1), (height - 2 * margin) / (count - 1)) : 0
      for (wire, track) in zip(wires, assigner.tracks) {
        let along = top + height / 2 + (Double(track) - (count - 1) / 2) * step
        bends[wire.segment] += [Spot(across: wire.upper.across, along: along), Spot(across: wire.lower.across, along: along)]
      }
      return height
    }
  }

  private func wires(_ parts: [Int], joints: [Int: Double]) -> [TrackAssigner.Wire] {
    parts.filter(needsBend).flatMap { part -> [TrackAssigner.Wire] in
      let segment = level.segments[part], link = level.links[segment.link]
      let upper = TrackAssigner.End(vertex: segment.upper, across: upperEnds[part])
      let lower = TrackAssigner.End(vertex: segment.lower, across: lowerEnds[part])
      guard let place = joints[part] else { return [.init(segment: part, link: link, upper: upper, lower: lower)] }
      let joint = TrackAssigner.End(vertex: -1 - part, across: place)
      return [
        .init(segment: part, link: link, upper: upper, lower: joint),
        .init(segment: part, link: link, upper: joint, lower: lower, isSecondHalf: true)
      ]
    }
  }

  /// Moves ends of lines that would lie on each other. If an end cannot move, its line gets a second horizontal part.
  /// Returns whether anything has changed.
  private mutating func solve(
    _ conflicts: [TrackAssigner.Conflict], wires: [TrackAssigner.Wire], parts: [Int], joints: inout [Int: Double]
  ) -> Bool {
    var changed: Set<Int> = []
    for conflict in conflicts {
      let first = wires[conflict.lowerPartOf].segment, second = wires[conflict.upperPartOf].segment
      guard !changed.contains(first), !changed.contains(second) else { continue }
      if joints[first] == nil, moveLowerEnd(of: first, parts: parts, joints: joints) {
        changed.insert(first)
      } else if let split = [first, second].first(where: { joints[$0] == nil }) {
        let ends = (min(upperEnds[split], lowerEnds[split]), max(upperEnds[split], lowerEnds[split]))
        let taken = parts.flatMap { [upperEnds[$0], lowerEnds[$0]] } + joints.sorted { $0.key < $1.key }.map(\.value)
        let middle = (ends.0 + ends.1) / 2
        joints[split] = freePlace(near: middle, in: ends.0...ends.1, taken: taken) ?? middle
        changed.insert(split)
      }
    }
    return !changed.isEmpty
  }

  /// Moves the end of a line on the side of the lower box, away from the ends of all other lines in the gap.
  private mutating func moveLowerEnd(of part: Int, parts: [Int], joints: [Int: Double]) -> Bool {
    let segment = level.segments[part]
    guard segment.lowerPort == nil else { return false }
    let own = lowerEnds[part], other = upperEnds[part], limits = limits(of: segment.lower)
    let taken = parts.filter { $0 != part }.flatMap { [upperEnds[$0], lowerEnds[$0]] } + joints.values.sorted()
    let offset = (other < own ? -1 : 1) * min(level.boxes[segment.lower].reach / 2, 1.5 * spacing.edgeSpacing)
    guard let place = freePlace(near: limits.contains(other) ? other : own + offset, in: limits, taken: taken) else { return false }
    lowerEnds[part] = place
    return true
  }

  // MARK: - Result

  private func start(of box: Int) -> Double {
    rowStarts[rowOfVertex[box]] + (level.vertices[box].depth - level.boxes[box].extent.depth) / 2
  }

  private func result(depth: Double) -> LayeredLevel.Result {
    let bounds = bounds()
    var result = LayeredLevel.Result()
    result.extent = .init(breadth: bounds.right - bounds.left, depth: depth)
    for (box, content) in level.boxes.enumerated() {
      let start = start(of: box), half = content.extent.breadth / 2
      result.boxes.append(Spot(across: places[box] - half - bounds.left, along: start))

      let middle = Spot(across: places[box] - bounds.left, along: start + content.extent.depth / 2)
      for loop in level.loops[box].lines {
        let far = middle.across + half + loop.reach
        result.routes[loop.edge] = [
          Spot(across: middle.across, along: middle.along - loop.halfSpan), Spot(across: far, along: middle.along - loop.halfSpan),
          Spot(across: far, along: middle.along + loop.halfSpan), Spot(across: middle.across, along: middle.along + loop.halfSpan)
        ]
      }
      for text in level.loops[box].texts {
        result.texts[text.edge] = Spot(across: middle.across + half + text.place.across, along: middle.along + text.place.along)
      }
    }
    for (number, link) in level.links.enumerated() {
      let line = line(of: number)
      result.routes[link.edge] = line.map { Spot(across: $0.across - bounds.left, along: $0.along) }
      if case .border = link.from { result.ports[link.edge] = line.first!.across - bounds.left }
      if case .border = link.to { result.ports[link.edge] = line.last!.across - bounds.left }
      if let lane = level.laneOfText[number] {
        let row = rowOfVertex[lane], depth = level.rows[row].map { level.vertices[$0].depth }.max()!
        result.texts[link.edge] = Spot(across: places[lane] - bounds.left, along: rowStarts[row] + depth / 2)
      }
    }
    return result
  }

  /// From end to end: from the inside of a box, or from its border if the arrow goes on inside.
  private func line(of link: Int) -> [Spot] {
    let parts = level.segmentsOfLink[link], path = level.paths[link]
    var line = [Spot(across: upperEnds[parts.first!], along: rowStarts[rowOfVertex[path.first!]])]
    if case .box(let box, let port) = level.links[link].from {
      line[0].along = start(of: box) + level.boxes[box].extent.depth * (port == nil ? 0.5 : 1)
    }
    for part in parts { line += bends[part] }
    line.append(Spot(across: lowerEnds[parts.last!], along: rowStarts[rowOfVertex[path.last!]]))
    if case .box(let box, let port) = level.links[link].to {
      line[line.count - 1].along = start(of: box) + (port == nil ? level.boxes[box].extent.depth / 2 : 0)
    }
    return line
  }
}
