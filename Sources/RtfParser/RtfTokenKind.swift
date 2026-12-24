public enum RtfTokenKind: Sendable, Equatable, Codable {
    case groupOpen
    case groupClose
    case controlWord(String, Int?)
    case controlSymbol(Character)
    case text(String)
    case hexByte(UInt8)
    case binaryData(Int)
    case newline
    case eof

    private enum CodingKeys: String, CodingKey {
        case type, name, parameter, symbol, value, byteCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "groupOpen":   self = .groupOpen
        case "groupClose":  self = .groupClose
        case "newline":     self = .newline
        case "eof":         self = .eof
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
        case "text":
            self = .text(try container.decode(String.self, forKey: .value))
        case "hexByte":
            self = .hexByte(try container.decode(UInt8.self, forKey: .value))
        case "binaryData":
            self = .binaryData(try container.decode(Int.self, forKey: .byteCount))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: container, debugDescription: "Unknown RtfTokenKind type: \(type)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .groupOpen:
            try container.encode("groupOpen", forKey: .type)
        case .groupClose:
            try container.encode("groupClose", forKey: .type)
        case .newline:
            try container.encode("newline", forKey: .type)
        case .eof:
            try container.encode("eof", forKey: .type)
        case .controlWord(let name, let parameter):
            try container.encode("controlWord", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(parameter, forKey: .parameter)
        case .controlSymbol(let ch):
            try container.encode("controlSymbol", forKey: .type)
            try container.encode(String(ch), forKey: .symbol)
        case .text(let value):
            try container.encode("text", forKey: .type)
            try container.encode(value, forKey: .value)
        case .hexByte(let value):
            try container.encode("hexByte", forKey: .type)
            try container.encode(value, forKey: .value)
        case .binaryData(let count):
            try container.encode("binaryData", forKey: .type)
            try container.encode(count, forKey: .byteCount)
        }
    }
}
