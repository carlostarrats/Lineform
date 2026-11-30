import LineformCore
import UIKit

/// The open document's change marks as Read and Preview's lower pane get them: source ranges in
/// the text of `sourceLength` UTF-16 units (the text handed over with them).
struct ReadChangeMarks: Equatable {
    var changed = TextMarks()
    var ai = TextMarks()
    var sourceLength = 0
    /// False while History mode or an AI review is up: each draws only itself.
    var showsChanged = true

    var isEmpty: Bool { changed.isEmpty && ai.isEmpty }
}

/// The change marks in Read and Preview's lower pane (change-marks spec §4): orange as a
/// `HighlighterSelectionView` behind the text, just above the table rules (the lowest views),
/// measured over the visible lines only; the lighter AI ink as a `.foregroundColor` on the
/// rendered text (the Read view's own storage, thrown away at the next render). Both drawn only
/// while the render on screen is of the text the marks came with.
extension LineformReadView {
    /// The marks for the text last handed to `apply` (the representable hands both together).
    func setChangeMarks(_ marks: ReadChangeMarks) {
        guard marks != state.changeMarks else { return }
        state.changeMarks = marks
        updateChangeMarks()
    }

    /// The rendered orange runs now (tests).
    var renderedChangedRanges: TextMarks { state.renderedChangedRanges }

    /// The orange stroke view (tests).
    var changeMarksView: HighlighterSelectionView? { state.changeMarksView }

    /// A render replaced the text, or the marks changed: map them again for this render.
    func updateChangeMarks() {
        let marks = state.changeMarks
        guard !marks.isEmpty || !state.renderedChangedRanges.isEmpty || !state.inkedAIMarks.isEmpty else { return }
        // Only the render of the text the marks came with. A render still to come (Preview's text
        // delay) keeps what this one shows until it replaces it.
        guard let rendered = state.renderedText, let desired = state.desiredText, rendered == desired else { return }
        guard marks.sourceLength == (rendered as NSString).length else {
            state.renderedChangedRanges = TextMarks()
            showChangeMarkStrokes()
            return
        }
        let source = rendered as NSString
        state.renderedChangedRanges = marks.showsChanged
            ? ReadSourceMarkMapper.renderedRanges(for: marks.changed, source: source, rendered: textStorage)
            : TextMarks()
        if marks.ai != state.inkedAIMarks {
            if !state.inkedAIMarks.subtracting(marks.ai).isEmpty {
                // Ink to take away: a fresh render of the same text starts clean, then inks.
                state.inkedAIMarks = TextMarks()
                state.renderedText = nil
                renderIfNeeded()
                return
            }
            let ink = ChangeMarkPalette.aiText(for: Theme.theme(for: state.profile))
            let ranges = ReadSourceMarkMapper.renderedRanges(for: marks.ai.subtracting(state.inkedAIMarks),
                                                             source: source, rendered: textStorage)
            if !ranges.isEmpty {
                textStorage.beginEditing()
                for range in ranges.ranges { textStorage.addAttribute(.foregroundColor, value: ink, range: range) }
                textStorage.endEditing()
            }
            state.inkedAIMarks = marks.ai
        }
        showChangeMarkStrokes()
    }

    /// The render replaced the storage: nothing is inked in it yet.
    func changeMarksRenderDidReplaceText() {
        state.inkedAIMarks = TextMarks()
        updateChangeMarks()
    }

    /// Re-measures the strokes for the visible lines (a scroll, a layout change).
    func showChangeMarkStrokes() {
        let marks = state.renderedChangedRanges
        guard !marks.isEmpty else {
            state.changeMarksView?.show([], fill: nil, separate: true)
            return
        }
        let view = state.changeMarksView ?? {
            let made = HighlighterSelectionView(frame: .zero)
            state.changeMarksView = made
            return made
        }()
        // Behind the text, just above the table rules: the lowest drawing.
        if let grid = state.tableGridView, grid.superview === self, let index = subviews.firstIndex(of: grid) {
            if subviews.firstIndex(of: view) != index + 1 { insertSubview(view, aboveSubview: grid) }
        } else if subviews.first !== view {
            insertSubview(view, at: 0)
        }
        view.frame = CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: max(contentSize.height, bounds.height))
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let visible = bounds.insetBy(dx: 0, dy: -HighlighterSelection.verticalReach * 4).offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let paths = marks.ranges(intersecting: characters).flatMap { run in
            HighlighterSelectionLayout.lines(selection: run, layoutManager: layoutManager, textContainer: textContainer,
                                             visibleRect: visible, origin: origin).map { HighlighterSelection.path(for: $0) }
        }
        let theme = Theme.theme(for: state.profile)
        let increased = theme.increasesContrast
            || traitCollection.accessibilityContrast == .high || UIAccessibility.isDarkerSystemColorsEnabled
        view.show(paths, fill: ChangeMarkPalette.orangeFill(for: theme, increasedContrast: increased).cgColor,
                  separate: HighlighterSelection.darkensOverlaps(increasedContrast: increased))
    }
}
