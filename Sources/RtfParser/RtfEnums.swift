public enum RtfAlignment: String, Sendable, Equatable, Codable {
    case left, center, right, justify
}

public enum RtfUnderlineStyle: String, Sendable, Equatable, Codable {
    case none, single, double, word, dash, dotted, wave
}

public enum RtfPictureType: String, Sendable, Equatable, Codable {
    case png, jpeg, wmf, emf, dibitmap
}

public enum RtfEmbeddedKind: String, Sendable, Equatable, Codable {
    case picture, object
}

public enum RtfHeaderFooterKind: String, Sendable, Equatable, Codable {
    case header, headerFirst, headerLeft, headerRight
    case footer, footerFirst, footerLeft, footerRight
}

public enum RtfBorderStyle: String, Sendable, Equatable, Codable {
    case single, double, dotted, dashed, none
}

public enum RtfLineSpacing: Sendable, Equatable, Codable {
    case single, oneAndHalf, double
    case exact(Double), atLeast(Double), multiple(Double)
}
