import CoreGraphics
import XCTest
@testable import LineformCore

/// The Line focus band covers whole lines (never part of one), settles on a line's top, and
/// steps one line at a time, with lines of different heights.
final class LineFocusBandTests: XCTestCase {
    /// A heading (40 tall), then body lines (24), then a table row (30).
    private let fragments: [CGRect] = [
        CGRect(x: 0, y: 0, width: 600, height: 40),
        CGRect(x: 0, y: 40, width: 600, height: 24),
        CGRect(x: 0, y: 64, width: 600, height: 24),
        CGRect(x: 0, y: 88, width: 600, height: 30),
    ]

    func testBandIsTheUnionOfWholeLinesFromTheAnchor() {
        XCTAssertEqual(LineFocusBand.band(fragments: fragments, anchorY: 0, lineCount: 1), fragments[0])
        // An anchor partway into a line takes that whole line.
        XCTAssertEqual(LineFocusBand.band(fragments: fragments, anchorY: 50, lineCount: 3),
                       CGRect(x: 0, y: 40, width: 600, height: 78))
        // Fewer lines left than asked: what there is.
        XCTAssertEqual(LineFocusBand.band(fragments: fragments, anchorY: 90, lineCount: 5), fragments[3])
        XCTAssertNil(LineFocusBand.band(fragments: fragments, anchorY: 200, lineCount: 1))
        XCTAssertNil(LineFocusBand.band(fragments: [], anchorY: 0, lineCount: 1))
    }

    func testSnapAndStepLandOnLineTops() {
        XCTAssertEqual(LineFocusBand.snappedAnchor(fragments: fragments, proposedAnchorY: 58), 64)
        XCTAssertEqual(LineFocusBand.snappedAnchor(fragments: fragments, proposedAnchorY: 45), 40)
        XCTAssertEqual(LineFocusBand.steppedAnchor(fragments: fragments, anchorY: 40, by: 1), 64)
        XCTAssertEqual(LineFocusBand.steppedAnchor(fragments: fragments, anchorY: 40, by: -1), 0)
        XCTAssertNil(LineFocusBand.steppedAnchor(fragments: fragments, anchorY: 0, by: -1))
        XCTAssertNil(LineFocusBand.steppedAnchor(fragments: fragments, anchorY: 88, by: 1))
    }

    func testWashLeavesTheBandClear() {
        let bounds = CGRect(x: 0, y: 0, width: 600, height: 400)
        let band = CGRect(x: 0, y: 40, width: 600, height: 24)
        let wash = LineFocusBand.washRects(band: band, bounds: bounds)
        XCTAssertEqual(wash, [CGRect(x: 0, y: 0, width: 600, height: 40), CGRect(x: 0, y: 64, width: 600, height: 336)])
        XCTAssertFalse(wash.contains { $0.intersects(band) })
        XCTAssertLessThan(LineFocusBand.washOpacity(isDark: false, increasesContrast: true),
                          LineFocusBand.washOpacity(isDark: false, increasesContrast: false))
    }
}
