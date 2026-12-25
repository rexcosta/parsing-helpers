/// One level of a layered layout: the boxes of the graph, or of one group, and the arrows between them.
///
/// Everything here is measured across and along the flow, so that no step depends on the direction. Every link points
/// with the flow, from a layer to a later one.
struct LayeredLevel {

  // MARK: - Input

  /// The size of a box or of a text.
  struct Extent {
    /// Size across the flow.
    var breadth: Double
    /// Size along the flow.
    var depth: Double
  }

  struct Box {
    var extent: Extent
    var layer: Int
    /// How far from the middle of its side an arrow can meet the box.
    var reach: Double
    /// The same for the side along the flow, where the loops are.
    var loopReach: Double
    var loops: [Loop] = []
  }

  /// The texts of an arrow in the direction of the flow: beside its start, on its middle, and beside its end.
  struct Texts<Value> {
    var start: Value?
    var middle: Value?
    var end: Value?

    var reversed: Texts { Texts(start: end, middle: middle, end: start) }
    /// From the start to the end.
    var all: [Value] { [start, middle, end].compactMap { $0 } }

    func map<Other>(_ transform: (Value) -> Other) -> Texts<Other> {
      Texts<Other>(start: start.map(transform), middle: middle.map(transform), end: end.map(transform))
    }
  }

  /// An arrow from a box to itself.
  struct Loop {
    var edge: Int
    var texts = Texts<Extent>()
  }

  /// One end of a link.
  enum End {
    /// A box. With a port, the arrow goes on inside the box: it meets the border at this distance from the middle.
    case box(Int, port: Double?)
    /// The border around this level: the arrow comes from outside, or goes there.
    case border

    var box: Int? {
      if case .box(let box, _) = self { box } else { nil }
    }

    var port: Double? {
      if case .box(_, let port) = self { port } else { nil }
    }

    var isBorder: Bool {
      if case .border = self { true } else { false }
    }
  }

  struct Link {
    var edge: Int
    /// What the arrow connects. Both can lie in other levels.
    var source: Int
    var target: Int
    var from: End
    var to: End
    var texts = Texts<Extent>()
    /// Whether the arrow itself points against the flow.
    var isReversed: Bool
    /// What the arrow looks like at its source and at its target.
    var sourceKind: String?
    var targetKind: String?

    /// The room that the text at the start or at the end needs to the right of the line. The space behind it is there so that
    /// no other line looks like its own.
    func textRoom(atStart isAtStart: Bool) -> Double {
      (isAtStart ? texts.start : texts.end).map { EdgeRouter.textDistance * 1.5 + $0.breadth } ?? 0
    }

    /// Whether two arrows may share a line: they leave the same box, or enter the same box, and look the same there.
    func mayShareLine(with other: Link) -> Bool {
      (source == other.source && sourceKind == other.sourceKind) || (target == other.target && targetKind == other.targetKind)
    }
  }

  /// The title of a group, in the middle of the side where the flow comes in or goes out. Arrows pass beside it.
  struct Title {
    var breadth: Double
    var isAtStart: Bool
  }

  // MARK: - Output

  /// A place across and along the flow.
  struct Spot {
    var across: Double
    var along: Double
  }

  struct Result {
    /// The corner of each box where both places are smallest.
    var boxes: [Spot] = []
    /// The lines by edge, in the direction of the flow. An end at a box without a port lies inside that box.
    var routes: [Int: [Spot]] = [:]
    /// The middle of each text, by edge.
    var texts: [Int: Texts<Spot>] = [:]
    /// Where the links to the border meet it, by edge.
    var ports: [Int: Double] = [:]
    var extent = Extent(breadth: 0, depth: 0)
  }

  // MARK: - Vertices

  /// What stands in a row: a box, or the lane of arrows that pass it.
  struct Vertex {
    /// Room on both sides of the middle, across the flow.
    var before: Double
    var after: Double
    var depth: Double
    var isLane: Bool
  }

  /// The part of a link between two neighbouring rows.
  struct Segment {
    var link: Int
    var upper: Int
    var lower: Int
    /// Where it meets its vertices, from the middle. `nil` if the router can choose the place.
    var upperPort: Double?
    var lowerPort: Double?
  }

  /// A row holds the boxes of one layer, or only lanes: at the border, or between the boxes to make room for the texts in
  /// the middle of arrows.
  enum RowKind {
    case boxes, border, lanes
  }

