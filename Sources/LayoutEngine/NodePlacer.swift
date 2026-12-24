/// Phase 4 of the layered algorithm: assign x/y coordinates to nodes.
enum NodePlacer {

  static func place(
    layers: [[String]],
    sizes: [String: Size],
    edges: [InternalEdge],
    direction: LayoutFlowDirection,
    spacing: SpacingOptions,
    strategy: LayeredOptions.NodePlacementStrategy
  ) -> [String: Point] {
    switch strategy {
    case .brandesKoepf:
      return placeBrandesKoepf(layers: layers, sizes: sizes, edges: edges, direction: direction, spacing: spacing)
    case .simple, .linearSegments, .networkSimplex:
      return placeSimple(layers: layers, sizes: sizes, direction: direction, spacing: spacing)
    }
  }

  private static func placeSimple(
    layers: [[String]],
    sizes: [String: Size],
    direction: LayoutFlowDirection,
    spacing: SpacingOptions
  ) -> [String: Point] {
    let isVertical = direction == .topToBottom || direction == .bottomToTop
    let isReversed = direction == .bottomToTop || direction == .rightToLeft

    var positions: [String: Point] = [:]
    var layerOffsets: [Double] = []
    var primaryOffset: Double = 0

    for layer in layers {
      layerOffsets.append(primaryOffset)
      let maxPrimary = layer.map { nodeID -> Double in
        let size = sizes[nodeID] ?? Size(width: 0, height: 0)
        return isVertical ? size.height : size.width
      }.max() ?? 0
      primaryOffset += maxPrimary + spacing.rankSpacing
    }

    for (layerIndex, layer) in layers.enumerated() {
      var totalSecondary: Double = 0
      for (i, nodeID) in layer.enumerated() {
        let size = sizes[nodeID] ?? Size(width: 0, height: 0)
        totalSecondary += isVertical ? size.width : size.height
        if i > 0 { totalSecondary += spacing.nodeSpacing }
      }

      var secondaryOffset = -totalSecondary / 2

      for nodeID in layer {
        let size = sizes[nodeID] ?? Size(width: 0, height: 0)
        let primary = isReversed
        ? (primaryOffset - spacing.rankSpacing - layerOffsets[layerIndex] - (isVertical ? size.height : size.width))
        : layerOffsets[layerIndex]

        if isVertical {
          positions[nodeID] = Point(x: secondaryOffset, y: primary)
          secondaryOffset += size.width + spacing.nodeSpacing
        } else {
          positions[nodeID] = Point(x: primary, y: secondaryOffset)
          secondaryOffset += size.height + spacing.nodeSpacing
        }
      }
    }

    let minX = positions.values.map(\.x).min() ?? 0
    let minY = positions.values.map(\.y).min() ?? 0
    for (id, pos) in positions {
      positions[id] = Point(x: pos.x - minX, y: pos.y - minY)
    }

    return positions
  }

  private static func placeBrandesKoepf(
    layers: [[String]],
    sizes: [String: Size],
    edges: [InternalEdge],
    direction: LayoutFlowDirection,
    spacing: SpacingOptions
  ) -> [String: Point] {
    var positions = placeSimple(layers: layers, sizes: sizes, direction: direction, spacing: spacing)
    let isVertical = direction == .topToBottom || direction == .bottomToTop

    var successors: [String: [String]] = [:]
    for edge in edges { successors[edge.source, default: []].append(edge.target) }

    for _ in 0..<3 {
      for layer in layers {
        for nodeID in layer {
          let nbrs = (successors[nodeID] ?? []).compactMap { positions[$0] }
          if nbrs.isEmpty { continue }

          let currentPos = positions[nodeID]!
          let medianSecondary: Double
          if isVertical {
            let sorted = nbrs.map(\.x).sorted()
            medianSecondary = sorted[sorted.count / 2]
          } else {
            let sorted = nbrs.map(\.y).sorted()
            medianSecondary = sorted[sorted.count / 2]
          }

          let nodeSize = sizes[nodeID] ?? Size(width: 0, height: 0)
          let halfSize = isVertical ? nodeSize.width / 2 : nodeSize.height / 2

          if isVertical {
            positions[nodeID] = Point(x: medianSecondary - halfSize, y: currentPos.y)
          } else {
            positions[nodeID] = Point(x: currentPos.x, y: medianSecondary - halfSize)
          }
        }
      }
    }

    let minX = positions.values.map(\.x).min() ?? 0
    let minY = positions.values.map(\.y).min() ?? 0
    for (id, pos) in positions {
      positions[id] = Point(x: pos.x - minX, y: pos.y - minY)
    }

    return positions
  }
}
