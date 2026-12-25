/// Lays out a graph with nested groups.
///
/// Every group is a level of its own. A group is as large as its content, so the levels are laid out from the inside out.
/// An arrow that goes in or out of a group has one piece in each level that it passes.
struct HierarchyHandler {

  /// A box, or a group with its content. Number 0 is the whole graph, and every group comes before its content.
  private struct Item {
    var node: LayoutNode
    var parent: Int
    var depth: Int
    var children: [Int] = []
    var size: Size
    /// The corner of the item in the picture.
    var corner = Point(x: 0, y: 0)

    // Groups only.
    var options: LayoutOptions
    /// Whether an arrow goes through the border.
    var isCrossed = false
    var layers: [String: Int] = [:]
    var content = LayeredLevel.Result()
    /// Where the content begins, from the corner of the group.
    var inset = Point(x: 0, y: 0)
  }

  /// The part of an arrow in one level, in the direction of the arrow. `nil` stands for the border of the level.
  private struct Piece {
    var level: Int
    var from: Int?
    var to: Int?
  }

  private struct Arrow {
    var edge: LayoutEdge
    /// `nil` if there is no such box.
    var source: Int?
    var target: Int?
    var pieces: [Piece] = []
    /// The piece in the level that holds both ends. The text in the middle belongs to it.
    var main = 0
    /// Whether the arrow points against the flow.
    var isReversed = false
  }

  private var items: [Item]
  private var arrows: [Arrow] = []
  /// The arrows that have a piece in each level, or are loops there.
  private var arrowsOfLevel: [[Int]] = []
  private let customGeometries: [String: any ShapeGeometry]

