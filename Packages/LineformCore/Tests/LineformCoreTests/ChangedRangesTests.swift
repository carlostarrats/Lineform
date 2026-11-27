import XCTest
@testable import LineformCore

/// The orange runs land on exactly the text that changed outside Lineform, in the NEW text's
/// UTF-16 offsets, on odd input too (change-marks spec §13).
final class ChangedRangesTests: XCTestCase {
    private func marked(_ old: String, _ new: String, carrying earlier: TextMarks = TextMarks()) -> [String] {
        let ns = new as NSString
        return ChangedRanges.marks(from: old, to: new, carrying: earlier).ranges.map { ns.substring(with: $0) }
    }

    func testInsertMarksOnlyTheInsertedWords() {
        XCTAssertEqual(marked("The plan ships Monday.\n", "The plan ships early Monday.\n"), ["early"])
    }

    func testReplaceMarksTheReplacement() {
        XCTAssertEqual(marked("Ship it on Monday.\nSecond line.\n", "Ship it on Friday.\nSecond line.\n"), ["Friday"])
    }

    func testDeleteOnlyDrawsNothing() {
        XCTAssertEqual(marked("Keep this and that.\n", "Keep this.\n"), [])
    }

    func testWholeRewriteMarksTheWholeText() {
        XCTAssertEqual(marked("alpha beta", "gamma delta"), ["gamma delta"])
    }

    func testIdenticalTextKeepsEarlierMarks() {
        let earlier = TextMarks([NSRange(location: 0, length: 3)])
        XCTAssertEqual(ChangedRanges.marks(from: "abc def", to: "abc def", carrying: earlier), earlier)
    }

    /// A middle past `maximumCells` falls back to one span: the whole changed middle.
    func testAMiddlePastTheCellLimitIsOneSpan() {
        let words = (0 ..< 2_100).map { "w\($0)" }
        let old = words.joined(separator: " ")
        let new = words.reversed().joined(separator: " ")
        let marks = ChangedRanges.marks(from: old, to: new)
        XCTAssertEqual(marks.count, 1)
        XCTAssertLessThanOrEqual(NSMaxRange(marks.ranges[0]), (new as NSString).length)
    }

    func testCRLFOffsetsAreInTheOriginalText() {
        let old = "# Plan\r\n\r\nShip Monday.\r\nThen rest.\r\n"
        let new = "# Plan\r\n\r\nShip Friday.\r\nThen rest.\r\n"
        XCTAssertEqual(marked(old, new), ["Friday"])
    }

    func testBOMIsKeptAndNeverMarked() {
        let old = "\u{FEFF}# Title\nbody one\n"
        let new = "\u{FEFF}# Title\nbody two\n"
        XCTAssertEqual(marked(old, new), ["two"])
        XCTAssertEqual(marked("# Title\n", "\u{FEFF}# Title\n"), [], "adding only a BOM draws nothing")
    }

    func testLineEndingOnlyChangeDrawsNothing() {
        XCTAssertEqual(marked("one\r\ntwo\r\nthree\r\n", "one\ntwo\nthree\n"), [])
        XCTAssertEqual(marked("one\ntwo\n", "one\r\ntwo\r\n"), [])
    }

    func testCJKAndEmojiStayWhole() {
        XCTAssertEqual(marked("今日は晴れ。\n", "今日は雨。\n"), ["雨"])
        XCTAssertEqual(marked("Go 👍🏽 now\n", "Go 🚀 now\n"), ["🚀"])
    }

    func testNFDAccentsStayWhole() {
        let old = "cafe\u{301} ouvert\n"
        let new = "cafe\u{301} ferme\u{301}\n"
        XCTAssertEqual(marked(old, new), ["ferme\u{301}"])
    }

    func testCanonicallyEqualTextIsNoChange() {
        XCTAssertEqual(marked("caf\u{E9}\n", "cafe\u{301}\n"), [])
    }

    /// Two reloads add up: unchanged text keeps the first mark, text the second change replaced
    /// takes the new one.
    func testEarlierMarksAreCarriedThroughASecondDiff() {
        let first = "Alpha beta gamma.\nDelta.\n"
        let second = "Alpha BETA gamma.\nDelta.\n"
        let afterFirst = ChangedRanges.marks(from: first, to: second)
        let third = "Intro line.\nAlpha BETA gamma.\nDelta EPSILON.\n"
        XCTAssertEqual(marked(second, third, carrying: afterFirst), ["Intro line.", "BETA", "EPSILON"])

        // The second change replaces the first-marked word: only the new mark remains.
        let fourth = "Alpha Bee gamma.\nDelta.\n"
        XCTAssertEqual(marked(second, fourth, carrying: afterFirst), ["Bee"])
    }

    /// Every range sits on composed-character edges of the new text.
    func testRangesAreOnComposedCharacterEdges() {
        let old = "e\u{301}t\u{E9} 🇫🇷 中文 x\r\n"
        let new = "e\u{301}te\u{301} 🇩🇪 中国 y\r\n"
        let ns = new as NSString
        for range in ChangedRanges.marks(from: old, to: new).ranges {
            XCTAssertEqual(ns.rangeOfComposedCharacterSequences(for: range), range)
        }
    }
}
