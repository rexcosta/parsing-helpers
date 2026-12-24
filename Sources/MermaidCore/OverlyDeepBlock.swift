import ParserCore

package extension Array where Element == MermaidToken {
  /// Reports the block that opens at `position` as nested too deeply, and returns the position after its end.
  /// An `end` or `loop` in a label counts too, so the skip may end a block early or late there.
  func skipOverlyDeepBlock(
    at position: Int, opens: (MermaidTokenKind) -> Bool, closes: (MermaidTokenKind) -> Bool,
    diagnostics: inout DiagnosticCollection
  ) -> Int {
    diagnostics.append(.error(
      "Blocks are nested too deeply; this one is skipped",
      at: self[position].range,
      code: MermaidDiagnosticCode.depthLimitExceeded.rawValue
    ))
    var open = 0
    var next = position
    repeat {
      if opens(self[next].kind) { open += 1 }
      if closes(self[next].kind) { open -= 1 }
      next += 1
    } while open > 0 && next < count - 1 // the last token is `.eof`
    return next
  }
}
