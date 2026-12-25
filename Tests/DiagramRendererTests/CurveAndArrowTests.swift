import XCTest
import SwiftUI
@testable import DiagramRenderer
import LayoutEngine

final class ArrowDrawingTests: XCTestCase {

    func test_AD01_arrowPathNonEmpty() {
        let path = ArrowDrawing.arrowPath(at: CGPoint(x: 100, y: 50), angle: 0, size: 8)
        XCTAssertFalse(path.isEmpty)
    }

    func test_AD02_noneStyleEmpty() {
        let path = ArrowDrawing.path(for: .none, at: CGPoint(x: 100, y: 50), angle: 0, size: 8, lineWidth: 1.5)
        XCTAssertTrue(path.isEmpty)
    }

    func test_AD03_allStylesWork() {
        let styles: [ArrowStyle] = [
            .arrow, .openArrow, .diamond, .circle, .cross, .hollowArrow, .hollowDiamond, .hollowCircle, .one, .zeroOrOne, .oneOrMore, .zeroOrMore
        ]
        for style in styles {
            let path = ArrowDrawing.path(for: style, at: CGPoint(x: 50, y: 50), angle: .pi / 4, size: 10, lineWidth: 1.5)
            XCTAssertFalse(path.isEmpty, "Style \(style) should produce a path")
        }
    }
}

final class CurveHelperTests: XCTestCase {

    func test_CH01_straightPath() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)]
        let path = CurveHelpers.straightPath(through: points)
        XCTAssertFalse(path.isEmpty)
        XCTAssertEqual(path.boundingRect.maxX, 100, accuracy: 1e-6)
    }

    func test_CH02_roundedCornersPath() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 100)]
        let path = CurveHelpers.roundedCornersPath(through: points, radius: 10)
        XCTAssertFalse(path.isEmpty)
    }

    func test_CH03_splinePath() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 50), CGPoint(x: 100, y: 0)]
        let path = CurveHelpers.splinePath(through: points)
        XCTAssertFalse(path.isEmpty)
    }

    func test_CH04_twoPointSpline() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 100)]
        let path = CurveHelpers.splinePath(through: points)
        XCTAssertFalse(path.isEmpty)
    }

    func test_CH05_roundedCornersOversizedRadius() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)]
        let path = CurveHelpers.roundedCornersPath(through: points, radius: 100)
        XCTAssertFalse(path.isEmpty)
    }
}
