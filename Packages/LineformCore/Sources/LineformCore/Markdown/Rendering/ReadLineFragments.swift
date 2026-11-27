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
    public static func fragments(in rect: CGRect, layoutManager: NSLayoutManager, textContainer: NSTextContainer) -> [CGRect] {
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        guard glyphs.length > 0 else { return [] }
        var result: [CGRect] = []
        layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, _, _ in
            if let last = result.last, abs(last.minY - fragment.minY) < 0.5 { return }
            result.append(fragment)
        }
        return result
    }

    /// The line fragment holding character `index`, or nil past the text.
    public static func fragment(atCharacter index: Int, layoutManager: NSLayoutManager) -> CGRect? {
        guard let storage = layoutManager.textStorage, index < storage.length else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }
}
