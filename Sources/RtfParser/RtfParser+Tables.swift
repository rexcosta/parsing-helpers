import Foundation
import ParserCore

// MARK: - Font Table, Color Table, Stylesheet, Metadata Parsing

extension RtfParser {

    // MARK: - Font Table

    /// Parses `{\fonttbl{\f0 Times New Roman;}{\f1\fswiss Helvetica;}}`.
    /// The opening `{\fonttbl` has already been consumed. We parse sub-groups until the
    /// closing `}` of the font table group.
    func parseFontTable(_ state: inout ParserState) -> [RtfFontTableEntry] {
        var entries: [RtfFontTableEntry] = []
        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                state.advance()
                if let entry = parseFontEntry(&state) {
                    entries.append(entry)
                }
            case .groupClose:
                // End of font table group — don't consume here, caller handles it
                return entries
            default:
                // Skip stray tokens (e.g. semicolons between entries)
                state.advance()
            }
        }
        return entries
    }

    /// Parses one font entry sub-group: `{\f0\fswiss Helvetica;}`.
    /// The opening `{` has already been consumed.
    func parseFontEntry(_ state: inout ParserState) -> RtfFontTableEntry? {
        var fontIndex: Int? = nil
        var family: String? = nil
        var charset: Int? = nil
        var nameText = ""

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .controlWord(let name, let param):
                state.advance()
                switch name {
                case "f":
                    fontIndex = param
                case "fswiss":
                    family = "swiss"
                case "froman":
                    family = "roman"
                case "fmodern":
                    family = "modern"
                case "fscript":
                    family = "script"
                case "fdecor":
                    family = "decorative"
                case "ftech":
                    family = "technical"
                case "fbidi":
                    family = "bidi"
                case "fnil":
                    family = "nil"
                case "fcharset":
                    charset = param
                case "fprq":
                    break // pitch — ignore
                default:
                    break
                }

            case .text(let text):
                state.advance()
                nameText += text

            case .controlSymbol:
                state.advance()

            case .groupClose:
                state.advance() // consume closing `}`
                guard let idx = fontIndex else { return nil }
                // Strip trailing semicolons and whitespace from the name
                var fontName = nameText
                while fontName.hasSuffix(";") {
                    fontName = String(fontName.dropLast())
                }
                fontName = fontName.trimmingCharacters(in: .whitespaces)
                return RtfFontTableEntry(index: idx, name: fontName, family: family, charset: charset)

            case .groupOpen:
                // Nested group within font entry (e.g. {\*\fname ...}) — skip
                state.advance()
                skipToGroupClose(&state)
                continue

            default:
                state.advance()
            }
        }
        return nil
    }

    // MARK: - Color Table

    /// Parses `{\colortbl;\red255\green0\blue0;\red0\green255\blue0;}`.
    /// The `\colortbl` control word has already been consumed. Semicolons delimit entries.
    /// A bare `;` (no preceding \red\green\blue) produces a nil entry (auto color).
    func parseColorTable(_ state: inout ParserState) -> [RtfColor?] {
        var colors: [RtfColor?] = []
        var red: UInt8? = nil
        var green: UInt8? = nil
        var blue: UInt8? = nil
        var hasComponents = false

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .controlWord(let name, let param):
                state.advance()
                switch name {
                case "red":
                    red = UInt8(clamping: param ?? 0)
                    hasComponents = true
                case "green":
                    green = UInt8(clamping: param ?? 0)
                    hasComponents = true
                case "blue":
                    blue = UInt8(clamping: param ?? 0)
                    hasComponents = true
                default:
                    break
                }

            case .text(let text):
                state.advance()
                // Semicolons in text tokens delimit color entries
                for ch in text {
                    if ch == ";" {
                        if hasComponents {
                            colors.append(RtfColor(
                                red: red ?? 0,
                                green: green ?? 0,
                                blue: blue ?? 0
                            ))
                        } else {
                            colors.append(nil)
                        }
                        red = nil
                        green = nil
                        blue = nil
                        hasComponents = false
                    }
                }

            case .groupClose:
                // End of color table group — don't consume, caller handles
                return colors

            default:
                state.advance()
            }
        }
        return colors
    }

    // MARK: - Stylesheet

    /// Parses `{\stylesheet{\s0 Normal;}{\s1\qc Heading;}}`.
    /// The `\stylesheet` control word has already been consumed.
    func parseStylesheet(_ state: inout ParserState) -> [RtfStyleDefinition] {
        var styles: [RtfStyleDefinition] = []
        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                state.advance()
                if let entry = parseStyleEntry(&state) {
                    styles.append(entry)
                }
            case .groupClose:
                return styles
            default:
                state.advance()
            }
        }
        return styles
    }

    /// Parses one style entry: `{\s0\qc Heading;}`.
    /// The opening `{` has already been consumed.
    func parseStyleEntry(_ state: inout ParserState) -> RtfStyleDefinition? {
        var styleIndex: Int? = nil
        var basedOn: Int? = nil
        var charFormat = RtfCharacterFormat.default
        var paraFormat = RtfParagraphFormat.default
        var nameText = ""

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .controlWord(let name, let param):
                state.advance()
                switch name {
                case "s":
                    styleIndex = param
                case "sbasedon":
                    basedOn = param
                case "b":
                    charFormat.bold = (param ?? 1) != 0
                case "i":
                    charFormat.italic = (param ?? 1) != 0
                case "fs":
                    if let p = param { charFormat.fontSize = Double(p) }
                case "ql":
                    paraFormat.alignment = .left
                case "qr":
                    paraFormat.alignment = .right
                case "qc":
                    paraFormat.alignment = .center
                case "qj":
                    paraFormat.alignment = .justify
                default:
                    break
                }

            case .text(let text):
                state.advance()
                nameText += text

            case .groupClose:
                state.advance()
                guard let idx = styleIndex else { return nil }
                var styleName = nameText
                while styleName.hasSuffix(";") {
                    styleName = String(styleName.dropLast())
                }
                styleName = styleName.trimmingCharacters(in: .whitespaces)
                return RtfStyleDefinition(
                    index: idx, name: styleName, basedOn: basedOn,
                    characterFormat: charFormat, paragraphFormat: paraFormat
                )

            case .groupOpen:
                // Nested group — skip
                state.advance()
                skipToGroupClose(&state)
                continue

            default:
                state.advance()
            }
        }
        return nil
    }

    // MARK: - Info (Metadata)

    /// Parses `{\info{\title My Title}{\author Jane}}`.
    /// The `\info` control word has already been consumed.
    func parseInfo(_ state: inout ParserState) -> RtfDocumentMetadata {
        var title: String? = nil
        var author: String? = nil
        var subject: String? = nil
        var keywords: String? = nil
        var creationDate: String? = nil
        var revisionDate: String? = nil

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                state.advance()
                // Expect a control word identifying the info field
                if !state.isAtEnd, case .controlWord(let name, _) = state.currentToken.kind {
                    state.advance()
                    let text = collectText(&state)
                    switch name {
                    case "title":
                        title = text
                    case "author":
                        author = text
                    case "subject":
                        subject = text
                    case "keywords":
                        keywords = text
                    case "creatim":
                        creationDate = text
                    case "revtim":
                        revisionDate = text
                    default:
                        break
                    }
                    // The collectText loop stops before groupClose; consume it
                    if !state.isAtEnd, case .groupClose = state.currentToken.kind {
                        state.advance()
                    }
                } else {
                    skipToGroupClose(&state)
                }

            case .groupClose:
                // End of info group — don't consume, caller handles
                return RtfDocumentMetadata(
                    title: title, author: author, subject: subject,
                    keywords: keywords, creationDate: creationDate, revisionDate: revisionDate
                )

            default:
                state.advance()
            }
        }
        return RtfDocumentMetadata(
            title: title, author: author, subject: subject,
            keywords: keywords, creationDate: creationDate, revisionDate: revisionDate
        )
    }

    // MARK: - Helpers

    /// The character that `\uN` stands for, or `nil` when N stands for none. Negative numbers are signed 16-bit values.
    func unicodeScalar(_ number: Int) -> Unicode.Scalar? {
        guard number < 0 else { return Unicode.Scalar(number) }
        return Int16(exactly: number).flatMap { Unicode.Scalar(UInt16(bitPattern: $0)) }
    }

    /// Collects text tokens until a group close is reached. Does NOT consume the closing `}`.
    func collectText(_ state: inout ParserState) -> String {
        var result = ""
        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .text(let text):
                result += text
                state.advance()
            case .hexByte(let value):
                result += String(UnicodeScalar(value))
                state.advance()
            case .controlWord(let name, let param):
                // Some control words produce text (e.g. \par -> newline)
                state.advance()
                switch name {
                case "par", "line":
                    result += "\n"
                case "tab":
                    result += "\t"
                case "u":
                    if let p = param, let scalar = unicodeScalar(p) {
                        result += String(scalar)
                    }
                default:
                    break
                }
            case .controlSymbol(let ch):
                state.advance()
                switch ch {
                case "{": result += "{"
                case "}": result += "}"
                case "\\": result += "\\"
                default: break
                }
            case .groupClose:
                return result
            case .groupOpen:
                // Skip nested groups within text collection
                state.advance()
                skipToGroupClose(&state)
            case .newline:
                state.advance()
            default:
                state.advance()
            }
        }
        return result
    }

    /// Skips tokens until the matching group close, tracking nested groups.
    /// The opening `{` has already been consumed.
    func skipToGroupClose(_ state: inout ParserState) {
        var depth = 1
        while !state.isAtEnd && depth > 0 {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                depth += 1
            case .groupClose:
                depth -= 1
            default:
                break
            }
            state.advance()
        }
    }
}
