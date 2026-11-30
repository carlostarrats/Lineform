import XCTest
@testable import LineformCore

/// Marks follow the text through the writer's edits (change-marks spec §2.2): before, inside and
/// after a run.
final class TextMarksTests: XCTestCase {
    private let run = TextMarks([NSRange(location: 10, length: 5)])

    func testEditBeforeShifts() {
        XCTAssertEqual(run.applyingEdit(in: NSRange(location: 2, length: 0), replacementLength: 3).ranges,
                       [NSRange(location: 13, length: 5)])
        XCTAssertEqual(run.applyingEdit(in: NSRange(location: 2, length: 4), replacementLength: 0).ranges,
                       [NSRange(location: 6, length: 5)])
    }

    func testEditAfterLeavesItAlone() {
        XCTAssertEqual(run.applyingEdit(in: NSRange(location: 20, length: 2), replacementLength: 9), run)
    }

    func testTypingInsideSplitsAndTheTypedTextIsNotMarked() {
        let after = run.applyingEdit(in: NSRange(location: 12, length: 0), replacementLength: 2)
        XCTAssertEqual(after.ranges, [NSRange(location: 10, length: 2), NSRange(location: 14, length: 3)])
    }

    func testTypingAtAnEdgeDoesNotExtendTheRun() {
        XCTAssertEqual(run.applyingEdit(in: NSRange(location: 15, length: 0), replacementLength: 1).ranges,
                       [NSRange(location: 10, length: 5)])
        XCTAssertEqual(run.applyingEdit(in: NSRange(location: 10, length: 0), replacementLength: 1).ranges,
                       [NSRange(location: 11, length: 5)])
    }

    func testReplacingTheWholeRunRemovesIt() {
        XCTAssertTrue(run.applyingEdit(in: NSRange(location: 9, length: 8), replacementLength: 2).isEmpty)
    }

    func testVisibleWindowClipsAndSkips() {
        let marks = TextMarks([NSRange(location: 0, length: 4), NSRange(location: 10, length: 10), NSRange(location: 40, length: 2)])
        XCTAssertEqual(marks.ranges(intersecting: NSRange(location: 12, length: 20)), [NSRange(location: 12, length: 8)])
        XCTAssertEqual(marks.ranges(intersecting: NSRange(location: 4, length: 6)), [])
    }

    func testClampNeverDrawsPastTheText() {
        XCTAssertEqual(run.clamped(toLength: 12).ranges, [NSRange(location: 10, length: 2)])
        XCTAssertTrue(run.clamped(toLength: 8).isEmpty)
    }
}
