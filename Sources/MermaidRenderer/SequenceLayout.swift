import DiagramRenderer
import LayoutEngine
import MermaidCore

/// The places of everything in a sequence diagram. It needs no graph.
///
/// From top to bottom everything stands in the order of the text. From left to right the lifelines stand as far apart as
/// the texts between them need.
struct SequenceLayout {
  /// The free space between two things. All of these are in points.
  enum Space {
    static let betweenBoxes = 50.0
    static let betweenRows = 14.0
    /// Around a text, and between a frame and what is in it.
    static let small = 10.0
    /// Between a message and its text.
    static let aboveLine = 4.0
  }

  static let barWidth = 10.0
  static let shortestBar = 16.0
  /// The line of a message to oneself.
  static let loop = Size(width: 30, height: 20)

  struct Participant {
    var name: String
    var text: String
    var shape: NodeShape
    var size: Size
    /// The bars that are open at the moment, by their number.
    var openBars: [Int] = []
  }

  /// The time in which a participant is active.
  struct Bar {
    var participant: Int
    /// How many other bars are below it. Each one stands a bit farther to the right.
    var level: Int
    var top: Double
    var bottom = 0.0
  }

  struct Message {
    var type: SequenceArrowType
    var from: Int
    var to: Int
    var text: String
    var size: Size
    /// With `autonumber` its number, and the size of the disc that this stands in.
    var number: String?
    var disc: Size
    /// How many bars are at its start and at its end.
    var barsAtStart = 0
    var barsAtEnd = 0
    var y = 0.0
    var frame: Int?
  }

  struct Note {
    var first: Int
    var last: Int
    var text: String
    var size: Size
    /// Its left end, measured from the first lifeline, and its right end, measured from the last one.
    var left: Double
    var right: Double
    /// How far the bars of the participant on the left of it reach.
    var barsBefore: Double
    var top: Double
    var frame: Int?
  }

  struct Frame {
    /// The word in its corner. Nil for a plain area.
    var word: String?
    var parent: Int?
    var top: Double
    var bottom = 0.0
    /// The text of the frame and those of its further branches, with the places of their upper ends.
    var texts: [(text: String, size: Size, top: Double)] = []
    /// The lines between the branches.
    var lines: [Double] = []
  }

  let style: DiagramStyle
  /// The title above the picture. Empty if there is none.
  let title: String
  private(set) var participants: [Participant]
  private(set) var bars: [Bar] = []
  private(set) var messages: [Message] = []
  private(set) var notes: [Note] = []
  private(set) var frames: [Frame] = []
  /// Where the lifelines end.
  private(set) var bottom = 0.0

  private var numbers: [String: Int] = [:]
  /// With `autonumber`: whether messages show their number, that of the next one, and how much larger each further one is.
  private var showsNumbers = false
  private var nextNumber = 1
  private var numberStep = 1
  private var openFrames: [Int] = []
  /// Where the last thing ends.
  private var y = 0.0
  /// Where the last message ends, if nothing else came after it. An activation that follows belongs to it.
  private var endOfMessage: Double?

  /// The lifelines begin at 0.
  init(_ diagram: SequenceDiagram, style: DiagramStyle) {
    self.style = style
    title = LabelText.plain(diagram.title ?? diagram.frontmatter?.title ?? "")
    participants = diagram.participants.map { participant in
      let text = LabelText.plain(participant.alias ?? participant.name)
      let shape = participant.participantType == .actor ? NodeShape.person : .rectangle
      let size = shape.size(around: TextSize.of(text, fontSize: style.nodeFontSize), fontSize: style.nodeFontSize)
      return Participant(name: participant.name, text: text, shape: shape, size: size)
    }
    for (number, participant) in participants.enumerated() { numbers[participant.name] = number }
    // All boxes are as high as the highest one.
    let height = participants.map { $0.shape == .rectangle ? $0.size.height : 0 }.max() ?? 0
    for number in participants.indices where participants[number].shape == .rectangle { participants[number].size.height = height }

    for step in SequenceStep.all(of: diagram) {
      switch step {
      case .message(let message): add(message)
      case .note(let note): add(note)
      case .activation(let activation): add(activation)
      case .autonumber(let autonumber): add(autonumber)
      case .frame(let block): beginFrame(block)
      case .branch(let block): beginBranch(block)
      case .end: endFrame()
      }
    }
    for number in participants.indices {
      while !participants[number].openBars.isEmpty { closeBar(of: number) }
    }
    bottom = y + Space.betweenRows
  }

  // MARK: - From top to bottom

