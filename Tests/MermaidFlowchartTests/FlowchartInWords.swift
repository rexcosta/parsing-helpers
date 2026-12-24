import MermaidCore
import MermaidFlowchart
import ParserCore

/// Parses the statements of a flowchart, without its first line.
func parseFlowchart(_ statements: String) -> (diagram: FlowchartDiagram?, diagnostics: DiagnosticCollection) {
    let source = "flowchart LR\n\(statements)"
    let result = FlowchartParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
    return (result.0, result.1)
}

/// The edges of a flowchart, each in one line: `A none solid arrow B: text` is `A -- text --> B`.
func arrows(_ statements: String) -> [String] {
    (parseFlowchart(statements).diagram?.edges ?? []).map { edge in
        "\(edge.from) \(edge.startMarker) \(edge.style) \(edge.endMarker) \(edge.to)" + (edge.label.map { ": \($0)" } ?? "")
    }
}

/// The nodes of a flowchart, each in one line: `A rhombus: text` is `A{text}`.
func nodes(_ statements: String) -> [String] {
    (parseFlowchart(statements).diagram?.nodes ?? []).map { node in
        node.id + (node.shape == .default ? "" : " \(node.shape)") + (node.label.map { ": \($0)" } ?? "")
    }
}
