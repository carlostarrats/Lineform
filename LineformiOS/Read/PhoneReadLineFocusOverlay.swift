import LineformCore
import UIKit

/// Line focus in Read (not Preview's lower pane), the Mac's `ReadLineFocusOverlay`: a page-colour
/// wash over everything above and below the band, in this view, kept at the Read view's bounds
/// on every scroll so it stays fixed to the screen while the text moves through the band. Two
/// rects; nothing in the text storage. Visual only: VoiceOver reads as normal.
final class ReadLineFocusOverlay: UIView {
    private let washLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        layer.addSublayer(washLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ReadLineFocusOverlay is made in code")
    }

    /// The washed rects, in this view's coordinates (tests read them).
    private(set) var washRects: [CGRect] = []

    func apply(washRects: [CGRect], color: UIColor) {
        self.washRects = washRects
        let path = UIBezierPath()
        for rect in washRects { path.append(UIBezierPath(rect: rect)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        washLayer.frame = bounds
        washLayer.fillColor = color.cgColor
        washLayer.path = path.cgPath
        CATransaction.commit()
    }
}

extension LineformReadView {
    /// Lines in the band: 0 when off, outside Read, or empty.
    var lineFocusLineCount: Int {
        guard state.isReadMode, textStorage.length > 0 else { return 0 }
        return state.profile.lineFocus.rawValue
    }

    /// The band's distance below the visible top: the first text line's top when Read is at the top.
    var lineFocusBandOffset: CGFloat {
        let first = ReadLineFragments.firstTextFragment(layoutManager: layoutManager, maximumTop: bounds.height / 3)?.minY ?? 0
        return textContainerInset.top + first
    }

    /// The document y (text-container coordinates) at the band's top for a content offset.
    private func lineFocusAnchor(forOffsetY offsetY: CGFloat) -> CGFloat {
        offsetY + adjustedContentInset.top + lineFocusBandOffset - textContainerInset.top
    }

    /// Laid-out fragments from `y` down a page (container coordinates). Layout is extended
    /// through the stretch when it starts inside the laid-out prefix; otherwise none (never an
    /// estimate).
    private func lineFocusFragments(from y: CGFloat, before: CGFloat = 0) -> [CGRect] {
        let rect = CGRect(x: 0, y: max(0, y - before), width: max(1, textContainer.size.width), height: bounds.height + before)
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        guard glyphs.length > 0 else { return [] }
        if NSMaxRange(glyphs) > layoutManager.firstUnlaidGlyphIndex() {
            guard glyphs.location <= layoutManager.firstUnlaidGlyphIndex() else { return [] }
            layoutManager.ensureLayout(forGlyphRange: NSRange(location: 0, length: NSMaxRange(glyphs)))
        }
        return ReadLineFragments.fragments(in: rect, layoutManager: layoutManager, textContainer: textContainer, skippingBlankLines: true)
    }

    /// Places (or hides) the wash for the current offset. Runs on every scroll.
    func updateLineFocus() {
        let count = lineFocusLineCount
        guard count > 0 else {
            state.lineFocusOverlay?.isHidden = true
            return
        }
        let overlay: ReadLineFocusOverlay
        if let existing = state.lineFocusOverlay {
            overlay = existing
        } else {
            overlay = ReadLineFocusOverlay(frame: bounds)
            addSubview(overlay)
            state.lineFocusOverlay = overlay
        }
        overlay.isHidden = false
        overlay.frame = bounds
        let theme = Theme.theme(for: state.profile)
        let anchor = lineFocusAnchor(forOffsetY: contentOffset.y)
        let band = LineFocusBand.band(fragments: lineFocusFragments(from: anchor), anchorY: anchor, lineCount: count)
        let bandInOverlay = band.map {
            CGRect(x: 0, y: $0.minY + textContainerInset.top - bounds.minY, width: bounds.width, height: $0.height)
        }
        overlay.apply(
            washRects: LineFocusBand.washRects(band: bandInOverlay, bounds: CGRect(origin: .zero, size: bounds.size)),
            color: theme.backgroundColor.withAlphaComponent(
                LineFocusBand.washOpacity(isDark: theme.usesDarkChrome, increasesContrast: theme.increasesContrast)
            )
        )
        // Above the text and the table boxes, below the pills.
        bringSubviewToFront(overlay)
        for button in state.overlayButtons { bringSubviewToFront(button) }
    }

    /// The content offset that puts the line whose top is `anchorY` (container) at the band.
    private func lineFocusOffset(forAnchor anchorY: CGFloat) -> CGFloat {
        let minimum = -adjustedContentInset.top
        let maximum = max(minimum, contentSize.height + adjustedContentInset.bottom - bounds.height)
        return min(max(minimum, anchorY + textContainerInset.top - adjustedContentInset.top - lineFocusBandOffset), maximum)
    }

    /// Moves the line whose top is `anchorY` into the band; jumps under Reduce Motion.
    func moveLineFocus(toAnchor anchorY: CGFloat) {
        let target = CGPoint(x: contentOffset.x, y: lineFocusOffset(forAnchor: anchorY))
        setContentOffset(target, animated: !UIAccessibility.isReduceMotionEnabled)
        updateLineFocus()
    }

    /// The drag's resting offset, adjusted so a line's top meets the band (it settles there
    /// smoothly instead of jumping after).
    func snappedLineFocusOffset(forTarget offsetY: CGFloat) -> CGFloat? {
        guard lineFocusLineCount > 0 else { return nil }
        let anchor = lineFocusAnchor(forOffsetY: offsetY)
        let fragments = lineFocusFragments(from: anchor, before: 200)
        guard !fragments.isEmpty else { return nil }
        return lineFocusOffset(forAnchor: LineFocusBand.snappedAnchor(fragments: fragments, proposedAnchorY: anchor))
    }

    /// ↑ / ↓: the band moves one line.
    @objc func stepLineFocusUp(_ sender: Any?) { stepLineFocus(by: -1) }
    @objc func stepLineFocusDown(_ sender: Any?) { stepLineFocus(by: 1) }

    @discardableResult
    func stepLineFocus(by step: Int) -> Bool {
        guard lineFocusLineCount > 0 else { return false }
        let anchor = lineFocusAnchor(forOffsetY: contentOffset.y)
        if let target = LineFocusBand.steppedAnchor(fragments: lineFocusFragments(from: anchor, before: 400), anchorY: anchor, by: step) {
            moveLineFocus(toAnchor: target)
        }
        return true
    }

    /// Whether a tap at `point` moves its line into the band: Line focus on, and not on a
    /// checkbox, a link, a pill or a table box.
    func lineFocusTapApplies(at point: CGPoint) -> Bool {
        guard lineFocusLineCount > 0, checkboxSourceRange(at: point) == nil else { return false }
        for box in state.tableBoxes where box.frame.contains(point) { return false }
        for button in state.overlayButtons where button.frame.contains(point) { return false }
        let containerPoint = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        if character < textStorage.length, textStorage.attribute(.link, at: character, effectiveRange: nil) != nil || textStorage.attribute(.lineformLinkURL, at: character, effectiveRange: nil) != nil { return false }
        return true
    }

    /// A tap moves the tapped line into the band.
    func moveTappedLineIntoFocus(at point: CGPoint) {
        let containerPoint = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return }
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard fragment.minY <= containerPoint.y, containerPoint.y < fragment.maxY else { return }
        moveLineFocus(toAnchor: fragment.minY)
    }

    /// The room below the text while Line focus is on, so the last line can reach the band.
    var lineFocusBottomRoom: CGFloat {
        guard lineFocusLineCount > 0 else { return 0 }
        let viewport = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        return LineFocusBand.bottomRoom(viewportHeight: viewport, bandTop: lineFocusBandOffset)
    }

    /// The ↑ / ↓ key commands while Line focus is on.
    var lineFocusKeyCommands: [UIKeyCommand] {
        guard lineFocusLineCount > 0 else { return [] }
        let up = UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(stepLineFocusUp(_:)))
        let down = UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(stepLineFocusDown(_:)))
        up.wantsPriorityOverSystemBehavior = true
        down.wantsPriorityOverSystemBehavior = true
        return [up, down]
    }
}
