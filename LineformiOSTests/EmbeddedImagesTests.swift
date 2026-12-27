import LineformCore
import SwiftUI
import UIKit
import XCTest
@testable import LineformiOS

/// Pictures in the iPhone editor and Read (spec 2026-11-30-embedded-images-design.md): the base64
/// fold (glyphs hidden, one line tall, the text untouched), the caret jumping over it, Delete
/// removing the whole picture in one undo step, Embed in Note / Save as File and Link as one undo
/// step (refused when the line changed), and Read drawing an embedded picture. Every test writes
/// into its own temporary folder.
@MainActor
final class EmbeddedImagesTests: XCTestCase {
    private var folder: URL!
    private var window: UIWindow?

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("embedded-images-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        window?.isHidden = true
        window = nil
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - The fold

    func testFoldHidesThePayloadAndTheLineIsOneLineTall() throws {
        let payload = Self.base64PNG(width: 120, height: 90)
        XCTAssertGreaterThan(payload.count, 300, "a payload that would wrap over several lines")
        let text = "Intro\n\n![][image1]\n\n[image1]: data:image/png;base64,\(payload)\n"
        let textView = makeEditor(text: text)

        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first)
        XCTAssertEqual(textView.embeddedImageFolds.folds.count, 1)
        XCTAssertEqual(textView.text, text, "the text storage keeps every character")

        let layoutManager = textView.layoutManager
        layoutManager.ensureLayout(for: textView.textContainer)
        let first = layoutManager.glyphIndexForCharacter(at: fold.foldRange.location)
        XCTAssertEqual(layoutManager.propertyForGlyph(at: first), .controlCharacter, "the chip's one glyph")
        let inside = layoutManager.glyphIndexForCharacter(at: fold.foldRange.location + 10)
        XCTAssertEqual(layoutManager.propertyForGlyph(at: inside), .null, "the payload draws nothing")
        let lastPayload = layoutManager.glyphIndexForCharacter(at: NSMaxRange(fold.foldRange) - 1)
        XCTAssertEqual(layoutManager.propertyForGlyph(at: lastPayload), .null, "through its last character")

        func fragments(_ range: NSRange) -> [CGRect] {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rects: [CGRect] = []
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in rects.append(rect) }
            return rects
        }
        let ns = text as NSString
        let definitionLine = ns.lineRange(for: NSRange(location: fold.foldRange.location, length: 0))
        let definition = fragments(NSRange(location: definitionLine.location, length: definitionLine.length - 1))
        let intro = fragments(NSRange(location: 0, length: 5))
        XCTAssertEqual(definition.count, 1, "the definition line is ONE line")
        XCTAssertEqual(try XCTUnwrap(definition.first).height, try XCTUnwrap(intro.first).height, accuracy: 0.5,
                       "as tall as an ordinary line")

