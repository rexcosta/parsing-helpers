/// Puts the horizontal parts of the lines between two rows on tracks, the first track at the top.
///
/// Lines that start at the same place, or end at the same place, share a track. Lines that would touch each other get
/// different tracks, in the order with few crossings.
struct TrackAssigner {

  /// The end of a line: where it meets a vertex.
  struct End: Hashable {
    var vertex: Int
    var across: Double
  }

  /// A line that goes down from its upper end, along a track, and down to its lower end.
  struct Wire {
    /// The segment that it belongs to, or a half of it.
    var segment: Int
    var link: LayeredLevel.Link
    var upper: End
    var lower: End
    /// Whether this is the second part of a segment that uses two tracks.
    var isSecondHalf = false
  }

  /// Two lines that lie on each other: the lower part of one, and the upper part of the other.
  struct Conflict {
    var lowerPartOf: Int
    var upperPartOf: Int
  }

  /// Upper and lower ends that are closer than this are on one line.
  static let nearness = 1.0

  /// The track of each wire.
  private(set) var tracks: [Int] = []
  private(set) var count = 0
  private(set) var conflicts: [Conflict] = []

  /// Wires with one track.
  private struct Net {
    var wires: [Int]
    var uppers: [Double]
    var lowers: [Double]
    var low: Double
    var high: Double
  }

  private let wires: [Wire]
  private var nets: [Net] = []

  init(_ wires: [Wire], spacing: Double) {
    self.wires = wires
    tracks = Array(repeating: 0, count: wires.count)
    makeNets()
    assign(spacing: spacing)
  }

  private mutating func makeNets() {
    struct Key: Hashable {
      var end: End
      var isUpper: Bool
    }
    var sharing: [Key: Int] = [:]
    for wire in wires {
      sharing[Key(end: wire.upper, isUpper: true), default: 0] += 1
      sharing[Key(end: wire.lower, isUpper: false), default: 0] += 1
    }
    var members: [Key: Int] = [:]
    var groups: [[Int]] = []
    for (number, wire) in wires.enumerated() {
      let upper = Key(end: wire.upper, isUpper: true), lower = Key(end: wire.lower, isUpper: false)
      let key = sharing[upper]! >= sharing[lower]! ? upper : lower
      if let group = members[key] {
        groups[group].append(number)
      } else {
        members[key] = groups.count
        groups.append([number])
      }
    }
    nets = groups.map { group in
      let uppers = Set(group.map { wires[$0].upper.across }).sorted()
      let lowers = Set(group.map { wires[$0].lower.across }).sorted()
      return Net(
        wires: group, uppers: uppers, lowers: lowers,
        low: min(uppers.first!, lowers.first!), high: max(uppers.last!, lowers.last!)
      )
    }
  }

  /// How many lines cross if one net is above another.
  private func crossings(above a: Net, below b: Net) -> Int {
    a.lowers.count { b.low < $0 && $0 < b.high } + b.uppers.count { a.low < $0 && $0 < a.high }
  }

  /// Lines that lie on each other if one net is above another.
  private func conflicts(above a: Net, below b: Net) -> [Conflict] {
    guard a.lowers.contains(where: { x in b.uppers.contains { abs($0 - x) < Self.nearness } }) else { return [] }
    return a.wires.flatMap { first in
      b.wires.filter { second in
        abs(wires[first].lower.across - wires[second].upper.across) < Self.nearness
          && !wires[first].link.mayShareLine(with: wires[second].link)
      }.map { Conflict(lowerPartOf: first, upperPartOf: $0) }
    }
  }

  /// Whether one net holds the second half of a wire, and the other one the first half.
  private func isUpsideDown(above a: Net, below b: Net) -> Bool {
    a.wires.contains { first in
      wires[first].isSecondHalf
        && b.wires.contains { wires[$0].segment == wires[first].segment && !wires[$0].isSecondHalf }
    }
  }

  private mutating func assign(spacing: Double) {
    let size = nets.count
    var isRelated = [Bool](repeating: false, count: size * size)
    /// What must not be: the first net above the second one.
    var isForbidden = isRelated
    /// How much better it is to have the first net above the second one.
    var gain = [Int](repeating: 0, count: size * size)
    for a in 0..<size {
      for b in 0..<size where a != b && nets[a].low < nets[b].high + spacing / 2 && nets[b].low < nets[a].high + spacing / 2 {
        isRelated[a * size + b] = true
        isForbidden[a * size + b] = !conflicts(above: nets[a], below: nets[b]).isEmpty || isUpsideDown(above: nets[a], below: nets[b])
        let crossings = crossings(above: nets[a], below: nets[b])
        gain[a * size + b] -= crossings
        gain[b * size + a] += crossings
      }
    }

    // From the top to the bottom, always the net that gains most. First those that nothing else must be above of.
    var obstacles = (0..<size).map { net in (0..<size).count { isForbidden[net * size + $0] } }
    var pull = (0..<size).map { net in gain[(net * size)..<((net + 1) * size)].reduce(0, +) }
    var open = Array(0..<size)
    var order: [Int] = []
    var track = [Int](repeating: 0, count: size)
    while !open.isEmpty {
      let place = open.indices.min { (obstacles[open[$0]], -pull[open[$0]]) < (obstacles[open[$1]], -pull[open[$1]]) }!
      let net = open.remove(at: place)
      for other in order where isRelated[other * size + net] {
        track[net] = max(track[net], track[other] + 1)
        conflicts += conflicts(above: nets[other], below: nets[net])
      }
      for other in open {
        if isForbidden[other * size + net] { obstacles[other] -= 1 }
        pull[other] -= gain[other * size + net]
      }
      order.append(net)
      for wire in nets[net].wires { tracks[wire] = track[net] }
    }
    count = (track.max() ?? -1) + 1
  }
}
