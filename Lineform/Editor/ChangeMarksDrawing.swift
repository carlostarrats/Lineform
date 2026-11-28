import AppKit
import LineformCore

/// The change marks in the Mac editor (change-marks spec §2, §4; record item 10).
///
/// - **Orange** ("changed outside Lineform while open") is painted in `drawBackground(in:)` like the
///   highlighter selection (`HighlighterSelectionDrawing`): behind the glyphs, UNDER the blue
///   selection, measured over the visible lines only. Never a text-storage or temporary attribute.
/// - **The lighter AI ink** is a layout-manager temporary `.foregroundColor` over the visible
///   window, like History's receded ink, so it never reaches the text storage, undo or the file.
///   History mode owns the temporary foreground (it removes it over the whole text), so the AI ink
///   is not drawn while History mode is up and comes back when it ends.
/// - Neither draws while History mode or an AI review is up: each of those draws only itself.
///
/// The marks themselves live in the document's `DocumentChangeMarks` (per tab, kept across
/// switches, dropped on close) and follow every edit from `shouldChangeText` — the one source of
/// user edits — trimmed to the span that really changed.
extension LineformTextView: ChangeMarksDisplaying {
    /// Points the editor at the shown document's marks.
    func attachChangeMarks(_ marks: DocumentChangeMarks?) {
        guard marks !== changeMarksStorage else { return }
        if let old = changeMarksStorage, old.editor === self { old.editor = nil }
        changeMarksStorage = marks
        marks?.editor = self
        pendingChangeMarkEdits = []
        changeMarksDidChange()
    }

    func changeMarksDidChange() {
        needsDisplay = true
        refreshAIInk()
    }

    /// From `shouldChangeText`, once AppKit allowed the edit: remembered, in the coordinates of
    /// the text before it, until `didChangeText` has the new text.
    func noteChangeMarkEdit(_ range: NSRange, replacement: String) {
        guard let marks = changeMarksStorage, !marks.isEmpty else { return }
        pendingChangeMarkEdits.append(DocumentChangeMarks.minimalEdit(in: range, replacement: replacement, of: string as NSString))
    }

    /// From `didChangeText`: the marks follow the edits that just landed. A change of length no
    /// edit explained (a direct storage write) clears them rather than leave one on wrong text.
    func applyPendingChangeMarkEdits() {
        guard let marks = changeMarksStorage else { return }
        let text = string as NSString
        let edits = pendingChangeMarkEdits
        pendingChangeMarkEdits = []
        for edit in edits {
            marks.applyEdit(in: edit.range, replacementLength: edit.replacementLength, newText: text)
        }
        if marks.textLength != text.length { marks.clear(textLength: text.length) }
    }

    private var changeMarksAreShown: Bool {
        historyDisplay == nil && !isAIReviewActive
    }

    /// The orange runs shown now (the Changed text rotor): none in History mode or an AI review.
    var shownChangedRanges: [NSRange] {
        guard changeMarksAreShown, let marks = changeMarksStorage, !marks.changed.isEmpty else { return [] }
        return marks.marks(forTextLength: (string as NSString).length).changed.ranges
    }

    /// The visible characters, without forcing layout of the whole container.
    private var changeMarksVisibleWindow: NSRange? {
        guard let layoutManager, let textContainer else { return nil }
        let rect = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
            .insetBy(dx: 0, dy: -HighlighterSelection.verticalReach * 4)
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// The orange runs on screen, under the blue selection (`drawBackground` calls this first).
    func drawChangeMarks(in rect: NSRect) {
        guard changeMarksAreShown, let marks = changeMarksStorage, !marks.changed.isEmpty,
              let window = changeMarksVisibleWindow else { return }
        let ranges = marks.marks(forTextLength: (string as NSString).length).changed.ranges(intersecting: window)
        guard !ranges.isEmpty else { return }
        let theme = Theme.theme(for: appliedReadingProfile)
        let increased = HighlighterSelectionDrawing.increasedContrast || theme.increasesContrast
        HighlighterSelectionDrawing.draw(
            HighlighterSelectionDrawing.lines(for: ranges, in: self),
            fill: ChangeMarkPalette.orangeFill(for: theme, increasedContrast: increased),
            increasedContrast: increased,
            dirtyRect: rect
        )
    }

    /// Re-inks the AI text in the visible window (+ the highlighting margin): after a marks
    /// change, an edit, a scroll past the inked window, a theme change, or History mode ending.
    func refreshAIInk() {
        guard let layoutManager else { return }
        let length = (string as NSString).length
        if let inked = aiInkRange {
            let clamped = NSIntersectionRange(inked, NSRange(location: 0, length: length))
            if clamped.length > 0 { layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: clamped) }
            aiInkRange = nil
        }
        // History mode owns the temporary foreground; a review shows only itself.
        guard changeMarksAreShown, let marks = changeMarksStorage, !marks.ai.isEmpty,
              let visible = changeMarksVisibleWindow else { return }
        let start = max(0, visible.location - Self.highlightMargin)
        let end = min(length, NSMaxRange(visible) + Self.highlightMargin)
        let window = NSRange(location: start, length: max(0, end - start))
        let ranges = marks.marks(forTextLength: length).ai.ranges(intersecting: window)
        guard !ranges.isEmpty else { return }
        let ink = ChangeMarkPalette.aiText(for: Theme.theme(for: appliedReadingProfile))
        for range in ranges {
            layoutManager.addTemporaryAttribute(.foregroundColor, value: ink, forCharacterRange: range)
        }
        aiInkRange = window
    }

