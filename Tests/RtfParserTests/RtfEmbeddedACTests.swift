import XCTest
import ParserCore
import ParserTestUtilities
@testable import RtfParser

final class RtfEmbeddedACTests: XCTestCase {
    private let parser = RtfParser()

    private func firstEmbedded(_ source: String) -> RtfEmbeddedContent? {
        let result = parser.parse(source)
        assertNoErrors(result.diagnostics)
        for block in result.value?.body ?? [] {
            if case .paragraph(let para) = block, let embedded = para.embeddedContent.first {
                return embedded
            }
        }
        return nil
    }

    func test_wmfPictureType() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\wmetafile8\\picw100\\pich100 0100}}")
        XCTAssertEqual(embedded?.pictureType, .wmf)
    }

    func test_emfPictureType() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\emfblip\\picw100\\pich100 0100}}")
        XCTAssertEqual(embedded?.pictureType, .emf)
    }

    func test_dibitmapPictureType() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\dibitmap0\\picw100\\pich100 0100}}")
        XCTAssertEqual(embedded?.pictureType, .dibitmap)
    }

    func test_picwgoalFallback() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\pngblip\\picwgoal200\\pichgoal300 89504e47}}")
        XCTAssertEqual(embedded?.width, 200)
        XCTAssertEqual(embedded?.height, 300)
    }

    func test_picwOverridesPicwgoal() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\pngblip\\picw100\\picwgoal200\\pich150\\pichgoal300 89504e47}}")
        XCTAssertEqual(embedded?.width, 100)
        XCTAssertEqual(embedded?.height, 150)
    }

    func test_objectEmbedded() {
        let result = parser.parse("{\\rtf1{\\object data}}")
        assertNoErrors(result.diagnostics)
        for block in result.value?.body ?? [] {
            if case .paragraph(let para) = block, let embedded = para.embeddedContent.first {
                XCTAssertEqual(embedded.kind, .object)
                return
            }
        }
        XCTFail("Expected embedded object")
    }

    func test_embeddedContentRangeSpansGroup() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\pngblip\\picw10\\pich20 ff}}")
        XCTAssertNotNil(embedded)
        XCTAssertTrue(embedded!.range.start.offset < embedded!.range.end.offset)
    }

    func test_hexPayloadStoredAsIs() {
        let embedded = firstEmbedded("{\\rtf1{\\pict\\pngblip\\picw10\\pich20 89504e470d0a1a0a}}")
        XCTAssertEqual(embedded?.hexPayload, "89504e470d0a1a0a")
    }

    // AC-EMB-012: groups inside of a picture, as Word writes them, are left out. The data behind them belong to the picture
    func test_groupsInsideOfAPicture() {
        let picture = "{\\pict{\\*\\picprop\\shplid1025{\\sp{\\sn shapeType}{\\sv 75}}}\\picw10\\pich20\\pngblip\\bliptag-5{\\*\\blipuid 0a1b2c}89504e47}"
        let result = parser.parse("{\\rtf1 a\(picture)b}")
        assertNoErrors(result.diagnostics)
        let paragraphs = (result.value?.body ?? []).compactMap { block -> RtfParagraph? in
            if case .paragraph(let para) = block { return para }; return nil
        }
        XCTAssertEqual(paragraphs.map { $0.runs.map(\.text) }, [["a"], ["b"]])
        let embedded = paragraphs.first?.embeddedContent.first
        XCTAssertEqual(embedded?.hexPayload, "89504e47")
        XCTAssertEqual(embedded?.pictureType, .png)
        XCTAssertEqual(embedded?.width, 10)
        XCTAssertEqual(embedded?.height, 20)
        if let embedded { assertRangeSubstring(embedded.range, in: "{\\rtf1 a\(picture)b}", equals: String(picture.dropFirst(6))) }
    }
}
