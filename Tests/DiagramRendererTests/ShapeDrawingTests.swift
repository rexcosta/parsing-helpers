import XCTest
import SwiftUI
@testable import DiagramRenderer
import LayoutEngine

final class ShapeDrawingTests: XCTestCase {

    private let accuracy = 1e-6

    func test_SD01_rectangleBounds() {
        let path = ShapeDrawing.path(for: .rectangle, x: 10, y: 20, width: 100, height: 60)
        let bounds = path.boundingRect
        XCTAssertEqual(bounds.origin.x, 10, accuracy: accuracy)
        XCTAssertEqual(bounds.origin.y, 20, accuracy: accuracy)
        XCTAssertEqual(bounds.size.width, 100, accuracy: accuracy)
        XCTAssertEqual(bounds.size.height, 60, accuracy: accuracy)
    }

    func test_SD02_circleBounds() {
        let path = ShapeDrawing.path(for: .circle, x: 0, y: 0, width: 60, height: 60)
        let bounds = path.boundingRect
        XCTAssertEqual(bounds.size.width, 60, accuracy: accuracy)
        XCTAssertEqual(bounds.size.height, 60, accuracy: accuracy)
    }

    func test_SD03_diamondWithinBounds() {
        let path = ShapeDrawing.path(for: .diamond, x: 10, y: 10, width: 80, height: 80)
        let bounds = path.boundingRect
        XCTAssertGreaterThanOrEqual(bounds.origin.x, 10 - accuracy)
        XCTAssertLessThanOrEqual(bounds.maxX, 90 + accuracy)
    }

    func test_SD04_allShapesProducePaths() {
        let shapes: [NodeShape] = [
            .rectangle, .roundedRect, .stadium, .circle, .ellipse,
            .diamond, .hexagon, .parallelogram, .parallelogramAlt,
            .trapezoid, .trapezoidAlt, .subroutine, .cylindrical,
            .doubleCircle, .asymmetric
        ]
        for shape in shapes {
            let path = ShapeDrawing.path(for: shape, x: 0, y: 0, width: 80, height: 40)
            XCTAssertFalse(path.isEmpty, "Shape \(shape) should produce a non-empty path")
        }
    }

    func test_SD05_stadiumBounds() {
        let path = ShapeDrawing.path(for: .stadium, x: 0, y: 0, width: 100, height: 40)
        let bounds = path.boundingRect
        XCTAssertEqual(bounds.size.width, 100, accuracy: accuracy)
        XCTAssertEqual(bounds.size.height, 40, accuracy: accuracy)
    }
}
