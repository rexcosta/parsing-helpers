import XCTest
import SwiftUI
@testable import DiagramRenderer

final class DiagramStyleTests: XCTestCase {

    func test_DS01_defaultStyle() {
        let style = DiagramStyle.default
        XCTAssertEqual(style.nodeStrokeWidth, 1.5)
        XCTAssertEqual(style.nodeFontSize, 14)
        XCTAssertEqual(style.edgeStrokeWidth, 1.5)
        XCTAssertEqual(style.edgeFontSize, 12)
        XCTAssertEqual(style.arrowSize, 8)
        XCTAssertEqual(style.groupCornerRadius, 8)
        XCTAssertEqual(style.groupStrokeWidth, 1)
        XCTAssertTrue(style.nodeStyles.isEmpty)
        XCTAssertTrue(style.edgeStyles.isEmpty)
    }

    func test_DS02_defaultArrowStyle() {
        XCTAssertEqual(DiagramStyle.default.arrowStyle, .arrow)
    }

    func test_DS03_defaultCurveMode() {
        XCTAssertEqual(DiagramStyle.default.edgeCurveMode, .straight)
    }

    func test_DS04_dashedGroupStroke() {
        let pattern = GroupStrokePattern.dashed()
        if case .dashed(let phase, let lengths) = pattern {
            XCTAssertEqual(phase, 0)
            XCTAssertEqual(lengths, [6, 3])
        } else {
            XCTFail("Expected dashed")
        }
    }

    func test_DS05_solidGroupStroke() {
        if case .solid = GroupStrokePattern.solid {} else { XCTFail("Expected solid") }
    }

    func test_DS06_nodeStyleOverride() {
        let o = NodeStyleOverride(fillColor: .red, strokeWidth: 3.0)
        XCTAssertEqual(o.fillColor, .red)
        XCTAssertNil(o.strokeColor)
        XCTAssertEqual(o.strokeWidth, 3.0)
        XCTAssertNil(o.fontColor)
    }

    func test_DS07_edgeStyleOverride() {
        let o = EdgeStyleOverride(arrowStyle: ArrowStyle.none, sourceArrowStyle: .diamond)
        XCTAssertNil(o.strokeColor)
        XCTAssertEqual(o.arrowStyle, ArrowStyle.none)
        XCTAssertEqual(o.sourceArrowStyle, .diamond)
    }

    func test_DS08_styleWithOverrides() {
        var style = DiagramStyle.default
        style.nodeStyles["A"] = NodeStyleOverride(fillColor: .blue)
        style.edgeStyles["e1"] = EdgeStyleOverride(strokeColor: .red)
        XCTAssertEqual(style.nodeStyles["A"]?.fillColor, .blue)
        XCTAssertEqual(style.edgeStyles["e1"]?.strokeColor, .red)
        XCTAssertNil(style.nodeStyles["B"])
    }

    func test_DS09_patternToStrokeStyle() {
        let dashed = GroupStrokePattern.dashed(phase: 2, lengths: [4, 2])
        XCTAssertEqual(dashed.strokeStyle.dash, [4, 2])
        let solid = GroupStrokePattern.solid
        XCTAssertTrue(solid.strokeStyle.dash.isEmpty)
    }

    func test_DS10_styleResolution() {
        var style = DiagramStyle.default
        style.nodeStyles["A"] = NodeStyleOverride(fillColor: .red)
        style.edgeStyles["e1"] = EdgeStyleOverride(arrowStyle: .diamond)

        XCTAssertEqual(style.resolvedNodeFill(for: "A"), .red)
        XCTAssertEqual(style.resolvedNodeFill(for: "B"), .white)
        XCTAssertEqual(style.resolvedTargetArrow(for: "e1"), .diamond)
        XCTAssertEqual(style.resolvedTargetArrow(for: "e2"), .arrow)
        XCTAssertEqual(style.resolvedSourceArrow(for: "e1"), .none)
    }

    // MARK: - Equatable (package type rule for renderer types)

    func test_diagramStyle_equatable() {
        XCTAssertEqual(DiagramStyle.default, DiagramStyle())
        var changed = DiagramStyle()
        changed.nodeStrokeWidth += 1
        XCTAssertNotEqual(changed, DiagramStyle.default)
    }

    func test_styleOverridesAndStrokePattern_equatable() {
        XCTAssertEqual(NodeStyleOverride(strokeWidth: 2), NodeStyleOverride(strokeWidth: 2))
        XCTAssertNotEqual(EdgeStyleOverride(arrowStyle: .diamond), EdgeStyleOverride())
        XCTAssertEqual(GroupStrokePattern.dashed(), .dashed(phase: 0, lengths: [6, 3]))
        XCTAssertNotEqual(GroupStrokePattern.solid, .dashed())
    }
}
