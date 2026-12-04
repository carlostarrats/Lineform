import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// A blockquote's nesting depth (Int ≥ 1). Read sets it on every quoted line; Write's token
    /// styler sets it on a line's `>` markers. Display only: the quote bar is drawn from it.
    public static let quoteDepth = NSAttributedString.Key("lineform.quoteDepth")
}

/// The thin grey bar beside a blockquote (owner, 2026-11-28: "indent alone isn't enough"), in Read
/// and Write on both apps. Measured over the characters asked for only (the visible window), from
/// TextKit 1 line fragments; nothing is written to the text.
public enum QuoteBarLayout {
    public struct Line: Equatable {
        /// The line fragment, in text-container coordinates. Consecutive lines of one quote touch,
        /// so their bars join; the quote's last line stops at its used height.
        public var rect: CGRect
        public var depth: Int
        /// The paragraph's first character (its ink colours the bar).
        public var characterIndex: Int
    }

    /// The bar's width and its ink: the quote's own ink, faint (Read on both apps, and Write on the
    /// iPhone).
    public static let width: CGFloat = 2.5
    public static let inkAlpha: CGFloat = 0.28
    /// Write on the Mac only (owner, 2026-12-03: the bar was too thick): a 1.5 pt bar, and a quoted line is
    /// indented `writeIndent` a level, so depth `level`'s bar sits at `level * writeIndent` from
    /// the text's leading edge and the first bar lines up with a list's `-` above it. The iPhone
    /// keeps its bar 10 pt left of the text and no indent.
    public static let writeWidth: CGFloat = 1.5
    public static let writeInkAlpha: CGFloat = 0.28
    public static let writeIndent: CGFloat = 14
    /// Mac Write: the bar's distance right of the text's leading edge, so it is centred under a
    /// list's `-` (measured from the screen, 2026-12-03).
    public static let writeBarOffset: CGFloat = 3.25
    public static func writeBarX(level: Int) -> CGFloat { CGFloat(level) * writeIndent }
    /// Read: where depth `level` (0-based) draws its bar, from the line's leading edge. Quotes are
    /// indented 22 pt a level (`MarkdownPreviewRenderer`), so the bar sits in that indent.
    public static func readBarX(level: Int) -> CGFloat { CGFloat(level) * 22 + 4 }
    /// Mac Read: the bar's distance right of the text's leading edge, so it lines up with a
    /// list's `•` (whose ink starts a little in from the glyph's origin).
    static let macReadBarOffset: CGFloat = 3

    /// Every line fragment of every quoted paragraph meeting `characterRange`.
    public static func lines(in characterRange: NSRange, layoutManager: NSLayoutManager) -> [Line] {
        guard let storage = layoutManager.textStorage, storage.length > 0 else { return [] }
        let text = storage.string as NSString
        let whole = NSRange(location: 0, length: storage.length)
        let scope = NSIntersectionRange(characterRange, whole)
        guard scope.length > 0 else { return [] }
        var lines: [Line] = []
        var seen = Set<Int>()
        storage.enumerateAttribute(.quoteDepth, in: scope) { value, range, _ in
            guard let depth = value as? Int, depth > 0 else { return }
            var location = range.location
            while location < NSMaxRange(range) {
                let paragraph = text.paragraphRange(for: NSRange(location: location, length: 0))
                guard paragraph.length > 0 else { break }
                location = NSMaxRange(paragraph)
                guard seen.insert(paragraph.location).inserted else { continue }
                let next = NSMaxRange(paragraph)
                let continues = next < storage.length
                    && (storage.attribute(.quoteDepth, at: next, effectiveRange: nil) as? Int ?? 0) > 0
                let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
                var glyph = glyphs.location
                while glyph < NSMaxRange(glyphs) {
                    var fragmentGlyphs = NSRange()
                    let rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &fragmentGlyphs)
                    guard fragmentGlyphs.length > 0 else { break }
                    var line = rect
                    if NSMaxRange(fragmentGlyphs) >= NSMaxRange(glyphs), !continues {
                        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
                        line.size.height = max(1, used.maxY - rect.minY)
                    }
                    lines.append(Line(rect: line, depth: depth, characterIndex: paragraph.location))
                    glyph = NSMaxRange(fragmentGlyphs)
                }
            }
        }
        return lines
    }

    /// Read's bars for the glyphs being drawn, in the layout manager's drawing pass.
    static func drawReadBars(forGlyphRange glyphs: NSRange, at origin: CGPoint, layoutManager: NSLayoutManager) {
        guard let storage = layoutManager.textStorage, storage.length > 0, glyphs.length > 0 else { return }
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let lines = lines(in: characters, layoutManager: layoutManager)
        guard !lines.isEmpty else { return }
        #if os(macOS)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        #else
        guard let context = UIGraphicsGetCurrentContext() else { return }
        #endif
        context.saveGState()
        defer { context.restoreGState() }
        #if os(macOS)
        // Mac (owner, 2026-12-03): Write's 1.5 pt bar, at the text's leading edge where a list's
        // bullet sits. The iPhone keeps its bar as it was.
        let barWidth = writeWidth
        let leading = (layoutManager.textContainers.first?.lineFragmentPadding ?? 0) + macReadBarOffset
        #else
        let barWidth = width
        #endif
        for line in lines {
            let ink = (storage.attribute(.foregroundColor, at: line.characterIndex, effectiveRange: nil) as? PlatformColor)
                ?? PlatformColor.gray
            context.setFillColor(ink.withAlphaComponent(inkAlpha).cgColor)
            for level in 0..<line.depth {
                #if os(macOS)
                let x = origin.x + line.rect.minX + leading + CGFloat(level) * 22
                #else
                let x = origin.x + line.rect.minX + readBarX(level: level)
                #endif
                context.fill(CGRect(x: x, y: origin.y + line.rect.minY, width: barWidth, height: line.rect.height))
            }
        }
    }
}