  private mutating func add(_ message: SequenceMessage) {
    guard let from = numbers[message.from], let to = numbers[message.to] else { return }
    let text = LabelText.plain(message.text), number = showsNumbers ? String(nextNumber) : nil
    nextNumber &+= numberStep
    var line = Message(
      type: message.arrowType, from: from, to: to, text: text, size: TextSize.of(text, fontSize: style.edgeFontSize), number: number,
      disc: number.map { Self.disc($0, fontSize: style.nodeFontSize) } ?? Size(width: 0, height: 0), frame: openFrames.last
    )
    y += Space.betweenRows
    let halfDisc = line.disc.height / 2
    if from == to {
      // The text stands beside the loop.
      let overhang = (line.size.height - Self.loop.height) / 2
      line.y = y + max(halfDisc, overhang)
      endOfMessage = line.y + Self.loop.height
      y = line.y + Self.loop.height + max(0, overhang)
    } else {
      y += max(halfDisc, text.isEmpty ? 0 : line.size.height + Space.aboveLine)
      line.y = y
      endOfMessage = y
    }
    line.barsAtStart = participants[from].openBars.count
    if message.activateTarget { openBar(of: to) }
    if message.deactivateSource { closeBar(of: from, at: line.y) }
    line.barsAtEnd = participants[to].openBars.count
    messages.append(line)
  }

  private mutating func add(_ autonumber: MermaidAutonumber) {
    showsNumbers = autonumber.isEnabled
    guard let start = autonumber.start else { return }
    nextNumber = start
    numberStep = autonumber.step ?? 1
  }

  private mutating func add(_ note: SequenceNote) {
    let places = note.participants.compactMap { numbers[$0] }
    guard let first = places.min(), let last = places.max() else { return }
    let text = LabelText.plain(note.text)
    let size = NodeShape.rectangle.size(around: TextSize.of(text, fontSize: style.nodeFontSize), fontSize: style.nodeFontSize)
    // Over one participant, a note needs half of its room on each side.
    let half = first == last ? size.width / 2 : 0
    let barsLeft = Self.left(of: participants[first].openBars.count), barsRight = Self.right(of: participants[last].openBars.count)
    let (left, right) = switch note.position {
    case .rightOf: (barsRight + Space.small, barsRight + Space.small + size.width)
    case .leftOf: (-barsLeft - Space.small - size.width, -barsLeft - Space.small)
    case .over: (-max(half, Space.small), max(half, Space.small, barsRight + Space.small / 2)) // It does not end inside of the bars.
    }
    y += Space.betweenRows
    notes.append(Note(
      first: first, last: last, text: text, size: size, left: left, right: right,
      barsBefore: first > 0 ? Self.right(of: participants[first - 1].openBars.count) : 0, top: y, frame: openFrames.last
    ))
    y += size.height
    endOfMessage = nil
  }

  private mutating func add(_ activation: ActivationSpan) {
    guard let number = numbers[activation.participant] else { return }
    guard activation.isStart else { return closeBar(of: number) }
    openBar(of: number)
    // Right behind a message, the bar begins at its line.
    guard endOfMessage != nil, let last = messages.indices.last else { return }
    let bars = participants[number].openBars.count
    if messages[last].to == number {
      messages[last].barsAtEnd = max(messages[last].barsAtEnd, bars)
    } else if messages[last].from == number {
      messages[last].barsAtStart = max(messages[last].barsAtStart, bars)
    }
  }

  private mutating func openBar(of number: Int) {
    bars.append(Bar(participant: number, level: participants[number].openBars.count, top: endOfMessage ?? y))
    participants[number].openBars.append(bars.count - 1)
  }

  private mutating func closeBar(of number: Int, at place: Double? = nil) {
    guard let bar = participants[number].openBars.popLast() else { return }
    let end = endOfMessage ?? y
    bars[bar].bottom = max(place ?? end, bars[bar].top + Self.shortestBar)
    // Behind a bar that ends at once, nothing belongs to the message any more.
    guard bars[bar].bottom > end else { return }
    y = max(y, bars[bar].bottom)
    endOfMessage = nil
  }

  private mutating func beginFrame(_ block: SequenceBlock) {
    y += Space.betweenRows
    let word = block.kind == .rect ? nil : block.kind.rawValue
    frames.append(Frame(word: word, parent: openFrames.last, top: y))
    openFrames.append(frames.count - 1)
    endOfMessage = nil
    guard let word else { return }
    let height = Self.tab(word, fontSize: style.nodeFontSize).height
    addText(of: block, height: height)
  }

  private mutating func beginBranch(_ block: SequenceBlock) {
    guard let frame = openFrames.last else { return }
    y += Space.betweenRows
    frames[frame].lines.append(y)
    y += Space.aboveLine
    endOfMessage = nil
    addText(of: block, height: 0)
  }

