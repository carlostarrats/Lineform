import XCTest
import AppKit
@testable import Lineform
@testable import LineformCore

/// Embedded pictures in Write and Read (spec 2026-11-30-embedded-images-design.md), without a
/// window (default test plan: no NSWindow).
@MainActor
final class LineformTextViewEmbeddedImageTests: XCTestCase {
    private final class UndoManagerVendor: NSObject, NSTextViewDelegate {
        let manager: UndoManager
        override init() {
            manager = UndoManager()
            manager.groupsByEvent = false
            super.init()
        }
        func undoManager(for view: NSTextView) -> UndoManager? { manager }
    }

    /// A real PNG, `width` × `height`, as base64.
    private static func pngBase64(width: Int = 400, height: Int = 300) -> String {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        // Noise, so the PNG is big enough to wrap over many lines unfolded.
        let bytes = rep.bitmapData!
        var seed: UInt32 = 7
        for i in 0..<(rep.bytesPerRow * height) {
            seed = seed &* 1_103_515_245 &+ 12345
            bytes[i] = (i % 4 == 3) ? 255 : UInt8(truncatingIfNeeded: seed >> 16)
        }
        return rep.representation(using: .png, properties: [:])!.base64EncodedString()
    }

    private static let smallPNG = pngBase64(width: 40, height: 30)

    private func makeTextView(_ text: String, width: CGFloat = 600) -> LineformTextView {
        let textView = LineformTextView()
        textView.frame = NSRect(x: 0, y: 0, width: width, height: 800)
        textView.string = text
        return textView
    }

    private func fold(in textView: LineformTextView) throws -> EmbeddedImageFold {
        try XCTUnwrap(textView.embeddedImageFoldLayout?.index.folds.first)
    }

    // MARK: - Fold

    func testDefinitionPayloadIsFoldedToOneLine() throws {
        let payload = Self.pngBase64()
        XCTAssertGreaterThan(payload.count, 50_000, "the fixture must be a wall of letters unfolded")
        let definition = "[image1]: data:image/png;base64,\(payload)"
        let text = "Intro\n\n![][image1]\n\n\(definition)\n"
        let textView = makeTextView(text)
        let fold = try fold(in: textView)
        XCTAssertEqual(fold.kind, .definition)
        XCTAssertEqual(textView.string, text, "folding never changes the text")

        let line = (text as NSString).range(of: definition)
        textView.layoutManager!.ensureLayout(for: textView.textContainer!)
        XCTAssertEqual(lineFragmentRowCount(of: line, in: textView), 1, "the definition line is one line tall")

        // The payload's glyphs are hidden: the first is the chip's (whitespace) control glyph; a
        // big payload's others are zero-width control glyphs cut by hidden line breaks, never drawn.
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let firstGlyph = layoutManager.glyphIndexForCharacter(at: fold.foldRange.location)
        XCTAssertEqual(layoutManager.propertyForGlyph(at: firstGlyph), .controlCharacter)
        XCTAssertGreaterThan(fold.foldRange.length, EmbeddedImageFoldLayout.payloadChunk)
        XCTAssertEqual(layoutManager.propertyForGlyph(at: firstGlyph + 10), .controlCharacter)
        let manager = try XCTUnwrap(layoutManager as? LineformEditorLayoutManager)
        let all = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
        let drawn = manager.visibleParts(of: all).reduce(0) { $0 + $1.length }
        XCTAssertEqual(drawn, all.length - (fold.foldRange.length - 1), "drawing skips the hidden glyphs")
        // The text after the payload continues on the chip's row, after the chip.
        let chipRow = layoutManager.lineFragmentRect(forGlyphAt: firstGlyph, effectiveRange: nil)
        let afterGlyph = layoutManager.glyphIndexForCharacter(at: NSMaxRange(fold.foldRange))
        let afterRow = layoutManager.lineFragmentRect(forGlyphAt: afterGlyph, effectiveRange: nil)
        XCTAssertEqual(afterRow.minY, chipRow.minY)
        let chipBox = layoutManager.boundingRect(forGlyphRange: NSRange(location: firstGlyph, length: 1), in: textView.textContainer!)
        let afterLocation = afterRow.minX + layoutManager.location(forGlyphAt: afterGlyph).x
        XCTAssertEqual(layoutManager.location(forGlyphAt: firstGlyph + 1).x, layoutManager.location(forGlyphAt: firstGlyph + 2).x,
                       "hidden glyphs take no room")
        XCTAssertEqual(afterLocation, chipBox.maxX, accuracy: 0.5,
                       "the text after the payload starts where the chip's box ends (row \(afterRow), box \(chipBox))")
        // An inline picture: the text after it sits right after the chip, on the same row.
        let inline = makeTextView("See ![chart](data:image/png;base64,\(payload)) here.\n")
        let inlineFold = try XCTUnwrap(inline.embeddedImageFoldLayout?.index.folds.first)
        let inlineManager = inline.layoutManager!
        inlineManager.ensureLayout(for: inline.textContainer!)
        let inlineChip = inlineManager.glyphIndexForCharacter(at: inlineFold.foldRange.location)
        let inlineBox = inlineManager.boundingRect(forGlyphRange: NSRange(location: inlineChip, length: 1), in: inline.textContainer!)
        let paren = inlineManager.glyphIndexForCharacter(at: NSMaxRange(inlineFold.foldRange))
        let parenBox = inlineManager.boundingRect(forGlyphRange: NSRange(location: paren, length: 1), in: inline.textContainer!)
        XCTAssertEqual(parenBox.minY, inlineBox.minY)
        XCTAssertEqual(parenBox.minX, inlineBox.maxX, accuracy: 0.5, "\")\" follows the chip")
        // A small payload keeps null glyphs on one fragment.
        let small = makeTextView("[s]: data:image/png;base64,\(Self.smallPNG)\n")
        let smallFold = try XCTUnwrap(small.embeddedImageFoldLayout?.index.folds.first)
        if smallFold.foldRange.length <= EmbeddedImageFoldLayout.payloadChunk {
            let g = small.layoutManager!.glyphIndexForCharacter(at: smallFold.foldRange.location)
            XCTAssertEqual(small.layoutManager!.propertyForGlyph(at: g + 1), .null)
        }
        // The chip has a real width on the page.
        let chip = try XCTUnwrap(textView.chipRect(for: fold))
        XCTAssertGreaterThan(chip.width, 40)
    }

