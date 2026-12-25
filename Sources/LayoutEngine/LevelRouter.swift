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
  /// Those that meet a box may have heads, which take more room.
  private static let closeness = (lanes: 0.7, ends: 0.9)

  private let level: LayeredLevel
  private let spacing: SpacingOptions
  private let routing: EdgeRouting
  /// The middle of each vertex, across the flow.
  private var places: [Double]
  /// The middle of the title, if there is one.
  private var titlePlace: Double?
  private var rowOfVertex: [Int]
  private var rowStarts: [Double] = []
  /// Where each segment leaves the upper row, and where it enters the lower one.
  private var upperEnds: [Double]
  private var lowerEnds: [Double]
  /// Where these ends could be for a straight line. An end that several lines share has only one place.
  private var upperRanges: [ClosedRange<Double>]
  private var lowerRanges: [ClosedRange<Double>]
  /// What meets the sides of the boxes, from left to right.
  private var sides: [[SideItem]] = []
  /// The bends of each segment.
  private var bends: [[Spot]]

  init(_ level: LayeredLevel, places: [Double], spacing: SpacingOptions, routing: EdgeRouting) {
    self.level = level
    self.places = places
    self.spacing = spacing
    self.routing = routing
    rowOfVertex = Array(repeating: 0, count: level.vertices.count)
    for (row, vertices) in level.rows.enumerated() {
      for vertex in vertices { rowOfVertex[vertex] = row }
    }
    upperEnds = Array(repeating: 0, count: level.segments.count)
    lowerEnds = upperEnds
    upperRanges = Array(repeating: 0...0, count: level.segments.count)
    lowerRanges = upperRanges
    bends = Array(repeating: [], count: level.segments.count)
  }

  mutating func route() -> LayeredLevel.Result {
    placeEnds()
    straightenLines()
    if let title = level.title {
      keepClear(of: title)
      straightenLines()
    }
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

  // MARK: - Straight lines

  /// A straight line may pass boxes and other lines more closely than others do.
  private func leastDistance(_ left: Int, _ right: Int) -> Double {
    let (left, right) = (level.vertices[left], level.vertices[right])
    let close = left.after + (left.isLane && right.isLane ? Self.closeness.lanes : 1.5) * spacing.edgeSpacing + right.before
    return min(NodePlacer.distance(from: left, to: right, spacing: spacing), close) - 1e-6
  }

  /// Lines that meet a side of a box at the same place.
  private struct SideItem {
    var side: Side
    var parts: [Int]
    var place: Double
    var range: ClosedRange<Double>
    var textRoom: Double
  }

  /// The rows and the sides of the boxes are arranged one by one. Now lines get a common place for their ends where there is
  /// one. Lanes that have made way for the title stay where they are.
  private mutating func straightenLines() {
    var items = level.vertices.indices.map { number in
      let place = places[number]
      let canMove = level.vertices[number].isLane && (titlePlace == nil || level.kinds[rowOfVertex[number]] != .border)
      return LineStraightener.Item(place: place, range: canMove ? -.infinity ... .infinity : place...place)
    }
    var rows = level.rows.map { row in (items: row, distances: zip(row, row.dropFirst()).map(leastDistance)) }
    var ends = level.segments.enumerated().map { part, segment -> LineStraightener.Part in
      (
        upper: LineStraightener.End(item: segment.upper, offset: segment.upperPort ?? 0, range: upperRanges[part]),
        lower: LineStraightener.End(item: segment.lower, offset: segment.lowerPort ?? 0, range: lowerRanges[part])
      )
    }
    for side in sides {
      rows.append((
        Array(items.count..<items.count + side.count), side.dropLast().map { $0.textRoom + Self.closeness.ends * spacing.edgeSpacing }
      ))
      for item in side {
        for part in item.parts {
          switch item.side {
          case .upper: (ends[part].upper.item, ends[part].upper.offset) = (items.count, 0)
          case .lower: (ends[part].lower.item, ends[part].lower.offset) = (items.count, 0)
          }
        }
        items.append(LineStraightener.Item(place: item.place, range: item.range))
      }
    }
    var straightener = LineStraightener(items, rows: rows, lines: level.segmentsOfLink.map { $0.map { ends[$0] } })
    straightener.straighten()
    for vertex in level.vertices.indices { places[vertex] = straightener.items[vertex].place }
    for (part, ends) in ends.enumerated() {
      upperEnds[part] = straightener.place(of: ends.upper)
      lowerEnds[part] = straightener.place(of: ends.lower)
    }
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
      setEnd(of: part, .upper, to: places[segment.upper] + (segment.upperPort ?? 0), range: -.infinity ... .infinity)
      setEnd(of: part, .lower, to: places[segment.lower] + (segment.lowerPort ?? 0), range: -.infinity ... .infinity)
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
    /// Only one if there is a text at this end.
    var parts: [Int]
    /// The room for this text to the right of the line.
    var textRoom: Double
    /// Where the lines come from. The places on the side follow this order, so that no lines cross there.
    var origin: Double
    var wanted: Double
    /// How far from the middle of the side it can be for a straight line.
    var tolerance: Double
    /// Bundles with a low rank are placed first.
    var rank: Int
  }

  /// Lines with the flow meet the middle of the side together, except if another line comes in between them, or if they look
  /// different there. Lines against the flow meet it beside them, and lines between the same two boxes side by side. So do
  /// lines with a text there. A single line that can be straight, or almost is, gets the place for it. Only where no text is,
  /// this can be right at a corner.
  private mutating func placeEnds(of parts: [Int], _ side: Side, at box: Int) {
    guard !parts.isEmpty else { return }
    let middle = places[box], otherSide = side == .upper ? Side.lower : .upper
    let hasTexts = parts.contains { textRoom(of: $0, side) > 0 }, reach = level.boxes[box].reach
    let nearCorner = reach - (hasTexts ? min(reach / 4, spacing.edgeSpacing) : min(reach / 8, 1)), almost = min(nearCorner, 1.5 * spacing.edgeSpacing)
    var fixed: [(origin: Double, place: Double)] = [], items: [SideItem] = []
    var forward: [Int] = [], backward: [Int] = [], bundles: [Bundle] = []

    func add(_ parts: [Int], straightWithin tolerance: Double, wanted: Double, rank: Int) {
      let origin = parts.reduce(0) { $0 + end(of: $1, otherSide) } / Double(parts.count)
      let isStraight = parts.count == 1 && abs(origin - middle) <= tolerance
      let inner = limits(of: box)
      let wanted = isStraight ? origin : max(inner.lowerBound, min(inner.upperBound, wanted))
      bundles.append(Bundle(
        parts: parts, textRoom: textRoom(of: parts[0], side), origin: origin, wanted: wanted, tolerance: tolerance,
        rank: isStraight ? 0 : rank
      ))
    }

    for part in parts {
      let segment = level.segments[part]
      if (side == .upper ? segment.upperPort : segment.lowerPort) != nil {
        let place = end(of: part, side)
        fixed.append((end(of: part, otherSide), place))
        items.append(SideItem(side: side, parts: [part], place: place, range: place...place, textRoom: textRoom(of: part, side)))
      } else if level.isTwin[segment.link] {
        add([part], straightWithin: nearCorner, wanted: end(of: part, otherSide), rank: 2)
      } else if level.links[segment.link].isReversed {
        backward.append(part)
      } else {
        forward.append(part)
      }
    }
    for group in groups(of: backward, side) {
      let isLeft = group.reduce(0) { $0 + end(of: $1, otherSide) - middle } < 0
      add(group, straightWithin: nearCorner, wanted: middle + (isLeft ? -1 : 1) * min(reach / 2, 2 * spacing.edgeSpacing), rank: 2)
    }
    let lines = groups(of: forward, side, cutAt: bundles.map(\.origin)), rooms = lines.map { textRoom(of: $0[0], side) }
    // Side by side, around the middle
    let distances = rooms.map { $0 + spacing.edgeSpacing }
    var wanted = middle - distances.dropLast().reduce(0, +) / 2
    for (group, (room, distance)) in zip(lines, zip(rooms, distances)) {
      add(group, straightWithin: room > 0 ? nearCorner : almost, wanted: wanted, rank: 1)
      wanted += distance
    }
    let textLimit = middle + level.vertices[box].after
    for (bundle, place, room) in arrange(bundles, around: fixed, in: (middle - nearCorner)...(middle + nearCorner), textLimit: textLimit) {
      let least = max(middle - bundle.tolerance, room.least), most = min(middle + bundle.tolerance, room.most)
      let range = bundle.parts.count == 1 && least <= most ? least...most : place...place
      for part in bundle.parts { setEnd(of: part, side, to: place, range: range) }
      let free = min(place, room.least)...max(place, room.most)
      items.append(SideItem(side: side, parts: bundle.parts, place: place, range: free, textRoom: bundle.textRoom))
    }
    sides.append(items.sorted { $0.place < $1.place })
  }

  /// The room that the text of an arrow needs beside it, at the box where this segment ends.
  private func textRoom(of part: Int, _ side: Side) -> Double {
    level.links[level.segments[part].link].textRoom(atStart: side == .upper)
  }

  /// The lines that can meet a side of a box together: they look the same there and have no text, and no other line comes in
  /// between them.
  private func groups(of parts: [Int], _ side: Side, cutAt origins: [Double] = []) -> [[Int]] {
    func origin(_ part: Int) -> Double { end(of: part, side == .upper ? .lower : .upper) }
    var groups: [[Int]] = []
    var last: (cuts: Int, kind: String?, withText: Int?)?
    for part in parts.sorted(by: { (origin($0), $0) < (origin($1), $1) }) {
      let link = level.links[level.segments[part].link]
      let next = (
        cuts: origins.count { $0 < origin(part) }, kind: (side == .upper) == link.isReversed ? link.targetKind : link.sourceKind,
        withText: textRoom(of: part, side) > 0 ? part : nil
      )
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
    /// How far a text can go to the right.
    var textLimit: Double
    private(set) var bundles: [Bundle] = []
    /// The room for all texts of the bundles.
    private(set) var textRoom = 0.0

    mutating func add(_ bundle: Bundle) {
      bundles.append(bundle)
      textRoom += bundle.textRoom
    }

    /// The distance between lines if this many bundles stand here.
    func step(for count: Int, spacing: Double) -> Double {
      let steps = count - 1 + (hasLeftNeighbour ? 1 : 0) + (hasRightNeighbour ? 1 : 0)
      return steps > 0 ? min(spacing, max(high - low, 0) / Double(steps)) : spacing
    }
  }

  /// A bundle with its place, and with the places that it could have if the others make way.
  private typealias Arranged = (bundle: Bundle, place: Double, room: (least: Double, most: Double))

  /// Gives each bundle a place between the fixed ones.
  private func arrange(
    _ bundles: [Bundle], around fixed: [(origin: Double, place: Double)], in limits: ClosedRange<Double>, textLimit: Double
  ) -> [Arranged] {
    let fixed = fixed.sorted { $0.place < $1.place }
    var rooms = (0...fixed.count).map { number in
      Room(
        low: number == 0 ? limits.lowerBound : fixed[number - 1].place,
        high: number == fixed.count ? limits.upperBound : fixed[number].place,
        hasLeftNeighbour: number > 0, hasRightNeighbour: number < fixed.count, textLimit: textLimit
      )
    }
    for bundle in bundles.sorted(by: { $0.rank < $1.rank }) {
      func cost(_ number: Int) -> (missing: Double, crossings: Int, distance: Double) {
        // Where texts are, the lines need all of their distances. The box is large enough for that.
        let room = rooms[number], texts = room.textRoom + bundle.textRoom
        let missing = texts > 0 ? max(0, texts + Double(room.bundles.count + 2) * spacing.edgeSpacing - room.high + room.low) : 0
        let crossings = fixed[..<number].count { $0.origin > bundle.origin } + fixed[number...].count { $0.origin < bundle.origin }
        return (missing, crossings, max(room.low - bundle.wanted, bundle.wanted - room.high, 0))
      }
      rooms[rooms.indices.min { cost($0) < cost($1) }!].add(bundle)
    }
    return rooms.flatMap(arrange)
  }

  /// Places the bundles of a room side by side in the order of their origins. The ones with the lowest rank get nearest to
  /// their wish, the others keep room beside them.
  private func arrange(_ room: Room) -> [Arranged] {
    let bundles = room.bundles.sorted { ($0.origin, $0.parts[0]) < ($1.origin, $1.parts[0]) }
    // Each text moves the lines behind it to the right. What follows places the lines as if there were no texts.
    var room = room, shifts: [Double] = [], shift = 0.0
    for bundle in bundles {
      shifts.append(shift)
      shift += bundle.textRoom
    }
    if shift > 0 { room.high = room.hasRightNeighbour ? room.high - shift : min(room.high - shifts.last!, room.textLimit - shift) }

    let step = room.step(for: bundles.count, spacing: spacing.edgeSpacing)
    var places = [Double?](repeating: nil, count: bundles.count)
    /// Where a bundle can be while no other has its place.
    func outerLimits(_ number: Int, _ step: Double) -> (least: Double, most: Double) {
      let left = number + (room.hasLeftNeighbour ? 1 : 0), right = bundles.count - 1 - number + (room.hasRightNeighbour ? 1 : 0)
      return (room.low + Double(left) * step, room.high - Double(right) * step)
    }
    func limits(_ number: Int, _ step: Double) -> (least: Double, most: Double) {
      let before = places[..<number].lastIndex { $0 != nil }, after = places[number...].firstIndex { $0 != nil }
      let outer = outerLimits(number, step)
      return (
        before.map { places[$0]! + Double(number - $0) * step } ?? outer.least,
        after.map { places[$0]! - Double($0 - number) * step } ?? outer.most
      )
    }
    for number in bundles.indices.sorted(by: { (bundles[$0].rank, $0) < (bundles[$1].rank, $1) }) {
      let wanted = bundles[number].wanted - shifts[number], close = limits(number, Self.closeness.ends * step)
      var (least, most) = limits(number, step)
      if least > most || (close.least <= wanted && wanted <= close.most) { (least, most) = close }
      places[number] = max(least, min(most, wanted))
    }
    return bundles.indices.map { number in
      let limits = outerLimits(number, Self.closeness.ends * step), shift = shifts[number]
      return (bundles[number], places[number]! + shift, (limits.least + shift, limits.most + shift))
    }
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
    let parts = level.gaps[row]
    // The lines bend only behind the texts at the ends of arrows.
    let upperTexts = parts.reduce(0) { max($0, depth(ofTextAt: $1, .upper) - top + bottom(of: level.segments[$1].upper)) }
    let lowerTexts = parts.reduce(0) { max($0, depth(ofTextAt: $1, .lower)) }
    let kinds = (level.kinds[row], level.kinds[row + 1])
    var height = switch kinds {
    case (.border, _), (_, .border): 0.0
    case (.boxes, .boxes): spacing.rankSpacing
    default: spacing.rankSpacing / 2
    }
    // Between two boxes each text stays in its half, so that it is clear where it belongs.
    height = max(height, kinds.0 == .lanes || kinds.1 == .lanes ? upperTexts + lowerTexts : 2 * max(upperTexts, lowerTexts))
    guard parts.contains(where: needsBend) else { return height }
    switch routing {
    case .orthogonal:
      return drawTracks(parts, from: top, height: height, texts: (upperTexts, lowerTexts))
    case .polyline:
      // Long lines need height too. Lines that are almost flat lie on each other, although their ends are apart.
      let longest = parts.reduce(0) { max($0, abs(upperEnds[$1] - lowerEnds[$1])) }
      height = max(height, upperTexts + max(spacing.rankSpacing / 2, 2 * spacing.edgeSpacing, longest / 8) + lowerTexts)
      for part in parts where needsBend(part) {
        bends[part] = [Spot(across: upperEnds[part], along: top + upperTexts), Spot(across: lowerEnds[part], along: top + height - lowerTexts)]
      }
      return height
    }
  }

  /// The place along the flow where a box ends together with its loops, or where the border is.
  private func bottom(of vertex: Int) -> Double {
    rowStarts[rowOfVertex[vertex]] + level.vertices[vertex].depth
  }

  /// The room along the flow for the text of a segment, if the arrow ends here and has one.
  private func depth(ofTextAt part: Int, _ side: Side) -> Double {
    let number = level.segments[part].link, parts = level.segmentsOfLink[number], texts = level.links[number].texts
    let text = side == .upper ? (part == parts.first ? texts.start : nil) : (part == parts.last ? texts.end : nil)
    return text.map { EdgeRouter.textMargin + $0.depth + EdgeRouter.textDistance } ?? 0
  }

  private func needsBend(_ part: Int) -> Bool {
    abs(upperEnds[part] - lowerEnds[part]) > 1e-6
  }

  private mutating func drawTracks(_ parts: [Int], from top: Double, height: Double, texts: (upper: Double, lower: Double)) -> Double {
    /// Segments with two horizontal parts, and the place between them.
    var joints: [Int: Double] = [:]
    while true {
      let wires = wires(parts, joints: joints)
      let assigner = TrackAssigner(wires, spacing: spacing.edgeSpacing)
      if solve(assigner.conflicts, wires: wires, parts: parts, joints: &joints) { continue }

      let count = Double(assigner.count), margin = 1.5 * spacing.edgeSpacing
      let upper = max(margin, texts.upper), lower = max(margin, texts.lower)
      let height = max(height, upper + lower + (count - 1) * spacing.edgeSpacing)
      let step = count > 1 ? min(height / (count + 1), (height - upper - lower) / (count - 1)) : 0
      for (wire, track) in zip(wires, assigner.tracks) {
        let along = top + (height + upper - lower) / 2 + (Double(track) - (count - 1) / 2) * step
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
    let hasTexts = parts.contains { level.segments[$0].lower == segment.lower && textRoom(of: $0, .lower) > 0 }
    guard segment.lowerPort == nil, !hasTexts else { return false }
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
      for (edge, texts) in level.loops[box].texts {
        result.texts[edge] = texts.map { Spot(across: middle.across + half + $0.across, along: middle.along + $0.along) }
      }
    }
    for (number, link) in level.links.enumerated() {
      let line = line(of: number)
      result.routes[link.edge] = line.map { Spot(across: $0.across - bounds.left, along: $0.along) }
      if case .border = link.from { result.ports[link.edge] = line.first!.across - bounds.left }
      if case .border = link.to { result.ports[link.edge] = line.last!.across - bounds.left }
      var texts = spotsAtEnds(of: number)
      if let lane = level.laneOfText[number] {
        let row = rowOfVertex[lane], depth = level.rows[row].map { level.vertices[$0].depth }.max()!
        texts.middle = Spot(across: places[lane], along: rowStarts[row] + depth / 2)
      }
      result.texts[link.edge] = texts.map { Spot(across: $0.across - bounds.left, along: $0.along) }
    }
    return result
  }

  /// The texts at the ends of an arrow stand beside its line, right at the box or at the border.
  private func spotsAtEnds(of link: Int) -> LayeredLevel.Texts<Spot> {
    let parts = level.segmentsOfLink[link], path = level.paths[link], texts = level.links[link].texts
    /// - Parameter way: 1 if the arrow leaves the vertex in the direction of the flow, and -1 against it.
    func spot(of text: LayeredLevel.Extent, at end: Double, _ vertex: Int, way: Double) -> Spot {
      let across = end + EdgeRouter.textDistance + text.breadth / 2
      var border = way > 0 ? bottom(of: vertex) : rowStarts[rowOfVertex[vertex]]
      // The texts of loops can stick out beside the box. Only a text that comes near them stands behind them.
      if vertex < level.boxes.count, let loop = level.loops[vertex].lines.first {
        let content = level.boxes[vertex].extent
        if across + text.breadth / 2 <= places[vertex] + content.breadth / 2 + loop.reach {
          border = start(of: vertex) + (way > 0 ? content.depth : 0)
        }
      }
      return Spot(across: across, along: border + way * (EdgeRouter.textMargin + text.depth / 2))
    }
    return LayeredLevel.Texts(
      start: texts.start.map { spot(of: $0, at: upperEnds[parts.first!], path.first!, way: 1) },
      end: texts.end.map { spot(of: $0, at: lowerEnds[parts.last!], path.last!, way: -1) }
    )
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
