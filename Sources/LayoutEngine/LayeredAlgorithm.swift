/// Layered (Sugiyama) layout algorithm.
///
/// `HierarchyHandler` splits the graph into levels, one for each group. In each level `CycleBreaker` turns some arrows
/// around, `LayerAssigner` puts the boxes into layers, and `LayeredLevel` orders, places and connects them.
enum LayeredAlgorithm {

  static func layout(_ graph: LayoutGraph, customGeometries: [String: any ShapeGeometry] = [:]) -> LayoutResult {
    HierarchyHandler.layout(graph, customGeometries: customGeometries)
  }
}
