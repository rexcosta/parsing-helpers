import LayoutEngine

/// The boxes and arrows of a diagram, with their texts and looks but without their places.
///
/// The modules that turn a text into a picture fill it. It draws each text as it is, with `\n` between two lines.
package struct DrawingGraph {
  /// The style of the app.
  package let style: DiagramStyle
  package var direction: LayoutFlowDirection
  /// The title above the picture. Empty if there is none.
  package var title: String
  package var nodes: [LayoutNode] = []

  private var spacing = SpacingOptions.default
  private var edges: [LayoutEdge] = []
  private var hiddenEdges: Set<String> = []
  private var blocks: Set<String> = []
  private var nodeIDs: Set<String> = []
  private var nodeLabels: [String: String] = [:]
  private var nodeTables: [String: NodeTable] = [:]
  private var edgeLabels: [String: String] = [:]
  private var sourceLabels: [String: String] = [:]
  private var targetLabels: [String: String] = [:]
  private var nodeStyles: [String: NodeStyleOverride] = [:]
  private var edgeStyles: [String: EdgeStyleOverride] = [:]

  /// - Parameter headWidth: the width of the widest head in such diagrams, as a multiple of `DiagramStyle.arrowSize`.
  package init(style: DiagramStyle, direction: LayoutFlowDirection, title: String, headWidth: Double = 1) {
    self.style = style
    self.direction = direction
    self.title = title
    // Heads beside each other do not touch.
    spacing.edgeSpacing = max(spacing.edgeSpacing, 1.25 * headWidth * style.arrowSize)
  }

  // MARK: - Parts

  /// A box around a text.
  package mutating func box(_ id: String, text: String, shape: NodeShape, look: NodeStyleOverride? = nil) -> LayoutNode {
    let size = shape.size(around: keep(text, look, of: id), fontSize: style.nodeFontSize)
    return LayoutNode(id: id, width: size.width, height: size.height, shape: shape)
  }

  /// A box with rows.
  package mutating func box(_ id: String, table: NodeTable) -> LayoutNode {
    nodeTables[id] = table
    let size = table.size(fontSize: style.nodeFontSize)
    return LayoutNode(id: id, width: size.width, height: size.height, shape: .rectangle)
  }

  /// The box of a note.
  package mutating func note(_ number: Int, text: String) -> LayoutNode {
    let look = NodeStyleOverride(fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor)
    return box(Self.noteID(number), text: text, shape: .rectangle, look: look)
  }

  /// Nothing that a text names has the same id.
  private static func noteID(_ number: Int) -> String { "\nnote \(number)" }

  /// A small sign without a text. Its size is in font sizes.
  package mutating func sign(_ id: String, shape: NodeShape, width: Double, height: Double, look: NodeStyleOverride? = nil) -> LayoutNode {
    _ = keep("", look, of: id)
    return LayoutNode(id: id, width: width * style.nodeFontSize, height: height * style.nodeFontSize, shape: shape)
  }

  /// A frame around boxes, with a title. Without boxes it is a box that looks like a frame.
  package mutating func group(
    _ id: String, title: String, direction: LayoutFlowDirection?, children: [LayoutNode], strokePattern: GroupStrokePattern? = nil
  ) -> LayoutNode {
    guard !children.isEmpty else {
      return box(id, text: title, shape: .roundedRect, look: NodeStyleOverride(
        fillColor: style.groupFillColor, strokeColor: style.groupStrokeColor, strokeWidth: style.groupStrokeWidth,
        strokePattern: strokePattern ?? style.groupStrokePattern
      ))
    }
    let size = keep(title, strokePattern.map { NodeStyleOverride(strokePattern: $0) }, of: id)
    return LayoutNode(
      id: id, width: 0, height: 0, shape: .rectangle, label: LabelSize(width: size.width, height: size.height), children: children,
      options: NodeOptions(direction: direction, spacing: spacing)
    )
  }

  /// Boxes that stand together, without a frame around them. Only at the top level.
  package mutating func block(_ boxes: [LayoutNode]) -> LayoutNode {
    let id = "\nblock \(blocks.count)"
    blocks.insert(id)
    var spacing = spacing
    spacing.groupPadding = 0
    return LayoutNode(id: id, width: 0, height: 0, shape: .rectangle, children: boxes, options: NodeOptions(spacing: spacing))
  }

  private mutating func keep(_ text: String, _ look: NodeStyleOverride?, of id: String) -> Size {
    nodeIDs.insert(id)
    nodeStyles[id] = look
    if !text.isEmpty { nodeLabels[id] = text }
    return TextSize.of(text, fontSize: style.nodeFontSize)
  }

  /// An arrow, with texts in its middle, at its start and at its end. One that is hidden only holds its boxes in order.
  package mutating func connect(
    _ edge: LayoutEdge, text: String = "", sourceText: String = "", targetText: String = "", style own: EdgeStyleOverride = EdgeStyleOverride(),
    isHidden: Bool = false
  ) {
    func size(_ text: String) -> LabelSize? {
      guard !text.isEmpty else { return nil }
      let size = TextSize.of(text, fontSize: style.edgeFontSize)
      return LabelSize(width: size.width, height: size.height)
    }
    var edge = edge
    (edge.label, edge.sourceLabel, edge.targetLabel) = (size(text), size(sourceText), size(targetText))
    if !text.isEmpty { edgeLabels[edge.id] = text }
    if !sourceText.isEmpty { sourceLabels[edge.id] = sourceText }
    if !targetText.isEmpty { targetLabels[edge.id] = targetText }
    edges.append(edge)
    if own != EdgeStyleOverride() { edgeStyles[edge.id] = own }
    if isHidden { hiddenEdges.insert(edge.id) }
  }

  /// The dotted line between a note and the box that it is about. The note comes before this box or behind it, in the
  /// direction of the flow.
  package mutating func connectNote(_ number: Int, to box: String, isBefore: Bool) {
    let id = Self.noteID(number)
    connect(
      LayoutEdge(id: id, source: isBefore ? id : box, target: isBefore ? box : id, sourceKind: "note", targetKind: "note"),
      style: EdgeStyleOverride(arrowStyle: ArrowStyle.none, strokePattern: .dashed(lengths: [3, 3]))
    )
  }

  /// Holds a box behind another one, in the direction of the flow.
  package mutating func put(_ box: LayoutNode, behind other: LayoutNode) {
    connect(LayoutEdge(id: "\nhidden \(hiddenEdges.count)", source: other.id, target: box.id), isHidden: true)
  }

  /// Holds boxes without lines in about as many rows as columns. Without this they would all stand side by side.
  package mutating func putInRows(_ boxes: [LayoutNode]) {
    let columns = Int(Double(boxes.count).squareRoot().rounded(.up))
    for (box, next) in zip(boxes, boxes.dropFirst(columns)) { put(next, behind: box) }
  }

  // MARK: - The drawing

  /// Finds the places, and puts everything into a drawing that is empty yet. Without a box it stays empty.
  package func fill(_ drawing: inout some DrawingParts) {
    guard !nodes.isEmpty else { return }

    // The whole picture is a group of its own. So the layout makes room at the edge and for the title.
    let margin = 8.0, titleSize = TextSize.of(title, fontSize: style.nodeFontSize)
    let titleHeight = title.isEmpty ? 0 : titleSize.height + margin
    var spacing = spacing
    spacing.groupPadding = margin
    let picture = LayoutNode(
      id: unusedID("picture"), width: 0, height: 0, shape: .rectangle, label: LabelSize(width: titleSize.width, height: titleHeight),
      children: nodes, options: NodeOptions(spacing: spacing)
    )
    var layout = LayoutEngine().layout(LayoutGraph(nodes: [picture], edges: edges, options: LayoutOptions(direction: direction)))
    layout.nodes = layout.nodes[0].children.flatMap { blocks.contains($0.id) ? $0.children : [$0] }
    layout.edges.removeAll { hiddenEdges.contains($0.id) }

    drawing.nodeLabels = nodeLabels
    drawing.nodeTables = nodeTables
    drawing.edgeLabels = edgeLabels
    drawing.sourceLabels = sourceLabels
    drawing.targetLabels = targetLabels
    drawing.style.nodeStyles.merge(nodeStyles) { app, own in own.replaced(by: app) }
    drawing.style.edgeStyles.merge(edgeStyles) { app, own in own.replaced(by: app) }
    drawing.layout = layout
    drawing.addTitle(title, size: titleSize, top: margin, id: unusedID("title"))
  }

  /// An id for a box that the text does not name. Ids in a text hardly ever begin with a line break.
  private func unusedID(_ name: String) -> String {
    var id = "\n" + name
    while nodeIDs.contains(id) { id = "\n" + id }
    return id
  }
}

extension NodeStyleOverride {
  /// This look with the fields of another one in front.
  package func replaced(by other: Self) -> Self {
    Self(
      fillColor: other.fillColor ?? fillColor, strokeColor: other.strokeColor ?? strokeColor, strokeWidth: other.strokeWidth ?? strokeWidth,
      fontColor: other.fontColor ?? fontColor, strokePattern: other.strokePattern ?? strokePattern,
      innerFillColor: other.innerFillColor ?? innerFillColor, isBehindLines: other.isBehindLines ?? isBehindLines
    )
  }
}

extension EdgeStyleOverride {
  /// This look with the fields of another one in front.
  package func replaced(by other: Self) -> Self {
    Self(
      strokeColor: other.strokeColor ?? strokeColor, strokeWidth: other.strokeWidth ?? strokeWidth, arrowStyle: other.arrowStyle ?? arrowStyle,
      sourceArrowStyle: other.sourceArrowStyle ?? sourceArrowStyle, strokePattern: other.strokePattern ?? strokePattern
    )
  }
}
