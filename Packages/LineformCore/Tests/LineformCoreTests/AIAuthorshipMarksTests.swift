import XCTest
@testable import LineformCore

/// Lighter AI ink leaves only the word the writer edits (change-marks spec §13).
final class AIAuthorshipMarksTests: XCTestCase {
    private func edit(_ text: inout String, _ range: NSRange, _ replacement: String, _ marks: inout AIAuthorshipMarks) {
        let ns = NSMutableString(string: text)
        ns.replaceCharacters(in: range, with: replacement)
        text = ns as String
        marks.applyEdit(in: range, replacementLength: (replacement as NSString).length, newText: ns)
    }

    private func marked(_ text: String, _ marks: AIAuthorshipMarks) -> [String] {
        marks.marks.ranges.map { (text as NSString).substring(with: $0) }
    }

    func testAnEditInsideAWordDropsThatWordOnly() {
        var text = "Keep the colour bright."
        var marks = AIAuthorshipMarks()
        marks.add(NSRange(location: 5, length: 17))  // "the colour bright"
        edit(&text, NSRange(location: 13, length: 0), "x", &marks)  // inside "colour"
        XCTAssertEqual(text, "Keep the coloxur bright.")
        XCTAssertEqual(marked(text, marks), ["the ", " bright"])
    }

    func testEditsBeforeAndAfterShiftTheMarks() {
        var text = "AI words here. Mine."
        var marks = AIAuthorshipMarks()
        marks.add(NSRange(location: 0, length: 13))
        edit(&text, NSRange(location: 0, length: 0), "Intro. ", &marks)
        XCTAssertEqual(marked(text, marks), ["AI words here"])
        edit(&text, NSRange(location: (text as NSString).length, length: 0), " More.", &marks)
        XCTAssertEqual(marked(text, marks), ["AI words here"])
    }

    func testTypingASpaceAfterAnAIWordKeepsIt() {
        var text = "Hello"
        var marks = AIAuthorshipMarks()
        marks.add(NSRange(location: 0, length: 5))
        edit(&text, NSRange(location: 5, length: 0), " ", &marks)
        XCTAssertEqual(marked(text, marks), ["Hello"])
        edit(&text, NSRange(location: 6, length: 0), "x", &marks)
        XCTAssertEqual(marked(text, marks), ["Hello"], "a new word after it is not an edit of it")
    }

    /// Undoing an accept puts the original back over the accepted text: its marks go with it.
    func testUndoOfAnAcceptRemovesItsMarks() {
        var text = "It is good."
        var marks = AIAuthorshipMarks()
        marks.add(NSRange(location: 6, length: 4))  // "good" accepted
        edit(&text, NSRange(location: 6, length: 4), "fine", &marks)  // the undo restores "fine"
        XCTAssertTrue(marks.isEmpty)
    }

    func testCJKEditKeepsTheNeighbours() {
        var text = "今日は晴れ"
        var marks = AIAuthorshipMarks()
        marks.add(NSRange(location: 0, length: 5))
        edit(&text, NSRange(location: 3, length: 1), "雨", &marks)
        XCTAssertEqual(marked(text, marks), ["今日は", "れ"])
    }
}
