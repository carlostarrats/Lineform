import XCTest
@testable import LineformCore

/// The rotors' items (Headings, Links, Lists): exact ranges in the ORIGINAL text on CRLF, BOM,
/// CJK and NFD input; nothing inside code, math or front matter; whole lists; and the same items
/// found in a render.
final class MarkdownNavigationItemsTests: XCTestCase {
    private func texts(_ ranges: [NSRange], in text: String) -> [String] {
        ranges.map { (text as NSString).substring(with: $0) }
    }

    func testHeadingsLinksAndLists() {
        let text = "# Title\n\nSee [the site](https://a.b) and [notes](n.md).\n\n- one\n- two [x](y)\n\nAfter\n\n1. a\n2. b\n"
        let items = MarkdownNavigationItems(text: text)
        XCTAssertEqual(texts(items.headings, in: text), ["# Title"])
        XCTAssertEqual(texts(items.links, in: text), ["the site", "notes", "x"])
        XCTAssertEqual(texts(items.lists, in: text), ["- one\n- two [x](y)", "1. a\n2. b"])
    }

    func testNothingInsideCodeMathOrFrontMatter() {
        let text = "---\ntitle: T\n# not\n---\n\n```\n# not a heading\n[not](a link)\n- not a list\n```\n\n$$\n[x](y)\n$$\n\n`[code](span)` and ![image](i.png) and \\[escaped](e)\n\n## Real\n"
        let items = MarkdownNavigationItems(text: text)
        XCTAssertEqual(texts(items.headings, in: text), ["## Real"])
        XCTAssertEqual(items.links, [])
        XCTAssertEqual(items.lists, [])
    }

    func testCRLFAndBOMKeepOriginalOffsets() {
        let text = "\u{FEFF}# Café\r\n\r\n- [li](u)\r\n- b\r\n\r\n## 日本語\r\n"
        let items = MarkdownNavigationItems(text: text)
        XCTAssertEqual(texts(items.headings, in: text), ["# Café", "## 日本語"])
        XCTAssertEqual(texts(items.links, in: text), ["li"])
        XCTAssertEqual(texts(items.lists, in: text), ["- [li](u)\r\n- b\r"])
    }

    func testNFDTextKeepsUTF16Offsets() {
        let decomposed = "Cafe\u{301}"
        let text = "# \(decomposed)\n\n[\(decomposed)](c.md)\n"
        let items = MarkdownNavigationItems(text: text)
        XCTAssertEqual(texts(items.headings, in: text), ["# \(decomposed)"])
        XCTAssertEqual(texts(items.links, in: text), [decomposed])
    }

    func testEmptyDocumentHasNoItems() {
        XCTAssertEqual(MarkdownNavigationItems(text: ""), MarkdownNavigationItems())
        XCTAssertEqual(MarkdownNavigationItems(text: "Just prose."), MarkdownNavigationItems())
    }

    @MainActor
    func testRenderedItemsPointAtTheRenderedText() {
        let text = "# Title\r\n\r\nRead [the guide](g.md) today.\r\n\r\n- one\r\n- two\r\n\r\n## Next\r\n"
        let rendered = MarkdownPreviewRenderer().render(text, profile: .original)
        let items = MarkdownNavigationItems(rendered: rendered, source: text)
        XCTAssertEqual(texts(items.headings, in: rendered.string), ["Title", "Next"])
        XCTAssertEqual(texts(items.links, in: rendered.string), ["the guide"])
        XCTAssertEqual(items.lists.count, 1)
        let list = texts(items.lists, in: rendered.string).first ?? ""
        XCTAssertTrue(list.contains("one") && list.contains("two"), list)
    }

    // MARK: Stepping

    func testRotorStepsForwardAndBackFromTheCaretAndTheCurrentItem() {
        let ranges = [NSRange(location: 20, length: 3), NSRange(location: 2, length: 4), NSRange(location: 40, length: 5)]
        XCTAssertEqual(MarkdownNavigationItems.rotorTarget(in: ranges, from: nil, caret: 0, forward: true), NSRange(location: 2, length: 4))
        XCTAssertEqual(MarkdownNavigationItems.rotorTarget(in: ranges, from: nil, caret: 21, forward: false), NSRange(location: 20, length: 3))
        XCTAssertEqual(MarkdownNavigationItems.rotorTarget(in: ranges, from: NSRange(location: 2, length: 4), caret: 0, forward: true),
                       NSRange(location: 20, length: 3))
        XCTAssertEqual(MarkdownNavigationItems.rotorTarget(in: ranges, from: NSRange(location: 20, length: 3), caret: 0, forward: false),
                       NSRange(location: 2, length: 4))
        XCTAssertNil(MarkdownNavigationItems.rotorTarget(in: ranges, from: NSRange(location: 40, length: 5), caret: 0, forward: true))
        XCTAssertNil(MarkdownNavigationItems.rotorTarget(in: ranges, from: NSRange(location: 2, length: 4), caret: 0, forward: false))
    }

    /// A stale item after the text got shorter is never landed on.
    func testARangePastTheEndIsSkipped() {
        let ranges = [NSRange(location: 2, length: 4), NSRange(location: 40, length: 5)]
        XCTAssertNil(MarkdownNavigationItems.rotorTarget(in: ranges, from: NSRange(location: 2, length: 4), caret: 0,
                                                         forward: true, textLength: 30))
        XCTAssertEqual(MarkdownNavigationItems.rotorTarget(in: ranges, from: nil, caret: 50, forward: false, textLength: 30),
                       NSRange(location: 2, length: 4))
    }
}
