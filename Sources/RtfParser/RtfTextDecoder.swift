import Foundation
import ParserCore

/// Finds the text that each token of a document stands for.
///
/// RTF writes a character as it is, as a byte of a code page (`\'92`), as a number with a text for old readers behind it
/// (`\u8217?`), as a word (`\rquote`) or as a symbol (`\~`). The code page depends on the font. The font and the length
/// of the text for old readers hold for a group. So this goes once over all tokens, before the parser looks at them.
struct RtfTextDecoder: Sendable {

    // MARK: - Internal Types

    /// What holds for a group.
    private struct Group: Sendable {
        var content = Content.text
        var font: Int?
        var fallbackLength = 1
    }

    private enum Content: Sendable {
        case text
        /// `\f` does not choose a font here. It begins one.
        case fontTable
        /// The names of styles and the information about the document. `\f` says nothing about how they are written.
        case names
    }

    private struct Font: Sendable {
        var codePage: Int?
        var isSymbolFont = false
        var isNamedSymbol = false
        var unsupported: Diagnostic?
    }

    /// The beginning of a token, or a place inside of a text.
    private struct Place: Sendable {
        var token: Int
        /// The characters of the token in front of this place.
        var offset = 0
    }

    // MARK: - Words and Symbols

    private static let words: [String: String] = [
        "bullet": "\u{2022}", "endash": "\u{2013}", "emdash": "\u{2014}",
        "lquote": "\u{2018}", "rquote": "\u{2019}", "ldblquote": "\u{201C}", "rdblquote": "\u{201D}",
        "enspace": "\u{2002}", "emspace": "\u{2003}", "qmspace": "\u{2005}",
        "zwj": "\u{200D}", "zwnj": "\u{200C}", "zwbo": "\u{200B}", "zwnbo": "\u{2060}",
        "ltrmark": "\u{200E}", "rtlmark": "\u{200F}"
    ]

    private static let symbols: [Character: String] = [
        "~": "\u{00A0}", // Non-breaking space
        "-": "\u{00AD}", // Optional hyphen (soft hyphen)
        "_": "\u{2011}", // Non-breaking hyphen
        "{": "{", "}": "}", "\\": "\\"
    ]

    /// The signs of the font Symbol: Greek letters and mathematical signs. U+F87F only marks a second form of a sign.
    private static let symbolSigns: [String?] = (0...255).map { byte in
        guard byte >= 0x20 else { return String(UnicodeScalar(UInt8(byte))) }
        return String(bytes: [UInt8(byte)], encoding: .symbol)?.replacingOccurrences(of: "\u{F87F}", with: "")
    }

    // MARK: - Result

    /// The text of each token. `nil`: the token is no text. Empty: an earlier token has its text, or only old readers show it.
    private(set) var texts: [String?]
    /// The bytes and numbers that stand for no character.
    private(set) var undecodable: Set<Int> = []
    /// The code pages that a byte needs and that are not supported.
    private(set) var diagnostics: [Diagnostic] = []

    // MARK: - State

    private let tokens: [RtfToken]
    private var place = Place(token: 0)
    /// The `\uN` that an earlier one has read as the second half of its character.
    private var secondHalf: Int?
    private var group = Group()
    private var groups: [Group] = []
    private var fonts: [Int: Font] = [:]
    private var defaultFont: Int?
    private var codePages: [Int: RtfCodePage] = [:]
    /// The code page for `\ansi`, `\mac`, `\pc` or `\pca`.
    private var characterSet = RtfCodePage.western
    /// The code page of `\ansicpgN`.
    private var ansiCodePage: Int?
    private var unsupportedAnsiCodePage: Diagnostic?

    init(tokens: [RtfToken]) {
        self.tokens = tokens
        texts = Array(repeating: nil, count: tokens.count)
        while place.token < tokens.count { readToken() }
    }

    // MARK: - Reading

    private mutating func readToken() {
        let index = place.token
        switch tokens[index].kind {
        case .groupOpen:
            groups.append(group)
        case .groupClose:
            if let outer = groups.popLast() { group = outer }
        case .text(let text):
            texts[index] = readText(place.offset == 0 ? text : String(text.unicodeScalars.dropFirst(place.offset)))
        case .hexByte(let byte):
            return readByte(byte)
        case .controlWord("u", let number?):
            return readNumber(number)
        case .controlWord(let name, let number):
            texts[index] = Self.words[name]
            readWord(name, number)
        case .controlSymbol(let symbol):
            texts[index] = Self.symbols[symbol]
        case .binaryData, .newline, .eof:
            break
        }
        place = Place(token: index + 1)
    }

