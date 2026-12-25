import DiagramRenderer
import Foundation
import LayoutEngine
import MermaidCore
import ParserCore
import SwiftUI

extension SequenceLayout {
  /// The picture. Without a participant there is no layout.
  func drawing(diagnostics: DiagnosticCollection) -> MermaidDrawing {
    var drawing = MermaidDrawing(layout: nil, style: style, diagnostics: diagnostics)
    guard !participants.isEmpty else { return drawing }
    var parts = SequenceParts(layout: self, drawing: drawing)
    parts.addAll()
    drawing = parts.drawing

    let margin = 8.0, titleSize = TextSize.of(title, fontSize: style.nodeFontSize)
    let extent = parts.extent, width = max(extent.width, titleSize.width) + 2 * margin
    let top = margin + (title.isEmpty ? 0 : titleSize.height + margin)
    drawing.layout = LayoutResult(
      nodes: parts.nodes, edges: parts.lifelines + parts.lines + parts.messages, size: Size(width: width, height: top + extent.height + margin)
    ).moved(by: Point(x: (width - extent.width) / 2 - extent.minX, y: top - extent.minY))
    drawing.addTitle(title, size: titleSize, top: margin, id: "\ntitle")
    return drawing
  }
}

/// The boxes and lines of a sequence diagram, and how they look.
///
/// The ids of what has no name in the text begin with a line break. No name in a sequence diagram can do that.
private struct SequenceParts {
  let layout: SequenceLayout
  var drawing: MermaidDrawing
  private(set) var nodes: [PositionedNode] = []
  /// Behind the messages, and between the branches of frames.
  private(set) var lifelines: [PositionedEdge] = []
  private(set) var lines: [PositionedEdge] = []
  private(set) var messages: [PositionedEdge] = []
  /// Everything together.
  private(set) var extent = CGRect.null

  /// Where the lifelines are.
  private let places: [Double]
  /// The left and the right end of what stands in each frame.
  private var contents: [Int: ClosedRange<Double>] = [:]
  /// Where something else hides a lifeline.
  private var covered: [[ClosedRange<Double>]]

  private typealias Space = SequenceLayout.Space
  private var style: DiagramStyle { layout.style }

  init(layout: SequenceLayout, drawing: MermaidDrawing) {
    self.layout = layout
    self.drawing = drawing
    places = layout.lifelines()
    covered = Array(repeating: [], count: places.count)
  }

  mutating func addAll() {
    addParticipants()
    addNotes()
    addMessages()
    addFrames()
    addBars()
    addLifelines()
  }

  private mutating func addBox(
    _ id: String, _ frame: CGRect, shape: NodeShape = .rectangle, text: String = "", look: NodeStyleOverride? = nil
  ) {
    nodes.append(PositionedNode(
      id: id, x: frame.minX, y: frame.minY, width: frame.width, height: frame.height, shape: shape, children: []
    ))
    extent = extent.union(frame)
    if !text.isEmpty { drawing.nodeLabels[id] = text }
    if let look { drawing.style.nodeStyles[id] = look }
  }

  // MARK: - Boxes

  private mutating func addParticipants() {
    for (isBelow, top) in [(false, 0.0), (true, layout.bottom)] {
      for (participant, place) in zip(layout.participants, places) {
        let size = participant.size, id = isBelow ? below(participant) : participant.name
        addBox(
          id, CGRect(x: place - size.width / 2, y: isBelow ? top : top - size.height, width: size.width, height: size.height),
          shape: participant.shape, text: participant.text, look: style.nodeStyles[participant.name]
        )
      }
    }
  }

  private func below(_ participant: SequenceLayout.Participant) -> String { "\nbelow \(participant.name)" }

  private mutating func addNotes() {
    let look = NodeStyleOverride(fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor)
    for (number, note) in layout.notes.enumerated() {
      let left = places[note.first] + note.left, right = places[note.last] + note.right
      for lifeline in note.first...note.last where left < places[lifeline] && places[lifeline] < right {
        covered[lifeline].append(note.top...(note.top + note.size.height))
      }
      addBox("\nnote \(number)", CGRect(x: left, y: note.top, width: right - left, height: note.size.height), text: note.text, look: look)
      widen(note.frame, to: left...right)
    }
  }

