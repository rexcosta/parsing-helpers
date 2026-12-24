import XCTest
@testable import LayoutEngine

final class TrackAssignerTests: XCTestCase {

    private func wire(_ segment: Int, from upper: Double, to lower: Double, isSecondHalf: Bool = false) -> TrackAssigner.Wire {
        let link = LayeredLevel.Link(
            edge: segment, source: 2 * segment, target: 2 * segment + 1, from: .border, to: .border, text: nil, isReversed: false
        )
        return TrackAssigner.Wire(
            segment: segment, link: link, upper: .init(vertex: 2 * segment, across: upper), lower: .init(vertex: 2 * segment + 1, across: lower),
            isSecondHalf: isSecondHalf
        )
    }

    func test_wiresApartFromEachOtherShareATrack() {
        let assigner = TrackAssigner([wire(0, from: 0, to: 50), wire(1, from: 100, to: 150)], spacing: 10)
        XCTAssertEqual(assigner.tracks, [0, 0])
        XCTAssertEqual(assigner.count, 1)
    }

    func test_wiresCrossAsLittleAsPossible() {
        // Upper ends at 0, 20, 40 and so on, lower ends at 10, 30, 50 and so on.
        let sets = permutations(of: 4) + [[1, 2, 3, 4, 0], [4, 0, 1, 2, 3], [2, 4, 1, 0, 3]]
        for lowerEnds in sets {
            let wires = lowerEnds.enumerated().map { wire($0, from: Double(20 * $0), to: Double(20 * $1 + 10)) }
            let best = permutations(of: wires.count).map { crossings(wires, tracks: $0) }.min()!
            XCTAssertEqual(crossings(wires, tracks: TrackAssigner(wires, spacing: 10).tracks), best, "\(lowerEnds)")
        }
    }

    func test_wireInTwoPartsNeverGoesBackUp() {
        // The second wire runs inside the first one. With the parts of the first one upside down, no lines would cross.
        let assigner = TrackAssigner(
            [wire(0, from: 0, to: 50), wire(0, from: 50, to: 100, isSecondHalf: true), wire(1, from: 25, to: 75)], spacing: 10
        )
        XCTAssertLessThan(assigner.tracks[0], assigner.tracks[1])
    }

    func test_endsOnOneLineAreAConflict() {
        // Whatever comes first, one line lies on the other at 0 or at 50.
        let assigner = TrackAssigner([wire(0, from: 0, to: 50), wire(1, from: 50, to: 0)], spacing: 10)
        XCTAssertEqual(assigner.conflicts.count, 1)
    }

    // MARK: Helpers

    private func crossings(_ wires: [TrackAssigner.Wire], tracks: [Int]) -> Int {
        func passes(_ place: Double, _ wire: TrackAssigner.Wire) -> Bool {
            min(wire.upper.across, wire.lower.across) < place && place < max(wire.upper.across, wire.lower.across)
        }
        var sum = 0
        for a in wires.indices {
            for b in wires.indices where tracks[a] < tracks[b] {
                sum += (passes(wires[a].lower.across, wires[b]) ? 1 : 0) + (passes(wires[b].upper.across, wires[a]) ? 1 : 0)
            }
        }
        return sum
    }

    private func permutations(of count: Int) -> [[Int]] {
        guard count > 0 else { return [[]] }
        return permutations(of: count - 1).flatMap { shorter in
            (0...shorter.count).map { place in
                var longer = shorter
                longer.insert(count - 1, at: place)
                return longer
            }
        }
    }
}