    /// A scroll: re-ink only when the view left the inked window.
    func refreshAIInkAfterScrollIfNeeded() {
        guard let marks = changeMarksStorage, !marks.ai.isEmpty, changeMarksAreShown else { return }
        if let inked = aiInkRange, let visible = changeMarksVisibleWindow,
           visible.location >= inked.location, NSMaxRange(visible) <= NSMaxRange(inked) {
            return
        }
        refreshAIInk()
    }

    /// An accept landed (`AIActionController`, after `applyAIEdits` applied every edit).
    func noteAIAuthored(_ ranges: TextMarks) {
        changeMarksStorage?.addAI(ranges, textLength: (string as NSString).length)
    }
}

// MARK: - Read and Split's preview

/// The preview's copy of the marks, in RENDERED coordinates (`ReadSourceMarkMapper`, through the
/// `.sourceSpan` the renderer puts on every run).
@MainActor
final class ReadChangeMarksState {
    weak var marks: DocumentChangeMarks?
    var liveText = ""
    var shows = true
    var needsMapping = true
    /// The orange runs in the render on screen.
    var renderedChanged = TextMarks()
    /// The rendered AI ink now applied (temporary attributes on the preview's layout manager).
    var inkedAI = TextMarks()
}

/// The change marks in Read and Split's preview (change-marks spec §4): orange painted behind the
/// text after the table rules, measured over the visible lines only; the AI ink as a layout-manager
/// temporary `.foregroundColor`. Mapped only when the render on screen is of the text the marks
/// describe; while the preview waits for its debounced render it keeps drawing the marks that
/// match the render it shows.
extension MarkdownPreviewTextView: ChangeMarksDisplaying {
    func setChangeMarks(_ marks: DocumentChangeMarks?, liveText: String, shows: Bool) {
        let state = changeMarksState
        if state.marks !== marks {
            if let old = state.marks, old.preview === self { old.preview = nil }
            state.marks = marks
            marks?.preview = self
            state.needsMapping = true
        }
        if state.shows != shows { state.shows = shows; state.needsMapping = true }
        if state.liveText != liveText { state.liveText = liveText; state.needsMapping = true }
        updateChangeMarks()
    }

    func changeMarksDidChange() {
        changeMarksState.needsMapping = true
        updateChangeMarks()
    }

    /// A render replaced the storage: its temporary ink went with the old layout.
    func changeMarksRenderDidReplaceText() {
        navigationItemsCache.invalidate()
        changeMarksState.inkedAI = TextMarks()
        changeMarksState.needsMapping = true
    }

    private func updateChangeMarks() {
        let state = changeMarksState
        guard state.needsMapping else { return }
        guard let marks = state.marks, state.shows, !marks.isEmpty else {
            state.needsMapping = false
            showRenderedChangeMarks(changed: TextMarks(), ai: TextMarks())
            return
        }
        guard let source = renderedSourceText, let textStorage else { return }
        let sourceText = source as NSString
        // Only when the render on screen is of the text the marks describe; otherwise the marks
        // that match this render stay until the next one.
        guard marks.textLength == sourceText.length, source.utf16.elementsEqual(state.liveText.utf16) else { return }
        state.needsMapping = false
        let current = marks.marks(forTextLength: sourceText.length)
        showRenderedChangeMarks(
            changed: ReadSourceMarkMapper.renderedRanges(for: current.changed, source: sourceText, rendered: textStorage),
            ai: ReadSourceMarkMapper.renderedRanges(for: current.ai, source: sourceText, rendered: textStorage)
        )
    }

