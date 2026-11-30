import CoreGraphics
import Foundation

/// The Line focus band's geometry (Read only, both apps). The band is fixed to the window at the
/// height of the document's first line when Read is at the top; the text scrolls through it. It
/// always covers whole line fragments: the union of `lineCount` fragments starting with the one
/// at the band's top. Everything above and below it is washed with the page colour, drawn by the
/// Read views in a layer fixed to the view, never as text attributes.
///
/// All rects are in one coordinate space the caller picks (the Read views use the text
/// container's); `fragments` are line fragment rects in document order, as the layout manager
/// reports them for the visible stretch.
public enum LineFocusBand {
    /// The band: the fragment the band's top `anchorY` falls in (or the first one below it), and
    /// the `lineCount - 1` after it. Nil with no fragment at or below the anchor.
    public static func band(fragments: [CGRect], anchorY: CGFloat, lineCount: Int) -> CGRect? {
        guard lineCount > 0, let start = fragments.firstIndex(where: { $0.maxY > anchorY + 0.5 }) else { return nil }
        let lines = fragments[start..<min(fragments.count, start + lineCount)]
        return lines.dropFirst().reduce(lines.first!) { $0.union($1) }
    }

    /// Where a scroll should settle so a line's top meets the band's top: the fragment top nearest
    /// `proposedAnchorY` (the document y that would sit at the band's top). Returns the document y
    /// to put at the band's top.
    public static func snappedAnchor(fragments: [CGRect], proposedAnchorY: CGFloat) -> CGFloat {
        guard let nearest = fragments.min(by: { abs($0.minY - proposedAnchorY) < abs($1.minY - proposedAnchorY) }) else {
            return proposedAnchorY
        }
        return nearest.minY
    }

    /// One line up (`-1`) or down (`+1`) from the line at `anchorY`: that line's top, or nil at
    /// the document's start or end.
    public static func steppedAnchor(fragments: [CGRect], anchorY: CGFloat, by step: Int) -> CGFloat? {
        guard let current = fragments.firstIndex(where: { $0.maxY > anchorY + 0.5 }) else {
            return step < 0 ? fragments.last?.minY : nil
        }
        let target = current + step
        guard fragments.indices.contains(target) else { return nil }
        return fragments[target].minY
    }

    /// The two washed rects in a view `bounds` tall/wide: above the band and below it.
    public static func washRects(band: CGRect?, bounds: CGRect) -> [CGRect] {
        guard let band else { return [bounds] }
        let top = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: max(0, band.minY - bounds.minY))
        let bottom = CGRect(x: bounds.minX, y: band.maxY, width: bounds.width, height: max(0, bounds.maxY - band.maxY))
        return [top, bottom].filter { $0.height > 0 }
    }

    /// The wash's opacity: the page colour at .66 on light pages and .62 on dark ones (the
    /// mockup's values), and lighter under Increase Contrast so the text around the band stays
    /// legible. The band itself is never washed.
    public static func washOpacity(isDark: Bool, increasesContrast: Bool) -> CGFloat {
        let base: CGFloat = isDark ? 0.62 : 0.66
        return increasesContrast ? base * 0.72 : base
    }

    /// The room added below the document so its last line can reach the band.
    public static func bottomRoom(viewportHeight: CGFloat, bandTop: CGFloat) -> CGFloat {
        max(0, viewportHeight - bandTop - 24)
    }
}
