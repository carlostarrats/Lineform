import XCTest
@testable import LineformCore

/// One recognized page → blocks: the recognizer's title, a larger short line as a heading, bullets
/// and numbers as list items (glyphs gone, numbers kept), everything else paragraphs. The text is
/// never changed. Sizes here are made up; the thresholds themselves are tuned on real pages and
/// never pinned.
final class ScanLayoutTests: XCTestCase {
    /// A line whose letters are `size` wide each (normalised), laid out like a printed line.
    private func line(_ text: String, size: Double = 0.01, y: Double = 0) -> ScanLine {
        ScanLine(text: text, box: ScanBox(x: 0.1, y: y, width: size * Double(text.count), height: size * 1.8))
    }

    private func block(_ lines: [String], size: Double = 0.01, isTitle: Bool = false, marker: String? = nil) -> ScanTextBlock {
        ScanTextBlock(lines: lines.map { line($0, size: size) }, isTitle: isTitle, listMarker: marker)
    }

    private let body = [
        "Common terns arrive in late April and nest on the shingle spit. They feed in the",
        "shallow channels at the mouth of the river and can be seen diving for small fish.",
    ]

    func testTitleHeadingsListsAndParagraphs() {
        let page = ScanPage(blocks: [
            block(["Birds of the Estuary"], size: 0.023, isTitle: true),
            block(["Terns"], size: 0.017),
            block(body),
            block(["Where to look"], size: 0.016),
            block(["• The north end of the spit"]),
            block(["◦ The old jetty at low tide"]),
            block(["3. Wait at the second hide"]),
            block(["12) Then walk home"]),
        ])
        XCTAssertEqual(ScanLayout.blocks(for: page), [
            .title(["Birds of the Estuary"]),
            .heading("Terns"),
            .paragraph(body),
            .heading("Where to look"),
            .listItem(.bullet, ["The north end of the spit"]),
            .listItem(.bullet, ["The old jetty at low tide"]),
            .listItem(.number(3, delimiter: "."), ["Wait at the second hide"]),
            .listItem(.number(12, delimiter: ")"), ["Then walk home"]),
        ])
    }

    func testFirstBlockClearlyLargerIsTheTitleWhenTheRecognizerNamedNone() {
        let page = ScanPage(blocks: [block(["A Letter Home"], size: 0.03), block(body)])
        XCTAssertEqual(ScanLayout.blocks(for: page).first, .title(["A Letter Home"]))
    }

    func testBodySizedTextIsNeverAHeading() {
        let page = ScanPage(blocks: [block(["Short line"]), block(body), block(["Another short one"])])
        XCTAssertEqual(ScanLayout.blocks(for: page), [.paragraph(["Short line"]), .paragraph(body), .paragraph(["Another short one"])])
    }

    func testALargeLineEndingLikeASentenceIsAParagraph() {
        let page = ScanPage(blocks: [block(body), block(["This is the end."], size: 0.02)])
        XCTAssertEqual(ScanLayout.blocks(for: page).last, .paragraph(["This is the end."]))
    }

    /// The recognizer sometimes puts a whole list in one block: each marked line starts an item,
    /// and an unmarked line continues the item before it.
    func testAListInOneBlockSplitsIntoItems() {
        let page = ScanPage(blocks: [block(body), block(["- First item that", "wraps onto a second line", "- Second item"])])
        XCTAssertEqual(Array(ScanLayout.blocks(for: page).dropFirst()), [
            .listItem(.bullet, ["First item that", "wraps onto a second line"]),
            .listItem(.bullet, ["Second item"]),
        ])
    }

    /// A marker that is neither a glyph nor a plain number stays in the item's text.
    func testRecognizerMarkersOtherThanGlyphsAndNumbersAreKept() {
        let page = ScanPage(blocks: [
            block(body),
            block(["a. Lettered item"], marker: "a. "),
            block(["(2) Decorated number"], marker: "(2) "),
            block(["➢ Arrow item"], marker: "➢ "),
        ])
        XCTAssertEqual(Array(ScanLayout.blocks(for: page).dropFirst()), [
            .listItem(.bullet, ["a. Lettered item"]),
            .listItem(.bullet, ["(2) Decorated number"]),
            .listItem(.bullet, ["Arrow item"]),
        ])
    }

    /// Not markers: a number with no space after it, a year, a dash inside a word.
    func testTextThatOnlyLooksLikeAMarkerIsAParagraph() {
        for text in ["1.5 metres of rope", "2026 was a dry year", "-minus signs", "•no space"] {
            let blocks = ScanLayout.blocks(for: ScanPage(blocks: [block([text]), block(body)]))
            XCTAssertEqual(blocks.first, .paragraph([text]), text)
        }
    }

    /// CJK lines measure their wide characters as two, so a Chinese page has a body size and a
    /// larger heading reads as one.
    func testCJKPageFindsItsHeading() {
        let cjkBody = ["普通燕鸥在四月下旬抵达并在砾石沙嘴上筑巢它们在河口的浅水", "渠道里觅食整个夏天的傍晚都能看到它们潜水捕鱼"]
        func cjk(_ text: String, size: Double) -> ScanLine {
            ScanLine(text: text, box: ScanBox(x: 0, y: 0, width: size * 2 * Double(text.count), height: size * 1.8))
        }
        let page = ScanPage(blocks: [
            ScanTextBlock(lines: cjkBody.map { cjk($0, size: 0.01) }),
            ScanTextBlock(lines: [cjk("燕鸥", size: 0.016)]),
            ScanTextBlock(lines: cjkBody.map { cjk($0, size: 0.01) }),
        ])
        XCTAssertEqual(ScanLayout.blocks(for: page), [.paragraph(cjkBody), .heading("燕鸥"), .paragraph(cjkBody)])
    }

    func testEmptyLinesAndBlocksAreDropped() {
        let page = ScanPage(blocks: [block(["  "]), block([]), block(body)])
        XCTAssertEqual(ScanLayout.blocks(for: page), [.paragraph(body)])
        XCTAssertEqual(ScanLayout.blocks(for: ScanPage(blocks: [])), [])
    }

    /// NFD and CJK text comes out byte for byte.
    func testTextIsNeverNormalised() {
        let nfd = "Cafe\u{301} na\u{308}ive"
        let blocks = ScanLayout.blocks(for: ScanPage(blocks: [block([nfd]), block(body)]))
        guard case .paragraph(let lines) = blocks.first else { return XCTFail("\(blocks)") }
        XCTAssertEqual(Array(lines[0].utf8), Array(nfd.utf8))
    }
}
