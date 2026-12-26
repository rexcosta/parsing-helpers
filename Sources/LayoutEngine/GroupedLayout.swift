/// Lays out a graph with nested groups for the algorithms that only say where boxes stand: stress, force and tree.
///
/// Every group is a level of its own. A group is as large as its content, so the levels are laid out from the inside out.
/// An arrow counts in the level that holds both of its ends. The lines come last. They run from box to box, whatever lies
/// between them.
struct GroupedLayout {

  /// A box, or a group with its content. Number 0 is the whole graph, and every group comes before its content.
  private struct Item {
    var node: LayoutNode
    var parent: Int
    var depth: Int
    var children: [Int] = []
    var options: LayoutOptions
    var size: Size
    /// The upper left corner: in the content of its group at first, and then in the picture.
    var corner = Point(x: 0, y: 0)
    /// Where the content of a group begins, from the corner of the group.
    var inset = Point(x: 0, y: 0)

    var isGroup: Bool { !children.isEmpty }
    var middle: Point { Point(x: corner.x + size.width / 2, y: corner.y + size.height / 2) }
    var right: Double { corner.x + size.width }
    var bottom: Double { corner.y + size.height }

    func holds(_ point: Point) -> Bool { point.x > corner.x && point.x < right && point.y > corner.y && point.y < bottom }

    /// Where a line from a place inside of the box leaves it.
    func exit(from inside: Point, to outside: Point) -> Point {
      func share(_ a: Double, _ b: Double, _ low: Double, _ high: Double) -> Double {
        b > high ? (high - a) / (b - a) : b < low ? (low - a) / (b - a) : 1
      }
      let share = min(share(inside.x, outside.x, corner.x, right), share(inside.y, outside.y, corner.y, bottom))
      return Point(x: inside.x + (outside.x - inside.x) * share, y: inside.y + (outside.y - inside.y) * share)
    }
  }

  private struct Arrow {
    var edge: LayoutEdge
    /// `nil` if there is no such box.
    var source: Int?
    var target: Int?
    /// The group that holds both ends.
    var level = 0
    /// The boxes in this group that the arrow connects, with its ends inside of them. `nil` stands for the group itself.
    var from: Int?
    var to: Int?
  }

  /// Two boxes, in any order.
  private struct Pair: Hashable {
    var first: Int
    var second: Int

    init(_ a: Int, _ b: Int) { (first, second) = (min(a, b), max(a, b)) }
  }

  private var items: [Item]
  private var arrows: [Arrow] = []
  private let customGeometries: [String: any ShapeGeometry]
  private let isTree: Bool

