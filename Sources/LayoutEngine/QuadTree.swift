/// Barnes-Hut quadtree for O(n log n) force approximation.
struct QuadTree: Sendable {
  var centerOfMass: (x: Double, y: Double) = (0, 0)
  var totalMass: Double = 0
  var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double)
  var children: [QuadTree?] = [nil, nil, nil, nil]
  var nodeIndex: Int?
  var isLeaf: Bool { nodeIndex != nil || totalMass == 0 }

  init(bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double)) {
    self.bounds = bounds
  }

  mutating func insert(index: Int, x: Double, y: Double, depth: Int = 0) {
    if totalMass == 0 {
      nodeIndex = index
      centerOfMass = (x, y)
      totalMass = 1
      return
    }

    // Points at the same place stay together in a leaf, because no smaller square parts them.
    if depth < 50 {
      if let existingIndex = nodeIndex {
        nodeIndex = nil
        let (ex, ey) = centerOfMass
        insertIntoChild(index: existingIndex, x: ex, y: ey, depth: depth)
      }

      insertIntoChild(index: index, x: x, y: y, depth: depth)
    }

    let newMass = totalMass + 1
    centerOfMass.x = (centerOfMass.x * totalMass + x) / newMass
    centerOfMass.y = (centerOfMass.y * totalMass + y) / newMass
    totalMass = newMass
  }

  private mutating func insertIntoChild(index: Int, x: Double, y: Double, depth: Int) {
    let midX = (bounds.minX + bounds.maxX) / 2
    let midY = (bounds.minY + bounds.maxY) / 2

    let quadrant: Int
    if x <= midX {
      quadrant = y <= midY ? 0 : 2
    } else {
      quadrant = y <= midY ? 1 : 3
    }

    if children[quadrant] == nil {
      let childBounds: (Double, Double, Double, Double)
      switch quadrant {
      case 0: childBounds = (bounds.minX, bounds.minY, midX, midY)
      case 1: childBounds = (midX, bounds.minY, bounds.maxX, midY)
      case 2: childBounds = (bounds.minX, midY, midX, bounds.maxY)
      default: childBounds = (midX, midY, bounds.maxX, bounds.maxY)
      }
      children[quadrant] = QuadTree(bounds: childBounds)
    }

    children[quadrant]!.insert(index: index, x: x, y: y, depth: depth + 1)
  }

  func calculateForce(px: Double, py: Double, repulsion: Double, theta: Double = 0.8) -> (fx: Double, fy: Double) {
    let dx = centerOfMass.x - px
    let dy = centerOfMass.y - py
    let distSq = dx * dx + dy * dy

    guard distSq > 1e-10 else { return (0, 0) }

    let regionSize = bounds.maxX - bounds.minX
    let dist = distSq.squareRoot()

    if isLeaf || regionSize / dist < theta {
      let force = repulsion * totalMass / distSq
      return (-force * dx / dist, -force * dy / dist)
    }

    var fx: Double = 0, fy: Double = 0
    for child in children {
      if let child, child.totalMass > 0 {
        let (cfx, cfy) = child.calculateForce(px: px, py: py, repulsion: repulsion, theta: theta)
        fx += cfx
        fy += cfy
      }
    }
    return (fx, fy)
  }
}