    private func showRenderedChangeMarks(changed: TextMarks, ai: TextMarks) {
        let state = changeMarksState
        if state.renderedChanged != changed {
            state.renderedChanged = changed
            needsDisplay = true
        }
        guard state.inkedAI != ai, let layoutManager else { return }
        let length = textStorage?.length ?? 0
        for range in state.inkedAI.clamped(toLength: length).ranges {
            layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        }
        let ink = ChangeMarkPalette.aiText(for: Theme.theme(for: profileForDrawing))
        for range in ai.clamped(toLength: length).ranges {
            layoutManager.addTemporaryAttribute(.foregroundColor, value: ink, forCharacterRange: range)
        }
        state.inkedAI = ai
    }

    /// The orange behind the text (from `drawBackground`, after the table rules).
    func drawChangeMarks(in rect: NSRect) {
        let changed = changeMarksState.renderedChanged
        guard !changed.isEmpty, let window = visibleCharacterRange() else { return }
        let length = textStorage?.length ?? 0
        let ranges = changed.clamped(toLength: length).ranges(intersecting: window)
        guard !ranges.isEmpty else { return }
        let theme = Theme.theme(for: profileForDrawing)
        let increased = HighlighterSelectionDrawing.increasedContrast || theme.increasesContrast
        HighlighterSelectionDrawing.draw(
            HighlighterSelectionDrawing.lines(for: ranges, in: self),
            fill: ChangeMarkPalette.orangeFill(for: theme, increasedContrast: increased),
            increasedContrast: increased,
            dirtyRect: rect
        )
    }
}

/// Margin bars in Write, behind the glyphs (owner, 2026-11-28; iPhone's
/// `LineformiOSTextView+QuoteBars`): the thin grey bar beside a blockquote's lines (the token pass
/// marks the `>` markers with `.quoteDepth`), and the purple bar beside accepted AI text. Measured
/// over the dirty rect only; nothing is written to the text.
extension LineformTextView {
    /// The quote bar's distance left of the line's leading edge.
    static let quoteBarGap: CGFloat = 10
    /// The AI change bar's distance left of the text (outside a quote's bar).
    static let aiChangeBarGap: CGFloat = 12

    func drawMarginBars(in rect: NSRect) {
        guard let layoutManager, let textContainer, let storage = textStorage, storage.length > 0 else { return }
        let origin = textContainerOrigin
        let visible = rect.insetBy(dx: 0, dy: -40).offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let theme = Theme.theme(for: appliedReadingProfile)

        let lines = QuoteBarLayout.lines(in: characters, layoutManager: layoutManager)
        if !lines.isEmpty {
            theme.textColor.withAlphaComponent(QuoteBarLayout.inkAlpha).setFill()
            for line in lines {
                NSRect(x: origin.x + line.rect.minX - Self.quoteBarGap, y: origin.y + line.rect.minY,
                       width: QuoteBarLayout.width, height: line.rect.height).fill()
            }
        }

        guard historyDisplay == nil, !isAIReviewActive, let marks = changeMarksStorage else { return }
        let ai = marks.marks(forTextLength: storage.length).ai
        guard !ai.isEmpty else { return }
        var bars: [NSRect] = []
        for range in AIChangeList.changes(ai, in: storage.string as NSString) {
            let shown = NSIntersectionRange(range, characters)
            guard shown.length > 0 else { continue }
            let changeGlyphs = layoutManager.glyphRange(forCharacterRange: shown, actualCharacterRange: nil)
            layoutManager.enumerateLineFragments(forGlyphRange: changeGlyphs) { _, used, _, _, _ in
                if let last = bars.last, abs(last.maxY - used.minY) < 30 {
                    bars[bars.count - 1] = last.union(NSRect(x: 0, y: used.minY, width: 1, height: used.height))
                } else {
                    bars.append(NSRect(x: 0, y: used.minY, width: 1, height: used.height))
                }
            }
        }
        guard !bars.isEmpty else { return }
        ChangeMarkPalette.aiUnderline(for: theme).setFill()
        for bar in bars {
            NSBezierPath(roundedRect: NSRect(x: origin.x - Self.aiChangeBarGap, y: origin.y + bar.minY,
                                             width: QuoteBarLayout.aiWidth, height: bar.height),
                         xRadius: 1, yRadius: 1).fill()
        }
    }
}
