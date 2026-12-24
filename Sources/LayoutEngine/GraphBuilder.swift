/// Internal mutable edge representation used by algorithms.
struct InternalEdge: Sendable {
  let id: String
  var source: String
  var target: String
  var reversed: Bool = false

  mutating func reverse() {
    swap(&source, &target)
    reversed.toggle()
  }
}

/// Internal mutable graph representation for efficient lookups during layout.
struct GraphBuilder: Sendable {
  private let nodeMap: [String: LayoutNode]
  private let parentMap: [String: String]
  private let successorMap: [String: [String]]
  private let predecessorMap: [String: [String]]
  private let ancestorChains: [String: [String]]

  let allNodeIDs: [String]

  init(_ graph: LayoutGraph) {
    var nodeMap: [String: LayoutNode] = [:]
    var parentMap: [String: String] = [:]
    var successorMap: [String: [String]] = [:]
    var predecessorMap: [String: [String]] = [:]

    func flatten(_ nodes: [LayoutNode], parentID: String?) {
      for node in nodes {
        if nodeMap[node.id] == nil {
          nodeMap[node.id] = node
          if let parentID {
            parentMap[node.id] = parentID
          }
        }
        for edge in node.edges {
          successorMap[edge.source, default: []].append(edge.target)
          predecessorMap[edge.target, default: []].append(edge.source)
        }
        if !node.children.isEmpty {
          flatten(node.children, parentID: node.id)
        }
      }
    }

    flatten(graph.nodes, parentID: nil)

    for edge in graph.edges {
      successorMap[edge.source, default: []].append(edge.target)
      predecessorMap[edge.target, default: []].append(edge.source)
    }

    var chains: [String: [String]] = [:]
    for id in nodeMap.keys {
      var chain: [String] = []
      var current: String? = id
      while let c = current {
        chain.append(c)
        current = parentMap[c]
      }
      chains[id] = chain
    }

    self.nodeMap = nodeMap
    self.parentMap = parentMap
    self.successorMap = successorMap
    self.predecessorMap = predecessorMap
    self.ancestorChains = chains
    self.allNodeIDs = Array(nodeMap.keys)
  }

  func node(id: String) -> LayoutNode? { nodeMap[id] }
  func parent(of nodeID: String) -> String? { parentMap[nodeID] }
  func successors(of nodeID: String) -> [String] { successorMap[nodeID] ?? [] }
  func predecessors(of nodeID: String) -> [String] { predecessorMap[nodeID] ?? [] }

  func lowestCommonAncestor(_ id1: String, _ id2: String) -> String? {
    guard let chain1 = ancestorChains[id1], let chain2 = ancestorChains[id2] else { return nil }
    let set2 = Set(chain2)
    for ancestor in chain1 {
      if ancestor != id1 && ancestor != id2 && set2.contains(ancestor) {
        return ancestor
      }
    }
    return nil
  }
}
