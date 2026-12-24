import XCTest
@testable import LayoutEngine

final class PointTests: XCTestCase {

    // MARK: - PT-01: Point basics

    func test_PT01_pointEquality() {
        let a = Point(x: 1.0, y: 2.0)
        let b = Point(x: 1.0, y: 2.0)
        XCTAssertEqual(a, b)
    }

    func test_PT02_pointInequality() {
        let a = Point(x: 1.0, y: 2.0)
        let b = Point(x: 3.0, y: 2.0)
        XCTAssertNotEqual(a, b)
    }

    func test_PT03_pointCodable() throws {
        let point = Point(x: 10.5, y: -3.2)
        let data = try JSONEncoder().encode(point)
        let decoded = try JSONDecoder().decode(Point.self, from: data)
        XCTAssertEqual(point, decoded)
    }

    func test_PT04_pointHashable() {
        let a = Point(x: 1.0, y: 2.0)
        let b = Point(x: 1.0, y: 2.0)
        XCTAssertEqual(a.hashValue, b.hashValue)
        let set: Set<Point> = [a, b]
        XCTAssertEqual(set.count, 1)
    }

    // MARK: - PT-05: Size basics

    func test_PT05_sizeEquality() {
        let a = Size(width: 100, height: 50)
        let b = Size(width: 100, height: 50)
        XCTAssertEqual(a, b)
    }

    func test_PT06_sizeCodable() throws {
        let size = Size(width: 80, height: 40)
        let data = try JSONEncoder().encode(size)
        let decoded = try JSONDecoder().decode(Size.self, from: data)
        XCTAssertEqual(size, decoded)
    }

    func test_PT07_sizeHashable() {
        let a = Size(width: 100, height: 50)
        let set: Set<Size> = [a]
        XCTAssertEqual(set.count, 1)
    }

    // MARK: - PT-08: Point distance

    func test_PT08_distanceBetweenPoints() {
        let a = Point(x: 0, y: 0)
        let b = Point(x: 3, y: 4)
        XCTAssertEqual(a.distance(to: b), 5.0, accuracy: 1e-10)
    }

    func test_PT09_distanceToSelf() {
        let p = Point(x: 5, y: 5)
        XCTAssertEqual(p.distance(to: p), 0.0, accuracy: 1e-10)
    }
}
