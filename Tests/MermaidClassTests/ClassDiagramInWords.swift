import MermaidClass
import MermaidCore
import ParserCore

/// Parses the statements of a class diagram, without its first line.
func parseClassDiagram(_ statements: String) -> (diagram: ClassDiagramAST?, diagnostics: DiagnosticCollection) {
    let source = "classDiagram\n\(statements)"
    let result = ClassDiagramParser().parse(tokens: MermaidLexer().tokenize(source), source: source)
    return (result.0, result.1)
}

/// The relations of a class diagram, each written as Mermaid would: `A "1" *--> "2" B : text`.
func relations(_ statements: String) -> [String] {
    (parseClassDiagram(statements).diagram?.relationships ?? []).map { relation in
        let arrow = relation.startMarker.symbol(atEnd: false) + (relation.isDashed ? ".." : "--") + relation.endMarker.symbol(atEnd: true)
        let numbers = [relation.fromCardinality, relation.toCardinality].map { $0.map { "\"\($0)\"" } }
        return [relation.from, numbers[0], arrow, numbers[1], relation.to].compactMap(\.self).joined(separator: " ")
            + (relation.label.map { " : \($0)" } ?? "")
    }
}

/// The classes of a class diagram, each in one line: `A<T> "text" <<interface>> :red {+int x$; -y(int a) String}`.
func classes(_ statements: String) -> [String] {
    describe(parseClassDiagram(statements).diagram?.classes ?? [])
}

/// The namespaces of a class diagram, each in one line: `N [A; B {+x}]`.
func namespaces(_ statements: String) -> [String] {
    (parseClassDiagram(statements).diagram?.namespaces ?? []).map { "\($0.name) [\(describe($0.classes).joined(separator: "; "))]" }
}

private func describe(_ classes: [ClassDefinition]) -> [String] {
    classes.map { definition in
        var line = definition.id
        if let generic = definition.generic { line += "<\(generic)>" }
        if let label = definition.label { line += " \"\(label)\"" }
        if let annotation = definition.annotation { line += " <<\(annotation)>>" }
        for styleClass in definition.styleClasses { line += " :\(styleClass)" }
        if !definition.members.isEmpty { line += " {\(definition.members.map(describe).joined(separator: "; "))}" }
        return line
    }
}

private func describe(_ member: ClassMember) -> String {
    let sign = member.visibility?.rawValue ?? ""
    let classifiers = (member.isStatic ? "$" : "") + (member.isAbstract ? "*" : "")
    guard member.isMethod else { return sign + (member.type.map { "\($0) " } ?? "") + member.name + classifiers }
    let parameters = (member.parameters ?? []).map { [$0.type, $0.name ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }
    return "\(sign)\(member.name)(\(parameters.joined(separator: ", ")))" + (member.type.map { " \($0)" } ?? "") + classifiers
}

extension ClassRelationshipMarker {
    static let all: [ClassRelationshipMarker] = [.none, .arrow, .hollowTriangle, .filledDiamond, .hollowDiamond, .circle]

    /// What stands for this marker in front of a line, or behind it.
    func symbol(atEnd: Bool) -> String {
        switch self {
        case .none: ""
        case .arrow: atEnd ? ">" : "<"
        case .hollowTriangle: atEnd ? "|>" : "<|"
        case .filledDiamond: "*"
        case .hollowDiamond: "o"
        case .circle: "()"
        }
    }
}
