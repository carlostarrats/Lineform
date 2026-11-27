import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// The Mac Read view measures its copy and Reconnect pills only for the overlay window (a page
/// above the visible one to a page below it), the iPhone's `overlayWindow` rule. Before, the first
/// draw measured every code block, and a block near the end of a 1 MB file laid out the whole
/// text (about 0.9 s).
@MainActor
final class ReadPillWindowingTests: XCTestCase {
    /// A long document with a code block every few paragraphs and one at the very end.
    static let largeDocument: String = {
        var parts: [String] = []
        var index = 0
        var length = 0
        while length < 600_000 {
            let paragraph = "Paragraph \(index) of calm, ordinary prose that wraps across the reading column a couple of times at the default size, so the layout has real work to do."
            parts.append(paragraph)
            length += paragraph.utf16.count
            if index % 12 == 6 {
                parts.append("```swift\nlet value\(index) = \(index)\n```")
            }
            index += 1
        }
        parts.append("```\nthe last block\n```")
        return parts.joined(separator: "\n\n")
    }()

    private func makeReader(_ text: String) -> (NSScrollView, MarkdownPreviewTextView) {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        scrollView.hasVerticalScroller = true
        let textView = MarkdownPreviewTextView()
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        scrollView.documentView = textView
        textView.apply(text: text, profile: .original)
        return (scrollView, textView)
    }

    func testPillsAtTheTopDoNotLayOutTheWholeText() throws {
        let (_, reader) = makeReader(Self.largeDocument)
        let layoutManager = try XCTUnwrap(reader.layoutManager)
        let length = try XCTUnwrap(reader.textStorage?.length)
        // A fresh layout, as on the first draw after a render.
        layoutManager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: length), actualCharacterRange: nil)
        reader.invalidateOverlayGeometry()

        let windowed = StylingTime.measure { _ = reader.pillSourceRangesForTesting() }
        XCTAssertLessThan(layoutManager.firstUnlaidCharacterIndex(), length / 4,
                          "placing the pills at the top laid the document out down to its last code block")

        let whole = StylingTime.measure {
            layoutManager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: length), actualCharacterRange: nil)
            layoutManager.ensureLayout(for: try! XCTUnwrap(reader.textContainer))
        }
        print(String(format: "[perf] Mac Read pills: %.3f ms vs full layout %.1f ms", windowed * 1000, whole * 1000))
        XCTAssertGreaterThan(whole / max(windowed, 1e-9), 4, "the pills cost about a whole layout")
    }

    /// The windowed pills are the whole set's pills for that stretch, at the top, the middle and
    /// the end: same rects, same source ranges.
    func testWindowedPillsMatchTheWholeSet() throws {
        let (scrollView, reader) = makeReader(Self.largeDocument)
        let layoutManager = try XCTUnwrap(reader.layoutManager)
        let container = try XCTUnwrap(reader.textContainer)
        layoutManager.ensureLayout(for: container)
        reader.setFrameSize(NSSize(width: 900, height: layoutManager.usedRect(for: container).height + 64))

        func assertMatches(_ place: String) {
            let all = reader.allPillSourceRangesForTesting()
            let windowed = reader.pillSourceRangesForTesting()
            XCTAssertFalse(windowed.isEmpty, place)
            for pill in windowed {
                XCTAssertTrue(all.contains { NSEqualRanges($0.sourceRange, pill.sourceRange) && $0.rect == pill.rect },
                              "\(place): a windowed pill the whole set does not have")
            }
            // Every pill on screen is in the window's set.
            let visible = scrollView.contentView.bounds
            for pill in all where pill.rect.intersects(visible) {
                XCTAssertTrue(windowed.contains { NSEqualRanges($0.sourceRange, pill.sourceRange) },
                              "\(place): a pill on screen was not placed")
            }
        }

        assertMatches("top")
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: reader.frame.height / 2))
        assertMatches("middle")
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: reader.frame.height - 700))
        assertMatches("end")
    }
}

private enum StylingTime {
    static func measure(_ body: () throws -> Void) rethrows -> TimeInterval {
        let start = CFAbsoluteTimeGetCurrent()
        try body()
        return CFAbsoluteTimeGetCurrent() - start
    }
}
