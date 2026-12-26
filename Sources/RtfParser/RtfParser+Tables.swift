import Foundation
import ParserCore

// MARK: - Font Table, Color Table, Stylesheet, Metadata Parsing

extension RtfParser {

    // MARK: - Font Table

    /// What is known about a font while its entry is read.
    private struct FontEntry {
        var index: Int?
        var family: String?
        var charset: Int?
        var name = ""

        mutating func read(_ word: String, _ param: Int?) {
            switch word {
            case "f":        index = param
            case "fswiss":   family = "swiss"
            case "froman":   family = "roman"
            case "fmodern":  family = "modern"
            case "fscript":  family = "script"
            case "fdecor":   family = "decorative"
            case "ftech":    family = "technical"
            case "fbidi":    family = "bidi"
            case "fnil":     family = "nil"
            case "fcharset": charset = param
            default:         break
            }
        }

        /// The finished entry, without the semicolons and spaces at the end of the name. `nil`: it has no index.
        var result: RtfFontTableEntry? {
            guard let index else { return nil }
            var name = name
            while name.hasSuffix(";") { name.removeLast() }
            return RtfFontTableEntry(index: index, name: name.trimmingCharacters(in: .whitespaces), family: family, charset: charset)
        }
    }

    /// Parses `{\fonttbl{\f0 Times New Roman;}{\f1\fswiss Helvetica;}}`, also without braces around the entries.
    /// The opening `{\fonttbl` has already been consumed. We parse until the closing `}` of the font table group.
    func parseFontTable(_ state: inout ParserState) -> [RtfFontTableEntry] {
        var entries: [RtfFontTableEntry] = []
        var open = FontEntry() // An entry without braces. Only a semicolon ends it

        while !state.isAtEnd {
            let token = state.currentToken
            if let text = state.readText() {
                for character in text {
                    if character == ";" {
                        if let entry = open.result { entries.append(entry) }
                        open = FontEntry()
                    } else {
                        open.name.append(character)
                    }
                }
                continue
            }
            switch token.kind {
            case .groupOpen:
                state.advance()
                if let entry = parseFontEntry(&state) {
                    entries.append(entry)
                }
            case .groupClose:
                // End of font table group — don't consume here, caller handles it
                return entries
            case .controlWord(let name, let param):
                state.advance()
                open.read(name, param)
            default:
                state.advance()
            }
        }
        return entries
    }

