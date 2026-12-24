import SwiftUI
import XCTest

/// A drawn view, to look at single points.
public struct Pixels {
    public let width: Int
    public let height: Int
    private let colors: [[Bool]]

    public static let red = Color(red: 1, green: 0, blue: 0)
    public static let green = Color(red: 0, green: 1, blue: 0)
    public static let blue = Color(red: 0, green: 0, blue: 1)

    @MainActor
    public init(_ view: some View, width: Int, height: Int) throws {
        let image = try XCTUnwrap(ImageRenderer(content: view.frame(width: Double(width), height: Double(height)).background(.white)).cgImage)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let copy = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        colors = (0..<width * height).map { pixel in (0..<3).map { copy[pixel * 4 + $0] > 127 } }
        self.width = width
        self.height = height
    }

    /// The name of the colour at a point.
    public subscript(x: Int, y: Int) -> String {
        switch colors[y * width + x] {
        case [true, false, false]: "red"
        case [false, true, false]: "green"
        case [false, false, true]: "blue"
        case [true, true, true]: "white"
        case [false, false, false]: "black"
        default: "other"
        }
    }

    /// The middles of all pixels that are not white, in a part of the picture.
    public func drawn(in part: CGRect? = nil) -> [CGPoint] {
        let part = part ?? CGRect(x: 0, y: 0, width: width, height: height)
        return (0..<height).flatMap { y in (0..<width).filter { self[$0, y] != "white" }.map { CGPoint(x: Double($0) + 0.5, y: Double(y) + 0.5) } }
            .filter(part.contains)
    }
}
