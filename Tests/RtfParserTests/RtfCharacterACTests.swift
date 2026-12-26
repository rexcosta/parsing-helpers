import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

/// The ways to write a character: as a byte of a code page, as a number, as a word and as a symbol.
final class RtfCharacterACTests: XCTestCase {
    private let parser = RtfParser()

    private static let fonts = "{\\fonttbl{\\f0\\fswiss\\fcharset0 Arial;}{\\f1\\fswiss\\fcharset204 Arial Cyr;}{\\f2\\fmodern\\fcharset128 Mincho;}"
        + "{\\f3\\froman\\fcharset2 Symbol;}{\\f4\\fnil\\fcharset2 Wingdings;}{\\f5\\fnil Plain;}{\\f6\\fnil\\fcharset1 Default;}"
        + "{\\f7\\fnil\\cpg1253 Greek;}{\\f8\\fnil\\fcharset204\\cpg1253 Both;}{\\f9\\fnil\\fcharset1\\cpg1253 Default Greek;}}"

    /// The text of the body: a line for each paragraph and each row, and `|` behind each cell.
    private func text(of document: RtfDocument) -> String {
        document.body.map { block in
            switch block {
            case .paragraph(let paragraph), .footnote(let paragraph):
                return paragraph.runs.map(\.text).joined()
            case .table(let table):
                return table.rows.map { row in
                    row.cells.map { $0.paragraphs.flatMap(\.runs).map(\.text).joined() + "|" }.joined()
                }.joined(separator: "\n")
            default:
                return ""
            }
        }.joined(separator: "\n")
    }

    /// Checks the text of `{\rtf1` + source + `}`, and that there is no message about it.
    private func check(_ source: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let result = parser.parse("{\\rtf1" + source + "}")
        XCTAssertEqual(text(of: result.value!), expected, source, file: file, line: line)
        XCTAssertEqual(result.diagnostics.map(\.message), [], source, file: file, line: line)
    }

    /// Checks the text of `{\rtf1` + source + `}`, and the codes of all messages about it.
    private func check(_ source: String, _ expected: String, codes: [RtfDiagnosticCode], file: StaticString = #filePath, line: UInt = #line) {
        let result = parser.parse("{\\rtf1" + source + "}")
        XCTAssertEqual(text(of: result.value!), expected, source, file: file, line: line)
        XCTAssertEqual(result.diagnostics.map(\.code), codes.map(\.rawValue), source, file: file, line: line)
        XCTAssertTrue(result.diagnostics.allSatisfy { $0.severity == .warning }, source, file: file, line: line)
    }

    // MARK: - Code Pages

    // AC-SYM-010, AC-SYM-011: \'hh is a byte in the code page of the document
    func test_codePageOfTheDocument() {
        check("\\ansi\\ansicpg1252 It\\'92s 5 \\'80 \\'96 x", "It’s 5 € – x")
        check("\\ansi\\ansicpg1251 \\'cf\\'f0\\'e8", "При")
        check("\\ansicpg1250\\ansi \\'b9\\'9c", "ąś")
        check("\\ansi \\'92\\'e9", "’é")
        check(" \\'92\\'e9", "’é")
        check("\\mac \\'8e\\'d5", "é’")
        check("\\pc \\'82\\'e1", "éß")
        check("\\pca \\'82\\'9b", "éø")
        check("\\mac\\ansicpg1253 \\'e1", "α")
        check("\\ansi\\ansicpg65001 \\'d0\\'9f\\'e2\\'82\\'ac\\'f0\\'9f\\'98\\'80", "П€😀")
        check("\\ansi\\ansicpg819 \\'80\\'e9", "€é") // in RTF, 819 is another name of 1252
        check("\\mac\\ansi \\'92\\'e9", "’é")
    }

    // AC-SYM-010: ASCII and the letters from U+00A0 on are the same as before
    func test_westernLetters() {
        for byte in Array(0x20...0x7E) + Array(0xA0...0xFF) {
            check("\\'" + String(byte, radix: 16), String(UnicodeScalar(UInt8(byte))))
        }
    }

