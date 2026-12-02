import UIKit
import XCTest
@testable import LineformiOS

/// The hosted app's own launch: a fresh launch shows one empty, editable document that fills the
/// window.
@MainActor
final class DocumentLaunchTests: XCTestCase {
    func testFreshLaunchShowsEmptyDocument() throws {
        let textView = try XCTUnwrap(waitForEditor(), "the launched app shows no editor")
        XCTAssertEqual(textView.text, "")
        XCTAssertTrue(textView.isEditable)
        XCTAssertNil(textView.textLayoutManager)
        let window = try XCTUnwrap(textView.window)
        let frame = textView.convert(textView.bounds, to: window)
        XCTAssertEqual(frame.width, window.bounds.width, "the document spans the window's width")
        XCTAssertEqual(frame.minY, window.bounds.minY, "no bar sits above the document")
    }

    // MARK: - The keyboard at launch

    private var blankLaunch: LaunchKeyboard.Page {
        LaunchKeyboard.Page(isPrepared: true, isSceneActive: true)
    }

    func testBlankLaunchRaisesTheKeyboard() {
        XCTAssertEqual(LaunchKeyboard.decide(blankLaunch), .raise)
        XCTAssertTrue(LaunchKeyboard.isOwed(isRunningUnderTests: false, showsFirstRun: false))
        XCTAssertFalse(LaunchKeyboard.isOwed(isRunningUnderTests: true, showsFirstRun: false))
        XCTAssertFalse(LaunchKeyboard.isOwed(isRunningUnderTests: false, showsFirstRun: true), "Start Writing lands without it")
    }

    func testLaunchKeyboardWaitsForTheRestoreAndForPrompts() {
        var page = blankLaunch
        page.isPrepared = false
        XCTAssertEqual(LaunchKeyboard.decide(page), .wait, "a reopened document may still arrive")
        page = blankLaunch
        page.isSceneActive = false
        XCTAssertEqual(LaunchKeyboard.decide(page), .wait)
        page = blankLaunch
        page.isShowingPrompt = true
        XCTAssertEqual(LaunchKeyboard.decide(page), .wait, "What's New shows first")
        page = blankLaunch
        page.isOpening = true
        XCTAssertEqual(LaunchKeyboard.decide(page), .wait)
    }

    func testLaunchKeyboardIsNeverRaisedOverADocumentToRead() {
        var page = blankLaunch
        page.hasFile = true
        XCTAssertEqual(LaunchKeyboard.decide(page), .drop, "a reopened or opened file is read first")
        page = blankLaunch
        page.hasText = true
        XCTAssertEqual(LaunchKeyboard.decide(page), .drop)
        page = blankLaunch
        page.mode = .read
        XCTAssertEqual(LaunchKeyboard.decide(page), .drop)
        page = blankLaunch
        page.hasLeftThePage = true
        XCTAssertEqual(LaunchKeyboard.decide(page), .drop)
        // A file wins even while something else would only make it wait.
        page = LaunchKeyboard.Page(isPrepared: false, hasFile: true)
        XCTAssertEqual(LaunchKeyboard.decide(page), .drop)
    }

    private func waitForEditor(timeout: TimeInterval = 5) -> LineformTextView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let found = Self.editors().first { return found }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return nil
    }

    private static func editors() -> [LineformTextView] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .flatMap { find(in: $0) }
    }

    private static func find(in view: UIView) -> [LineformTextView] {
        if let editor = view as? LineformTextView { return [editor] }
        return view.subviews.flatMap { find(in: $0) }
    }
}
