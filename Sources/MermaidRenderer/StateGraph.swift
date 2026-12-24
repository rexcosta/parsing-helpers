import DiagramRenderer
import LayoutEngine
import MermaidCore

extension DrawingGraph {

  init(_ diagram: StateDiagram, style: DiagramStyle) {
    self.init(style: style, direction: LayoutFlowDirection(diagram.direction ?? .topToBottom), title: diagram.frontmatter?.title)
    let states = States(diagram)
    let notes = Dictionary(grouping: diagram.notes.enumerated(), by: \.element.stateId)

    // From the inside out, because a group needs its content.
    var content: [[LayoutNode]] = Array(repeating: [], count: states.lists.count)
    for list in states.listsFromOutside.reversed() {
      for (id, state) in states.lists[list] {
        let inner = state.content.map { content[$0] }
        if state.isRegion, inner?.isEmpty == true { continue }
        let beside = (notes[id] ?? []).map { (position: $0.element.position, box: box(for: $0.element, number: $0.offset)) }
        content[list] += beside.filter { $0.position == .leftOf }.map(\.box)
        content[list].append(node(id, state, content: inner))
        content[list] += beside.filter { $0.position == .rightOf }.map(\.box)
      }
    }
    // A note can also belong to `[*]`, but the text does not say to which one.
    nodes = content[0] + (notes[States.point] ?? []).map { box(for: $0.element, number: $0.offset) }

    for (number, transition) in states.transitions.enumerated() {
      connect(LayoutEdge(id: String(number), source: transition.from, target: transition.to), text: LabelText.plain(transition.label ?? ""))
    }
    for (number, note) in diagram.notes.enumerated() where note.stateId != States.point {
      let id = Self.noteID(number), isBefore = note.position == .leftOf
      connect(
        LayoutEdge(id: id, source: isBefore ? id : note.stateId, target: isBefore ? note.stateId : id, sourceKind: "note", targetKind: "note"),
        style: EdgeStyleOverride(arrowStyle: ArrowStyle.none, strokePattern: .dashed(lengths: [3, 3]))
      )
    }
  }

  /// The box or group of a state, or its sign if it has no text.
  private mutating func node(_ id: String, _ state: States.State, content: [LayoutNode]?) -> LayoutNode {
    if let content {
      return group(
        id, title: state.isRegion ? "" : text(of: id, state), direction: state.direction.map(LayoutFlowDirection.init), children: content,
        strokePattern: state.isRegion ? .dashed() : nil
      )
    }
    let filled = NodeStyleOverride(fillColor: style.nodeStrokeColor)
    return switch state.type {
    case .simple, .composite: box(id, text: text(of: id, state), shape: .roundedRect)
    case .start: sign(id, shape: .circle, width: 1, height: 1, look: filled)
    case .end: sign(id, shape: .doubleCircle, width: 0.7, height: 0.7, look: NodeStyleOverride(innerFillColor: style.nodeStrokeColor))
    case .choice: sign(id, shape: .diamond, width: 2, height: 2)
    case .fork, .join: sign(id, shape: .bar, width: 5, height: 0.7, look: filled)
    }
  }

  private func text(of id: String, _ state: States.State) -> String {
    LabelText.plain(state.texts.isEmpty ? id : state.texts.joined(separator: "\n"))
  }

  private mutating func box(for note: StateNote, number: Int) -> LayoutNode {
    let look = NodeStyleOverride(fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor)
    return box(Self.noteID(number), text: LabelText.plain(note.text), shape: .rectangle, look: look)
  }

  private static func noteID(_ number: Int) -> String { "\nnote \(number)" }
}

/// The states of a diagram, without their nesting. As in Mermaid, an id stands for one state, wherever the text names it.
private struct States {
  /// The name of start and end points in a text.
  static let point = "[*]"

  struct State {
    var type = StateType.simple
    var texts: [String] = []
    var direction: MermaidDirection?
    var isRegion = false
    /// The list that it is in, and its place there.
    var list = 0
    var place = 0
    /// The list with the states inside of it.
    var content: Int?
  }

  /// The states in the diagram (number 0), in each composite state, and in each region.
  private(set) var lists: [[(id: String, state: State)]] = []
  /// All transitions, in the order of the text. Start and end points have the ids of their states.
  private(set) var transitions: [StateTransition] = []

  private var byID: [String: State] = [:]
  /// The state around each list.
  private var owners = [""]
  private var placed = 0

  init(_ diagram: StateDiagram) {
    var open = [(states: diagram.states, transitions: diagram.transitions, list: 0)]
    while let (states, transitions, list) = open.popLast() {
      let start = "\nstart \(list)", end = "\nend \(list)"
      if transitions.contains(where: { $0.from == Self.point }) { put(start, in: list) { $0.type = .start } }
      var inner: [(states: [StateDefinition], transitions: [StateTransition], list: Int)] = []
      for state in states {
        put(state.id, in: list) {
          if state.type != .simple { $0.type = state.type }
          if let text = state.description { $0.texts.append(text) }
          $0.direction = state.direction ?? $0.direction
        }
        guard let children = state.children else { continue }
        let content = contentList(of: state.id)
        inner.append((children, state.transitions ?? [], content))
        for region in state.concurrentRegions ?? [] {
          let id = "\nregion \(owners.count)"
          put(id, in: content) {
            $0.isRegion = true
            $0.direction = region.direction
          }
          inner.append((region.states, region.transitions, contentList(of: id)))
        }
      }
      if transitions.contains(where: { $0.to == Self.point }) { put(end, in: list) { $0.type = .end } }
      self.transitions += transitions.map {
        StateTransition(from: $0.from == Self.point ? start : $0.from, to: $0.to == Self.point ? end : $0.to, label: $0.label, range: $0.range)
      }
      open += inner.reversed()
    }
    transitions.sort { $0.range.start.offset < $1.range.start.offset }

    lists = Array(repeating: [], count: owners.count)
    for (id, state) in byID.sorted(by: { $0.value.place < $1.value.place }) { lists[state.list].append((id, state)) }
  }

  /// The numbers of the lists. Each one comes behind the list around it.
  var listsFromOutside: [Int] {
    var numbers = [0], next = 0
    while next < numbers.count {
      numbers += lists[numbers[next]].compactMap(\.state.content)
      next += 1
    }
    return numbers
  }

  /// Notes what a list says about a state. The last list that names a state has it. So a state is in a composite state
  /// rather than in the diagram around it, but never inside of itself.
  private mutating func put(_ id: String, in list: Int, _ change: (inout State) -> Void) {
    var state = byID[id] ?? State()
    if state.content == nil || !isInside(list, of: id) {
      state.list = list
      state.place = placed
      placed += 1
    }
    change(&state)
    byID[id] = state
  }

  private func isInside(_ list: Int, of id: String) -> Bool {
    var list = list
    while list != 0 {
      if owners[list] == id { return true }
      list = byID[owners[list]]?.list ?? 0
    }
    return false
  }

  private mutating func contentList(of id: String) -> Int {
    if let list = byID[id]?.content { return list }
    byID[id]?.content = owners.count
    owners.append(id)
    return owners.count - 1
  }
}

extension LayoutFlowDirection {
  init(_ direction: MermaidDirection) {
    self = switch direction {
    case .topToBottom: .topToBottom
    case .bottomToTop: .bottomToTop
    case .leftToRight: .leftToRight
    case .rightToLeft: .rightToLeft
    }
  }
}
