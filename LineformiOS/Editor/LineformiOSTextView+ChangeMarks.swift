import LineformCore
import UIKit

/// The change marks in Write (change-marks spec §2.2, §2.6, §4): the open document's
/// `DocumentChangeMarks`, drawn by the editor.
///
/// - **Orange** (text a reload changed): calm highlighter strokes in `ChangeMarkPalette.orangeFill`,
///   the same shape as the blue selection (`HighlighterSelection.path`), in their own
///   `HighlighterSelectionView` UNDER the text and under the blue selection, from TextKit 1 line
///   fragments, over the visible lines only. Never in the text storage. Hidden while History mode
///   or an AI review is up; back when it ends.
/// - **Lighter AI ink** (text accepted from an AI suggestion): a `.foregroundColor` display
///   attribute, `ChangeMarkPalette.aiText`, laid by each token-styling pass after the token colours
///   and inside the same scope (styling already writes colours there; the string and the file
///   never change).
/// - **Typing.** The storage hook (the same `didProcessEditing` History listens to) shifts the
///   marks through `DocumentChangeMarks.applyEdit`: typed text is never orange, an edit in an AI
///   word drops that word, undoing an accept removes its ink. A whole-text replacement (open,
///   reload, swap) is the document's business, never an edit.
extension LineformTextView: ChangeMarksDisplaying {
    /// The open document's marks (`MarkdownEditor` hands them over). Weak: the document owns them.
    var changeMarks: DocumentChangeMarks? {
        get { state.changeMarks }
        set {
            guard newValue !== state.changeMarks else { return }
            state.changeMarks = newValue
            newValue?.display = self
            changeMarksDidChange()
        }
    }

    func observeTextStorageForChangeMarks() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textStorageDidProcessEditingForChangeMarks(_:)),
            name: NSTextStorage.didProcessEditingNotification,
            object: textStorage
        )
    }

    @objc private func textStorageDidProcessEditingForChangeMarks(_ notification: Notification) {
        let storage = textStorage
        guard storage.editedMask.contains(.editedCharacters), let marks = state.changeMarks else { return }
        defer { setNeedsChangeMarksRedraw() }
        // Open, reload and swap set the marks themselves.
        guard !state.isReplacingWholeText else { return }
        let edited = storage.editedRange
        let before = NSRange(location: edited.location, length: edited.length - storage.changeInLength)
        guard edited.location != NSNotFound, before.length >= 0 else {
            marks.clear(textLength: storage.length)
            return
        }
        marks.applyEdit(in: before, replacementLength: edited.length, newText: storage.string as NSString)
    }

    /// The document's marks changed (a reload's diff arrived, an accept, a clear): the ink for
    /// the styled window now, the strokes on the next layout pass.
    func changeMarksDidChange() {
        applyAIInk(in: lastHighlightedTokenRange)
        setNeedsChangeMarksRedraw()
        setNeedsQuoteBarsRedraw()
    }

    /// The AI's accepted text, from `AIActionController` once every edit of an accept landed.
    func noteAIAuthored(_ ranges: TextMarks) {
        guard let marks = state.changeMarks, !ranges.isEmpty else { return }
        marks.addAI(ranges, textLength: textStorage.length)
    }

    // MARK: - Lighter AI ink

    /// Lays the AI ink over the AI marks inside `scope` (nil: the whole text), after the token
    /// colours. Nothing when the marks describe another text.
    func applyAIInk(in scope: NSRange?) {
        guard let marks = state.changeMarks else { return }
        let length = textStorage.length
        let ai = marks.marks(forTextLength: length).ai
        guard !ai.isEmpty else { return }
        let window = scope.map { NSIntersectionRange($0, NSRange(location: 0, length: length)) }
            ?? NSRange(location: 0, length: length)
        let ranges = ai.ranges(intersecting: window)
        guard !ranges.isEmpty else { return }
        let ink = ChangeMarkPalette.aiText(for: Theme.theme(for: profile))
        textStorage.beginEditing()
        for range in ranges { textStorage.addAttribute(.foregroundColor, value: ink, range: range) }
        textStorage.endEditing()
    }

    // MARK: - Orange

    /// The next layout pass re-measures the orange strokes.
    func setNeedsChangeMarksRedraw() {
        state.needsChangeMarksRedraw = true
        setNeedsLayout()
    }

    /// The orange runs shown now: none in History mode or during an AI review (each draws only
    /// itself), and none when the marks describe another text.
    var shownChangedMarks: TextMarks {
        guard !state.isShowingHistoryMode, !state.isAIReviewActive, let marks = state.changeMarks else { return TextMarks() }
        return marks.marks(forTextLength: textStorage.length).changed
    }

    /// From `layoutSubviews`, after super: redraws when asked, or when a scroll uncovered new lines
    /// while orange is shown.
    func redrawChangeMarksIfNeeded() {
        let origin = bounds.origin
        let marks = shownChangedMarks
        guard state.needsChangeMarksRedraw
            || (!marks.isEmpty && origin != state.changeMarksDrawnOrigin) else { return }
        state.needsChangeMarksRedraw = false
        state.changeMarksDrawnOrigin = origin
        guard !marks.isEmpty else {
            state.changeMarksView?.show([], fill: nil, separate: true)
            return
        }
        let inset = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let visible = bounds.insetBy(dx: 0, dy: -HighlighterSelection.verticalReach * 4)
            .offsetBy(dx: -inset.x, dy: -inset.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let paths = marks.ranges(intersecting: characters).flatMap { run in
            highlighterSelectionLines(for: run).map { HighlighterSelection.path(for: $0) }
        }
        let view = changeMarksViewPlacedBehindText()
        let theme = Theme.theme(for: profile)
        let increased = theme.increasesContrast
            || traitCollection.accessibilityContrast == .high || UIAccessibility.isDarkerSystemColorsEnabled
        view.show(paths, fill: ChangeMarkPalette.orangeFill(for: theme, increasedContrast: increased).cgColor,
                  separate: HighlighterSelection.darkensOverlaps(increasedContrast: increased))
    }

    /// The orange stroke view (tests).
    var changeMarksView: HighlighterSelectionView? { state.changeMarksView }

    /// Under the text and under the blue selection, above the Reading Ruler and History's wash.
    private func changeMarksViewPlacedBehindText() -> HighlighterSelectionView {
        let view = state.changeMarksView ?? {
            let made = HighlighterSelectionView(frame: .zero)
            state.changeMarksView = made
            return made
        }()
        let below = [historyWashView, readingRulerView].compactMap { $0 }.first { $0.superview === self }
        if let below, let index = subviews.firstIndex(of: below) {
            if subviews.firstIndex(of: view) != index + 1 { insertSubview(view, aboveSubview: below) }
        } else if subviews.first !== view {
            insertSubview(view, at: 0)
        }
        // The blue selection stays above.
        if let selection = highlighterSelectionView, selection.superview === self,
           let mine = subviews.firstIndex(of: view), let theirs = subviews.firstIndex(of: selection), theirs < mine {
            insertSubview(selection, aboveSubview: view)
        }
        return view
    }
}
