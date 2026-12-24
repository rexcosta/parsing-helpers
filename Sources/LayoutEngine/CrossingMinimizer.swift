/// Orders the vertices of each layer so that few arrows cross.
enum CrossingMinimizer {

  /// An arrow between two neighbouring layers. The shifts say where it meets a wide box: -0.5 is the left end, 0.5 the
  /// right end.
  struct Connection {
    var upper: Int
    var lower: Int
    var upperShift = 0.0
    var lowerShift = 0.0
  }

  /// Sweeps down and up over the layers, and keeps the order with the fewest crossings. An order without crossings stays
  /// as it is.
  static func minimize(
    layers: inout [[Int]],
    connections: [Connection],
    strategy: LayeredOptions.CrossingMinimizationStrategy
  ) {
    guard layers.count > 1, !connections.isEmpty else { return }
    var sorter = Sorter(layers: layers, connections: connections, strategy: strategy)
    var fewest = sorter.crossings()
    var sweepsWithoutGain = 0
    var sweep = 0
    while fewest > 0, sweepsWithoutGain < 4, sweep < 24 {
      sorter.sweep(downwards: sweep % 2 == 0, equalsKeepOrder: sweep % 4 < 2)
      let crossings = sorter.crossings()
      if crossings < fewest {
        fewest = crossings
        layers = sorter.layers
        sweepsWithoutGain = 0
      } else {
        sweepsWithoutGain += 1
      }
      sweep += 1
    }
  }
}

private struct Sorter {
  private(set) var layers: [[Int]]
  private let connections: [CrossingMinimizer.Connection]
  private let strategy: LayeredOptions.CrossingMinimizationStrategy
  /// The connections below each layer, and those above and below each vertex.
  private var gaps: [[Int]]
  private var above: [[Int]]
  private var below: [[Int]]
  /// The place of each vertex in its layer.
  private var place: [Double]

  init(layers: [[Int]], connections: [CrossingMinimizer.Connection], strategy: LayeredOptions.CrossingMinimizationStrategy) {
    self.layers = layers
    self.connections = connections
    self.strategy = strategy
    let count = (layers.joined().max() ?? -1) + 1
    var layerOf = [Int](repeating: 0, count: count)
    place = [Double](repeating: 0, count: count)
    for (number, layer) in layers.enumerated() {
      for (position, vertex) in layer.enumerated() {
        layerOf[vertex] = number
        place[vertex] = Double(position)
      }
    }
    gaps = Array(repeating: [], count: layers.count)
    above = Array(repeating: [], count: count)
    below = Array(repeating: [], count: count)
    for (number, connection) in connections.enumerated() {
      gaps[layerOf[connection.upper]].append(number)
      above[connection.lower].append(number)
      below[connection.upper].append(number)
    }
  }

  private func upperEnd(_ connection: Int) -> Double { place[connections[connection].upper] + connections[connection].upperShift }
  private func lowerEnd(_ connection: Int) -> Double { place[connections[connection].lower] + connections[connection].lowerShift }

  func crossings() -> Int {
    gaps.reduce(0) { sum, gap in
      let ends = gap.map { (upper: upperEnd($0), lower: lowerEnd($0)) }.sorted { ($0.upper, $0.lower) < ($1.upper, $1.lower) }
      return sum + Self.inversions(ends.map(\.lower))
    }
  }

  /// The number of pairs in the wrong order (merge sort).
  private static func inversions(_ values: [Double]) -> Int {
    var source = values, target = values
    var count = 0, width = 1
    while width < source.count {
      var start = 0
      while start < source.count {
        let middle = min(start + width, source.count), end = min(start + 2 * width, source.count)
        var left = start, right = middle
        for slot in start..<end {
          if left < middle, right >= end || source[left] <= source[right] {
            target[slot] = source[left]
            left += 1
          } else {
            target[slot] = source[right]
            count += middle - left
            right += 1
          }
        }
        start = end
      }
      swap(&source, &target)
      width *= 2
    }
    return count
  }

  mutating func sweep(downwards: Bool, equalsKeepOrder: Bool) {
    let order = downwards ? Array(layers.indices.dropFirst()) : layers.indices.dropLast().reversed()
    for layer in order {
      let values = layers[layer].map { vertex in
        downwards ? middle(above[vertex].map(upperEnd)) : middle(below[vertex].map(lowerEnd))
      }
      // A vertex without neighbours keeps its place, the others share the rest.
      let sorted = values.indices.filter { values[$0] != nil }.sorted { a, b in
        values[a]! != values[b]! ? values[a]! < values[b]! : (a < b) == equalsKeepOrder
      }
      var next = sorted.makeIterator()
      layers[layer] = values.indices.map { layers[layer][values[$0] == nil ? $0 : next.next()!] }
      for (position, vertex) in layers[layer].enumerated() { place[vertex] = Double(position) }
    }
  }

  private func middle(_ neighbours: [Double]) -> Double? {
    guard !neighbours.isEmpty else { return nil }
    switch strategy {
    case .barycenter: return neighbours.reduce(0, +) / Double(neighbours.count)
    case .median: return neighbours.sorted()[neighbours.count / 2]
    }
  }
}
