import LineformCore
import UIKit

/// The find bar's matches, drawn behind the text and fitted to the glyphs (the font's ascender to
/// descender, plus a hair), so matches on stacked lines never touch. The current match is the
/// system find yellow; the others a faint wash of the ink. Visible lines only; nothing is written
/// to the text.
extension LineformTextView {
    /// Room around the glyphs.
    static let findHighlightPadding = CGSize(width: 2, height: 1.5)

    func setNeedsFindHighlightsRedraw() {
        state.needsFindHighlightsRedraw = true
        setNeedsLayout()
    }

    func redrawFindHighlightsIfNeeded() {
        let origin = bounds.origin
        guard state.needsFindHighlightsRedraw || (!state.foundTextStyles.isEmpty && origin != state.findHighlightsDrawnOrigin) else { return }
        state.needsFindHighlightsRedraw = false
        state.findHighlightsDrawnOrigin = origin
        guard !state.foundTextStyles.isEmpty else {
            state.findHighlightsView?.isHidden = true
            return
        }
        let view = findHighlightsView()
        let found = CGMutablePath()
        let current = CGMutablePath()
        let length = textStorage.length
        for (range, style) in state.foundTextStyles where NSMaxRange(range) <= length {
            let path = style == .highlighted ? current : found
            for line in highlighterSelectionLines(for: range) where line.maxX > line.minX {
                let pad = Self.findHighlightPadding
                let rect = CGRect(x: line.minX - pad.width, y: line.centerY - line.textHeight / 2 - pad.height,
                                  width: line.maxX - line.minX + pad.width * 2, height: line.textHeight + pad.height * 2)
                path.addRoundedRect(in: rect, cornerWidth: 3, cornerHeight: 3)
            }
        }
        let theme = Theme.theme(for: profile)
        view.isHidden = false
        view.found.path = found
        view.found.fillColor = theme.textColor.withAlphaComponent(
            LineformColors.washAlpha(theme.usesDarkChrome ? 0.22 : 0.12, over: theme.backgroundColor)).cgColor
        view.current.path = current
        view.current.fillColor = UIColor.systemYellow.withAlphaComponent(theme.usesDarkChrome ? 0.5 : 0.6).cgColor
    }

    private func findHighlightsView() -> FindHighlightsView {
        if let view = state.findHighlightsView { return view }
        let made = FindHighlightsView(frame: .zero)
        state.findHighlightsView = made
        insertSubview(made, at: 0)
        return made
    }
}

/// Two shape layers (the other matches, the current one), never hit-tested or read by VoiceOver.
final class FindHighlightsView: UIView {
    let found = CAShapeLayer()
    let current = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        for layer in [found, current] {
            layer.actions = ["path": NSNull(), "fillColor": NSNull(), "hidden": NSNull()]
            self.layer.addSublayer(layer)
        }
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }
}
