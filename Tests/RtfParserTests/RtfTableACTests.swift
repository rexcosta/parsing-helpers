import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfTableACTests: XCTestCase {
    private let parser = RtfParser()
    /// The definition of a row with two cells, and the beginning of its first cell.
    private let row = "\\trowd\\cellx3000\\cellx5000\\pard\\intbl "

    /// The body with one entry for each block: a paragraph is its text, a table has its rows in lines and its cells with `|`.
    private func body(_ content: String, file: StaticString = #filePath, line: UInt = #line) -> [String] {
        let result = parser.parse("{\\rtf1" + content + "}")
        assertNoErrors(result.diagnostics, file: file, line: line)
        return result.value!.body.map { block in
            switch block {
            case .paragraph(let paragraph): text(paragraph)
            case .footnote(let paragraph): "footnote " + text(paragraph)
            case .table(let table): "[" + table.rows.map { $0.cells.map { $0.paragraphs.map(text).joined(separator: "¶") }.joined(separator: "|") }.joined(separator: "\n") + "]"
            case .pageBreak: "page"
            default: "?"
            }
        }
    }

    private func text(_ paragraph: RtfParagraph) -> String {
        paragraph.runs.map(\.text).joined()
    }

    private func table(_ content: String) -> RtfTable? {
        for case .table(let table) in parser.parse("{\\rtf1" + content + "}").value!.body { return table }
        return nil
    }

    // MARK: - Rows of One Table

    // AC-TBL-010: what can stand between the rows of a table
    func test_rowsOfOneTable() {
        let last = row + "c\\cell d\\cell\\row"
        for between in ["", "\n", "\r\n\r\n", "\\pard\\plain ", "}\n{\\b ", "\\pard {\\*\\bkmkstart x}{\\*\\bkmkend x}\n", "\\itap0\\pard\\plain\\qc\\lang1033\n"] {
            XCTAssertEqual(body("{" + row + "a\\cell b\\cell\\row" + between + last + "}\\pard after\\par "), ["[a|b\nc|d]", "after"], between)
        }
    }

    // AC-TBL-010: a row without a definition of its own
    func test_rowWithoutDefinition() {
        let content = row + "\\trrh400 a\\cell b\\cell\\row\\pard\\intbl c\\cell d\\cell\\row\\pard after"
        XCTAssertEqual(body(content), ["[a|b\nc|d]", "after"])
        XCTAssertEqual(table(content)?.rows.map { $0.cells.map(\.width) }, [[150, 100], [nil, nil]])
        XCTAssertEqual(table(content)?.rows.map(\.height), [20, nil])
    }

    // AC-TBL-001: a definition begins with nothing of the one before it
    func test_definitionWithoutARow() {
        let found = table("\\trowd\\trrh400\\lastrow\\cellx9000" + row + "a\\cell b\\cell\\row" + row + "c\\cell d\\cell\\row")
        XCTAssertEqual(found?.rows.map { $0.cells.map(\.width) }, [[150, 100], [150, 100]])
        XCTAssertEqual(found?.rows.map(\.height), [nil, nil])
        XCTAssertEqual(body(row), []) // and is no table
    }

    // AC-TBL-010: as Word writes a table, with each definition in front of the cells and once more behind them
    func test_rowsAsWordWritesThem() {
        let definition = "\\trowd \\irow0\\irowband0\\ltrrow\\trgaph108\\trrh300\\trleft-108\\clvertalt\\cltxlrtb\\clftsWidth3\\clwWidth3000\\cellx3000\\clvertalt\\cellx5000"
        func row(_ first: String, _ second: String) -> String {
            definition + "\\pard\\plain \\ltrpar\\ql \\li0\\ri0\\widctlpar\\intbl\\faauto {\\lang1033 \(first)\\cell \(second)\\cell }\\pard \\ql \\li0\\ri0\\widctlpar\\intbl {\\lang1033 "
                + definition + "\\row }"
        }
        let content = "\\pard\\plain {before\\par }" + row("a", "b") + row("c", "d") + "\\pard \\ql \\li0\\ri0\\itap0 {after\\par }"
        let result = parser.parse("{\\rtf1" + content + "}")
        XCTAssertFalse(result.diagnostics.hasErrors)
        XCTAssertEqual(result.value!.body.count, 3)
        guard case .table(let table) = result.value!.body[1] else { return XCTFail("Expected table") }
        XCTAssertEqual(table.rows.map { $0.cells.map { $0.paragraphs.map(text).joined() } }, [["a", "b"], ["c", "d"]])
        XCTAssertEqual(table.rows.map { $0.cells.map(\.width) }, [[150, 100], [150, 100]])
        XCTAssertEqual(table.rows.map(\.height), [15, 15])
    }

    // AC-TBL-010: what ends a table
    func test_endOfATable() {
        let first = row + "a\\cell b\\cell\\row", second = row + "c\\cell d\\cell\\row"
        XCTAssertEqual(body(first + "\\pard\\par " + second), ["[a|b]", "", "[c|d]"])
        XCTAssertEqual(body(first + "\\pard x\\par " + second), ["[a|b]", "x", "[c|d]"])
        XCTAssertEqual(body(first + "\\page " + second), ["[a|b]", "page", "[c|d]"])
        XCTAssertEqual(body(first + "\\pard\\sect " + second), ["[a|b]", "[c|d]"])
        XCTAssertEqual(body(first + "{\\pict\\pngblip 8950}" + second), ["[a|b]", "", "[c|d]"])
        XCTAssertEqual(body(first + "{\\footnote n}" + second), ["[a|b]", "footnote n", "[c|d]"])
        XCTAssertEqual(body(row + "a\\cell b\\cell\\lastrow\\row\n" + second), ["[a|b]", "[c|d]"])
        // But not in the middle of a row
        XCTAssertEqual(body(row + "a\\cell b{\\footnote n}c\\cell\\row"), ["footnote n", "[a|bc]"])
        XCTAssertEqual(body(row + "a\\cell b\\sect c\\cell\\row"), ["[a|bc]"])
    }

    // AC-TBL-011: a text without a \par in front of a row belongs to its first cell, as macOS reads it
    func test_textInFrontOfARow() {
        XCTAssertEqual(body("x " + row + "a\\cell b\\cell\\row y " + row + "c\\cell d\\cell\\row z"), ["[x a|b\ny c|d]", "z"])
    }

    // MARK: - Cells

    // AC-TBL-012: the definition of a row behind its cells
    func test_definitionBehindTheCells() {
        let found = table("\\pard\\intbl a\\cell b\\cell c\\cell\\trowd\\trrh400\\cellx3000\\cellx5000\\row")
        XCTAssertEqual(found?.rows.map { $0.cells.map(\.width) }, [[150, 100, nil]])
        XCTAssertEqual(found?.rows.map(\.height), [20])
    }

    // AC-TBL-013: a table in a cell, as Word and as macOS write it
    func test_tablesInCells() {
        let word = row + "{a\\cell }\\pard\\intbl\\itap2 {n1\\nestcell{\\nonesttables\\par }n2\\nestcell{\\nonesttables\\par }}"
            + "\\pard\\intbl\\itap2 {{\\*\\nesttableprops\\trowd\\trrh99\\cellx3500\\cellx4500\\nestrow}{\\nonesttables\\par }}\\pard\\intbl\\itap1 {b\\cell }\\pard\\intbl {\\row }"
        let mac = "\\itap1" + row + "a\\cell \n\n\\itap2\\trowd\\trrh99\\cellx3500\\cellx4500\n\\pard\\intbl\\itap2 n1\\nestcell \n"
            + "\\pard\\intbl\\itap2 n2\\nestcell \\lastrow\\nestrow\n\\pard\\intbl\\itap1 b\\cell \\row\n"
        for source in [word, mac] {
            XCTAssertEqual(body(source + row + "c\\cell d\\cell\\row"), ["[a|n1\nn2\nb\nc|d]"])
            XCTAssertEqual(table(source)?.rows.map { $0.cells.map(\.width) }, [[150, 100]])
            XCTAssertEqual(table(source)?.rows.map(\.height), [nil])
        }
        // The \pard behind the inner table is enough for the next definition to count, and an inner one never does
        let short = row + "a\\cell\\pard\\intbl\\itap2 n\\nestcell\\cellx9000\\pard\\intbl b\\cell c\\cell\\row" + row + "d\\cell e\\cell\\row"
        XCTAssertEqual(table(short)?.rows.map { $0.cells.map(\.width) }, [[150, 100, nil], [150, 100]])
    }

    // AC-TBL-014: a table without its end keeps all texts
    func test_tableWithoutEnd() {
        XCTAssertEqual(body(row + "a\\cell b"), ["[a|b]"])
        XCTAssertEqual(body(row + "a"), ["[a]"])
        XCTAssertEqual(body(row + "a\\cell b\\cell\\row" + row + "c"), ["[a|b\nc]"])
        XCTAssertEqual(body(row + "a\\cell b\\cell\\pard x\\par y"), ["[a|b]", "x", "y"])
        XCTAssertEqual(body("\\pard\\intbl a"), ["a"])
        XCTAssertEqual(body("\\pard\\intbl a\\cell b"), ["[a|b]"])
        XCTAssertEqual(body("a\\cell b"), ["[a]", "b"]) // no word says that b is in a table
    }

    // AC-TBL-014: without any \intbl, a \pard says nothing about the table
    func test_tableWithoutIntbl() {
        let content = "\\trowd\\cellx3000\\cellx5000\\pard a\\par b\\cell\\pard c\\cell\\row d"
        XCTAssertEqual(body(content), ["[a\nb|c]", "d"])
        XCTAssertEqual(body(row + "x\\cell y\\cell\\row\\pard z\\par " + content), ["[x|y]", "z", "[a\nb|c]", "d"]) // each table for itself
    }

    // AC-EMB-013: a picture in a cell
    func test_pictureInACell() {
        let cells = table(row + "a{\\pict\\pngblip 8950}b\\cell {\\pict\\jpegblip ffd8}{\\object\\objemb 01}\\cell\\row")?.rows.first?.cells
        XCTAssertEqual(cells?.map { $0.paragraphs.map(text) }, [["ab"], [""]])
        XCTAssertEqual(cells?.map { $0.paragraphs.flatMap(\.embeddedContent).map(\.hexPayload) }, [["8950"], ["ffd8", "01"]])
        let header = parser.parse("{\\rtf1{\\header " + row + "{\\pict\\pngblip 8950}\\cell\\cell\\row}}").value!.headers.first
        XCTAssertEqual(header?.paragraphs.map { $0.embeddedContent.map(\.hexPayload) }, [["8950"]])
        XCTAssertEqual(parser.parse("{\\rtf1\\pard\\intbl {\\pict\\pngblip 8950}}").value!.body.count, 1)
    }

    func test_manyRows() {
        let count = 20_000
        let found = table(String(repeating: row + "a\\cell b\\cell\\row\n", count: count))
        XCTAssertEqual(found?.rows.count, count)
    }
}
