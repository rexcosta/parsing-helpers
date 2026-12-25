import XCTest
import SwiftUI
@testable import DiagramRenderer
import LayoutEngine

/// All shapes whose outline is the border of their box. A person has none.
let allShapes: [NodeShape] = [
    .rectangle, .roundedRect, .stadium, .circle, .ellipse, .diamond, .hexagon, .parallelogram, .parallelogramAlt,
    .trapezoid, .trapezoidAlt, .subroutine, .cylindrical, .doubleCircle, .asymmetric, .bar,
]

final class ShapeDrawingTests: XCTestCase {

    private let accuracy = 1e-6

    func test_SD01_rectangleBounds() {
        let bounds = ShapeDrawing.outline(of: .rectangle, in: CGRect(x: 10, y: 20, width: 100, height: 60)).boundingRect
        XCTAssertEqual(bounds.origin.x, 10, accuracy: accuracy)
        XCTAssertEqual(bounds.origin.y, 20, accuracy: accuracy)
        XCTAssertEqual(bounds.size.width, 100, accuracy: accuracy)
        XCTAssertEqual(bounds.size.height, 60, accuracy: accuracy)
    }

    func test_SD02_circleBounds() {
        for (width, height) in [(60.0, 60.0), (100, 60), (60, 100)] {
            let bounds = ShapeDrawing.outline(of: .circle, in: CGRect(x: 0, y: 0, width: width, height: height)).boundingRect
            XCTAssertEqual(bounds.size.width, 60, accuracy: accuracy)
            XCTAssertEqual(bounds.size.height, 60, accuracy: accuracy)
            XCTAssertEqual(bounds.midX, width / 2, accuracy: accuracy)
            XCTAssertEqual(bounds.midY, height / 2, accuracy: accuracy)
        }
    }

    func test_SD05_stadiumBounds() {
        let bounds = ShapeDrawing.outline(of: .stadium, in: CGRect(x: 0, y: 0, width: 100, height: 40)).boundingRect
        XCTAssertEqual(bounds.size.width, 100, accuracy: accuracy)
        XCTAssertEqual(bounds.size.height, 40, accuracy: accuracy)
    }

    /// The layout ends an arrow at the border that it knows. That is where the drawing must have it.
    func test_SD06_arrowsEndOnTheOutline() {
        for shape in allShapes {
            for size in [Size(width: 80, height: 40), Size(width: 40, height: 80), Size(width: 60, height: 60)] {
                let center = Point(x: 107, y: 97)
                let outline = ShapeDrawing.outline(of: shape, in: CGRect(
                    x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height
                ))
                for step in 0..<48 {
                    let angle = (Double(step) + 0.5) * .pi / 24
                    let outside = Point(x: center.x + cos(angle) * 300, y: center.y + sin(angle) * 300)
                    let border = shape.geometry.intersect(center: center, size: size, outsidePoint: outside)
                    let place = "\(shape) \(size.width)x\(size.height), \(step)"
                    XCTAssertTrue(outline.contains(CGPoint(x: border.x - cos(angle) / 2, y: border.y - sin(angle) / 2)), place)
                    XCTAssertFalse(outline.contains(CGPoint(x: border.x + cos(angle) / 2, y: border.y + sin(angle) / 2)), place)
                }
            }
        }
    }

    /// A head on a body: as large as the box allows, and in the middle of it.
    func test_SD08_person() {
        for rect in [CGRect(x: 10, y: 20, width: 80, height: 40), CGRect(x: 10, y: 20, width: 20, height: 80)] {
            let head = ShapeDrawing.outline(of: .person, in: rect).boundingRect, body = ShapeDrawing.details(of: .person, in: rect).boundingRect
            let accuracy = 1e-4
            XCTAssertEqual(head.width, head.height, accuracy: accuracy)
            XCTAssertEqual(head.maxY, body.minY, accuracy: accuracy)
            XCTAssertLessThan(head.height, body.height)
            let figure = head.union(body)
            for part in [head, body, figure] { XCTAssertEqual(part.midX, rect.midX, accuracy: accuracy) }
            XCTAssertEqual(figure.midY, rect.midY, accuracy: accuracy)
            XCTAssertEqual(max(figure.width / rect.width, figure.height / rect.height), 1, accuracy: accuracy)
        }
    }

    func test_SD07_linesInsideOfTheOutline() {
        for shape in allShapes {
            for rect in [CGRect(x: 10, y: 20, width: 80, height: 40), CGRect(x: 10, y: 20, width: 40, height: 80)] {
                let outline = ShapeDrawing.outline(of: shape, in: rect), details = ShapeDrawing.details(of: shape, in: rect)
                XCTAssertEqual(details.isEmpty, ![.subroutine, .cylindrical, .doubleCircle].contains(shape), "\(shape)")
                guard !details.isEmpty else { continue }
                XCTAssertTrue(outline.boundingRect.insetBy(dx: -accuracy, dy: -accuracy).contains(details.boundingRect), "\(shape)")
            }
        }
    }
}