  /// - Parameter height: how high the row is at least
  private mutating func addText(of block: SequenceBlock, height: Double) {
    let label = LabelText.plain(block.label ?? ""), text = label.isEmpty ? "" : "[\(label)]"
    let size = TextSize.of(text, fontSize: style.nodeFontSize), height = max(height, size.height)
    if let frame = openFrames.last { frames[frame].texts.append((text, size, y + (height - size.height) / 2)) }
    y += height
  }

  private mutating func endFrame() {
    guard let frame = openFrames.popLast() else { return }
    y += Space.betweenRows
    frames[frame].bottom = y
    endOfMessage = nil
  }

  /// The size of the word in the corner of a frame.
  static func tab(_ word: String, fontSize: Double) -> Size {
    let size = TextSize.of(word, fontSize: fontSize)
    return Size(width: size.width + 2 * Space.small, height: size.height + Space.aboveLine)
  }

  /// The size of the disc around the number of a message. A long number makes it wider.
  private static func disc(_ number: String, fontSize: Double) -> Size {
    let size = TextSize.of(number, fontSize: fontSize)
    return Size(width: max(size.height, size.width + 2 * Space.aboveLine), height: size.height)
  }

  // MARK: - From left to right

  /// How far bars reach to the right and to the left of their lifeline.
  static func right(of bars: Int) -> Double { barWidth / 2 * Double(bars) }
  static func left(of bars: Int) -> Double { bars > 0 ? barWidth / 2 : 0 }

  /// The places of the lifelines, as near to each other as the texts between them allow. The first one is at 0.
  func lifelines() -> [Double] {
    struct Pair: Hashable { var left: Int, right: Int }
    var distances: [Pair: Double] = [:]
    func keep(_ left: Int, _ right: Int, apart distance: Double) {
      guard left >= 0, right < participants.count else { return }
      distances[Pair(left: left, right: right), default: 0] = max(distance, distances[Pair(left: left, right: right)] ?? 0)
    }
    for (number, participant) in participants.enumerated().dropFirst() {
      keep(number - 1, number, apart: (participants[number - 1].size.width + participant.size.width) / 2 + Space.betweenBoxes)
    }
    for message in messages {
      if message.from == message.to {
        let room = max(message.barsAtStart, message.barsAtEnd)
        keep(message.from, message.from + 1, apart: Self.right(of: room) + loopWidth(of: message) + message.size.width + 3 * Space.small)
      } else {
        let isToTheRight = message.from < message.to
        let bars = isToTheRight ? (message.barsAtStart, message.barsAtEnd) : (message.barsAtEnd, message.barsAtStart)
        keep(
          min(message.from, message.to), max(message.from, message.to),
          apart: Self.right(of: bars.0) + Self.left(of: bars.1)
            + max(message.size.width + 2 * max(Space.small, message.disc.width / 2 + Space.aboveLine), shortestLine(of: message))
        )
      }
    }
    for note in notes {
      keep(note.first - 1, note.first, apart: note.barsBefore + Space.small - note.left)
      keep(note.last, note.last + 1, apart: note.right + Space.small)
      if note.first < note.last { keep(note.first, note.last, apart: note.size.width + note.left - note.right) }
    }

    // For each lifeline the others that it keeps away from, on both sides
    var before: [[(other: Int, distance: Double)]] = Array(repeating: [], count: participants.count), behind = before
    for (pair, distance) in distances {
      before[pair.right].append((pair.left, distance))
      behind[pair.left].append((pair.right, distance))
    }
    var places = [Double](repeating: 0, count: participants.count)
    func leftmost(_ number: Int) -> Double { before[number].reduce(0) { max($0, places[$1.other] + $1.distance) } }
    func rightmost(_ number: Int) -> Double { behind[number].reduce(places[places.count - 1]) { min($0, places[$1.other] - $1.distance) } }
    // As far left as they can stand, and as far right. In the middle between both, those that hold each other are in the
    // middle too.
    for number in places.indices { places[number] = leftmost(number) }
    let left = places
    for number in places.indices.reversed() { places[number] = rightmost(number) }
    for number in places.indices { places[number] = (left[number] + places[number]) / 2 }
    // Then each one goes to the middle of the free space around it, if the others allow it. After some rounds they stand evenly.
    for _ in 0..<50 {
      for number in places.indices.dropFirst().dropLast() {
        let start = places[number - 1] + participants[number - 1].size.width / 2, end = places[number + 1] - participants[number + 1].size.width / 2
        places[number] = min(max((start + end) / 2, leftmost(number)), rightmost(number))
      }
    }
    return places
  }

  /// The room for the number and the heads of a message, and for some line that stays to be seen.
  func shortestLine(of message: Message) -> Double { message.disc.width / 2 + 3 * style.arrowSize }

  func loopWidth(of message: Message) -> Double {
    max(Self.loop.width, shortestLine(of: message))
  }
}
