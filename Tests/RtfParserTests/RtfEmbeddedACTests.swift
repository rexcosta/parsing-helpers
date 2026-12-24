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
}