  let boxes: [Box]
  let links: [Link]
  let title: Title?
  let loops: [SelfLoops]
  /// The boxes come first, with the same numbers.
  private(set) var vertices: [Vertex]
  private(set) var segments: [Segment] = []
  /// The vertices of each row, in order across the flow.
  private(set) var rows: [[Int]] = []
  private(set) var kinds: [RowKind] = []
  /// The segments below each row.
  private(set) var gaps: [[Int]] = []
  /// The vertices of each link from its start to its end, and the segments between them.
  private(set) var paths: [[Int]]
  private(set) var segmentsOfLink: [[Int]]
  /// The lane that carries the text in the middle of a link.
  private(set) var laneOfText: [Int?]
  /// Whether another link has the same source and target, or the other way round.
  let isTwin: [Bool]
  /// Links without a text between the same two ends, in order across the flow. They run side by side and share their
  /// lanes. Every other link is a cable of its own.
  let cables: [[Int]]

  init(boxes: [Box], links: [Link], title: Title? = nil, options: LayoutOptions) {
    self.boxes = boxes
    self.links = links
    self.title = title
    let loops = boxes.map { SelfLoops(of: $0, spacing: options.spacing, isVertical: options.direction.isVertical) }
    self.loops = loops
    vertices = zip(boxes, loops).map { box, loops in
      let half = box.extent.breadth / 2
      return Vertex(before: half, after: half + loops.breadth, depth: max(box.extent.depth, loops.depth), isLane: false)
    }
    let pairs = links.map { [min($0.source, $0.target), max($0.source, $0.target)] }
    let twins = pairs.reduce(into: [:]) { $0[$1, default: 0] += 1 }
    isTwin = pairs.map { twins[$0]! > 1 }
    cables = Self.cables(links, pairs: pairs)
    paths = Array(repeating: [], count: links.count)
    segmentsOfLink = paths
    laneOfText = Array(repeating: nil, count: links.count)
    addLanes(spacing: options.spacing.edgeSpacing)
    // An arrow can meet the middle of a box with its text beside it, even if the text is wider than half of the box.
    for (link, path) in zip(links, paths) {
      vertices[path.first!].after = max(vertices[path.first!].after, link.textRoom(atStart: true))
      vertices[path.last!].after = max(vertices[path.last!].after, link.textRoom(atStart: false))
    }
    sortByFirstVisit()
  }

  static func layout(boxes: [Box], links: [Link], title: Title? = nil, options: LayoutOptions) -> Result {
    guard !boxes.isEmpty else { return Result() }
    let layered = options.layeredOptions ?? .default
    var level = LayeredLevel(boxes: boxes, links: links, title: title, options: options)
    level.sort(layered.crossingMinimization)
    let places = NodePlacer.place(level, spacing: options.spacing, strategy: layered.nodePlacement)
    var router = LevelRouter(level, places: places, spacing: options.spacing, routing: options.edgeRouting)
    return router.route()
  }

  // MARK: - Lanes

  private static func cables(_ links: [Link], pairs: [[Int]]) -> [[Int]] {
    // An arrow from a group to a box inside starts at the border, and the arrow back ends there.
    let cables = Dictionary(grouping: links.indices) { number in
      links[number].texts.all.isEmpty ? pairs[number] + [links[number].from.isBorder ? 1 : 0] : [number]
    }
    return cables.values.sorted { $0[0] < $1[0] }
  }