    // AC-SYM-012: the code page of the current font
    func test_codePageOfTheFont() {
        let head = "\\ansi\\ansicpg1252" + Self.fonts
        check(head + "\\f1 \\'cf\\'f0\\'e8", "При")
        check(head + "\\f1 \\'cf{\\f0 \\'cf}\\'cf", "ПÏП")
        check(head + "{\\f1 \\'cf}\\'cf", "ПÏ")
        check(head + "\\f7 \\'e1", "α")
        check(head + "\\f8 \\'cf", "П") // \fcharset counts more than \cpg
        check(head + "\\f9 \\'e1", "α") // \fcharset1 says nothing
    }

    // AC-SYM-012: every \fcharsetN of the RTF specification that has a code page. The one of the document has other characters there
    func test_characterSetsOfFonts() {
        for (charset, source, expected) in [
            (0, "\\'e4", "ä"), (77, "\\'8a", "ä"), (78, "\\'82\\'a0", "あ"), (79, "\\'b0\\'a1", "가"), (80, "\\'b0\\'a1", "啊"), (81, "\\'a4@", "一"), (83, "\\'e0", "א"),
            (84, "\\'c7", "ا"), (85, "\\'e1", "α"), (86, "\\'dd", "ı"), (87, "\\'a1", "ก"), (88, "\\'8b", "č"), (89, "\\'80", "А"), (128, "\\'82\\'a0", "あ"), (129, "\\'b0\\'a1", "가"),
            (134, "\\'b0\\'a1", "啊"), (136, "\\'a4@", "一"), (161, "\\'e1", "α"), (162, "\\'fd", "ı"), (163, "\\'f5", "ơ"), (177, "\\'e0", "א"), (178, "\\'c7", "ا"), (186, "\\'e8", "č"),
            (204, "\\'c0", "А"), (222, "\\'a1", "ก"), (238, "\\'e8", "č"), (254, "\\'9b", "¢"), (255, "\\'9b", "ø"),
        ] {
            check("\\ansi\\ansicpg737{\\fonttbl{\\f1\\fcharset\(charset) A;}}\\f1 \(source)", expected)
            XCTAssertNotEqual(text(of: parser.parse("{\\rtf1\\ansi\\ansicpg737 \(source)}").value!), expected, "\(charset)")
        }
    }

    // AC-SYM-012: these words say something about a font only in the font table
    func test_characterSetOutsideOfTheFontTable() {
        XCTAssertEqual(text(of: parser.parse("{\\rtf1\\ansi\\ansicpg1252{\\fonttbl{\\f1 A;}}\\f1\\fcharset204 \\'cf\\cpg1251 \\'cf}").value!), "ÏÏ")
    }

    // AC-SYM-012: a font without a code page has the one of the document
    func test_fontWithoutCodePage() {
        let head = "\\ansi\\ansicpg1251" + Self.fonts
        check(head + "\\'cf\\f5 \\'cf\\f6 \\'cf\\f0 \\'cf", "ПППÏ")
        let unknown = parser.parse("{\\rtf1" + head + "\\f99 \\'cf}")
        XCTAssertEqual(text(of: unknown.value!), "П")
    }

    // AC-SYM-012: \plain goes back to the font of \deff
    func test_codePageOfTheDefaultFont() {
        check("\\ansi\\ansicpg1252\\deff1" + Self.fonts + "\\f0 \\'cf\\plain \\'cf", "ÏП")
        check("\\ansi\\ansicpg1252" + Self.fonts + "\\f1 \\'cf\\plain \\'cf", "ПÏ")
    }

