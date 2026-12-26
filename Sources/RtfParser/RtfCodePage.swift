import Foundation

/// A code page: which characters the bytes from 0x80 on stand for. The bytes below are ASCII in all of them.
struct RtfCodePage: Sendable {
    static let western = 1252

    private let number: Int
    private let encoding: String.Encoding
    /// The characters found so far, by their bytes.
    private var characters: [UInt32: String?] = [:]

    /// `nil`: the code page is not supported.
    init?(_ number: Int) {
        // 819 is the name of the RTF specification for the western Windows characters. Foundation has names for Johab (1361)
        // and UTF-7 (65000), but no text can be read with them.
        let known = number == 819 ? Self.western : number
        guard known != 1361, known != 65000, let id = UInt32(exactly: known) else { return nil }
        let encoding = CFStringConvertWindowsCodepageToEncoding(id)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        self.number = known
        self.encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        guard String(bytes: [0x41], encoding: self.encoding) == "A" else { return nil }
    }

    /// The code page for the N of `\fcharsetN`. `nil`: N names none, as 1 for the default one.
    static func number(ofCharset charset: Int) -> Int? {
        switch charset {
        case 0: 1252
        case 77: 10000
        case 78: 10001
        case 79: 10003
        case 80: 10008
        case 81: 10002
        case 83: 10005
        case 84: 10004
        case 85: 10006
        case 86: 10081
        case 87: 10021
        case 88: 10029
        case 89: 10007
        case 128: 932
        case 129: 949
        case 130: 1361
        case 134: 936
        case 136: 950
        case 161: 1253
        case 162: 1254
        case 163: 1258
        case 177: 1255
        case 178: 1256
        case 186: 1257
        case 204: 1251
        case 222: 874
        case 238: 1250
        case 254: 437
        case 255: 850
        default: nil
        }
    }

    /// How many bytes a character may have that begins with `byte`.
    func length(from byte: UInt8) -> Int {
        switch number {
        case 932, 10001: (0x81...0x9F).contains(byte) || (0xE0...0xFC).contains(byte) ? 2 : 1
        case 936, 949, 950, 10002, 10003, 10008: (0x81...0xFE).contains(byte) ? 2 : 1
        case 65001: byte < 0xC2 ? 1 : byte < 0xE0 ? 2 : byte < 0xF0 ? 3 : 4
        default: 1
        }
    }

    /// The character that the bytes stand for, or `nil` for none.
    mutating func character(_ bytes: [UInt8]) -> String? {
        let key = bytes.reduce(0) { $0 << 8 | UInt32($1) }
        if let known = characters[key] { return known }
        let character = String(bytes: bytes, encoding: encoding).flatMap { $0.isEmpty ? nil : $0 }
        characters[key] = .some(character)
        return character
    }
}
