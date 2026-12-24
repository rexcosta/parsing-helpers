import XCTest
@testable import LayoutEngine

final class ShapeGeometryTests: XCTestCase {

    private let accuracy = 1e-6

    // MARK: - SG-01: Rectangle

    func test_SG01_rectangleIntersectFromRight() {
        let shape = NodeShape.rectangle.geometry
        let center = Point(x: 50, y: 50)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 200, y: 50)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 100, accuracy: accuracy)
        XCTAssertEqual(result.y, 50, accuracy: accuracy)
    }

    func test_SG02_rectangleIntersectFromTop() {
        let shape = NodeShape.rectangle.geometry
        let center = Point(x: 50, y: 50)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 50, y: -100)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 50, accuracy: accuracy)
        XCTAssertEqual(result.y, 20, accuracy: accuracy)
    }

    func test_SG03_rectangleIntersectFromCorner() {
        let shape = NodeShape.rectangle.geometry
        let center = Point(x: 50, y: 50)
        let size = Size(width: 100, height: 100)
        let outside = Point(x: 200, y: 200)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 100, accuracy: accuracy)
        XCTAssertEqual(result.y, 100, accuracy: accuracy)
    }

    func test_SG03_rectangleCornersOfManySizes() {
        for width in stride(from: 0.1, to: 9, by: 0.1) {
            for height in stride(from: 0.1, to: 9, by: 0.1) {
                let result = NodeShape.rectangle.geometry.intersect(
                    center: Point(x: 0, y: 0), size: Size(width: width, height: height), outsidePoint: Point(x: 7 * width, y: -7 * height)
                )
                XCTAssertEqual(result.x, width / 2, accuracy: accuracy)
                XCTAssertEqual(result.y, -height / 2, accuracy: accuracy)
            }
        }
    }

    // MARK: - SG-04: Circle

    func test_SG04_circleIntersectFromRight() {
        let shape = NodeShape.circle.geometry
        let center = Point(x: 50, y: 50)
        let size = Size(width: 60, height: 60)
        let outside = Point(x: 200, y: 50)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 80, accuracy: accuracy)
        XCTAssertEqual(result.y, 50, accuracy: accuracy)
    }

    func test_SG05_circleIntersectFromDiagonal() {
        let shape = NodeShape.circle.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 20, height: 20)
        let outside = Point(x: 100, y: 100)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        let r = 10.0 / 2.0.squareRoot()
        XCTAssertEqual(result.x, r, accuracy: accuracy)
        XCTAssertEqual(result.y, r, accuracy: accuracy)
    }

    // MARK: - SG-06: Ellipse

    func test_SG06_ellipseIntersectFromRight() {
        let shape = NodeShape.ellipse.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 200, y: 0)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 50, accuracy: accuracy)
        XCTAssertEqual(result.y, 0, accuracy: accuracy)
    }

    func test_SG07_ellipseIntersectFromTop() {
        let shape = NodeShape.ellipse.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 0, y: -200)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 0, accuracy: accuracy)
        XCTAssertEqual(result.y, -30, accuracy: accuracy)
    }

    // MARK: - SG-08: Diamond

    func test_SG08_diamondIntersectFromRight() {
        let shape = NodeShape.diamond.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 100)
        let outside = Point(x: 200, y: 0)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 50, accuracy: accuracy)
        XCTAssertEqual(result.y, 0, accuracy: accuracy)
    }

    func test_SG09_diamondIntersectFromDiagonal() {
        let shape = NodeShape.diamond.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 100)
        let outside = Point(x: 100, y: 100)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 25, accuracy: accuracy)
        XCTAssertEqual(result.y, 25, accuracy: accuracy)
    }

    // MARK: - SG-10: Hexagon

    func test_SG10_hexagonIntersectFromRight() {
        let shape = NodeShape.hexagon.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 120, height: 80)
        let outside = Point(x: 200, y: 0)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 60, accuracy: accuracy)
        XCTAssertEqual(result.y, 0, accuracy: accuracy)
    }

    // MARK: - SG-11: Stadium

    func test_SG11_stadiumIntersectFromRight() {
        let shape = NodeShape.stadium.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 40)
        let outside = Point(x: 200, y: 0)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 50, accuracy: accuracy)
        XCTAssertEqual(result.y, 0, accuracy: accuracy)
    }

    // MARK: - SG-12: RoundedRect

    func test_SG12_roundedRectIntersectFromRight() {
        let shape = NodeShape.roundedRect.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 200, y: 0)
        let result = shape.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(result.x, 50, accuracy: accuracy)
        XCTAssertEqual(result.y, 0, accuracy: accuracy)
    }

    // MARK: - SG-13: Subroutine (same as rectangle)

    func test_SG13_subroutineSameAsRectangle() {
        let sub = NodeShape.subroutine.geometry
        let rect = NodeShape.rectangle.geometry
        let center = Point(x: 50, y: 50)
        let size = Size(width: 100, height: 60)
        let outside = Point(x: 200, y: 80)
        let r1 = sub.intersect(center: center, size: size, outsidePoint: outside)
        let r2 = rect.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertEqual(r1.x, r2.x, accuracy: accuracy)
        XCTAssertEqual(r1.y, r2.y, accuracy: accuracy)
    }

    // MARK: - SG-14: DoubleCircle

    func test_SG14_doubleCircleLargerThanCircle() {
        let dc = NodeShape.doubleCircle.geometry
        let center = Point(x: 0, y: 0)
        let size = Size(width: 60, height: 60)
        let outside = Point(x: 200, y: 0)
        let result = dc.intersect(center: center, size: size, outsidePoint: outside)
        XCTAssertGreaterThan(result.x, 30)
    }

    // MARK: - SG-15: Custom geometry override

    func test_SG15_customGeometry() {
        struct FixedIntersection: ShapeGeometry {
            func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
                return Point(x: 999, y: 999)
            }
        }
        let custom = FixedIntersection()
        let result = custom.intersect(center: Point(x: 0, y: 0), size: Size(width: 10, height: 10), outsidePoint: Point(x: 100, y: 100))
        XCTAssertEqual(result.x, 999)
        XCTAssertEqual(result.y, 999)
    }

    // MARK: - SG-16: All shapes return geometry

    func test_SG16_allShapesHaveGeometry() {
        let center = Point(x: 50, y: 50)
        let size = Size(width: 80, height: 40)
        let outside = Point(x: 200, y: 50)

        for shape in allShapes {
            let result = shape.geometry.intersect(center: center, size: size, outsidePoint: outside)
            XCTAssertLessThanOrEqual(result.x, outside.x, "Shape \(shape) intersection x should be <= outside x")
            XCTAssertGreaterThanOrEqual(result.x, center.x - size.width / 2, "Shape \(shape) intersection x should be >= left edge")
        }
    }

    // MARK: - SG-17: The border is met on the straight way to the middle

    func test_SG17_onTheLineToTheMiddle() {
        let center = Point(x: 7, y: -3)
        for shape in allShapes {
            for size in [Size(width: 80, height: 40), Size(width: 40, height: 80), Size(width: 60, height: 60)] {
                for distance in [1.1, 2, 30] {
                    for step in 0..<48 {
                        let angle = Double(step) * .pi / 24
                        let way = Point(x: cos(angle) * size.width * distance, y: sin(angle) * size.height * distance)
                        let outside = Point(x: center.x + way.x, y: center.y + way.y)
                        let border = shape.geometry.intersect(center: center, size: size, outsidePoint: outside)
                        let share = center.distance(to: border) / center.distance(to: outside)
                        let place = "\(shape) \(size.width)x\(size.height), \(step) at \(distance)"
                        XCTAssertEqual(border.x, center.x + way.x * share, accuracy: accuracy, place)
                        XCTAssertEqual(border.y, center.y + way.y * share, accuracy: accuracy, place)
                    }
                }
            }
        }
    }

    /// There is a border also for a box without a size, and for a line that comes from the middle.
    func test_SG17_noDirectionAndNoSize() {
        let center = Point(x: 7, y: -3), sizes = [0.0, 0.1, 40]
        for shape in allShapes {
            for size in sizes.flatMap({ width in sizes.map { Size(width: width, height: $0) } }) {
                for (x, y) in [(0.0, 0.0), (90, 0), (0, 90), (-90, 0), (0, -90), (90, 90), (-90, 30)] {
                    let border = shape.geometry.intersect(center: center, size: size, outsidePoint: Point(x: center.x + x, y: center.y + y))
                    let reach = shape == .doubleCircle ? 4 + accuracy : accuracy, place = "\(shape) \(size.width)x\(size.height) from \(x) \(y)"
                    XCTAssertLessThanOrEqual(abs(border.x - center.x), size.width / 2 + reach, place)
                    XCTAssertLessThanOrEqual(abs(border.y - center.y), size.height / 2 + reach, place)
                }
            }
        }
    }

    /// `A>text]` in a flowchart: the notch is where the text begins.
    func test_SG17_notchOfTheFlag() {
        let flag = NodeShape.asymmetric.geometry, size = Size(width: 100, height: 40), center = Point(x: 0, y: 0)
        XCTAssertEqual(flag.intersect(center: center, size: size, outsidePoint: Point(x: -90, y: 0)).x, -35, accuracy: accuracy)
        XCTAssertEqual(flag.intersect(center: center, size: size, outsidePoint: Point(x: 90, y: 0)).x, 50, accuracy: accuracy)
    }

    // MARK: - SG-18: Each shape fills its box

    func test_SG18_fillsItsBox() {
        for shape in allShapes {
            for size in [Size(width: 80, height: 40), Size(width: 40, height: 80)] {
                let border = (0..<3600).map { step in
                    let angle = Double(step) * .pi / 1800
                    return shape.geometry.intersect(
                        center: Point(x: 0, y: 0), size: size, outsidePoint: Point(x: cos(angle) * 500, y: sin(angle) * 500)
                    )
                }
                let expected: Size = switch shape {
                case .circle: Size(width: 40, height: 40)
                case .doubleCircle: Size(width: 48, height: 48)
                default: size
                }
                let place = "\(shape) \(size.width)x\(size.height)"
                XCTAssertEqual(border.map(\.x).max()!, expected.width / 2, accuracy: 0.1, place)
                XCTAssertEqual(border.map(\.x).min()!, -expected.width / 2, accuracy: 0.1, place)
                XCTAssertEqual(border.map(\.y).max()!, expected.height / 2, accuracy: 0.1, place)
                XCTAssertEqual(border.map(\.y).min()!, -expected.height / 2, accuracy: 0.1, place)
            }
        }
    }
}
