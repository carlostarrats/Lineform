import Foundation
import XCTest
@testable import LineformCore

/// "Is this the same text" and what depends on it: the unsaved state and the save's folder listing.
final class TextIdentityTests: XCTestCase {
    /// A string as a text view hands it back: an `NSString`, not a native Swift string.
    private func bridged(_ text: String) -> String { NSMutableString(string: text).copy() as! NSString as String }

    func testSameTextComparesUnitForUnit() {
        let text = "The café’s “quick” brown fox\r\nnaïve 日本語 👩‍👩‍👧\n"
        XCTAssertTrue(TextIdentity.same(text, bridged(text)))
        XCTAssertTrue(TextIdentity.same(bridged(text), bridged(text)))
        XCTAssertFalse(TextIdentity.same(text, text + " "))
        XCTAssertFalse(TextIdentity.same(bridged(text + "x"), bridged(text + "y")))
        XCTAssertTrue(TextIdentity.same("", ""))
        XCTAssertTrue(TextIdentity.same(nil as String?, nil))
        XCTAssertFalse(TextIdentity.same(nil, ""))
    }

    func testPrecomposedAndDecomposedAccentsAreDifferentText() {
        // Different bytes in the file, so a change the save must not skip.
        XCTAssertEqual("é", "e\u{301}")
        XCTAssertFalse(TextIdentity.same("é", "e\u{301}"))
    }

    func testNativeCopyKeepsTheTextAndItsLength() {
        let text = "# Title\n\nThe café’s “quick” fox 👩‍👩‍👧 日本語\r\n"
        let copy = TextIdentity.native(bridged(text))
        XCTAssertEqual(copy, text)
        XCTAssertEqual((copy as NSString).length, (text as NSString).length)
        XCTAssertTrue(TextIdentity.same(copy, text))
        XCTAssertEqual(TextIdentity.native(""), "")
        XCTAssertEqual(DocumentStatistics(text: copy), DocumentStatistics(text: text))
    }

    @MainActor
    func testUnsavedStateFollowsTheSavedText() {
        let status = DocumentSaveStatus.testInstance()
        let id = UUID()
        XCTAssertFalse(status.isDirty(documentID: id, currentText: "anything"), "never saved is not dirty")
        status.markSaved(documentID: id, text: bridged("café one"))
        XCTAssertFalse(status.isDirty(documentID: id, currentText: "café one"))
        XCTAssertFalse(status.isDirty(documentID: id, currentText: bridged("café one")))
        XCTAssertTrue(status.isDirty(documentID: id, currentText: "café two"), "same length, other text")
        XCTAssertTrue(status.isDirty(documentID: id, currentText: "café one."))
        status.markSaved(documentID: id, text: "café two")
        XCTAssertFalse(status.isDirty(documentID: id, currentText: bridged("café two")))
    }

    @MainActor
    func testUnsavedStateSurvivesThePruneOfItsSavedText() {
        let status = DocumentSaveStatus.testInstance()
        let first = UUID()
        status.markSaved(documentID: first, at: Date(timeIntervalSince1970: 1), text: "first text")
        // Nine more saves push the first document's text past the cap of eight.
        for index in 0..<9 {
            status.markSaved(documentID: UUID(), at: Date(timeIntervalSince1970: Double(10 + index)), text: "other \(index)")
        }
        XCTAssertNil(status.savedText(for: first), "the fixture no longer prunes the first text")
        XCTAssertFalse(status.isDirty(documentID: first, currentText: "first text"))
        XCTAssertTrue(status.isDirty(documentID: first, currentText: "first tent"))
        XCTAssertTrue(status.isDirty(documentID: first, currentText: "first text!"))
    }

    func testAPlainSaveNeverListsTheFolder() {
        var planner = AutosavePlanner(existingFileName: "Notes.md", isNamedFromFirstLine: false)
        var listed = 0
        let action = planner.textChanged("Something else\nbody", existingNames: { listed += 1; return [] })
        XCTAssertEqual(action, .write)
        XCTAssertEqual(listed, 0)

        // A name has to be chosen: the folder is listed, and a taken name is avoided.
        var fresh = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
        let created = fresh.textChanged("Hello\n", existingNames: { listed += 1; return ["Hello.md"] })
        XCTAssertEqual(listed, 1)
        XCTAssertEqual(created, .create(fileName: "Hello 2.md"))
    }
}