  /// - Parameter isTree: whether the algorithm looks at the sizes of boxes, and its lines are level and upright.
  /// - Parameter places: the upper left corners of the boxes of a graph without groups, counted from any place.
  static func layout(
    _ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry], isTree: Bool = false, places: (LayoutGraph) -> [Point]
  ) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }
    var layout = GroupedLayout(graph, customGeometries: customGeometries, isTree: isTree)
    layout.placeBoxes(places)
    return layout.result()
  }

  private init(_ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry], isTree: Bool) {
    self.customGeometries = customGeometries
    self.isTree = isTree
    let root = LayoutNode(id: "", width: 0, height: 0, shape: .rectangle, children: graph.nodes, edges: graph.edges)
    items = [Item(node: root, parent: -1, depth: 0, options: graph.options, size: Size(width: 0, height: 0))]
    var open = graph.nodes.reversed().map { (node: $0, parent: 0) }
    while let (node, parent) = open.popLast() {
      let number = items.count
      items[parent].children.append(number)
      var options = items[parent].options
      options.direction = node.options?.direction ?? options.direction
      options.spacing = node.options?.spacing ?? options.spacing
      items.append(Item(
        node: node, parent: parent, depth: items[parent].depth + 1, options: options, size: Size(width: node.width, height: node.height)
      ))
      for child in node.children.reversed() { open.append((child, number)) }
    }

    let numbers = Dictionary(items.indices.dropFirst().map { (items[$0].node.id, $0) }, uniquingKeysWith: { first, _ in first })
    for item in items {
      for edge in item.node.edges { arrows.append(arrow(edge, source: numbers[edge.source], target: numbers[edge.target])) }
    }
  }

  private func arrow(_ edge: LayoutEdge, source: Int?, target: Int?) -> Arrow {
    var arrow = Arrow(edge: edge, source: source, target: target)
    guard var a = source, var b = target else { return arrow }
    while true {
      let around = (a: items[a].parent, b: items[b].parent)
      if around.a == around.b {
        (arrow.level, arrow.from, arrow.to) = (around.a, a, b)
        return arrow
      }
      if around.a == b {
        (arrow.level, arrow.from) = (b, a)
        return arrow
      }
      if around.b == a {
        (arrow.level, arrow.to) = (a, b)
        return arrow
      }
      if items[a].depth >= items[b].depth { a = around.a } else { b = around.b }
    }
  }

  // MARK: - Boxes

  private mutating func placeBoxes(_ places: (LayoutGraph) -> [Point]) {
    var edges = [[LayoutEdge]](repeating: [], count: items.count)
    for arrow in arrows {
      guard let from = arrow.from, let to = arrow.to else { continue }
      edges[arrow.level].append(LayoutEdge(id: arrow.edge.id, source: items[from].node.id, target: items[to].node.id))
    }
    // Without groups, boxes stand where the algorithm puts them, and the caller can move them apart with `sporeOverlap`.
    let isSpread = !isTree && items.dropFirst().contains(where: \.isGroup)
    for group in items.indices.reversed() where items[group].isGroup {
      layOut(group, edges: edges[group], isSpread: isSpread, places: places)
    }
    for number in items.indices.dropFirst() {
      let around = items[items[number].parent], corner = items[number].corner
      items[number].corner = Point(x: around.corner.x + around.inset.x + corner.x, y: around.corner.y + around.inset.y + corner.y)
    }
  }

  private mutating func layOut(_ group: Int, edges: [LayoutEdge], isSpread: Bool, places: (LayoutGraph) -> [Point]) {
    let children = items[group].children, options = items[group].options, sizes = children.map { items[$0].size }
    let boxes = zip(children, sizes).map { child, size in
      LayoutNode(id: items[child].node.id, width: size.width, height: size.height, shape: items[child].node.shape)
    }
    var corners = places(LayoutGraph(nodes: boxes, edges: edges, options: options))
    if isSpread {
      // Here the places are the middles of the boxes, so that the others stand around a large one.
      corners = zip(Self.spread(corners, sizes: sizes, space: options.spacing.nodeSpacing), sizes).map { middle, size in
        Point(x: middle.x - size.width / 2, y: middle.y - size.height / 2)
      }
    }
    let left = corners.map(\.x).min()!, top = corners.map(\.y).min()!
    var content = Size(width: 0, height: 0)
    for (child, corner) in zip(children, corners) {
      items[child].corner = Point(x: corner.x - left, y: corner.y - top)
      content = Size(width: max(content.width, items[child].right), height: max(content.height, items[child].bottom))
    }
    if group > 0 {
      (items[group].size, items[group].inset) = items[group].node.frame(around: content, padding: options.spacing.groupPadding)
    } else {
      items[group].size = content
    }
  }

  /// Moves boxes apart until there is `space` between all of them.
  ///
  /// Two boxes keep their order from left to right or from top to bottom, whichever they are further apart in for their
  /// sizes. The boxes push each other in this order, once from the first to the last and once from the last to the first,
  /// and each one ends in the middle between both places. So every distance is kept, and a box with enough space stays.
  /// - Parameter middles: the middles of the boxes
  static func spread(_ middles: [Point], sizes: [Size], space: Double) -> [Point] {
    func pushed(_ places: [Double], isLevel: Bool) -> [Double] {
      /// How far apart two boxes have to be, if they push each other in this direction.
      func distance(_ a: Int, _ b: Int) -> Double? {
        let width = (sizes[a].width + sizes[b].width) / 2 + space, height = (sizes[a].height + sizes[b].height) / 2 + space
        let isBeside = abs(middles[a].x - middles[b].x) * height >= abs(middles[a].y - middles[b].y) * width
        return isBeside == isLevel ? (isLevel ? width : height) : nil
      }
      let order = places.indices.sorted { (places[$0], $0) < (places[$1], $1) }
      var ahead = places, back = places
      for (number, box) in order.enumerated() {
        for other in order[..<number] {
          if let distance = distance(other, box) { ahead[box] = max(ahead[box], ahead[other] + distance) }
        }
      }
      for (number, box) in order.enumerated().reversed() {
        for other in order[(number + 1)...] {
          if let distance = distance(box, other) { back[box] = min(back[box], back[other] - distance) }
        }
      }
      return zip(ahead, back).map { ($0 + $1) / 2 }
    }
    return zip(pushed(middles.map(\.x), isLevel: true), pushed(middles.map(\.y), isLevel: false)).map { Point(x: $0, y: $1) }
  }

  // MARK: - Lines

  private func result() -> LayoutResult {
    var nodes: [PositionedNode?] = Array(repeating: nil, count: items.count)
    for number in items.indices.dropFirst().reversed() {
      let item = items[number]
      nodes[number] = PositionedNode(
        id: item.node.id, x: item.corner.x, y: item.corner.y, width: item.size.width, height: item.size.height,
        shape: item.node.shape, children: item.children.map { nodes[$0]! }
      )
    }

    var edges = arrows.map { PositionedEdge(id: $0.edge.id, source: $0.edge.source, target: $0.edge.target, points: route($0), label: nil) }
    for bundle in bundles() {
      if bundle.count > 1 { draw(bundle, in: &edges) } else { edges[bundle[0]].label = text(of: arrows[bundle[0]], on: edges[bundle[0]].points) }
    }
    return LayoutResult(nodes: items[0].children.map { nodes[$0]! }, edges: edges, size: items[0].size)
  }

  /// The way of an arrow, from the middle of one box to the middle of the other. The boxes cover its ends later.
  private func route(_ arrow: Arrow) -> [Point] {
    guard let source = arrow.source, let target = arrow.target else { return [] }
    let start = items[source].middle, end = items[target].middle
    guard let from = arrow.from.map({ items[$0] }) else { return [border(of: source, near: target), end] }
    guard let to = arrow.to.map({ items[$0] }) else { return [start, border(of: target, near: source)] }
    guard isTree else { return EdgeRouter.routePolyline(source: start, target: end) }
    let direction = items[arrow.level].options.direction
    guard from.isGroup || to.isGroup else { return EdgeRouter.routeOrthogonal(source: start, target: end, direction: direction) }

    // The line turns between the two boxes, not inside of a group. If none of them is further down the flow, they are beside
    // each other.
    func between(_ a: (Double, Double), _ b: (Double, Double)) -> Double? {
      a.1 <= b.0 ? (a.1 + b.0) / 2 : b.1 <= a.0 ? (b.1 + a.0) / 2 : nil
    }
    let x = between((from.corner.x, from.right), (to.corner.x, to.right))
    let y = between((from.corner.y, from.bottom), (to.corner.y, to.bottom))
    let isUpright = direction.isVertical ? y != nil : x == nil
    return EdgeRouter.routeOrthogonal(
      source: start, target: end, direction: isUpright ? .topToBottom : .leftToRight, turn: isUpright ? y : x
    )
  }

  /// The place on the border of a group that is nearest to a box inside of it. The upper border has no place if the group
  /// has a title.
  private func border(of group: Int, near box: Int) -> Point {
    let (outside, inside) = (items[group], items[box]), middle = inside.middle
    var places = [
      (distance: inside.corner.x - outside.corner.x, place: Point(x: outside.corner.x, y: middle.y)),
      (distance: outside.right - inside.right, place: Point(x: outside.right, y: middle.y)),
      (distance: outside.bottom - inside.bottom, place: Point(x: middle.x, y: outside.bottom)),
    ]
    if outside.node.label == nil { places.append((inside.corner.y - outside.corner.y, Point(x: middle.x, y: outside.corner.y))) }
    return places.min { $0.distance < $1.distance }!.place
  }

  /// The part of a line between two boxes. `nil` stands for no box.
  private func part(of points: [Point], from: Int?, to: Int?) -> [Point] {
    func behind(_ box: Int?, _ points: [Point]) -> [Point] {
      guard let box, let next = points.firstIndex(where: { !items[box].holds($0) }), next > 0 else { return points }
      return [items[box].exit(from: points[next - 1], to: points[next])] + points[next...]
    }
    return behind(to, behind(from, points).reversed()).reversed()
  }

  /// The text in the middle of a line. A group covers a long part of the line, so there it is in the middle of the rest.
  private func text(of arrow: Arrow, on points: [Point]) -> PositionedLabel? {
    guard let size = arrow.edge.label else { return nil }
    let isPlain = arrow.from == arrow.source && arrow.to == arrow.target && !items[arrow.source!].isGroup && !items[arrow.target!].isGroup
    return EdgeRouter.positionLabel(along: isPlain ? points : part(of: points, from: arrow.from, to: arrow.to), labelSize: size)
  }

  // MARK: - Arrows between the same two boxes

  /// The numbers of the arrows that would lie on each other. All others are alone.
  private func bundles() -> [[Int]] {
    // An arrow to a group points to its middle. A box can stand there, with an arrow of its own.
    var pairsWithGroup: Set<Pair> = []
    for arrow in arrows {
      guard let from = arrow.from, let to = arrow.to, items[arrow.source!].isGroup || items[arrow.target!].isGroup else { continue }
      pairsWithGroup.insert(Pair(from, to))
    }
    var bundles: [[Int]] = [], places: [Pair: Int] = [:]
    for (number, arrow) in arrows.enumerated() {
      guard let source = arrow.source, let target = arrow.target else { continue }
      var pair = Pair(source, target)
      if let from = arrow.from, let to = arrow.to, pairsWithGroup.contains(Pair(from, to)) { pair = Pair(from, to) }
      if source != target, let place = places[pair] {
        bundles[place].append(number)
      } else {
        places[pair] = bundles.count
        bundles.append([number])
      }
    }
    return bundles
  }

  /// Draws lines side by side. Their texts stand beside them, on the outer side.
  private func draw(_ bundle: [Int], in edges: inout [PositionedEdge]) {
    // All of them in the direction of the first arrow
    let first = arrows[bundle[0]], count = Double(bundle.count)
    var lines = bundle.map { number -> (number: Int, isReversed: Bool, points: [Point]) in
      let isReversed = arrows[number].from != first.from
      return (number, isReversed, isReversed ? edges[number].points.reversed() : edges[number].points)
    }
    // From left to right, as they lie already
    let start = lines[0].points[0], end = lines[0].points.last!
    func place(_ points: [Point]) -> Double {
      let (a, b) = (points[0], points.last!)
      return (end.x - start.x) * (a.y + b.y) - (end.y - start.y) * (a.x + b.x)
    }
    lines.sort { (place($0.points), $0.number) < (place($1.points), $1.number) }

    let reach = bundle.map { reach(of: arrows[$0], on: edges[$0].points) }.min()!
    let distance = min(items[first.level].options.spacing.edgeSpacing, 2 * reach / (count + 1))
    for (number, line) in lines.enumerated() {
      let lane = Double(number) - (count - 1) / 2, arrow = arrows[line.number].edge, middles = edges[line.number].points
      let points = EdgeRouter.shifted(line.points, by: lane * distance)
      edges[line.number].points = line.isReversed ? points.reversed() : points
      edges[line.number].label = arrow.label.map {
        EdgeRouter.positionLabel(
          along: part(of: points, from: first.from, to: first.to), labelSize: $0,
          share: bundle.count == 2 ? 0.5 : Double(number + 1) / (count + 1), side: lane > 0 ? 1 : lane < 0 ? -1 : 0
        )
      }
      // The texts at the ends get their places when the ends are cut. Until then they show the side.
      func aside(_ size: LabelSize?, from middle: Point, over place: Point) -> PositionedLabel? {
        guard let size, lane != 0 else { return nil }
        return PositionedLabel(x: 2 * place.x - middle.x, y: 2 * place.y - middle.y, width: size.width, height: size.height)
      }
      edges[line.number].sourceLabel = aside(arrow.sourceLabel, from: middles[0], over: edges[line.number].points[0])
      edges[line.number].targetLabel = aside(arrow.targetLabel, from: middles.last!, over: edges[line.number].points.last!)
    }
  }

  /// How far from the middles of its boxes an arrow can start and end, to the side of its line.
  private func reach(of arrow: Arrow, on points: [Point]) -> Double {
    func reach(_ box: Int, from: Point, to: Point) -> Double {
      let item = items[box], middle = item.middle, side = EdgeRouter.side(from: from, to: to), far = item.size.width + item.size.height + 1
      let geometry = customGeometries[item.node.id] ?? item.node.shape.geometry
      return [far, -far].map { far in
        let outside = Point(x: middle.x + side.x * far, y: middle.y + side.y * far)
        return middle.distance(to: geometry.intersect(center: middle, size: item.size, outsidePoint: outside))
      }.min()!
    }
    // The border of a group is long enough for the arrows from its content.
    let start = arrow.from == nil ? .infinity : reach(arrow.source!, from: points[0], to: points[1])
    let end = arrow.to == nil ? .infinity : reach(arrow.target!, from: points[points.count - 2], to: points[points.count - 1])
    return min(start, end)
  }
}