    func testFoldFollowsEditsLineLocally() throws {
        let definition = "[pic]: data:image/png;base64,\(Self.smallPNG)"
        let textView = makeTextView("Hello\n\(definition)\n")
        let before = try fold(in: textView).foldRange
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.insertText("Well, ", replacementRange: NSRange(location: 0, length: 0))
        let after = try fold(in: textView).foldRange
        XCTAssertEqual(after.location, before.location + 6, "a fold after the edit shifts")
        XCTAssertEqual(after.length, before.length)
        XCTAssertEqual(textView.embeddedImageFoldLayout?.index, EmbeddedImageFoldIndex(text: textView.string as NSString),
                       "the incremental index matches a rescan")
    }

    func testChangedFoldRangesReportsOnlyFoldsThatChanged() {
        typealias Key = EmbeddedImageFoldLayout.FoldKey
        let a = Key(range: NSRange(location: 10, length: 100), chip: "a")
        let b = Key(range: NSRange(location: 300, length: 50), chip: "b")
        // Typing 3 characters at 200 shifts b; nothing changed.
        let shifted = Key(range: NSRange(location: 303, length: 50), chip: "b")
        XCTAssertEqual(EmbeddedImageFoldLayout.changedFoldRanges(
            old: [a, b], new: [a, shifted], editedRange: NSRange(location: 200, length: 3), changeInLength: 3, textLength: 1000
        ), [])
        // A new fold appears.
        let c = Key(range: NSRange(location: 500, length: 20), chip: "c")
        XCTAssertEqual(EmbeddedImageFoldLayout.changedFoldRanges(
            old: [a], new: [a, c], editedRange: NSRange(location: 490, length: 1), changeInLength: 1, textLength: 1000
        ), [c.range])
    }

    // MARK: - Caret

