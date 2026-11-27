import AppKit
import Combine
import LineformCore

/// The read-aloud word highlight in Read (not Split's preview): the word being spoken sits on the
/// blue highlighter, drawn behind the text like a selection (`HighlighterSelectionDrawing`,
/// measured over visible lines only), never in the text storage. The page follows the spoken
/// line; a scroll the reader makes stops following (the highlight keeps moving), and any speech
/// control resumes it (`SpeechController`). With Line focus on, the band follows the voice.
@MainActor
final class ReadSpokenWordState {
    var cancellables: Set<AnyCancellable> = []
    weak var controller: SpeechController?
    var locator: ReadWordLocator?
    var readingID = -1
    /// The rendered range of the word on the highlighter, and its strokes now.
    var wordRange: NSRange?
    var lines: [HighlighterSelection.Line] = []
    /// The top of the line last followed, so each new spoken line moves once.
    var followedLineTop: CGFloat?
}

extension MarkdownPreviewTextView {
    /// Connects (or disconnects) the window's read-aloud.
    func connectSpeech(_ controller: SpeechController?) {
        guard spokenWord.controller !== controller else { return }
        spokenWord.cancellables.removeAll()
        spokenWord.controller = controller
        guard let controller else {
            showSpokenWord(nil)
            return
        }
        controller.$spokenRange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateSpokenWord() }
            .store(in: &spokenWord.cancellables)
        controller.$isFollowing
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] following in
                guard following, let self else { return }
                self.spokenWord.followedLineTop = nil
                self.followSpokenWord()
            }
            .store(in: &spokenWord.cancellables)
    }

    /// The word the voice is on, located in this render, or nil (off, not Read, stale text,
    /// not found).
    private func currentSpokenWordRange() -> NSRange? {
        guard isReadMode, profileForDrawing.wordHighlightEnabled,
              let controller = spokenWord.controller, controller.state != .idle,
              let map = controller.spokenMap, let spoken = controller.spokenRange,
              let rendered = textStorage, rendered.length > 0,
              controller.spokenDocumentText == renderedSourceText
        else { return nil }
        if spokenWord.locator == nil { spokenWord.locator = ReadWordLocator(rendered: rendered) }
        if spokenWord.readingID != controller.readingID {
            spokenWord.readingID = controller.readingID
            spokenWord.locator?.reset()
            spokenWord.followedLineTop = nil
        }
        return spokenWord.locator?.renderedRange(forSpokenRange: spoken, in: map)
    }

    /// A new word: draw it and follow its line.
    func updateSpokenWord() {
        let range = currentSpokenWordRange()
        // Pause keeps the word; a word not found clears the highlight.
        showSpokenWord(range)
        followSpokenWord()
    }

    /// Re-measures the strokes for the visible lines (after a scroll or a layout change).
    func refreshSpokenWordStrokes() {
        guard spokenWord.wordRange != nil else { return }
        showSpokenWord(spokenWord.wordRange)
    }

    /// A render replaced the text: the index is rebuilt for the new one.
    func spokenWordTextDidChange() {
        spokenWord.locator = nil
        spokenWord.readingID = -1
        showSpokenWord(nil)
    }

    private func showSpokenWord(_ range: NSRange?) {
        let old = spokenWord.lines
        spokenWord.wordRange = range
        spokenWord.lines = range.map { HighlighterSelectionDrawing.lines(for: [$0], in: self) } ?? []
        HighlighterSelectionDrawing.invalidate(changedFrom: old, to: spokenWord.lines, in: self)
    }

    /// Draws the word's highlighter behind the text (from `drawBackground`).
    func drawSpokenWord(in rect: NSRect) {
        guard !spokenWord.lines.isEmpty else { return }
        HighlighterSelectionDrawing.draw(spokenWord.lines, theme: Theme.theme(for: profileForDrawing), dirtyRect: rect)
    }

    /// The page follows the spoken line: into the Line focus band when it is on, otherwise back
    /// into view near the top when the line would leave it.
    private func followSpokenWord() {
        guard let controller = spokenWord.controller, controller.isFollowing,
              let range = spokenWord.wordRange, let layoutManager,
              let line = ReadLineFragments.fragment(atCharacter: range.location, layoutManager: layoutManager),
              let clip = enclosingScrollView?.contentView
        else { return }
        guard spokenWord.followedLineTop.map({ abs($0 - line.minY) > 0.5 }) ?? true else { return }
        if lineFocusLineCount > 0 {
            spokenWord.followedLineTop = line.minY
            isFollowingVoice = true
            moveLineFocus(toAnchor: line.minY)
            isFollowingVoice = false
            return
        }
        let lineInView = line.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        let visible = clip.bounds
        spokenWord.followedLineTop = line.minY
        guard lineInView.minY < visible.minY || lineInView.maxY > visible.maxY else { return }
        let maximumY = max(0, frame.height - visible.height)
        let target = NSPoint(x: visible.minX, y: min(max(0, lineInView.minY - 48), maximumY))
        isFollowingVoice = true
        if EditorMotionPolicy.usesAnimatedTransitions(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                clip.animator().setBoundsOrigin(target)
            } completionHandler: { [weak self] in
                self?.enclosingScrollView?.reflectScrolledClipView(clip)
                self?.isFollowingVoice = false
            }
        } else {
            clip.setBoundsOrigin(target)
            enclosingScrollView?.reflectScrolledClipView(clip)
            isFollowingVoice = false
        }
    }

    /// A scroll the reader started (trackpad, wheel, scroller): following stops.
    func readerStartedScrolling() {
        guard !isFollowingVoice else { return }
        spokenWord.controller?.stopFollowing()
    }
}