    // AC-SYM-013: a character of two bytes
    func test_charactersOfTwoBytes() {
        check("\\ansi\\ansicpg932 \\'83\\'41\\'82\\'a0", "アあ")
        check("\\ansi\\ansicpg932 \\'83A\\'83B1", "アィ1") // the second byte as a plain letter
        check("\\ansi\\ansicpg932 \\'83\\'5c\\'83\\\\\\'83\\{\\'83\\}", "ソソボマ") // or as a symbol
        check("\\ansi\\ansicpg932 \\'b1\\'b2x", "ｱｲx") // these have one byte
        check("\\ansi\\ansicpg932 \\'83\n\\'41", "ア")
        check("\\ansi\\ansicpg936 \\'c4\\'e3\\'ba\\'c3", "你好")
        check("\\ansi\\ansicpg949 \\'b0\\'a1", "가")
        check("\\ansi\\ansicpg950 \\'a7A\\'a6n", "你好")
        check("\\ansi\\ansicpg1252" + Self.fonts + "\\f2 \\'83A\\'e9\\'81\\f0 \\'e9", "ア驕é")
    }

    // AC-SYM-013: it is one run, at its first byte
    func test_runOfACharacterOfTwoBytes() {
        let result = parser.parse("{\\rtf1\\ansicpg932 \\'83Ab}")
        guard case .paragraph(let paragraph) = result.value!.body.first else { return XCTFail("Expected paragraph") }
        XCTAssertEqual(paragraph.runs.map(\.text), ["ア", "b"])
        guard case .paragraph(let short) = parser.parse("{\\rtf1\\ansicpg932 \\'b1b}").value!.body.first else { return XCTFail("Expected paragraph") }
        XCTAssertEqual(short.runs.map(\.text), ["ｱ", "b"]) // this one has a single byte
        XCTAssertEqual(result.tokens.map(\.literal), ["{", "\\rtf1", "\\ansicpg932", "\\'83", "Ab", "}", ""])
    }

    // AC-SYM-014: the letters of a symbol font are signs
    func test_symbolFonts() {
        let head = "\\ansi\\ansicpg1252" + Self.fonts
        check(head + "{\\f3 \\'b7 a\\'e5}a", "• α∑a")
        check(head + "5 {\\f3 m}m", "5 μm")
        check(head + "{\\f4 \\'a7 l\\'fc}l", "\u{F0A7} \u{F06C}\u{F0FC}l") // no table: as Word shows them
        check(head + "{\\f3\\u-3913 ?}", "\u{F0B7}")
        check(head + "{\\f4 Symbol}", "\u{F053}\u{F079}\u{F06D}\u{F062}\u{F06F}\u{F06C}") // a word of the text, and not the name of the font
        XCTAssertEqual(parser.parse("{\\rtf1" + head + "}").value?.fontTable.fontName(at: 3), "Symbol")
        XCTAssertEqual(parser.parse("{\\rtf1" + head + "{\\stylesheet{\\s1\\f3 Signs;}}}").value?.stylesheet.styles.first?.name, "Signs")
    }

    // AC-SYM-018: a byte that stands for no character
    func test_byteWithoutCharacter() {
        check("\\ansi a\\'81b", "a\u{FFFD}b", codes: [.undecodableCharacter])
        check("\\ansi\\ansicpg932 \\'83 x\\'83", "\u{FFFD} x\u{FFFD}", codes: [.undecodableCharacter, .undecodableCharacter])
        check("\\ansi\\ansicpg65001 \\'d0x", "\u{FFFD}x", codes: [.undecodableCharacter])
        check("\\ansi\\ansicpg936 \\'ba你", "\u{FFFD}你", codes: [.undecodableCharacter]) // a second byte is a letter of ASCII
        check("\\ansi\\ansicpg932 \\'83\\~", "\u{FFFD}\u{A0}", codes: [.undecodableCharacter]) // or one of the signs \, { and }
        // Not in a part that the parser leaves out
        XCTAssertEqual(parser.parse("{\\rtf1{\\*\\other \\'81} a}").diagnostics.map(\.code), [RtfDiagnosticCode.skippedUnknownDestination.rawValue])
    }