  private mutating func addBars() {
    let look = NodeStyleOverride(strokeColor: style.edgeStrokeColor, strokeWidth: style.groupStrokeWidth, isBehindLines: true)
    for (number, bar) in layout.bars.enumerated() {
      let left = places[bar.participant] + SequenceLayout.barWidth * (Double(bar.level) - 1) / 2
      let id = "\nbar \(number) \(layout.participants[bar.participant].name)"
      addBox(id, CGRect(x: left, y: bar.top, width: SequenceLayout.barWidth, height: bar.bottom - bar.top), look: look)
      covered[bar.participant].append(bar.top...bar.bottom)
    }
  }

  // MARK: - Frames

  /// Makes a frame wide enough for something in it.
  private mutating func widen(_ frame: Int?, to range: ClosedRange<Double>) {
    guard let frame else { return }
    let old = contents[frame] ?? range
    contents[frame] = min(old.lowerBound, range.lowerBound)...max(old.upperBound, range.upperBound)
  }

  private mutating func addFrames() {
    let frames = layout.frames, tabs = frames.map { frame in
      frame.word.map { SequenceLayout.tab($0, fontSize: style.nodeFontSize) } ?? Size(width: 0, height: 0)
    }
    // The first text stands beside the word. The others stand clear of the first lifeline and a bar there.
    func start(of text: Int, _ tab: Size) -> Double { text == 0 ? tab.width + Space.small : 2 * Space.small + SequenceLayout.barWidth / 2 }
    // The inner ones first. They come behind the one around them.
    var ranges: [ClosedRange<Double>] = []
    for (frame, (number, tab)) in zip(frames, tabs.enumerated()).reversed() {
      // An empty frame is as wide as the whole diagram.
      let content = contents[number] ?? places[0]...places[places.count - 1], left = content.lowerBound - Space.small
      var right = content.upperBound + Space.small
      for (place, text) in frame.texts.enumerated() { right = max(right, left + start(of: place, tab) + text.size.width + Space.small) }
      ranges.append(left...right)
      widen(frame.parent, to: left...right)
    }
    ranges.reverse()

    let area = NodeStyleOverride(fillColor: style.groupFillColor, strokeColor: .clear, isBehindLines: true)
    let border = NodeStyleOverride(
      fillColor: .clear, strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth, strokePattern: style.groupStrokePattern,
      isBehindLines: true
    )
    let corner = NodeStyleOverride(fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth)
    let plain = NodeStyleOverride(fillColor: style.edgeLabelBackground, strokeColor: .clear, fontColor: style.edgeFontColor)
    let dashes = EdgeStyleOverride(
      strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth, arrowStyle: ArrowStyle.none, strokePattern: .dashed()
    )
    for (number, frame) in frames.enumerated() {
      let id = "\nframe \(number)", left = ranges[number].lowerBound, right = ranges[number].upperBound
      addBox(id, CGRect(x: left, y: frame.top, width: right - left, height: frame.bottom - frame.top), look: frame.word == nil ? area : border)
      for (place, y) in frame.lines.enumerated() {
        let line = "\nbranch \(number) \(place)"
        lines.append(PositionedEdge(id: line, source: id, target: id, points: [Point(x: left, y: y), Point(x: right, y: y)], label: nil))
        drawing.style.edgeStyles[line] = dashes
      }
      if let word = frame.word {
        addBox("\ntab \(number)", CGRect(x: left, y: frame.top, width: tabs[number].width, height: tabs[number].height), text: word, look: corner)
      }
      for (place, text) in frame.texts.enumerated() where !text.text.isEmpty {
        let frame = CGRect(x: left + start(of: place, tabs[number]), y: text.top, width: text.size.width, height: text.size.height)
        addBox("\ntext \(number) \(place)", frame, text: text.text, look: plain)
      }
    }
  }

  // MARK: - Lines

