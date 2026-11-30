import Combine
import LineformCore
import UIKit

/// Read Aloud's word highlight in Write: the word being spoken sits on the highlighter in the
/// Markdown source, the same drawing as Read's (`HighlighterSelectionView` under the text,
/// visible lines only), never in the text storage. The word is found inside its own source line
/// (`ReadWordLocator(sourceText:)`). The page follows the spoken line; a drag stops following and
/// the Read Aloud pill's status area resumes it. An edit while reading hides the highlight for
/// the rest of that reading (the words no longer sit where the voice's map says).
extension LineformTextView.State {
    /// Made on first use (no stored defaults on the text view's state path).
    @MainActor var spokenWord: ReadSpokenWordState {
        if let made = spokenWordStore { return made }
        let made = ReadSpokenWordState()
        spokenWordStore = made
        return made
    }
}

extension LineformTextView {
    /// Connects (or disconnects) the read-aloud.
    func connectSpeech(_ controller: SpeechController?) {
        let spoken = state.spokenWord
        guard spoken.controller !== controller else { return }
        spoken.cancellables.removeAll()
        spoken.controller = controller
        guard let controller else {
            showEditorSpokenWord(nil)
            return
        }
        controller.$spokenRange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateEditorSpokenWord() }
            .store(in: &spoken.cancellables)
        controller.$isFollowing
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] following in
                guard following, let self else { return }
                self.state.spokenWord.followedLineTop = nil
                self.followEditorSpokenWord()
            }
            .store(in: &spoken.cancellables)
    }

    /// The word the voice is on in the source, or nil (off, idle, edited, not found).
    private func currentEditorSpokenWordRange() -> NSRange? {
        let spoken = state.spokenWord
        guard profile.wordHighlightEnabled,
              let controller = spoken.controller, controller.state != .idle,
              let map = controller.spokenMap, let range = controller.spokenRange,
              let documentText = controller.spokenDocumentText, textStorage.length > 0
        else { return nil }
        if spoken.readingID != controller.readingID {
            spoken.readingID = controller.readingID
            spoken.locator = nil
            spoken.followedLineTop = nil
        }
        if spoken.checkedReadingID != controller.readingID {
            spoken.checkedReadingID = controller.readingID
            spoken.textMatches = (documentText as NSString).length == textStorage.length && documentText == text
        }
        guard spoken.textMatches else { return nil }
        if spoken.locator == nil { spoken.locator = ReadWordLocator(sourceText: text) }
        return spoken.locator?.renderedRange(forSpokenRange: range, in: map)
    }

    func updateEditorSpokenWord() {
        showEditorSpokenWord(currentEditorSpokenWordRange())
        followEditorSpokenWord()
    }

    /// The source word on the highlighter now (tests).
    var editorSpokenWordRange: NSRange? { state.spokenWord.wordRange }

    /// An edit: the reading's map no longer matches this text.
    func spokenWordEditorTextDidChange() {
        let spoken = state.spokenWord
        guard spoken.controller != nil else { return }
        spoken.textMatches = false
        spoken.locator = nil
        if spoken.wordRange != nil { showEditorSpokenWord(nil) }
    }

    /// The profile changed (the eye toggled, a theme): redraw or hide.
    func spokenWordProfileDidChange() {
        guard state.spokenWord.controller != nil else { return }
        showEditorSpokenWord(currentEditorSpokenWordRange())
    }

    /// From `layoutSubviews`: a scroll or a new layout re-measures the visible strokes.
    func refreshSpokenWordIfScrolled() {
        let spoken = state.spokenWord
        guard let range = spoken.wordRange else { return }
        guard bounds.origin != spoken.drawnOrigin || bounds.size != spoken.drawnSize else { return }
        showEditorSpokenWord(range)
    }

    private func showEditorSpokenWord(_ range: NSRange?) {
        let spoken = state.spokenWord
        spoken.wordRange = range
        guard let range, NSMaxRange(range) <= textStorage.length else {
            spoken.wordRange = nil
            spoken.view?.show([], fill: nil, separate: true)
            return
        }
        let view = spoken.view ?? {
            let made = HighlighterSelectionView(frame: .zero)
            spoken.view = made
            return made
        }()
        // Under the text and the selection's strokes.
        if view.superview !== self {
            if let selection = highlighterSelectionView, selection.superview === self {
                insertSubview(view, belowSubview: selection)
            } else {
                insertSubview(view, at: 0)
            }
        }
        spoken.drawnOrigin = bounds.origin
        spoken.drawnSize = bounds.size
        let theme = Theme.theme(for: profile)
        let increased = theme.increasesContrast
            || traitCollection.accessibilityContrast == .high || UIAccessibility.isDarkerSystemColorsEnabled
        view.show(highlighterSelectionLines(for: range).map { HighlighterSelection.path(for: $0) },
                  fill: HighlighterSelection.fillColor(for: theme, increasedContrast: increased).cgColor,
                  separate: HighlighterSelection.darkensOverlaps(increasedContrast: increased))
    }

    /// The page follows the spoken line back into view when it would leave it. Reduce Motion
    /// jumps. Never while the reader has the keyboard up and is typing (an edit hides the word).
    private func followEditorSpokenWord() {
        let spoken = state.spokenWord
        guard let controller = spoken.controller, controller.isFollowing, let range = spoken.wordRange else { return }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: range.location, length: max(range.length, 1)),
                                              actualCharacterRange: nil)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        guard spoken.followedLineTop.map({ abs($0 - line.minY) > 0.5 }) ?? true else { return }
        spoken.followedLineTop = line.minY
        let top = line.minY + textContainerInset.top
        let visibleTop = contentOffset.y + adjustedContentInset.top
        let visibleBottom = contentOffset.y + bounds.height - adjustedContentInset.bottom
        guard top < visibleTop || top + line.height > visibleBottom else { return }
        spoken.isFollowingVoice = true
        defer { spoken.isFollowingVoice = false }
        let minimum = -adjustedContentInset.top
        let maximum = max(minimum, contentSize.height + adjustedContentInset.bottom - bounds.height)
        let target = min(max(minimum, top - adjustedContentInset.top - 48), maximum)
        setContentOffset(CGPoint(x: contentOffset.x, y: target), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// A drag the writer started: following stops.
    func writerStartedScrolling() {
        guard !state.spokenWord.isFollowingVoice else { return }
        state.spokenWord.controller?.stopFollowing()
    }
}
