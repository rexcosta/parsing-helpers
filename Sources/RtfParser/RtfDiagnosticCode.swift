public enum RtfDiagnosticCode: String, Sendable, Equatable, Codable {
    // Errors
    case unmatchedClosingBrace
    case unclosedGroup
    case maxDepthExceeded
    case malformedHexByte
    case malformedBinaryData
    case invalidFontTableEntry
    case invalidColorTableEntry
    case truncatedDocument

    // Warnings
    case unknownControlWord
    case malformedDestination
    case unresolvedFontIndex
    case unresolvedColorIndex
    case unresolvedStyleIndex
    case duplicateFontTableEntry
    case duplicateColorTableEntry
    case undecodableCharacter
    case unsupportedCodePage

    // Info
    case skippedUnknownDestination
    case ignoredControlWord
}
