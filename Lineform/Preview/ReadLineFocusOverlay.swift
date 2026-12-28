import AppKit
import LineformCore

/// Line focus in Read (not Split's preview): everything above and below the band is washed with
/// the page colour, in this view, a floating subview of the Read scroll view, so it stays fixed to
/// the window while the text scrolls through the band. Two rects per frame, whatever the
/// document size; nothing in the text storage. Visual only: VoiceOver reads as normal.
final class ReadLineFocusOverlay: NSView {
    var washRects: [NSRect] = [] { didSet { needsDisplay = true } }
    var washColor: NSColor = .clear { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    override func draw(_ dirtyRect: NSRect) {
        washColor.setFill()
        for rect in washRects where rect.intersects(dirtyRect) {
            rect.fill(using: .sourceOver)
        }
    }
}

extension MarkdownPreviewTextView {
    /// Lines in the band: 0 when off, outside Read, or empty.
    var lineFocusLineCount: Int {
        guard isReadMode, (textStorage?.length ?? 0) > 0 else { return 0 }
        return profileForDrawing.lineFocus.rawValue
    }

    /// The band's top in the clip view: the first text line's top when Read is at the top.
    var lineFocusBandTop: CGFloat {
        guard let layoutManager, let first = ReadLineFragments.firstTextFragment(
            layoutManager: layoutManager, maximumTop: (enclosingScrollView?.contentView.bounds.height ?? 0) / 3
        ) else {
            return textContainerOrigin.y
        }
        return textContainerOrigin.y + first.minY
    }

    /// The document y (text-container coordinates) at the band's top now.
    private var lineFocusAnchorY: CGFloat {
        (enclosingScrollView?.contentView.bounds.minY ?? 0) + lineFocusBandTop - textContainerOrigin.y
    }

    /// The laid-out line fragments from `y` down a viewport (text-container coordinates).
    private func lineFocusFragments(from y: CGFloat, before: CGFloat = 0) -> [CGRect] {
        guard let layoutManager, let textContainer, let clip = enclosingScrollView?.contentView else { return [] }
        _ = overlayWindow()
        let rect = CGRect(x: 0, y: max(0, y - before), width: max(1, textContainer.size.width), height: clip.bounds.height + before)
        return ReadLineFragments.fragments(in: rect, layoutManager: layoutManager, textContainer: textContainer, skippingBlankLines: true)
    }

    /// Places (or hides) the wash for the current scroll position.
    func updateLineFocus() {
        let count = lineFocusLineCount
        guard count > 0, let scrollView = enclosingScrollView else {
            lineFocusOverlay?.isHidden = true
            return
        }
        let overlay: ReadLineFocusOverlay
        if let existing = lineFocusOverlay, existing.isDescendant(of: scrollView) {
            overlay = existing
        } else {
            overlay = ReadLineFocusOverlay(frame: scrollView.contentView.frame)
            scrollView.addFloatingSubview(overlay, for: .vertical)
            lineFocusOverlay = overlay
        }
        overlay.isHidden = false
        overlay.frame = scrollView.contentView.frame
        let theme = Theme.theme(for: profileForDrawing)
        overlay.washColor = theme.backgroundColor.withAlphaComponent(
            LineFocusBand.washOpacity(isDark: theme.usesDarkChrome, increasesContrast: theme.increasesContrast)
        )
        let anchor = lineFocusAnchorY
        let band = LineFocusBand.band(fragments: lineFocusFragments(from: anchor), anchorY: anchor, lineCount: count)
        let bandInOverlay = band.map { rect -> NSRect in
            let inTextView = rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            let converted = overlay.convert(inTextView, from: self)
            return NSRect(x: 0, y: converted.minY, width: overlay.bounds.width, height: converted.height)
        }
        overlay.washRects = LineFocusBand.washRects(band: bandInOverlay, bounds: overlay.bounds)
    }

    /// Scrolls so the line whose top is `anchorY` (container coordinates) meets the band's top;
    /// jumps under Reduce Motion.
    func moveLineFocus(toAnchor anchorY: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let maximumY = max(0, frame.height - clip.bounds.height)
        let target = NSPoint(x: clip.bounds.minX, y: min(max(0, anchorY + textContainerOrigin.y - lineFocusBandTop), maximumY))
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if EditorMotionPolicy.usesAnimatedTransitions(reduceMotion: reduceMotion) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                clip.animator().setBoundsOrigin(target)
            } completionHandler: { [weak self] in
                scrollView.reflectScrolledClipView(clip)
                self?.updateLineFocus()
            }
        } else {
            clip.setBoundsOrigin(target)
            scrollView.reflectScrolledClipView(clip)
            updateLineFocus()
        }
    }

    /// After a scroll ends the page settles so a line's top meets the band.
    func snapLineFocusAfterScroll() {
        guard lineFocusLineCount > 0 else { return }
        let anchor = lineFocusAnchorY
        let fragments = lineFocusFragments(from: anchor, before: 200)
        let snapped = LineFocusBand.snappedAnchor(fragments: fragments, proposedAnchorY: anchor)
        if abs(snapped - anchor) > 0.5 { moveLineFocus(toAnchor: snapped) }
    }

    /// ↑ / ↓ move the band one line. False when Line focus is off (the key does its usual job).
    func stepLineFocus(by step: Int) -> Bool {
        guard lineFocusLineCount > 0 else { return false }
        let anchor = lineFocusAnchorY
        let fragments = lineFocusFragments(from: anchor, before: 400)
        if let target = LineFocusBand.steppedAnchor(fragments: fragments, anchorY: anchor, by: step) {
            moveLineFocus(toAnchor: target)
        }
        return true
    }

    /// A click (not a drag) moves the clicked line into the band.
    func moveClickedLineIntoFocus(at point: NSPoint) {
        guard lineFocusLineCount > 0, let layoutManager, let textContainer else { return }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        guard glyph < layoutManager.numberOfGlyphs else { return }
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        guard fragment.minY <= containerPoint.y, containerPoint.y < fragment.maxY else { return }
        moveLineFocus(toAnchor: fragment.minY)
    }

    /// The room below the text while Line focus is on, so the last line can reach the band.
    var lineFocusBottomRoom: CGFloat {
        guard lineFocusLineCount > 0, let clip = enclosingScrollView?.contentView else { return 0 }
        return LineFocusBand.bottomRoom(viewportHeight: clip.bounds.height, bandTop: lineFocusBandTop)
    }
}
