import Combine
import LineformCore
import UIKit

/// The read-aloud word highlight in Read (not Preview's lower pane), the Mac's: the word being
/// spoken sits on the highlighter, the same drawing as a selection (`HighlighterSelectionView`
/// under the text, measured over visible lines only), never in the text storage. The page
/// follows the spoken line; a drag stops following (the highlight keeps moving) and the Read
/// Aloud pill's status area resumes it. With Line focus on, the band follows the voice.
@MainActor
final class ReadSpokenWordState {
    var cancellables: Set<AnyCancellable> = []
    weak var controller: SpeechController?
    var locator: ReadWordLocator?
    var readingID = -1
    var wordRange: NSRange?
    var view: HighlighterSelectionView?
    var followedLineTop: CGFloat?
    var isFollowingVoice = false
    /// Write only: the reading whose document text was checked against the editor's, and the
    /// answer (an edit while reading clears it), so the text is compared once per reading.
    var checkedReadingID = -1
    var textMatches = false
    var drawnOrigin: CGPoint = .zero
    var drawnSize: CGSize = .zero
}

extension LineformReadView {
    /// Connects (or disconnects) the read-aloud.
    func connectSpeech(_ controller: SpeechController?) {
        let spoken = state.spokenWord
        guard spoken.controller !== controller else { return }
        spoken.cancellables.removeAll()
        spoken.controller = controller
        guard let controller else {
            showSpokenWord(nil)
            return
        }
        controller.$spokenRange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateSpokenWord() }
            .store(in: &spoken.cancellables)
        controller.$isFollowing
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] following in
                guard following, let self else { return }
                self.state.spokenWord.followedLineTop = nil
                self.followSpokenWord()
            }
            .store(in: &spoken.cancellables)
    }

    /// The word the voice is on in this render, or nil (off, not Read, stale text, not found).
    private func currentSpokenWordRange() -> NSRange? {
        let spoken = state.spokenWord
        guard state.isReadMode, state.profile.wordHighlightEnabled,
              let controller = spoken.controller, controller.state != .idle,
              let map = controller.spokenMap, let range = controller.spokenRange,
              textStorage.length > 0, controller.spokenDocumentText == state.renderedText
        else { return nil }
        if spoken.locator == nil { spoken.locator = ReadWordLocator(rendered: textStorage) }
        if spoken.readingID != controller.readingID {
            spoken.readingID = controller.readingID
            spoken.locator?.reset()
            spoken.followedLineTop = nil
        }
        let found = spoken.locator?.renderedRange(forSpokenRange: range, in: map)
        return found
    }

    func updateSpokenWord() {
        showSpokenWord(currentSpokenWordRange())
        followSpokenWord()
    }

    /// The rendered word on the highlighter now (tests).
    var spokenWordRange: NSRange? { state.spokenWord.wordRange }

    /// A render replaced the text: the index is rebuilt for the new one.
    func spokenWordTextDidChange() {
        state.spokenWord.locator = nil
        state.spokenWord.readingID = -1
        showSpokenWord(nil)
    }

    /// Re-measures the strokes for the visible lines (after a scroll or a layout change).
    func refreshSpokenWordStrokes() {
        guard state.spokenWord.wordRange != nil else { return }
        showSpokenWord(state.spokenWord.wordRange)
    }

    private func showSpokenWord(_ range: NSRange?) {
        state.spokenWord.wordRange = range
        guard let range else {
            state.spokenWord.view?.show([], fill: nil, separate: true)
            return
        }
        let view = state.spokenWord.view ?? {
            let made = HighlighterSelectionView(frame: .zero)
            state.spokenWord.view = made
            return made
        }()
        // Under the text, above the table rules.
        if view.superview !== self {
            if let grid = state.tableGridView, grid.superview === self { insertSubview(view, aboveSubview: grid) } else { insertSubview(view, at: 0) }
        }
        view.frame = CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: max(contentSize.height, bounds.height))
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        let visible = bounds.insetBy(dx: 0, dy: -HighlighterSelection.verticalReach * 4).offsetBy(dx: -origin.x, dy: -origin.y)
        let lines = HighlighterSelectionLayout.lines(selection: range, layoutManager: layoutManager,
                                                     textContainer: textContainer, visibleRect: visible, origin: origin)
        let theme = Theme.theme(for: state.profile)
        let increased = theme.increasesContrast
            || traitCollection.accessibilityContrast == .high || UIAccessibility.isDarkerSystemColorsEnabled
        view.show(lines.map { HighlighterSelection.path(for: $0) },
                  fill: HighlighterSelection.fillColor(for: theme, increasedContrast: increased).cgColor,
                  separate: HighlighterSelection.darkensOverlaps(increasedContrast: increased))
    }

    /// The page follows the spoken line: into the Line focus band when it is on, otherwise back
    /// into view near the top when the line would leave it. Reduce Motion jumps.
    private func followSpokenWord() {
        let spoken = state.spokenWord
        guard let controller = spoken.controller, controller.isFollowing, let range = spoken.wordRange,
              let line = ReadLineFragments.fragment(atCharacter: range.location, layoutManager: layoutManager)
        else { return }
        guard spoken.followedLineTop.map({ abs($0 - line.minY) > 0.5 }) ?? true else { return }
        spoken.followedLineTop = line.minY
        spoken.isFollowingVoice = true
        defer { spoken.isFollowingVoice = false }
        if lineFocusLineCount > 0 {
            moveLineFocus(toAnchor: line.minY)
            return
        }
        let top = line.minY + textContainerInset.top
        let visibleTop = contentOffset.y + adjustedContentInset.top
        let visibleBottom = contentOffset.y + bounds.height - adjustedContentInset.bottom
        guard top < visibleTop || top + line.height > visibleBottom else { return }
        let minimum = -adjustedContentInset.top
        let maximum = max(minimum, contentSize.height + adjustedContentInset.bottom - bounds.height)
        let target = min(max(minimum, top - adjustedContentInset.top - 48), maximum)
        setContentOffset(CGPoint(x: contentOffset.x, y: target), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// A drag the reader started: following stops.
    func readerStartedScrolling() {
        guard !state.spokenWord.isFollowingVoice else { return }
        state.spokenWord.controller?.stopFollowing()
    }
}
