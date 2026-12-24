import MermaidCore

extension FlowchartNodeShape {
  /// The shape that `@{ shape: name }` asks for. Nil for a name that none of the shapes in brackets goes with.
  init?(name: String) {
    switch name {
    case "rect", "rectangle", "proc", "process": self = .rectangle
    case "rounded", "event": self = .roundedRect
    case "stadium", "pill", "terminal": self = .stadium
    case "fr-rect", "framed-rectangle", "subproc", "subprocess", "subroutine": self = .subroutine
    case "cyl", "cylinder", "database", "db": self = .cylinder
    case "circle", "circ": self = .circle
    case "dbl-circ", "double-circle": self = .doubleCircle
    case "diam", "diamond", "decision", "question": self = .rhombus
    case "hex", "hexagon", "prepare": self = .hexagon
    case "lean-r", "lean-right", "in-out": self = .parallelogram
    case "lean-l", "lean-left", "out-in": self = .parallelogramAlt
    case "trap-b", "trapezoid", "trapezoid-bottom", "priority": self = .trapezoid
    case "trap-t", "trapezoid-top", "inv-trapezoid", "manual": self = .trapezoidAlt
    case "odd": self = .asymmetric
    default: return nil
    }
  }
}
