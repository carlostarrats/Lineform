import XCTest
import AppKit
@testable import Lineform
@testable import LineformCore

/// Styled Write on the Mac (2026-12-26 spec): heading lines at their Read size the instant they
/// are typed, half-height empty lines at layout time, and the tighter page. The per-edit check is
/// `MarkdownWriteLineTracker`, shared with the iPhone (its iPhone twin: `ReadingLayoutTests`).
/// No window (default test plan).
@MainActor
final class StyledWriteLayoutTests: XCTestCase {
    private func makeTextView(_ text: String) -> LineformTextView {
        let textView = LineformTextView()
        textView.frame = NSRect(x: 0, y: 0, width: 600, height: 800)
        textView.applyTypography(.original)
        load(text, into: textView)
        return textView
    }

    /// As the editor loads a note: the text, then a full highlight.
    private func load(_ text: String, into textView: LineformTextView) {
        textView.string = text
        textView.refreshMarkdownHighlighting()
    }

    /// One keystroke as AppKit types it: `shouldChangeText`, the edit, `didChangeText`.
    private func type(_ string: String, at location: Int, in textView: LineformTextView) {
        textView.insertText(string, replacementRange: NSRange(location: location, length: 0))
    }

    private func level(at location: Int, in textView: LineformTextView) -> Int? {
        textView.textStorage?.attribute(.writeLine, at: location, effectiveRange: nil) as? Int
    }