  static func layout(_ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry]) -> LayoutResult {
    var handler = HierarchyHandler(graph, customGeometries: customGeometries)
    return handler.layout()
  }

  private init(_ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry]) {
    self.customGeometries = customGeometries
    let root = LayoutNode(id: "", width: 0, height: 0, shape: .rectangle, children: graph.nodes, edges: graph.edges)
    items = [Item(node: root, parent: -1, depth: 0, size: Size(width: 0, height: 0), options: graph.options)]
    var open = graph.nodes.reversed().map { (node: $0, parent: 0) }
    while let (node, parent) = open.popLast() {
      let number = items.count
      items[parent].children.append(number)
      items.append(Item(
        node: node, parent: parent, depth: items[parent].depth + 1,
        size: Size(width: node.width, height: node.height), options: graph.options
      ))
      for child in node.children.reversed() { open.append((child, number)) }
    }

    let numbers = Dictionary(items.indices.dropFirst().map { (items[$0].node.id, $0) }, uniquingKeysWith: { first, _ in first })
    for item in items {
      arrows += item.node.edges.map { Arrow(edge: $0, source: numbers[$0.source], target: numbers[$0.target]) }
    }
    arrowsOfLevel = Array(repeating: [], count: items.count)
    for number in arrows.indices { findPieces(of: number) }
  }

  private mutating func layout() -> LayoutResult {
    let groups = items.indices.filter { !items[$0].children.isEmpty }
    for group in groups { prepare(group) }
    for group in groups.reversed() { layOut(group) }
    for group in groups { placeChildren(of: group) }
    return result()
  }

  // MARK: - Pieces

  private mutating func findPieces(of number: Int) {
    guard let source = arrows[number].source, let target = arrows[number].target else { return }
    if source == target {
      arrowsOfLevel[items[source].parent].append(number)
      return
    }
    var leaving: [Piece] = [], entering: [Piece] = []
    var a = source, b = target
    var main: Piece?
    while main == nil {
      let around = (a: items[a].parent, b: items[b].parent)
      if around.a == around.b {
        main = Piece(level: around.a, from: a, to: b)
      } else if items[a].depth >= items[b].depth {
        if around.a == b {
          main = Piece(level: b, from: a, to: nil)
        } else {
          leaving.append(Piece(level: around.a, from: a, to: nil))
          a = around.a
        }
      } else if around.b == a {
        main = Piece(level: a, from: nil, to: b)
      } else {
        entering.append(Piece(level: around.b, from: nil, to: b))
        b = around.b
      }
    }
    for piece in leaving + entering { items[piece.level].isCrossed = true }
    arrows[number].pieces = leaving + [main!] + entering.reversed()
    arrows[number].main = leaving.count
    for piece in arrows[number].pieces { arrowsOfLevel[piece.level].append(number) }
  }

  // MARK: - From the outside in: direction and layers

  private mutating func prepare(_ group: Int) {
    if group > 0 {
      let own = items[group].node.options
      var options = items[items[group].parent].options
      // An arrow that comes through the border arrives on the side where the flow around the group comes in.
      if let direction = own?.direction, !items[group].isCrossed { options.direction = direction }
      if let spacing = own?.spacing { options.spacing = spacing }
      items[group].options = options
    }
    if !items[group].options.direction.isVertical {
      for child in items[group].children where items[child].node.shape == .bar {
        items[child].size = Size(width: items[child].size.height, height: items[child].size.width)
      }
    }

    var edges: [InternalEdge] = [], numbers: [Int] = []
    for number in arrowsOfLevel[group] where !arrows[number].pieces.isEmpty {
      let main = arrows[number].pieces[arrows[number].main]
      guard main.level == group, let from = main.from, let to = main.to else { continue }
      edges.append(InternalEdge(id: arrows[number].edge.id, source: items[from].node.id, target: items[to].node.id))
      numbers.append(number)
    }
    let nodes = items[group].children.map { items[$0].node.id }
    let strategy = (items[group].options.layeredOptions ?? .default).cycleBreaking
    CycleBreaker.breakCycles(nodes: nodes, edges: &edges, strategy: strategy)
    for (number, edge) in zip(numbers, edges) { arrows[number].isReversed = edge.reversed }
    items[group].layers = LayerAssigner.assign(nodes: nodes, edges: edges)
  }

  // MARK: - From the inside out: content and size

  private mutating func layOut(_ group: Int) {
    let options = items[group].options, direction = options.direction
    let children = items[group].children
    let boxNumbers = Dictionary(uniqueKeysWithValues: zip(children, children.indices))
    var loops = [[LayeredLevel.Loop]](repeating: [], count: children.count), links: [LayeredLevel.Link] = []
    for number in arrowsOfLevel[group] {
      let arrow = arrows[number], edge = arrow.edge
      var texts = LayeredLevel.Texts(start: edge.sourceLabel, middle: edge.label, end: edge.targetLabel)
        .map { direction.extent(Size(width: $0.width, height: $0.height)) }
      guard let place = arrow.pieces.firstIndex(where: { $0.level == group }) else {
        loops[boxNumbers[arrow.source!]!].append(.init(edge: number, texts: texts))
        continue
      }
      // The texts at the ends are where the ends are.
      if place > 0 { texts.start = nil }
      if place != arrow.main { texts.middle = nil }
      if place < arrow.pieces.count - 1 { texts.end = nil }
      func end(_ item: Int?, of whole: Int?) -> LayeredLevel.End {
        guard let item else { return .border }
        return .box(boxNumbers[item]!, port: item == whole ? nil : port(of: number, in: item))
      }
      let from = end(arrow.pieces[place].from, of: arrow.source), to = end(arrow.pieces[place].to, of: arrow.target)
      links.append(LayeredLevel.Link(
        edge: number, source: arrow.source!, target: arrow.target!,
        from: arrow.isReversed ? to : from, to: arrow.isReversed ? from : to,
        texts: arrow.isReversed ? texts.reversed : texts, isReversed: arrow.isReversed,
        sourceKind: edge.sourceKind, targetKind: edge.targetKind
      ))
    }
    makeRoomForTexts(at: children, links: links, options: options)
    let boxes = zip(children, loops).map { child, loops in
      LayeredLevel.Box(
        extent: direction.extent(items[child].size), layer: items[group].layers[items[child].node.id] ?? 0,
        reach: reach(of: child, isLevel: direction.isVertical), loopReach: reach(of: child, isLevel: !direction.isVertical), loops: loops
      )
    }

    let title = group > 0 ? items[group].node.label : nil
    let obstacle = title.flatMap { title in
      direction.isVertical ? LayeredLevel.Title(breadth: title.width, isAtStart: direction == .topToBottom) : nil
    }
    let content = LayeredLevel.layout(boxes: boxes, links: links, title: obstacle, options: options)
    let size = direction.size(content.extent)
    items[group].content = content
    if group > 0 {
      let padding = options.spacing.groupPadding
      items[group].size = Size(
        width: max(size.width, title?.width ?? 0) + 2 * padding, height: size.height + 2 * padding + (title?.height ?? 0)
      )
      items[group].inset = Point(x: (items[group].size.width - size.width) / 2, y: padding + (title?.height ?? 0))
    } else {
      items[group].size = size
    }
  }

  /// Boxes get larger if a side is too short for the texts of all arrows that end there. A single arrow meets the middle of
  /// the side, and its text can stand out.
  private mutating func makeRoomForTexts(at children: [Int], links: [LayeredLevel.Link], options: LayoutOptions) {
    let isLevel = options.direction.isVertical
    for isStart in [true, false] {
      let sides = Dictionary(grouping: links) { (isStart ? $0.from : $0.to).box ?? -1 }
      for (place, child) in children.enumerated() {
        guard let links = sides[place], links.count > 1 else { continue }
        let texts = links.reduce(0) { $0 + $1.textRoom(atStart: isStart) }
        guard texts > 0 else { continue }
        var length = texts + Double(links.count + 1) * options.spacing.edgeSpacing
        // Arrows that go on inside have a fixed place. Beside them is room for all others then, on both sides.
        if links.contains(where: { (isStart ? $0.from : $0.to).port != nil }) { length = 2 * (length + reach(of: child, isLevel: isLevel)) }
        enlarge(child, toReach: length / 2, isLevel: isLevel)
      }
    }
  }

  private mutating func enlarge(_ item: Int, toReach wanted: Double, isLevel: Bool) {
    let old = items[item].size, reach = reach(of: item, isLevel: isLevel)
    guard reach < wanted else { return }
    let breadth = reach > 0 ? (isLevel ? old.width : old.height) * wanted / reach : 2 * wanted
    items[item].size = isLevel ? Size(width: breadth, height: old.height) : Size(width: old.width, height: breadth)
    if self.reach(of: item, isLevel: isLevel) < wanted - 1e-6 {
      // A circle gets wider only if it gets higher too.
      items[item].size = Size(width: max(old.width, 2 * wanted), height: max(old.height, 2 * wanted))
    }
    // The content stays in the middle.
    items[item].inset.x += (items[item].size.width - old.width) / 2
    items[item].inset.y += (items[item].size.height - old.height) / 2
  }

  /// Where an arrow goes through the border of a group, from the middle of the side.
  private func port(of arrow: Int, in group: Int) -> Double {
    let item = items[group], place = item.content.ports[arrow]!
    return item.options.direction.isVertical
      ? item.inset.x + place - item.size.width / 2
      : item.inset.y + place - item.size.height / 2
  }

  /// How far from the middle of a side an arrow can meet a box. A circle is not as wide as its frame, and a flag has a
  /// notch on the left.
  private func reach(of item: Int, isLevel: Bool) -> Double {
    let node = items[item].node, size = items[item].size, center = Point(x: 0, y: 0)
    let geometry = customGeometries[node.id] ?? node.shape.geometry, length = isLevel ? size.width : size.height
    return [-length, length].reduce(length / 2) { reach, place in
      let outside = isLevel ? Point(x: place, y: 0) : Point(x: 0, y: place)
      return min(reach, center.distance(to: geometry.intersect(center: center, size: size, outsidePoint: outside)))
    }
  }

  // MARK: - From the outside in: places

  private mutating func placeChildren(of group: Int) {
    let direction = items[group].options.direction
    for (child, spot) in zip(items[group].children, items[group].content.boxes) {
      let extent = direction.extent(items[child].size)
      let far = LayeredLevel.Spot(across: spot.across + extent.breadth, along: spot.along + extent.depth)
      let corners = (point(spot, in: group), point(far, in: group))
      items[child].corner = Point(x: min(corners.0.x, corners.1.x), y: min(corners.0.y, corners.1.y))
    }
  }

  /// The place in the picture.
  private func point(_ spot: LayeredLevel.Spot, in group: Int) -> Point {
    let item = items[group], depth = item.content.extent.depth
    let x = item.corner.x + item.inset.x, y = item.corner.y + item.inset.y
    return switch item.options.direction {
    case .topToBottom: Point(x: x + spot.across, y: y + spot.along)
    case .bottomToTop: Point(x: x + spot.across, y: y + depth - spot.along)
    case .leftToRight: Point(x: x + spot.along, y: y + spot.across)
    case .rightToLeft: Point(x: x + depth - spot.along, y: y + spot.across)
    }
  }

  private func result() -> LayoutResult {
    var nodes: [PositionedNode?] = Array(repeating: nil, count: items.count)
    for number in items.indices.dropFirst().reversed() {
      let item = items[number]
      nodes[number] = PositionedNode(
        id: item.node.id, x: item.corner.x, y: item.corner.y, width: item.size.width, height: item.size.height,
        shape: item.node.shape, children: item.children.map { nodes[$0]! }
      )
    }
    return LayoutResult(nodes: items[0].children.map { nodes[$0]! }, edges: arrows.indices.map(positioned), size: items[0].size)
  }

  private func positioned(_ number: Int) -> PositionedEdge {
    let arrow = arrows[number]
    var edge = PositionedEdge(id: arrow.edge.id, source: arrow.edge.source, target: arrow.edge.target, points: [], label: nil)
    guard let source = arrow.source else { return edge }

    var level = items[source].parent
    if arrow.pieces.isEmpty {
      edge.points = items[level].content.routes[number]?.map { point($0, in: level) } ?? []
    } else {
      for piece in arrow.pieces {
        let points = items[piece.level].content.routes[number]!.map { point($0, in: piece.level) }
        edge.points += arrow.isReversed ? points.reversed() : points
      }
      let main = arrow.pieces[arrow.main]
      level = main.level
      // An arrow between a group and its own content begins or ends at the border of the group.
      if main.from == nil { edge.points.insert(borderPoint(behind: edge.points.first!, of: level, isStart: true), at: 0) }
      if main.to == nil { edge.points.append(borderPoint(behind: edge.points.last!, of: level, isStart: false)) }
    }
    edge.points = EdgeRouter.simplified(edge.points)
    /// The texts of the arrow in a level, in the direction of the arrow.
    func places(in level: Int) -> LayeredLevel.Texts<Point> {
      let places = (items[level].content.texts[number] ?? .init()).map { point($0, in: level) }
      return arrow.isReversed ? places.reversed : places
    }
    func positioned(_ label: LabelSize?, at place: Point?) -> PositionedLabel? {
      guard let label, let place else { return nil }
      return PositionedLabel(x: place.x, y: place.y, width: label.width, height: label.height)
    }
    edge.label = positioned(arrow.edge.label, at: places(in: level).middle)
    edge.sourceLabel = positioned(arrow.edge.sourceLabel, at: places(in: arrow.pieces.first?.level ?? level).start)
    edge.targetLabel = positioned(arrow.edge.targetLabel, at: places(in: arrow.pieces.last?.level ?? level).end)
    return edge
  }

  /// The place on the border of a group, straight on from the border of its content.
  private func borderPoint(behind point: Point, of group: Int, isStart: Bool) -> Point {
    let corner = items[group].corner, size = items[group].size
    return switch items[group].options.direction {
    case .topToBottom: Point(x: point.x, y: isStart ? corner.y : corner.y + size.height)
    case .bottomToTop: Point(x: point.x, y: isStart ? corner.y + size.height : corner.y)
    case .leftToRight: Point(x: isStart ? corner.x : corner.x + size.width, y: point.y)
    case .rightToLeft: Point(x: isStart ? corner.x + size.width : corner.x, y: point.y)
    }
  }
}

extension LayoutFlowDirection {
  fileprivate func extent(_ size: Size) -> LayeredLevel.Extent {
    isVertical ? .init(breadth: size.width, depth: size.height) : .init(breadth: size.height, depth: size.width)
  }

  fileprivate func size(_ extent: LayeredLevel.Extent) -> Size {
    isVertical ? Size(width: extent.breadth, height: extent.depth) : Size(width: extent.depth, height: extent.breadth)
  }
}
