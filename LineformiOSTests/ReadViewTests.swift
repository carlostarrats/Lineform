import LineformCore
import SwiftUI
import UIKit
import XCTest
@testable import LineformiOS

/// The iPhone Read view: the shared renderer with real display metrics, task checkboxes that
/// toggle the source (one undo step, never a stale line, CRLF kept), Copy and Reconnect pills,
/// local-only images, the reflow anchor and refit on a width change, the table rows and their
/// grid, and the accessibility mirrors. Every test saves into its own temporary folder and copies
/// into its own pasteboard; nothing touches the network or iCloud.
@MainActor
final class ReadViewTests: XCTestCase {
    private var folder: URL!
    private var pasteboard: UIPasteboard!
    private var window: UIWindow?

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("read-view-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        pasteboard = UIPasteboard.withUniqueName()
    }

    override func tearDownWithError() throws {
        UIPasteboard.remove(withName: pasteboard.name)
        window?.isHidden = true
        window = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Display metrics

    func testRendersWithRealDisplayScale() throws {
        func blockMath(scale: CGFloat) throws -> (pixelWidth: Int, view: LineformReadView) {
            let view = LineformReadView.make()
            view.traitOverrides.displayScale = scale
            host(view)
            view.updateTraitsIfNeeded()
            view.apply(text: "$$x^2+y^2$$\n\nAfter.", profile: .original, documentDirectory: nil)
            let attachment = try XCTUnwrap(blockAttachments(in: view).first, "a block equation")
            let image = try XCTUnwrap(attachment.image)
            return (try XCTUnwrap(image.cgImage).width, view)
        }
        let two = try blockMath(scale: 2)
        let metricsTwo = try XCTUnwrap(two.view.lastRenderMetrics)
        XCTAssertEqual(metricsTwo.scale, 2, "the view's displayScale, never the placeholder")
        XCTAssertEqual(metricsTwo.visibleViewportHeight, try XCTUnwrap(two.view.window).bounds.height,
                       "the window's height, never the placeholder")
        let three = try blockMath(scale: 3)
        XCTAssertEqual(three.view.lastRenderMetrics?.scale, 3)
        XCTAssertNotEqual(two.pixelWidth, three.pixelWidth, "the equation's raster follows the scale")
        XCTAssertEqual(CGFloat(three.pixelWidth) / CGFloat(two.pixelWidth), 1.5, accuracy: 0.05)
    }

    func testRendersOnlyWhenAnInputChanges() throws {
        let view = LineformReadView.make()
        host(view)
        view.apply(text: "```swift\nlet a = 1\n```", profile: .original, documentDirectory: nil)
        let storage = view.textStorage
        let firstColour = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
        // The same inputs again (SwiftUI updates often): no new render, the code colours stay.
        view.apply(text: "```swift\nlet a = 1\n```", profile: .original, documentDirectory: nil)
        XCTAssertTrue(view.textStorage === storage)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor, firstColour)
    }

    // MARK: - Checkboxes

