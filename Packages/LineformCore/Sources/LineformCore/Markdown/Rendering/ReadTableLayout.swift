import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// On every run of an on-screen table row (Read and Preview, both apps): the table's
    /// `MarkdownTableLayout`, the one set of numbers its tab stops were placed with, so the Read
    /// views draw the rules and size the sideways scroll box from the same numbers.
    public static let markdownTableLayout = NSAttributedString.Key("lineform.markdownTableLayout")
}

/// One on-screen table's measured columns. Every row of the table carries the same instance.
public final class MarkdownTableLayout: NSObject {
    /// The table's width at its columns' natural widths (widest cell plus the gap), in points.
    public let naturalWidth: CGFloat
    /// Each column's leading x, from the row's leading edge.
    public let columnStarts: [CGFloat]
    /// Each column's widest cell, in points (laid-out glyph widths, never character counts).
    public let contentWidths: [CGFloat]
    /// Number of rows, the header included.
    public let rowCount: Int

    public init(naturalWidth: CGFloat, columnStarts: [CGFloat], contentWidths: [CGFloat], rowCount: Int) {
        self.naturalWidth = naturalWidth
        self.columnStarts = columnStarts
        self.contentWidths = contentWidths
        self.rowCount = rowCount
    }

    /// Wider than the reading column: shown in a sideways scroll box.
    public func isWide(forContainerWidth width: CGFloat) -> Bool {
        naturalWidth > width + 0.5
    }

    /// Its values, never its address, so an attribute dump (the render golden) is stable.
    override public var description: String {
        func f(_ v: CGFloat) -> String { String(format: "%.1f", Double(v)) }
        return "MarkdownTableLayout(width: \(f(naturalWidth)), starts: [\(columnStarts.map(f).joined(separator: ","))], "
            + "widths: [\(contentWidths.map(f).joined(separator: ","))], rows: \(rowCount))"
    }
}

/// Which columns are number columns: right-aligned with even-width digits. A column qualifies
/// only when every non-empty body cell is a number and its delimiter cell has no colon (a colon
/// alignment always wins). The header row is not checked. A lone dash cell ("—", "–", "-")
/// counts as empty.
public enum MarkdownTableNumbers {
    public static func numberColumns(of table: MarkdownTable) -> [Bool] {
        (0..<table.columnCount).map { column in
            if column < table.explicitAlignments.count, table.explicitAlignments[column] { return false }
            var sawNumber = false
            for row in table.rows {
                let cell = column < row.count ? row[column] : ""
                if cell.isEmpty || emptyLike.contains(cell) { continue }
                guard isNumber(cell) else { return false }
                sawNumber = true
            }
            return sawNumber
        }
    }

    /// An optional sign, an optional leading currency symbol, ASCII digits with grouping and
    /// decimal marks, then an optional `%` or trailing currency symbol. CJK numerals and
    /// full-width digits are not numbers for this rule.
    public static func isNumber(_ cell: String) -> Bool {
        let ns = cell as NSString
        return numberRegex.firstMatch(in: cell, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static let emptyLike: Set<String> = ["—", "–", "-"]

    private static let numberRegex = try! NSRegularExpression(
        pattern: #"^[+\-−]?\p{Sc}?\s?[+\-−]?[0-9]+(?:[.,'  ][0-9]+)*(?:%|\s?\p{Sc})?$"#
    )
}

/// Where an on-screen table's rows and rules are, from a layout manager that laid them out. The
/// Mac and iPhone Read views and their sideways scroll boxes all draw from this, so the rules are
/// placed one way everywhere. Only tables touching `window` are measured; positions come from
/// laid-out line fragments (the caller has extended layout through the window), never estimates.
public struct ReadTableGeometry {
    public struct Table {
        /// The rows' characters, the last row's newline included.
        public var characterRange: NSRange
        public var layout: MarkdownTableLayout
        /// The rows' rect in text-container coordinates: from the first row's line fragment top
        /// to the last one's bottom, `layout.naturalWidth` wide from the container's leading edge.
        public var frame: CGRect
        /// The rule under the header (heavier), in container coordinates; nil for a header-only table
        /// that has no line below it.
        public var headerRuleY: CGFloat?
        /// The hairlines between body rows; none under the last row.
        public var rowRuleYs: [CGFloat]
    }

    /// The heavier header rule's width and the hairline's, in points.
    public static let headerRuleWidth: CGFloat = 1.5
    public static let rowRuleWidth: CGFloat = 1

    public static func tables(
        in window: NSRange?,
        textStorage: NSTextStorage,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer
    ) -> [Table] {
        guard textStorage.length > 0 else { return [] }
        let searched = window.map { NSIntersectionRange($0, NSRange(location: 0, length: textStorage.length)) }
            ?? NSRange(location: 0, length: textStorage.length)
        // Widen to whole tables: a table that starts above the window still draws its rules.
        let full = NSRange(location: 0, length: textStorage.length)
        let probe = searched.length > 0 ? searched : NSRange(location: min(searched.location, full.length - 1), length: 1)
        var tables: [(layout: MarkdownTableLayout, range: NSRange)] = []
        var seen = Set<ObjectIdentifier>()
        textStorage.enumerateAttribute(.markdownTableLayout, in: probe) { value, range, _ in
            guard let layout = value as? MarkdownTableLayout, seen.insert(ObjectIdentifier(layout)).inserted else { return }
            var effective = NSRange(location: 0, length: 0)
            _ = textStorage.attribute(.markdownTableLayout, at: range.location, longestEffectiveRange: &effective, in: full)
            tables.append((layout, effective))
        }

        return tables.compactMap { entry in
            let string = textStorage.string as NSString
            var rowFragments: [CGRect] = []
            var rowLocation = entry.range.location
            while rowLocation < NSMaxRange(entry.range) {
                let row = string.paragraphRange(for: NSRange(location: rowLocation, length: 0))
                let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: row.location, length: 1),
                                                      actualCharacterRange: nil)
                if glyphs.length > 0 {
                    rowFragments.append(layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil))
                }
                rowLocation = NSMaxRange(row)
            }
            guard let first = rowFragments.first, let last = rowFragments.last else { return nil }
            let frame = CGRect(x: 0, y: first.minY, width: entry.layout.naturalWidth, height: last.maxY - first.minY)
            let headerRule = rowFragments.count > 1 ? first.maxY : nil
            let rowRules = rowFragments.count > 2 ? rowFragments.dropFirst().dropLast().map(\.maxY) : []
            return Table(characterRange: entry.range, layout: entry.layout, frame: frame,
                         headerRuleY: headerRule, rowRuleYs: Array(rowRules))
        }
    }

    /// The header rule's ink (full ink, through `readableInk`) and the hairline's (darkened by
    /// Increase Contrast through `Theme.hairline`).
    public static func headerRuleColor(theme: Theme) -> PlatformColor {
        theme.readableInk(theme.textColor)
    }

    public static func rowRuleColor(theme: Theme) -> PlatformColor {
        theme.hairline(alpha: 0.18)
    }
}

