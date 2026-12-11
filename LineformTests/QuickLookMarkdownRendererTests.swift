import XCTest
import AppKit
// No @testable import: QuickLookMarkdownRenderer is compiled directly into this test target.

final class QuickLookMarkdownRendererTests: XCTestCase {
    // MARK: - Extraction / block rendering unchanged

    func testRendererIsReachableAndRendersHeadingBold() {
        let output = QuickLookMarkdownRenderer.render("# Title\n")
        XCTAssertTrue(output.string.contains("Title"))
        // Heading uses a bold font (existing block behavior, unchanged by the extraction).
        let font = output.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertNotNil(font)
        XCTAssertTrue(font!.fontDescriptor.symbolicTraits.contains(.bold))
    }

    func testPlainParagraphRendersAsBodyText() {
        let output = QuickLookMarkdownRenderer.render("just some words\n")
        XCTAssertEqual(output.string, "just some words\n")
    }

    // MARK: - Inline formatting

    private func base() -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.labelColor]
    }

    private func hasTrait(_ s: NSAttributedString, _ trait: NSFontDescriptor.SymbolicTraits) -> Bool {
        var found = false
        s.enumerateAttribute(.font, in: NSRange(location: 0, length: s.length)) { value, _, stop in
            if let f = value as? NSFont, f.fontDescriptor.symbolicTraits.contains(trait) {
                found = true; stop.pointee = true
            }
        }
        return found
    }

    func testBoldMarkersRemovedAndTraitApplied() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "a **b** c", baseAttributes: base())
        XCTAssertEqual(s.string, "a b c")
        XCTAssertTrue(hasTrait(s, .bold))
    }

    func testItalicMarkersRemovedAndTraitApplied() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "a *b* c", baseAttributes: base())
        XCTAssertEqual(s.string, "a b c")
        XCTAssertTrue(hasTrait(s, .italic))
    }

    func testInlineCodeIsMonospacedAndLiteral() {
        // A marker inside code stays literal (code wins precedence).
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "x `**y**` z", baseAttributes: base())
        XCTAssertEqual(s.string, "x **y** z")
        XCTAssertTrue(hasTrait(s, .monoSpace))
        XCTAssertFalse(hasTrait(s, .bold))
    }

    func testLinkTextShownWithLinkAttribute() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "see [docs](https://example.com) now", baseAttributes: base())
        XCTAssertEqual(s.string, "see docs now")
        var url: Any?
        s.enumerateAttribute(.link, in: NSRange(location: 0, length: s.length)) { value, _, stop in
            if value != nil { url = value; stop.pointee = true }
        }
        XCTAssertEqual((url as? URL)?.absoluteString, "https://example.com")
    }

    func testStrikethroughApplied() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "a ~~b~~ c", baseAttributes: base())
        XCTAssertEqual(s.string, "a b c")
        var struck = false
        s.enumerateAttribute(.strikethroughStyle, in: NSRange(location: 0, length: s.length)) { value, _, stop in
            if let n = value as? Int, n != 0 { struck = true; stop.pointee = true }
        }
        XCTAssertTrue(struck)
    }

    func testUnderscoreInWordIsNotItalic() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "snake_case_name", baseAttributes: base())
        XCTAssertEqual(s.string, "snake_case_name")
        XCTAssertFalse(hasTrait(s, .italic))
    }

    // Finder's preview and the app must agree about what counts as emphasis. These two cases
    // were the last places they disagreed: Quick Look italicised the 3 in `2 * 3 * 4`, and read
    // `__init__` as bold "init" — a construct the app deliberately does not render at all.
    func testSpacedAsterisksAreNotItalic() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "2 * 3 * 4", baseAttributes: base())
        XCTAssertEqual(s.string, "2 * 3 * 4")
        XCTAssertFalse(hasTrait(s, .italic))
    }

    func testDoubleUnderscoreWordIsNotBold() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "call __init__ here", baseAttributes: base())
        XCTAssertEqual(s.string, "call __init__ here")
        XCTAssertFalse(hasTrait(s, .bold))
    }

    // Fences are the other place the hand-copy drifted: the appex knew only about ``` , so a
    // `~~~` code block rendered in Finder as prose with its delimiters showing, and a ``` block
    // quoting a `~~~` line closed early. The app matches fences per CommonMark (same delimiter
    // character), and the preview must agree — a Finder preview that disagrees with the editor is
    // the same document looking like two different files.
    func testTildeFenceRendersAsCodeNotProse() {
        let rendered = QuickLookMarkdownRenderer.render("~~~\nlet x = 1\n~~~\n").string
        XCTAssertFalse(rendered.contains("~~~"), rendered)
        XCTAssertTrue(rendered.contains("let x = 1"), rendered)
    }

    func testInnerTildeLineDoesNotCloseABacktickFence() {
        let rendered = QuickLookMarkdownRenderer.render("```\n~~~\n# Not a heading\n```\nAfter\n").string
        // The whole block, delimiters and all, stays inside the code run — so the `#` line is
        // never promoted to a heading and "After" is still ordinary prose outside the block.
        XCTAssertTrue(rendered.contains("~~~"), rendered)
        XCTAssertTrue(rendered.contains("# Not a heading"), rendered)
        XCTAssertTrue(rendered.contains("After"), rendered)
    }

    func testEscapedMarkerRendersLiterally() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: #"a \*b\* c"#, baseAttributes: base())
        XCTAssertEqual(s.string, "a *b* c")
        XCTAssertFalse(hasTrait(s, .italic))
    }

    // MARK: Embedded pictures (spec 2026-11-30-embedded-images-design.md)

    /// Finder never shows a base64 wall: the `data:image` definition line is hidden (as in the
    /// app) and its use reads as the 🖼 placeholder (the appex draws no pictures).
    func testEmbeddedPictureDefinitionIsHiddenAndItsUseIsAPlaceholder() {
        let text = "Intro\n\n![shot][image1]\n\n![][image1]\n\n![][missing]\n\n[image1]: <data:image/png;base64,iVBORw0KGgoAAAANSUhEUg>\r\n"
        let s = QuickLookMarkdownRenderer.render(text).string
        XCTAssertFalse(s.contains("iVBORw0KGgo"))
        XCTAssertFalse(s.contains("[image1]:"))
        XCTAssertTrue(s.contains("🖼 shot"))
        XCTAssertTrue(s.contains("🖼 Image"))
        XCTAssertTrue(s.contains("![][missing]"), "a missing definition stays text, as in the app")
    }

    func testInlineDataPictureLabelIsNotBase64Noise() {
        let s = QuickLookMarkdownRenderer.applyInlineFormatting(to: "See ![](data:image/png;base64,ab/cd/ef) here", baseAttributes: base())
        XCTAssertEqual(s.string, "See 🖼 Image here")
    }

    // MARK: Size cap (2026-12-11 audit)

    /// A file over the cap is read only up to it and shown as plain text, so a huge log never
    /// stalls the Finder preview; a cut multi-byte character is dropped, never shown as garbage.
    func testAFileOverTheCapIsReadOnlyUpToIt() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ql-cap-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("# Big\n\nlog line é".utf8).write(to: url)

        let whole = try QuickLookPreviewText.load(at: url, maximumBytes: 100)
        XCTAssertEqual(whole, .init(text: "# Big\n\nlog line é", isTruncated: false))

        // 18 bytes in all; a 17-byte cut falls inside the two-byte "é".
        let start = try QuickLookPreviewText.load(at: url, maximumBytes: 17)
        XCTAssertTrue(start.isTruncated)
        XCTAssertEqual(start.text, "# Big\n\nlog line ")
    }

    /// An export with one base64 screenshot is well over 1 MB of text; it still renders formatted,
    /// with its picture placeholder, untruncated (2026-12-11: a 1 MB byte cap turned it into raw
    /// text).
    func testADocumentWithALargeBase64PictureStillRendersFormatted() throws {
        let payload = String(repeating: "iVBORw0KGgoAAAANSUhEUgAA", count: 80_000) // ~1.9 MB
        let text = "# Report\n\nSome **bold** words.\n\n![Screenshot](data:image/png;base64,\(payload))\n\n"
            + "![Chart][chart]\n\n[chart]: data:image/png;base64,\(payload)\n\nThe end."
        XCTAssertGreaterThan(text.utf8.count, 2 * QuickLookPreviewText.maximumRenderedBytes)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ql-picture-\(UUID().uuidString).md")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(text.utf8).write(to: url)

        let file = try QuickLookPreviewText.load(at: url)
        XCTAssertFalse(file.isTruncated)
        let shown = QuickLookPreviewText.render(file).string
        XCTAssertTrue(shown.contains("Report"))
        XCTAssertTrue(shown.contains("The end."))
        XCTAssertFalse(shown.contains("**"), "formatted, not raw text")
        XCTAssertFalse(shown.contains("iVBORw0K"), "no payload, ever")
        XCTAssertFalse(shown.contains("[chart]:"), "the definition line stays hidden")
        XCTAssertFalse(shown.contains(QuickLookPreviewText.truncationNote))
        let small = text.replacingOccurrences(of: payload, with: "iVBORw0KGgo")
        XCTAssertEqual(shown, QuickLookMarkdownRenderer.render(small).string, "eliding payloads changes nothing on screen")
    }

    func testTextOverTheRenderedCapShowsItsFormattedBeginningAndSaysSo() {
        let line = "A **log** line with some words in it.\n"
        let text = "# Log\n\n" + String(repeating: line, count: 40_000) // ~1.6 MB
        let prepared = QuickLookPreviewText.prepare(.init(text: text, isTruncated: false))
        XCTAssertTrue(prepared.isTruncated)
        XCTAssertLessThanOrEqual(prepared.text.utf8.count, QuickLookPreviewText.maximumRenderedBytes)
        XCTAssertTrue(prepared.text.hasSuffix("\n"), "cut at a line break")

        let shown = QuickLookPreviewText.render(.init(text: text, isTruncated: false)).string
        XCTAssertTrue(shown.hasPrefix("Log"))
        XCTAssertFalse(shown.prefix(500).contains("**"), "the beginning is formatted")
        XCTAssertTrue(shown.hasSuffix(QuickLookPreviewText.truncationNote))
    }

    func testAUTF16FileCutAtTheReadCapDecodesAsUTF16() {
        var data = Data([0xFF, 0xFE])
        data.append("Café notes ✓".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(QuickLookPreviewText.decodePrefix(data), "Café notes ✓")
        XCTAssertEqual(QuickLookPreviewText.decodePrefix(data.dropLast(1)), "Café notes ", "an odd last byte is dropped")
        var bigEndian = Data([0xFE, 0xFF])
        bigEndian.append("Notes".data(using: .utf16BigEndian)!)
        XCTAssertEqual(QuickLookPreviewText.decodePrefix(bigEndian), "Notes")
    }
}
