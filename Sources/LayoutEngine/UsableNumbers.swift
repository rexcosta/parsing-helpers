// The rule of `LayoutGraph` for numbers that are no lengths, such as those of a measurement that went wrong. A layout would
// stop at them, or give a picture without a size.

extension Double {
  /// Whether this can be a length. The square of a larger number can be infinite, and that of a smaller one 0.
  var isLength: Bool { self == 0 || self >= 1e-100 && self <= 1e100 }

  /// This number, or another one if it cannot be a length.
  func asLength(or other: Double = 0) -> Double { isLength ? self : other }
}

extension LabelSize {
  var isUsable: Bool { width.isLength && height.isLength }
  var usable: LabelSize { LabelSize(width: width.asLength(), height: height.asLength()) }
}

extension LayoutNode {
  /// Not its children.
  mutating func makeNumbersUsable() {
    width = width.asLength()
    height = height.asLength()
    label = label?.usable
    if let spacing = options?.spacing { options?.spacing = spacing.usable }
    edges.makeNumbersUsable()
  }
}

extension [LayoutEdge] {
  mutating func makeNumbersUsable() {
    // A change copies them all, so this looks first.
    func isUsable(_ text: LabelSize?) -> Bool { text?.isUsable ?? true }
    guard !allSatisfy({ isUsable($0.label) && isUsable($0.sourceLabel) && isUsable($0.targetLabel) }) else { return }
    for number in indices {
      self[number].label = self[number].label?.usable
      self[number].sourceLabel = self[number].sourceLabel?.usable
      self[number].targetLabel = self[number].targetLabel?.usable
    }
  }
}

extension SpacingOptions {
  var usable: SpacingOptions {
    SpacingOptions(
      nodeSpacing: nodeSpacing.asLength(or: Self.default.nodeSpacing), rankSpacing: rankSpacing.asLength(or: Self.default.rankSpacing),
      edgeSpacing: edgeSpacing.asLength(or: Self.default.edgeSpacing), groupPadding: groupPadding.asLength(or: Self.default.groupPadding)
    )
  }
}

extension LayoutOptions {
  mutating func makeNumbersUsable() {
    spacing = spacing.usable
    if var stress = stressOptions {
      stress.desiredEdgeLength = stress.desiredEdgeLength.asLength(or: StressOptions.default.desiredEdgeLength)
      if stress.iterationLimit < 0 { stress.iterationLimit = StressOptions.default.iterationLimit }
      stressOptions = stress
    }
    if var force = forceOptions {
      force.repulsion = force.repulsion.asLength(or: ForceOptions.default.repulsion)
      force.attractionEdge = force.attractionEdge.asLength(or: ForceOptions.default.attractionEdge)
      force.temperature = force.temperature.asLength(or: ForceOptions.default.temperature)
      if force.iterationLimit < 0 { force.iterationLimit = ForceOptions.default.iterationLimit }
      forceOptions = force
    }
    if let speed = sporeOverlapOptions?.overlapRemovalSpeed {
      sporeOverlapOptions?.overlapRemovalSpeed = speed.asLength(or: SporeOverlapOptions.default.overlapRemovalSpeed)
    }
  }
}
