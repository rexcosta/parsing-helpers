import Foundation

// MARK: - Rectangle

struct RectangleGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    RayIntersection.rayAABB(center: center, hw: size.width / 2, hh: size.height / 2, outside: outsidePoint)
  }
}

// MARK: - Circle

struct CircleGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let radius = min(size.width, size.height) / 2
    return RayIntersection.rayCircle(center: center, radius: radius, outside: outsidePoint)
  }
}

// MARK: - Ellipse

struct EllipseGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    RayIntersection.rayEllipse(center: center, a: size.width / 2, b: size.height / 2, outside: outsidePoint)
  }
}

// MARK: - Diamond

struct DiamondGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let vertices = [
      Point(x: center.x, y: center.y - hh),
      Point(x: center.x + hw, y: center.y),
      Point(x: center.x, y: center.y + hh),
      Point(x: center.x - hw, y: center.y)
    ]
    return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
  }
}

// MARK: - Hexagon

struct HexagonGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let indent = hw * 0.25
    let vertices = [
      Point(x: center.x - hw + indent, y: center.y - hh),
      Point(x: center.x + hw - indent, y: center.y - hh),
      Point(x: center.x + hw, y: center.y),
      Point(x: center.x + hw - indent, y: center.y + hh),
      Point(x: center.x - hw + indent, y: center.y + hh),
      Point(x: center.x - hw, y: center.y)
    ]
    return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
  }
}

// MARK: - Parallelogram

struct ParallelogramGeometry: ShapeGeometry {
  let reversed: Bool

  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let skew = hw * 0.2
    let vertices: [Point]
    if reversed {
      vertices = [
        Point(x: center.x - hw, y: center.y - hh),
        Point(x: center.x + hw - skew, y: center.y - hh),
        Point(x: center.x + hw, y: center.y + hh),
        Point(x: center.x - hw + skew, y: center.y + hh)
      ]
    } else {
      vertices = [
        Point(x: center.x - hw + skew, y: center.y - hh),
        Point(x: center.x + hw, y: center.y - hh),
        Point(x: center.x + hw - skew, y: center.y + hh),
        Point(x: center.x - hw, y: center.y + hh)
      ]
    }
    return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
  }
}

// MARK: - Trapezoid

struct TrapezoidGeometry: ShapeGeometry {
  let inverted: Bool

  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let indent = hw * 0.2
    let vertices: [Point]
    if inverted {
      vertices = [
        Point(x: center.x - hw, y: center.y - hh),
        Point(x: center.x + hw, y: center.y - hh),
        Point(x: center.x + hw - indent, y: center.y + hh),
        Point(x: center.x - hw + indent, y: center.y + hh)
      ]
    } else {
      vertices = [
        Point(x: center.x - hw + indent, y: center.y - hh),
        Point(x: center.x + hw - indent, y: center.y - hh),
        Point(x: center.x + hw, y: center.y + hh),
        Point(x: center.x - hw, y: center.y + hh)
      ]
    }
    return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
  }
}

// MARK: - Stadium (pill shape)

struct StadiumGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let radius = hh
    let rectHW = hw - radius

    let dx = outsidePoint.x - center.x

    if abs(dx) > rectHW && abs(dx) > 1e-6 {
      let capCenter = Point(x: center.x + (dx > 0 ? rectHW : -rectHW), y: center.y)
      return RayIntersection.rayCircle(center: capCenter, radius: radius, outside: outsidePoint)
    }

    return RayIntersection.rayAABB(center: center, hw: hw, hh: hh, outside: outsidePoint)
  }
}

// MARK: - Rounded Rectangle

struct RoundedRectGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let cornerRadius = min(hw, hh) * 0.2

    let dx = outsidePoint.x - center.x
    let dy = outsidePoint.y - center.y

    let inCornerX = abs(dx) > (hw - cornerRadius) && abs(dx) > 1e-6
    let inCornerY = abs(dy) > (hh - cornerRadius) && abs(dy) > 1e-6

    if inCornerX && inCornerY {
      let cornerCenter = Point(
        x: center.x + (dx > 0 ? hw - cornerRadius : -(hw - cornerRadius)),
        y: center.y + (dy > 0 ? hh - cornerRadius : -(hh - cornerRadius))
      )
      return RayIntersection.rayCircle(center: cornerCenter, radius: cornerRadius, outside: outsidePoint)
    }

    return RayIntersection.rayAABB(center: center, hw: hw, hh: hh, outside: outsidePoint)
  }
}

// MARK: - Cylindrical (database shape)

struct CylindricalGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let ellipseHeight = hh * 0.2

    let dy = outsidePoint.y - center.y

    if abs(dy) > hh - ellipseHeight {
      let capCenter = Point(x: center.x, y: center.y + (dy > 0 ? hh - ellipseHeight : -(hh - ellipseHeight)))
      return RayIntersection.rayEllipse(center: capCenter, a: hw, b: ellipseHeight, outside: outsidePoint)
    }

    return RayIntersection.rayAABB(center: center, hw: hw, hh: hh, outside: outsidePoint)
  }
}

// MARK: - Double Circle

struct DoubleCircleGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let innerRadius = min(size.width, size.height) / 2
    let outerRadius = innerRadius + 4
    return RayIntersection.rayCircle(center: center, radius: outerRadius, outside: outsidePoint)
  }
}

// MARK: - Asymmetric (flag shape)

struct AsymmetricGeometry: ShapeGeometry {
  func intersect(center: Point, size: Size, outsidePoint: Point) -> Point {
    let hw = size.width / 2
    let hh = size.height / 2
    let notch = hw * 0.3
    let vertices = [
      Point(x: center.x - hw, y: center.y - hh),
      Point(x: center.x + hw, y: center.y - hh),
      Point(x: center.x + hw - notch, y: center.y),
      Point(x: center.x + hw, y: center.y + hh),
      Point(x: center.x - hw, y: center.y + hh)
    ]
    return RayIntersection.rayPolygon(center: center, vertices: vertices, outside: outsidePoint)
  }
}