    func testCheckboxTapTogglesSourceAndUndoes() async throws {
        let document = await preparedDocument(text: "- [ ] one\n- [ ] two\n")
        let editor = attachedEditor(for: document)
        let view = readView(for: document, editor: editor)

        let second = NSRange(location: 12, length: 3)
        let rect = try XCTUnwrap(view.checkboxGlyphRect(forSourceRange: second))
        XCTAssertTrue(view.activateCheckbox(at: CGPoint(x: rect.midX, y: rect.midY)))
        XCTAssertEqual(document.text, "- [ ] one\n- [x] two\n")

        // A tap beside the glyph, on the same line, toggles nothing.
        XCTAssertFalse(view.activateCheckbox(at: CGPoint(x: view.bounds.width - 30, y: rect.midY)))
        XCTAssertEqual(document.text, "- [ ] one\n- [x] two\n")

        // One undo step in the editor's history, which is the view's undo manager too.
        let undo = try XCTUnwrap(editor.undoManager)
        XCTAssertTrue(view.undoManager === undo)
        XCTAssertEqual(editor.text, "- [ ] one\n- [x] two\n", "a ranged edit in the editor's storage")
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(document.text, "- [ ] one\n- [ ] two\n")
        XCTAssertFalse(undo.canUndo)
        undo.redo()
        XCTAssertEqual(document.text, "- [ ] one\n- [x] two\n")

        // It is a normal edit: autosave writes it.
        await document.flush()
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(document.url), encoding: .utf8), "- [ ] one\n- [x] two\n")
    }

    func testStaleCheckboxRangeDoesNothing() async throws {
        let document = await preparedDocument(text: "- [ ] a\n- [ ] b\n")
        let view = readView(for: document)
        let rangeOfB = NSRange(location: 10, length: 3)
        let rect = try XCTUnwrap(view.checkboxGlyphRect(forSourceRange: rangeOfB))

        // Write typed a whole task line above before the render caught up: the old range now
        // holds the marker of "a", another line. The tap must not toggle it.
        document.edit("- [ ] z\n- [ ] a\n- [ ] b\n")
        XCTAssertTrue(view.activateCheckbox(at: CGPoint(x: rect.midX, y: rect.midY)), "the tap still lands on the old glyph")
        XCTAssertEqual(document.text, "- [ ] z\n- [ ] a\n- [ ] b\n", "a stale render toggles nothing")

        // A range that no longer holds a marker does nothing either (`CheckboxToggle` is nil).
        XCTAssertFalse(document.toggleCheckbox(at: NSRange(location: 3, length: 3)))
        XCTAssertEqual(document.text, "- [ ] z\n- [ ] a\n- [ ] b\n")
        XCTAssertFalse(document.toggleCheckbox(at: NSRange(location: 400, length: 3)))
        XCTAssertEqual(document.text, "- [ ] z\n- [ ] a\n- [ ] b\n")
    }

    func testCheckboxToggleKeepsCRLF() async throws {
        let text = "Tasks\r\n- [ ] one\r\n- [ ] two\r\nend\r\n"
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        let ranges = checkboxRanges(in: view)
        XCTAssertEqual(ranges.count, 2)
        XCTAssertEqual((text as NSString).substring(with: ranges[1]), "[ ]", "the range counts every \\r")
        let rect = try XCTUnwrap(view.checkboxGlyphRect(forSourceRange: ranges[1]))
        XCTAssertTrue(view.activateCheckbox(at: CGPoint(x: rect.midX, y: rect.midY)))
        XCTAssertEqual(document.text, "Tasks\r\n- [ ] one\r\n- [x] two\r\nend\r\n")
    }

    /// The box is an SF Symbol attachment carrying the range, on a BOM'd file too, and its
    /// touch target is at least 44 pt without reaching the item's words.
    func testCheckboxIsAnAttachmentWithAFullSizeTarget() async throws {
        let text = "\u{FEFF}- [ ] one\n- [x] two\n"
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        let ranges = checkboxRanges(in: view)
        XCTAssertEqual(ranges.map { (text as NSString).substring(with: $0) }, ["[ ]", "[x]"], "ranges count the BOM")
        var markerLocation: Int?
        view.textStorage.enumerateAttribute(.checkboxSourceRange, in: NSRange(location: 0, length: view.textStorage.length)) { value, range, stop in
            if value != nil { markerLocation = range.location; stop.pointee = true }
        }
        let location = try XCTUnwrap(markerLocation)
        XCTAssertNotNil(view.textStorage.attribute(.attachment, at: location, effectiveRange: nil) as? NSTextAttachment)
        XCTAssertFalse(view.readAccessibilityActions().contains { $0.name.contains("\u{FFFC}") })

        let box = try XCTUnwrap(view.checkboxGlyphRect(forSourceRange: ranges[0]))
        XCTAssertLessThan(box.height, 44)
        // Just outside the drawn box, still inside 44 pt: toggles.
        XCTAssertEqual(view.checkboxSourceRange(at: CGPoint(x: box.midX, y: box.midY - 18)), ranges[0])
        XCTAssertEqual(view.checkboxSourceRange(at: CGPoint(x: box.minX - 4, y: box.midY)), ranges[0])
        // On the item's words: nothing.
        XCTAssertNil(view.checkboxSourceRange(at: CGPoint(x: box.maxX + 30, y: box.midY)))
        XCTAssertTrue(view.activateCheckbox(at: CGPoint(x: box.minX - 4, y: box.midY)))
        XCTAssertEqual(document.text, "\u{FEFF}- [x] one\n- [x] two\n")
    }

    // MARK: - Copy

    func testCopyPillCopiesSourceAndDoesNotEdit() async throws {
        let text = "Intro\n\n```swift\nlet a = 1\nlet b = 2\n```\n\nOutro\n"
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        view.pasteboardForTesting = pasteboard

        let copy = try XCTUnwrap(view.overlayButtons.first { $0.kind == .copy })
        XCTAssertEqual(copy.frame.size, CGSize(width: 26, height: 26))
        let columnRight = view.textContainerInset.left + view.textContainer.size.width
        XCTAssertEqual(copy.frame.maxX, columnRight - 8, accuracy: 0.5, "at the column's right edge")
        if interfaceLanguage == "en" { XCTAssertEqual(copy.accessibilityLabel, "Copy code block 1") }

        copy.sendActions(for: .touchUpInside)
        XCTAssertEqual(pasteboard.string, "let a = 1\nlet b = 2")
        XCTAssertEqual(document.text, text, "Copy never edits")
        XCTAssertTrue(copy.isShowingCopied, "the checkmark shows")

        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(copy.isShowingCopied, "still showing before 1.0 s")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertFalse(copy.isShowingCopied, "gone after 1.0 s")
    }

    // MARK: - Images

    func testReconnectRewritesLinkRelativeToDocumentFolder() async throws {
        let document = await preparedDocument(text: "Notes\n![pic](old/pic.png)\n")
        XCTAssertEqual(document.documentDirectory?.standardizedFileURL, folder.standardizedFileURL)
        let picked = folder.appendingPathComponent("images/pic.png")
        try FileManager.default.createDirectory(at: picked.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.pngData(width: 40, height: 20).write(to: picked)

        var reconnectRanges: [NSRange] = []
        var renderedTexts: [String?] = []
        let editor = attachedEditor(for: document)
        let view = readView(for: document, editor: editor, onImageReconnect: {
            reconnectRanges.append($0)
            renderedTexts.append($1)
        })
        XCTAssertTrue(blockAttachments(in: view).isEmpty, "the missing file is a placeholder")
        let pill = try XCTUnwrap(view.overlayButtons.first { $0.kind == .reconnect })
        XCTAssertEqual(pill.frame.height, 22)
        if interfaceLanguage == "en" { XCTAssertEqual(pill.accessibilityLabel, "Reconnect image") }
        pill.sendActions(for: .touchUpInside)
        let range = try XCTUnwrap(reconnectRanges.first)
        XCTAssertEqual(renderedTexts.first, document.text, "the pill reports the source it was rendered from")

        XCTAssertTrue(document.reconnectImage(at: range, with: picked, renderedFrom: renderedTexts.first ?? nil))
        XCTAssertEqual(document.text, "Notes\n![pic](images/pic.png)\n", "relative to the document's folder")

        // The next render loads it, and the pill is gone.
        configure(view, for: document)
        view.layoutIfNeeded()
        XCTAssertEqual(blockAttachments(in: view).count, 1)
        XCTAssertTrue(view.overlayButtons.filter { $0.kind == .reconnect }.isEmpty)

        try XCTUnwrap(editor.undoManager).undo()
        XCTAssertEqual(document.text, "Notes\n![pic](old/pic.png)\n", "one undo step, in the editor's history")

        // A CRLF document keeps every \r\n.
        document.edit("A\r\n![](gone.png)\r\nB\r\n")
        syncEditor(editor, to: document)
        var crlfRanges: [NSRange] = []
        let crlfView = readView(for: document, editor: editor, onImageReconnect: { range, _ in crlfRanges.append(range) })
        try XCTUnwrap(crlfView.overlayButtons.first { $0.kind == .reconnect }).sendActions(for: .touchUpInside)
        document.reconnectImage(at: try XCTUnwrap(crlfRanges.first), with: picked)
        XCTAssertEqual(document.text, "A\r\n![](images/pic.png)\r\nB\r\n")
    }

    func testReconnectPillStaysInsideColumn() async throws {
        // A long placeholder label on a narrow phone: the pill cannot follow the run, so it sits
        // under it, inside the column.
        let longName = String(repeating: "a-very-long-image-name-", count: 6) + "end.png"
        let document = await preparedDocument(text: "Intro\n\n![a long description of a missing picture](\(longName))\n\nOutro\n")
        let view = readView(for: document)
        let columnMinX = view.textContainerInset.left
        let columnMaxX = columnMinX + view.textContainer.size.width
        let pill = try XCTUnwrap(view.overlayButtons.first { $0.kind == .reconnect })
        XCTAssertGreaterThanOrEqual(pill.frame.minX, columnMinX - 0.5)
        XCTAssertLessThanOrEqual(pill.frame.maxX, columnMaxX + 0.5, "inside the column, not just the view")

        // The rule itself: after the run while it fits, else 4 pt under it.
        let short = CGRect(x: 20, y: 100, width: 80, height: 20)
        let after = LineformReadView.reconnectPillRect(after: short, columnMinX: 20, columnMaxX: 300)
        XCTAssertEqual(after.minX, short.maxX + ReadOverlayButton.reconnectPillLeadingGap)
        XCTAssertLessThan(after.minY, short.maxY, "beside the run")
        let wide = CGRect(x: 20, y: 100, width: 260, height: 40)
        let below = LineformReadView.reconnectPillRect(after: wide, columnMinX: 20, columnMaxX: 300)
        XCTAssertEqual(below.minY, wide.maxY + 4)
        XCTAssertEqual(below.minX, 20)
        XCTAssertLessThanOrEqual(below.maxX, 300)
    }

    func testReconnectRefusesTextChangedSincePickerOpened() async throws {
        let document = await preparedDocument(text: "Notes\n![pic](old/pic.png)\n")
        let picked = folder.appendingPathComponent("pic.png")
        try Self.pngData(width: 10, height: 10).write(to: picked)
        var opened: (range: NSRange, rendered: String?)?
        let view = readView(for: document, onImageReconnect: { opened = ($0, $1) })
        try XCTUnwrap(view.overlayButtons.first { $0.kind == .reconnect }).sendActions(for: .touchUpInside)
        let pick = try XCTUnwrap(opened)
        XCTAssertEqual(pick.rendered, document.text, "the source is captured with the range")

        // The writer typed above the image while the picker was open.
        document.edit("New first line\nNotes\n![pic](old/pic.png)\n")
        XCTAssertFalse(document.reconnectImage(at: pick.range, with: picked, renderedFrom: pick.rendered))
        XCTAssertEqual(document.text, "New first line\nNotes\n![pic](old/pic.png)\n", "a stale pick changes nothing")

        // The same pick against an unchanged text goes through.
        document.edit("Notes\n![pic](old/pic.png)\n")
        XCTAssertTrue(document.reconnectImage(at: pick.range, with: picked, renderedFrom: pick.rendered))
        XCTAssertEqual(document.text, "Notes\n![pic](pic.png)\n")
    }

    func testRemoteImageStaysPlaceholder() async throws {
        // A file with the remote image's name sits in the folder: it must still not load.
        try Self.pngData(width: 10, height: 10).write(to: folder.appendingPathComponent("a.png"))
        let text = "![a](https://example.com/a.png)\n\n![b](data:image/png;base64,iVBORw0KGgo=)\n\nEnd\n"
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        XCTAssertTrue(blockAttachments(in: view).isEmpty, "remote images never load; a broken data: picture is a placeholder")
        var placeholders = 0
        view.textStorage.enumerateAttribute(.imageReconnect, in: NSRange(location: 0, length: view.textStorage.length)) { value, _, _ in
            if value != nil { placeholders += 1 }
        }
        // Only the remote picture offers Reconnect: an embedded picture has no path to reconnect
        // (spec 2026-11-30-embedded-images-design.md).
        XCTAssertEqual(placeholders, 1)
        XCTAssertEqual(view.overlayButtons.filter { $0.kind == .reconnect }.count, 1)
    }

    // MARK: - Width changes

    func testWidthChangeKeepsTopParagraph() async throws {
        let paragraphs = (0..<80).map { "Paragraph \($0). " + String(repeating: "Some words that wrap across the column. ", count: 6) }
        let text = paragraphs.joined(separator: "\n\n")
        var starts: [Int] = []
        var location = 0
        for paragraph in paragraphs {
            starts.append(location)
            location += (paragraph as NSString).length + 2
        }
        func paragraph(at sourceLocation: Int) -> Int { starts.lastIndex { $0 <= sourceLocation } ?? 0 }

        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        // Park the page in the middle of paragraph 40.
        view.scrollSourceLocationToTop(starts[40] + 120)
        view.layoutIfNeeded()
        let before = try XCTUnwrap(view.sourceLocationAtTopOfViewport())
        XCTAssertEqual(paragraph(at: before), 40)

        // Rotate to landscape, then back.
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 393)
        view.layoutIfNeeded()
        XCTAssertEqual(paragraph(at: try XCTUnwrap(view.sourceLocationAtTopOfViewport())), 40, "landscape")
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 700)
        view.layoutIfNeeded()
        XCTAssertEqual(paragraph(at: try XCTUnwrap(view.sourceLocationAtTopOfViewport())), 40, "portrait again")

        // A font-size change rewraps everything: the same paragraph stays at the top.
        var bigger = ReadingProfile.original
        bigger.fontSize += 6
        view.apply(text: text, profile: bigger, documentDirectory: document.documentDirectory)
        view.layoutIfNeeded()
        XCTAssertEqual(paragraph(at: try XCTUnwrap(view.sourceLocationAtTopOfViewport())), 40, "font size")

        // At the very top, the page stays pinned at the top.
        view.contentOffset = CGPoint(x: 0, y: -view.adjustedContentInset.top)
        view.frame = CGRect(x: 0, y: 0, width: 852, height: 393)
        view.layoutIfNeeded()
        XCTAssertEqual(view.contentOffset.y, -view.adjustedContentInset.top, accuracy: 0.5)
    }

    func testBlockImageRefitsOnWidthChange() async throws {
        try Self.pngData(width: 1600, height: 400).write(to: folder.appendingPathComponent("wide.png"))
        let document = await preparedDocument(text: "![wide](wide.png)\n\nAfter the picture.\n")
        let view = readView(for: document)
        let attachment = try XCTUnwrap(blockAttachments(in: view).first, "the local image renders")
        let natural = try XCTUnwrap(attachment.image).size
        let profile = ReadingProfile.original

        func expectedWidth(_ width: CGFloat) -> CGFloat {
            min(natural.width, EditorReadingLayout.blockAttachmentFitWidth(forContainerWidth: width, profile: profile.onPhone))
        }
        XCTAssertEqual(attachment.bounds.width, expectedWidth(393), accuracy: 0.5)

        view.frame = CGRect(x: 0, y: 0, width: 300, height: 700)
        view.layoutIfNeeded()
        XCTAssertEqual(attachment.bounds.width, expectedWidth(300), accuracy: 0.5, "narrower: it shrinks")
        XCTAssertEqual(attachment.bounds.height / attachment.bounds.width, natural.height / natural.width, accuracy: 0.01)

        view.frame = CGRect(x: 0, y: 0, width: 852, height: 393)
        view.layoutIfNeeded()
        XCTAssertGreaterThan(attachment.bounds.width, expectedWidth(300), "wider: it grows back")
        XCTAssertLessThanOrEqual(attachment.bounds.width, natural.width + 0.5, "never past its raster")
        XCTAssertLessThanOrEqual(attachment.bounds.height,
                                 ImageFit.maxHeight(visibleViewportHeight: 393) + 0.5, "and never taller than the short page allows")
    }

    // MARK: - Accessibility

    func testAccessibilityActionsMirrorPills() async throws {
        try skipUnlessEnglishInterface()
        let text = """
        ```
        first
        ```

        ```
        second
        ```

        ![pic](missing.png)

        - [ ] water the plants
        - [x] post the letter
        """
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        view.pasteboardForTesting = pasteboard

        let actions = view.readAccessibilityActions()
        let names = actions.map(\.name)
        XCTAssertEqual(Array(names.prefix(3)), ["Copy code block 1", "Copy code block 2", "Reconnect image"])
        XCTAssertEqual(names.count, 5)
        // Each task action says what it will do, from the task's state, without the glyph.
        XCTAssertEqual(names[3], "Mark task done: water the plants")
        XCTAssertEqual(names[4], "Mark task not done: post the letter")
        XCTAssertEqual(Set(names), Set((view.accessibilityCustomActions ?? []).map(\.name)).intersection(names),
                       "the view offers them")

        // Every pill has its action.
        XCTAssertEqual(view.overlayButtons.map(\.accessibilityLabel), ["Copy code block 1", "Copy code block 2", "Reconnect image"])

        XCTAssertEqual(actions[1].actionHandler?(actions[1]), true)
        XCTAssertEqual(pasteboard.string, "second")
        XCTAssertEqual(document.text, text, "copying edits nothing")

        XCTAssertEqual(actions[3].actionHandler?(actions[3]), true)
        XCTAssertTrue(document.text.contains("- [x] water the plants"), "the mirror toggles like a tap")
    }

    // MARK: - Tables

    func testTableRowsSitAtNaturalWidthsAndNeverWrap() async throws {
        let text = """
        | Name | Qty | Notes |
        |---|:-:|---|
        | apple | 1 | crisp and sweet |
        | pear | 12 | soft |
        """
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        var rows: [NSRange] = []
        view.textStorage.enumerateAttribute(.markdownTableRow, in: NSRange(location: 0, length: view.textStorage.length)) { value, range, _ in
            if value != nil { rows.append(range) }
        }
        XCTAssertEqual(rows.count, 3)
        let layout = try XCTUnwrap(view.textStorage.attribute(.markdownTableLayout, at: rows[0].location, effectiveRange: nil) as? MarkdownTableLayout)
        XCTAssertLessThan(layout.naturalWidth, view.textContainer.size.width, "set-up: the table fits")
        for row in rows {
            let glyphs = view.layoutManager.glyphRange(forCharacterRange: row, actualCharacterRange: nil)
            var fragments = 0
            view.layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in fragments += 1 }
            XCTAssertEqual(fragments, 1, "a row wrapped")
            let style = try XCTUnwrap(view.textStorage.attribute(.paragraphStyle, at: row.location, effectiveRange: nil) as? NSParagraphStyle)
            // The colon-centred column keeps its colon alignment; "Notes" is left.
            XCTAssertEqual(style.tabStops.map(\.alignment), [.center, .left])
            XCTAssertEqual(style.tabStops[1].location, layout.columnStarts[2], accuracy: 0.01)
        }
        // Rules: a heavier one under the header, a hairline between the two body rows, none under
        // the last, no column lines; all across the table's own width.
        let grid = try XCTUnwrap(view.state.tableGridView)
        XCTAssertTrue(grid === view.subviews.first, "the rules sit behind the text")
        var headerSegments = 0
        grid.headerLayer.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { headerSegments += 1 } }
        var rowSegments = 0
        grid.shapeLayer.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { rowSegments += 1 } }
        XCTAssertEqual(headerSegments, 1)
        XCTAssertEqual(rowSegments, 1)
        XCTAssertEqual(grid.headerLayer.path?.boundingBox.width ?? 0, layout.naturalWidth, accuracy: 0.5)
        XCTAssertTrue(view.tableBoxes.isEmpty, "a table that fits has no box")
        XCTAssertEqual((view.layoutManager as? ReadLayoutManager)?.hiddenCharacterRanges, [], "and is drawn in place")
    }

    /// A table wider than the column: the rows stay in the main text and a sideways box over
    /// their rect shows the same rows, row for row, hidden from VoiceOver.
    func testAWideTableGetsABoxThatLinesUpRowForRow() async throws {
        let headers = (1...8).map { "Heading \($0)" }
        let text = "Intro\n\n| " + headers.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: headers.count)
            + "\n| " + headers.map { "a value for \($0)" }.joined(separator: " | ") + " |\n\nAfter\n"
        let document = await preparedDocument(text: text)
        let view = readView(for: document)
        view.layoutOverlays()
        let box = try XCTUnwrap(view.tableBoxes.first)
        XCTAssertTrue(box.accessibilityElementsHidden)
        XCTAssertTrue(box.isScrollEnabled)
        XCTAssertGreaterThan(box.contentSize.width, box.bounds.width, "the box scrolls sideways")
        XCTAssertEqual(box.contentSize.height, box.bounds.height, "never vertically")
        var rows: [NSRange] = []
        view.textStorage.enumerateAttribute(.markdownTableRow, in: NSRange(location: 0, length: view.textStorage.length)) { value, range, _ in
            if value != nil { rows.append(range) }
        }
        let main = (view.textStorage.string as NSString).substring(with: NSUnionRange(rows[0], rows[rows.count - 1]))
        XCTAssertEqual(box.tableView.text + "\n", main, "the box shows the main text's rows")
        let boxString = box.tableView.text as NSString
        var boxRowStart = 0
        for row in rows {
            let mainGlyph = view.layoutManager.glyphIndexForCharacter(at: row.location)
            let mainTop = view.layoutManager.lineFragmentUsedRect(forGlyphAt: mainGlyph, effectiveRange: nil).minY + view.textContainerInset.top
            let boxGlyph = box.tableView.layoutManager.glyphIndexForCharacter(at: boxRowStart)
            let boxTop = box.tableView.layoutManager.lineFragmentUsedRect(forGlyphAt: boxGlyph, effectiveRange: nil).minY
                + box.tableView.textContainerInset.top + box.frame.minY
            XCTAssertEqual(mainTop, boxTop, accuracy: 0.5, "row at \(row.location) is not lined up")
            boxRowStart = NSMaxRange(boxString.paragraphRange(for: NSRange(location: boxRowStart, length: 0)))
        }
        // Only the box shows the rows: the main text keeps them (same characters, for VoiceOver,
        // selection and Copy) but draws them clear, so nothing runs on past the box.
        let layoutManager = try XCTUnwrap(view.layoutManager as? ReadLayoutManager)
        let hidden = try XCTUnwrap(layoutManager.hiddenCharacterRanges.first)
        XCTAssertEqual(layoutManager.hiddenCharacterRanges.count, 1)
        XCTAssertEqual(hidden.location, rows[0].location)
        XCTAssertGreaterThanOrEqual(NSMaxRange(hidden), NSMaxRange(rows[rows.count - 1]))
        XCTAssertFalse((view.textStorage.string as NSString).substring(with: hidden).contains("Intro"))
        XCTAssertFalse((view.textStorage.string as NSString).substring(with: hidden).contains("After"))
    }

    /// Line focus draws only in Read: a wash above and below one whole line, a tap on a line
    /// moves it into the band, and Preview's lower pane draws nothing.
    func testLineFocusWashesAllButWholeLinesInReadOnly() async throws {
        let text = (0..<60).map { "Line \($0) of the document." }.joined(separator: "\n\n")
        let view = LineformReadView.make()
        host(view)
        var profile = ReadingProfile.original
        profile.lineFocus = .one
        view.apply(text: text, profile: profile, documentDirectory: nil)
        view.layoutIfNeeded()
        view.updateLineFocus()
        XCTAssertNil(view.state.lineFocusOverlay, "Preview's pane draws no band")

        view.isReadMode = true
        view.layoutOverlays()
        let overlay = try XCTUnwrap(view.state.lineFocusOverlay)
        XCTAssertFalse(overlay.isHidden)
        XCTAssertEqual(overlay.washRects.count, 2)
        let first = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: 0, layoutManager: view.layoutManager))
        XCTAssertEqual(overlay.washRects[1].minY - overlay.washRects[0].maxY, first.height, accuracy: 0.5, "one whole line")
        XCTAssertGreaterThan(view.textContainerInset.bottom, LineformReadView.verticalInset, "room for the last line")

        // A tap on a lower line puts that line in the band.
        let target = (text as NSString).range(of: "Line 6 ").location
        let line = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: target, layoutManager: view.layoutManager))
        let point = CGPoint(x: view.textContainerInset.left + 20, y: line.midY + view.textContainerInset.top)
        XCTAssertTrue(view.lineFocusTapApplies(at: point))
        view.moveTappedLineIntoFocus(at: point)
        try await Task.sleep(for: .milliseconds(600)) // it slides unless Reduce Motion
        let bandTop = view.contentOffset.y + view.adjustedContentInset.top + view.lineFocusBandOffset
        XCTAssertEqual(bandTop, line.minY + view.textContainerInset.top, accuracy: 0.5)
    }

    /// With Line focus on, a note that starts with empty lines rests at its top (the drag snap
    /// leaves it there), and a jump to a heading puts the heading in the band, not above it.
    func testLineFocusRestsAtTheTopAndAJumpLandsInTheBand() async throws {
        // Bold markup before the target, so source and rendered offsets drift by many lines.
        let body = (0..<60).map { "**Line \($0)** of the [document](https://example.com)." }.joined(separator: "\n\n")
        let text = "\n\n" + body + "\n\n## Late heading\n\nAfter the heading."
        let view = LineformReadView.make()
        host(view)
        var profile = ReadingProfile.original
        profile.lineFocus = .three
        view.apply(text: text, profile: profile, documentDirectory: nil)
        view.isReadMode = true
        view.layoutIfNeeded()

        let top = -view.adjustedContentInset.top
        view.contentOffset.y = top
        let snapped = try XCTUnwrap(view.snappedLineFocusOffset(forTarget: top))
        XCTAssertEqual(snapped, top, accuracy: 0.5, "resting at the top stays at the top")

        let heading = (text as NSString).range(of: "Late heading").location
        view.scrollSourceLocationToTop(heading, intoLineFocus: true)
        view.layoutIfNeeded()
        let rendered = try XCTUnwrap(view.textStorage.string.range(of: "Late heading").map {
            NSRange($0, in: view.textStorage.string).location
        })
        let line = try XCTUnwrap(ReadLineFragments.fragment(atCharacter: rendered, layoutManager: view.layoutManager))
        let bandTop = view.contentOffset.y + view.adjustedContentInset.top + view.lineFocusBandOffset
        XCTAssertEqual(bandTop, line.minY + view.textContainerInset.top, accuracy: 0.5, "the heading is in the band")
    }

    func testTheSpokenWordIsHighlightedInReadOnlyAndADragStopsFollowing() throws {
        let text = "The cat sat.\n\nThe cat ran."
        let view = LineformReadView.make()
        host(view)
        var profile = ReadingProfile.original
        profile.wordHighlightEnabled = true
        view.apply(text: text, profile: profile, documentDirectory: nil)
        view.layoutIfNeeded()
        let fake = PhoneFakeSpeechSynthesizer()
        let controller = SpeechController(synthesizer: fake)
        view.connectSpeech(controller)
        let map = SpeechTextExtractor.mapped(from: text)
        controller.startSpeaking(map, documentText: text)

        let spoken = map.text as NSString
        let secondCat = spoken.range(of: "cat", options: [], range: NSRange(location: 6, length: spoken.length - 6))
        fake.speakWord(spoken.range(of: "cat"))
        view.updateSpokenWord()
        XCTAssertNil(view.spokenWordRange, "Preview's pane draws no highlight")

        view.isReadMode = true
        fake.speakWord(spoken.range(of: "cat"))
        view.updateSpokenWord()
        fake.speakWord(secondCat)
        view.updateSpokenWord()
        let shown = try XCTUnwrap(view.spokenWordRange)
        let rendered = view.textStorage.string as NSString
        XCTAssertEqual(rendered.substring(with: shown), "cat")
        XCTAssertGreaterThan(shown.location, rendered.range(of: "ran").location - 6, "the second cat, in order")
        XCTAssertFalse(view.textStorage.string.isEmpty)
        XCTAssertNil(view.textStorage.attribute(.backgroundColor, at: shown.location, effectiveRange: nil), "never a text attribute")

        // A drag the reader starts stops following; the Read Aloud pill resumes it.
        XCTAssertTrue(controller.isFollowing)
        view.scrollViewWillBeginDragging(view)
        XCTAssertFalse(controller.isFollowing)
        controller.resumeFollowing()
        XCTAssertTrue(controller.isFollowing)

        view.apply(text: text + " Edited.", profile: profile, documentDirectory: nil)
        fake.speakWord(secondCat)
        view.updateSpokenWord()
        XCTAssertNil(view.spokenWordRange, "stale text stops highlighting")
    }

    func testHorizontalRuleLaysOutInReadView() async throws {
        let document = await preparedDocument(text: "a\n\n---\n\nb")
        let view = readView(for: document)
        XCTAssertNil(view.textLayoutManager, "TextKit 1: the rule attachment draws there")
        view.layoutManager.ensureLayout(for: view.textContainer)
        var ruleRange: NSRange?
        view.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: view.textStorage.length)) { value, range, stop in
            if value is HorizontalRuleAttachment {
                ruleRange = range
                stop.pointee = true
            }
        }
        let range = try XCTUnwrap(ruleRange, "the rule is rendered")
        let glyphs = view.layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let rect = view.layoutManager.boundingRect(forGlyphRange: glyphs, in: view.textContainer)
        XCTAssertGreaterThan(view.textContainer.size.width, 100, "laid out at the column width")
        XCTAssertGreaterThan(rect.width, 0, "the rule has a width")
        XCTAssertGreaterThan(rect.height, 0, "the rule has a height")
        XCTAssertLessThanOrEqual(rect.maxX, view.textContainer.size.width + 0.5)
    }

    func testLongTableCellLaysOutAtNarrowWidth() {
        let longCell = String(repeating: "a long table cell that never stops ", count: 60)
        let text = "| Key | Value |\n|---|---|\n| one | \(longCell) |\n| two | short |\n"
        let rendered = MarkdownPreviewRenderer().render(
            text,
            profile: .original,
            columnWidth: 320,
            mermaidProvider: DisabledMermaidImageProvider(),
            mathProvider: DisabledMathImageProvider(),
            diagramLog: NullDiagramFailureLog(),
            appVersion: "0",
            displayMetrics: RenderDisplayMetrics(scale: 3, visibleViewportHeight: 852)
        )
        for width in [CGFloat(1), 320] {
            let storage = NSTextStorage(attributedString: rendered)
            let layoutManager = NSLayoutManager()
            let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
            storage.addLayoutManager(layoutManager)
            layoutManager.addTextContainer(container)
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container)
            XCTAssertGreaterThan(layoutManager.numberOfGlyphs, 0, "width \(width)")
            XCTAssertTrue(used.height.isFinite && used.height > 0, "width \(width) lays out")
            XCTAssertEqual(layoutManager.firstUnlaidCharacterIndex(), storage.length, "width \(width) lays out every character")
            // Every row is one line (clipped, never wrapped), so a scroll box lines up with it.
            storage.enumerateAttribute(.markdownTableRow, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard value != nil else { return }
                var fragments = 0
                layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)) { _, _, _, _, _ in fragments += 1 }
                XCTAssertEqual(fragments, 1, "width \(width): a row wrapped")
            }
        }
        XCTAssertTrue(rendered.string.contains(longCell.trimmingCharacters(in: .whitespaces)), "the long cell's words are all in the text")
    }

    // MARK: - Position

    func testScrollRequestWaitsForSizeAndTopIsReported() async throws {
        let paragraphs = (0..<60).map { "Line \($0) with a little text." }
        let text = paragraphs.joined(separator: "\n\n")
        let document = await preparedDocument(text: text)
        let target = (text as NSString).range(of: "Line 30 ").location

        let view = LineformReadView.make()
        var reported: [Int] = []
        configure(view, for: document, onVisibleTop: { reported.append($0) })
        // Asked before the view has a window or a size: it waits.
        view.scrollSourceLocationToTop(target)
        host(view)
        view.layoutIfNeeded()
        XCTAssertEqual(view.sourceLocationAtTopOfViewport().map { ($0 - target) < 40 && $0 >= target - 2 }, true,
                       "applied once the view was sized")

        // The top is reported 0.08 s after scrolling stops.
        reported.removeAll()
        view.contentOffset.y += 200
        view.delegate?.scrollViewDidScroll?(view)
        XCTAssertTrue(reported.isEmpty, "not at once")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(reported, [try XCTUnwrap(view.sourceLocationAtTopOfViewport())])
    }

    // MARK: - Construction and the screen

    func testFactoryPathHasEveryDefault() {
        let view = LineformReadView(usingTextLayoutManager: false)
        XCTAssertNil(view.textLayoutManager, "TextKit 1, like the Mac's Read view")
        XCTAssertNil(view.renderedSourceText)
        XCTAssertNil(view.lastRenderMetrics)
        XCTAssertNil(view.undoManagerProvider)
        XCTAssertNil(view.onFirstRender)
        XCTAssertTrue(view.overlayButtons.isEmpty)
        XCTAssertNil(view.onVisibleTopSourceLocationChanged)

        let made = LineformReadView.make()
        XCTAssertNil(made.textLayoutManager, "made: TextKit 1 too")
        XCTAssertTrue(made.layoutManager is ReadLayoutManager)
        XCTAssertFalse(made.isEditable)
        XCTAssertTrue(made.isSelectable)
        XCTAssertEqual(made.textContainerInset.top, LineformTextView.pageTopInset, "the editor's top, so the text never moves between modes")
        XCTAssertEqual(made.backgroundColor, Theme.theme(for: .original).backgroundColor)
    }

    func testDocumentScreenShowsReadView() async throws {
        let document = await preparedDocument(text: "# Title\n\n- [ ] task\n")
        let suite = "ReadViewTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingProfileStore(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: DocumentScreen(document: document, profileStore: store, initialMode: .read))
        window.isHidden = false
        self.window = window
        var readView: LineformReadView?
        let deadline = Date().addingTimeInterval(5)
        while readView?.renderedSourceText == nil, Date() < deadline {
            window.layoutIfNeeded()
            readView = Self.find(LineformReadView.self, in: window)
            try await Task.sleep(for: .milliseconds(50))
        }
        let view = try XCTUnwrap(readView)
        // The editor stays under the Read view (Write keeps its undo history), covered and out of
        // reach of touch and VoiceOver.
        let editor = try XCTUnwrap(Self.find(LineformTextView.self, in: window))
        XCTAssertEqual(view.convert(view.bounds, to: window), editor.convert(editor.bounds, to: window),
                       "Read covers the whole page")
        XCTAssertFalse(editor.isFirstResponder)
        XCTAssertEqual(view.renderedSourceText, document.text)
        let range = try XCTUnwrap(checkboxRanges(in: view).first)
        let rect = try XCTUnwrap(view.checkboxGlyphRect(forSourceRange: range))
        view.activateCheckbox(at: CGPoint(x: rect.midX, y: rect.midY))
        XCTAssertEqual(document.text, "# Title\n\n- [x] task\n", "the screen's toggle goes through the document")
    }

    // MARK: - Helpers

    private func preparedDocument(text: String) async -> OpenDocument {
        let folder = self.folder!
        let document = OpenDocument(folderProvider: { folder }, ubiquitousItems: ReadTestUbiquitousItems())
        await document.prepare()
        document.edit(text)
        await document.flush()
        return document
    }

    /// A Read view in a portrait-sized window, wired to `document` the way `DocumentScreen` wires it.
    private func readView(
        for document: OpenDocument,
        editor: LineformTextView? = nil,
        onImageReconnect: @escaping (NSRange, String?) -> Void = { _, _ in }
    ) -> LineformReadView {
        let view = LineformReadView.make()
        host(view)
        configure(view, for: document, editor: editor, onImageReconnect: onImageReconnect)
        view.layoutIfNeeded()
        return view
    }

    private func configure(
        _ view: LineformReadView,
        for document: OpenDocument,
        editor: LineformTextView? = nil,
        onImageReconnect: @escaping (NSRange, String?) -> Void = { _, _ in },
        onVisibleTop: ((Int) -> Void)? = nil
    ) {
        ReadViewRepresentable(
            text: document.text,
            profile: .original,
            documentDirectory: document.documentDirectory,
            onCheckboxToggle: { range, renderedFrom in document.toggleCheckbox(at: range, renderedFrom: renderedFrom) },
            onImageReconnect: onImageReconnect,
            onVisibleTopSourceLocationChanged: onVisibleTop,
            undoManager: { [weak editor] in editor?.undoManager }
        ).configure(view)
    }

    /// The editor `DocumentScreen` keeps mounted under Read, wired to `document` the same way: it
    /// applies the Read edits, with its own undo. Hidden behind the Read view.
    private var editorCoordinators: [MarkdownEditor.Coordinator] = []

    private func attachedEditor(for document: OpenDocument) -> LineformTextView {
        let editor = LineformTextView.make()
        let coordinator = editorRepresentable(for: document).makeCoordinator()
        editorCoordinators.append(coordinator)
        editor.setDocumentText(document.text)
        editor.delegate = coordinator
        syncEditor(editor, to: document)
        host(editor)
        editor.isHidden = true
        return editor
    }

    private func syncEditor(_ editor: LineformTextView, to document: OpenDocument) {
        editorRepresentable(for: document).configure(editor)
    }

    private func editorRepresentable(for document: OpenDocument) -> MarkdownEditor {
        MarkdownEditor(
            text: Binding(get: { document.text }, set: { document.edit($0) }),
            profile: .original,
            imageHost: nil,
            readEditDocument: document
        )
    }

    private func host(_ view: UIView) {
        let window = self.window ?? {
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            window.rootViewController = UIViewController()
            window.isHidden = false
            self.window = window
            return window
        }()
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 700)
        window.rootViewController?.view.addSubview(view)
        view.layoutIfNeeded()
    }

    private func blockAttachments(in view: LineformReadView) -> [BlockRenderedAttachment] {
        var found: [BlockRenderedAttachment] = []
        view.textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: view.textStorage.length)) { value, _, _ in
            if let attachment = value as? BlockRenderedAttachment { found.append(attachment) }
        }
        return found
    }

    private func checkboxRanges(in view: LineformReadView) -> [NSRange] {
        var ranges: [NSRange] = []
        view.textStorage.enumerateAttribute(.checkboxSourceRange, in: NSRange(location: 0, length: view.textStorage.length)) { value, _, _ in
            if let value = value as? NSValue { ranges.append(value.rangeValue) }
        }
        return ranges
    }

    private static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = find(type, in: subview) { return match }
        }
        return nil
    }

    private static func pngData(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }.pngData() ?? Data()
    }
}

/// Every file is local and current; real iCloud is never asked.
private struct ReadTestUbiquitousItems: UbiquitousItemAccessing {
    func downloadState(_ url: URL) -> UbiquitousDownloadState { .current }
    func startDownloading(_ url: URL) throws {}
}