    private mutating func readWord(_ name: String, _ number: Int?) {
        switch name {
        case "ansi": characterSet = RtfCodePage.western
        case "mac":  characterSet = 10000
        case "pc":   characterSet = 437
        case "pca":  characterSet = 850
        case "ansicpg":
            ansiCodePage = supported(number)
            unsupportedAnsiCodePage = ansiCodePage == nil ? unsupported(number) : nil
        case "deff":
            defaultFont = number
        case "uc":
            group.fallbackLength = max(0, number ?? 1)

        // Fonts
        case "f":
            group.font = number
            if group.content == .fontTable, let number { fonts[number] = Font() }
        case "plain":
            group.font = defaultFont
        case "fcharset":
            guard let number, group.content == .fontTable, let font = group.font else { return }
            fonts[font]?.isSymbolFont = number == 2
            // 1 says nothing, so \cpg counts then
            guard let codePage = RtfCodePage.number(ofCharset: number) else { return }
            setCodePage(codePage, ofFont: font)
        case "cpg":
            guard group.content == .fontTable, let font = group.font, fonts[font]?.codePage == nil else { return }
            setCodePage(number, ofFont: font)

        // Destinations
        case "fonttbl":
            group.content = .fontTable
            group.font = nil
        case "stylesheet", "info":
            group.content = .names
        case "header", "headerf", "headerl", "headerr", "footer", "footerf", "footerl", "footerr", "footnote":
            group.font = nil
        default:
            break
        }
    }

    // MARK: - Texts and Bytes

    private mutating func readText(_ text: String) -> String {
        if group.content == .fontTable, let font = group.font, text.hasPrefix("Symbol") { fonts[font]?.isNamedSymbol = true }
        guard let font = symbolFont else { return text }
        return text.unicodeScalars.map { UInt8(exactly: $0.value).flatMap { Self.sign($0, in: font) } ?? String($0) }.joined()
    }

    /// Reads a character that begins with `byte` at the current place.
    private mutating func readByte(_ byte: UInt8) {
        let index = place.token
        place = Place(token: index + 1)
        if let font = symbolFont {
            texts[index] = Self.sign(byte, in: font)
        } else if byte < 0x80 {
            texts[index] = String(UnicodeScalar(byte))
        } else {
            let codePage = currentCodePage()
            if let (character, end) = longCharacter(from: byte, in: codePage) {
                texts[index] = character
                skip(to: end)
            } else {
                texts[index] = codePages[codePage]?.character([byte])
            }
        }
        if texts[index] == nil {
            texts[index] = "\u{FFFD}"
            undecodable.insert(index)
        }
    }

    /// The character of several bytes that begins with `byte` and goes on at the current place, and where it ends.
    /// The second of two bytes may be a plain letter.
    private mutating func longCharacter(from byte: UInt8, in codePage: Int) -> (String, end: Place)? {
        let length = codePages[codePage]?.length(from: byte) ?? 1
        guard length > 1 else { return nil }
        var bytes = [byte], end = place
        while bytes.count < length {
            switch tokens[end.token].kind {
            case .hexByte(let next):
                bytes.append(next)
            case .text(let text):
                guard length == 2, let next = text.utf8.first, next < 0x80 else { return nil }
                bytes.append(next)
                end.offset = 1
            case .controlSymbol(let symbol):
                guard "\\{}".contains(symbol), let next = symbol.asciiValue else { return nil }
                bytes.append(next)
            case .newline:
                break
            default:
                return nil
            }
            if end.offset == 0 { end.token += 1 }
        }
        return codePages[codePage]?.character(bytes).map { ($0, end) }
    }

    // MARK: - Numbers

    /// Reads the character with the number `number`, and skips the text for old readers behind it.
    private mutating func readNumber(_ number: Int) {
        let index = place.token
        place = Place(token: index + 1)
        let (end, length) = fallback(from: place)
        if index == secondHalf {
            texts[index] = ""
            skip(to: end)
        } else if let character = Self.character(number) {
            texts[index] = character
            skip(to: end)
        } else if let (second, half) = nextNumber(from: end), let character = Self.character(number, half) {
            texts[index] = character
            secondHalf = second
            skip(to: end)
        } else {
            // Then the text for old readers is all there is
            texts[index] = length == 0 ? "\u{FFFD}" : ""
            undecodable.insert(index)
        }
    }

