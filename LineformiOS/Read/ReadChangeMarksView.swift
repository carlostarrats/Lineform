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

/// Source ranges → rendered ranges, through the `.sourceSpan` the renderer puts on every run
/// (the cross-mode restore seam). Exact for plain prose, where a run's rendered text is its source
/// text; inside a run whose inline markup was stripped (bold, links) or whose block was redrawn
/// (a table, a code block), the marked source text is looked for in the run near where it sits,
/// and failing that the offsets are scaled into the run: approximate, as the scroll restore is.
enum ReadSourceMarkMapper {
    private struct Run {
        var source: NSRange
        var rendered: NSRange
    }

    static func renderedRanges(for marks: TextMarks, source: NSString, rendered: NSAttributedString) -> TextMarks {
        guard !marks.isEmpty, rendered.length > 0 else { return TextMarks() }
        let runs = spanRuns(in: rendered)
        guard !runs.isEmpty else { return TextMarks() }
        let renderedString = rendered.string as NSString
        var result: [NSRange] = []
        for mark in marks.clamped(toLength: source.length).ranges {
            // The first run that could reach the mark (runs are in source order).
            var low = 0, high = runs.count
            while low < high {
                let mid = (low + high) / 2
                if NSMaxRange(runs[mid].source) <= mark.location { low = mid + 1 } else { high = mid }
            }
            var index = low
            while index < runs.count, runs[index].source.location < NSMaxRange(mark) {
                let run = runs[index]
                index += 1
                let piece = NSIntersectionRange(mark, run.source)
                guard piece.length > 0, run.rendered.length > 0 else { continue }
                if let mapped = map(piece, in: run, source: source, rendered: renderedString) { result.append(mapped) }
            }
        }
        return TextMarks(result)
    }

    /// The runs carrying a span, consecutive runs of one span merged, sorted by source.
    private static func spanRuns(in rendered: NSAttributedString) -> [Run] {
        var runs: [Run] = []
        rendered.enumerateAttribute(.sourceSpan,
                                    in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            guard let span = (value as? NSValue)?.rangeValue, span.location != NSNotFound else { return }
            if let last = runs.last, last.source == span, NSMaxRange(last.rendered) == range.location {
                runs[runs.count - 1].rendered.length += range.length
            } else {
                runs.append(Run(source: span, rendered: range))
            }
        }
        runs.sort { $0.source.location < $1.source.location }
        return runs
    }

    private static func map(_ piece: NSRange, in run: Run, source: NSString, rendered: NSString) -> NSRange? {
        let offset = piece.location - run.source.location
        // Plain prose: the rendered run is its source text, offset for offset.
        let exact = NSRange(location: run.rendered.location + offset, length: piece.length)
        if NSMaxRange(exact) <= NSMaxRange(run.rendered),
           rendered.substring(with: exact) == source.substring(with: piece) {
            return exact
        }
        // Look for the marked text in the run, nearest where it should sit.
        let needle = source.substring(with: piece)
        let slack = abs(run.source.length - run.rendered.length) + needle.utf16.count
        let estimate = run.rendered.location + min(offset, run.rendered.length)
        let nearStart = max(run.rendered.location, estimate - slack)
        let near = NSRange(location: nearStart, length: NSMaxRange(run.rendered) - nearStart)
        var found = rendered.range(of: needle, options: [], range: near)
        if found.location == NSNotFound { found = rendered.range(of: needle, options: [], range: run.rendered) }
        if found.location != NSNotFound { return found }
        // Scaled into the run.
        let scale = Double(run.rendered.length) / Double(max(1, run.source.length))
        let start = run.rendered.location + min(run.rendered.length, Int((Double(offset) * scale).rounded(.down)))
        let end = run.rendered.location
            + min(run.rendered.length, Int((Double(offset + piece.length) * scale).rounded(.up)))
        return end > start ? NSRange(location: start, length: end - start) : nil
    }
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