    // AC-SYM-018: a code page that is not supported counts as missing. One message says so, if a byte needs it
    func test_unsupportedCodePage() {
        check("\\ansi\\ansicpg708 \\'e9\\'e8", "éè", codes: [.unsupportedCodePage])
        check("\\mac\\ansicpg708 \\'8e", "é", codes: [.unsupportedCodePage])
        check("\\ansi\\ansicpg1251{\\fonttbl{\\f0\\cpg710 A;}}\\f0 \\'cf\\'cf", "ПП", codes: [.unsupportedCodePage])
        check("\\ansi\\ansicpg1251{\\fonttbl{\\f0\\fcharset130 A;}}\\f0 \\'cf", "П", codes: [.unsupportedCodePage]) // Johab
        for codePage in [37, 1361, 65000, 99999] { // EBCDIC, Johab, UTF-7, and none at all
            check("\\ansi\\ansicpg\(codePage) \\'e9", "é", codes: [.unsupportedCodePage])
        }
        check("\\ansi\\ansicpg708 e\\'5f", "e_")
        check("\\ansi\\ansicpg0 \\'e9", "é") // 0: the usual one
        let source = "{\\rtf1\\ansicpg708 \\'e9}"
        assertRangeSubstring(parser.parse(source).diagnostics.all.first?.range ?? .empty, in: source, equals: "\\ansicpg708 ")
    }

    // MARK: - Numbers

    // AC-SYM-015: behind \uN stands one character for old readers
    func test_textForOldReaders() {
        check("\\ansi It\\u8217\\'92s", "It’s")
        check("\\ansi It\\u8217?s", "It’s")
        check("\\ansi It\\u8217 s!", "It’!") // the space ends the word, so the s is for old readers
        check("\\ansi It\\u8217\\'92\\'e9", "It’é")
        check("\\ansi \\u233\\\\\\u233\\{\\u233\\~a", "éééa")
        check("\\ansi \\u8212\\emdash\\u8217\\rquote a", "—’a")
        check("\\ansi \\u233\n?a", "éa")
    }

    // AC-SYM-015: \ucN says how many there are, for its group
    func test_lengthOfTheTextForOldReaders() {
        check("\\ansi\\uc1 It\\u8217\\'92s", "It’s")
        check("\\ansi\\uc0 \\u233 a\\uc1\\u233 ba", "éaéa")
        check("\\ansi\\uc2 \\u12354\\'82\\'a0\\u12354??x", "ああx")
        check("\\ansi\\uc3 \\u233 a\\'62cd", "éd")
        check("\\ansi{\\uc0\\u233 a{\\u233 b\\uc2\\u233 cde}\\u233 f}\\u233 gh", "éaébéeéféh")
    }

    // AC-SYM-015: a brace, and each word that is no character, ends the text for old readers
    func test_endOfTheTextForOldReaders() {
        check("\\ansi \\uc2 {\\u233 a}bc", "ébc")
        check("\\ansi \\uc2 \\u233{a}b", "éab")
        check("\\ansi \\u233\\par a", "é\na")
        check("\\ansi \\u233\\\na", "é\na") // a backslash at the end of the line is a \par too
        check("\\ansi \\u233\\b ab\\b0", "éab")
        check("\\ansi \\u233\\u232 ab", "éèb")
    }

    // AC-SYM-016: a character beyond U+FFFF is two numbers
    func test_pairsOfNumbers() {
        check("\\ansi \\u-10179?\\u-8704?!", "😀!")
        check("\\ansi\\uc0 \\u55357 \\u56832 !", "😀!")
        check("\\ansi \\u-10179\\'5f\n\\u-8704\\'5f\\u-10180?\\u-8439?", "😀🌉")
        check("\\ansi {\\u-10179?}\\b{\\uc2\\u-8704??}!", "😀!") // also with a word or a brace between them
        check("\\ansi {\\u-10179?}\\b\n{\n\\u-8704?}!", "😀!")
        check("\\ansi \\u128512?!", "😀!")
        guard case .paragraph(let paragraph) = parser.parse("{\\rtf1 \\u-10179?\\u-8704?}").value!.body.first else { return XCTFail("Expected paragraph") }
        XCTAssertEqual(paragraph.runs.map(\.text), ["😀"])
    }

