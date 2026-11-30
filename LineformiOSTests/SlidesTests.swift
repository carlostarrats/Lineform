import LineformCore
import UIKit
import XCTest
@testable import LineformiOS

/// Slides on iPhone (slides spec §5.1, §7, §11): presenting never edits or writes the note; Present
/// is listed only from the cached answer; a change keeps the slide number, clamped; the screen
/// stays awake and is put back; VoiceOver hears the position and can move and end.
@MainActor
final class SlidesTests: XCTestCase {
    private var folder: URL!
    private let deck = "# One\n\n---\n\n# Two\n\nText\n\n---\n\n# Three"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("slides-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        SlidesAvailability.reset()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        SlidesAvailability.reset()
    }

    func testPresentingLeavesTheTextAndFileUntouched() async throws {
        let url = folder.appendingPathComponent("Talk.md")
        let original = "\u{FEFF}" + deck.replacingOccurrences(of: "\n", with: "\r\n")
        try Data(original.utf8).write(to: url)
        let saveFolder = folder!
        let document = OpenDocument(folderProvider: { saveFolder })
        try await document.open(url)
        let opened = document.text
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date

        let presentation = SlidesPresentation(text: document.text, startingAt: 0)
        XCTAssertEqual(presentation.count, 3)
        presentation.move(by: 1)
        presentation.move(by: 5)
        presentation.update(text: document.text)

        XCTAssertEqual(document.text, opened)
        XCTAssertEqual(try Data(contentsOf: url), Data(original.utf8))
        let after = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        XCTAssertEqual(before, after)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Talk.md"])
    }

    func testPresentIsListedOnlyFromTheCachedAnswer() async {
        XCTAssertNil(SlidesAvailability.cached(for: deck), "nothing is worked out until asked in the background")
        await SlidesAvailability.check(deck)
        XCTAssertEqual(SlidesAvailability.cached(for: deck), true)
        XCTAssertTrue(WordMenuItem.visible(hasHistory: false, hasSlides: true).contains(.present))

        await SlidesAvailability.check("No breaks.")
        XCTAssertEqual(SlidesAvailability.cached(for: "No breaks."), false)
        XCTAssertNil(SlidesAvailability.cached(for: deck), "kept for the last text only")
    }

    func testChangeWhilePresentingKeepsTheSlideClamped() {
        let presentation = SlidesPresentation(text: deck, startingAt: 0)
        presentation.move(by: 2)
        presentation.update(text: deck + "\n\n---\n\n# Four")
        XCTAssertEqual(presentation.index, 2)
        presentation.update(text: "# One\n\n---\n\n# Two")
        XCTAssertEqual(presentation.index, 1)
    }

    func testStartsAtTheSlideBeingRead() {
        let location = (deck as NSString).range(of: "Text").location
        XCTAssertEqual(SlidesPresentation(text: deck, startingAt: location).index, 1)
    }

    func testIdleTimerIsOffWhilePresentingAndRestoredAfter() {
        var disabled = false
        let timer = SlidesIdleTimer(read: { disabled }, write: { disabled = $0 })
        timer.begin()
        XCTAssertTrue(disabled)
        timer.begin()
        timer.end()
        XCTAssertFalse(disabled, "put back as it was")

        disabled = true
        timer.begin()
        timer.end()
        XCTAssertTrue(disabled, "an already-awake screen stays awake")
    }

    func testVoiceOverHearsThePositionAndCanMoveAndEnd() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 844, height: 390))
        let view = SlideTextView.make()
        let presentation = SlidesPresentation(text: deck, startingAt: 0)
        var ended = false
        view.presentation = presentation
        view.onEnd = { ended = true }
        view.frame = window.bounds
        window.addSubview(view)
        window.isHidden = false
        view.show(profile: .original, documentDirectory: nil)
        view.layoutIfNeeded()

        XCTAssertEqual(view.accessibilityLabel, presentation.positionLabel)
        XCTAssertTrue(view.accessibilityValue?.contains("One") == true, "the slide's value is its text")
        let actions = try XCTUnwrap(view.accessibilityCustomActions)
        XCTAssertEqual(actions.count, 3)
        _ = actions[0].actionHandler?(actions[0])
        XCTAssertEqual(presentation.index, 1)
        XCTAssertTrue(view.accessibilityValue?.contains("Two") == true)
        _ = actions[1].actionHandler?(actions[1])
        XCTAssertEqual(presentation.index, 0)
        XCTAssertTrue(view.accessibilityScroll(.left))
        XCTAssertEqual(presentation.index, 1)
        XCTAssertTrue(view.accessibilityPerformEscape())
        XCTAssertTrue(ended)
        window.isHidden = true
    }
}
