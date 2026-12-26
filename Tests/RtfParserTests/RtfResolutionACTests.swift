import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfResolutionACTests: XCTestCase {
    private let parser = RtfParser()

    // AC-TRN-001
    func test_textRunHasBothFormatAndIndices() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f0 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            let run = para.runs[0]
            XCTAssertNotNil(run.format.fontName)
            XCTAssertNotNil(run.formatIndices.fontIndex)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-002
    func test_fontIndexIsRawInteger() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}{\\f5 Courier;}}\\f5 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 5)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-003
    func test_fontNameResolved() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}{\\f5 Courier;}}\\f5 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].format.fontName, "Courier")
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-004
    func test_colorResolutionPostParse() {
        let result = parser.parse("{\\rtf1{\\colortbl;\\red255\\green0\\blue0;}\\cf1 Red}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].formatIndices.foregroundColorIndex, 1)
            XCTAssertEqual(para.runs[0].format.foregroundColor, RtfColor(red: 255, green: 0, blue: 0))
        } else { XCTFail("Expected paragraph") }
    }

    // AC-TRN-005
    func test_unresolvedIndexLeavesFormatNil() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f99 Hello}")
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertNil(para.runs[0].format.fontName)
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 99)
        } else { XCTFail("Expected paragraph") }
        assertDiagnostic(result.diagnostics, severity: .warning, code: RtfDiagnosticCode.unresolvedFontIndex.rawValue, messageContaining: "99")
    }

    // AC-TRN-006
    func test_indicesPreservedAfterResolution() {
        let result = parser.parse("{\\rtf1{\\fonttbl{\\f0 Arial;}}\\f0 Hello}")
        assertNoErrors(result.diagnostics)
        if case .paragraph(let para) = result.value!.body.first {
            XCTAssertEqual(para.runs[0].format.fontName, "Arial")
            XCTAssertEqual(para.runs[0].formatIndices.fontIndex, 0)
        } else { XCTFail("Expected paragraph") }
    }

    // AC-CLR-011: the automatic color is no missing color
    func test_automaticColor() {
        for table in ["{\\colortbl;\\red255\\green0\\blue0;}", "{\\colortbl\\red255\\green0\\blue0;;}", ""] {
            let empty = table.hasSuffix(";;}") ? 1 : 0
            let result = parser.parse("{\\rtf1\(table)\\cf\(empty)\\cb\(empty) a\\highlight\(empty) b}")
            XCTAssertTrue(result.diagnostics.isEmpty, "\(result.diagnostics)")
            guard case .paragraph(let paragraph) = result.value!.body.first else { return XCTFail("Expected paragraph") }
            XCTAssertEqual(paragraph.runs.map(\.format), [.default, .default])
            XCTAssertEqual(paragraph.runs.map(\.formatIndices.foregroundColorIndex), [empty, empty])
        }
    }

    // AC-REC-008: A group inside of the color table does not end it
    func test_groupsInTheColorTable() {
        let gray = RtfColor(red: 9, green: 9, blue: 9), last = RtfColor(red: 1, green: 2, blue: 3)
        for (entries, colors) in [
            ("{\\red9\\green9\\blue9;}", [nil, gray, last]),
            ("{\\red9\\green9\\blue9};", [nil, gray, last]),
            ("\\red9{\\green9}\\blue9;", [nil, gray, last]),
            ("{{\\red9\\green9\\blue9;}{}}", [nil, gray, last]),
            ("{\\red9\\green9\\blue9;", [nil, gray, last]), // The closing brace is behind the last color.
            ("{;}", [nil, nil, last]),
            ("{}", [nil, last]),
            ("\n{\\red9\\green9\\blue9;}\r\n", [nil, gray, last]),
            ("{\\red9\\green9\\blue9} ;", [nil, gray, last]),
            ("{\\*\\unknown a;{b;}}", [nil, last]),
        ] as [(String, [RtfColor?])] {
            let isClosed = entries.filter { $0 == "{" }.count == entries.filter { $0 == "}" }.count
            let source = "{\\rtf1{\\colortbl;\(entries)\\red1\\green2\\blue3;}\(isClosed ? "" : "}")\\cf\(colors.count - 1) One\\par Two}"
            let result = parser.parse(source)
            XCTAssertEqual(result.value?.colorTable.colors, colors, entries)
            XCTAssertEqual(result.diagnostics.all, [], entries)
            guard case .paragraph(let paragraph)? = result.value?.body.first else { XCTFail("no paragraph: \(entries)"); continue }
            XCTAssertEqual(paragraph.runs.map(\.text), ["One"], entries)
            XCTAssertEqual(paragraph.runs.first?.format.foregroundColor, last, entries)
            XCTAssertEqual(result.value?.body.count, 2, entries)
        }
    }

    // AC-REC-008: If a closing brace is missing in the color table, the content behind it is still read
    func test_unclosedGroupInTheColorTable() {
        for entries in ["{\\red9\\green9\\blue9;", "\\red9{\\green9\\blue9;", "{{\\red9\\green9\\blue9;", "{\\*\\unknown;"] {
            for behind in ["{\\stylesheet{\\s1 Name;}}", "{\\*\\generator x;}", "\n{\\info{\\title T}}\n", "\\pard ", ""] {
                let source = "{\\rtf1{\\colortbl;\\red1\\green2\\blue3;\(entries)}\(behind)\\cf1 One\\par Two}"
                let result = parser.parse(source)
                let runs = (result.value?.body ?? []).flatMap { if case .paragraph(let paragraph) = $0 { paragraph.runs } else { [RtfTextRun]() } }
                XCTAssertEqual(runs.map(\.text), ["One", "Two"], source)
                XCTAssertEqual(runs.first?.format.foregroundColor, RtfColor(red: 1, green: 2, blue: 3), source)
                XCTAssertEqual(Set(result.diagnostics.errors.map(\.code)), [RtfDiagnosticCode.unclosedGroup.rawValue], source)
            }
        }
        // A text that is no `;` cannot be a part of the table
        let result = parser.parse("{\\rtf1{\\colortbl;{\\red9\\green9\\blue9;} One}")
        guard case .paragraph(let paragraph)? = result.value?.body.first else { return XCTFail("no paragraph") }
        XCTAssertEqual(paragraph.runs.map(\.text), [" One"])
        XCTAssertEqual(result.diagnostics.errors.map(\.code), [RtfDiagnosticCode.unclosedGroup.rawValue])
    }

    // AC-REC-008: The color table can be the last group of the document
    func test_colorTableAtTheEnd() {
        let result = parser.parse("{\\rtf1 One{\\colortbl;\\red1\\green2\\blue3;}}")
        XCTAssertEqual(result.value?.colorTable.colors, [nil, RtfColor(red: 1, green: 2, blue: 3)])
        XCTAssertEqual(result.diagnostics.all, [])
    }

    // AC-CLR-008, AC-CLR-011: Without a color table, only the automatic color is known
    func test_colorWithoutATable() {
        for (index, codes) in [(0, []), (1, [RtfDiagnosticCode.unresolvedColorIndex.rawValue])] {
            XCTAssertEqual(parser.parse("{\\rtf1\\cf\(index) One}").diagnostics.map(\.code), codes)
        }
    }

    // AC-FNT-003: The families of the fonts
    func test_familiesOfFonts() {
        let words = ["fnil", "froman", "fswiss", "fmodern", "fscript", "fdecor", "ftech", "fbidi"]
        for (start, end) in [("{", ";}"), ("", ";")] { // with and without braces around each font
            let fonts = words.enumerated().map { "\(start)\\f\($0)\\\($1) A\(end)" }.joined()
            let entries = parser.parse("{\\rtf1{\\fonttbl\(fonts)}}").value!.fontTable.entries
            XCTAssertEqual(entries.map(\.family), ["nil", "roman", "swiss", "modern", "script", "decorative", "technical", "bidi"])
        }
    }

    // AC-MTA-005, AC-MTA-006: The numbers of a date make a text in the form of ISO 8601
    func test_datesInTheInfo() {
        let dates = [
            ("\\yr2026\\mo12\\dy26\\hr13\\min5", "2026-12-26T13:05:00"),
            ("\\yr2026\\mo1\\dy2\\hr3\\min4\\sec5", "2026-01-02T03:04:05"),
            ("\n\\yr2026 \\mo12\n\\dy26", "2026-12-26"),
            ("\\yr2026\\mo12\\dy26\\hr10", "2026-12-26T10:00:00"),
            ("\\yr2026\\mo12\\dy26\\min5", "2026-12-26T00:05:00"),
            ("\\hr13\\min5\\dy26\\mo12\\yr2026", "2026-12-26T13:05:00"),
            ("\\yr2026\\mo12\\dy26\\hr24\\min1", "2026-12-26"),
            ("\\yr2026\\mo13\\dy26\\hr1\\min1", "2026"),
            ("\\yr987\\mo2", "0987-02"),
            (" 26 December 2026", "26 December 2026"),
            ("\\yr0\\mo0\\dy0\\hr0\\min0", nil),
            ("", nil),
        ]
        for (source, date) in dates {
            let metadata = parser.parse("{\\rtf1{\\info{\\title T}{\\creatim\(source)}{\\author A}{\\revtim\(source)}}One}").value!.metadata
            XCTAssertEqual(metadata, RtfDocumentMetadata(title: "T", author: "A", creationDate: date, revisionDate: date), source)
        }
        let metadata = parser.parse("{\\rtf1{\\info{\\creatim\\yr2026}{\\revtim\\yr2027\\mo1\\dy2}}One}").value!.metadata
        XCTAssertEqual(metadata, RtfDocumentMetadata(creationDate: "2026", revisionDate: "2027-01-02")) // each has its own numbers
    }

    // AC-MTA-008
    func test_blanksAroundTheInfo() {
        let metadata = parser.parse("{\\rtf1{\\info{\\title  My title }{\\author\\tab Jane\\par }{\\keywords  }}One}").value!.metadata
        XCTAssertEqual(metadata, RtfDocumentMetadata(title: "My title", author: "Jane", keywords: ""))
        let lines = parser.parse("{\\rtf1{\\info{\\title One\\par two\\line three\\tab four}}}").value!.metadata
        XCTAssertEqual(lines?.title, "One\ntwo\nthree\tfour")
    }

    // AC-STY-004, AC-FNT-005: Many semicolons behind a name do not take long
    func test_manySemicolonsBehindANameInATable() {
        let semicolons = String(repeating: ";", count: 20_000)
        var document: RtfDocument?
        let time = computingTime {
            document = parser.parse("{\\rtf1{\\fonttbl{\\f1 A\(semicolons)}}{\\stylesheet{\\s1 B\(semicolons)}}One}").value
        }
        XCTAssertEqual(document?.fontTable.entries.map(\.name), ["A"])
        XCTAssertEqual(document?.stylesheet.styles.map(\.name), ["B"])
        XCTAssertLessThan(time, .milliseconds(100))
    }

    // AC-MTA-010: The text of nested groups belongs to the field
    func test_groupsInTheInfo() {
        for (field, title) in [
            ("{\\title A {\\b bold} title}", "A bold title"), ("{\\title {A {title}}}", "A title"), ("{\\title {\\*\\unknown x{y}}A title}", "A title"),
            ("{\\title{}A{ title}}", "A title"),
        ] {
            let result = parser.parse("{\\rtf1{\\info\(field){\\author {B}}}One}")
            XCTAssertEqual(result.value?.metadata?.title, title, field)
            XCTAssertEqual(result.value?.metadata?.author, "B", field)
            XCTAssertEqual(result.diagnostics.all, [], field)
            guard case .paragraph(let paragraph)? = result.value?.body.first else { XCTFail("no paragraph: \(field)"); continue }
            XCTAssertEqual(paragraph.runs.map(\.text), ["One"], field)
        }
    }
}