    /// The next `\uN`, if there is no text in front of it.
    private func nextNumber(from start: Place) -> (index: Int, number: Int)? {
        guard start.offset == 0 else { return nil }
        for index in start.token..<tokens.count {
            switch tokens[index].kind {
            case .controlWord("u", let number?): return (index, number)
            case .controlWord(let name, _) where Self.words[name] == nil: break
            case .groupOpen, .groupClose, .newline: break
            default: return nil
            }
        }
        return nil
    }

    /// The text for old readers that begins at `start`: where it ends, and how many characters it has. A byte, a symbol and
    /// a word count as one. A brace ends it, and so does a word that is no character: a missing text must not cost a `\par`.
    private func fallback(from start: Place) -> (end: Place, length: Int) {
        var end = start, length = 0
        while true {
            let missing = group.fallbackLength - length
            switch tokens[end.token].kind {
            case .newline:
                break
            case .text(let text):
                guard text.unicodeScalars.dropFirst(missing).isEmpty else { return (Place(token: end.token, offset: missing), length + missing) }
                length += text.unicodeScalars.count
            case .hexByte where missing > 0:
                length += 1
            case .controlWord(let name, _) where missing > 0 && Self.words[name] != nil:
                length += 1
            case .controlSymbol(let symbol) where missing > 0 && Self.symbols[symbol] != nil:
                length += 1
            default:
                return (end, length)
            }
            end.token += 1
        }
    }

    /// Goes on at `end`. The tokens in front of it have no text of their own.
    private mutating func skip(to end: Place) {
        for index in place.token..<end.token {
            if case .newline = tokens[index].kind { continue }
            texts[index] = ""
        }
        place = end
    }

    // MARK: - Characters

    /// The character that `\uN` stands for, or `nil` for none. Negative numbers are signed 16-bit values.
    private static func character(_ number: Int) -> String? {
        guard number < 0 else { return Unicode.Scalar(number).map(String.init) }
        return Int16(exactly: number).flatMap { Unicode.Scalar(UInt16(bitPattern: $0)) }.map(String.init)
    }

    /// The character beyond U+FFFF that two numbers stand for together, or `nil` for none.
    private static func character(_ first: Int, _ second: Int) -> String? {
        let units = [first, second].compactMap { UInt16(exactly: $0) ?? Int16(exactly: $0).map(UInt16.init(bitPattern:)) }
        guard units.count == 2, UTF16.isLeadSurrogate(units[0]), UTF16.isTrailSurrogate(units[1]) else { return nil }
        return String(decoding: units, as: UTF16.self)
    }

    /// The sign that a byte stands for in a symbol font. Only for Symbol itself there is a table. As in Word, the signs of
    /// other fonts, such as Wingdings, are in the private area from U+F000 on, where these fonts have them.
    private static func sign(_ byte: UInt8, in font: Font) -> String? {
        guard !font.isNamedSymbol, byte > 0x20 else { return symbolSigns[Int(byte)] }
        return Unicode.Scalar(0xF000 + UInt32(byte)).map(String.init)
    }

    // MARK: - Fonts and Code Pages

    /// The current font, if it has signs instead of letters.
    private var symbolFont: Font? {
        guard group.content == .text, let font = group.font.flatMap({ fonts[$0] }), font.isSymbolFont else { return nil }
        return font
    }

    /// The code page of the current font, or else the one of the document.
    private mutating func currentCodePage() -> Int {
        if group.content != .names, let index = group.font, let font = fonts[index] {
            if let codePage = font.codePage { return codePage }
            if let unsupported = font.unsupported {
                diagnostics.append(unsupported)
                fonts[index]?.unsupported = nil
            }
        }
        if let unsupported = unsupportedAnsiCodePage {
            diagnostics.append(unsupported)
            unsupportedAnsiCodePage = nil
        }
        return ansiCodePage ?? supported(characterSet) ?? characterSet
    }

    private mutating func setCodePage(_ number: Int?, ofFont font: Int) {
        let codePage = supported(number)
        let message = codePage == nil ? unsupported(number) : nil
        fonts[font]?.codePage = codePage
        fonts[font]?.unsupported = message
    }

    /// The number of a code page that is supported, or `nil`. Loads the code page.
    private mutating func supported(_ number: Int?) -> Int? {
        guard let number else { return nil }
        if codePages[number] == nil { codePages[number] = RtfCodePage(number) }
        return codePages[number] == nil ? nil : number
    }

    /// The message about the code page that the current token names. 0 stands for the usual one.
    private func unsupported(_ number: Int?) -> Diagnostic? {
        guard let number, number != 0 else { return nil }
        return .warning(
            "Code page \(number) is not supported",
            at: tokens[place.token].range,
            code: RtfDiagnosticCode.unsupportedCodePage.rawValue
        )
    }
}