    // AC-SYM-009: a number that stands for no character leaves the text for old readers
    func test_numberWithoutCharacter() {
        check("\\ansi a\\u-65537 (b)", "a(b)", codes: [.undecodableCharacter])
        check("\\ansi a\\u1114112{b}", "a\u{FFFD}b", codes: [.undecodableCharacter])
        check("\\ansi a\\u-10179?b", "a?b", codes: [.undecodableCharacter]) // half of a pair
        check("\\ansi a\\u-8704?\\u-10179?b", "a??b", codes: [.undecodableCharacter, .undecodableCharacter])
        check("\\ansi a\\u-8704?\\u-8704?b", "a??b", codes: [.undecodableCharacter, .undecodableCharacter])
        check("\\ansi a\\u-10179?\\u-99999?b", "a??b", codes: [.undecodableCharacter, .undecodableCharacter])
        check("\\ansi a\\u-10179?\\u233?b", "a?éb", codes: [.undecodableCharacter])
        check("\\ansi a\\u-10179?\\bullet\\u-8704?b", "a?•?b", codes: [.undecodableCharacter, .undecodableCharacter])
        check("\\ansi\\uc0 a\\u-10179 b\\u-8704 c", "a\u{FFFD}b\u{FFFD}c", codes: [.undecodableCharacter, .undecodableCharacter])
    }

    // MARK: - Words

    // AC-SYM-017: words that stand for a character
    func test_wordsForCharacters() {
        check("\\ansi \\ldblquote It\\rquote s\\rdblquote \\endash \\lquote a\\rquote\\emdash\\bullet", "“It’s”–‘a’—•")
        check("\\ansi a\\enspace b\\emspace c\\qmspace d", "a\u{2002}b\u{2003}c\u{2005}d")
        check("\\ansi a\\zwj b\\zwnj c\\zwbo d\\zwnbo e\\ltrmark f\\rtlmark g", "a\u{200D}b\u{200C}c\u{200B}d\u{2060}e\u{200E}f\u{200F}g")
    }

    // AC-SYM-017: a tab and a line break stay in the paragraph
    func test_tabAndLine() {
        let document = parser.parse("{\\rtf1 a\\tab b\\line c\\|d}").value!
        XCTAssertEqual(document.body.count, 1)
        XCTAssertEqual(text(of: document), "a\tb\ncd")
    }

    // MARK: - Everywhere

    // AC-SYM-019: in cells
    func test_charactersInCells() {
        check("\\ansi\\ansicpg1251\\trowd\\cellx3000 \\'cf\\~\\{\\u233?\\}\\cell a\\emdash b\\cell\\row", "П\u{A0}{é}|a—b|")
    }

    // AC-SYM-019: in headers, footers and footnotes
    func test_charactersInHeadersAndFootnotes() {
        let content = "\\'cf\\~\\u233?\\{\\emdash\\}"
        let document = parser.parse("{\\rtf1\\ansi\\ansicpg1251{\\header \(content)}{\\footer \(content)}{\\footnote \(content)}}").value!
        let expected = "П\u{A0}é{—}"
        XCTAssertEqual(document.headers.first?.paragraphs.first?.runs.map(\.text).joined(), expected)
        XCTAssertEqual(document.footers.first?.paragraphs.first?.runs.map(\.text).joined(), expected)
        XCTAssertEqual(text(of: document), expected)
    }

    // AC-HDF-011, AC-SYM-012: the font of the body does not go on in a header, a footer or a footnote
    func test_fontAroundAHeader() {
        for word in ["header", "headerf", "headerl", "headerr", "footer", "footerf", "footerl", "footerr", "footnote"] {
            let document = parser.parse("{\\rtf1\\ansi\\ansicpg1252" + Self.fonts + "\\f1 \\'cf{\\\(word) \\'cf}\\'cf}").value!
            var paragraphs = (document.headers + document.footers).flatMap(\.paragraphs)
            if case .footnote(let paragraph)? = document.body.first { paragraphs.append(paragraph) }
            XCTAssertEqual(paragraphs.map { $0.runs.map(\.text).joined() }, ["Ï"], word)
            guard case .paragraph(let body)? = document.body.last else { XCTFail("no paragraph: \(word)"); continue }
            XCTAssertEqual(body.runs.map(\.text), ["П", "П"], word)
        }
    }

