import LineformCore
import SwiftUI
import UIKit
import XCTest
@testable import LineformiOS

/// The reading profile in the iPhone editor: TextKit 1, the theme's page and caret, the base
/// Markdown style, and the reading column from `EditorReadingLayout`. (The first four cases moved
/// here from `PlainTextEditorTests` when `LineformTextView` replaced `PlainTextEditor`.)
@MainActor
final class ReadingLayoutTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    func testEditorIsTextKit1() {
        let textView = LineformTextView.make(profile: .original)
        XCTAssertNil(textView.textLayoutManager, "the editor must stay on TextKit 1")
        XCTAssertNotNil(textView.layoutManager)
    }

    func testEditorUsesThemePageColour() {
        let textView = LineformTextView.make(profile: .original)
        let theme = Theme.theme(for: ReadingProfile.original)
        XCTAssertEqual(textView.backgroundColor, theme.backgroundColor)
        XCTAssertEqual(textView.tintColor, HighlighterSelection.caretColor(for: theme), "the caret and handles are the highlighter's blue for the theme")
    }

    func testTypingUsesTheBaseMarkdownStyle() throws {
        let textView = LineformTextView.make(profile: .original)
        let expected = MarkdownTextStyle.baseAttributes(for: .original)
        let font = try XCTUnwrap(textView.typingAttributes[.font] as? UIFont)
        XCTAssertEqual(font, expected[.font] as? UIFont)
        XCTAssertEqual(textView.typingAttributes[.foregroundColor] as? UIColor, expected[.foregroundColor] as? UIColor)
        XCTAssertEqual(textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle, expected[.paragraphStyle] as? NSParagraphStyle)
    }

    func testColumnInsetsComeFromEditorReadingLayout() {
        let profile = ReadingProfile.original
        let textView = LineformTextView.make(profile: profile)
        textView.frame = CGRect(x: 0, y: 0, width: 402, height: 800)
        textView.layoutIfNeeded()
        // iPhone Read and Write use half the theme's margin (owner review B, 2026-11-27).
        let side = EditorReadingLayout.horizontalInset(forContainerWidth: 402, profile: profile.onPhone)
        XCTAssertEqual(side, CGFloat(profile.marginWidth) / 2, "on an iPhone the (halved) margin is what limits the column")
        XCTAssertEqual(textView.textContainerInset.left, side)
        XCTAssertEqual(textView.textContainerInset.right, side)
        XCTAssertEqual(textView.textContainer.lineFragmentPadding, 0)

        textView.frame = CGRect(x: 0, y: 0, width: CGFloat(profile.columnWidth) + 400, height: 800)
        textView.layoutIfNeeded()
        XCTAssertEqual(textView.textContainerInset.left, 200, "wider than the column: the column is centred")
    }

    func testProfileChangeReappliesFontAndInsets() throws {
        let textView = LineformTextView.make(profile: .original)
        textView.frame = CGRect(x: 0, y: 0, width: 1_000, height: 800)
        textView.setDocumentText("# Title\n\nBody text.\n")
        textView.layoutIfNeeded()

        var profile = ReadingProfile.original
        profile.fontID = .openDyslexic
        profile.fontSize = 20
        profile.lineHeightMultiple = 1.6
        profile.columnWidth = 600
        textView.profile = profile
        textView.layoutIfNeeded()

        let expected = MarkdownTextStyle.baseAttributes(for: profile)
        let expectedFont = try XCTUnwrap(expected[.font] as? UIFont)
        XCTAssertEqual(expectedFont.familyName, "OpenDyslexic", "the bundled font is registered at launch")
        XCTAssertEqual(expectedFont.pointSize, 20 * FontOption.drawnSizeScale(for: .openDyslexic), accuracy: 0.01,
                       "OpenDyslexic draws at its optical share of the nominal size")
        let body = 10
        XCTAssertEqual(textView.textStorage.attribute(.font, at: body, effectiveRange: nil) as? UIFont, expectedFont)
        XCTAssertEqual(textView.textStorage.attribute(.paragraphStyle, at: body, effectiveRange: nil) as? NSParagraphStyle,
                       expected[.paragraphStyle] as? NSParagraphStyle)
        XCTAssertEqual(textView.typingAttributes[.font] as? UIFont, expectedFont)
        let side = EditorReadingLayout.horizontalInset(forContainerWidth: 1_000, profile: profile)
        XCTAssertEqual(side, 200)
        XCTAssertEqual(textView.textContainerInset.left, side)
        XCTAssertEqual(textView.textContainerInset.right, side)
    }

    func testDarkThemeRepaintsPageAndCaret() {
        let textView = LineformTextView.make(profile: .original)
        var profile = ReadingProfile.original
        let dark = ThemeID.allCases.first { Theme.theme(for: $0).usesDarkChrome } ?? profile.themeID
        profile.themeID = dark
        textView.profile = profile
        let theme = Theme.theme(for: profile)
        XCTAssertEqual(textView.backgroundColor, theme.backgroundColor)
        XCTAssertEqual(textView.tintColor, HighlighterSelection.caretColor(for: theme))
        XCTAssertEqual(textView.typingAttributes[.foregroundColor] as? UIColor, theme.textColor)
    }

    /// The editor observes the per-device `ReadingProfileStore`: a change reaches the editor at
    /// once, with no relaunch.
    func testStoreChangeReachesTheEditorWithoutRelaunch() async throws {
        let suite = "ReadingLayoutTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingProfileStore(defaults: defaults)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = OpenDocument(folderProvider: { folder })
        let textView = try host(DocumentScreen(document: document, profileStore: store))
        XCTAssertEqual(textView.profile, store.activeProfile)

        store.update { $0.fontSize = 26 }
        let deadline = Date().addingTimeInterval(3)
        while textView.profile.fontSize != 26, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(textView.profile.fontSize, 26)
        XCTAssertEqual((textView.typingAttributes[.font] as? UIFont)?.pointSize, 26)
    }

    private func host(_ view: some View) throws -> LineformTextView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        self.window = window
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            window.layoutIfNeeded()
            if let editor = Self.editor(in: window) { return editor }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        throw NoEditor()
    }

    private static func editor(in view: UIView) -> LineformTextView? {
        if let editor = view as? LineformTextView { return editor }
        for subview in view.subviews {
            if let editor = editor(in: subview) { return editor }
        }
        return nil
    }

    /// The tighter iPhone page (2026-12-26): a saved theme equal to the page before it was never
    /// really edited, so the writer gets the new page; a real edit is kept. In the app's tests
    /// because the package's tests run only on the Mac in the everyday plans.
    func testUneditedSavedPageMovesToTheTighterPage() throws {
        let suite = "ReadingLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func oldPage(_ preset: ReadingPreset) -> ReadingProfile {
            var page = preset.profile
            page.lineHeightMultiple = 1.5
            page.paragraphSpacing = 12
            page.letterSpacing = 0.5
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

    /// Styled Write's instant line check after each edit: a split, a join, typing at a heading's
    /// start, a code-block comment, and a fence opened far above all show the right size at once,
    /// before the typing pause.
    func testLineSizesFollowEachEditAtOnce() {
        let filler = String(repeating: "Body line of plain prose here.\n", count: 400)
        let textView = LineformTextView.make(profile: .original)
        textView.frame = CGRect(x: 0, y: 0, width: 393, height: 700)
        textView.setDocumentText("# Title\nbody\n" + filler + "## Far\n")
        func level(at location: Int) -> Int? { textView.textStorage.attribute(.writeLine, at: location, effectiveRange: nil) as? Int }
        func edit(_ range: NSRange, _ replacement: String) {
            XCTAssertTrue(textView.applyRuleEdit(replacing: range, with: replacement))
            textView.textDidChangeForHighlighting()
        }
        var ns: NSString { textView.textStorage.string as NSString }

        // Join: Delete at the start of "body" makes "# Titlebody", one heading line.
        edit(NSRange(location: 7, length: 1), "")
        XCTAssertEqual(level(at: 8), 1, "the joined end is heading-sized at once")
        // Split it again: "body" is body text at once.
        edit(NSRange(location: 7, length: 0), "\n")
        XCTAssertNil(level(at: 9))
        XCTAssertEqual(level(at: 2), 1)
        // A character before the "#" ends the heading for the whole line.
        edit(NSRange(location: 0, length: 0), "x")
        XCTAssertNil(level(at: 0))
        XCTAssertNil(level(at: 5))
        edit(NSRange(location: 0, length: 1), "")
        XCTAssertEqual(level(at: 5), 1)

        // A fence opened at the top makes the far heading code at once; closing it brings it back.
        let far = ns.range(of: "## Far").location
        XCTAssertEqual(level(at: far), 2)
        edit(NSRange(location: 0, length: 0), "```\n")
        XCTAssertNil(level(at: ns.range(of: "## Far").location), "inside an unclosed fence")
        edit(NSRange(location: 0, length: 4), "")
        XCTAssertEqual(level(at: ns.range(of: "## Far").location), 2)

        // A comment typed inside a code block stays body text.
        let end = ns.length
        edit(NSRange(location: end, length: 0), "```\n# comment\n```\n")
        XCTAssertNil(level(at: ns.range(of: "# comment").location))
    }

    /// Fable's round-2 cases, typed one key at a time: after every keystroke, before any pause,
    /// each line's size must match a full check of the note.
    func testEveryKeystrokeMatchesAFullCheck() {
        let filler = String(repeating: "Prose line.\n", count: 300)
        let long = String(repeating: "word ", count: 1_000) // a 5,000-character paragraph
        let textView = LineformTextView.make(profile: .original)
        textView.frame = CGRect(x: 0, y: 0, width: 393, height: 700)
        var ns: NSString { textView.textStorage.string as NSString }
        func assertMatches(_ step: String, file: StaticString = #filePath, line: UInt = #line) {
            let protected = MarkdownWriteLayout.protectedRanges(in: ns)
            for (range, heading) in MarkdownWriteLayout.headingShapedLines(in: ns, scope: NSRange(location: 0, length: ns.length)) {
                let wanted = MarkdownWriteLayout.isProtected(range.location, in: protected) ? nil : heading.rawValue
                let shown = textView.textStorage.attribute(.writeLine, at: range.location, effectiveRange: nil) as? Int
                XCTAssertEqual(shown, wanted, "\(step): \(ns.substring(with: range).debugDescription)", file: file, line: line)
            }
        }
        func type(_ string: String, at location: Int? = nil, _ step: String) {
            var at = location ?? ns.length
            for character in string {
                let piece = String(character)
                XCTAssertTrue(textView.applyRuleEdit(replacing: NSRange(location: at, length: 0), with: piece))
                textView.textDidChangeForHighlighting()
                at += (piece as NSString).length
                assertMatches("\(step) after \(piece.debugDescription)")
            }
        }
        func delete(_ range: NSRange, _ step: String) {
            XCTAssertTrue(textView.applyRuleEdit(replacing: range, with: ""))
            textView.textDidChangeForHighlighting()
            assertMatches(step)
        }

        // 1. A code block at the end, never closed yet: its comment stays body text.
        textView.setDocumentText("# Top\n" + filler)
        type("```\n# x\n", "unclosed fence at the end")

        // 2. One backtick of a fence deleted, a character typed before a fence, a fence joined
        //    onto the line above.
        textView.setDocumentText("# Top\n```\n# a\n```\n\n# Title\n" + filler + "## Far\n")
        type("", "warm the cache")
        type("x", at: ns.length, "fill the cache")
        delete(NSRange(location: ns.range(of: "```").location, length: 1), "one backtick deleted")
        type("`", at: ns.range(of: "``\n").location, "backtick restored")
        type("x", at: ns.range(of: "```").location, "typed before the fence")
        delete(NSRange(location: ns.range(of: "x```").location, length: 1), "removed again")
        delete(NSRange(location: ns.range(of: "\n```").location, length: 1), "fence joined onto the line above")

        // 3. The first edit after opening completes a fence.
        textView.setDocumentText("``\n# a\n" + filler + "## Far\n")
        type("`", at: 0, "third backtick as the first edit")

        // 4. A paste holding a paragraph longer than the per-line limit.
        textView.setDocumentText("# Top\n" + filler)
        XCTAssertTrue(textView.applyRuleEdit(replacing: NSRange(location: ns.length, length: 0),
                                             with: "# One\n\(long)\n# Two\n## Three\n"))
        textView.textDidChangeForHighlighting()
        assertMatches("paste with a long paragraph")
    }
}

private struct NoEditor: Error {}
