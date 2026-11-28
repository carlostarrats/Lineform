import XCTest
@testable import LineformCore

final class AIChangeListTests: XCTestCase {
    func testRunsSplitByWhiteSpaceAreOneChange() {
        let text = "Alpha beta.\n\nGamma delta. Keep this. Epsilon." as NSString
        let first = text.range(of: "Alpha beta.")
        let second = text.range(of: "Gamma delta.")
        let third = text.range(of: "Epsilon.")
        let changes = AIChangeList.changes(TextMarks([first, second, third]), in: text)
        XCTAssertEqual(changes.count, 2)
        XCTAssertEqual(changes[0], NSRange(location: first.location, length: NSMaxRange(second) - first.location))
        XCTAssertEqual(changes[1], third)
    }

    func testRangesPastTheTextAreDropped() {
        let text = "short" as NSString
        XCTAssertEqual(AIChangeList.changes(TextMarks([NSRange(location: 2, length: 10)]), in: text), [])
    }

    func testStepWrapsRoundAndStartsAtAnEnd() {
        XCTAssertEqual(AIChangeList.step(from: nil, by: 1, count: 3), 0)
        XCTAssertEqual(AIChangeList.step(from: nil, by: -1, count: 3), 2)
        XCTAssertEqual(AIChangeList.step(from: 2, by: 1, count: 3), 0)
        XCTAssertEqual(AIChangeList.step(from: 0, by: -1, count: 3), 2)
        XCTAssertNil(AIChangeList.step(from: 1, by: 1, count: 0))
    }
}
