import Foundation

/// Multi-root tree layout using Reingold-Tilford style positioning.
enum MRTreeAlgorithm {

  static func layout(_ graph: LayoutGraph) -> LayoutResult {
    guard !graph.nodes.isEmpty else {
      return LayoutResult(nodes: [], edges: [], size: Size(width: 0, height: 0))
    }

    let opts = graph.options.mrtreeOptions ?? .default
    let direction = graph.options.direction
    let spacing = graph.options.spacing
    let isVertical = direction == .topToBottom || direction == .bottomToTop
    let isReversed = direction == .bottomToTop || direction == .rightToLeft

    let nodeIDs = graph.nodes.map(\.id)
    let nodeMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })

    var children: [String: [String]] = [:]
    var hasParent: Set<String> = []
    for edge in graph.edges {
      children[edge.source, default: []].append(edge.target)
      hasParent.insert(edge.target)
    }

    let roots = nodeIDs.filter { !hasParent.contains($0) }

    var positions: [String: Point] = [:]
    var treeOffset: Double = 0

    for root in roots {
      var subtreeExtent: [String: Double] = [:]

      func computeExtent(_ nodeID: String, depth: Int) -> Double {
        if let maxLevel = opts.treeLevel, depth >= maxLevel {
          let node = nodeMap[nodeID]!
          let extent = isVertical ? node.width : node.height
          subtreeExtent[nodeID] = extent
          return extent
        }

        let childIDs = children[nodeID] ?? []
        if childIDs.isEmpty {
          let node = nodeMap[nodeID]!
          let extent = isVertical ? node.width : node.height
          subtreeExtent[nodeID] = extent
          return extent
        }

        var totalExtent: Double = 0
        for (i, childID) in childIDs.enumerated() {
          totalExtent += computeExtent(childID, depth: depth + 1)
          if i > 0 { totalExtent += spacing.nodeSpacing }
        }

        let node = nodeMap[nodeID]!
        let nodeExtent = isVertical ? node.width : node.height
        let extent = max(totalExtent, nodeExtent)
        subtreeExtent[nodeID] = extent
        return extent
      }

      let treeExtent = computeExtent(root, depth: 0)

      func position(_ nodeID: String, primaryOffset: Double, secondaryStart: Double, depth: Int) {
        let node = nodeMap[nodeID]!
        let extent = subtreeExtent[nodeID] ?? 0
        let nodeSize = isVertical ? node.width : node.height
        let nodeCenter = secondaryStart + extent / 2 - nodeSize / 2

        if isVertical {
          positions[nodeID] = Point(x: nodeCenter, y: primaryOffset)
        } else {
          positions[nodeID] = Point(x: primaryOffset, y: nodeCenter)
        }

        let childIDs = children[nodeID] ?? []
        if let maxLevel = opts.treeLevel, depth >= maxLevel { return }

        let childPrimary = primaryOffset + (isVertical ? node.height : node.width) + spacing.rankSpacing

        let totalChildExtent = childIDs.enumerated().reduce(0.0) { acc, pair in
          acc + (subtreeExtent[pair.element] ?? 0) + (pair.offset > 0 ? spacing.nodeSpacing : 0)
        }
        var childSecondary = secondaryStart + (extent - totalChildExtent) / 2

        for childID in childIDs {
          let childExtent = subtreeExtent[childID] ?? 0
          position(childID, primaryOffset: childPrimary, secondaryStart: childSecondary, depth: depth + 1)
          childSecondary += childExtent + spacing.nodeSpacing
        }
      }

      position(root, primaryOffset: 0, secondaryStart: treeOffset, depth: 0)
      treeOffset += treeExtent + spacing.nodeSpacing * 2
    }

    if isReversed {
      let maxPrimary = positions.values.map({ isVertical ? $0.y : $0.x }).max() ?? 0
      let maxNodePrimary = nodeIDs.compactMap { nodeMap[$0] }.map({ isVertical ? $0.height : $0.width }).max() ?? 0
      for (id, pos) in positions {
        let node = nodeMap[id]!
        if isVertical {
          positions[id] = Point(x: pos.x, y: maxPrimary + maxNodePrimary - pos.y - node.height)
        } else {
          positions[id] = Point(x: maxPrimary + maxNodePrimary - pos.x - node.width, y: pos.y)
        }
      }
    }

    let minX = positions.values.map(\.x).min() ?? 0
    let minY = positions.values.map(\.y).min() ?? 0
    for (id, pos) in positions {
      positions[id] = Point(x: pos.x - minX, y: pos.y - minY)
    }

    let positionedNodes = graph.nodes.map { node -> PositionedNode in
      let pos = positions[node.id] ?? Point(x: 0, y: 0)
      return PositionedNode(id: node.id, x: pos.x, y: pos.y, width: node.width, height: node.height, shape: node.shape, children: [])
    }

    let posMap = Dictionary(uniqueKeysWithValues: positionedNodes.map { ($0.id, $0) })
    let positionedEdges = graph.edges.map { edge -> PositionedEdge in
      let src = posMap[edge.source]
      let tgt = posMap[edge.target]
      let points: [Point]
      if let src, let tgt {
        let srcCenter = Point(x: src.x + src.width / 2, y: src.y + src.height / 2)
        let tgtCenter = Point(x: tgt.x + tgt.width / 2, y: tgt.y + tgt.height / 2)
        points = EdgeRouter.routeOrthogonal(source: srcCenter, target: tgtCenter, direction: direction)
      } else {
        points = []
      }
      let label = edge.label.map { EdgeRouter.positionLabel(along: points, labelSize: $0) }
      return PositionedEdge(id: edge.id, source: edge.source, target: edge.target, points: points, label: label)
    }

    let maxX = positionedNodes.map { $0.x + $0.width }.max() ?? 0
    let maxY = positionedNodes.map { $0.y + $0.height }.max() ?? 0

    return LayoutResult(nodes: positionedNodes, edges: positionedEdges, size: Size(width: maxX, height: maxY))
  }
}
