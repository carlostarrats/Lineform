import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// Mac Line focus draws only in Read, washes all but whole lines, and ↓ moves the page by one line.
@MainActor
final class ReadLineFocusTests: XCTestCase {
    func testBandWashAndStep() throws {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        scrollView.hasVerticalScroller = true
        let view = MarkdownPreviewTextView()
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        scrollView.documentView = view
        var profile = ReadingProfile.original
        profile.lineFocus = .one
        let text = (0..<80).map { "Line \($0) of the document." }.joined(separator: "\n\n")
        view.apply(text: text, profile: profile)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.sizeToFit()

        view.updateLineFocus()
        XCTAssertNil(view.lineFocusOverlay, "Split's preview draws no band")
        view.isReadMode = true
        let overlay = try XCTUnwrap(view.lineFocusOverlay)
        XCTAssertFalse(overlay.isHidden)
        XCTAssertEqual(overlay.washRects.count, 2, "above and below the band")
        let gap = overlay.washRects[1].minY - overlay.washRects[0].maxY
        let firstLine = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: 0, layoutManager: view.layoutManager!))
        XCTAssertEqual(gap, firstLine.height, accuracy: 0.5, "the band is one whole line")

        let before = scrollView.contentView.bounds.minY
        XCTAssertTrue(view.stepLineFocus(by: 1))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5)) // the move animates unless Reduce Motion
        XCTAssertGreaterThan(scrollView.contentView.bounds.minY, before, "↓ moved the page")

        profile.lineFocus = .off
        view.apply(text: text, profile: profile)
        XCTAssertTrue(overlay.isHidden)
        XCTAssertFalse(view.stepLineFocus(by: 1), "off: the key does its usual job")
    }
}
