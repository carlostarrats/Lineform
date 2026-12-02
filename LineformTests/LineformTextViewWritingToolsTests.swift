import AppKit
import XCTest
@testable import Lineform
@testable import LineformCore

@MainActor
final class LineformTextViewWritingToolsTests: XCTestCase {
    func testTextViewRemainsNativeNSTextViewWithTextKit2APISurface() {
        let textView = LineformTextView()

        XCTAssertTrue(textView is NSTextView)
        if #available(macOS 12.0, *) {
            _ = textView.textLayoutManager
        }
    }

    func testWritingToolsAreDisabledToAvoidAppleIntelligenceUI() {
        let textView = LineformTextView()

        if #available(macOS 15.0, *) {
            XCTAssertEqual(textView.writingToolsBehavior, .none)
            XCTAssertTrue(textView.allowedWritingToolsResultOptions.contains(.plainText))
            XCTAssertFalse(textView.allowedWritingToolsResultOptions.contains(.table))
        }
    }

    func testContextMenuKeepsOnlyFastMarkdownEditingActions() throws {
        LineformTextFormatMenuState.shared.setTextFormat(.markdown)
        let textView = LineformTextView()
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let menu = try XCTUnwrap(textView.menu(for: event))
        let titles = menu.items.map(\.title)

        XCTAssertEqual(menu.allowsContextMenuPlugIns, LineformTextContextMenuPresentation.allowsContextMenuPlugIns)
        XCTAssertEqual(titles, [
            "Cut",
            "Copy",
            "Paste",
            "",
            "Heading 1",
            "Heading 2",
            "Bold",
            "Italic",
            "Code",
            "Bulleted List",
            "Link"
        ])
        XCTAssertFalse(titles.contains("Convert to Plain Text"))
        XCTAssertFalse(titles.contains("Convert to Markdown"))

        XCTAssertFalse(titles.contains("Look Up"))
        XCTAssertFalse(titles.contains("Translate"))
        XCTAssertFalse(titles.contains("Search With Google"))
        XCTAssertFalse(titles.contains("Share..."))
        XCTAssertFalse(titles.contains("Font"))
        XCTAssertFalse(titles.contains("Show Writing Tools"))
        XCTAssertFalse(titles.contains("Writing Tools"))
        XCTAssertFalse(titles.contains("Autofill"))
        XCTAssertFalse(titles.contains("AutoFill"))
        XCTAssertFalse(titles.contains("Services"))
        XCTAssertFalse(titles.contains("Intelligence"))
    }

    func testContextMenuPresentationDisablesSystemPluginItems() {
        XCTAssertFalse(LineformTextContextMenuPresentation.allowsContextMenuPlugIns)
        XCTAssertFalse(LineformTextContextMenuPresentation.commandTitles.contains("Autofill"))
        XCTAssertFalse(LineformTextContextMenuPresentation.commandTitles.contains("AutoFill"))
        XCTAssertFalse(LineformTextContextMenuPresentation.commandTitles.contains("Services"))
        // There is deliberately no title-matching exclusion list to assert. `menu(for:)` never
        // calls `super`, builds a fresh NSMenu, and sets `allowsContextMenuPlugIns = false`, so
        // AutoFill / Writing Tools / Services rows are never INSERTED — nothing to filter, in
        // any language. A list keyed on English titles was dead code and would have read as a
        // localization bug; it is gone.
    }

    func testContextMenuKeepsOnlyRawTextEditingActionsWhenDocumentIsPlainText() throws {
        LineformTextFormatMenuState.shared.setTextFormat(.plainText)
        let textView = LineformTextView()
        textView.textFormat = .plainText
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let menu = try XCTUnwrap(textView.menu(for: event))
        let titles = menu.items.map(\.title)

        XCTAssertEqual(titles, [
            "Cut",
            "Copy",
            "Paste"
        ])
        XCTAssertFalse(titles.contains("Convert to Markdown"))
        XCTAssertFalse(titles.contains("Convert to Plain Text"))
        XCTAssertFalse(titles.contains("Heading 1"))
        XCTAssertFalse(titles.contains("Heading 2"))
        XCTAssertFalse(titles.contains("Bold"))
        XCTAssertFalse(titles.contains("Italic"))
        XCTAssertFalse(titles.contains("Code"))
        XCTAssertFalse(titles.contains("Bulleted List"))
        XCTAssertFalse(titles.contains("Link"))
    }

    func testContextMenuUsesDocumentFormatStateWhenTextViewFormatIsStaleAfterPlainTextConversion() throws {
        LineformTextFormatMenuState.shared.setTextFormat(.plainText)
        let textView = LineformTextView()
        textView.textFormat = .markdown
        let event = try XCTUnwrap(Self.contextMenuEvent())

        let titles = try XCTUnwrap(textView.menu(for: event)).items.map(\.title)

        XCTAssertEqual(titles, [
            "Cut",
            "Copy",
            "Paste"
        ])
        XCTAssertEqual(textView.textFormat, .plainText)
    }

    func testContextMenuUsesDocumentFormatStateWhenTextViewFormatIsStaleAfterMarkdownRestore() throws {
        LineformTextFormatMenuState.shared.setTextFormat(.markdown)
        let textView = LineformTextView()
        textView.textFormat = .plainText
        let event = try XCTUnwrap(Self.contextMenuEvent())

        let titles = try XCTUnwrap(textView.menu(for: event)).items.map(\.title)

        XCTAssertTrue(titles.contains("Heading 1"))
        XCTAssertTrue(titles.contains("Heading 2"))
        XCTAssertTrue(titles.contains("Bold"))
        XCTAssertTrue(titles.contains("Link"))
        XCTAssertEqual(textView.textFormat, .markdown)
    }

    func testPlainTextConversionRoundTripReturnsTextViewToMarkdownState() throws {
        let textView = LineformTextView()
        textView.string = "# Title\n\nPortable **Markdown**.\n"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        textView.convertMarkdownToPlainText(nil)
        XCTAssertEqual(textView.string, "Title\n\nPortable Markdown.\n")
        XCTAssertEqual(textView.textFormat, .plainText)

        textView.restoreConvertedMarkdown(nil)

        XCTAssertEqual(textView.string, "# Title\n\nPortable **Markdown**.\n")
        XCTAssertEqual(textView.textFormat, .markdown)
        let titles = textView.menu(for: event)?.items.map(\.title) ?? []
        XCTAssertFalse(titles.contains("Convert to Plain Text"))
        XCTAssertFalse(titles.contains("Convert to Markdown"))
    }

    func testRepeatedPlainTextConversionDoesNotOverwriteStoredMarkdownRestore() {
        LineformTextFormatMenuState.shared.setTextFormat(.markdown)
        let textView = LineformTextView()
        textView.string = "# Title\n\nPortable **Markdown**.\n"
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))

        textView.convertMarkdownToPlainText(nil)
        let firstConversion = textView.lastPlainTextConversion
        XCTAssertEqual(LineformTextFormatMenuState.shared.textFormat, .plainText)

        textView.convertMarkdownToPlainText(nil)
        textView.restoreConvertedMarkdown(nil)

        XCTAssertEqual(firstConversion?.originalMarkdown, "# Title\n\nPortable **Markdown**.\n")
        XCTAssertEqual(textView.string, "# Title\n\nPortable **Markdown**.\n")
        XCTAssertEqual(textView.textFormat, .markdown)
        XCTAssertEqual(LineformTextFormatMenuState.shared.textFormat, .markdown)
    }

    func testMarkdownRestoreUsesStoredConversionEvenWhenLocalFormatStateIsStale() {
        let textView = LineformTextView()
        textView.string = "Title\n\nPortable Markdown.\n"
        textView.textFormat = .markdown
        textView.lastPlainTextConversion = MarkdownPlainTextConversion(
            originalMarkdown: "# Title\n\nPortable **Markdown**.\n",
            plainText: "Title\n\nPortable Markdown.\n",
            range: NSRange(location: 0, length: (textView.string as NSString).length)
        )

        textView.restoreConvertedMarkdown(nil)

        XCTAssertEqual(textView.string, "# Title\n\nPortable **Markdown**.\n")
        XCTAssertEqual(textView.textFormat, .markdown)
    }

    func testContextMenuDoesNotExposeIntelligenceSubmenu() throws {
        LineformTextFormatMenuState.shared.setTextFormat(.markdown)
        let textView = LineformTextView()
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        ))

        let menu = try XCTUnwrap(textView.menu(for: event))

        XCTAssertNil(menu.items.first { $0.title == "Intelligence" })
    }

    private static func contextMenuEvent() -> NSEvent? {
        NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )
    }

    func testColumnWidthCentersTextContainerInWideEditor() {
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 1_000, height: 500))
        var profile = ReadingProfile.original
        profile.columnWidth = 500
        profile.marginWidth = 40

        textView.applyTypography(profile)

        XCTAssertEqual(textView.textContainerInset.width, 250)
    }

    func testColumnWidthCapsLineWrappingInWideEditor() {
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 1_000, height: 500))
        var profile = ReadingProfile.original
        profile.columnWidth = 500
        profile.marginWidth = 40

        textView.applyTypography(profile)

        XCTAssertFalse(textView.textContainer?.widthTracksTextView ?? true)
        XCTAssertEqual(textView.textContainer?.containerSize.width, 500)
    }

    func testColumnWidthUsesAvailableWidthInNarrowEditor() {
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 560, height: 500))
        var profile = ReadingProfile.original
        profile.columnWidth = 500
        profile.marginWidth = 40

        textView.applyTypography(profile)

        XCTAssertEqual(textView.textContainerInset.width, 40)
        XCTAssertEqual(textView.textContainer?.containerSize.width, 480)
    }

    func testColdOpenEmptyEditorUsesFinalCenteredColumnBeforeTyping() {
        let scrollView = LineformEditorScrollView(frame: NSRect(x: 0, y: 0, width: 1_400, height: 720))
        let textView = LineformTextView()
        var profile = ReadingProfile.original
        profile.columnWidth = 820
        profile.marginWidth = 40

        textView.string = ""
        textView.correctsEmptyInsertionPointToFinalColumn = true
        textView.applyTypography(profile)
        scrollView.documentView = textView
        scrollView.layoutSubtreeIfNeeded()
        textView.textContainerInset = NSSize(width: CGFloat(profile.marginWidth), height: textView.textContainerInset.height)
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentView.bounds.width - (CGFloat(profile.marginWidth) * 2),
            height: CGFloat.greatestFiniteMagnitude
        )
        let staleCaretRect = NSRect(x: CGFloat(profile.marginWidth), y: 32, width: 2, height: 20)
        let correctedCaretRect = textView.insertionPointRectForDrawing(staleCaretRect)

        let expectedInset = EditorReadingLayout.horizontalInset(
            forContainerWidth: scrollView.contentView.bounds.width,
            profile: profile
        )
        XCTAssertEqual(textView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5)
        XCTAssertEqual(correctedCaretRect.origin.x, expectedInset, accuracy: 0.5)

        textView.string = "s"
        scrollView.layoutSubtreeIfNeeded()
        let typedCaretRect = textView.insertionPointRectForDrawing(staleCaretRect)

        XCTAssertEqual(textView.frame.width, scrollView.contentView.bounds.width, accuracy: 0.5)
        XCTAssertEqual(textView.textContainerInset.width, expectedInset, accuracy: 0.5)
        XCTAssertEqual(typedCaretRect.origin.x, staleCaretRect.origin.x, accuracy: 0.5)
    }

    /// Manual-window-resize regression (2026-07-17): narrowing the WRITE-mode editor through the
    /// scroll view (the window-resize path, using the production scroll/clip stack) must keep the
    /// top visible character at its viewport offset while the column rewraps — the same invariant
    /// the drawer transition already holds.
    func testNarrowingEditorScrollViewKeepsTopVisibleTextAnchoredWhileRewrapping() throws {
        let scrollView = LineformEditorScrollView(frame: NSRect(x: 0, y: 0, width: 1_000, height: 600))
        scrollView.contentView = LineformEditorClipView()
        scrollView.hasVerticalScroller = true
        // Pin overlay scrollers: legacy scrollers (the default on headless CI runners) inset the
        // document view by the scroller width (~17pt), so the clip/text view resizes to 623 instead
        // of 640 and the width assertions below fail on CI while passing locally (overlay = no inset).
        scrollView.scrollerStyle = .overlay
        let textView = LineformTextView()
        scrollView.documentView = textView
        textView.string = (0..<40)
            .map { index in
                "Paragraph \(index): " + String(
                    repeating: "calm words that wrap at ordinary reading widths without effort ",
                    count: 4
                )
            }
            .joined(separator: "\n\n")
        var profile = ReadingProfile.original
        profile.columnWidth = 820
        profile.marginWidth = 40
        textView.applyTypography(profile)
        textView.setFrameSize(NSSize(width: 1_000, height: 100))

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: container)
        let laidOutHeight = layoutManager.usedRect(for: container).height + textView.textContainerInset.height * 2
        textView.setFrameSize(NSSize(width: 1_000, height: laidOutHeight * 2))

        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 800))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let anchorIndex = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation()).location
        XCTAssertGreaterThan(anchorIndex, 0, "The fixture must be scrolled into the document body.")
        let offsetBefore = try viewportOffset(ofCharacterAt: anchorIndex, in: textView)
        let containerYBefore = try containerY(ofCharacterAt: anchorIndex, in: textView)

        scrollView.setFrameSize(NSSize(width: 640, height: 600))
        scrollView.layoutSubtreeIfNeeded()
        layoutManager.ensureLayout(for: container)

        XCTAssertEqual(textView.frame.width, 640, accuracy: 0.5, "The clip resize must reach the document view.")
        let containerYAfter = try containerY(ofCharacterAt: anchorIndex, in: textView)
        XCTAssertGreaterThan(
            abs(containerYAfter - containerYBefore),
            10,
            "The fixture must actually rewrap: the anchor character should move within the document."
        )

        let offsetAfter = try viewportOffset(ofCharacterAt: anchorIndex, in: textView)
        XCTAssertEqual(
            offsetAfter,
            offsetBefore,
            accuracy: 1.0,
            "The top visible text must stay put in the viewport across a window-driven resize."
        )

        // Pump the run loop so any DEFERRED restores fire. A nested preservation used to schedule
        // a deferred restore of the pre-rewrap origin, which overwrote the anchor's correct
        // position a runloop later — the live-drag "text loses its place" bug (2026-07-17).
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let offsetSettled = try viewportOffset(ofCharacterAt: anchorIndex, in: textView)
        XCTAssertEqual(
            offsetSettled,
            offsetBefore,
            accuracy: 1.0,
            "Deferred restores must not undo the visual-anchor restore after the resize settles."
        )
    }

    /// Top-of-document pin (2026-07-17): a view at the very top must stay at exactly the top
    /// through a width change — character-anchoring wobbles by ±1 line per resize frame, which
    /// at the top read as the text bouncing during a window drag.
    func testNarrowingEditorScrollViewAtTopStaysPinnedToTop() throws {
        let scrollView = LineformEditorScrollView(frame: NSRect(x: 0, y: 0, width: 1_000, height: 600))
        scrollView.contentView = LineformEditorClipView()
        scrollView.hasVerticalScroller = true
        // Pin overlay scrollers: legacy scrollers (the default on headless CI runners) inset the
        // document view by the scroller width (~17pt), so the clip/text view resizes to 623 instead
        // of 640 and the width assertions below fail on CI while passing locally (overlay = no inset).
        scrollView.scrollerStyle = .overlay
        let textView = LineformTextView()
        scrollView.documentView = textView
        textView.string = (0..<40)
            .map { index in
                "Paragraph \(index): " + String(
                    repeating: "calm words that wrap at ordinary reading widths without effort ",
                    count: 4
                )
            }
            .joined(separator: "\n\n")
        var profile = ReadingProfile.original
        profile.columnWidth = 820
        profile.marginWidth = 40
        textView.applyTypography(profile)
        textView.setFrameSize(NSSize(width: 1_000, height: 100))
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: container)
        let laidOutHeight = layoutManager.usedRect(for: container).height + textView.textContainerInset.height * 2
        textView.setFrameSize(NSSize(width: 1_000, height: laidOutHeight * 2))

        scrollView.contentView.setBoundsOrigin(.zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        for width in [900, 780, 640, 780, 900, 1_000] as [CGFloat] {
            scrollView.setFrameSize(NSSize(width: width, height: 600))
            scrollView.layoutSubtreeIfNeeded()
            XCTAssertEqual(
                scrollView.contentView.bounds.origin.y,
                0,
                accuracy: 0.5,
                "A top-anchored view must stay at the top at width \(width)."
            )
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        XCTAssertEqual(scrollView.contentView.bounds.origin.y, 0, accuracy: 0.5)
    }

    private func containerY(ofCharacterAt characterIndex: Int, in textView: LineformTextView) throws -> CGFloat {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let container = try XCTUnwrap(textView.textContainer)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: characterIndex, length: 1),
            actualCharacterRange: nil
        )
        return layoutManager.boundingRect(forGlyphRange: glyphRange, in: container).minY
    }

    private func viewportOffset(ofCharacterAt characterIndex: Int, in textView: LineformTextView) throws -> CGFloat {
        let clipView = try XCTUnwrap(textView.enclosingScrollView?.contentView)
        let yInContainer = try containerY(ofCharacterAt: characterIndex, in: textView)
        return yInContainer + textView.textContainerOrigin.y - clipView.bounds.origin.y
    }

    func testTightLineHeightDoesNotClipFirstLineAboveTextContainer() throws {
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 600, height: 500))
        textView.string = "jckjxkv;jx vx\nvxvjvjxclvj xzjv;xjv\nvjcjvkxjv xlv;j;xv jxckljvj"
        var profile = ReadingProfile.original
        profile.fontSize = 48
        profile.lineHeightMultiple = 0.5

        textView.applyTypography(profile)

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let firstGlyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: 0, length: 1),
            actualCharacterRange: nil
        )
        let firstGlyphRect = layoutManager.boundingRect(forGlyphRange: firstGlyphRange, in: textContainer)

        XCTAssertGreaterThanOrEqual(
            firstGlyphRect.minY + textView.textContainerOrigin.y,
            textView.textContainerInset.height - 0.5
        )
    }

    func testBlockSpacingDoesNotApplyParagraphSpacingInEditableTextView() throws {
        let textView = LineformTextView()
        textView.string = "First line\nsame paragraph\n\nNext paragraph\n# Title\nBody\n## Section\nBody"
        var profile = ReadingProfile.original
        profile.paragraphSpacing = 18

        textView.applyTypography(profile)

        let storage = try XCTUnwrap(textView.textStorage)
        let firstLineStyle = try paragraphStyle(in: storage, searchText: "First line")
        let sameParagraphStyle = try paragraphStyle(in: storage, searchText: "same paragraph")
        let nextParagraphStyle = try paragraphStyle(in: storage, searchText: "Next paragraph")
        let titleStyle = try paragraphStyle(in: storage, searchText: "Title")
        let headingStyle = try paragraphStyle(in: storage, searchText: "Section")
        let bodyStyle = try paragraphStyle(in: storage, searchText: "Body")

        XCTAssertEqual(firstLineStyle.paragraphSpacing, 0)
        XCTAssertEqual(sameParagraphStyle.paragraphSpacing, 0)
        XCTAssertEqual(nextParagraphStyle.paragraphSpacing, 0)
        XCTAssertEqual(titleStyle.paragraphSpacing, 0)
        XCTAssertEqual(headingStyle.paragraphSpacing, 0)
        XCTAssertEqual(bodyStyle.paragraphSpacing, 0)
    }

    func testBlockSpacingDoesNotTreatSingleTrailingBlankLineAsStableEditorBoundary() throws {
        let textView = LineformTextView()
        textView.string = "Draft line\n"
        var profile = ReadingProfile.original
        profile.paragraphSpacing = 18

        textView.applyTypography(profile)

        let storage = try XCTUnwrap(textView.textStorage)
        let draftStyle = try paragraphStyle(in: storage, searchText: "Draft line")

        XCTAssertEqual(draftStyle.paragraphSpacing, 0)
    }

    func testEditableTextViewTypingAttributesStayUnspacedWithBlockSpacingProfile() throws {
        let textView = LineformTextView()
        textView.string = "# Title\nBody"
        textView.setSelectedRange(NSRange(location: ("# Title" as NSString).length, length: 0))
        var profile = ReadingProfile.original
        profile.paragraphSpacing = 18
        textView.applyTypography(profile)

        let storage = try XCTUnwrap(textView.textStorage)
        let titleStyle = try paragraphStyle(in: storage, searchText: "Title")
        let typingStyle = try XCTUnwrap(textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle)

        XCTAssertEqual(titleStyle.paragraphSpacing, 0)
        XCTAssertEqual(typingStyle.paragraphSpacing, 0)
    }

    func testTextViewCanSmoothHorizontalInsetChangesForInspectorTransition() {
        let textView = LineformTextView()

        XCTAssertFalse(textView.smoothsHorizontalInsetChanges)

        textView.smoothsHorizontalInsetChanges = true

        XCTAssertTrue(textView.smoothsHorizontalInsetChanges)
        XCTAssertEqual(
            textView.horizontalInsetAnimationDuration,
            EditorInspectorTextResponse.horizontalInsetAnimationDuration,
            accuracy: 0.01
        )
    }

    func testHorizontalInsetSmoothingKeepsVisibleTextAnchoredDuringResize() throws {
        var profile = ReadingProfile.original
        profile.columnWidth = 420
        profile.marginWidth = 40

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 260))
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 640, height: 1_200))
        textView.string = Array(repeating: "A line of text that keeps the editor scrollable.", count: 80).joined(separator: "\n")
        textView.smoothsHorizontalInsetChanges = true
        scrollView.documentView = textView
        textView.applyTypography(profile)

        let originalScrollOrigin = NSPoint(x: 0, y: 220)
        scrollView.contentView.setBoundsOrigin(originalScrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let visibleRangeBeforeResize = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())

        textView.setFrameSize(NSSize(width: 520, height: textView.frame.height))

        let visibleRangeAfterResize = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        XCTAssertEqual(visibleRangeAfterResize.location, visibleRangeBeforeResize.location, accuracy: 8)
        RunLoop.current.run(until: Date().addingTimeInterval(textView.horizontalInsetAnimationDuration + 0.05))
        let visibleRangeAfterLayoutSettles = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        XCTAssertEqual(visibleRangeAfterLayoutSettles.location, visibleRangeBeforeResize.location, accuracy: 8)
    }

    func testHorizontalResizeKeepsUnwrappedVisibleTextAtSameVerticalPositionWhenParentSendsViewportHeight() throws {
        var profile = ReadingProfile.original
        profile.columnWidth = 420
        profile.marginWidth = 40

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 260))
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 640, height: 1_200))
        textView.string = Array(repeating: "Short stable line.", count: 80).joined(separator: "\n")
        textView.smoothsHorizontalInsetChanges = true
        scrollView.documentView = textView
        textView.applyTypography(profile)

        let originalScrollOrigin = NSPoint(x: 0, y: 220)
        scrollView.contentView.setBoundsOrigin(originalScrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let visibleRangeBeforeResize = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let trackedRange = NSRange(location: visibleRangeBeforeResize.location, length: 1)
        let trackedYBeforeResize = try trackedCharacterY(
            trackedRange,
            in: textView,
            relativeTo: scrollView
        )
        textView.setFrameSize(NSSize(width: 520, height: 1_200))

        let trackedYAfterResize = try trackedCharacterY(
            trackedRange,
            in: textView,
            relativeTo: scrollView
        )
        XCTAssertEqual(trackedYAfterResize, trackedYBeforeResize, accuracy: 0.5)
    }

    func testTypographyRefreshAfterInspectorResizeKeepsVisibleTextAnchored() throws {
        var profile = ReadingProfile.original
        profile.columnWidth = 420
        profile.marginWidth = 40

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 260))
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 640, height: 1_200))
        textView.string = Array(repeating: "A line of text that keeps the editor scrollable.", count: 80).joined(separator: "\n")
        textView.smoothsHorizontalInsetChanges = true
        scrollView.documentView = textView
        textView.applyTypography(profile)

        let originalScrollOrigin = NSPoint(x: 0, y: 220)
        scrollView.contentView.setBoundsOrigin(originalScrollOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let visibleRangeBeforeResize = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())

        textView.setFrameSize(NSSize(width: 520, height: 1_200))
        let visibleRangeAfterResize = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        XCTAssertEqual(visibleRangeAfterResize.location, visibleRangeBeforeResize.location, accuracy: 8)

        textView.applyTypography(profile)

        let visibleRangeAfterTypographyRefresh = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        XCTAssertEqual(visibleRangeAfterTypographyRefresh.location, visibleRangeBeforeResize.location, accuracy: 8)
    }

    func testTypographyAppliesFontSelectionAndRetainsStoredProfileMetadata() {
        let textView = LineformTextView()
        var profile = ReadingProfile.original
        profile.fontID = .jetBrainsMono
        profile.fontSize = 18
        profile.insertionPointWidth = 4

        textView.applyTypography(profile)

        XCTAssertEqual(textView.font?.fontName, NSFont.monospacedSystemFont(ofSize: 18, weight: .regular).fontName)
        XCTAssertEqual(textView.appliedReadingProfile.insertionPointWidth, 4)
    }

    func testCaretWidthSettingDoesNotOverrideNativeInsertionPointWidth() {
        let baseRect = NSRect(x: 20, y: 10, width: 1, height: 24)
        var profile = ReadingProfile.original
        profile.insertionPointWidth = 4

        let caretRect = LineformTextView.insertionPointRect(for: baseRect, profile: profile)

        XCTAssertEqual(caretRect.width, baseRect.width)
        XCTAssertEqual(caretRect.origin.x, baseRect.origin.x)
        XCTAssertEqual(caretRect.height, baseRect.height)
    }

    func testLegacyReduceMarkdownNoiseSettingDoesNotChangeMarkdownMarkerStyling() throws {
        let textView = LineformTextView()
        textView.string = "# Title"

        var normalProfile = ReadingProfile.original
        normalProfile.reduceMarkdownNoise = false
        textView.applyTypography(normalProfile)
        textView.refreshMarkdownHighlighting()
        let normalColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)

        var quieterProfile = normalProfile
        quieterProfile.reduceMarkdownNoise = true
        textView.applyTypography(quieterProfile)
        textView.refreshMarkdownHighlighting()
        let quieterColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)

        assertSameRGB(normalColor, quieterColor)
    }

    func testMarkdownMarkersUseThemeContrastColorInsteadOfSystemBlackWhenLegacyNoiseSettingIsEnabled() throws {
        let textView = LineformTextView()
        textView.string = "# Title"

        var profile = ReadingPreset.quiet.profile
        profile.reduceMarkdownNoise = true
        textView.applyTypography(profile)

        let markerColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        assertSameRGB(markerColor, MarkdownSyntaxHighlighter.markdownMarkerColor(for: profile))
        XCTAssertNotEqual(markerColor, NSColor.black)
        XCTAssertEqual(markerColor.alphaComponent, 1, accuracy: 0.001)
    }

    func testMarkdownMarkersUseContrastColorForLightAndDarkThemes() throws {
        let textView = LineformTextView()
        textView.string = "# Title"

        textView.applyTypography(ReadingProfile.original)
        textView.refreshMarkdownHighlighting()
        let lightMarkerColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        assertSameRGB(lightMarkerColor, MarkdownSyntaxHighlighter.markdownMarkerColor(for: .original))

        textView.applyTypography(ReadingPreset.quiet.profile)
        let darkMarkerColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        assertSameRGB(darkMarkerColor, MarkdownSyntaxHighlighter.markdownMarkerColor(for: ReadingPreset.quiet.profile))

        XCTAssertFalse(colorsHaveSameRGB(lightMarkerColor, darkMarkerColor))
        XCTAssertFalse(colorsHaveSameRGB(MarkdownSyntaxHighlighter.markdownMarkerColor(for: .original), MarkdownSyntaxHighlighter.markdownMarkerColor(for: ReadingPreset.quiet.profile)))
    }

    func testInlineCodeUsesBlueAccentInsteadOfBrown() throws {
        let textView = LineformTextView()
        textView.string = "Open `.md` files"

        textView.refreshMarkdownHighlighting()

        let codeColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor)
        assertSameRGB(codeColor, MarkdownSyntaxHighlighter.inlineCodeColor(for: .original))
        XCTAssertNotEqual(codeColor, NSColor.systemBrown)
    }

    func testInlineCodeUsesLightBlueAccentOnQuietTheme() throws {
        let textView = LineformTextView()
        textView.string = "Open `.md` files"

        textView.applyTypography(ReadingPreset.quiet.profile)

        let codeColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 6, effectiveRange: nil) as? NSColor)
        assertSameRGB(codeColor, MarkdownSyntaxHighlighter.inlineCodeColor(for: ReadingPreset.quiet.profile))
        XCTAssertNotEqual(codeColor, MarkdownSyntaxHighlighter.inlineCodeColor(for: .original))
    }

    func testReadingAssistSettingsAreAppliedToEditorProfile() {
        let textView = LineformTextView()
        var profile = ReadingProfile.original
        profile.readingRulerEnabled = true
        profile.typewriterModeEnabled = true
        profile.insertionPointWidth = 3

        textView.applyTypography(profile)

        XCTAssertTrue(textView.appliedReadingProfile.readingRulerEnabled)
        XCTAssertTrue(textView.appliedReadingProfile.typewriterModeEnabled)
        XCTAssertEqual(textView.appliedReadingProfile.insertionPointWidth, 3)
    }

    func testReadingRulerUsesVisibleCurrentLineGuide() {
        XCTAssertGreaterThanOrEqual(LineformTextView.readingRulerFillOpacity, 0.12)
    }

    func testTypewriterModeScrollTargetCentersSelectedLine() {
        let lineRect = NSRect(x: 0, y: 420, width: 400, height: 24)
        let visibleBounds = NSRect(x: 12, y: 80, width: 420, height: 180)

        let targetOrigin = LineformTextView.typewriterScrollOrigin(for: lineRect, visibleBounds: visibleBounds)

        XCTAssertEqual(targetOrigin.x, visibleBounds.origin.x)
        XCTAssertEqual(targetOrigin.y, 342)
    }

    func testTurningTypewriterModeOffRestoresPreviousScrollPosition() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 180))
        let textView = LineformTextView()
        textView.setFrameSize(NSSize(width: 420, height: 1_600))
        textView.string = (0..<80).map { "Line \($0)" }.joined(separator: "\n")
        scrollView.documentView = textView
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 120))
        let originalScrollY = scrollView.contentView.bounds.origin.y
        textView.setSelectedRange(NSRange(location: 280, length: 0))

        var typewriterProfile = ReadingProfile.original
        typewriterProfile.typewriterModeEnabled = true
        textView.applyTypography(typewriterProfile)

        var normalProfile = typewriterProfile
        normalProfile.typewriterModeEnabled = false
        textView.applyTypography(normalProfile)

        XCTAssertEqual(scrollView.contentView.bounds.origin.y, originalScrollY, accuracy: 0.5)
    }

    private func assertSameRGB(_ first: NSColor, _ second: NSColor, file: StaticString = #filePath, line: UInt = #line) {
        let firstRGB = first.usingColorSpace(.deviceRGB)
        let secondRGB = second.usingColorSpace(.deviceRGB)
        XCTAssertEqual(firstRGB?.redComponent ?? -1, secondRGB?.redComponent ?? -2, accuracy: 0.005, file: file, line: line)
        XCTAssertEqual(firstRGB?.greenComponent ?? -1, secondRGB?.greenComponent ?? -2, accuracy: 0.005, file: file, line: line)
        XCTAssertEqual(firstRGB?.blueComponent ?? -1, secondRGB?.blueComponent ?? -2, accuracy: 0.005, file: file, line: line)
    }

    private func paragraphStyle(in storage: NSTextStorage, searchText: String) throws -> NSParagraphStyle {
        let range = (storage.string as NSString).range(of: searchText)
        XCTAssertNotEqual(range.location, NSNotFound)
        return try paragraphStyle(in: storage, location: range.location)
    }

    private func paragraphStyle(in storage: NSTextStorage, location: Int) throws -> NSParagraphStyle {
        try XCTUnwrap(storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)
    }

    private func colorsHaveSameRGB(_ first: NSColor, _ second: NSColor) -> Bool {
        let firstRGB = first.usingColorSpace(.deviceRGB)
        let secondRGB = second.usingColorSpace(.deviceRGB)
        return abs((firstRGB?.redComponent ?? -1) - (secondRGB?.redComponent ?? -2)) < 0.005
            && abs((firstRGB?.greenComponent ?? -1) - (secondRGB?.greenComponent ?? -2)) < 0.005
            && abs((firstRGB?.blueComponent ?? -1) - (secondRGB?.blueComponent ?? -2)) < 0.005
    }

    private func trackedCharacterY(
        _ characterRange: NSRange,
        in textView: LineformTextView,
        relativeTo scrollView: NSScrollView
    ) throws -> CGFloat {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: characterRange,
            actualCharacterRange: nil
        )
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textView.textContainerOrigin.x
        rect.origin.y += textView.textContainerOrigin.y
        return textView.convert(rect, to: scrollView).midY
    }

    // MARK: - Spelling context menu safety

    func testRightClickSelectsTheMisspelledWordWithNoSelection() {
        XCTAssertTrue(LineformTextContextMenuPresentation.shouldSelectMisspelledWord(
            wordRange: NSRange(location: 10, length: 4),
            existingSelection: NSRange(location: 10, length: 0)
        ))
    }

    func testRightClickKeepsAnExistingSelectionThatCoversTheWord() {
        // Bold/Italic/Link share this menu and act on the selection: collapsing a selected
        // phrase onto one word would silently change what they do.
        XCTAssertFalse(LineformTextContextMenuPresentation.shouldSelectMisspelledWord(
            wordRange: NSRange(location: 10, length: 4),
            existingSelection: NSRange(location: 4, length: 20)
        ))
    }

    func testRightClickSelectsTheWordWhenTheSelectionIsElsewhere() {
        XCTAssertTrue(LineformTextContextMenuPresentation.shouldSelectMisspelledWord(
            wordRange: NSRange(location: 40, length: 4),
            existingSelection: NSRange(location: 0, length: 10)
        ))
    }

    func testSpellingCorrectionIsValidWhenTheWordIsUnchanged() {
        XCTAssertTrue(LineformTextContextMenuPresentation.isSpellingCorrectionValid(
            range: NSRange(location: 6, length: 3),
            word: "teh",
            in: "hello teh world" as NSString
        ))
    }

    /// A live reload can replace the document while the menu is open; the stale range would
    /// otherwise replace the wrong text or throw NSRangeException.
    func testSpellingCorrectionIsInvalidWhenTheTextChangedUnderneath() {
        XCTAssertFalse(LineformTextContextMenuPresentation.isSpellingCorrectionValid(
            range: NSRange(location: 6, length: 3),
            word: "teh",
            in: "hello the world" as NSString
        ))
    }

    func testSpellingCorrectionIsInvalidWhenTheRangeIsNowOutOfBounds() {
        XCTAssertFalse(LineformTextContextMenuPresentation.isSpellingCorrectionValid(
            range: NSRange(location: 6, length: 3),
            word: "teh",
            in: "hi" as NSString
        ))
    }

    func testSelectionAfterCorrectionPlacesCaretAfterTheNewWord() {
        let selection = LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: nil,
            wordRange: NSRange(location: 6, length: 3),   // "teh"
            replacementLength: 3,                          // "the"
            textLength: 15
        )
        XCTAssertEqual(selection, NSRange(location: 9, length: 0))
    }

    /// The menu preserves a selection so Bold/Italic/Link still act on it; applying a
    /// correction must not then throw that selection away.
    func testSelectionAfterCorrectionKeepsAPreservedSelectionAndResizesIt() {
        // "befor" (5) -> "before" (6): the surrounding selection grows by one.
        let selection = LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: NSRange(location: 0, length: 20),
            wordRange: NSRange(location: 9, length: 5),
            replacementLength: 6,
            textLength: 40
        )
        XCTAssertEqual(selection, NSRange(location: 0, length: 21))
    }

    func testSelectionAfterCorrectionShrinksAPreservedSelectionWhenTheWordGetsShorter() {
        let selection = LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: NSRange(location: 0, length: 20),
            wordRange: NSRange(location: 9, length: 5),
            replacementLength: 2,
            textLength: 40
        )
        XCTAssertEqual(selection, NSRange(location: 0, length: 17))
    }

    func testSelectionAfterCorrectionFallsBackToCaretOnAPartialOverlap() {
        // Selection covers only the tail of the word, so the replacement moves its start too —
        // there is no exact adjustment, so do not pretend otherwise.
        let selection = LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: NSRange(location: 11, length: 9),
            wordRange: NSRange(location: 9, length: 5),
            replacementLength: 6,
            textLength: 40
        )
        XCTAssertEqual(selection, NSRange(location: 15, length: 0))
    }

    func testSelectionAfterCorrectionClampsAPreservedSelectionToTheText() {
        let selection = LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: NSRange(location: 0, length: 100),
            wordRange: NSRange(location: 0, length: 3),
            replacementLength: 3,
            textLength: 10
        )
        XCTAssertEqual(selection, NSRange(location: 0, length: 10), "must never exceed the text")
    }

    // MARK: - Spelling suggestions

    /// One confident answer beats a phonetic dump. These are the real values
    /// NSSpellChecker returns for "teh".
    func testSpellingSuggestionsShowsOnlyTheConfidentCorrection() {
        let suggestions = LineformTextContextMenuPresentation.spellingSuggestions(
            correction: "the",
            guesses: ["the", "ten", "tbh", "tex", "feh", "yeh", "tea", "ted"]
        )
        XCTAssertEqual(suggestions, ["the"], "a confident correction is shown alone")
    }

    func testSpellingSuggestionsFallsBackToTheTopGuessWithoutACorrection() {
        // `correction` is nil whenever the system-wide autocorrect setting is off, which is the
        // common case — so the fallback is the path that usually runs, not an edge case.
        let suggestions = LineformTextContextMenuPresentation.spellingSuggestions(
            correction: nil,
            guesses: ["the", "ten", "tbh", "tex", "feh"]
        )
        XCTAssertEqual(suggestions, ["the"], "guesses are ranked; only the first is a real candidate")
    }

    func testSpellingSuggestionsSkipsEmptyGuesses() {
        let suggestions = LineformTextContextMenuPresentation.spellingSuggestions(
            correction: nil,
            guesses: ["", "before"]
        )
        XCTAssertEqual(suggestions, ["before"])
    }

    func testSpellingSuggestionsIsEmptyWhenTheCheckerOffersNothing() {
        XCTAssertTrue(
            LineformTextContextMenuPresentation.spellingSuggestions(correction: nil, guesses: []).isEmpty
        )
    }

    // MARK: - Return: line endings and IME composition

    private func editor(_ text: String, caret: Int) -> LineformTextView {
        let textView = LineformTextView()
        textView.string = text
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        return textView
    }

    /// Lineform never normalises a document's endings, so Return must write the one already in
    /// use — otherwise editing a Windows-authored file seeds LF lines and leaves it mixed.
    func testReturnInsertsCRLFInACRLFDocument() {
        let textView = editor("alpha\r\nbeta\r\n", caret: 13)  // end of document (CRLF is two units)
        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "alpha\r\nbeta\r\n\r\n")
        XCTAssertFalse(
            textView.string.replacingOccurrences(of: "\r\n", with: "").contains("\n"),
            "Return seeded a bare LF into a CRLF document: \(textView.string.debugDescription)"
        )
    }

    func testReturnInsertsLFInAnLFDocument() {
        let textView = editor("alpha\nbeta\n", caret: 11)  // end of document
        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "alpha\nbeta\n\n")
    }

    func testListContinuationUsesTheDocumentLineEndingEndToEnd() {
        let textView = editor("- one\r\n", caret: 5)
        textView.insertNewline(nil)
        XCTAssertEqual(textView.string, "- one\r\n- \r\n")
    }

    /// The IME question, answered by putting the view into a real composing state rather than by
    /// argument. `insertNewline` is normally unreachable mid-composition — the input context
    /// consumes Return to commit — but if it IS reached, the localized edit paths would rewrite
    /// the marked range out from under the input context, so they must defer to AppKit.
    func testReturnDuringCompositionDefersToAppKitAndLeavesTheCompositionIntact() {
        let textView = editor("alpha\r\n", caret: 7)
        textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 7, length: 0))
        XCTAssertTrue(textView.hasMarkedText(), "the view should be composing")

        let crlfCountBefore = textView.string.components(separatedBy: "\r\n").count
        textView.insertNewline(nil)

        // What AppKit does to a live composition is AppKit's business — it may commit it, discard
        // it, or insert its own newline, and whatever it does is by definition what every other
        // Mac text view does. The property under test is narrower and is ours alone: the CRLF
        // Return path must not have run, and its only artifact is an inserted "\r\n".
        XCTAssertEqual(
            textView.string.components(separatedBy: "\r\n").count,
            crlfCountBefore,
            "the CRLF Return path fired during composition: \(textView.string.debugDescription)"
        )
    }

    /// The same guard, on the path that has carried this exposure since it shipped.
    func testListContinuationDoesNotFireDuringComposition() {
        let textView = editor("- one\n", caret: 5)
        textView.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 5, length: 0))
        textView.insertNewline(nil)
        XCTAssertFalse(
            textView.string.contains("\n- "),
            "list continuation fired mid-composition: \(textView.string.debugDescription)"
        )
    }

}
