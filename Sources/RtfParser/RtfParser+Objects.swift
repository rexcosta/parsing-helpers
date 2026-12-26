import Foundation
import ParserCore

// MARK: - Embedded Content

extension RtfParser {

    // MARK: - Picture

    /// Parses `{\pict\pngblip\picw100\pich200 hexdata...}`.
    /// The `\pict` control word has already been consumed.
    func parsePicture(_ state: inout ParserState) -> RtfEmbeddedContent {
        var pictureType: RtfPictureType? = nil
        var width: Int? = nil
        var height: Int? = nil
        var hexPayload = ""
        let startRange = state.isAtEnd ? SourceRange.empty : state.currentToken.range

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .controlWord(let name, let param):
                state.advance()
                switch name {
                case "pngblip":
                    pictureType = .png
                case "jpegblip":
                    pictureType = .jpeg
                case "wmetafile":
                    pictureType = .wmf
                case "emfblip":
                    pictureType = .emf
                case "dibitmap":
                    pictureType = .dibitmap
                case "picw":
                    width = param
                case "pich":
                    height = param
                case "picwgoal":
                    if width == nil { width = param }
                case "pichgoal":
                    if height == nil { height = param }
                default:
                    break
                }

            case .text(let text):
                state.advance()
                // Hex data — strip whitespace
                let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    hexPayload += cleaned
                }

            case .groupOpen:
                // Nested group in picture (e.g. \picprop, \blipuid) — skip
                state.advance()
                skipToGroupClose(&state)

            case .groupClose:
                // Don't consume — caller handles
                let endRange = state.currentToken.range
                return RtfEmbeddedContent(
                    kind: .picture,
                    pictureType: pictureType,
                    hexPayload: hexPayload,
                    width: width,
                    height: height,
                    range: SourceRange(start: startRange.start, end: endRange.end)
                )

            case .newline:
                state.advance()

            default:
                state.advance()
            }
        }

        let endRange = state.currentToken.range
        return RtfEmbeddedContent(
            kind: .picture,
            pictureType: pictureType,
            hexPayload: hexPayload,
            width: width,
            height: height,
            range: SourceRange(start: startRange.start, end: endRange.end)
        )
    }

    // MARK: - Object

    /// Basic OLE object parsing. Captures hex payload and metadata.
    /// The `\object` control word has already been consumed.
    func parseObject(_ state: inout ParserState) -> RtfEmbeddedContent {
        var hexPayload = ""
        let startRange = state.isAtEnd ? SourceRange.empty : state.currentToken.range

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .text(let text):
                state.advance()
                let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    hexPayload += cleaned
                }

            case .groupClose:
                let endRange = state.currentToken.range
                return RtfEmbeddedContent(
                    kind: .object,
                    pictureType: nil,
                    hexPayload: hexPayload,
                    width: nil,
                    height: nil,
                    range: SourceRange(start: startRange.start, end: endRange.end)
                )

            case .groupOpen:
                // Nested group in object (e.g. \objdata) — skip
                state.advance()
                skipToGroupClose(&state)

            default:
                state.advance()
            }
        }

        let endRange = state.currentToken.range
        return RtfEmbeddedContent(
            kind: .object,
            pictureType: nil,
            hexPayload: hexPayload,
            width: nil,
            height: nil,
            range: SourceRange(start: startRange.start, end: endRange.end)
        )
    }
}