        // The chip is drawn for the visible line.
        textView.layoutIfNeeded()
        let chips = try XCTUnwrap(textView.state.embeddedChipsView).drawnChips
        XCTAssertEqual(chips.map(\.text), [fold.chipText(fallbackName: "Image")])
    }

    func testAnEditThatMakesADefinitionFoldsItsUneditedPayload() throws {
        let payload = Self.base64PNG(width: 60, height: 60)
        let text = "[image1: data:image/png;base64,\(payload)\n\nAfter\n"
        let textView = makeEditor(text: text)
        // Not a definition yet: the broken line's long run is only a loose fold.
        XCTAssertEqual(textView.embeddedImageFolds.folds.map(\.kind), [.loose], "not a definition yet")
        textView.layoutManager.ensureLayout(for: textView.textContainer)

        // Typing `]` makes the line a definition: its payload, which the edit did not touch, folds.
        textView.selectedRange = NSRange(location: 7, length: 0)
        textView.insertText("]")
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first)
        XCTAssertEqual(fold.kind, .definition)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let inside = textView.layoutManager.glyphIndexForCharacter(at: fold.foldRange.location + 40)
        XCTAssertEqual(textView.layoutManager.propertyForGlyph(at: inside), .null, "the untouched payload was folded too")
        let lastPayload = textView.layoutManager.glyphIndexForCharacter(at: NSMaxRange(fold.foldRange) - 1)
        XCTAssertEqual(textView.layoutManager.propertyForGlyph(at: lastPayload), .null)

        // An edit on another line shifts the fold without rescanning.
        textView.selectedRange = NSRange(location: 0, length: 0)
        textView.insertText("Hi\n")
        XCTAssertEqual(textView.embeddedImageFolds.folds.first?.foldRange.location, fold.foldRange.location + 3)
    }

    /// Styled Write: an empty line (`\n` or `\r\n`) is laid out at half a body line, by the
    /// same layout hook that keeps a picture on one row; body lines keep their full height.
    /// Write's front matter folds to one gray line; the caret entering opens it, leaving folds it.
    /// Layout only: the text, undo and typing elsewhere are untouched (CRLF and BOM included).
    func testFrontMatterFoldsToOneLineAndOpensForTheCaret() throws {
        for text in [
            "---\ndate: 2026-12-20\nauthor: Sample Writer\ntags: [harbour, survey]\n---\n# Harbour survey\n\nBody\n",
            "\u{FEFF}---\r\ntitle: T\r\ntags: [a]\r\n---\r\n# 見出し\r\n本文\r\n",
        ] {
            let textView = makeEditor(text: text)
            let layoutManager = textView.layoutManager
            let ns = textView.textStorage.string as NSString
            func lineHeight(at character: Int) -> CGFloat {
                layoutManager.ensureLayout(for: textView.textContainer)
                return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil).height
            }
            let block = try XCTUnwrap(textView.frontMatterFold.block)
            XCTAssertNotNil(textView.frontMatterFold.folded, "opens folded")
            XCTAssertGreaterThanOrEqual(textView.selectedRange.location, NSMaxRange(block), "the caret starts after the block")
            let secondLine = ns.range(of: "\n").location + 1
            func top(at character: Int) -> CGFloat {
                layoutManager.ensureLayout(for: textView.textContainer)
                return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil).minY
            }
            let firstLine = lineHeight(at: block.location)
            XCTAssertGreaterThan(firstLine, 10, "its first line shows the summary")
            XCTAssertEqual(top(at: NSMaxRange(block)), firstLine, accuracy: 1, "the block takes one line: the next line sits right under it")
            XCTAssertTrue(textView.frontMatterFold.summary.contains("harbour") || textView.frontMatterFold.summary == "T"
                          || textView.frontMatterFold.summary.contains("a"))

            textView.selectedRange = NSRange(location: secondLine, length: 0)
            textView.updateFrontMatterFoldForSelection()
            XCTAssertNil(textView.frontMatterFold.folded, "the caret inside opens it")
            XCTAssertGreaterThan(top(at: NSMaxRange(block)), firstLine * 3, "every line shows")

            textView.selectedRange = NSRange(location: ns.length, length: 0)
            textView.updateFrontMatterFoldForSelection()
            XCTAssertNotNil(textView.frontMatterFold.folded, "leaving folds it again")
            textView.insertText("x")
            XCTAssertEqual(textView.textStorage.string, text + "x", "layout only, never the text")
            XCTAssertNotNil(textView.frontMatterFold.folded)
        }
    }

    func testEmptyLinesAreHalfHeight() throws {
        let textView = makeEditor(text: "First line\n\nSecond line\r\n\r\nThird\n")
        let layoutManager = textView.layoutManager
        layoutManager.ensureLayout(for: textView.textContainer)
        let ns = textView.textStorage.string as NSString
        func height(at character: Int) -> CGFloat {
            layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: character), effectiveRange: nil).height
        }
        let half = MarkdownWriteLayout.emptyLineHeight(profile: .original)
        let body = height(at: 0)
        XCTAssertGreaterThan(body, half * 1.5)
        XCTAssertEqual(height(at: ns.range(of: "\n\n").location + 1), half, accuracy: 0.5, "\\n empty line")
        XCTAssertEqual(height(at: ns.range(of: "\r\n\r\n").location + 2), half, accuracy: 0.5, "\\r\\n empty line")
        XCTAssertEqual(height(at: ns.range(of: "Second").location), body, accuracy: 0.5)
        XCTAssertEqual(height(at: ns.range(of: "Third").location), body, accuracy: 0.5)
    }

    func testBlockSpacingWidensEmptyLinesInWrite() throws {
        let textView = makeEditor(text: "First\n\nSecond\n")
        let layoutManager = textView.layoutManager
        func emptyHeight() -> CGFloat {
            layoutManager.ensureLayout(for: textView.textContainer)
            return layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: 6), effectiveRange: nil).height
        }
        let atDefault = emptyHeight()
        XCTAssertEqual(atDefault, MarkdownWriteLayout.emptyLineHeight(profile: .original), accuracy: 0.5, "the approved half line at the default")
        // Every notch of the slider moves the gap, bottom to top, at a small and the default size.
        for fontSize in [12.0, ReadingProfile.original.fontSize] {
        var sized = ReadingProfile.original
        sized.fontSize = fontSize
        textView.profile = sized
        layoutManager.ensureLayout(for: textView.textContainer)
        let body = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height
        var previous: CGFloat = 0
        for spacing in stride(from: 0.0, through: 24.0, by: 1.0) {
            var changed = sized
            changed.paragraphSpacing = spacing
            textView.profile = changed
            let height = emptyHeight()
            XCTAssertGreaterThan(height, previous, "Block Spacing \(spacing) moves the gap")
            XCTAssertGreaterThanOrEqual(height, body / 3 - 1, "a caret you can still see at \(spacing)")
            XCTAssertLessThanOrEqual(height, body + 0.5, "never taller than a line at \(spacing)")
            previous = height
        }
        }
        XCTAssertEqual(textView.textStorage.string, "First\n\nSecond\n", "layout only, never the text")
    }

    /// Every page setting the panel offers changes what Write shows (owner, 2026-12-27: Block
    /// Spacing did nothing in Write). Line Focus and the read-aloud highlight are Read only.
    func testEveryPageSettingChangesWrite() throws {
        let text = "# Title\n\nA paragraph long enough to wrap across the column at least once on a phone screen, so width and spacing both show.\n\nSecond paragraph.\n"
        let textView = makeEditor(text: text)
        func signature() -> String {
            let layoutManager = textView.layoutManager
            layoutManager.ensureLayout(for: textView.textContainer)
            var parts = ["\(textView.textContainerInset)", "\(textView.textContainer.size.width)"]
            for index in [0, 10, 40, 120, textView.textStorage.length - 3] {
                let glyph = layoutManager.glyphIndexForCharacter(at: index)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                parts.append("\(fragment) \(layoutManager.location(forGlyphAt: glyph))")
            }
            parts.append("\(String(describing: textView.textStorage.attribute(.foregroundColor, at: 12, effectiveRange: nil)))")
            parts.append("\(String(describing: textView.backgroundColor))")
            return parts.joined(separator: " | ")
        }
        let settings: [(String, (inout ReadingProfile) -> Void)] = [
            ("Font", { $0.fontID = $0.fontID == .newYork ? .sfPro : .newYork }),
            ("Font Size", { $0.fontSize += 3 }),
            ("Line Height", { $0.lineHeightMultiple += 0.3 }),
            ("Block Spacing", { $0.paragraphSpacing += 10 }),
            ("Letter Spacing", { $0.letterSpacing += 1 }),
            ("Column Width", { $0.columnWidth = 300 }),
            ("Theme", { $0.themeID = $0.themeID == .night ? .paper : .night }),
        ]
        for (name, change) in settings {
            let base = ReadingProfile.original
            textView.profile = base
            let before = signature()
            var changed = base
            change(&changed)
            textView.profile = changed
            XCTAssertNotEqual(signature(), before, "\(name) changes nothing in Write")
            XCTAssertEqual(textView.textStorage.string, text, "\(name) never touches the text")
        }
    }

    func testAHugePayloadLaysOutQuicklyAndTypingStaysLineLocal() throws {
        // About 6 MB of base64: a minute of layout when every character had its own null glyph.
        let payload = String(repeating: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg", count: 60_000)
        let text = "Type here.\n\n![][big]\n\nAfter.\n\n[big]: data:image/png;base64,\(payload)\n"
        let start = Date()
        let textView = makeEditor(text: text)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        // Opening shapes the payload's paragraph once (CoreText, about 4 s of this in the simulator);
        // before the chunked layout it took over a minute.
        XCTAssertLessThan(Date().timeIntervalSince(start), 10, "opening and laying out stays bounded")
        XCTAssertEqual(textView.embeddedImageFolds.folds.count, 1)

        let typing = Date()
        for character in "abcdefghij" {
            textView.selectedRange = NSRange(location: 4, length: 0)
            textView.insertText(String(character))
            textView.layoutIfNeeded()
        }
        XCTAssertLessThan(Date().timeIntervalSince(typing), 1, "ten keystrokes elsewhere never rescan or re-lay the payload")
        // Right under the picture's line: Write's per-edit heading check reads near the caret,
        // never the 6 MB line above it.
        let under = Date()
        for character in "klmnopqrst" {
            textView.selectedRange = NSRange(location: textView.textStorage.length, length: 0)
            textView.insertText(String(character))
            textView.layoutIfNeeded()
        }
        XCTAssertLessThan(Date().timeIntervalSince(under), 1, "ten keystrokes under the picture's line")
        textView.selectedRange = NSRange(location: textView.textStorage.length - 10, length: 10)
        textView.insertText("")
        XCTAssertEqual(textView.embeddedImageFolds.folds.first?.foldRange.length, (("data:image/png;base64," + payload) as NSString).length)

        // Still ONE line tall: every fragment of the definition line is on the chip's row, and
        // the caret after the fold sits right after the chip on that row.
        let layoutManager = textView.layoutManager
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first).foldRange
        let ns = textView.textStorage.string as NSString
        let line = ns.lineRange(for: NSRange(location: fold.location, length: 0))
        var rows = Set<CGFloat>()
        var heights = Set<CGFloat>()
        layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)) { rect, _, _, _, _ in
            rows.insert(rect.minY); heights.insert(rect.height)
        }
        XCTAssertEqual(rows.count, 1, "the definition line is one row")
        let introHeight = layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).height
        XCTAssertEqual(try XCTUnwrap(heights.first), introHeight, accuracy: 0.5)
        let chip = layoutManager.boundingRect(forGlyphRange: NSRange(location: layoutManager.glyphIndexForCharacter(at: fold.location), length: 1), in: textView.textContainer)
        let caret = textView.caretRect(for: try XCTUnwrap(textView.position(from: textView.beginningOfDocument, offset: NSMaxRange(fold))))
        XCTAssertEqual(caret.minX - textView.textContainerInset.left, chip.maxX, accuracy: 2, "the caret after the fold is beside the chip")
        XCTAssertEqual(caret.midY - textView.textContainerInset.top, chip.midY, accuracy: 4)
        let after = NSMaxRange(line) < ns.length
            ? layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: NSMaxRange(line)), effectiveRange: nil)
            : layoutManager.extraLineFragmentRect
        XCTAssertEqual(after.minY, try XCTUnwrap(rows.first) + introHeight, accuracy: 0.5, "the next line follows right under it")

        // Drawing skips the hidden glyphs (it would walk millions of them on every redraw).
        let manager = try XCTUnwrap(layoutManager as? EmbeddedFoldLayoutManager)
        let all = NSRange(location: 0, length: manager.numberOfGlyphs)
        let parts = manager.visibleParts(of: all)
        let chipGlyph = manager.glyphIndexForCharacter(at: fold.location)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts.first.map(NSMaxRange), chipGlyph + 1, "drawn through the chip")
        XCTAssertEqual(parts.last?.location, manager.glyphIndexForCharacter(at: NSMaxRange(fold)), "and again after the payload")
    }

    /// Where a character's glyph is drawn, in text-container coordinates.
    private func glyphPoint(at character: Int, in textView: LineformTextView) -> CGPoint {
        let manager = textView.layoutManager
        let glyph = manager.glyphIndexForCharacter(at: character)
        let fragment = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let location = manager.location(forGlyphAt: glyph)
        return CGPoint(x: fragment.minX + location.x, y: fragment.minY)
    }

    private func chipRect(of fold: NSRange, in textView: LineformTextView) -> CGRect {
        let manager = textView.layoutManager
        let glyph = manager.glyphIndexForCharacter(at: fold.location)
        return manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textView.textContainer)
    }

    private static let bigPayload = String(repeating: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg", count: 60_000)

    func testABigDefinitionKeepsTheCaretBesideTheChipAndTheNextLineAtTheMargin() throws {
        let text = "![][big]\n\n[big]: data:image/png;base64,\(Self.bigPayload)\nNext line\n"
        let textView = makeEditor(text: text)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first).foldRange
        XCTAssertGreaterThan(fold.length, EmbeddedImageFoldLayout.payloadChunk)
        let chip = chipRect(of: fold, in: textView)

        // The caret right after the fold is at the chip's edge, on the chip's row.
        let caret = textView.caretRect(for: try XCTUnwrap(textView.position(from: textView.beginningOfDocument, offset: NSMaxRange(fold))))
        XCTAssertEqual(caret.minX - textView.textContainerInset.left, chip.maxX, accuracy: 2)
        XCTAssertEqual(caret.midY - textView.textContainerInset.top, chip.midY, accuracy: 4)

        // The next line starts at the margin, on its own row right below.
        let next = (text as NSString).range(of: "Next line").location
        let point = glyphPoint(at: next, in: textView)
        XCTAssertEqual(point.x, textView.textContainer.lineFragmentPadding, accuracy: 0.5, "the next line starts at x = 0")
        let row = textView.layoutManager.lineFragmentRect(forGlyphAt: textView.layoutManager.glyphIndexForCharacter(at: fold.location), effectiveRange: nil)
        XCTAssertEqual(point.y, row.maxY, accuracy: 0.5, "its own row, right under the chip's")
    }

    func testABigInlinePictureKeepsTheRestOfTheLineBesideTheChip() throws {
        let text = "![chart](data:image/png;base64,\(Self.bigPayload)) here.\nNext\n"
        let textView = makeEditor(text: text)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first).foldRange
        XCTAssertGreaterThan(fold.length, EmbeddedImageFoldLayout.payloadChunk)
        let chip = chipRect(of: fold, in: textView)
        let row = textView.layoutManager.lineFragmentRect(forGlyphAt: textView.layoutManager.glyphIndexForCharacter(at: fold.location), effectiveRange: nil)

        // ")" sits right after the chip, " here." right after that, all on the chip's row.
        let paren = glyphPoint(at: NSMaxRange(fold), in: textView)
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: NSMaxRange(fold), length: 1)), ")")
        XCTAssertEqual(paren.x, chip.maxX, accuracy: 0.5, "the ) is right after the chip")
        XCTAssertEqual(paren.y, row.minY, accuracy: 0.5)
        let here = glyphPoint(at: NSMaxRange(fold) + 2, in: textView)
        XCTAssertGreaterThan(here.x, paren.x)
        XCTAssertLessThan(here.x, chip.maxX + 30, "\" here.\" follows the )")
        XCTAssertEqual(here.y, row.minY, accuracy: 0.5)
        let next = glyphPoint(at: (text as NSString).range(of: "Next").location, in: textView)
        XCTAssertEqual(next.x, textView.textContainer.lineFragmentPadding, accuracy: 0.5)
        XCTAssertEqual(next.y, row.maxY, accuracy: 0.5)
    }

    // MARK: - The caret

    func testCaretJumpsOverTheChip() throws {
        let text = "![][image1]\n\n[image1]: data:image/png;base64,\(Self.base64PNG(width: 8, height: 8))\nEnd"
        let textView = makeEditor(text: text)
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first).foldRange

        // → from just before the chip lands just after it.
        select(NSRange(location: fold.location, length: 0), in: textView)
        select(NSRange(location: fold.location + 1, length: 0), in: textView)
        XCTAssertEqual(textView.selectedRange, NSRange(location: NSMaxRange(fold), length: 0))
        // ← from just after it lands just before it.
        select(NSRange(location: NSMaxRange(fold) - 1, length: 0), in: textView)
        XCTAssertEqual(textView.selectedRange, NSRange(location: fold.location, length: 0))
        // A selection that ends inside it takes it whole.
        select(NSRange(location: 2, length: fold.location + 3 - 2), in: textView)
        XCTAssertEqual(textView.selectedRange, NSRange(location: 2, length: NSMaxRange(fold) - 2))
        // A selection that starts inside it starts before it.
        select(NSRange(location: fold.location + 4, length: NSMaxRange(fold) - fold.location - 4 + 2), in: textView)
        XCTAssertEqual(textView.selectedRange.location, fold.location)
    }

    func testBackspaceAndDeleteRemoveTheWholePictureInOneUndoStep() throws {
        let definition = "[image1]: data:image/png;base64,\(Self.base64PNG(width: 8, height: 8))"
        let text = "![][image1]\n\n\(definition)\nEnd"
        let textView = makeEditor(text: text)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.removeAllActions()
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first)

        // Backspace with the caret just after the chip.
        select(NSRange(location: NSMaxRange(fold.foldRange), length: 0), in: textView)
        textView.deleteBackward()
        XCTAssertEqual(textView.text, "![][image1]\n\nEnd", "the whole definition line, its line ending too")
        XCTAssertTrue(textView.embeddedImageFolds.folds.isEmpty)
        undoManager.undo()
        XCTAssertEqual(textView.text, text, "one undo step brings it back")
        XCTAssertFalse(undoManager.canUndo)

        // Delete (forward) with the caret just before the chip: the delegate is asked about the
        // first payload character.
        let restored = try XCTUnwrap(textView.embeddedImageFolds.folds.first)
        let delegate = try XCTUnwrap(textView.delegate)
        let allowed = delegate.textView?(textView, shouldChangeTextIn: NSRange(location: restored.foldRange.location, length: 1), replacementText: "")
        XCTAssertEqual(allowed, false)
        XCTAssertEqual(textView.text, "![][image1]\n\nEnd")
        undoManager.undo()
        XCTAssertEqual(textView.text, text)

        // Typing can never land inside the payload.
        let typed = delegate.textView?(textView, shouldChangeTextIn: NSRange(location: restored.foldRange.location + 5, length: 0), replacementText: "x")
        XCTAssertEqual(typed, false)
        XCTAssertEqual(textView.text, text)
    }

    func testInlinePictureDeletesWhole() throws {
        let markup = "![chart](data:image/png;base64,\(Self.base64PNG(width: 8, height: 8)))"
        let text = "Revenue:\n\n\(markup)\n"
        let textView = makeEditor(text: text)
        let fold = try XCTUnwrap(textView.embeddedImageFolds.folds.first)
        XCTAssertEqual(fold.kind, .inline)
        select(NSRange(location: NSMaxRange(fold.foldRange), length: 0), in: textView)
        textView.deleteBackward()
        XCTAssertEqual(textView.text, "Revenue:\n\n\n")
    }

    // MARK: - Embed in Note / Save as File and Link

    func testEmbedInNoteIsOneUndoStepAndKeepsTheFile() async throws {
        let png = Self.pngData(width: 20, height: 10)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("images"), withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("images/pic.png")
        try png.write(to: file)
        let text = "Trip\n\n![ridge](images/pic.png)\n\nAfter\n"
        let document = await preparedDocument(text: text)
        let textView = makeEditor(text: text, host: document)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.removeAllActions()

        let picture = try XCTUnwrap(textView.embeddedPicture(at: 8))
        XCTAssertEqual(picture.state, .linked(path: "images/pic.png"))
        let choice = try XCTUnwrap(textView.embeddedImageChoice(for: picture))
        XCTAssertTrue(choice.title.hasPrefix("Embed in Note"))
        XCTAssertEqual(choice.menuTitle, "Embed in Note", "the menu title never carries the size: it wrapped")

        textView.embedPictureInNote(picture)
        await textView.state.embeddedImageTask?.value
        let embedded = textView.text ?? ""
        XCTAssertTrue(embedded.hasPrefix("Trip\n\n![ridge](data:image/png;base64,"), embedded.prefix(60).description)
        XCTAssertTrue(embedded.hasSuffix(")\n\nAfter\n"))
        XCTAssertEqual(document.text, embedded, "the edit reached the document")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the original file is never deleted")
        XCTAssertEqual(textView.embeddedImageFolds.folds.count, 1, "Write shows it folded at once")
        XCTAssertNotNil(textView.embedSize(for: file), "the size estimate is cached")

        undoManager.undo()
        XCTAssertEqual(textView.text, text, "one undo step")
        XCTAssertFalse(undoManager.canUndo)
    }

    func testPictureEditIsRefusedWhenTheLineChanged() throws {
        let text = "![a](images/a.png)\n"
        let textView = makeEditor(text: text)
        let picture = try XCTUnwrap(textView.embeddedPicture(at: 0))
        select(NSRange(location: 2, length: 0), in: textView)
        textView.insertText("b")
        let applied = textView.applyPictureEdits(for: picture) { fresh, ns in
            ImageEmbedding.embedEdits(for: fresh, dataURI: "data:image/png;base64,AAAA", in: ns)
        }
        XCTAssertFalse(applied)
        XCTAssertEqual(textView.text, "![ba](images/a.png)\n")
    }

    func testSaveAsFileAndLinkWritesIntoImagesAndIsOneUndoStep() async throws {
        let png = Self.pngData(width: 6, height: 6)
        let text = "Dash\n\n![][image1]\n\n[image1]: data:image/png;base64,\(png.base64EncodedString())\n"
        let document = await preparedDocument(text: text)
        let textView = makeEditor(text: text, host: document)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.removeAllActions()

        let picture = try XCTUnwrap(textView.embeddedPicture(at: 7))
        XCTAssertEqual(textView.embeddedImageChoice(for: picture)?.title, "Save as File and Link")
        textView.savePictureAsFileAndLink(picture)
        await textView.state.embeddedImageTask?.value

        let written = folder.appendingPathComponent("images/image1.png")
        XCTAssertEqual(try Data(contentsOf: written), png, "the embedded bytes, as they were")
        XCTAssertEqual(textView.text, "Dash\n\n![](images/image1.png)\n\n", "the definition line and its line ending go")
        XCTAssertEqual(document.text, textView.text)

        undoManager.undo()
        XCTAssertEqual(textView.text, text, "one undo step")
        XCTAssertFalse(FileManager.default.fileExists(atPath: written.path), "Undo takes the written file away")

        undoManager.redo()
        XCTAssertEqual(textView.text, "Dash\n\n![](images/image1.png)\n\n")
        XCTAssertEqual(try Data(contentsOf: written), png, "Redo puts it back")
    }

    func testConvertToLinkedImagesIsOneUndoStepWithItsFiles() async throws {
        let png = Self.pngData(width: 6, height: 6).base64EncodedString()
        let text = "Dash\n\n![][a]\n\n![b](data:image/png;base64,\(png))\n\n[a]: data:image/png;base64,\(png)\n"
        let document = await preparedDocument(text: text)
        let textView = makeEditor(text: text, host: document)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.removeAllActions()

        textView.convertAllEmbeddedImagesToLinked()
        await textView.state.embeddedImageTask?.value
        XCTAssertFalse(textView.text.contains("base64"))
        let images = folder.appendingPathComponent("images")
        let files = try FileManager.default.contentsOfDirectory(atPath: images.path).sorted()
        XCTAssertEqual(files.count, 2)

        undoManager.undo()
        XCTAssertEqual(textView.text, text, "one undo puts every picture back")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []
        XCTAssertTrue(left.isEmpty, "and takes the files away: \(left)")

        undoManager.redo()
        XCTAssertFalse(textView.text.contains("base64"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: images.path).sorted(), files)
    }

    func testEditMenuAndAccessibilityOfferTheChoice() throws {
        let text = "![x](data:image/png;base64,\(Self.base64PNG(width: 4, height: 4)))\n\nWords\n"
        let textView = makeEditor(text: text)
        let elements = MarkdownEditor.Coordinator.leadingMenuElements(for: textView, range: NSRange(location: 0, length: 0))
        XCTAssertEqual(elements.compactMap { ($0 as? UIAction)?.title }, ["Save as File and Link"])
        let none = MarkdownEditor.Coordinator.leadingMenuElements(for: textView, range: NSRange(location: (text as NSString).length - 2, length: 0))
        XCTAssertTrue(none.isEmpty, "not on a prose line")
        select(NSRange(location: 0, length: 0), in: textView)
        XCTAssertTrue(textView.accessibilityCustomActions?.contains { $0.name == "Save as File and Link" } ?? false)
    }

    // MARK: - Read

    func testReadRendersAnEmbeddedPicture() async throws {
        let text = "Dash\n\n![][image1]\n\n[image1]: data:image/png;base64,\(Self.base64PNG(width: 40, height: 20))\n"
        let view = LineformReadView.make()
        host(view)
        view.apply(text: text, profile: .original, documentDirectory: nil)
        XCTAssertEqual(blockAttachments(in: view).count, 1, "a small picture decodes during the render")
        XCTAssertFalse(view.textStorage.string.contains("base64"), "the definition line is not drawn")
        XCTAssertFalse(view.overlayButtons.contains { $0.kind == .reconnect }, "no pill in Read")
    }

    func testReadRendersABigEmbeddedPictureOnceDecoded() async throws {
        let payload = Self.noisePNG(side: 760).base64EncodedString()
        XCTAssertGreaterThan(payload.utf16.count, EmbeddedImageProvider.inlineDecodeLimit, "decoded in the background")
        let text = "![big](data:image/png;base64,\(payload))\n\nEnd\n"
        let view = LineformReadView.make()
        host(view)
        view.apply(text: text, profile: .original, documentDirectory: nil)
        XCTAssertTrue(blockAttachments(in: view).isEmpty, "the placeholder while it decodes")
        let deadline = Date().addingTimeInterval(15)
        while blockAttachments(in: view).isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(blockAttachments(in: view).count, 1, "re-rendered once the decode landed")
    }

    // MARK: - Helpers

    private func makeEditor(text: String, host: (any ImageInsertionHost)? = nil) -> LineformTextView {
        let binding: Binding<String>
        if let document = host as? OpenDocument {
            binding = Binding(get: { document.text }, set: { document.edit($0) })
        } else {
            var stored = text
            binding = Binding(get: { stored }, set: { stored = $0 })
        }
        let editor = MarkdownEditor(text: binding, profile: .original, imageHost: host)
        let coordinator = editor.makeCoordinator()
        let textView = LineformTextView.make(profile: .original)
        textView.frame = CGRect(x: 0, y: 0, width: 393, height: 700)
        self.host(textView)
        textView.setDocumentText(text)
        textView.delegate = coordinator
        textView.imageInsertionHost = host
        objc_setAssociatedObject(textView, &Self.coordinatorKey, coordinator, .OBJC_ASSOCIATION_RETAIN)
        textView.layoutIfNeeded()
        return textView
    }

    private static var coordinatorKey: UInt8 = 0

    /// Sets the selection as UIKit does and lets the delegate see it.
    private func select(_ range: NSRange, in textView: LineformTextView) {
        textView.selectedRange = range
        textView.snapSelectionOutOfEmbeddedFolds()
    }

    private func preparedDocument(text: String) async -> OpenDocument {
        let folder = self.folder!
        let document = OpenDocument(folderProvider: { folder }, ubiquitousItems: EmbeddedTestUbiquitousItems())
        await document.prepare()
        document.edit(text)
        await document.flush()
        return document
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

    private static func pngData(width: CGFloat, height: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
        }
    }

    private static func base64PNG(width: CGFloat, height: CGFloat) -> String {
        pngData(width: width, height: height).base64EncodedString()
    }

    /// A PNG of random pixels (does not compress): big enough to decode in the background.
    private static func noisePNG(side: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<bytes.count { bytes[i] = UInt8.random(in: 0...255, using: &generator) }
        for i in stride(from: 3, to: bytes.count, by: 4) { bytes[i] = 255 }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        return UIImage(cgImage: image).pngData()!
    }
}

/// Every file is local and current; real iCloud is never asked.
private struct EmbeddedTestUbiquitousItems: UbiquitousItemAccessing {
    func downloadState(_ url: URL) -> UbiquitousDownloadState { .current }
    func startDownloading(_ url: URL) throws {}
}
