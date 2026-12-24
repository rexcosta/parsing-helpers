import Foundation
import ParserCore

// MARK: - Embedded Content, Headers, Footers, Footnotes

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

    // MARK: - Header / Footer

    /// Parses header or footer text content.
    /// The destination control word (e.g. `\header`) has already been consumed.
    func parseHeaderFooter(_ state: inout ParserState, kind: RtfHeaderFooterKind) -> RtfHeaderFooter {
        var runs: [RtfTextRun] = []
        var paragraphs: [RtfParagraph] = []
        var charFormat = RtfCharacterFormat.default
        var charFormatIndices = RtfCharacterFormatIndices.default
        var paraFormat = RtfParagraphFormat.default

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .text(let text):
                state.advance()
                runs.append(RtfTextRun(text: text, format: charFormat, formatIndices: charFormatIndices))

            case .hexByte(let value):
                state.advance()
                let ch = String(UnicodeScalar(value))
                runs.append(RtfTextRun(text: ch, format: charFormat, formatIndices: charFormatIndices))

            case .controlWord(let name, let param):
                state.advance()
                switch name {
                case "par":
                    paragraphs.append(RtfParagraph(runs: runs, format: paraFormat))
                    runs = []
                case "b":
                    charFormat.bold = (param ?? 1) != 0
                case "i":
                    charFormat.italic = (param ?? 1) != 0
                case "plain":
                    charFormat = .default
                    charFormatIndices = .default
                case "pard":
                    paraFormat = .default
                case "fs":
                    if let p = param { charFormat.fontSize = Double(p) }
                case "tab":
                    runs.append(RtfTextRun(text: "\t", format: charFormat, formatIndices: charFormatIndices))
                case "line":
                    runs.append(RtfTextRun(text: "\n", format: charFormat, formatIndices: charFormatIndices))
                default:
                    break
                }

            case .controlSymbol(let ch):
                state.advance()
                switch ch {
                case "{": runs.append(RtfTextRun(text: "{", format: charFormat, formatIndices: charFormatIndices))
                case "}": runs.append(RtfTextRun(text: "}", format: charFormat, formatIndices: charFormatIndices))
                case "\\": runs.append(RtfTextRun(text: "\\", format: charFormat, formatIndices: charFormatIndices))
                default: break
                }

            case .groupOpen:
                // Skip nested groups within header/footer
                state.advance()
                skipToGroupClose(&state)

            case .groupClose:
                // End of header/footer — don't consume, caller handles
                if !runs.isEmpty {
                    paragraphs.append(RtfParagraph(runs: runs, format: paraFormat))
                }
                return RtfHeaderFooter(kind: kind, paragraphs: paragraphs)

            case .newline:
                state.advance()

            default:
                state.advance()
            }
        }

        if !runs.isEmpty {
            paragraphs.append(RtfParagraph(runs: runs, format: paraFormat))
        }
        return RtfHeaderFooter(kind: kind, paragraphs: paragraphs)
    }

    // MARK: - Footnote

    /// Parses footnote text content.
    /// The `\footnote` control word has already been consumed.
    func parseFootnote(_ state: inout ParserState) -> RtfParagraph {
        var runs: [RtfTextRun] = []
        let charFormat = RtfCharacterFormat.default
        let charFormatIndices = RtfCharacterFormatIndices.default
        let paraFormat = RtfParagraphFormat.default

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .text(let text):
                state.advance()
                runs.append(RtfTextRun(text: text, format: charFormat, formatIndices: charFormatIndices))

            case .hexByte(let value):
                state.advance()
                let ch = String(UnicodeScalar(value))
                runs.append(RtfTextRun(text: ch, format: charFormat, formatIndices: charFormatIndices))

            case .controlWord(let name, _):
                state.advance()
                switch name {
                case "tab":
                    runs.append(RtfTextRun(text: "\t", format: charFormat, formatIndices: charFormatIndices))
                case "line":
                    runs.append(RtfTextRun(text: "\n", format: charFormat, formatIndices: charFormatIndices))
                default:
                    break
                }

            case .controlSymbol(let ch):
                state.advance()
                switch ch {
                case "{": runs.append(RtfTextRun(text: "{", format: charFormat, formatIndices: charFormatIndices))
                case "}": runs.append(RtfTextRun(text: "}", format: charFormat, formatIndices: charFormatIndices))
                case "\\": runs.append(RtfTextRun(text: "\\", format: charFormat, formatIndices: charFormatIndices))
                default: break
                }

            case .groupOpen:
                state.advance()
                skipToGroupClose(&state)

            case .groupClose:
                return RtfParagraph(runs: runs, format: paraFormat)

            case .newline:
                state.advance()

            default:
                state.advance()
            }
        }

        return RtfParagraph(runs: runs, format: paraFormat)
    }
}
