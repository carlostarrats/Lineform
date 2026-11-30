import AppKit
import LineformCore
import XCTest
@testable import Lineform

/// Mac Read tables: one tab-stop row per line that never wraps, a sideways scroll box over a
/// table wider than the column that shows exactly the main text's rows, row for row, and keeps
/// the cells in the main text for copy, Find and VoiceOver.
@MainActor
final class ReadTableLayoutTests: XCTestCase {
    private func makeReader(_ text: String, width: CGFloat = 700) -> (NSScrollView, MarkdownPreviewTextView) {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
        scrollView.hasVerticalScroller = true
        let textView = MarkdownPreviewTextView()
        textView.frame = NSRect(x: 0, y: 0, width: width, height: 600)
        scrollView.documentView = textView
        textView.apply(text: text, profile: .original)
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        return (scrollView, textView)
    }

    private func rowRanges(_ view: MarkdownPreviewTextView) -> [NSRange] {
        var rows: [NSRange] = []
        let storage = view.textStorage!
        storage.enumerateAttribute(.markdownTableRow, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if value != nil { rows.append(range) }
        }
        return rows
    }

    func testRowsNeverWrapAndANumberColumnIsRightAligned() throws {
        let text = "| Item | Count |\n|---|---|\n| apples | 3 |\n| pears | 1,200 |\n"
        let (_, view) = makeReader(text)
        let layoutManager = try XCTUnwrap(view.layoutManager)
        let rows = rowRanges(view)
        XCTAssertEqual(rows.count, 3)
        for row in rows {
            let glyphs = layoutManager.glyphRange(forCharacterRange: row, actualCharacterRange: nil)
            var fragments = 0
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in fragments += 1 }
            XCTAssertEqual(fragments, 1, "a row wrapped")
            let style = try XCTUnwrap(view.textStorage?.attribute(.paragraphStyle, at: row.location, effectiveRange: nil) as? NSParagraphStyle)
            XCTAssertEqual(style.tabStops.last?.alignment, .right, "the number column is right-aligned")
        }
        XCTAssertTrue(view.textStorage!.string.contains("apples\t3"), "cells stay in the main text")
        view.layoutTableBoxes()
        XCTAssertTrue(view.tableBoxesForTesting.isEmpty, "a table that fits has no box")
        // A colon alignment wins over the number rule.
        XCTAssertEqual(MarkdownTableNumbers.numberColumns(of: MarkdownTableParser.parse(
            header: "| a | b |", delimiter: "|---|:--|", body: ["| 1 | 2 |"])), [true, false])
        XCTAssertEqual(MarkdownTableNumbers.numberColumns(of: MarkdownTableParser.parse(
            header: "| a | b |", delimiter: "|---|---|", body: ["| 一 | — |", "| x | 4% |"])), [false, true])
    }

    func testAWideTableGetsABoxThatLinesUpRowForRow() throws {
        let wide = (1...14).map { "Column number \($0)" }
        let text = "Intro\n\n| " + wide.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: wide.count)
            + "\n| " + wide.map { "value for \($0)" }.joined(separator: " | ") + " |\n\nAfter\n"
        let (_, view) = makeReader(text)
        view.layoutTableBoxes()
        let box = try XCTUnwrap(view.tableBoxesForTesting.first)
        XCTAssertEqual(view.tableBoxesForTesting.count, 1)
        XCTAssertFalse(box.isAccessibilityElement())
        XCTAssertFalse((view.accessibilityChildren() ?? []).contains { $0 is ReadTableScrollBox })

        // The box shows the main text's rows, character for character.
        let rows = rowRanges(view)
        let main = (view.textStorage!.string as NSString).substring(with: NSUnionRange(rows.first!, rows.last!))
        XCTAssertEqual(box.tableView.string + "\n", main)
        XCTAssertGreaterThan(box.tableView.frame.width, box.contentView.bounds.width, "the box scrolls sideways")

        // Row for row: each row's baseline sits at the same height in the box as in the main text.
        let mainLM = try XCTUnwrap(view.layoutManager)
        let boxLM = try XCTUnwrap(box.tableView.layoutManager)
        let boxString = box.tableView.string as NSString
        var boxRowStart = 0
        for row in rows {
            let mainGlyph = mainLM.glyphIndexForCharacter(at: row.location)
            let mainTop = mainLM.lineFragmentUsedRect(forGlyphAt: mainGlyph, effectiveRange: nil).minY + view.textContainerOrigin.y
            let boxGlyph = boxLM.glyphIndexForCharacter(at: boxRowStart)
            let boxTop = boxLM.lineFragmentUsedRect(forGlyphAt: boxGlyph, effectiveRange: nil).minY
                + box.tableView.textContainerOrigin.y + box.frame.minY
            XCTAssertEqual(mainTop, boxTop, accuracy: 0.5, "row at \(row.location) is not lined up")
            boxRowStart = NSMaxRange(boxString.paragraphRange(for: NSRange(location: boxRowStart, length: 0)))
        }

        // Only the box shows the rows: the main text keeps them but draws them clear.
        let readLM = try XCTUnwrap(mainLM as? ReadLayoutManager)
        XCTAssertEqual(readLM.hiddenCharacterRanges.count, 1)
        let hidden = try XCTUnwrap(readLM.hiddenCharacterRanges.first)
        XCTAssertEqual(hidden.location, rows.first!.location)
        XCTAssertGreaterThanOrEqual(NSMaxRange(hidden), NSMaxRange(rows.last!))
        XCTAssertFalse((view.textStorage!.string as NSString).substring(with: hidden).contains("After"))

        // Narrow enough to fit: the box goes, and the rows draw in place.
        view.apply(text: "| a | b |\n|---|---|\n| 1 | 2 |\n", profile: .original)
        view.layoutTableBoxes()
        XCTAssertTrue(view.tableBoxesForTesting.isEmpty)
        XCTAssertEqual(readLM.hiddenCharacterRanges, [])
    }

    /// Paper: a table wider than the page column is scaled to fit, down to the floor; past it the
    /// cells wrap. Every cell's text is on the page either way.
    func testPaperScalesAWideTableThenWrapsBelowTheFloor() throws {
        func paper(_ text: String, column: CGFloat) -> NSAttributedString {
            MarkdownPreviewRenderer().render(
                text, profile: .original, columnWidth: column,
                mermaidProvider: DisabledMermaidImageProvider(), mathProvider: DisabledMathImageProvider(),
                diagramLog: NullDiagramFailureLog(), appVersion: "0", fitTablesToWidth: true, highlightsCode: false
            )
        }
        let cells = (1...6).map { "cell \($0) text" }
        let table = "| " + cells.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: cells.count) + "\n| " + cells.joined(separator: " | ") + " |"
        let base = CGFloat(ReadingProfile.original.fontSize) * MarkdownPreviewRenderer.tableTextScale
        for column: CGFloat in [2000, 500, 120] {
            let output = paper(table, column: column)
            for cell in cells { XCTAssertTrue(output.string.contains(cell), "\(cell) lost at \(column)") }
            let font = try XCTUnwrap(output.attribute(.font, at: (output.string as NSString).range(of: "cell 1").location, effectiveRange: nil) as? NSFont)
            let style = try XCTUnwrap(output.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)
            let block = try XCTUnwrap(style.textBlocks.first as? NSTextTableBlock)
            switch column {
            case 2000:
                XCTAssertEqual(font.pointSize, base, accuracy: 0.01, "a table that fits keeps its size")
            case 500:
                XCTAssertLessThan(font.pointSize, base)
                XCTAssertGreaterThanOrEqual(font.pointSize, base * 0.7 - 0.01)
                XCTAssertEqual(block.contentWidthValueType, .absoluteValueType, "scaled, not wrapped")
            default:
                XCTAssertEqual(font.pointSize, base * 0.7, accuracy: 0.05, "at the floor")
                XCTAssertEqual(block.contentWidthValueType, .percentageValueType, "below the floor the cells wrap")
            }
        }
    }
}
