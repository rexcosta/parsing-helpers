import MermaidCore
import ParserCore

/// What a sequence diagram shows, one thing after the other.
enum SequenceStep {
  case message(SequenceMessage)
  case note(SequenceNote)
  case activation(ActivationSpan)
  case autonumber(MermaidAutonumber)
  /// A frame such as `loop` begins, its next branch, and it ends.
  case frame(SequenceBlock)
  case branch(SequenceBlock)
  case end

  /// Everything in the order of the text. The parser has a list of its own for each kind.
  static func all(of diagram: SequenceDiagram) -> [Self] {
    var steps = diagram.messages.map { ($0.range.start, Self.message($0)) }
    steps += diagram.notes.map { ($0.range.start, .note($0)) }
    steps += diagram.activationSpans.map { ($0.range.start, .activation($0)) }
    steps += diagram.autonumbers.map { ($0.range.start, .autonumber($0)) }
    var blocks = diagram.blocks
    while let block = blocks.popLast() {
      let branches = block.alternatives ?? []
      steps += [(block.range.start, .frame(block)), (block.range.end, .end)]
      steps += branches.map { ($0.range.start, .branch($0)) }
      for part in [block] + branches {
        steps += part.messages.map { ($0.range.start, .message($0)) }
        blocks += part.blocks ?? []
      }
    }
    return steps.sorted { $0.0 < $1.0 }.map(\.1)
  }
}
