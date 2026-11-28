import LineformCore
import UIKit

/// The thin grey bar beside a blockquote in Write (owner, 2026-11-28), in the left margin next to
/// the `>` line: the token pass marks the markers (`.quoteDepth`), and this draws a shape layer for
/// the VISIBLE lines only, behind the text. Nothing is written to the file.
extension LineformTextView {
    /// The bar's distance left of the text's leading edge.
    static let quoteBarGap: CGFloat = 10

    /// A token pass or a profile change: the next layout redraws the bars.
    func setNeedsQuoteBarsRedraw() {
        state.needsQuoteBarsRedraw = true
        setNeedsLayout()
    }

    /// From `layoutSubviews`: redraws when asked, or when a scroll uncovered new lines.
    func redrawQuoteBarsIfNeeded() {
        let origin = bounds.origin
        guard state.needsQuoteBarsRedraw || origin != state.quoteBarsDrawnOrigin else { return }
        state.needsQuoteBarsRedraw = false
        state.quoteBarsDrawnOrigin = origin
        let inset = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let visible = bounds.insetBy(dx: 0, dy: -80).offsetBy(dx: -inset.x, dy: -inset.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let lines = QuoteBarLayout.lines(in: characters, layoutManager: layoutManager)
        let aiLines = aiChangeLineRects(in: characters)
        let view = quoteBarsView()
        guard !lines.isEmpty || !aiLines.isEmpty else {
            view.isHidden = true
            return
        }
        let path = CGMutablePath()
        for line in lines {
            let x = inset.x + line.rect.minX - Self.quoteBarGap
            path.addRect(CGRect(x: x, y: inset.y + line.rect.minY, width: QuoteBarLayout.width, height: line.rect.height))
        }
        let aiPath = CGMutablePath()
        for rect in aiLines {
            aiPath.addRoundedRect(in: CGRect(x: inset.x - Self.aiChangeBarGap, y: inset.y + rect.minY,
                                             width: QuoteBarLayout.aiWidth, height: rect.height),
                                  cornerWidth: 1, cornerHeight: 1)
        }
        let theme = Theme.theme(for: profile)
        view.isHidden = false
        view.shape.path = path
        view.shape.fillColor = theme.textColor.withAlphaComponent(QuoteBarLayout.inkAlpha).cgColor
        view.aiShape.path = aiPath
        view.aiShape.fillColor = ChangeMarkPalette.aiUnderline(for: theme).cgColor
    }

    /// The AI change bar's distance left of the text (outside a quote's bar).
    static let aiChangeBarGap: CGFloat = 12

    /// The line fragments (text-container coordinates) holding accepted AI text, within
    /// `characters`: one bar per line, joined down a change (owner, 2026-11-28: the lighter ink
    /// alone left "no visible change" after Accept).
    private func aiChangeLineRects(in characters: NSRange) -> [CGRect] {
        guard let marks = state.changeMarks else { return [] }
        let ai = marks.marks(forTextLength: textStorage.length).ai
        guard !ai.isEmpty else { return [] }
        var rects: [CGRect] = []
        for range in AIChangeList.changes(ai, in: textStorage.string as NSString) {
            let shown = NSIntersectionRange(range, characters)
            guard shown.length > 0 else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: shown, actualCharacterRange: nil)
            layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in
                if let last = rects.last, abs(last.maxY - used.minY) < 30 {
                    rects[rects.count - 1] = last.union(CGRect(x: 0, y: used.minY, width: 1, height: used.height))
                } else {
                    rects.append(CGRect(x: 0, y: used.minY, width: 1, height: used.height))
                }
            }
        }
        return rects
    }

    private func quoteBarsView() -> QuoteBarsView {
        if let view = state.quoteBarsView { return view }
        let made = QuoteBarsView(frame: .zero)
        state.quoteBarsView = made
        insertSubview(made, at: 0)
        return made
    }
}

/// One shape layer, no implicit animation, never hit-tested or read by VoiceOver.
final class QuoteBarsView: UIView {
    let shape = CAShapeLayer()
    /// The AI change bars.
    let aiShape = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        for layer in [shape, aiShape] {
            layer.actions = ["path": NSNull(), "fillColor": NSNull(), "hidden": NSNull()]
            self.layer.addSublayer(layer)
        }
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }
}

/// A formatting command's feedback: the lines it touched get the highlighter's wash for a moment,
/// fading out (none under Reduce Motion, which keeps only the haptic), and a light haptic.
extension LineformTextView {
    static let formattingFlashDuration: TimeInterval = 0.7

    func flashFormattingChange(around range: NSRange) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard !UIAccessibility.isReduceMotionEnabled, textStorage.length > 0 else { return }
        let text = textStorage.string as NSString
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        let location = min(range.location, max(0, text.length - 1))
        var lines = text.lineRange(for: clamped.length > 0 ? clamped : NSRange(location: location, length: 0))
        // Not the line break: the wash covers the words.
        while lines.length > 0, let last = text.substring(with: NSRange(location: NSMaxRange(lines) - 1, length: 1)).unicodeScalars.first,
              CharacterSet.newlines.contains(last) {
            lines.length -= 1
        }
        guard lines.length > 0 else { return }
        let paths = highlighterSelectionLines(for: lines).map { HighlighterSelection.path(for: $0) }
        guard !paths.isEmpty else { return }
        let flash = HighlighterSelectionView(frame: .zero)
        insertSubview(flash, at: 0)
        let theme = Theme.theme(for: profile)
        flash.show(paths, fill: HighlighterSelection.fillColor(for: theme, increasedContrast: false).cgColor, separate: false)
        UIView.animate(withDuration: Self.formattingFlashDuration, delay: 0.15, options: [.curveEaseOut, .allowUserInteraction]) {
            flash.alpha = 0
        } completion: { _ in
            flash.removeFromSuperview()
        }
    }
}
