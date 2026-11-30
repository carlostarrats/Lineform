import AppKit
import XCTest
@testable import Lineform
@testable import LineformCore

/// The Mac presentation (slides spec §4, §11). It hosts a real window, so it lives in
/// `LineformHosted` only (never the default plan).
@MainActor
final class PresentationHostedTests: XCTestCase {
    private let deck = "# One\n\n---\n\n# Two\n\nText\n\n---\n\n# Three"

    override func tearDown() {
        PresentationWindowController.current?.end()
        super.tearDown()
    }

    private func present(_ text: String, at location: Int = 0) throws -> PresentationWindowController {
        try XCTUnwrap(PresentationWindowController.present(
            text: text, startingAt: location, profile: .original, documentDirectory: nil, from: nil
        ))
    }

    func testNotOfferedUnderTwoSlides() {
        XCTAssertNil(PresentationWindowController.present(
            text: "One slide only", startingAt: 0, profile: .original, documentDirectory: nil, from: nil
        ))
        XCTAssertNil(PresentationWindowController.current)
    }

    func testKeysMoveAndEscEnds() throws {
        let controller = try present(deck)
        let model = controller.model
        controller.handle(keyCode: 124, characters: "")   // →
        XCTAssertEqual(model.deck.index, 1)
        controller.handle(keyCode: 123, characters: "")   // ←
        XCTAssertEqual(model.deck.index, 0)
        controller.handle(keyCode: 49, characters: " ")   // Space
        controller.handle(keyCode: 121, characters: "")   // Page Down
        XCTAssertEqual(model.deck.index, 2)
        controller.handle(keyCode: 116, characters: "")   // Page Up
        XCTAssertEqual(model.deck.index, 1)
        XCTAssertTrue(controller.isKeepingDisplayAwake)
        controller.handle(keyCode: 53, characters: "")    // Esc
        XCTAssertNil(PresentationWindowController.current)
        XCTAssertFalse(controller.isKeepingDisplayAwake, "the display-sleep activity ends with it")
    }

    func testGOpensAndClosesTheOverviewWithoutEnding() throws {
        let controller = try present(deck)
        controller.handle(keyCode: 5, characters: "g")
        XCTAssertTrue(controller.model.isShowingOverview)
        controller.handle(keyCode: 5, characters: "g")
        XCTAssertFalse(controller.model.isShowingOverview)
        controller.handle(keyCode: 5, characters: "g")
        controller.handle(keyCode: 53, characters: "")
        XCTAssertFalse(controller.model.isShowingOverview)
        XCTAssertNotNil(PresentationWindowController.current, "Esc closes the grid, not the presentation")
    }

    func testStartsAtTheSlideBeingReadAndFollowsChanges() throws {
        let location = (deck as NSString).range(of: "Text").location
        let controller = try present(deck, at: location)
        XCTAssertEqual(controller.model.deck.index, 1)
        controller.documentTextChanged("# One\n\n---\n\n# Two")
        XCTAssertEqual(controller.model.deck.index, 1)
        controller.documentTextChanged("# One")
        XCTAssertEqual(controller.model.deck.index, 0, "clamped")
    }

    func testPresentingNeverWritesTheNote() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("present-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Talk.md")
        try Data(deck.utf8).write(to: url)
        let controller = try XCTUnwrap(PresentationWindowController.present(
            text: deck, startingAt: 0, profile: .original, documentDirectory: folder, from: nil
        ))
        controller.handle(keyCode: 124, characters: "")
        controller.end()
        XCTAssertEqual(try Data(contentsOf: url), Data(deck.utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Talk.md"])
    }
}