    // AC-SYM-019, AC-FNT-010: the name of a font is in its own code page
    func test_charactersInFontNames() {
        let table = parser.parse("{\\rtf1\\ansi\\ansicpg1252{\\fonttbl{\\f0\\fcharset128 \\'82\\'6c\\'82\\'72 \\'96\\'be\\'92\\'a9;}"
            + "{\\f1\\fcharset204 \\'c0;}{\\f2 \\'c0\\u1040?\\rquote;}{\\f3\\fcharset2 Symbol;}}}").value!.fontTable
        XCTAssertEqual(table.entries.map(\.name), ["ＭＳ 明朝", "А", "ÀА’", "Symbol"])
    }

    // AC-SYM-019, AC-STY-006: the name of a style is in the code page of the document
    func test_charactersInStyleNames() {
        let result = parser.parse("{\\rtf1\\ansi\\ansicpg1251" + Self.fonts + "{\\stylesheet{\\s1\\f0 \\'c7\\'e0\\u1075?;}{\\s2\\f3 a\\endash b;}}}")
        XCTAssertEqual(result.value!.stylesheet.styles.map(\.name), ["Заг", "a–b"])
    }

    // AC-SYM-019, AC-MTA-009: the information about the document is in its code page
    func test_charactersInMetadata() {
        let metadata = parser.parse("{\\rtf1\\ansi\\ansicpg1251{\\info{\\title \\'cf\\'f0\\'e8\\~\\u-10179?\\u-8704?}{\\author \\u1071?\\rquote}}}").value!.metadata
        XCTAssertEqual(metadata?.title, "При\u{A0}😀")
        XCTAssertEqual(metadata?.author, "Я’")
        let other = parser.parse("{\\rtf1\\ansi\\ansicpg1252" + Self.fonts + "\\f1{\\info{\\title \\'cf}}}").value!.metadata
        XCTAssertEqual(other?.title, "Ï") // and not in that of the current font
    }

    // AC-MTA-009: \upr holds a text twice, for old readers and as Unicode
    func test_metadataInUnicode() {
        let document = parser.parse("{\\rtf1\\ansi{\\info{\\upr{\\title ???}{\\*\\ud\\uc0{\\title \\u1055 \\u1088 \\u1080 }}}{\\author Jane}}Body}").value!
        XCTAssertEqual(document.metadata?.title, "При")
        XCTAssertEqual(document.metadata?.author, "Jane")
        XCTAssertEqual(text(of: document), "Body")
    }

    // AC-FNT-011: a font table without braces around each font
    func test_fontTableWithoutBraces() {
        let result = parser.parse("{\\rtf1\\ansi\\ansicpg1252{\\fonttbl\\f0\\fswiss\\fcharset0 Helvetica;\\f1\\fnil\\fcharset204 Menlo Regular;}\\f1 \\'cf}")
        XCTAssertEqual(result.value!.fontTable.entries, [
            RtfFontTableEntry(index: 0, name: "Helvetica", family: "swiss", charset: 0),
            RtfFontTableEntry(index: 1, name: "Menlo Regular", family: "nil", charset: 204)
        ])
        XCTAssertEqual(text(of: result.value!), "П")
        XCTAssertEqual(result.diagnostics.map(\.message), [])
    }

    // MARK: - Size

    // The time grows with the length of the text, also when a \uc asks for more characters than there are
    func test_manyCharacters() {
        let texts = [
            String(repeating: "\\'cf\\'f0", count: 20_000), String(repeating: "\\u1055?", count: 20_000),
            "\\uc1000000 " + String(repeating: "\\u-10179 abc\n", count: 20_000), String(repeating: "{\\'83", count: 20_000)
        ]
        for text in texts {
            let time = computingTime { _ = parser.parse("{\\rtf1\\ansi\\ansicpg1251 \(text)}") }
            XCTAssertLessThan(time, .seconds(5), String(text.prefix(20)))
        }
    }
}
