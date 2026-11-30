import XCTest
import AppKit
@testable import Lineform
@testable import LineformCore

/// The Mac change marks where they could land on the wrong text: edits shifting them (typing, a
/// whole-text command, a write through the binding), a reload's diff arriving late, a tab closing.
/// No window (default test plan).
@MainActor
final class ChangeMarksTests: XCTestCase {
    private func textView(_ text: String, marks: DocumentChangeMarks) -> LineformTextView {
        let view = LineformTextView()
        view.frame = NSRect(x: 0, y: 0, width: 640, height: 420)
        view.applyTypography(.original)
        view.string = text
        view.attachChangeMarks(marks)
        return view
    }

    private func marked(_ text: String, orange: [String], ai: [String] = []) -> DocumentChangeMarks {
        let ns = text as NSString
        let marks = DocumentChangeMarks()
        let generation = marks.beginReload(textLength: ns.length)
        marks.set(changed: TextMarks(orange.map { ns.range(of: $0) }),
                  ai: TextMarks(ai.map { ns.range(of: $0) }),
                  textLength: ns.length, generation: generation)
        return marks
    }

    private func substrings(_ marks: TextMarks, in text: String) -> [String] {
        marks.ranges.map { (text as NSString).substring(with: $0) }
    }

    func testTypingBeforeAndInsideARunShiftsAndSplitsIt() {
        let text = "Intro line.\r\nThe agent wrote this.\r\nEnd."
        let marks = marked(text, orange: ["agent wrote"])
        let view = textView(text, marks: marks)
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.insertText("😀 ", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(substrings(marks.changed, in: view.string), ["agent wrote"])
        // Typing inside the run: the typed text is never orange, the rest stays.
        let inside = (view.string as NSString).range(of: "agent").location + 5
        view.setSelectedRange(NSRange(location: inside, length: 0))
        view.insertText("ic", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(substrings(marks.changed, in: view.string), ["agent", " wrote"])
    }

    /// Find & Replace and the formatting commands arrive as ONE document-spanning edit. Trimmed,
    /// the marks outside the change stay on their text.
    func testWholeTextReplacementKeepsMarksOutsideTheChange() {
        let text = "café one\nThe agent wrote this.\ncafé two"
        let marks = marked(text, orange: ["agent wrote"])
        let view = textView(text, marks: marks)
        let replaced = text.replacingOccurrences(of: "café one", with: "Café 1, first")
        view.applyExternalReplacement(MarkdownEdit(text: replaced, selectedRange: NSRange(location: 0, length: 0)))
        XCTAssertEqual(view.string, replaced)
        XCTAssertEqual(substrings(marks.changed, in: view.string), ["agent wrote"])
    }

    func testMinimalEditNeverSplitsASurrogatePair() {
        let old = "a😀b" as NSString
        // 😀 → 😃: the high surrogates match, the low ones differ.
        let edit = DocumentChangeMarks.minimalEdit(in: NSRange(location: 0, length: old.length), replacement: "a😃b", of: old)
        XCTAssertEqual(edit.range, NSRange(location: 1, length: 2))
        XCTAssertEqual(edit.replacementLength, 2)
    }

    /// A Read checkbox or Reconnect writes through the binding; the marks follow it like an edit.
    func testABindingWriteShiftsMarksLikeAnEdit() {
        let text = "- [ ] task\nThe agent wrote this."
        let marks = marked(text, orange: ["agent wrote"])
        let new = text.replacingOccurrences(of: "[ ]", with: "[x]")
        let edit = DocumentChangeMarks.minimalEdit(in: NSRange(location: 0, length: (text as NSString).length),
                                                   replacement: new, of: text as NSString)
        marks.applyEdit(in: edit.range, replacementLength: edit.replacementLength, newText: new as NSString)
        XCTAssertEqual(substrings(marks.changed, in: new), ["agent wrote"])
    }

    /// A change of length no edit explained (a direct storage write) drops the marks rather than
    /// draw them on the wrong text.
    func testAnUnexplainedLengthChangeClearsTheMarks() {
        let text = "The agent wrote this."
        let marks = marked(text, orange: ["agent"])
        let view = textView(text, marks: marks)
        view.textStorage?.replaceCharacters(in: NSRange(location: 0, length: 3), with: "A")
        view.didChangeText()
        XCTAssertTrue(marks.changed.isEmpty)
        XCTAssertEqual(marks.textLength, (view.string as NSString).length)
    }

    /// A reload's diff that arrives after a newer reload started is dropped.
    func testAStaleReloadDiffIsDropped() {
        let marks = DocumentChangeMarks()
        let first = marks.beginReload(textLength: 10)
        let second = marks.beginReload(textLength: 12)
        marks.set(changed: TextMarks([NSRange(location: 0, length: 4)]), ai: TextMarks(), textLength: 10, generation: first)
        XCTAssertTrue(marks.isEmpty)
        XCTAssertEqual(marks.textLength, 12)
        marks.set(changed: TextMarks([NSRange(location: 2, length: 4)]), ai: TextMarks(), textLength: 12, generation: second)
        XCTAssertEqual(marks.changed.ranges, [NSRange(location: 2, length: 4)])
        // Marks for another text length are never drawn.
        XCTAssertTrue(marks.marks(forTextLength: 11).changed.isEmpty)
    }

    func testAnEditInsideAnAIWordDropsOnlyThatWord() {
        let text = "The colour of the sea."
        let marks = marked(text, orange: [], ai: ["colour of the sea"])
        let view = textView(text, marks: marks)
        let caret = (text as NSString).range(of: "colour").location + 3
        view.setSelectedRange(NSRange(location: caret, length: 0))
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(substrings(marks.ai.marks, in: view.string), [" of the sea"])
    }

    /// Per tab: a switch keeps each document's marks, a close drops only the closed one's.
    func testMarksBelongToTheirDocumentAndGoWithItsTab() {
        let store = ChangeMarksStore()
        let a = UUID(), b = UUID()
        let marksA = store.marks(for: a)
        _ = marksA.beginReload(textLength: 5)
        XCTAssertTrue(store.marks(for: a) === marksA)
        XCTAssertFalse(store.marks(for: b) === marksA)
        store.retain([b])
        XCTAssertFalse(store.marks(for: a) === marksA, "the closed document's marks are gone")
    }

    /// The orange never enters the text storage: copy, undo and the file never see it.
    func testOrangeNeverTouchesTheTextStorage() throws {
        let text = "The agent wrote this."
        let marks = marked(text, orange: ["agent"])
        let view = textView(text, marks: marks)
        let storage = try XCTUnwrap(view.textStorage)
        let before = NSAttributedString(attributedString: storage)
        view.display()
        XCTAssertEqual(NSAttributedString(attributedString: storage), before)
        XCTAssertEqual(view.string, text)
    }
}
