/// Options specific to the multi-root tree algorithm.
public struct MRTreeOptions: Sendable, Equatable, Hashable, Codable {
  /// How many levels a tree has below its root. What would hang deeper starts a tree of its own.
  public var treeLevel: Int?
  public var compaction: Bool

  public init(treeLevel: Int? = nil, compaction: Bool = true) {
    self.treeLevel = treeLevel
    self.compaction = compaction
  }

  public static let `default` = MRTreeOptions()
}
