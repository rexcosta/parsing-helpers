import ParserCore

public struct RtfASTNode: ASTNodeProtocol, Sendable, Equatable, Codable {
    public let kind: RtfASTNodeKind
    public let range: SourceRange
    public let children: [RtfASTNode]

    public init(kind: RtfASTNodeKind, range: SourceRange, children: [RtfASTNode] = []) {
        self.kind = kind; self.range = range; self.children = children
    }
}

public enum RtfASTNodeKind: Sendable, Equatable, Codable {
    case document
    case group(destination: String?)
    case controlWord(String, Int?)
    case controlSymbol(Character)
    case text, hexByte, binaryData
    case fontTable, colorTable, stylesheet
    case picture, object, header, footer, footnote, info

    private enum CodingKeys: String, CodingKey {
        case type, destination, name, parameter, symbol
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "document":    self = .document
        case "text":        self = .text
        case "hexByte":     self = .hexByte
        case "binaryData":  self = .binaryData
        case "fontTable":   self = .fontTable
        case "colorTable":  self = .colorTable
        case "stylesheet":  self = .stylesheet
        case "picture":     self = .picture
        case "object":      self = .object
        case "header":      self = .header
        case "footer":      self = .footer
        case "footnote":    self = .footnote
        case "info":        self = .info
        case "group":
            let destination = try container.decodeIfPresent(String.self, forKey: .destination)
            self = .group(destination: destination)
        case "controlWord":
            let name = try container.decode(String.self, forKey: .name)
            let parameter = try container.decodeIfPresent(Int.self, forKey: .parameter)
            self = .controlWord(name, parameter)
        case "controlSymbol":
            let symbolStr = try container.decode(String.self, forKey: .symbol)
            guard let ch = symbolStr.first else {
                throw DecodingError.dataCorruptedError(forKey: .symbol, in: container, debugDescription: "Expected single character")
            }
            self = .controlSymbol(ch)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown RtfASTNodeKind type: \(type)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .document:     try container.encode("document", forKey: .type)
        case .text:         try container.encode("text", forKey: .type)
        case .hexByte:      try container.encode("hexByte", forKey: .type)
        case .binaryData:   try container.encode("binaryData", forKey: .type)
        case .fontTable:    try container.encode("fontTable", forKey: .type)
        case .colorTable:   try container.encode("colorTable", forKey: .type)
        case .stylesheet:   try container.encode("stylesheet", forKey: .type)
        case .picture:      try container.encode("picture", forKey: .type)
        case .object:       try container.encode("object", forKey: .type)
        case .header:       try container.encode("header", forKey: .type)
        case .footer:       try container.encode("footer", forKey: .type)
        case .footnote:     try container.encode("footnote", forKey: .type)
        case .info:         try container.encode("info", forKey: .type)
        case .group(let destination):
            try container.encode("group", forKey: .type)
            try container.encodeIfPresent(destination, forKey: .destination)
        case .controlWord(let name, let parameter):
            try container.encode("controlWord", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(parameter, forKey: .parameter)
        case .controlSymbol(let ch):
            try container.encode("controlSymbol", forKey: .type)
            try container.encode(String(ch), forKey: .symbol)
        }
    }
}
