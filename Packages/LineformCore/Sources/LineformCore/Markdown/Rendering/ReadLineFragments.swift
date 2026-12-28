import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The laid-out line fragments of a stretch of a Read view, for the Line focus band and the
/// word highlight's follow. The caller has extended layout through the stretch (the overlay
/// window); a position here is never an estimate.
public enum ReadLineFragments {
    /// The line fragment rects (text-container coordinates) of the glyphs within `rect`, in
    /// document order, one per line.
    /// With `skippingBlankLines`, a fragment holding only spaces and line breaks (the empty line
    /// between two blocks) is left out: Line focus counts lines of text, so "3 Lines" resting on
    /// the gap between paragraphs lit only two.
    public static func fragments(
        in rect: CGRect,
        layoutManager: NSLayoutManager,
        textContainer: NSTextContainer,
        skippingBlankLines: Bool = false
    ) -> [CGRect] {
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        guard glyphs.length > 0 else { return [] }
        let text = skippingBlankLines ? (layoutManager.textStorage?.string as NSString?) : nil
        var result: [CGRect] = []
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, lineGlyphs, _ in
            if let last = result.last, abs(last.minY - fragment.minY) < 0.5 { return }
            if let text, isBlank(layoutManager.characterRange(forGlyphRange: lineGlyphs, actualGlyphRange: nil), in: text) {
                return
            }
            result.append(fragment)
        }
        return result
    }

    /// Whether `range` of `text` holds nothing but whitespace and line breaks.
    static func isBlank(_ range: NSRange, in text: NSString) -> Bool {
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        guard clamped.length > 0 else { return true }
        return text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: [], range: clamped).location == NSNotFound
    }

    /// The line fragment of the first character that is not a space or line break: Line focus's
    /// home at the top of the page, since its fragments skip blank lines and a note may start
    /// with some. Falls back to the first character in a blank note, or when the first text line
    /// starts below `maximumTop` (so many empty lines never push the band off the screen); nil
    /// when empty.
    public static func firstTextFragment(layoutManager: NSLayoutManager, maximumTop: CGFloat) -> CGRect? {
        guard let text = layoutManager.textStorage?.string as NSString? else { return nil }
        let first = text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted).location
        if first != NSNotFound, let line = fragment(atCharacter: first, layoutManager: layoutManager), line.minY <= maximumTop {
            return line
        }
        return fragment(atCharacter: 0, layoutManager: layoutManager)
    }

    /// The line fragment holding character `index`, or nil past the text.
    public static func fragment(atCharacter index: Int, layoutManager: NSLayoutManager) -> CGRect? {
        guard let storage = layoutManager.textStorage, index < storage.length else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }
}
