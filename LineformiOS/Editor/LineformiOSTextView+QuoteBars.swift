import LineformCore
import UIKit

/// The thin grey bar beside a blockquote in Write (owner, 2026-11-28), under a list's `-`, with the
/// `>` line indented past it: the token pass marks the markers (`.quoteDepth`), and this draws a shape layer for
/// the VISIBLE lines only, behind the text. Nothing is written to the file. No AI margin bar
/// (owner, 2026-11-28): accepted AI text keeps its lighter ink and the change navigator.
extension LineformTextView {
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
        let view = quoteBarsView()
        guard !lines.isEmpty else {
            view.isHidden = true
            return
        }
        let path = CGMutablePath()
        // At the text's leading edge, where a list's `-` sits; the quoted text is indented past it.
        let leading = inset.x + textContainer.lineFragmentPadding
        for line in lines {
            for level in 0..<line.depth {
                let x = leading + line.rect.minX + QuoteBarLayout.writeBarX(level: level)
                path.addRect(CGRect(x: x, y: inset.y + line.rect.minY, width: QuoteBarLayout.width, height: line.rect.height))
            }
        }
        let theme = Theme.theme(for: profile)
        view.isHidden = false
        view.shape.path = path
        view.shape.fillColor = theme.textColor.withAlphaComponent(QuoteBarLayout.inkAlpha).cgColor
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

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        for layer in [shape] {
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