  private mutating func addMessages() {
    let numberLook = NodeStyleOverride(strokeColor: style.edgeStrokeColor, strokeWidth: style.groupStrokeWidth)
    for (number, message) in layout.messages.enumerated() {
      let id = String(number), isLoop = message.from == message.to
      let start = places[message.from], end = places[message.to], way = start <= end ? 1.0 : -1.0
      // The line ends at the sides of the bars.
      var from = start - SequenceLayout.left(of: message.barsAtStart), to = end + SequenceLayout.right(of: message.barsAtEnd)
      if start <= end { from = start + SequenceLayout.right(of: message.barsAtStart) }
      if start < end { to = end - SequenceLayout.left(of: message.barsAtEnd) }

      var points = [Point(x: from, y: message.y), Point(x: to, y: message.y)]
      var middle = Point(x: (from + to) / 2, y: message.y - Space.aboveLine - message.size.height / 2)
      if isLoop {
        let far = max(from, to) + layout.loopWidth(of: message), bottom = message.y + SequenceLayout.loop.height
        points = [points[0], Point(x: far, y: message.y), Point(x: far, y: bottom), Point(x: to, y: bottom)]
        middle = Point(x: far + Space.small + message.size.width / 2, y: (message.y + bottom) / 2)
        widen(message.frame, to: start...(far + Space.small + message.size.width))
      }
      widen(message.frame, to: min(start - SequenceLayout.left(of: message.barsAtStart), end - SequenceLayout.left(of: message.barsAtEnd))
        ... max(start + SequenceLayout.right(of: message.barsAtStart), end + SequenceLayout.right(of: message.barsAtEnd)))

      var line = PositionedEdge(
        id: id, source: layout.participants[message.from].name, target: layout.participants[message.to].name, points: points, label: nil
      )
      if !message.text.isEmpty {
        line.label = PositionedLabel(x: middle.x, y: middle.y, width: message.size.width, height: message.size.height)
        drawing.edgeLabels[id] = message.text
      }
      let look = look(of: message.type)
      if let number = message.number {
        let size = message.disc, disc = CGRect(x: from - size.width / 2, y: message.y - size.height / 2, width: size.width, height: size.height)
        addBox("\nnumber \(id)", disc, shape: .stadium, text: number, look: numberLook)
        widen(message.frame, to: disc.minX...disc.maxX)
        // A head at the start stands beside the disc.
        if look.sourceArrowStyle != nil { line.points[0].x += way * size.width / 2 }
      }
      if let label = line.label { extent = extent.union(CGRect(x: label.x - label.width / 2, y: label.y, width: label.width, height: 0)) }
      for point in points { extent = extent.union(CGRect(x: point.x, y: point.y, width: 0, height: 0)) }
      messages.append(line)
      drawing.style.edgeStyles[id] = look.replaced(by: style.edgeStyles[id] ?? EdgeStyleOverride())
    }
  }

  private func look(of type: SequenceArrowType) -> EdgeStyleOverride {
    var look = EdgeStyleOverride()
    switch type {
    case .solid, .dotted: look.arrowStyle = ArrowStyle.none
    case .solidArrow, .dottedArrow: break
    case .solidCross, .dottedCross: look.arrowStyle = .cross
    case .solidOpen, .dottedOpen: look.arrowStyle = .openArrow
    case .solidBidirectional, .dottedBidirectional: look.sourceArrowStyle = style.arrowStyle
    }
    switch type {
    case .dotted, .dottedArrow, .dottedCross, .dottedOpen, .dottedBidirectional: look.strokePattern = .dashed(lengths: [3, 3])
    case .solid, .solidArrow, .solidCross, .solidOpen, .solidBidirectional: break
    }
    return look
  }

  /// A lifeline has a piece before, between and behind the boxes that hide it.
  private mutating func addLifelines() {
    let look = EdgeStyleOverride(strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth, arrowStyle: ArrowStyle.none)
    for (number, participant) in layout.participants.enumerated() {
      var top = 0.0, count = 0
      for box in covered[number].sorted(by: { $0.lowerBound < $1.lowerBound }) + [layout.bottom...layout.bottom] {
        if box.lowerBound > top {
          let id = "\nlifeline \(count) \(participant.name)"
          let points = [top, box.lowerBound].map { Point(x: places[number], y: $0) }
          lifelines.append(PositionedEdge(id: id, source: participant.name, target: below(participant), points: points, label: nil))
          drawing.style.edgeStyles[id] = look
          count += 1
        }
        top = max(top, box.upperBound)
      }
    }
  }
}

private extension LayoutResult {
  func moved(by way: Point) -> Self {
    var copy = self
    for number in copy.nodes.indices {
      copy.nodes[number].x += way.x
      copy.nodes[number].y += way.y
    }
    for (number, edge) in copy.edges.enumerated() {
      copy.edges[number].points = edge.points.map { Point(x: $0.x + way.x, y: $0.y + way.y) }
      copy.edges[number].label = edge.label.map { PositionedLabel(x: $0.x + way.x, y: $0.y + way.y, width: $0.width, height: $0.height) }
    }
    return copy
  }
}