    func testCaretSnapsOutOfTheFold() throws {
        let definition = "[pic]: data:image/png;base64,\(Self.smallPNG)"
        let textView = makeTextView("A\n\(definition)\nB")
        let fold = try fold(in: textView)
        let start = fold.foldRange.location
        let end = NSMaxRange(fold.foldRange)

        // Moving right from before the chip jumps over it.
        textView.setSelectedRange(NSRange(location: start, length: 0))
        textView.setSelectedRange(NSRange(location: start + 1, length: 0))
        XCTAssertEqual(textView.selectedRange().location, end)
        // Moving left from after it jumps back.
        textView.setSelectedRange(NSRange(location: end - 1, length: 0))
        XCTAssertEqual(textView.selectedRange().location, start)
        // A selection ending inside takes the whole chip.
        textView.setSelectedRange(NSRange(location: 0, length: start + 5))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: end))
        // A selection starting inside takes the whole chip too.
        textView.setSelectedRange(NSRange(location: start + 5, length: end + 1 - (start + 5)))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: start, length: end + 1 - start))
    }

    // MARK: - Front matter

    /// Write folds the front matter to one line (layout only): a note opens folded with the caret
    /// after it; the writer's caret entering opens it, leaving folds it; typing, undo and the
    /// text (CRLF, BOM) are untouched.
    func testFrontMatterFoldsToOneLineAndOpensForTheWritersCaret() throws {
        let text = "\u{FEFF}---\r\ndate: 2026-12-20\r\nauthor: Sample Writer\r\ntags: [harbour, survey]\r\n---\r\n# 見出し\r\n本文\r\n"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let block = try XCTUnwrap(textView.frontMatterFold.block)
        func top(_ character: Int) -> CGFloat {
            layoutManager.ensureLayout(for: textView.textContainer!)
            return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil).minY
        }
        func lineHeight(_ character: Int) -> CGFloat {
            layoutManager.ensureLayout(for: textView.textContainer!)
            return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil).height
        }

        // A selection the app sets inside the folded block moves past it.
        textView.performAsAppSelection { textView.setSelectedRange(NSRange(location: 0, length: 0)) }
        XCTAssertEqual(textView.selectedRange().location, NSMaxRange(block))
        XCTAssertNotNil(textView.frontMatterFold.folded)
        XCTAssertEqual(textView.frontMatterFold.summary, "Dec 20, 2026 · Sample Writer · harbour, survey")
        let firstLine = lineHeight(0)
        XCTAssertGreaterThan(firstLine, 10)
        XCTAssertEqual(top(NSMaxRange(block)), firstLine, accuracy: 1, "the block takes one line")

        let second = (text as NSString).range(of: "date").location
        textView.setSelectedRange(NSRange(location: second, length: 0))
        XCTAssertNil(textView.frontMatterFold.folded, "the caret inside opens it")
        XCTAssertEqual(textView.selectedRange().location, (text as NSString).range(of: "survey]").location + 7,
                       "the caret lands at the end of the last key line")
        XCTAssertGreaterThan(top(NSMaxRange(block)), firstLine * 3)

        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        XCTAssertNotNil(textView.frontMatterFold.folded, "leaving folds it")
        vendor.manager.beginUndoGrouping()
        textView.insertText("x", replacementRange: textView.selectedRange())
        vendor.manager.endUndoGrouping()
        XCTAssertEqual(textView.string, text + "x", "layout only, never the text")
        vendor.manager.undo()
        XCTAssertEqual(textView.string, text)
        XCTAssertNotNil(textView.frontMatterFold.folded)
    }

    func testEditInsideThePayloadIsRefused() throws {
        let definition = "[pic]: data:image/png;base64,\(Self.smallPNG)"
        let text = "A\n\(definition)\nB"
        let textView = makeTextView(text)
        let fold = try fold(in: textView)
        XCTAssertFalse(textView.shouldChangeText(in: NSRange(location: fold.foldRange.location + 4, length: 0), replacementString: "x"))
        XCTAssertFalse(textView.shouldChangeText(in: NSRange(location: 0, length: fold.foldRange.location + 4), replacementString: ""))
        XCTAssertTrue(textView.shouldChangeText(in: NSRange(location: 0, length: 1), replacementString: "Z"))
    }

    // MARK: - Delete

    func testBackspaceAfterTheChipRemovesTheWholeDefinitionInOneUndo() throws {
        let definition = "[pic]: data:image/png;base64,\(Self.smallPNG)"
        let text = "A\r\n\(definition)\r\nB"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        let fold = try fold(in: textView)
        textView.setSelectedRange(NSRange(location: NSMaxRange(fold.foldRange), length: 0))
        textView.deleteBackward(nil)
        XCTAssertEqual(textView.string, "A\r\nB", "the whole line and its CRLF go")
        XCTAssertEqual(textView.embeddedImageFoldLayout?.index.folds.count, 0)

        vendor.manager.undo()
        XCTAssertEqual(textView.string, text, "one ⌘Z brings it back")
        XCTAssertFalse(vendor.manager.canUndo)
        XCTAssertEqual(textView.embeddedImageFoldLayout?.index.folds.count, 1)
    }

    func testForwardDeleteBeforeAnInlineChipRemovesTheWholeImage() throws {
        let image = "![chart](data:image/png;base64,\(Self.smallPNG))"
        let text = "See \(image) here"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        let fold = try fold(in: textView)
        XCTAssertEqual(fold.kind, .inline)
        textView.setSelectedRange(NSRange(location: fold.foldRange.location, length: 0))
        textView.deleteForward(nil)
        XCTAssertEqual(textView.string, "See  here")
        vendor.manager.undo()
        XCTAssertEqual(textView.string, text)
    }

    // MARK: - Embed / Save as File and Link

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("EmbeddedImageTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 10) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func testSaveAsFileAndLinkIsOneUndoStep() throws {
        let directory = try temporaryDirectory()
        let text = "Top\n\n![][image1]\n\n[image1]: data:image/png;base64,\(Self.smallPNG)\n"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        textView.imageInsertionDocumentDirectory = directory
        let location = (text as NSString).range(of: "![][image1]").location
        XCTAssertNotNil(textView.pillPicture(at: location))

        textView.savePictureAsFileAndLink(at: location)
        waitUntil { textView.string != text }
        XCTAssertEqual(textView.string, "Top\n\n![](images/image1.png)\n\n")
        let written = directory.appendingPathComponent("images/image1.png")
        XCTAssertEqual(try Data(contentsOf: written), Data(base64Encoded: Self.smallPNG))

        vendor.manager.undo()
        XCTAssertEqual(textView.string, text, "one ⌘Z undoes the whole rewrite")
        XCTAssertFalse(vendor.manager.canUndo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: written.path), "Undo takes the written file away")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("images").path), "and the images folder it made")

        vendor.manager.redo()
        XCTAssertEqual(textView.string, "Top\n\n![](images/image1.png)\n\n")
        XCTAssertEqual(try Data(contentsOf: written), Data(base64Encoded: Self.smallPNG), "Redo puts it back")
    }

    func testConvertToLinkedImagesIsOneUndoStepWithItsFiles() throws {
        let directory = try temporaryDirectory()
        let text = "Top\n\n![][a]\n\n![b](data:image/png;base64,\(Self.smallPNG))\n\n[a]: data:image/png;base64,\(Self.smallPNG)\n"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        textView.imageInsertionDocumentDirectory = directory
        XCTAssertTrue(textView.hasEmbeddedImagesToLink)

        textView.convertAllEmbeddedImagesToLinked()
        waitUntil { textView.string != text }
        XCTAssertFalse(textView.string.contains("base64"))
        let images = directory.appendingPathComponent("images")
        let files = try FileManager.default.contentsOfDirectory(atPath: images.path).sorted()
        XCTAssertEqual(files.count, 2)

        vendor.manager.undo()
        XCTAssertEqual(textView.string, text, "one ⌘Z puts every picture back")
        XCTAssertFalse(vendor.manager.canUndo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: images.path), "and takes the files and folder away")

        vendor.manager.redo()
        XCTAssertFalse(textView.string.contains("base64"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: images.path).sorted(), files)
    }

    func testEmbedInNoteIsOneUndoStepAndKeepsTheFile() throws {
        let directory = try temporaryDirectory()
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("images"), withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("images/ridge.png")
        try XCTUnwrap(Data(base64Encoded: Self.smallPNG)).write(to: file)
        let text = "Hi\n![ridge](images/ridge.png)\n"
        let vendor = UndoManagerVendor()
        let textView = makeTextView(text)
        textView.delegate = vendor
        textView.imageInsertionDocumentDirectory = directory

        textView.embedPictureInNote(at: 4)
        waitUntil { textView.string != text }
        XCTAssertTrue(textView.string.hasPrefix("Hi\n![ridge](data:image/png;base64,"))
        XCTAssertTrue(textView.string.hasSuffix(")\n"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the original file is never deleted")
        XCTAssertEqual(textView.embeddedImageFoldLayout?.index.folds.count, 1, "Write shows the chip at once")

        vendor.manager.undo()
        XCTAssertEqual(textView.string, text)
        XCTAssertFalse(vendor.manager.canUndo)
    }

    func testEmbedIsRefusedWhenTheLineChanged() throws {
        let directory = try temporaryDirectory()
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("images"), withIntermediateDirectories: true)
        try XCTUnwrap(Data(base64Encoded: Self.smallPNG)).write(to: directory.appendingPathComponent("images/ridge.png"))
        let text = "Hi\n![ridge](images/ridge.png)\n"
        let textView = makeTextView(text)
        textView.imageInsertionDocumentDirectory = directory

        textView.embedPictureInNote(at: 4)
        // The writer edits the picture line before the background encode lands.
        textView.insertText("x", replacementRange: NSRange(location: 5, length: 0))
        let edited = textView.string
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        XCTAssertEqual(textView.string, edited, "a stale embed never lands")
    }

    // MARK: - Read

    // MARK: - Performance

    /// A ~6 MB embedded picture must not make TextKit 1 layout quadratic: opening (first layout
    /// and a draw of the first screen) under 10 s, and 10 keystrokes on another line under 1 s.
    func testSixMegabytePictureOpensAndTypesQuickly() throws {
        // Base64-looking payload: the fold only reads the data URI's head and length.
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
        var bytes = [UInt8](repeating: 0, count: 6_000_000)
        var seed: UInt32 = 11
        for i in bytes.indices {
            seed = seed &* 1_103_515_245 &+ 12345
            bytes[i] = alphabet[Int(seed >> 16) & 63]
        }
        let payload = String(decoding: bytes, as: UTF8.self)
        let text = "# Notes\n\nType here\n\n![][image1]\n\n[image1]: data:image/png;base64,\(payload)\n\nAfter the picture.\n"

        let snapshot = { (view: LineformTextView) in
            let rect = NSRect(x: 0, y: 0, width: view.bounds.width, height: 800)
            guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
            view.cacheDisplay(in: rect, to: rep)
        }

        let openStart = Date()
        let textView = makeTextView(text)
        // As the editor opens a note: a full highlight. With no letter spacing (the page since
        // 2026-12-26) it is what gives the payload the kern that keeps typing beside it fast
        // (`MarkdownTokenStyler.hiddenPayloadAttributes`).
        textView.refreshMarkdownHighlighting()
        textView.layoutManager!.ensureLayout(for: textView.textContainer!)
        snapshot(textView)
        let open = Date().timeIntervalSince(openStart)

        let fold = try fold(in: textView)
        XCTAssertGreaterThan(fold.foldRange.length, 5_000_000)
        let line = (textView.string as NSString).range(of: "[image1]: data:image/png;base64,\(payload)")
        XCTAssertEqual(lineFragmentRowCount(of: line, in: textView), 1, "the definition line is one line tall")

        let typeAt = (textView.string as NSString).range(of: "Type here").location + 9
        let typeStart = Date()
        for i in 0..<10 {
            textView.setSelectedRange(NSRange(location: typeAt + i, length: 0))
            textView.insertText("x", replacementRange: NSRange(location: typeAt + i, length: 0))
            textView.layoutManager!.ensureLayout(for: textView.textContainer!)
            snapshot(textView)
        }
        let typing = Date().timeIntervalSince(typeStart)
        print("EMBED-PERF open \(String(format: "%.3f", open)) s, 10 keystrokes \(String(format: "%.3f", typing)) s")
        XCTAssertTrue(textView.string.contains("Type herexxxxxxxxxx"))
        XCTAssertLessThan(open, 10, "opening a 6 MB picture")
        XCTAssertLessThan(typing, 1, "10 keystrokes beside a 6 MB picture")
    }

    /// Distinct line rows (by y) the range's glyphs sit on.
    private func lineFragmentRowCount(of range: NSRange, in textView: LineformTextView) -> Int {
        let layoutManager = textView.layoutManager!
        let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rows = Set<CGFloat>()
        var index = glyphs.location
        while index < NSMaxRange(glyphs) {
            var fragment = NSRange()
            let rect = layoutManager.lineFragmentRect(forGlyphAt: index, effectiveRange: &fragment)
            rows.insert(rect.minY)
            index = NSMaxRange(fragment)
        }
        return rows.count
    }

    func testReadViewRendersAnEmbeddedPicture() throws {
        let text = "![][image1]\n\n[image1]: data:image/png;base64,\(Self.smallPNG)\n"
        let preview = MarkdownPreviewTextView()
        preview.apply(text: text, profile: .original)
        let storage = try XCTUnwrap(preview.textStorage)
        var images = 0
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if let attachment = value as? NSTextAttachment, attachment.image != nil { images += 1 }
        }
        XCTAssertEqual(images, 1, "the picture is drawn where ![][image1] sits")
        XCTAssertFalse(storage.string.contains("base64"), "the definition line is not drawn")
    }

}
