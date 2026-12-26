import LayoutEngine
import SwiftUI
import XCTest
@testable import DiagramRenderer

final class TextSizeTests: XCTestCase {

    /// What SwiftUI needs for each line of a text.
    @MainActor
    private func sizes(of text: String, fontSize: Double, isBold: Bool, isItalic: Bool) -> [CGSize] {
        var sizes: [CGSize] = []
        let view = Canvas { context, _ in
            sizes = text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
                var line = Text(line.isEmpty ? " " : String(line)).font(.system(size: fontSize))
                if isBold { line = line.bold() }
                if isItalic { line = line.italic() }
                return context.resolve(line).measure(in: CGSize(width: Double.infinity, height: .infinity))
            }
        }
        _ = ImageRenderer(content: view.frame(width: 10, height: 10)).cgImage
        return sizes
    }

    @MainActor
    func test_DR17_sizesAreThoseOfSwiftUI() {
        let texts = [
            "a", "Start", "Is it working?", "WWWWWWWW", "iiiiiiiiiiiiii", "Grüße, Jürgen", "日本語のテキスト", "שלום", "👩‍👩‍👧 family", "a\nlonger line", "a\n\nb", "x²  y",
        ]
        for size in [8.0, 10, 12, 14, 20, 36] {
            for (isBold, isItalic) in [(false, false), (true, false), (false, true), (true, true)] {
                for text in texts {
                    let sizes = sizes(of: text, fontSize: size, isBold: isBold, isItalic: isItalic), name = "\(text) \(size) \(isBold) \(isItalic)"
                    let measured = TextSize.of(text, fontSize: size, isBold: isBold, isItalic: isItalic)
                    XCTAssertEqual(measured.width, sizes.map(\.width).max()!, accuracy: 1.01, name)
                    XCTAssertGreaterThanOrEqual(measured.width + 0.01, sizes.map(\.width).max()!, name)
                    XCTAssertEqual(measured.height, sizes.reduce(0) { $0 + $1.height }, accuracy: Double(sizes.count) * 1.6, name)
                }
            }
        }
    }

    func test_DR17_sizeOfLines() {
        let one = TextSize.of("Hello", fontSize: 14)
        XCTAssertEqual(TextSize.of("Hello\nHi", fontSize: 14).width, one.width)
        XCTAssertEqual(TextSize.of("Hello\nHi", fontSize: 14).height, 2 * one.height)
        XCTAssertEqual(TextSize.of("", fontSize: 14).width, 0)
        XCTAssertEqual(TextSize.of("", fontSize: 14).height, 0)
    }
}