    private func fontSize(at location: Int, in textView: LineformTextView) -> CGFloat {
        (textView.textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize ?? 0
    }

    func testAHeadingTakesItsSizeAsTheSpaceIsTyped() {
        let textView = makeTextView("Body\n")
        let body = fontSize(at: 0, in: textView)
        var at = (textView.string as NSString).length
        for character in "## Title" {
            type(String(character), at: at, in: textView)
            at += 1
        }
        let start = (textView.string as NSString).range(of: "## Title").location
        XCTAssertEqual(level(at: start, in: textView), 2, "a heading at once, not at the typing pause")
        XCTAssertGreaterThan(fontSize(at: start + 5, in: textView), body)
        // Return, then text: the new line is body text, and so is what is typed on it.
        type("\n", at: at, in: textView)
        type("x", at: at + 1, in: textView)
        XCTAssertNil(level(at: at + 1, in: textView))
        XCTAssertEqual(fontSize(at: at + 1, in: textView), body)
        // Undo the hashes' space: the line is body text again.
        let space = (textView.string as NSString).range(of: "## ").location + 2
        textView.insertText("", replacementRange: NSRange(location: space, length: 1))
        XCTAssertNil(level(at: start, in: textView))
        XCTAssertEqual(fontSize(at: start, in: textView), body)
    }

    func testEveryKeystrokeMatchesAFullCheck() {
        let filler = String(repeating: "Prose line.\n", count: 300)
        let long = String(repeating: "word ", count: 1_000) // a 5,000-character paragraph
        let textView = makeTextView("")
        var ns: NSString { textView.string as NSString }
        func assertMatches(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
            let protected = MarkdownWriteLayout.protectedRanges(in: ns)
            for (range, heading) in MarkdownWriteLayout.headingShapedLines(in: ns, scope: NSRange(location: 0, length: ns.length)) {
                let wanted = MarkdownWriteLayout.isProtected(range.location, in: protected) ? nil : heading.rawValue
                XCTAssertEqual(level(at: range.location, in: textView), wanted,
                               "\(step): \(ns.substring(with: range).debugDescription)", file: file, line: line)
            }
        }
        func typeKeys(_ string: String, at location: Int? = nil, _ step: String) {
            var at = location ?? ns.length
            for character in string {
                let piece = String(character)
                type(piece, at: at, in: textView)
                at += (piece as NSString).length
                assertMatches("\(step) after \(piece.debugDescription)")
            }
        }
        func delete(_ range: NSRange, _ step: String) {
            textView.insertText("", replacementRange: range)
            assertMatches(step)
        }

        // 1. A code block at the end, never closed yet: its comment stays body text.
        load("# Top\n" + filler, into: textView)
        typeKeys("```\n# x\n", "unclosed fence at the end")

        // 2. One backtick of a fence deleted, a character typed before a fence, a fence joined
        //    onto the line above.
        load("# Top\n```\n# a\n```\n\n# Title\n" + filler + "## Far\n", into: textView)
        typeKeys("x", at: ns.length, "fill the cache")
        delete(NSRange(location: ns.range(of: "```").location, length: 1), "one backtick deleted")
        typeKeys("`", at: ns.range(of: "``\n").location, "backtick restored")
        typeKeys("x", at: ns.range(of: "```").location, "typed before the fence")
        delete(NSRange(location: ns.range(of: "x```").location, length: 1), "removed again")
        delete(NSRange(location: ns.range(of: "\n```").location, length: 1), "fence joined onto the line above")

        // 3. The first edit after opening completes a fence.
        load("``\n# a\n" + filler + "## Far\n", into: textView)
        typeKeys("`", at: 0, "third backtick as the first edit")

        // 4. A paste holding a paragraph longer than the per-line limit.
        load("# Top\n" + filler, into: textView)
        textView.insertText("# One\n\(long)\n# Two\n## Three\n", replacementRange: NSRange(location: ns.length, length: 0))
        assertMatches("paste with a long paragraph")

        // 5. Undo and redo bring fences back and take them away.
        load("# Top\n" + filler + "# Far\n", into: textView)
        let manager = UndoManager()
        manager.groupsByEvent = false
        let vendor = UndoVendor(manager)
        textView.delegate = vendor
        manager.beginUndoGrouping()
        textView.insertText("```\n", replacementRange: NSRange(location: 0, length: 0))
        manager.endUndoGrouping()
        assertMatches("fence opened at the top")
        manager.undo()
        assertMatches("undo")
        manager.redo()
        assertMatches("redo")
        textView.delegate = nil
    }

    func testEmptyLinesAreHalfHeight() throws {
        let textView = makeTextView("First\n\nSecond\n")
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: container)
        func height(of character: Int) -> CGFloat {
            let glyph = layoutManager.glyphIndexForCharacter(at: character)
            return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).height
        }
        let half = MarkdownWriteLayout.emptyLineHeight(profile: .original)
        XCTAssertEqual(height(of: 6), half, accuracy: 0.5, "the empty line")
        XCTAssertEqual(height(of: 0), half * 2, accuracy: 1.5, "a text line is a whole line")
    }

    func testUneditedSavedPageMovesToTheTighterPage() throws {
        let suite = "StyledWriteLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func oldPage(_ preset: ReadingPreset) -> ReadingProfile {
            var page = preset.profile
            page.lineHeightMultiple = 1.5
            page.paragraphSpacing = 12
            page.letterSpacing = preset.id == ReadingPreset.code.id ? 0 : 0.5
            page.columnWidth = 820
            return page
        }
        let themes = ReadingPreset.themes
        let first = try XCTUnwrap(themes.first { $0.profile.id == ReadingProfile.original.id })
        let second = try XCTUnwrap(themes.first { $0.id != first.id })
        var edited = oldPage(second)
        edited.fontSize = 21
        let overrides = [first.id.uuidString: oldPage(first), second.id.uuidString: edited]
        defaults.set(try JSONEncoder().encode(overrides), forKey: "Lineform.readingPresetOverrides")
        defaults.set(try JSONEncoder().encode(oldPage(first)), forKey: "test.active")
        defaults.set(first.id.uuidString, forKey: "Lineform.activeReadingPresetID")

        let store = ReadingProfileStore(defaults: defaults, storageKey: "test.active")
        XCTAssertEqual(store.activeProfile, first.profile)
        XCTAssertFalse(store.isEdited(first.id))
        store.applyPreset(second)
        XCTAssertEqual(store.activeProfile.fontSize, 21, "a real edit is kept")
    }
}

private final class UndoVendor: NSObject, NSTextViewDelegate {
    let manager: UndoManager
    init(_ manager: UndoManager) { self.manager = manager }
    func undoManager(for view: NSTextView) -> UndoManager? { manager }
}