    /// Parses one font entry sub-group: `{\f0\fswiss Helvetica;}`.
    /// The opening `{` has already been consumed.
    func parseFontEntry(_ state: inout ParserState) -> RtfFontTableEntry? {
        var entry = FontEntry()

        while !state.isAtEnd {
            let token = state.currentToken
            if let text = state.readText() {
                entry.name += text
                continue
            }
            switch token.kind {
            case .controlWord(let name, let param):
                state.advance()
                entry.read(name, param)

            case .groupClose:
                state.advance() // consume closing `}`
                return entry.result

            case .groupOpen:
                // Nested group within font entry (e.g. {\*\fname ...}) — skip
                state.advance()
                skipToGroupClose(&state)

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
    /// A group inside of the table is read like the rest, but `{\*…}` is left out.
    func parseColorTable(_ state: inout ParserState) -> [RtfColor?] {
        var colors: [RtfColor?] = []
        var red: UInt8? = nil
        var green: UInt8? = nil
        var blue: UInt8? = nil
        var hasComponents = false
        var depth = 0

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

            case .groupOpen:
                state.advance()
                depth += 1
                if state.currentToken.kind == .controlSymbol("*") { skipGroupContent(&state) }

            case .groupClose:
                // End of color table group — don't consume, caller handles
                guard depth > 0, colorTableGoesOn(state) else {
                    for _ in 0..<depth {
                        state.diagnostics.append(.error(
                            "Unclosed group in the color table",
                            at: token.range,
                            code: RtfDiagnosticCode.unclosedGroup.rawValue
                        ))
                    }
                    return colors
                }
                depth -= 1
                state.advance()

            default:
                state.advance()
            }
        }
        return colors
    }

    /// Whether another color or the end of the table follows the brace at this place, which closes a group inside of the table.
    /// Otherwise the brace was meant for the table, and the one for the group is missing.
    private func colorTableGoesOn(_ state: ParserState) -> Bool {
        for token in state.tokens[(state.position + 1)...] {
            switch token.kind {
            case .groupClose:                return true
            case .controlWord(let name, _):  return ["red", "green", "blue"].contains(name)
            case .text(let text):
                if let sign = text.first(where: { $0 != " " }) { return sign == ";" }
            case .groupOpen, .newline:       continue
            default:                         return false
            }
        }
        return false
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
            if let text = state.readText() {
                nameText += text
                continue
            }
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
        var fields: [String: String] = [:]
        // `{\upr{\title ?}{\*\ud{\title …}}}` holds a field for old readers and once more as Unicode, which counts.
        // The fields are read as if these groups were not there.
        var openGroups = 0

        while !state.isAtEnd {
            let token = state.currentToken
            switch token.kind {
            case .groupOpen:
                state.advance()
                if case .controlSymbol("*") = state.currentToken.kind { state.advance() }
                // Expect a control word identifying the info field
                if case .controlWord(let name, _) = state.currentToken.kind {
                    state.advance()
                    if name == "upr" || name == "ud" {
                        openGroups += 1
                        continue
                    }
                    fields[name] = name == "creatim" || name == "revtim" ? collectDate(&state) : collectText(&state)
                    // The collectText loop stops before groupClose; consume it
                    if !state.isAtEnd, case .groupClose = state.currentToken.kind {
                        state.advance()
                    }
                } else {
                    skipToGroupClose(&state)
                }

            case .groupClose:
                // End of info group — don't consume, caller handles
                guard openGroups > 0 else { return metadata(fields) }
                openGroups -= 1
                state.advance()

            default:
                state.advance()
            }
        }
        return metadata(fields)
    }

    /// The date of `{\creatim\yr2026\mo12\dy26\hr13\min5}` in the form of ISO 8601: `2026-12-26T13:05:00`.
    /// A number that is missing or not valid is left out, and so is what would stand behind it. Without a year, the text of the
    /// group is the date. Does NOT consume the closing `}`.
    private func collectDate(_ state: inout ParserState) -> String? {
        var numbers: [String: Int] = [:]
        for token in state.tokens[state.position...] {
            if token.kind == .groupClose { break }
            if case .controlWord(let name, let number?) = token.kind { numbers[name] = number }
        }
        let text = collectText(&state).trimmingCharacters(in: .whitespacesAndNewlines)

        func number(_ name: String, _ valid: ClosedRange<Int>, ifMissing: Int? = nil) -> Int? {
            (numbers[name] ?? ifMissing).flatMap { valid.contains($0) ? $0 : nil }
        }
        guard let year = number("yr", 1...9999) else { return text.isEmpty ? nil : text }
        var date = String(format: "%04d", year)
        guard let month = number("mo", 1...12) else { return date }
        date += String(format: "-%02d", month)
        guard let day = number("dy", 1...31) else { return date }
        date += String(format: "-%02d", day)
        // 10:00 is often only `\hr10`
        guard ["hr", "min", "sec"].contains(where: { numbers[$0] != nil }), let hour = number("hr", 0...23, ifMissing: 0),
              let minute = number("min", 0...59, ifMissing: 0), let second = number("sec", 0...59, ifMissing: 0)
        else { return date }
        return date + String(format: "T%02d:%02d:%02d", hour, minute, second)
    }

    private func metadata(_ fields: [String: String]) -> RtfDocumentMetadata {
        let fields = fields.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return RtfDocumentMetadata(
            title: fields["title"], author: fields["author"], subject: fields["subject"],
            keywords: fields["keywords"], creationDate: fields["creatim"], revisionDate: fields["revtim"]
        )
    }

    // MARK: - Helpers

    /// Collects text tokens until a group close is reached. Does NOT consume the closing `}`.
    func collectText(_ state: inout ParserState) -> String {
        var result = ""
        var depth = 0
        while !state.isAtEnd {
            let token = state.currentToken
            if let text = state.readText() {
                result += text
                continue
            }
            switch token.kind {
            case .controlWord(let name, _):
                // Some control words produce text (e.g. \par -> newline)
                state.advance()
                switch name {
                case "par", "line":
                    result += "\n"
                case "tab":
                    result += "\t"
                default:
                    break
                }
            case .groupClose:
                if depth == 0 { return result }
                depth -= 1
                state.advance()
            case .groupOpen:
                if enterGroup(&state) { depth += 1 }
            default:
                state.advance()
            }
        }
        return result
    }

    /// Goes into the nested group that begins here, or over it if it begins with `\*`. Returns whether it is open now.
    func enterGroup(_ state: inout ParserState) -> Bool {
        state.advance()
        guard state.currentToken.kind == .controlSymbol("*") else { return true }
        skipToGroupClose(&state)
        return false
    }

    /// Skips tokens until the matching group close, tracking nested groups, and consumes the closing `}`.
    /// The opening `{` has already been consumed.
    func skipToGroupClose(_ state: inout ParserState) {
        skipGroupContent(&state)
        state.advance()
    }

    /// Skips the rest of a group, tracking nested groups. Does NOT consume the closing `}`.
    func skipGroupContent(_ state: inout ParserState) {
        var depth = 0
        while !state.isAtEnd {
            switch state.currentToken.kind {
            case .groupOpen:
                depth += 1
            case .groupClose:
                if depth == 0 { return }
                depth -= 1
            default:
                break
            }
            state.advance()
        }
    }
}