/// The Read views' layout manager (both apps): an `NSLayoutManager` that leaves the glyphs of
/// `hiddenCharacterRanges` undrawn. A wide table's rows stay in the text, laid out where they
/// are (offsets, selection, Copy, Find, VoiceOver and speech all read them there), but their
/// glyphs are drawn clear: only the sideways scroll box over them shows the rows. Drawn as they
/// were, the main text's rows ran on past the box's trailing edge to the page edge. Backgrounds,
/// the selection and everything drawn behind the text are untouched; only glyph drawing skips.
public final class ReadLayoutManager: NSLayoutManager {
    /// Character ranges whose glyphs are not drawn. Set by the Read view to the rows of the
    /// tables its scroll boxes cover; a change redraws the ranges that left or joined.
    public var hiddenCharacterRanges: [NSRange] = [] {
        didSet {
            guard hiddenCharacterRanges != oldValue else { return }
            let length = textStorage?.length ?? 0
            for range in oldValue + hiddenCharacterRanges {
                let clamped = NSIntersectionRange(range, NSRange(location: 0, length: length))
                guard clamped.length > 0 else { continue }
                invalidateDisplay(forCharacterRange: clamped)
            }
        }
    }

    /// Drawn after the block backgrounds (code blocks, callouts, table cells) and before the
    /// glyphs: the Read views' marks that must sit ON those backgrounds and under the text (the
    /// orange change marks). Called with the glyph range and origin of this background pass.
    public var drawsAfterBackgrounds: ((_ glyphRange: NSRange, _ origin: CGPoint) -> Void)?

    override public func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        QuoteBarLayout.drawReadBars(forGlyphRange: glyphsToShow, at: origin, layoutManager: self)
        drawsAfterBackgrounds?(glyphsToShow, origin)
    }

    override public func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        guard !hiddenCharacterRanges.isEmpty, glyphsToShow.length > 0 else {
            super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
            return
        }
        let length = textStorage?.length ?? 0
        let hidden = hiddenCharacterRanges
            .map { NSIntersectionRange($0, NSRange(location: 0, length: length)) }
            .filter { $0.length > 0 }
            .map { glyphRange(forCharacterRange: $0, actualCharacterRange: nil) }
            .sorted { $0.location < $1.location }
        var cursor = glyphsToShow.location
        let end = NSMaxRange(glyphsToShow)
        for range in hidden where NSMaxRange(range) > cursor && range.location < end {
            if range.location > cursor {
                super.drawGlyphs(forGlyphRange: NSRange(location: cursor, length: range.location - cursor), at: origin)
            }
            cursor = max(cursor, NSMaxRange(range))
        }
        if cursor < end {
            super.drawGlyphs(forGlyphRange: NSRange(location: cursor, length: end - cursor), at: origin)
        }
    }
}
