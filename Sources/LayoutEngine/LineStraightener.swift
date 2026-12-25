/// Finds straight ways for lines that still have a bend between two rows.
///
/// The ends of such a line look for a common place. What stands beside them makes way if it can, and takes along the lines
/// that are straight already. So no line gets a new bend.
struct LineStraightener {
  /// Something that can move across the flow: a lane, or the lines that meet a side of a box at the same place.
  struct Item {
    var place: Double
    /// Where it can make way for others.
    var range: ClosedRange<Double>
    fileprivate var previous: Neighbour?
    fileprivate var next: Neighbour?

    init(place: Double, range: ClosedRange<Double>) {
      self.place = place
      self.range = range
    }
  }

  fileprivate struct Neighbour {
    var item: Int
    /// The least distance to it.
    var distance: Double
  }

  /// Where a line meets an item: at a distance from its place.
  struct End {
    var item: Int
    var offset = 0.0
    /// Where the line can end if it is straight. At a lane, that is everywhere.
    var range: ClosedRange<Double>

    fileprivate var isAtLane: Bool { range.upperBound == .infinity }
  }

  /// What a line is between two rows.
  typealias Part = (upper: End, lower: End)

  /// How many moves of other items one line may cause.
  private static let limit = 50
  /// How far from the end of its range a line should be.
  private static let margin = 4.0

  private(set) var items: [Item]
  private let lines: [[Part]]
  private var partsOfItem: [[Part]]

  /// - Parameters:
  ///   - rows: items that stand side by side from left to right, with the least distance between each two. If they are closer
  ///     now, that is enough.
  ///   - lines: the parts of each line from end to end.
  init(_ items: [Item], rows: [(items: [Int], distances: [Double])], lines: [[Part]]) {
    self.items = items
    self.lines = lines
    partsOfItem = Array(repeating: [], count: items.count)
    for (row, distances) in rows {
      for ((left, right), distance) in zip(zip(row, row.dropFirst()), distances) {
        let distance = min(distance, items[right].place - items[left].place)
        self.items[left].next = Neighbour(item: right, distance: distance)
        self.items[right].previous = Neighbour(item: left, distance: distance)
      }
    }
    for part in lines.joined() {
      partsOfItem[part.upper.item].append(part)
      partsOfItem[part.lower.item].append(part)
    }
  }

  func place(of end: End) -> Double {
    items[end.item].place + end.offset
  }

  /// Whole lines come before parts of lines.
  mutating func straighten() {
    straighten(lines)
    straighten(lines.joined().map { [$0] })
  }

  /// The ones that are nearly straight come first.
  private mutating func straighten(_ runs: [[Part]]) {
    let steps = runs.map { run in
      let places = run.flatMap { [place(of: $0.upper), place(of: $0.lower)] }
      return places.max()! - places.min()!
    }
    for number in runs.indices.sorted(by: { (steps[$0], $0) < (steps[$1], $1) }) where !runs[number].allSatisfy(isStraight) {
      for (item, place) in moves(toStraighten: runs[number]) ?? [:] { items[item].place = place }
    }
  }

  private func isStraight(_ part: Part) -> Bool {
    abs(place(of: part.upper) - place(of: part.lower)) < 1e-6
  }

  /// The new places of all items that have to move if these parts of a line get one place, or nil if there is no room for it.
  private func moves(toStraighten parts: [Part]) -> [Int: Double]? {
    let ends = parts.flatMap { [$0.upper, $0.lower] }, outerEnds = [ends.last!, ends.first!]
    // Lanes go to the place at a box, and not the other way round
    let wishes = (outerEnds.filter { !$0.isAtLane } + outerEnds.filter(\.isAtLane)).map(place)
    // Near the corner of a box only if there is no other place
    for margin in [Self.margin, 0] {
      let inner = ends.map(\.range).map { range in
        let low = range.lowerBound + margin, high = range.upperBound - margin
        return low <= high ? low...high : range
      }
      let low = inner.map(\.lowerBound).max()!, high = inner.map(\.upperBound).min()!
      guard low <= high else { continue }
      for wish in wishes {
        if let moves = moves(of: ends, to: max(low, min(high, wish))) { return moves }
      }
    }
    return nil
  }

  /// The new places of all items if these ends go to a place, or nil if there is no room.
  private func moves(of ends: [End], to place: Double) -> [Int: Double]? {
    let wanted = Dictionary(ends.map { ($0.item, place - $0.offset) }, uniquingKeysWith: { first, _ in first })
    var moved = wanted, open = ends.map(\.item)
    /// Returns false if the item would have to be in two places.
    func move(_ item: Int, to place: Double) -> Bool {
      guard abs(place - (moved[item] ?? items[item].place)) > 1e-6 else { return true }
      guard wanted[item] == nil else { return false }
      moved[item] = place
      open.append(item)
      return true
    }
    var steps = 0
    while let item = open.popLast() {
      steps += 1
      let place = moved[item]!
      guard steps <= Self.limit + ends.count, items[item].range.contains(place) else { return nil }
      if let next = items[item].next, moved[next.item] ?? items[next.item].place < place + next.distance {
        guard move(next.item, to: place + next.distance) else { return nil }
      }
      if let previous = items[item].previous, moved[previous.item] ?? items[previous.item].place > place - previous.distance {
        guard move(previous.item, to: place - previous.distance) else { return nil }
      }
      for part in partsOfItem[item] where isStraight(part) {
        let (own, other) = part.upper.item == item ? (part.upper, part.lower) : (part.lower, part.upper)
        guard move(other.item, to: place + own.offset - other.offset) else { return nil }
      }
    }
    return moved
  }
}