  /// Makes the rows, and gives every cable a lane in each row that it passes.
  private mutating func addLanes(spacing: Double) {
    let last = boxes.map(\.layer).max() ?? 0
    // Layer -1 is the border where the flow comes in, last + 1 the one where it goes out.
    let spans = links.map { link -> (top: Int, bottom: Int) in
      var span = (top: -1, bottom: last + 1)
      if case .box(let box, _) = link.from { span.top = boxes[box].layer }
      if case .box(let box, _) = link.to { span.bottom = boxes[box].layer }
      return span
    }
    // A gap with texts needs a row of its own. The gap after layer n has the place n + 1.
    var needsLanes = [Bool](repeating: false, count: last + 2)
    let textGaps = zip(links, spans).map { link, span in link.texts.middle == nil ? nil : (span.top + span.bottom - 1) / 2 }
    for case let gap? in textGaps { needsLanes[gap + 1] = true }

    let first = spans.contains { $0.top < 0 } ? -1 : 0
    let final = spans.contains { $0.bottom > last } ? last + 1 : last
    var rowOfLayer = [Int](repeating: 0, count: last + 3)
    var rowOfGap = [Int?](repeating: nil, count: last + 2)
    for layer in first...final {
      rowOfLayer[layer + 1] = kinds.count
      kinds.append(layer < 0 || layer > last ? .border : .boxes)
      if layer < final, needsLanes[layer + 1] {
        rowOfGap[layer + 1] = kinds.count
        kinds.append(.lanes)
      }
    }
    rows = Array(repeating: [], count: kinds.count)
    gaps = rows
    for (box, content) in boxes.enumerated() { rows[rowOfLayer[content.layer + 1]].append(box) }

    for cable in cables {
      let (from, to) = (links[cable[0]].from, links[cable[0]].to), span = spans[cable[0]]
      let top = rowOfLayer[span.top + 1], bottom = rowOfLayer[span.bottom + 1]
      let textRow = textGaps[cable[0]].flatMap { rowOfGap[$0 + 1] }
      var path: [Int] = []
      /// Where each link of the cable meets the vertices of the path.
      var ports: [[Double?]] = []
      for row in top...bottom {
        if row == top, case .box(let box, _) = from {
          path.append(box)
          ports.append(cable.map { links[$0].from.port })
        } else if row == bottom, case .box(let box, _) = to {
          path.append(box)
          ports.append(cable.map { links[$0].to.port })
        } else {
          let text = row == textRow ? links[cable[0]].texts.middle : nil
          if text != nil { laneOfText[cable[0]] = vertices.count }
          path.append(vertices.count)
          ports.append(addLane(to: row, for: cable.count, text: text, spacing: spacing))
        }
      }
      for (place, number) in cable.enumerated() {
        paths[number] = path
        for step in path.indices.dropLast() {
          segmentsOfLink[number].append(segments.count)
          gaps[top + step].append(segments.count)
          segments.append(Segment(
            link: number, upper: path[step], lower: path[step + 1], upperPort: ports[step][place], lowerPort: ports[step + 1][place]
          ))
        }
      }
    }
  }

  /// Adds a lane for some links side by side, or for one with a text. Returns their places, from the middle of the lane.
  private mutating func addLane(to row: Int, for count: Int, text: Extent?, spacing: Double) -> [Double] {
    let places = (0..<count).map { (Double($0) - Double(count - 1) / 2) * spacing }
    let half = max(places.last!, (text?.breadth ?? 0) / 2)
    rows[row].append(vertices.count)
    vertices.append(Vertex(before: half, after: half, depth: text?.depth ?? 0, isLane: true))
    return places
  }

  // MARK: - Order

  /// Puts each row into the order in which a walk along the arrows meets its vertices. It starts from the boxes in the
  /// order of the graph, so the picture follows the text.
  private mutating func sortByFirstVisit() {
    var row = [Int](repeating: 0, count: vertices.count)
    for (number, content) in rows.enumerated() { for vertex in content { row[vertex] = number } }
    var below = [[Int]](repeating: [], count: vertices.count)
    for segment in segments { below[segment.upper].append(segment.lower) }

    var isVisited = [Bool](repeating: false, count: vertices.count)
    var sorted = [[Int]](repeating: [], count: rows.count)
    for start in rows.joined() {
      var open = [start]
      while let vertex = open.popLast() {
        guard !isVisited[vertex] else { continue }
        isVisited[vertex] = true
        sorted[row[vertex]].append(vertex)
        for next in below[vertex].reversed() where !isVisited[next] { open.append(next) }
      }
    }
    rows = sorted
  }

  private mutating func sort(_ strategy: LayeredOptions.CrossingMinimizationStrategy) {
    func shift(_ port: Double?, on vertex: Int) -> Double {
      let breadth = vertices[vertex].before + vertices[vertex].after
      return breadth > 0 ? max(-0.45, min(0.45, (port ?? 0) / breadth)) : 0
    }
    let connections = segments.map {
      CrossingMinimizer.Connection(
        upper: $0.upper, lower: $0.lower,
        upperShift: shift($0.upperPort, on: $0.upper), lowerShift: shift($0.lowerPort, on: $0.lower)
      )
    }
    CrossingMinimizer.minimize(layers: &rows, connections: connections, strategy: strategy)
  }
}
