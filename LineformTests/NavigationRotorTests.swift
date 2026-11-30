import AppKit
import XCTest
import LineformCore
@testable import Lineform

/// The Mac's Headings, Links, Lists and Changed text rotors (small-builds spec §2.2): on the Write
/// editor and the Read preview themselves, stepping over the right text, never moving the caret,
/// and fresh after an edit.
@MainActor
final class NavigationRotorTests: XCTestCase {
    private let text = "# One\n\nSee [the site](https://a.b).\n\n- a\n- b\n\n```\n# not\n```\n\n## Two\n"

    private func editor(_ text: String) -> LineformTextView {
        let view = LineformTextView()
        view.string = text
        view.setSelectedRange(NSRange(location: 0, length: 0))
        return view
    }

    private func substring(_ range: NSRange?, of view: NSTextView) -> String? {
        range.map { (view.string as NSString).substring(with: $0) }
    }

    func testTheEditorHasTheThreeSystemRotors() {
        let view = editor(text)
        let types = view.accessibilityCustomRotors().map(\.type)
        XCTAssertTrue(types.contains(.heading))
        XCTAssertTrue(types.contains(.link))
        XCTAssertTrue(types.contains(.list))
        XCTAssertFalse(view.accessibilityCustomRotors().contains { $0.label == TextNavigationRotors.changedTextRotorName },
                       "no Changed text rotor while nothing is orange")
    }

    func testWriteStepsByHeadingLinkAndListWithoutMovingTheCaret() {
        let view = editor(text)
        let rotors = view.navigationRotors
        let first = rotors.target(kind: 0, from: nil, forward: true)
        XCTAssertEqual(substring(first, of: view), "# One")
        XCTAssertEqual(substring(rotors.target(kind: 0, from: first, forward: true), of: view), "## Two",
                       "the heading inside the fence is skipped")
        XCTAssertEqual(substring(rotors.target(kind: 1, from: nil, forward: true), of: view), "the site")
        XCTAssertEqual(substring(rotors.target(kind: 2, from: nil, forward: true), of: view), "- a\n- b")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 0, length: 0))
    }

    func testARotorStepAfterAnEditUsesFreshRanges() {
        let view = editor(text)
        _ = view.navigationRotors.target(kind: 0, from: nil, forward: true)
        view.string = "Intro\n\n# Moved\n"
        view.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertEqual(substring(view.navigationRotors.target(kind: 0, from: nil, forward: true), of: view), "# Moved")
        // An item from before the edit, now past the end, lands on nothing.
        XCTAssertNil(view.navigationRotors.target(kind: 0, from: NSRange(location: 40, length: 5), forward: true))
    }

    func testChangedTextStepsOverTheOrangeRuns() {
        let view = editor("First line\nSecond line\n")
        let marks = DocumentChangeMarks()
        let length = (view.string as NSString).length
        marks.set(changed: TextMarks([NSRange(location: 11, length: 6)]), ai: TextMarks(), textLength: length,
                  generation: marks.beginReload(textLength: length))
        view.attachChangeMarks(marks)
        XCTAssertTrue(view.accessibilityCustomRotors().contains { $0.label == TextNavigationRotors.changedTextRotorName })
        XCTAssertEqual(substring(view.navigationRotors.target(kind: 3, from: nil, forward: true), of: view), "Second")
    }

    func testReadStepsOverTheRender() {
        let preview = MarkdownPreviewTextView()
        preview.apply(text: text, profile: .original)
        let types = preview.accessibilityCustomRotors().map(\.type)
        XCTAssertTrue(types.contains(.heading) && types.contains(.link) && types.contains(.list))
        let rotors = preview.navigationRotors
        let first = rotors.target(kind: 0, from: nil, forward: true)
        XCTAssertEqual(substring(first, of: preview), "One")
        XCTAssertEqual(substring(rotors.target(kind: 0, from: first, forward: true), of: preview), "Two")
        XCTAssertEqual(substring(rotors.target(kind: 1, from: nil, forward: true), of: preview), "the site")
        XCTAssertNotNil(rotors.target(kind: 2, from: nil, forward: true))
    }
}
