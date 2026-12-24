import ParserCore

struct RtfLexer: Sendable {
    private let source: String
    private let utf8: String.UTF8View
    private var index: String.UTF8View.Index
    private var offset: Int = 0
    private var line: Int = 0
    private var column: Int = 0
    var diagnostics: DiagnosticCollection

    init(source: String) {
        self.source = source
        self.utf8 = source.utf8
        self.index = source.utf8.startIndex
        self.diagnostics = DiagnosticCollection()
    }

    mutating func tokenize() -> [RtfToken] {
        var tokens: [RtfToken] = []
        while index < utf8.endIndex {
            let byte = utf8[index]
            switch byte {
            case 0x7B: // {
                tokens.append(makeSimpleToken(.groupOpen, literal: "{"))
            case 0x7D: // }
                tokens.append(makeSimpleToken(.groupClose, literal: "}"))
            case 0x5C: // backslash
                tokens.append(scanControlSequence())
            case 0x0D, 0x0A: // \r, \n
                tokens.append(scanNewline())
            default:
                tokens.append(scanText())
            }
        }
        let eofPos = currentPosition()
        let eofRange = SourceRange(start: eofPos, end: eofPos)
        tokens.append(RtfToken(kind: .eof, literal: "", range: eofRange))
        return tokens
    }

    // MARK: - Position Tracking

    private func currentPosition() -> SourcePosition {
        SourcePosition(offset: offset, line: line, column: column)
    }

    private mutating func advance() {
        let byte = utf8[index]
        if byte == 0x0A { // LF
            line += 1
            column = 0
        } else if byte == 0x0D { // CR
            line += 1
            column = 0
            // Check for CRLF
            let next = utf8.index(after: index)
            if next < utf8.endIndex && utf8[next] == 0x0A {
                index = next
                offset += 1
            }
        } else {
            column += 1
        }
        index = utf8.index(after: index)
        offset += 1
    }

    // MARK: - Simple Tokens

    private mutating func makeSimpleToken(_ kind: RtfTokenKind, literal: String) -> RtfToken {
        let start = currentPosition()
        advance()
        let end = currentPosition()
        return RtfToken(kind: kind, literal: literal, range: SourceRange(start: start, end: end))
    }

    // MARK: - Newline Scanning

    private mutating func scanNewline() -> RtfToken {
        let start = currentPosition()
        let byte = utf8[index]
        let startOffset = offset
        advance()
        let end = currentPosition()
        let literal: String
        if byte == 0x0A {
            literal = "\n"
        } else {
            // CR — check if CRLF was consumed (offset advanced by 2)
            literal = (offset - startOffset == 2) ? "\r\n" : "\r"
        }
        return RtfToken(kind: .newline, literal: literal, range: SourceRange(start: start, end: end))
    }

    // MARK: - Text Scanning

    private mutating func scanText() -> RtfToken {
        let start = currentPosition()
        let startIndex = index
        while index < utf8.endIndex {
            let byte = utf8[index]
            if byte == 0x7B || byte == 0x7D || byte == 0x5C || byte == 0x0D || byte == 0x0A {
                break
            }
            advance()
        }
        let text = String(source[startIndex..<index])
        let end = currentPosition()
        return RtfToken(kind: .text(text), literal: text, range: SourceRange(start: start, end: end))
    }

    // MARK: - Control Sequence Dispatch

    private mutating func scanControlSequence() -> RtfToken {
        let start = currentPosition()
        advance() // skip backslash

        guard index < utf8.endIndex else {
            let end = currentPosition()
            diagnostics.append(.error(
                "Unexpected end of input after backslash",
                at: SourceRange(start: start, end: end),
                code: RtfDiagnosticCode.truncatedDocument.rawValue
            ))
            return RtfToken(kind: .text("\\"), literal: "\\", range: SourceRange(start: start, end: end))
        }

        let byte = utf8[index]

        if isASCIILetter(byte) {
            return scanControlWord(start: start)
        }

        if byte == 0x27 { // apostrophe — hex byte \'hh
            return scanHexByte(start: start)
        }

        return scanControlSymbol(start: start, byte: byte)
    }

    // MARK: - Control Word

    private mutating func scanControlWord(start: SourcePosition) -> RtfToken {
        var name = ""
        while index < utf8.endIndex && isASCIILetter(utf8[index]) {
            name.append(Character(UnicodeScalar(utf8[index])))
            advance()
        }

        var param: Int? = nil
        if index < utf8.endIndex && (isASCIIDigit(utf8[index]) || utf8[index] == 0x2D) {
            var numStr = ""
            if utf8[index] == 0x2D {
                numStr.append("-")
                advance()
            }
            while index < utf8.endIndex && isASCIIDigit(utf8[index]) {
                numStr.append(Character(UnicodeScalar(utf8[index])))
                advance()
            }
            if numStr != "-" {
                param = Int(numStr)
            }
        }

        // Consume one trailing space delimiter
        if index < utf8.endIndex && utf8[index] == 0x20 {
            advance()
        }

        let end = currentPosition()
        var literal = "\\" + name
        if let p = param { literal += String(p) }

        // Special-case \bin — binary data escape
        if name == "bin", let p = param {
            return RtfToken(kind: .binaryData(p), literal: literal, range: SourceRange(start: start, end: end))
        }

        return RtfToken(kind: .controlWord(name, param), literal: literal, range: SourceRange(start: start, end: end))
    }

    // MARK: - Control Symbol

    private mutating func scanControlSymbol(start: SourcePosition, byte: UInt8) -> RtfToken {
        let ch = Character(UnicodeScalar(byte))
        advance()
        let end = currentPosition()
        return RtfToken(kind: .controlSymbol(ch), literal: "\\" + String(ch), range: SourceRange(start: start, end: end))
    }

    // MARK: - Hex Byte

    private mutating func scanHexByte(start: SourcePosition) -> RtfToken {
        advance() // skip apostrophe

        guard index < utf8.endIndex else {
            return malformedHex(start: start, literal: "\\'")
        }
        let hi = utf8[index]
        guard let hiVal = hexValue(of: hi) else {
            return malformedHex(start: start, literal: "\\'")
        }
        advance()

        guard index < utf8.endIndex else {
            return malformedHex(start: start, literal: "\\'" + String(Character(UnicodeScalar(hi))))
        }
        let lo = utf8[index]
        guard let loVal = hexValue(of: lo) else {
            return malformedHex(start: start, literal: "\\'" + String(Character(UnicodeScalar(hi))))
        }
        advance()

        let value = hiVal << 4 | loVal
        let end = currentPosition()
        let literal = "\\'" + String(Character(UnicodeScalar(hi))) + String(Character(UnicodeScalar(lo)))
        return RtfToken(kind: .hexByte(value), literal: literal, range: SourceRange(start: start, end: end))
    }

    private mutating func malformedHex(start: SourcePosition, literal: String) -> RtfToken {
        let end = currentPosition()
        let range = SourceRange(start: start, end: end)
        diagnostics.append(.error(
            "Malformed hex byte: expected two hex digits after \\'",
            at: range,
            code: RtfDiagnosticCode.malformedHexByte.rawValue
        ))
        return RtfToken(kind: .text(literal), literal: literal, range: range)
    }

    // MARK: - Character Classification Helpers

    private func isASCIILetter(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    private func isASCIIDigit(_ byte: UInt8) -> Bool {
        byte >= 0x30 && byte <= 0x39
    }

    private func hexValue(of byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }
}
