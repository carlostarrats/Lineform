import AppKit
import Combine
import LineformCore

/// Direct AppKit-to-AppKit bridge for Split scrolling. The bounds notification from one pane
/// moves the other pane in the same event turn; routing this through SwiftUI state makes Preview
/// visibly trail the gesture by one or more update cycles.
@MainActor
final class SplitScrollSynchronizer: ObservableObject {
    weak var editor: LineformTextView?
    weak var preview: MarkdownPreviewTextView?
    var isLinked = true
    private var isApplyingLinkedScroll = false

    func connect(editor: LineformTextView) {
        self.editor = editor
    }

    func disconnect(editor: LineformTextView) {
        guard self.editor === editor else { return }
        self.editor = nil
    }

    func connect(preview: MarkdownPreviewTextView) {
        self.preview = preview
    }

    func disconnect(preview: MarkdownPreviewTextView) {
        guard self.preview === preview else { return }
        self.preview = nil
    }

    func editorDidScroll(from source: LineformTextView) {
        guard editor === source else { return }
        synchronizeOrigin(from: source, to: preview)
    }

    func previewDidScroll(from source: MarkdownPreviewTextView) {
        guard preview === source else { return }
        synchronizeOrigin(from: source, to: editor)
    }

    func alignPreviewToEditor() {
        synchronizeOrigin(from: editor, to: preview, requiresLink: false)
    }

    /// Assign only the source clip view's physical Y. No history, delta derivation, source lookup,
    /// rendered-range mapping, glyph query, layout pass, proportional conversion, animation, or
    /// deferred correction occurs.
    private func synchronizeOrigin(
        from source: NSTextView?,
        to destination: NSTextView?,
        requiresLink: Bool = true
    ) {
        guard
            (!requiresLink || isLinked),
            !isApplyingLinkedScroll,
            let sourceY = source?.enclosingScrollView?.contentView.bounds.origin.y,
            let destinationScrollView = destination?.enclosingScrollView
        else {
            return
        }
        guard abs(destinationScrollView.contentView.bounds.origin.y - sourceY) > 0.001 else { return }

        applyLinkedScroll {
            setVerticalOrigin(sourceY, in: destinationScrollView)
        }
    }

    private func setVerticalOrigin(_ requestedY: CGFloat, in scrollView: NSScrollView) {
        let maximumY = max(0, (scrollView.documentView?.frame.height ?? 0) - scrollView.contentView.bounds.height)
        var origin = scrollView.contentView.bounds.origin
        origin.y = min(max(0, requestedY), maximumY)
        if let clipView = scrollView.contentView as? LineformEditorClipView {
            clipView.setBoundsOriginBypassingVerticalLock(origin)
        } else {
            scrollView.contentView.setBoundsOrigin(origin)
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func applyLinkedScroll(_ apply: () -> Void) {
        guard !isApplyingLinkedScroll else { return }
        isApplyingLinkedScroll = true
        defer { isApplyingLinkedScroll = false }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            apply()
        }
    }
}

final class LineformTextView: NSTextView {
    let emptyStatePlaceholder = String(localized: "Start writing...")
    static let readingRulerFillOpacity: CGFloat = 0.12
    /// Characters of syntax highlighting kept on each side of the visible range so scroll
    /// seams stay coloured. A few hundred words; tokenizing this window is sub-millisecond.
    static let highlightMargin = 3000
    static let scrollHighlightDebounce: TimeInterval = 0.05
    private static let maximumHorizontalInsetAnimationSpeed: CGFloat = 220
    /// How far past its own duration the inset animation may run before the timer is force-ended.
    /// Generous: the speed clamp legitimately extends a large jump beyond the nominal duration.
    static let horizontalInsetAnimationGracePeriod: TimeInterval = 2
    private let markdownHighlighter = MarkdownSyntaxHighlighter()
    private var activeReadingProfile = ReadingProfile.original
    /// Read Aloud's word in Write (`ReadSpokenWordHighlight.swift`).
    let editorSpokenWord = ReadSpokenWordState()
    /// The window's read-aloud, for the word highlight in Write.
    var editorSpeechController: SpeechController? {
        didSet { connectEditorSpeech(editorSpeechController) }
    }
    private var hasAppliedTypography = false
    private var hasAppliedTextContainerLayout = false
    private(set) var isLineformWritingToolsSessionActive = false
    private var searchHighlightRanges: [NSRange] = []
    /// The highlighter strokes last painted for the selection (`HighlighterSelectionDrawing`),
    /// kept so a selection change repaints only the lines whose stroke changed.
    private var highlighterSelectionLines: [HighlighterSelection.Line] = []
    /// History mode. `nil` = normal writing, which draws no history markers. Setting an equal
    /// value is a no-op (like `setSearchHighlights`). See `LineformTextView+History.swift`.
    var historyDisplay: HistoryModeDisplay? {
        get { historyDisplayStorage }
        set {
            if newValue != nil { hideSelectionToolbar() }
            applyHistoryDisplay(newValue)
        }
    }
    /// Whether "Add to History" may be offered for a selection. Backed by an O(document) engine
    /// call: asked only when the context menu is built.
    var historyCanAddHandler: ((NSRange) -> Bool)?
    var historyCommandHandler: ((HistoryTextCommand) -> Void)?
    /// History's sidebar replacement field is open. Its keys belong to the field: one that reaches
    /// this view instead (focus did not land, or was clicked away) types nothing and leaves
    /// nothing — it asks for the field's focus back (`.focus`), or Esc closes the field
    /// (`.cancel`). Cleared whenever History mode ends.
    var historyReplacementFieldIsOpen = false
    var historyReplacementFieldHandler: ((HistoryReplacementFieldRequest) -> Void)?
    /// Every USER text change, before it lands, trimmed to its minimal changed span: the replaced
    /// range (pre-change coordinates) and the inserted string. Whole-text replacements (formatting,
    /// Find & Replace) and their undo/redo arrive here trimmed too. Not called for History's own
    /// edits (`performHistoryEdit`), attribute-only changes, or edits that change nothing.
    var historyUserEditHandler: ((NSRange, String) -> Void)?
    // Storage for `LineformTextView+History.swift` (extensions cannot hold stored properties).
    // Not for use elsewhere.
    var historyDisplayStorage: HistoryModeDisplay?
    var historyRecededInkRange: NSRange?
    var historyTrackingArea: NSTrackingArea?
    var isApplyingHistoryEdit = false
    /// Styled Write's per-edit line check, shared with the iPhone (`MarkdownWriteLineTracker`).
    let writeLineTracker = MarkdownWriteLineTracker()
    /// AI actions (`LineformTextView+AI.swift`). Whether the AI group may be offered for a
    /// selection — whole-document structure analysis, so asked only when the context menu is built.
    var aiAvailabilityHandler: ((NSRange) -> Bool)?
    var aiCommandHandler: ((AITextCommand) -> Void)?
    /// Mark's sentences, drawn as a temporary wash. Setting an equal value is a no-op.
    var aiMarkRanges: [NSRange] {
        get { aiMarkRangesStorage }
        set { applyAIMarkRanges(newValue) }
    }
    var isAIRequestRunning = false {
        didSet { if isAIRequestRunning { hideSelectionToolbar() } }
    }
    /// While a review is shown the document is read-only (its own accepts excepted).
    /// The AI chat is open beside the editor: the selection toolbar's Ask is greyed out.
    var isAIChatOpen = false {
        didSet {
            guard isAIChatOpen != oldValue else { return }
            selectionToolbarStorage?.model.isAskEnabled = !isAIChatOpen
        }
    }
    /// The open note's file (nil while untitled): the large-images notice's "Not Now" key.
    var largeImagesNoteURL: URL?
    /// The "Load this note faster?" sheet while it is up.
    var largeImagesAlert: NSAlert?

    var isAIReviewActive = false {
        didSet {
            if isAIReviewActive { hideSelectionToolbar() }
            // A review shows only itself; the change marks come back when it ends.
            if isAIReviewActive != oldValue { changeMarksDidChange() }
        }
    }
    /// The open document's change marks (`ChangeMarksDrawing.swift`). Not for use elsewhere.
    var changeMarksStorage: DocumentChangeMarks?
    var pendingChangeMarkEdits: [(range: NSRange, replacementLength: Int)] = []
    var aiInkRange: NSRange?
    // Storage for `LineformTextView+AI.swift`. Not for use elsewhere.
    var aiMarkRangesStorage: [NSRange] = []
    var isApplyingAIEdit = false
    /// The selection toolbar (`LineformTextView+SelectionToolbar.swift`). Not for use elsewhere.
    var selectionToolbarStorage: SelectionToolbarController?
    /// The embedded-picture state pill (`LineformTextView+EmbeddedImages.swift`). Not for use elsewhere.
    var embeddedImagePillStorage: EmbeddedImagePillState?
    private var activeSearchHighlightRange: NSRange?
    private var scrollOriginBeforeTypewriterMode: NSPoint?
    private var pendingDeferredVisualLayoutAnchor: VisualLayoutAnchor?
    private var pendingDeferredVerticalScrollOrigin: CGFloat?
    private var hasScheduledDeferredVisualLayoutAnchorRestore = false
    private var hasScheduledDeferredVerticalScrollOriginRestore = false
    private var horizontalInsetAnimationTimer: Timer?
    private var horizontalInsetAnimationStartDate = Date.distantPast
    private var horizontalInsetAnimationLastUpdateDate = Date.distantPast
    private var horizontalInsetAnimationDurationValue: TimeInterval = 0
    private var horizontalInsetAnimationStartInset = NSSize.zero
    private var horizontalInsetAnimationTargetInset = NSSize.zero
    private var horizontalInsetAnimationStartContainerWidth: CGFloat = 0
    private var horizontalInsetAnimationTargetContainerWidth: CGFloat = 0
    private var horizontalInsetAnimationVerticalScrollOrigin: CGFloat?
    private var lastHighlightedTokenRange: NSRange?
    private var isPreservingVisibleLayoutAnchor = false
    private var isRunningLayoutSensitiveEnsureLayout = false
    var textFormat = LineformTextFormat.markdown
    var lastPlainTextConversion: MarkdownPlainTextConversion?
    var textFormatChangeHandler: ((LineformTextFormat, MarkdownPlainTextConversion?) -> Void)?
    /// Called when the visible character range changes due to scrolling or layout. The value is
    /// the source-text range currently at the top of the viewport (or nearest the top for an
    /// empty/short document), used by the outline sidebar to bold its active heading.
    var onVisibleTopRangeChanged: ((NSRange) -> Void)?
    weak var splitScrollSynchronizer: SplitScrollSynchronizer?
    var smoothsHorizontalInsetChanges = false
    var correctsEmptyInsertionPointToFinalColumn = false
    /// The open document's containing folder, threaded from the coordinator. A dragged or pasted
    /// image is written here (into an `images/` subfolder) so the inserted `![](images/name)` link
    /// is relative and portable; nil (untitled doc) or an unwritable folder falls back to the app's
    /// own container with an absolute link. See `LineformTextView+ImageInsertion.swift`.
    var imageInsertionDocumentDirectory: URL?
    /// A thin horizontal rule shown while dragging an image over the editor, marking the line where
    /// the image will drop (images always land on their own line). Managed in
    /// `LineformTextView+ImageInsertion.swift`.
    private(set) lazy var imageDropIndicatorLine: NSView = {
        let line = NSView(frame: .zero)
        let shape = CAShapeLayer()
        shape.strokeColor = NSColor.controlAccentColor.cgColor
        shape.fillColor = NSColor.clear.cgColor
        shape.lineWidth = 2
        // Dashed rule (6pt dash, 4pt gap) so the drop guide reads as a placement hint, not a divider.
        shape.lineDashPattern = [6, 4]
        line.layer = shape
        line.wantsLayer = true
        line.isHidden = true
        addSubview(line)
        return line
    }()
    var horizontalInsetAnimationDuration: TimeInterval {
        EditorInspectorTextResponse.horizontalInsetAnimationDuration
    }

    convenience init() {
        let textStorage = NSTextStorage()
        // Folds embedded pictures' base64 into a chip (`LineformTextView+EmbeddedImages.swift`).
        let layoutManager = LineformEditorLayoutManager()
        let textContainer = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textStorage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(textContainer)
        self.init(frame: .zero, textContainer: textContainer)
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureForMarkdownEditing()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureForMarkdownEditing()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        // No inset-timer teardown here: the timer's `target: self` means deinit cannot run while
        // one is scheduled. `viewDidMoveToWindow` is the real teardown point.
    }

    /// True while the horizontal-inset animation timer is scheduled. Test seam: the timer
    /// retains this view, so "did it stop?" is not otherwise observable.
    var isAnimatingHorizontalInset: Bool {
        horizontalInsetAnimationTimer != nil
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        updateScrollBoundsObservation()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The inset animation runs on a repeating `Timer(target: self)`, which RETAINS this view
        // and is otherwise only invalidated when the animation converges. A view torn down
        // mid-animation — closing a tab or window, or switching Write → Read, which discards the
        // editor — leaves that timer scheduled: `deinit` can never run (the run loop holds the
        // last reference through the timer), so the view, its layout manager, and the document's
        // text storage all leak, while the timer keeps doing layout at 120 Hz on a detached view.
        // Off-screen there is nothing to animate, so snap straight to the target instead.
        if window == nil {
            finishHorizontalInsetAnimationImmediately()
        }
        installEmbeddedImageTrackingAreaIfNeeded()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if
            let window,
            EditorFloatingControlHitTestRegistry.contains(
                windowPoint: convert(point, to: nil),
                in: window
            )
        {
            return nil
        }

        return super.hitTest(point)
    }

    override func mouseMoved(with event: NSEvent) {
        if isEventInsideFloatingControl(event) {
            return
        }

        super.mouseMoved(with: event)
        handleHistoryMouseMoved(event)
        embeddedImageMouseMoved(event)
        // After super, which sets the I-beam: History mode's pointing hand over passages wins.
        _ = updateHistoryCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHistoryHoveredID(nil)
        embeddedImageMouseExited()
    }

    /// History mode's arrow keys and Esc. Hooked HERE, never in `keyDown` — `keyDown` runs before
    /// input-method handling and would swallow keys mid-composition.
    override func doCommand(by selector: Selector) {
        if handleHistoryCommand(selector) || handleSelectionToolbarCommand(selector) || handleAICommand(selector) {
            return
        }
        super.doCommand(by: selector)
    }

    /// In History mode the first edit tells the controller (which leaves History mode
    /// synchronously), then proceeds normally — the keystroke types rather than silently failing.
    ///
    /// It is also the ONE source of user edits for History's live ranges: an edit is reported here,
    /// after AppKit allowed it and before it lands, in the coordinates of the text before it.
    /// Attribute-only changes (`replacementString == nil`) are neither typing nor edits.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        if refusesEditForAI(replacement: replacementString) {
            return false
        }
        if refusesEditForHistoryReplacementField(replacement: replacementString) {
            return false
        }
        if refusesHistoryModeReplacement(affectedCharRange, replacement: replacementString) {
            return false
        }
        // An embedded picture's base64 is one unit: nothing may land inside it or cut it in half.
        if replacementString != nil, editCutsEmbeddedImageFold(affectedCharRange) {
            return false
        }
        if replacementString != nil {
            noteHistoryTypingIfNeeded()
        }
        let allowed = super.shouldChangeText(in: affectedCharRange, replacementString: replacementString)
        if allowed, let replacementString {
            noteHistoryUserEditIfNeeded(affectedCharRange, replacement: replacementString)
            noteChangeMarkEdit(affectedCharRange, replacement: replacementString)
            writeLineTracker.noteReplacing(affectedCharRange, replacementLength: (replacementString as NSString).length,
                                           in: string as NSString)
        }
        return allowed
    }

    override func didChangeText() {
        super.didChangeText()
        fixWriteLinesAfterEdit()
        // Before anything the change notifies: the marks describe the new text.
        applyPendingChangeMarkEdits()
        if let marks = changeMarksStorage, !marks.ai.isEmpty { refreshAIInk() }
        editorSpokenWordTextDidChange()
        refreshEmbeddedImagePill()
    }

    /// VoiceOver's Headings, Links, Lists and Changed text rotors (`TextNavigationRotors`), over
    /// the source text. Worked out when VoiceOver asks, cached until the text changes.
    private(set) lazy var navigationRotors = TextNavigationRotors(view: self, source: .init(
        items: { view in (view as? LineformTextView)?.navigationItemsCache.items(forSource: view.string) ?? MarkdownNavigationItems() },
        changed: { view in (view as? LineformTextView)?.shownChangedRanges ?? [] }
    ))
    let navigationItemsCache = NavigationItemsCache()

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        super.accessibilityCustomRotors() + navigationRotors.rotors(for: self, showsChanged: !shownChangedRanges.isEmpty)
    }

    /// History mode's commands for VoiceOver, keyboard-only and Switch Control users — the mirror
    /// of its hit-tested click and arrow-key paths. Present only while History mode is on; the
    /// text view's own AX value and label are never touched.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let inherited = super.accessibilityCustomActions()
        let pictureActions = embeddedImageAccessibilityActions()
        guard historyDisplay != nil else {
            return pictureActions.isEmpty ? inherited : (inherited ?? []) + pictureActions
        }
        return (inherited ?? []) + historyAccessibilityCustomActions()
    }

    override func cursorUpdate(with event: NSEvent) {
        if isEventInsideFloatingControl(event) {
            return
        }
        if updateHistoryCursor(for: event) {
            return
        }

        super.cursorUpdate(with: event)
    }

    func applyDefaultTypography() {
        applyTypography(.original)
    }

    var appliedReadingProfile: ReadingProfile {
        activeReadingProfile
    }

    func applyTypography(_ profile: ReadingProfile) {
        guard profile != activeReadingProfile || !hasAppliedTypography else {
            updateTextContainerLayout(for: profile)
            return
        }

        let previousProfile = activeReadingProfile
        updateTypewriterScrollState(from: previousProfile, to: profile)
        activeReadingProfile = profile
        hasAppliedTypography = true
        defer { editorSpokenWordProfileDidChange() }

        let theme = Theme.theme(for: profile)
        // `resolved(for:)`, not `option(for:)?` + a bare `?? .systemFont(…)` tail: a RETIRED
        // FontID resolves to nil here. The tail renders the SAME face today (the default option
        // is SF Pro), so this is forward insurance against the next retirement — not a fix for a
        // visible defect. See `FontOption.resolved(for:)`.
        let resolvedFont = FontOption.resolved(for: profile.fontID).resolvedFont(size: CGFloat(profile.fontSize))
        // Before the base reset below, which lays every line out again.
        (layoutManager as? LineformEditorLayoutManager)?.foldLayout.emptyLineHeight = MarkdownWriteLayout.emptyLineHeight(profile: profile)
        (layoutManager as? LineformEditorLayoutManager)?.foldLayout.bodyLineHeight = MarkdownWriteLayout.bodyLineHeight(profile: profile)
        // Reset the text to one run of base attributes first (the full highlight below writes
        // the same base anyway). `font =` and `textColor =` add an attribute run by run, and a
        // long Japanese note holds about 300,000 font-fallback runs (kanji, kana and `、。` each
        // fall back to a different font): a font-size change on 1 MB ran past 45 s, measured
        // 2026-12-26. One run makes both setters cheap.
        if let storage = textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.setAttributes(MarkdownSyntaxHighlighter.baseAttributes(for: profile), range: NSRange(location: 0, length: storage.length))
            font = resolvedFont
            textColor = theme.textColor
            // Headings at their size already, so the full highlight below changes no line's
            // layout (`MarkdownTokenStyler.applyWriteLines`).
            MarkdownTokenStyler.applyWriteLines(to: storage, profile: profile,
                                                protected: writeLineTracker.protectedRanges(in: storage.string as NSString))
            storage.endEditing()
        } else {
            font = resolvedFont
            textColor = theme.textColor
        }
        backgroundColor = theme.backgroundColor
        drawsBackground = true
        // The highlighter's blue, as on iPhone (the caret and the selection are one colour).
        insertionPointColor = HighlighterSelection.caretColor(for: theme)
        selectedTextAttributes = Self.selectedTextAttributes(usesDarkChrome: theme.usesDarkChrome)
        refreshHighlighterSelection(redrawAll: true)
        updateTextContainerLayout(for: profile)
        typingAttributes = MarkdownSyntaxHighlighter.baseAttributes(for: profile)
        refreshMarkdownHighlighting()
        embeddedImageTypographyDidChange(fontSize: CGFloat(profile.fontSize))
        if historyDisplay != nil {
            // The receded ink is baked into temporary attributes; a theme change re-derives it.
            refreshHistoryRecededInk()
        }
        if !aiMarkRangesStorage.isEmpty {
            // Mark's wash is baked into temporary attributes too.
            refreshAIMarks()
        }
        if let marks = changeMarksStorage, !marks.ai.isEmpty {
            // So is the AI ink.
            refreshAIInk()
        }
        refreshReadingAssists()
        refreshSelectionToolbarIfVisible()
    }

    /// AppKit's selection fill is clear in every theme: the selection is the highlighter stroke
    /// drawn behind the text (`drawHighlighterSelection`), never a text or layout attribute.
    static func selectedTextAttributes(usesDarkChrome _: Bool) -> [NSAttributedString.Key: Any] {
        HighlighterSelectionDrawing.clearSelectedTextAttributes
    }

    // MARK: - Highlighter selection

    /// What the highlighter strokes: the selection, plus the passage the comment card holds while
    /// its note field has the focus (`heldHighlightRange`).
    var highlighterSelectionRanges: [NSRange] {
        var ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        if let held = selectionToolbarStorage?.heldHighlightRange, held.length > 0 { ranges.append(held) }
        return ranges
    }

    /// Re-measures the visible strokes and repaints the lines that changed (or, after a theme or
    /// contrast change, every stroke on screen).
    func refreshHighlighterSelection(redrawAll: Bool = false) {
        let lines = HighlighterSelectionDrawing.lines(for: highlighterSelectionRanges, in: self)
        if redrawAll {
            for line in Set(highlighterSelectionLines).union(lines) {
                setNeedsDisplay(HighlighterSelection.paintBounds(for: line))
            }
        } else {
            HighlighterSelectionDrawing.invalidate(changedFrom: highlighterSelectionLines, to: lines, in: self)
        }
        highlighterSelectionLines = lines
    }

    private func drawHighlighterSelection(in rect: NSRect) {
        let ranges = highlighterSelectionRanges
        guard !ranges.isEmpty else { return }
        HighlighterSelectionDrawing.draw(
            HighlighterSelectionDrawing.lines(for: ranges, in: self),
            theme: Theme.theme(for: activeReadingProfile),
            dirtyRect: rect
        )
    }

    @objc private func accessibilityDisplayOptionsDidChange(_ notification: Notification) {
        refreshHighlighterSelection(redrawAll: true)
    }

    /// Full refresh (load / profile change / full-text replacement): resets base attributes
    /// across the whole document and colorizes tokens in the visible window (+margin). Falls
    /// back to the whole document when there is no enclosing scroll view (tests, etc.).
    func refreshMarkdownHighlighting() {
        let scope = currentVisibleTokenScope()
        // The full pass lays every line out: nothing stays pending, and the code blocks it finds
        // are remembered for the next keystroke and pause.
        writeLineTracker.reset()
        markdownHighlighter.highlight(textView: self, profile: activeReadingProfile, tokenScope: scope)
        lastHighlightedTokenRange = scope ?? NSRange(location: 0, length: (string as NSString).length)
        reapplyHistoryCounterSpacingIfNeeded()
    }

    /// Typing-pause pass: re-tokenize only the visible window. Base is already whole-document
    /// from the last full refresh and edits preserve attributes, so no whole-document write.
    @objc func refreshMarkdownHighlightingAfterTypingDelay() {
        guard let scope = currentVisibleTokenScope() else {
            refreshMarkdownHighlighting()
            return
        }
        markdownHighlighter.refreshTokens(textView: self, profile: activeReadingProfile, scope: scope)
        lastHighlightedTokenRange = scope
        reapplyHistoryCounterSpacingIfNeeded()
    }

    /// The visible character range expanded by `highlightMargin` and snapped to line
    /// boundaries; `nil` when there is no enclosing scroll view (→ whole-document fallback).
    func currentVisibleTokenScope() -> NSRange? {
        guard let visible = visibleCharacterRangeForHighlighting() else { return nil }
        return MarkdownSyntaxHighlighter.scopedTokenRange(
            visibleRange: visible, margin: Self.highlightMargin, in: string as NSString
        )
    }

    private var persistentScrollTarget: NSRange?
    private var persistentScrollReassertsRemaining = 0

    /// Scroll `range` to the top and KEEP it there across the next few runloop ticks. A freshly
    /// created editor (a display-mode switch back to Write) runs its layout-preservation machinery,
    /// which schedules a DEFERRED restore pinning the new view to the TOP — that fires a tick or two
    /// after `scrollCharacterRangeToTop` lands and silently clobbers a cross-mode position restore
    /// (diagnosed from a scroll trace: the origin was set correctly, then reset to 0). Cancelling the
    /// pending restore isn't enough (its second pass captured the top anchor locally), so we
    /// re-assert the target — and cancel the competing restores — for a short settling window.
    func scrollCharacterRangeToTopPersistently(_ range: NSRange) {
        persistentScrollTarget = range
        persistentScrollReassertsRemaining = 5
        reassertPersistentScrollIfNeeded()
    }

    private func reassertPersistentScrollIfNeeded() {
        guard let range = persistentScrollTarget, persistentScrollReassertsRemaining > 0 else {
            persistentScrollTarget = nil
            return
        }
        persistentScrollReassertsRemaining -= 1
        cancelPendingDeferredScrollRestores()
        scrollCharacterRangeToTop(range)
        DispatchQueue.main.async { [weak self] in
            self?.reassertPersistentScrollIfNeeded()
        }
    }

    /// Scrolls so the start of `range` lands at the top of the viewport (with a small top
    /// margin), used by the outline sidebar so jumps put the heading at the top of the page
    /// rather than centered.
    func scrollCharacterRangeToTop(_ range: NSRange) {
        guard let layoutManager, let textContainer, let scrollView = enclosingScrollView else { return }
        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        let topMargin: CGFloat = 8
        let targetY = max(0, rect.minY - topMargin)
        let origin = NSPoint(x: 0, y: targetY)
        // An explicit navigation (outline jump, cross-mode position restore) must land even if the
        // clip view's transition lock is engaged — bypass it and re-point the lock at the corrected
        // origin, exactly as the anchor restore does. A freshly created editor (mode switch) is
        // still inside its creation lock window, so a plain setBoundsOrigin would be clamped to 0.
        if let clipView = scrollView.contentView as? LineformEditorClipView {
            clipView.setBoundsOriginBypassingVerticalLock(origin)
        } else {
            scrollView.contentView.setBoundsOrigin(origin)
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Visible character range WITHOUT forcing full-container layout. Unlike
    /// `visibleCharacterRangeForLayoutPreservation`, this never calls `ensureLayout(for:)`;
    /// `glyphRange(forBoundingRect:)` lays out lazily, only what the visible rect needs — so
    /// computing the highlight scope stays cheap on large documents.
    private func visibleCharacterRangeForHighlighting() -> NSRange? {
        guard
            let layoutManager,
            let textContainer,
            let scrollView = enclosingScrollView
        else {
            return nil
        }

        var visibleRect = scrollView.contentView.bounds
        visibleRect.origin.x -= textContainerOrigin.x
        visibleRect.origin.y -= textContainerOrigin.y
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
    }

    @objc func refreshVisibleTokensAfterScroll() {
        // This is a NEW storage-mutating trigger (scrolling never touched attributes before).
        // Skip while an IME/marked-text composition is active so we don't strip its marked-text
        // styling or poke the selection mid-compose; the composition-end edit re-highlights.
        guard !hasMarkedText() else { return }
        guard let scope = currentVisibleTokenScope() else { return }
        if let last = lastHighlightedTokenRange, MarkdownSyntaxHighlighter.range(last, covers: scope) {
            return // already highlighted; an ordinary in-margin scroll does no work
        }
        markdownHighlighter.refreshTokens(textView: self, profile: activeReadingProfile, scope: scope)
        lastHighlightedTokenRange = scope
        reapplyHistoryCounterSpacingIfNeeded()
    }

    private func scheduleVisibleTokensRefreshAfterScroll() {
        let selector = #selector(refreshVisibleTokensAfterScroll)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        perform(selector, with: nil, afterDelay: Self.scrollHighlightDebounce, inModes: [.common])
    }

    private static let visibleTopRangeReportDebounce: TimeInterval = 0.08
    /// How far below the exact top edge the "which heading is at the top" probe reads. A jump
    /// parks the target heading ~8pt below the top (scrollCharacterRangeToTop's margin), and the
    /// line just above it can still poke a descender into the exact top pixel. Reading a bit below
    /// the edge makes the clicked heading the one detected — and, while scrolling, flips a heading
    /// to active right as its line crosses the top. Must exceed that 8pt park margin.
    private static let visibleTopProbeInset: CGFloat = 14
    private var lastReportedVisibleTopRange: NSRange?

    private func scheduleVisibleTopRangeReportAfterScroll() {
        let selector = #selector(reportVisibleTopRangeAfterScroll)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        perform(selector, with: nil, afterDelay: Self.visibleTopRangeReportDebounce, inModes: [.common])
    }

    @objc private func reportVisibleTopRangeAfterScroll() {
        guard let location = visibleTopCharacterLocation() else { return }
        let topRange = NSRange(location: location, length: 1)
        guard !NSEqualRanges(topRange, lastReportedVisibleTopRange ?? NSRange(location: NSNotFound, length: 0)) else { return }
        lastReportedVisibleTopRange = topRange
        onVisibleTopRangeChanged?(topRange)
    }

    /// Character index of the first line at/below the viewport top, read a little below the exact
    /// edge (see `visibleTopProbeInset`) so a jump-parked heading — not the line sliver above it —
    /// is what the outline highlights.
    private func visibleTopCharacterLocation() -> Int? {
        guard let layoutManager, let textContainer, let scrollView = enclosingScrollView else { return nil }
        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }
        var visibleRect = scrollView.contentView.bounds
        visibleRect.origin.y += Self.visibleTopProbeInset
        visibleRect.size.height = max(0, visibleRect.size.height - Self.visibleTopProbeInset)
        visibleRect.origin.x -= textContainerOrigin.x
        visibleRect.origin.y -= textContainerOrigin.y
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil).location
    }

    /// (Re)binds the scroll-bounds observer to the CURRENT enclosing clip view. Removing first
    /// makes this correct across re-parenting (a new scroll view) and safe to call repeatedly;
    /// with no scroll view it simply stops observing.
    func updateScrollBoundsObservation() {
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        guard let clipView = enclosingScrollView?.contentView else { return }
        clipView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(clipViewBoundsDidChange),
            name: NSView.boundsDidChangeNotification,
            object: clipView
        )
    }

    @objc private func clipViewBoundsDidChange(_ notification: Notification) {
        splitScrollSynchronizer?.editorDidScroll(from: self)
        refreshHistoryRecededInkAfterScrollIfNeeded()
        refreshAIInkAfterScrollIfNeeded()
        scheduleVisibleTokensRefreshAfterScroll()
        scheduleVisibleTopRangeReportAfterScroll()
        refreshSelectionToolbarIfVisible()
    }

    func refreshReadingAssists() {
        // Called on every keystroke and selection change. A full-viewport redraw is only
        // needed when something custom-drawn tracks the selection/text: the reading ruler,
        // visible search highlights, or the empty-state placeholder. The common case (plain
        // typing — no ruler, no search) skips it and leaves AppKit's minimal edited-line
        // invalidation in place; the saved per-keystroke repaint of a dense Retina viewport
        // is what keeps the caret from momentarily trailing fast typing (perf, 2026-07-05).
        if activeReadingProfile.readingRulerEnabled || !searchHighlightRanges.isEmpty || historyDisplay != nil || string.isEmpty {
            needsDisplay = true
        }
        centerSelectionForTypewriterModeIfNeeded()
    }

    /// Continues Markdown list markers, task checkboxes, and blockquotes on Return, and ends
    /// the construct when the writer presses Return on a marker they never filled in.
    ///
    /// Overriding `insertNewline` rather than `keyDown` is load-bearing. `keyDown` fires
    /// BEFORE input-method handling, so it would swallow Return while a Japanese or Chinese
    /// IME is committing a composition, and it would fight the spelling-correction popup.
    /// `insertNewline` is only reached once the input context has decided the keypress really
    /// is a newline. See `docs/architecture/editor-behavior.md`.
    override func insertNewline(_ sender: Any?) {
        // While an IME composition is active, every localized edit below would rewrite the marked
        // range out from under the input context. This method is normally unreachable mid-
        // composition — the input context consumes Return to COMMIT the composition, which is the
        // whole reason `insertNewline` is the hook and `keyDown` is not — but that is a property of
        // the input sources we have tried, not a guarantee, and `super` handles the case correctly.
        // Cheap insurance, and it covers list continuation too, which has had the same exposure
        // since it shipped.
        guard !hasMarkedText() else {
            super.insertNewline(sender)
            return
        }

        guard let outcome = MarkdownListContinuation.outcome(for: string, selectedRange: selectedRange()) else {
            // An ordinary Return in a CRLF document must insert CRLF, or editing a
            // Windows-authored file leaves stray LF lines and the file ends up mixed. AppKit's
            // `insertNewline` always inserts a bare `\n`, so this is the only place to decide it.
            //
            // Bypassing `super` here carries NO new risk: `insertNewline` is reached only after
            // the input context has resolved the keypress (that is why it, and never `keyDown`,
            // is the hook), and list continuation above has bypassed `super` on this same path
            // since it shipped. The LF case still goes through `super` so the overwhelmingly
            // common path is untouched.
            let ending = MarkdownLineEnding.inForce(at: selectedRange().location, in: string as NSString)
            guard ending == .crlf else {
                super.insertNewline(sender)
                return
            }
            applyListContinuationEdit(replacing: selectedRange(), with: ending.text)
            return
        }

        switch outcome {
        case let .continue(insertion):
            applyListContinuationEdit(replacing: selectedRange(), with: insertion)
        case let .terminate(clearing):
            applyListContinuationEdit(replacing: clearing, with: "")
        }
    }

    /// The localized edit path — NOT `applyWholeTextReplacement`, which does
    /// `setAttributedString` over the entire document and would rewrite the whole file on
    /// every Return. One `replaceCharacters` also means one ⌘Z reverses the newline and its
    /// marker together, without explicit undo grouping.
    ///
    /// Deliberately does NOT re-highlight: `didChangeText` already reaches the delegate's
    /// `textDidChange`, which schedules the debounced visible-window pass. Forcing a
    /// synchronous whole-document `refreshMarkdownHighlighting()` here would re-attribute on
    /// every Return — the per-keystroke repaint measured as the large-doc caret trail on
    /// 2026-07-05. The explicit scroll stays because bypassing `super.insertNewline` also
    /// bypasses AppKit's own scroll-to-caret.
    private func applyListContinuationEdit(replacing range: NSRange, with replacement: String) {
        guard shouldChangeText(in: range, replacementString: replacement) else { return }

        textStorage?.replaceCharacters(in: range, with: replacement)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + (replacement as NSString).length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// Moves between the cells of the GFM table under the caret. Outside a table — which is
    /// almost everywhere — this falls straight through and Tab inserts a literal tab, exactly as
    /// it did before. That fall-through is why Tab could be claimed here at all when list
    /// continuation deliberately left it alone.
    ///
    /// `insertTab` / `insertBacktab` for the same reason `insertNewline` is overridden rather
    /// than `keyDown`: they are reached only after the input context has resolved the keypress.
    override func insertTab(_ sender: Any?) {
        guard let outcome = MarkdownTableEditing.tabTarget(
            in: string,
            selectedRange: selectedRange(),
            forward: true
        ) else {
            super.insertTab(sender)
            return
        }
        applyTableTabOutcome(outcome)
    }

    override func insertBacktab(_ sender: Any?) {
        guard let outcome = MarkdownTableEditing.tabTarget(
            in: string,
            selectedRange: selectedRange(),
            forward: false
        ) else {
            super.insertBacktab(sender)
            return
        }
        applyTableTabOutcome(outcome)
    }

    /// `.select` edits nothing at all, so most Tabs inside a table cost no undo step and no
    /// document write. `.appendRow` uses the same localized `replaceCharacters` path as list
    /// continuation — NOT `applyWholeTextReplacement`, which would rewrite the whole document on
    /// a keystroke.
    private func applyTableTabOutcome(_ outcome: MarkdownTableEditing.TabOutcome) {
        switch outcome {
        case .stay:
            return
        case let .select(range):
            setSelectedRange(range)
            scrollRangeToVisible(range)
        case let .appendRow(insertion, at, selecting):
            let range = NSRange(location: at, length: 0)
            guard shouldChangeText(in: range, replacementString: insertion) else { return }

            textStorage?.replaceCharacters(in: range, with: insertion)
            didChangeText()
            setSelectedRange(selecting)
            scrollRangeToVisible(selecting)
        }
    }

    @objc func toggleBoldMarkdown(_ sender: Any?) {
        applyFormattingCommand(.bold)
    }

    @objc func toggleTitleMarkdown(_ sender: Any?) {
        applyHeadingLevel(1)
    }

    @objc func toggleSectionMarkdown(_ sender: Any?) {
        applyHeadingLevel(2)
    }

    @objc func toggleHeading3Markdown(_ sender: Any?) {
        applyHeadingLevel(3)
    }

    @objc func toggleHeading4Markdown(_ sender: Any?) {
        applyHeadingLevel(4)
    }

    @objc func toggleHeading5Markdown(_ sender: Any?) {
        applyHeadingLevel(5)
    }

    @objc func toggleHeading6Markdown(_ sender: Any?) {
        applyHeadingLevel(6)
    }

    @objc func toggleBodyMarkdown(_ sender: Any?) {
        applyHeadingLevel(nil)
    }

    /// Bails before `applyWholeTextReplacement` when nothing would change, so a dead keypress
    /// never registers an empty undo step — the `reformatMarkdownTable` precedent.
    private func applyHeadingLevel(_ level: Int?) {
        guard let edit = MarkdownHeadingEditing.setLevel(level, in: string, selectedRange: selectedRange()) else {
            return
        }
        applyWholeTextReplacement(edit)
    }

    @objc func toggleItalicMarkdown(_ sender: Any?) {
        applyFormattingCommand(.italic)
    }

    @objc func toggleInlineCodeMarkdown(_ sender: Any?) {
        applyFormattingCommand(.inlineCode)
    }

    @objc func toggleStrikethroughMarkdown(_ sender: Any?) {
        applyFormattingCommand(.strikethrough)
    }

    @objc func toggleBlockquoteMarkdown(_ sender: Any?) {
        applyFormattingCommand(.blockquote)
    }

    @objc func toggleOrderedListMarkdown(_ sender: Any?) {
        applyFormattingCommand(.orderedList)
    }

    @objc func toggleUnorderedListMarkdown(_ sender: Any?) {
        applyFormattingCommand(.unorderedList)
    }

    @objc func insertMarkdownTable(_ sender: Any?) {
        applyWholeTextReplacement(MarkdownTableEditing.insertion(in: string, selectedRange: selectedRange()))
        scrollRangeToVisible(selectedRange())
    }

    /// Silently does nothing when the caret is not in a table, when the table is already aligned,
    /// or when the region holds an escaped pipe or a backtick — see `MarkdownTableEditing`.
    /// Bailing before `applyWholeTextReplacement` is what keeps a no-op ⌃⌘R from registering an
    /// empty undo step.
    @objc func reformatMarkdownTable(_ sender: Any?) {
        guard let edit = MarkdownTableEditing.reformat(in: string, selectedRange: selectedRange()) else {
            return
        }
        applyWholeTextReplacement(edit)
    }

    /// Format ▸ Add Row: an empty row below the caret's row. Outside a table, nothing.
    @objc func addMarkdownTableRow(_ sender: Any?) {
        guard let edit = MarkdownTableEditing.addRow(in: string, selectedRange: selectedRange()) else { return }
        applyWholeTextReplacement(edit)
    }

    /// Format ▸ Add Column: an empty column right of the caret's column. Declines where Tidy does.
    @objc func addMarkdownTableColumn(_ sender: Any?) {
        guard let edit = MarkdownTableEditing.addColumn(in: string, selectedRange: selectedRange()) else { return }
        applyWholeTextReplacement(edit)
    }

    @objc func toggleLinkMarkdown(_ sender: Any?) {
        applyFormattingCommand(.link)
    }

    @objc func convertMarkdownToPlainText(_ sender: Any?) {
        guard textFormat == .markdown else {
            return
        }

        let nsText = string as NSString
        let selection = selectedRange()
        let conversionRange = selection.length > 0
            ? selection
            : NSRange(location: 0, length: nsText.length)
        guard conversionRange.length > 0, NSMaxRange(conversionRange) <= nsText.length else {
            return
        }

        let originalMarkdown = nsText.substring(with: conversionRange)
        let plainText = MarkdownPlainTextConverter.plainText(from: originalMarkdown)
        let conversion = MarkdownPlainTextConversion(
            originalMarkdown: originalMarkdown,
            plainText: plainText,
            range: NSRange(location: conversionRange.location, length: (plainText as NSString).length)
        )

        applyWholeTextEdit(
            replacing: conversionRange,
            with: plainText,
            selectedRange: conversion.range
        )
        lastPlainTextConversion = conversion
        textFormat = .plainText
        LineformTextFormatMenuState.shared.setTextFormat(.plainText)
        textFormatChangeHandler?(.plainText, conversion)
    }

    /// Format ▸ Convert to Markdown: quick plain notes become clean, basic Markdown
    /// (`NotesToMarkdown`), as one undo step. Offered only while the note has no Markdown of the
    /// writer's own; the menu greys it out otherwise (`LineformTextFormatMenuState`).
    @objc func convertNotesToMarkdown(_ sender: Any?) {
        let text = string
        guard textFormat == .markdown, NotesToMarkdown.isOffered(for: text) else { return }
        applyWholeTextReplacement(MarkdownEdit(text: NotesToMarkdown.convert(text), selectedRange: NSRange(location: 0, length: 0)))
        undoManager?.setActionName(NotesToMarkdown.title)
        scrollRangeToVisible(NSRange(location: 0, length: 0))
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: NotesToMarkdown.doneAnnouncement, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    @objc func restoreConvertedMarkdown(_ sender: Any?) {
        if
            let conversion = lastPlainTextConversion,
            let edit = conversion.restoredMarkdown(in: string)
        {
            applyWholeTextReplacement(edit)
        }

        lastPlainTextConversion = nil
        textFormat = .markdown
        LineformTextFormatMenuState.shared.setTextFormat(.markdown)
        textFormatChangeHandler?(.markdown, nil)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let contextMenuTextFormat = LineformTextFormatMenuState.shared.textFormat
        textFormat = contextMenuTextFormat
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = LineformTextContextMenuPresentation.allowsContextMenuPlugIns
        // Keeps `MainMenuIconDecorator` off this menu. Its observers watch every NSMenu in the
        // process (a detached SwiftUI CommandMenu has no supermenu to test), so without the tag a
        // right-click here came up with main-menu SF Symbols on its rows.
        menu.identifier = MainMenuIconDecorator.excludedMenuIdentifier

        // This menu REPLACES AppKit's, which is where spelling guesses, Learn, and Ignore
        // normally live — so enabling spell checking without adding them here leaves a
        // misspelled word with no way to act on it. Added at the TOP, matching every other
        // macOS text view, and the word is selected so the correction is visible before it
        // is applied.
        addSpellingItemsIfNeeded(to: menu, for: event)

        menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.cutTitle, action: #selector(cut(_:)), keyEquivalent: "x"))
        menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.copyTitle, action: #selector(copy(_:)), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.pasteTitle, action: #selector(paste(_:)), keyEquivalent: "v"))
        // The picture line's one choice (the pill's): Embed in Note / Save as File and Link.
        if let pictureItem = embeddedImageContextMenuItem(for: event) {
            menu.addItem(.separator())
            menu.addItem(pictureItem)
        }
        addHistoryItemIfAllowed(to: menu)
        addAIItemsIfAvailable(to: menu)
        if LineformTextContextMenuPresentation.showsFormattingCommands(
            for: contextMenuTextFormat, isHistoryModeActive: historyDisplay != nil
        ) {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.titleTitle, action: #selector(toggleTitleMarkdown(_:)), keyEquivalent: "1"))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.sectionTitle, action: #selector(toggleSectionMarkdown(_:)), keyEquivalent: "2"))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.boldTitle, action: #selector(toggleBoldMarkdown(_:)), keyEquivalent: "b"))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.italicTitle, action: #selector(toggleItalicMarkdown(_:)), keyEquivalent: "i"))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.codeTitle, action: #selector(toggleInlineCodeMarkdown(_:)), keyEquivalent: "`"))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.bulletedListTitle, action: #selector(toggleUnorderedListMarkdown(_:)), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: LineformTextContextMenuPresentation.linkTitle, action: #selector(toggleLinkMarkdown(_:)), keyEquivalent: AppMenuConfiguration.linkCommandKeyEquivalent))
        }
        return menu
    }

    /// The misspelled word the context menu is acting on, captured when the menu is built
    /// because the click location is not available by the time an item fires. The word is kept
    /// alongside the range so the range can be revalidated — see `applySpellingGuess` — and
    /// `preservedSelection` records a selection that was deliberately left intact, so applying a
    /// correction does not destroy the very selection the menu went out of its way to keep.
    private var spellingCorrection: (range: NSRange, word: String, preservedSelection: NSRange?)?

    private func addSpellingItemsIfNeeded(to menu: NSMenu, for event: NSEvent) {
        spellingCorrection = nil
        guard isContinuousSpellCheckingEnabled,
              let wordRange = misspelledWordRange(at: event) else {
            return
        }

        let word = (string as NSString).substring(with: wordRange)

        // Right-clicking a misspelling normally selects it, so the correction is visible before
        // it is applied — but NOT when that would steal an existing selection the user is about
        // to act on. This menu also carries Bold/Italic/Link, which operate on the selection, so
        // collapsing a selected phrase to one word silently changes what those commands do.
        let existingSelection = selectedRange()
        let selectsWord = LineformTextContextMenuPresentation.shouldSelectMisspelledWord(
            wordRange: wordRange,
            existingSelection: existingSelection
        )
        spellingCorrection = (wordRange, word, selectsWord ? nil : existingSelection)
        if selectsWord {
            setSelectedRange(wordRange)
        }
        let guesses = LineformTextContextMenuPresentation.spellingSuggestions(
            correction: NSSpellChecker.shared.correction(
                forWordRange: wordRange,
                in: string,
                language: NSSpellChecker.shared.language(),
                inSpellDocumentWithTag: spellCheckerDocumentTag
            ),
            guesses: NSSpellChecker.shared.guesses(
                forWordRange: wordRange,
                in: string,
                language: nil,
                inSpellDocumentWithTag: spellCheckerDocumentTag
            ) ?? []
        )

        if guesses.isEmpty {
            let item = NSMenuItem(
                title: LineformTextContextMenuPresentation.noGuessesTitle,
                action: nil,
                keyEquivalent: ""
            )
            item.isEnabled = false
            menu.addItem(item)
        } else {
            for guess in guesses {
                let item = NSMenuItem(
                    title: guess,
                    action: #selector(applySpellingGuess(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let learn = NSMenuItem(
            title: LineformTextContextMenuPresentation.learnSpellingTitle,
            action: #selector(learnSpellingFromContextMenu(_:)),
            keyEquivalent: ""
        )
        learn.target = self
        learn.representedObject = word
        menu.addItem(learn)

        let ignore = NSMenuItem(
            title: LineformTextContextMenuPresentation.ignoreSpellingTitle,
            action: #selector(ignoreSpellingFromContextMenu(_:)),
            keyEquivalent: ""
        )
        ignore.target = self
        ignore.representedObject = word
        menu.addItem(ignore)

        menu.addItem(.separator())
    }

    /// The flagged-word range under `event`, or nil. Reads the `.spellingState` temporary
    /// attribute the checker already applied, so this agrees with what is drawn rather than
    /// re-running a check.
    private func misspelledWordRange(at event: NSEvent) -> NSRange? {
        guard let layoutManager, let textContainer else { return nil }
        let nsText = string as NSString
        guard nsText.length > 0 else { return nil }

        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y

        var fraction: CGFloat = 0
        let glyphIndex = layoutManager.glyphIndex(
            for: point,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        guard characterIndex < nsText.length else { return nil }

        var effectiveRange = NSRange(location: 0, length: 0)
        let value = layoutManager.temporaryAttribute(
            .spellingState,
            atCharacterIndex: characterIndex,
            longestEffectiveRange: &effectiveRange,
            in: NSRange(location: 0, length: nsText.length)
        )
        guard let raw = value as? Int,
              raw & NSAttributedString.SpellingState.spelling.rawValue != 0,
              effectiveRange.length > 0 else {
            return nil
        }
        return effectiveRange
    }

    @objc private func applySpellingGuess(_ sender: NSMenuItem) {
        guard let pending = spellingCorrection else { return }
        spellingCorrection = nil

        // Revalidate before editing. The document CAN change while the menu is open: live
        // reload is a debounced async dispatch, and menu tracking runs in a common run-loop
        // mode, so an external rewrite lands underneath an open menu. A stale range would
        // either replace the wrong text or throw NSRangeException.
        guard LineformTextContextMenuPresentation.isSpellingCorrectionValid(
            range: pending.range,
            word: pending.word,
            in: string as NSString
        ) else {
            return
        }

        let replacement = sender.title
        // The localized, undoable edit path — one ⌘Z reverses the correction. Never
        // `applyWholeTextReplacement`, which rewrites the whole document.
        guard shouldChangeText(in: pending.range, replacementString: replacement) else { return }
        textStorage?.replaceCharacters(in: pending.range, with: replacement)
        didChangeText()
        setSelectedRange(LineformTextContextMenuPresentation.selectionAfterCorrection(
            preservedSelection: pending.preservedSelection,
            wordRange: pending.range,
            replacementLength: (replacement as NSString).length,
            textLength: (string as NSString).length
        ))
    }

    @objc private func learnSpellingFromContextMenu(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        NSSpellChecker.shared.learnWord(word)
        recheckSpellingAfterDictionaryChange()
    }

    @objc private func ignoreSpellingFromContextMenu(_ sender: NSMenuItem) {
        guard let word = sender.representedObject as? String else { return }
        NSSpellChecker.shared.ignoreWord(word, inSpellDocumentWithTag: spellCheckerDocumentTag)
        recheckSpellingAfterDictionaryChange()
    }

    /// Learning or ignoring a word does not retract underlines already drawn, so clear the
    /// spelling attributes and re-check — the same work a toggle needs.
    private func recheckSpellingAfterDictionaryChange() {
        guard isContinuousSpellCheckingEnabled else { return }
        applySpellCheckingEnabled(true)
    }

    override func mouseDown(with event: NSEvent) {
        // A new click: no earlier click's front-matter caret carries over.
        embeddedImageFoldLayout?.caretOpenedByClick = nil
        if
            let window,
            EditorFloatingControlHitTestRegistry.handleMouseDown(
                windowPoint: event.locationInWindow,
                in: window
            )
        {
            return
        }

        window?.makeFirstResponder(self)
        if handleHistoryMouseDown(event) {
            return
        }
        super.mouseDown(with: event)
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        // An embedded picture's chip is one unit for the caret.
        let ranges = frontMatterSelection(foldSnappedSelection(ranges), stillSelecting: stillSelectingFlag)
        super.setSelectedRanges(historyClampedSelection(ranges) ?? ranges, affinity: affinity,
                                stillSelecting: stillSelectingFlag)
        // Typing with no selection (the common case) costs nothing here: both lists are empty.
        if !highlighterSelectionLines.isEmpty || ranges.contains(where: { $0.rangeValue.length > 0 }) {
            refreshHighlighterSelection()
        }
        selectionToolbarSelectionDidChange(stillSelecting: stillSelectingFlag)
        refreshEmbeddedImagePill()
    }

    /// History mode hides the caret (`hidesInsertionPointForHistory`).
    override var shouldDrawInsertionPoint: Bool {
        super.shouldDrawInsertionPoint && !hidesInsertionPointForHistory
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        super.drawInsertionPoint(in: insertionPointRectForDrawing(rect), color: color, turnedOn: flag)
    }

    func insertionPointRectForDrawing(_ rect: NSRect) -> NSRect {
        var insertionPointRect = Self.insertionPointRect(for: rect, profile: activeReadingProfile)

        guard correctsEmptyInsertionPointToFinalColumn, string.isEmpty, bounds.width > 0 else {
            return insertionPointRect
        }

        insertionPointRect.origin.x = EditorReadingLayout.horizontalInset(
            forContainerWidth: bounds.width,
            profile: activeReadingProfile
        )
        return insertionPointRect
    }

    static func insertionPointRect(for rect: NSRect, profile: ReadingProfile) -> NSRect {
        rect
    }

    /// Text invalidation covers the glyphs only; the margin bars (`drawMarginBars`) sit left of
    /// them, so every repaint is widened to the whole row, or a bar would draw only on the next
    /// full redraw.
    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        super.setNeedsDisplay(NSRect(x: bounds.minX, y: rect.minY, width: bounds.width, height: rect.height),
                              avoidAdditionalLayout: flag)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        drawEmptyStatePlaceholderIfNeeded()
        // History first: its hover/selection fills are opaque, so search matches stay on top.
        drawHistoryIfNeeded()
        drawSearchHighlightsIfNeeded()
        // Orange change marks under the blue selection.
        drawChangeMarks(in: rect)
        // Quote bars and the accepted-AI bar, in the left margin.
        drawMarginBars(in: rect)
        // Embedded pictures' chips, over their hidden base64 (under the selection).
        drawEmbeddedImageChips(in: rect)
        // The folded front matter's one gray line.
        drawFrontMatterSummary(in: rect)
        // Read Aloud's word, under the selection.
        drawEditorSpokenWord(in: rect)
        // Over History's fills and Find's matches, under the glyphs (`drawBackground` runs first).
        drawHighlighterSelection(in: rect)
        drawReadingRulerIfNeeded()
    }

    func setSearchHighlights(_ ranges: [NSRange], activeRange: NSRange?) {
        // updateNSView calls this on every SwiftUI cycle (i.e. every keystroke), almost always
        // with unchanged values — usually ([], nil). Only an actual change needs a repaint.
        guard ranges != searchHighlightRanges || activeRange != activeSearchHighlightRange else {
            return
        }
        searchHighlightRanges = ranges
        activeSearchHighlightRange = activeRange
        needsDisplay = true
    }

    func visibleCharacterRangeForLayoutPreservation() -> NSRange? {
        guard
            let layoutManager,
            let textContainer,
            let scrollView = enclosingScrollView
        else {
            return nil
        }

        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }
        var visibleRect = scrollView.contentView.bounds
        visibleRect.origin.x -= textContainerOrigin.x
        visibleRect.origin.y -= textContainerOrigin.y
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
    }

    /// Runs a whole-container `ensureLayout` with the re-entrancy flag `setFrameSize` checks
    /// set, so the typesetter's per-fragment resizes stay plain frame changes (see the crash
    /// note in `setFrameSize`).
    private func runLayoutSensitiveEnsureLayout(_ body: () -> Void) {
        let wasRunning = isRunningLayoutSensitiveEnsureLayout
        isRunningLayoutSensitiveEnsureLayout = true
        defer { isRunningLayoutSensitiveEnsureLayout = wasRunning }
        body()
    }

    private func configureForMarkdownEditing() {
        if let textStorage {
            NotificationCenter.default.addObserver(
                self, selector: #selector(textStorageDidProcessEditingForWriteLines(_:)),
                name: NSTextStorage.didProcessEditingNotification, object: textStorage)
        }
        allowsUndo = true
        isRichText = false
        importsGraphics = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        // Squiggles, not silent rewrites: the app points at problems and lets the writer decide.
        // Autocorrect is actively wrong for Markdown, where identifiers, paths, and URLs are
        // ordinary content. Grammar checking is off DELIBERATELY (set, not omitted) — it flags
        // headings, list items, and captions as fragments, which fights calm writing.
        isAutomaticSpellingCorrectionEnabled = false
        isGrammarCheckingEnabled = false
        isContinuousSpellCheckingEnabled = LineformSettingsStore.shared.checksSpellingWhileTyping
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(spellCheckingPreferenceDidChange),
            name: Self.spellCheckingDidChangeNotification,
            object: nil
        )
        // Increase Contrast strengthens the highlighter's fill.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(accessibilityDisplayOptionsDidChange(_:)),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        // The inline candidate list — a floating pill of alternatives that appears near the
        // caret on a flagged word. It defaults to ON and only becomes visible once continuous
        // checking is enabled, so turning checking on silently introduces it. It is an
        // unfamiliar, hover-revealed control that fights calm writing; corrections belong in
        // the right-click menu, where `menu(for:)` now puts them.
        isAutomaticTextCompletionEnabled = false
        usesFindPanel = true
        isIncrementalSearchingEnabled = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = NSSize(width: 0, height: 0)
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = false
        textContainer?.containerSize = NSSize(
            width: EditorReadingLayout.textContainerWidth(forContainerWidth: bounds.width, profile: activeReadingProfile),
            height: CGFloat.greatestFiniteMagnitude
        )
        setAccessibilityLabel(String(localized: "Markdown editor"))
        setAccessibilityRole(.textArea)
        setAccessibilityHelp(emptyStatePlaceholder)
        // Accept image drops (a file URL, or raw PNG/TIFF data from another app) so an image can be
        // dragged straight into the doc. `isRichText`/`importsGraphics` stay false — we intercept
        // in `performDragOperation` and insert a Markdown link, never a rich-text attachment.
        registerForDraggedTypes([.fileURL, .png, .tiff])
        configureWritingTools()
        applyDefaultTypography()
    }

    private func configureWritingTools() {
        if #available(macOS 15.0, *) {
            writingToolsBehavior = .none
            allowedWritingToolsResultOptions = [.plainText, .list]
        }
    }

    override func viewDidEndLiveResize() {
        // AppKit's end-of-live-resize revalidation snaps the clip origin to the top of the
        // topmost line fragment — at the document top that's exactly the top text inset
        // (origin 0 → 32), the "text jumps up when I drag-resize the window" bug (traced
        // 2026-07-17: the scroll stays fixed through the whole drag; the snap fires inside
        // `super.viewDidEndLiveResize()`). We deliberately hold a fixed origin during live
        // drags so text simply rewraps downward; re-assert that origin across AppKit's snap,
        // clamped to the still-scrollable range so legitimate bottom overscroll correction
        // (content shorter than the viewport after a widen) survives.
        let originBeforeEndResize = enclosingScrollView?.contentView.bounds.origin.y
        super.viewDidEndLiveResize()
        guard
            let originBeforeEndResize,
            let scrollView = enclosingScrollView,
            let documentView = scrollView.documentView
        else {
            return
        }

        let maximumOriginY = max(0, documentView.frame.height - scrollView.contentView.bounds.height)
        let clampedOriginY = min(max(originBeforeEndResize, 0), maximumOriginY)
        guard abs(scrollView.contentView.bounds.origin.y - clampedOriginY) > 0.5 else {
            return
        }

        var restoredOrigin = scrollView.contentView.bounds.origin
        restoredOrigin.y = clampedOriginY
        if let clipView = scrollView.contentView as? LineformEditorClipView {
            clipView.setBoundsOriginBypassingVerticalLock(restoredOrigin)
        } else {
            scrollView.contentView.setBoundsOrigin(restoredOrigin)
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    override func setFrameSize(_ newSize: NSSize) {
        // Crash fix (2026-07-05): while one of OUR `ensureLayout(for:)` calls below is running,
        // AppKit's typesetter resizes the text view after each line fragment it lays out
        // (`_resizeTextViewForTextContainer` → here). Running the full body then re-enters
        // `ensureLayout` mid-layout and recurses once per remaining fragment — a stack overflow
        // on a large not-yet-laid-out document. Those typesetter-driven resizes only need the
        // plain frame change; the outer call finishes its own preservation afterwards.
        guard !isRunningLayoutSensitiveEnsureLayout else {
            super.setFrameSize(newSize)
            return
        }
        // A request a fraction of a point under the current height ends where it started:
        // `sizePreservingScrollableDocumentHeight` rounds the height up. AppKit sends one on
        // every keystroke when the layout height ends in .5 (a 23 pt heading at the 1.3 line
        // height), and the preservation below cost 1.8 ms per key in a long note (2026-12-27).
        if hasAppliedTextContainerLayout, newSize.width == frame.width, newSize.height < frame.height,
           ceil(newSize.height) == frame.height {
            return
        }

        let previousVerticalScrollOrigin = enclosingScrollView?.contentView.bounds.origin.y
        preserveVisibleLayoutAnchorDuring(
            preservesVisualAnchor: shouldPreserveVisualLayoutAnchorDuringLayoutTransition(),
            restoresAfterDeferredLayout: true
        ) {
            super.setFrameSize(sizePreservingScrollableDocumentHeight(for: newSize))
            updateTextContainerLayout(for: activeReadingProfile, preservingVerticalScrollOrigin: previousVerticalScrollOrigin)
            restoreVerticalScrollOrigin(previousVerticalScrollOrigin)
        }
        // The pill sits at a line's end, which moved with the column.
        if embeddedImagePillStorage?.pill.isHidden == false { refreshEmbeddedImagePill() }
    }

    /// `anchoringCharacterAt` anchors on that character instead of the first visible one (History
    /// mode's counter keeps the focused passage's first line in place).
    func preserveVisibleLayoutAnchorDuring(
        preservesVisualAnchor: Bool = true,
        restoresAfterDeferredLayout: Bool = false,
        verticalScrollOrigin: CGFloat? = nil,
        anchoringCharacterAt anchorCharacter: Int? = nil,
        _ updates: () -> Void
    ) {
        // Re-entrancy guard (crash fix, 2026-07-05): AppKit resizes the text view from INSIDE
        // typesetting (`_resizeTextViewForTextContainer` while filling layout holes), which
        // lands back in `setFrameSize` → here while an outer preservation is already running.
        // Capturing a visual anchor calls `ensureLayout(for:)` MID-layout, which typesets one
        // more fragment, resizes again, and recurses — once per remaining line fragment, a
        // guaranteed stack overflow on a large not-yet-laid-out document. Nested calls
        // therefore skip anchor capture (scroll-origin restore only — no ensureLayout); the
        // OUTERMOST call still captures and restores its anchor last, so the final scroll
        // position is unchanged.
        let isNestedPreservation = isPreservingVisibleLayoutAnchor
        isPreservingVisibleLayoutAnchor = true
        defer { isPreservingVisibleLayoutAnchor = isNestedPreservation }
        let preservesVisualAnchor = preservesVisualAnchor && !isNestedPreservation

        if isNestedPreservation {
            // The OUTERMOST preservation owns the final scroll position; its visual-anchor
            // restore runs after this nested pass returns. A nested pass therefore only re-pins
            // the origin for interim stability — it must NOT clear the outer pass's pending
            // anchor and must NOT schedule a deferred restore: during a live window drag those
            // deferred restores fired a runloop later with a PRE-REWRAP origin and overwrote
            // the outer anchor's correct restore, which is exactly the "text loses its place
            // when the window is drag-resized" bug (diagnosed from the live trace, 2026-07-17).
            let verticalScrollOriginToRestore = verticalScrollOrigin
                ?? enclosingScrollView?.contentView.bounds.origin.y
            updates()
            restoreVerticalScrollOrigin(verticalScrollOriginToRestore)
            return
        }

        if !preservesVisualAnchor {
            pendingDeferredVisualLayoutAnchor = nil
        }

        let verticalScrollOriginToRestore = preservesVisualAnchor
            ? nil
            : verticalScrollOrigin ?? enclosingScrollView?.contentView.bounds.origin.y
        let visualAnchor = preservesVisualAnchor ? visualLayoutAnchorForPreservation(anchorCharacter: anchorCharacter) : nil
        updates()
        if let visualAnchor {
            restoreVisualLayoutAnchor(visualAnchor)
        } else {
            restoreVerticalScrollOrigin(verticalScrollOriginToRestore)
        }
        if restoresAfterDeferredLayout {
            if let visualAnchor {
                restoreVisualLayoutAnchorAfterDeferredLayout(visualAnchor)
            } else {
                restoreVerticalScrollOriginAfterDeferredLayout(verticalScrollOriginToRestore)
            }
        }
    }

    func shouldPreserveVisualLayoutAnchorDuringLayoutTransition() -> Bool {
        guard !smoothsHorizontalInsetChanges else {
            return false
        }
        // During a MANUAL window drag, text must behave like plain text: the scroll origin stays
        // fixed and the content simply rewraps downward. Character-anchoring here kept a
        // mid-paragraph character stationary, which visibly slid the surrounding lines UP while
        // the user dragged — "text should wrap down, that's it" (user decision, 2026-07-17).
        // Anchoring still applies to non-live width changes (sidebar/drawer transitions), where
        // keeping the reading position is the right behavior.
        guard !inLiveResize else {
            return false
        }
        return true
    }

    func writingToolsWillBegin() {
        isLineformWritingToolsSessionActive = true
    }

    func writingToolsDidEnd() {
        isLineformWritingToolsSessionActive = false
    }

    /// Spell-checks only the prose parts of `range`, calling `super` once per checkable
    /// sub-range so a paragraph containing `inlineCode` still gets its real typos flagged.
    ///
    /// This IS the as-you-type path: AppKit routes continuous checking through here (verified
    /// 2026-07-26 — `docs/notes/2026-07-26-spell-check-probe-findings.md`), handing over roughly
    /// the visible chunk around the caret, and `textView(_:willCheckTextIn:options:types:)`
    /// fires downstream of each `super` call.
    ///
    /// Load-bearing: `MarkdownSpellCheckRegions` is scoped by construction. Do NOT substitute
    /// `MarkdownWritingToolsProtection.ignoredRanges` or `MarkdownRangeAnalyzer.ranges(in:)`
    /// here — both are whole-document (18 ms at 730 KB) and this runs as the user types.
    override func checkText(
        in range: NSRange,
        types checkingTypes: NSTextCheckingTypes,
        options: [NSSpellChecker.OptionKey: Any]
    ) {
        guard isContinuousSpellCheckingEnabled else {
            // An explicit "Check Document Now" with continuous checking off should behave
            // exactly as AppKit intends, unsuppressed.
            super.checkText(in: range, types: checkingTypes, options: options)
            return
        }

        for subRange in MarkdownSpellCheckRegions.checkableRanges(
            in: string as NSString,
            enclosing: range,
            highlighter: markdownHighlighter
        ) {
            super.checkText(in: subRange, types: checkingTypes, options: options)
        }
    }

    /// Broadcast when the spell-check preference is toggled, so every open text view follows —
    /// not just the one that happened to be first responder.
    static let spellCheckingDidChangeNotification = Notification.Name("LineformSpellCheckingDidChange")

    /// Edit ▸ Spelling and Grammar ▸ Check Spelling While Typing is the only control for this
    /// feature. AppKit flips the flag on the first responder; we persist the result and tell
    /// every other open view, because the preference is app-wide and two windows disagreeing
    /// reads as a bug.
    override func toggleContinuousSpellChecking(_ sender: Any?) {
        super.toggleContinuousSpellChecking(sender)
        let isEnabled = isContinuousSpellCheckingEnabled
        LineformSettingsStore.shared.checksSpellingWhileTyping = isEnabled
        applySpellCheckingEnabled(isEnabled)
        NotificationCenter.default.post(
            name: Self.spellCheckingDidChangeNotification,
            object: nil,
            userInfo: ["enabled": isEnabled]
        )
    }

    @objc private func spellCheckingPreferenceDidChange(_ notification: Notification) {
        guard let isEnabled = notification.userInfo?["enabled"] as? Bool,
              isEnabled != isContinuousSpellCheckingEnabled else {
            return
        }
        isContinuousSpellCheckingEnabled = isEnabled
        applySpellCheckingEnabled(isEnabled)
    }

    /// Turning checking on does NOT make AppKit re-examine text that is already laid out, so the
    /// underlines would not appear until the next keystroke — the toggle would look broken.
    /// Turning it off leaves the existing underlines drawn, for the same reason. Both directions
    /// have to be applied by hand.
    private func applySpellCheckingEnabled(_ isEnabled: Bool) {
        guard let layoutManager else { return }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.spellingState, forCharacterRange: fullRange)
        guard isEnabled else { return }

        let visible = visibleCharacterRangeForLayoutPreservation() ?? fullRange
        checkText(
            in: visible,
            types: NSTextCheckingResult.CheckingType.spelling.rawValue,
            options: [:]
        )
    }

    func writingToolsIgnoredRanges(in enclosingRange: NSRange) -> [NSValue] {
        MarkdownWritingToolsProtection
            .ignoredRanges(in: string, enclosingRange: enclosingRange)
            .map { NSValue(range: $0) }
    }

    private func drawSearchHighlightsIfNeeded() {
        guard !searchHighlightRanges.isEmpty else {
            return
        }

        let rangesToDraw = EditorSearchResolver.visibleMatches(
            searchHighlightRanges,
            activeRange: activeSearchHighlightRange,
            visibleCharacterRange: visibleCharacterRangeForLayoutPreservation()
        )

        for range in rangesToDraw {
            let isActive = range == activeSearchHighlightRange
            let color = isActive
                ? NSColor.controlAccentColor.withAlphaComponent(LineformColors.washAlpha(0.22, over: backgroundColor))
                : NSColor.systemYellow.withAlphaComponent(LineformColors.washAlpha(0.28, over: backgroundColor))
            color.setFill()

            for rect in rectsForCharacterRange(range) {
                rect.insetBy(dx: -2, dy: -1).fill()
            }
        }
    }

    private func isEventInsideFloatingControl(_ event: NSEvent) -> Bool {
        guard let window else {
            return false
        }

        if EditorFloatingControlHitTestRegistry.contains(windowPoint: event.locationInWindow, in: window) {
            return true
        }
        // The selection toolbar / comment card is a subview: its own cursors (arrow, open hand,
        // the note's I-beam) win. Without this the editor re-asserted its I-beam on every move and
        // the grip's hand flickered.
        if let hosting = selectionToolbarStorage?.hostingView, hosting.superview === self {
            let local = hosting.convert(event.locationInWindow, from: nil)
            let inset = SelectionToolbarHostingView.shadowInset
            return hosting.bounds.insetBy(dx: inset, dy: inset).contains(local)
        }
        return false
    }

    private func drawEmptyStatePlaceholderIfNeeded() {
        guard string.isEmpty, window?.firstResponder !== self else {
            return
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font ?? .systemFont(ofSize: CGFloat(activeReadingProfile.fontSize)),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let origin = NSPoint(x: textContainerInset.width, y: textContainerInset.height)
        emptyStatePlaceholder.draw(at: origin, withAttributes: attributes)
    }

    private func drawReadingRulerIfNeeded() {
        guard activeReadingProfile.readingRulerEnabled else {
            return
        }

        guard let rect = rectForAssistRange(ReadingAssistRangeResolver.focusRange(
            in: string,
            selectedRange: selectedRange(),
            mode: .currentLine
        )) else {
            return
        }

        NSColor.controlAccentColor.withAlphaComponent(LineformColors.washAlpha(Self.readingRulerFillOpacity, over: backgroundColor)).setFill()
        rect.insetBy(dx: -6, dy: -2).fill()
    }

    private func rectForAssistRange(_ characterRange: NSRange?) -> NSRect? {
        guard let rect = rectForCharacterRange(characterRange) else {
            return nil
        }

        var fullWidthRect = rect
        fullWidthRect.size.width = max(rect.width, bounds.width - textContainerInset.width * 2)
        return fullWidthRect
    }

    private func rectForCharacterRange(_ characterRange: NSRange?) -> NSRect? {
        rectsForCharacterRange(characterRange).first
    }

    func rectsForCharacterRange(_ characterRange: NSRange?) -> [NSRect] {
        guard
            let characterRange,
            characterRange.length > 0,
            let layoutManager,
            let textContainer
        else {
            return []
        }

        let safeRange = NSIntersectionRange(characterRange, NSRange(location: 0, length: (string as NSString).length))
        guard safeRange.length > 0 else {
            return []
        }

        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: safeRange, actualCharacterRange: nil)
        var rects: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            var adjustedRect = rect
            adjustedRect.origin.x += self.textContainerOrigin.x
            adjustedRect.origin.y += self.textContainerOrigin.y
            rects.append(adjustedRect)
        }

        if rects.isEmpty {
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            rects.append(rect)
        }

        return rects
    }

    private func centerSelectionForTypewriterModeIfNeeded() {
        guard activeReadingProfile.typewriterModeEnabled else {
            return
        }

        guard let scrollView = enclosingScrollView else {
            return
        }

        guard let rect = rectForAssistRange(ReadingAssistRangeResolver.focusRange(
            in: string,
            selectedRange: selectedRange(),
            mode: .currentLine
        )) else {
            return
        }

        let visibleBounds = scrollView.contentView.bounds
        scrollView.contentView.setBoundsOrigin(Self.typewriterScrollOrigin(for: rect, visibleBounds: visibleBounds))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Forwards to LineformCore's `TypewriterScroll.origin` with no end limit, which is the Mac's
    /// formula unchanged: `max(0, lineRect.midY − visibleBounds.height / 2)`.
    static func typewriterScrollOrigin(for lineRect: NSRect, visibleBounds: NSRect) -> NSPoint {
        TypewriterScroll.origin(for: lineRect, visibleBounds: visibleBounds, contentHeight: .greatestFiniteMagnitude)
    }

    private func updateTypewriterScrollState(from previousProfile: ReadingProfile, to profile: ReadingProfile) {
        guard previousProfile.typewriterModeEnabled != profile.typewriterModeEnabled else {
            return
        }

        if profile.typewriterModeEnabled {
            scrollOriginBeforeTypewriterMode = enclosingScrollView?.contentView.bounds.origin
            return
        }

        guard let scrollOriginBeforeTypewriterMode, let scrollView = enclosingScrollView else {
            self.scrollOriginBeforeTypewriterMode = nil
            return
        }

        scrollView.contentView.setBoundsOrigin(scrollOriginBeforeTypewriterMode)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        self.scrollOriginBeforeTypewriterMode = nil
    }

    private func updateTextContainerLayout(
        for profile: ReadingProfile,
        preservingVerticalScrollOrigin previousVerticalScrollOrigin: CGFloat? = nil
    ) {
        let verticalScrollOriginToRestore = previousVerticalScrollOrigin ?? enclosingScrollView?.contentView.bounds.origin.y
        setTextContainerLayout(
            targetInset: NSSize(
                width: EditorReadingLayout.horizontalInset(forContainerWidth: bounds.width, profile: profile),
                height: 32
            ),
            targetContainerWidth: EditorReadingLayout.textContainerWidth(forContainerWidth: bounds.width, profile: profile),
            preservingVerticalScrollOrigin: verticalScrollOriginToRestore
        )
        textContainer?.widthTracksTextView = false
        restoreVerticalScrollOrigin(verticalScrollOriginToRestore)
    }

    private func sizePreservingScrollableDocumentHeight(for proposedSize: NSSize) -> NSSize {
        guard
            isVerticallyResizable,
            enclosingScrollView != nil,
            let layoutManager,
            let textContainer
        else {
            return proposedSize
        }

        let targetContainerWidth = EditorReadingLayout.textContainerWidth(
            forContainerWidth: proposedSize.width,
            profile: activeReadingProfile
        )
        textContainer.widthTracksTextView = false
        if !smoothsHorizontalInsetChanges && horizontalInsetAnimationTimer == nil {
            textContainer.containerSize = NSSize(
                width: targetContainerWidth,
                height: CGFloat.greatestFiniteMagnitude
            )
        }
        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }

        let minimumDocumentHeight = ceil(
            layoutManager.usedRect(for: textContainer).height + textContainerInset.height * 2
        )
        return NSSize(
            width: proposedSize.width,
            height: max(proposedSize.height, minimumDocumentHeight)
        )
    }

    private func setTextContainerLayout(
        targetInset: NSSize,
        targetContainerWidth: CGFloat,
        preservingVerticalScrollOrigin previousVerticalScrollOrigin: CGFloat? = nil
    ) {
        defer {
            hasAppliedTextContainerLayout = true
        }

        let verticalScrollOriginToRestore = previousVerticalScrollOrigin ?? enclosingScrollView?.contentView.bounds.origin.y

        if
            horizontalInsetAnimationTimer != nil,
            textContainerLayoutDiffers(fromInset: targetInset, containerWidth: targetContainerWidth)
        {
            animateTextContainerLayout(
                toInset: targetInset,
                containerWidth: targetContainerWidth,
                preservingVerticalScrollOrigin: verticalScrollOriginToRestore
            )
            return
        }

        guard
            smoothsHorizontalInsetChanges,
            hasAppliedTextContainerLayout,
            textContainerLayoutDiffers(fromInset: targetInset, containerWidth: targetContainerWidth)
        else {
            horizontalInsetAnimationTimer?.invalidate()
            horizontalInsetAnimationTimer = nil
            textContainerInset = targetInset
            textContainer?.containerSize = NSSize(
                width: targetContainerWidth,
                height: CGFloat.greatestFiniteMagnitude
            )
            restoreVerticalScrollOrigin(verticalScrollOriginToRestore)
            return
        }

        animateTextContainerLayout(
            toInset: targetInset,
            containerWidth: targetContainerWidth,
            preservingVerticalScrollOrigin: verticalScrollOriginToRestore
        )
    }

    private func textContainerLayoutDiffers(fromInset targetInset: NSSize, containerWidth targetContainerWidth: CGFloat) -> Bool {
        abs(textContainerInset.width - targetInset.width) > 0.5
            || abs((textContainer?.containerSize.width ?? 0) - targetContainerWidth) > 0.5
    }

    private func animateTextContainerLayout(
        toInset targetInset: NSSize,
        containerWidth targetContainerWidth: CGFloat,
        preservingVerticalScrollOrigin previousVerticalScrollOrigin: CGFloat?
    ) {
        if horizontalInsetAnimationTimer != nil {
            horizontalInsetAnimationTargetInset = targetInset
            horizontalInsetAnimationTargetContainerWidth = targetContainerWidth
            if horizontalInsetAnimationVerticalScrollOrigin == nil {
                horizontalInsetAnimationVerticalScrollOrigin = previousVerticalScrollOrigin
            }
            return
        }

        horizontalInsetAnimationStartInset = textContainerInset
        horizontalInsetAnimationTargetInset = targetInset
        horizontalInsetAnimationStartContainerWidth = textContainer?.containerSize.width ?? targetContainerWidth
        horizontalInsetAnimationTargetContainerWidth = targetContainerWidth
        horizontalInsetAnimationVerticalScrollOrigin = previousVerticalScrollOrigin
        horizontalInsetAnimationDurationValue = max(horizontalInsetAnimationDuration, 0.01)
        horizontalInsetAnimationStartDate = Date()
        horizontalInsetAnimationLastUpdateDate = horizontalInsetAnimationStartDate
        applyHorizontalInsetAnimationProgress(0)

        let timer = Timer(
            timeInterval: 1.0 / 120.0,
            target: self,
            selector: #selector(handleHorizontalInsetAnimationTimer(_:)),
            userInfo: nil,
            repeats: true
        )
        horizontalInsetAnimationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Ends the animation now, at its target. Safe to call when none is running.
    private func finishHorizontalInsetAnimationImmediately() {
        guard let timer = horizontalInsetAnimationTimer else { return }
        timer.invalidate()
        horizontalInsetAnimationTimer = nil
        textContainerInset = horizontalInsetAnimationTargetInset
        textContainer?.containerSize = NSSize(
            width: horizontalInsetAnimationTargetContainerWidth,
            height: CGFloat.greatestFiniteMagnitude
        )
        restoreVerticalScrollOrigin(horizontalInsetAnimationVerticalScrollOrigin)
    }

    @objc private func handleHorizontalInsetAnimationTimer(_ timer: Timer) {
        let updateDate = Date()
        let elapsed = updateDate.timeIntervalSince(horizontalInsetAnimationStartDate)

        // Watchdog. The convergence check below compares against `textContainer?.containerSize`
        // defaulted to 0, but the write it is checking is `textContainer?.containerSize = …` — so
        // if the text container is ever gone the target is unreachable and the timer would spin
        // forever, holding this view alive. Any run past the animation's own duration by this
        // margin is a bug, not a slow frame; end it at the target.
        if elapsed > horizontalInsetAnimationDurationValue + Self.horizontalInsetAnimationGracePeriod {
            finishHorizontalInsetAnimationImmediately()
            return
        }
        let elapsedSinceLastUpdate = max(updateDate.timeIntervalSince(horizontalInsetAnimationLastUpdateDate), 0)
        horizontalInsetAnimationLastUpdateDate = updateDate
        let progress = min(max(elapsed / horizontalInsetAnimationDurationValue, 0), 1)
        applyHorizontalInsetAnimationProgress(
            CGFloat(progress),
            maximumStep: Self.maximumHorizontalInsetAnimationSpeed * CGFloat(elapsedSinceLastUpdate)
        )

        if
            progress >= 1,
            !textContainerLayoutDiffers(
                fromInset: horizontalInsetAnimationTargetInset,
                containerWidth: horizontalInsetAnimationTargetContainerWidth
            )
        {
            textContainerInset = horizontalInsetAnimationTargetInset
            textContainer?.containerSize = NSSize(
                width: horizontalInsetAnimationTargetContainerWidth,
                height: CGFloat.greatestFiniteMagnitude
            )
            restoreVerticalScrollOrigin(horizontalInsetAnimationVerticalScrollOrigin)
            restoreVerticalScrollOriginAfterDeferredLayout(horizontalInsetAnimationVerticalScrollOrigin)
            timer.invalidate()
            if horizontalInsetAnimationTimer === timer {
                horizontalInsetAnimationTimer = nil
            }
        }
    }

    private func applyHorizontalInsetAnimationProgress(_ progress: CGFloat, maximumStep: CGFloat = 0) {
        let horizontalDelta = horizontalInsetAnimationTargetInset.width - horizontalInsetAnimationStartInset.width
        let desiredWidth = horizontalInsetAnimationStartInset.width + horizontalDelta * Self.clampedProgress(progress)
        let currentWidth = textContainerInset.width
        let nextInsetWidth: CGFloat
        let remainingDistance = desiredWidth - currentWidth
        if maximumStep <= 0 || abs(remainingDistance) <= maximumStep {
            nextInsetWidth = desiredWidth
        } else {
            nextInsetWidth = currentWidth + maximumStep * (remainingDistance < 0 ? -1 : 1)
        }

        textContainerInset = NSSize(
            width: nextInsetWidth,
            height: horizontalInsetAnimationTargetInset.height
        )
        let containerWidthDelta = horizontalInsetAnimationTargetContainerWidth - horizontalInsetAnimationStartContainerWidth
        let desiredContainerWidth = horizontalInsetAnimationStartContainerWidth + containerWidthDelta * Self.clampedProgress(progress)
        let currentContainerWidth = textContainer?.containerSize.width ?? desiredContainerWidth
        let nextContainerWidth: CGFloat
        let remainingContainerWidthDistance = desiredContainerWidth - currentContainerWidth
        if maximumStep <= 0 || abs(remainingContainerWidthDistance) <= maximumStep {
            nextContainerWidth = desiredContainerWidth
        } else {
            nextContainerWidth = currentContainerWidth + maximumStep * (remainingContainerWidthDistance < 0 ? -1 : 1)
        }
        textContainer?.containerSize = NSSize(
            width: nextContainerWidth,
            height: CGFloat.greatestFiniteMagnitude
        )
        restoreVerticalScrollOrigin(horizontalInsetAnimationVerticalScrollOrigin)
        restoreVerticalScrollOriginAfterDeferredLayout(horizontalInsetAnimationVerticalScrollOrigin)
        needsDisplay = true
    }

    private static func clampedProgress(_ progress: CGFloat) -> CGFloat {
        min(max(progress, 0), 1)
    }

    private func restoreVerticalScrollOrigin(_ previousVerticalScrollOrigin: CGFloat?) {
        guard
            let previousVerticalScrollOrigin,
            let scrollView = enclosingScrollView
        else {
            return
        }

        var restoredOrigin = scrollView.contentView.bounds.origin
        guard abs(restoredOrigin.y - previousVerticalScrollOrigin) > 0.01 else {
            return
        }

        restoredOrigin.y = previousVerticalScrollOrigin
        scrollView.contentView.setBoundsOrigin(restoredOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private struct VisualLayoutAnchor {
        let characterRange: NSRange
        let yInWindow: CGFloat
        /// True when the view was scrolled to the very top at capture time. The restore then pins
        /// the origin to 0 outright: character-anchoring quantizes to the top-edge character and
        /// can wobble by ±1 line per resize frame, which at the top of the document reads as the
        /// text bouncing up and settling back while the window is drag-resized (user report,
        /// 2026-07-17). At the top there is nothing to anchor — the top IS the anchor.
        let capturedAtTop: Bool
    }

    private func visualLayoutAnchorForPreservation(anchorCharacter: Int? = nil) -> VisualLayoutAnchor? {
        guard
            let visibleRange = visibleCharacterRangeForLayoutPreservation(),
            visibleRange.location < (string as NSString).length,
            let scrollView = enclosingScrollView
        else {
            return nil
        }

        let location = anchorCharacter.map { min(max(0, $0), (string as NSString).length - 1) } ?? visibleRange.location
        let characterRange = NSRange(location: location, length: 1)
        guard let yInWindow = yPositionInWindow(for: characterRange) else {
            return nil
        }

        return VisualLayoutAnchor(
            characterRange: characterRange,
            yInWindow: yInWindow,
            // An explicit anchor is held in place even at the top of the document.
            capturedAtTop: anchorCharacter == nil && scrollView.contentView.bounds.origin.y <= 1
        )
    }

    private func restoreVisualLayoutAnchor(_ anchor: VisualLayoutAnchor?) {
        guard let anchor, let scrollView = enclosingScrollView else {
            return
        }

        // Top pin: a view that was at the top stays exactly at the top through the rewrap.
        if anchor.capturedAtTop {
            var restoredOrigin = scrollView.contentView.bounds.origin
            guard restoredOrigin.y > 0.5 else {
                return
            }
            restoredOrigin.y = 0
            if let clipView = scrollView.contentView as? LineformEditorClipView {
                clipView.setBoundsOriginBypassingVerticalLock(restoredOrigin)
            } else {
                scrollView.contentView.setBoundsOrigin(restoredOrigin)
            }
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return
        }

        guard let currentY = yPositionInWindow(for: anchor.characterRange) else {
            return
        }

        let verticalDelta = currentY - anchor.yInWindow
        guard abs(verticalDelta) > 0.5 else {
            return
        }

        var restoredOrigin = scrollView.contentView.bounds.origin
        restoredOrigin.y -= verticalDelta
        // The anchor restore must land even while the clip view's transition lock is pinning
        // ordinary scrolls (manual window resize re-engages that lock on every width change);
        // the bypass also re-points the lock at the corrected origin.
        if let clipView = scrollView.contentView as? LineformEditorClipView {
            clipView.setBoundsOriginBypassingVerticalLock(restoredOrigin)
        } else {
            scrollView.contentView.setBoundsOrigin(restoredOrigin)
        }
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func restoreVisualLayoutAnchorAfterDeferredLayout(_ anchor: VisualLayoutAnchor?) {
        guard anchor != nil else {
            return
        }

        pendingDeferredVisualLayoutAnchor = anchor
        guard !hasScheduledDeferredVisualLayoutAnchorRestore else {
            return
        }

        hasScheduledDeferredVisualLayoutAnchorRestore = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            let pendingAnchor = pendingDeferredVisualLayoutAnchor
            pendingDeferredVisualLayoutAnchor = nil
            hasScheduledDeferredVisualLayoutAnchorRestore = false
            restoreVisualLayoutAnchor(pendingAnchor)
            DispatchQueue.main.async { [weak self] in
                self?.restoreVisualLayoutAnchor(pendingAnchor)
            }
        }
    }

    private func restoreVerticalScrollOriginAfterDeferredLayout(_ verticalScrollOrigin: CGFloat?) {
        guard let verticalScrollOrigin else {
            return
        }

        pendingDeferredVerticalScrollOrigin = verticalScrollOrigin
        guard !hasScheduledDeferredVerticalScrollOriginRestore else {
            return
        }

        hasScheduledDeferredVerticalScrollOriginRestore = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            let pendingScrollOrigin = pendingDeferredVerticalScrollOrigin
            pendingDeferredVerticalScrollOrigin = nil
            hasScheduledDeferredVerticalScrollOriginRestore = false
            restoreVerticalScrollOrigin(pendingScrollOrigin)
            DispatchQueue.main.async { [weak self] in
                self?.restoreVerticalScrollOrigin(pendingScrollOrigin)
            }
        }
    }

    private func yPositionInWindow(for characterRange: NSRange) -> CGFloat? {
        guard let rect = rectForCharacterRange(characterRange) else {
            return nil
        }

        return convert(rect, to: nil).midY
    }

    private func applyFormattingCommand(_ command: MarkdownFormattingCommand) {
        let edit = command.apply(to: string, selectedRange: selectedRange())
        applyWholeTextReplacement(edit)
    }

    private func applyWholeTextEdit(replacing range: NSRange, with replacement: String, selectedRange: NSRange) {
        var edited = string
        guard let swiftRange = Range(range, in: edited) else {
            return
        }
        edited.replaceSubrange(swiftRange, with: replacement)
        applyWholeTextReplacement(MarkdownEdit(text: edited, selectedRange: selectedRange))
    }

    /// Apply a Find & Replace edit produced off the responder chain (from the SwiftUI replace
    /// bar via the `requestedReplacement` channel). Uses the same single-undo-step path as the
    /// formatting commands, then scrolls the resulting selection into view so a replaced /
    /// find-next match is visible.
    ///
    /// Idempotent on text: `applyWholeTextReplacement`'s `didChangeText` mutates `document.text`
    /// mid-update, so SwiftUI can run another `updateNSView` pass before the async
    /// `requestedReplacement = nil` lands and re-enter here with the same edit. Re-running
    /// `setAttributedString` would register a SECOND undo step, breaking "Replace All = one ⌘Z";
    /// so when the text already matches we only re-assert the selection and return.
    func applyExternalReplacement(_ edit: MarkdownEdit) {
        guard string != edit.text else {
            setSelectedRange(edit.selectedRange)
            scrollRangeToVisible(edit.selectedRange)
            return
        }
        applyWholeTextReplacement(edit)
        scrollRangeToVisible(edit.selectedRange)
    }

    private func applyWholeTextReplacement(_ edit: MarkdownEdit) {
        let fullRange = NSRange(location: 0, length: (string as NSString).length)

        guard shouldChangeText(in: fullRange, replacementString: edit.text) else {
            return
        }

        textStorage?.setAttributedString(NSAttributedString(string: edit.text, attributes: MarkdownSyntaxHighlighter.baseAttributes(for: activeReadingProfile)))
        didChangeText()
        setSelectedRange(edit.selectedRange)
        refreshMarkdownHighlighting()
    }
}

enum LineformTextContextMenuPresentation {
    static let allowsContextMenuPlugIns = false
    static let cutTitle = String(localized: "Cut")
    static let copyTitle = String(localized: "Copy")
    static let pasteTitle = String(localized: "Paste")
    static let titleTitle = String(localized: "Heading 1")
    static let sectionTitle = String(localized: "Heading 2")
    static let boldTitle = String(localized: "Bold")
    static let italicTitle = String(localized: "Italic")
    static let codeTitle = String(localized: "Code")
    static let bulletedListTitle = String(localized: "Bulleted List")
    static let linkTitle = String(localized: "Link")
    static let convertToPlainTextTitle = String(localized: "Convert to Plain Text")
    static let convertToMarkdownTitle = String(localized: "Convert to Markdown")
    static let learnSpellingTitle = String(localized: "Learn Spelling")
    static let ignoreSpellingTitle = String(localized: "Ignore Spelling")
    static let noGuessesTitle = String(localized: "No Guesses Found")
    /// Conditional: offered only for a non-empty selection the History controller accepts, so it
    /// is not part of `commandTitles(for:)` (the rows every menu carries).
    /// "Replace With…" (2026-11-14; was "Add Alternative…", before that "Add to History"): enters
    /// History on the selection with the "Type a replacement" field open (2026-11-13;
    /// was "Add to History"). The ellipsis: the item asks for more input.
    static let addToHistoryTitle = String(localized: "Replace With…")
    /// The AI group (its titles, entries and the single-word rule) lives in LineformCore's
    /// `AIMenuPresentation`, shared with the iPhone; these forward under the old names.
    /// Conditional (connected, a selection with prose), so not part of `commandTitles(for:)`.
    static var aiRewriteMenuTitle: String { AIMenuPresentation.aiRewriteMenuTitle }
    static var aiMarkMenuTitle: String { AIMenuPresentation.aiMarkMenuTitle }
    typealias AIMenuEntry = AIMenuPresentation.AIMenuEntry

    static func aiMenuEntries(selectedText: String, sentenceCount: () -> Int) -> [AIMenuEntry] {
        AIMenuPresentation.aiMenuEntries(selectedText: selectedText, sentenceCount: sentenceCount)
    }

    static func isSingleWord(_ text: String) -> Bool {
        AIMenuPresentation.isSingleWord(text)
    }

    /// The single suggestion to offer for a misspelling, or none.
    ///
    /// `NSSpellChecker.guesses` is a broad phonetic net, not an answer: for "teh" it returns
    /// the, ten, tbh, tex, feh, yeh, tea, ted — one plausible fix and seven near-random words.
    /// Listing them buries the right answer in noise and makes the menu read like a word game.
    /// The list IS ranked, though, so the first entry is the real candidate ("the" for "teh",
    /// "before" for "befor").
    ///
    /// `correction` is a separate, higher-confidence API — the fix autocorrect would apply — but
    /// it returns nil whenever the system-wide "Correct spelling automatically" setting is off,
    /// which is unrelated to this app and cannot be relied on. So it is preferred when present
    /// and the top guess is the fallback.
    ///
    /// Anyone wanting the full list has Edit ▸ Spelling and Grammar ▸ Show Spelling and Grammar
    /// (⌘:) — the system panel, which shows everything.
    /// Whether right-clicking a misspelling should collapse the selection onto it.
    ///
    /// Yes when there is no meaningful selection — seeing the word highlighted is how the user
    /// knows what a correction will replace. No when a non-empty selection already covers it:
    /// this menu also carries Bold, Italic, and Link, which act on the selection, so silently
    /// shrinking a selected phrase to one word would change what those commands do.
    static func shouldSelectMisspelledWord(wordRange: NSRange, existingSelection: NSRange) -> Bool {
        guard existingSelection.length > 0 else { return true }
        return NSIntersectionRange(wordRange, existingSelection).length == 0
    }

    /// Where the selection should land after a spelling correction is applied.
    ///
    /// When the menu deliberately preserved an existing selection (see
    /// `shouldSelectMisspelledWord`), that selection is kept and resized by the length the
    /// correction changed — otherwise applying the correction would destroy the very selection
    /// the menu went out of its way to protect, and Bold/Italic/Link would no longer act on what
    /// the user had chosen. With no preserved selection, the caret lands after the new word,
    /// which is what every text editor does.
    static func selectionAfterCorrection(
        preservedSelection: NSRange?,
        wordRange: NSRange,
        replacementLength: Int,
        textLength: Int
    ) -> NSRange {
        let caret = NSRange(location: wordRange.location + replacementLength, length: 0)
        guard let preserved = preservedSelection else { return caret }

        // Only a selection that FULLY CONTAINS the word can be preserved correctly: resizing it
        // by the length delta is exact. A partial overlap (half a word selected) would also have
        // its start shifted by the replacement, so there is no honest adjustment — fall back to
        // the caret rather than leave a subtly wrong selection.
        guard preserved.location <= wordRange.location,
              NSMaxRange(preserved) >= NSMaxRange(wordRange) else {
            return caret
        }

        let delta = replacementLength - wordRange.length
        let adjusted = NSRange(
            location: preserved.location,
            length: max(0, preserved.length + delta)
        )
        let clamped = NSIntersectionRange(adjusted, NSRange(location: 0, length: textLength))
        return clamped.length > 0 ? clamped : caret
    }

    /// Whether a range captured when the context menu was built still refers to the same word.
    ///
    /// The document can change while the menu is open — live reload is a debounced async
    /// dispatch and menu tracking runs in a common run-loop mode — so the captured range may
    /// point past the end of the text or at different characters entirely.
    static func isSpellingCorrectionValid(range: NSRange, word: String, in text: NSString) -> Bool {
        guard range.length > 0, NSMaxRange(range) <= text.length else { return false }
        return text.substring(with: range) == word
    }

    static func spellingSuggestions(correction: String?, guesses: [String]) -> [String] {
        if let correction, !correction.isEmpty {
            return [correction]
        }
        guard let best = guesses.first(where: { !$0.isEmpty }) else { return [] }
        return [best]
    }

    static func conversionTitle(for textFormat: LineformTextFormat) -> String {
        switch textFormat {
        case .markdown:
            return convertToPlainTextTitle
        case .plainText:
            return convertToMarkdownTitle
        }
    }

    static func conversionAction(for textFormat: LineformTextFormat) -> Selector {
        switch textFormat {
        case .markdown:
            return #selector(LineformTextView.convertMarkdownToPlainText(_:))
        case .plainText:
            return #selector(LineformTextView.restoreConvertedMarkdown(_:))
        }
    }

    /// The formatting group (Title … Link). Markdown only, and never in History mode: there the
    /// writer is stepping versions, not formatting, and a formatting command would leave History
    /// mode by rewriting the text under the versions being reviewed.
    static func showsFormattingCommands(for textFormat: LineformTextFormat, isHistoryModeActive: Bool) -> Bool {
        textFormat == .markdown && !isHistoryModeActive
    }

    static let formattingCommandTitles = [
        titleTitle,
        sectionTitle,
        boldTitle,
        italicTitle,
        codeTitle,
        bulletedListTitle,
        linkTitle
    ]

    static func commandTitles(for textFormat: LineformTextFormat, isHistoryModeActive: Bool = false) -> [String] {
        let rawTextCommands = [
            cutTitle,
            copyTitle,
            pasteTitle
        ]
        guard showsFormattingCommands(for: textFormat, isHistoryModeActive: isHistoryModeActive) else {
            return rawTextCommands
        }
        return rawTextCommands + formattingCommandTitles
    }

    static var commandTitles: [String] {
        commandTitles(for: .markdown)
    }
}

extension LineformTextView {
    /// Capture the current scroll position as a fraction (0...1) of the scrollable range,
    /// for restoration across a wholesale text replacement (live reload).
    func captureProportionalScrollOffset() -> CGFloat {
        guard let scrollView = enclosingScrollView else { return 0 }
        return ProportionalScrollMath.ratio(
            originY: scrollView.contentView.bounds.origin.y,
            documentHeight: bounds.height,
            viewportHeight: scrollView.contentView.bounds.height
        )
    }

    /// Restore a previously-captured proportional scroll offset against current metrics.
    func restoreProportionalScrollOffset(_ ratio: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let originY = ProportionalScrollMath.originY(
            ratio: ratio,
            documentHeight: laidOutContentHeight(),
            viewportHeight: scrollView.contentView.bounds.height
        )
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: originY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// The document height of the *currently laid-out* content. Uses the layout manager's
    /// used rect (available synchronously after `ensureLayout`) rather than `bounds.height`,
    /// because the text view frame resizes asynchronously after a wholesale text replacement —
    /// so `bounds.height` still reflects the old (pre-replacement) content when restore runs.
    private func laidOutContentHeight() -> CGFloat {
        guard let layoutManager, let textContainer else { return bounds.height }
        runLayoutSensitiveEnsureLayout { layoutManager.ensureLayout(for: textContainer) }
        return layoutManager.usedRect(for: textContainer).height + textContainerInset.height * 2
    }

    /// Neutralize any pending deferred anchor/scroll-origin restore captured before a reload —
    /// its target (the pre-replacement layout) is invalid once the content is replaced.
    func cancelPendingDeferredScrollRestores() {
        pendingDeferredVisualLayoutAnchor = nil
        pendingDeferredVerticalScrollOrigin = nil
    }

    /// Restore a proportional scroll offset now and again across the deferred layout passes,
    /// mirroring the anchor machinery's double-async so the final scroll position is this one.
    func restoreProportionalScrollOffsetAfterDeferredLayout(_ ratio: CGFloat) {
        restoreProportionalScrollOffset(ratio)
        DispatchQueue.main.async { [weak self] in
            self?.restoreProportionalScrollOffset(ratio)
            DispatchQueue.main.async { [weak self] in
                self?.restoreProportionalScrollOffset(ratio)
            }
        }
    }
}

/// Proportional (ratio-based) scroll preservation for wholesale text replacement, where
/// character-range anchors are invalid because ranges shift. Lives in the Editor module
/// because it is scroll/viewport geometry consumed only by the text view.
enum ProportionalScrollMath {
    /// Fraction (0...1) of the scrollable range currently scrolled.
    static func ratio(originY: CGFloat, documentHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        let scrollable = documentHeight - viewportHeight
        guard scrollable > 0 else { return 0 }
        return min(max(originY / scrollable, 0), 1)
    }

    /// The origin Y that restores `ratio` against (possibly new) content metrics.
    static func originY(ratio: CGFloat, documentHeight: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        let scrollable = documentHeight - viewportHeight
        guard scrollable > 0 else { return 0 }
        return min(max(ratio, 0), 1) * scrollable
    }
}

// MARK: - Styled Write line layout

extension LineformTextView {
    /// The storage finished an edit: the tracker moves its code blocks and remembers the edit.
    /// Undo, redo and History's own edits were never announced by `shouldChangeText`.
    @objc fileprivate func textStorageDidProcessEditingForWriteLines(_ notification: Notification) {
        guard let storage = textStorage, storage.editedMask.contains(.editedCharacters) else { return }
        writeLineTracker.storageDidProcessEditing(
            editedRange: storage.editedRange, changeInLength: storage.changeInLength, textLength: storage.length,
            untracked: undoManager?.isUndoing == true || undoManager?.isRedoing == true || isApplyingHistoryEdit)
    }

    /// The instant half of Write's line layout: every line the edit touched gets its heading size
    /// now, so `## ` grows as it is typed. Skipped while an input method is composing; the
    /// composition's own commit runs it.
    func fixWriteLinesAfterEdit() {
        guard !hasMarkedText(), let storage = textStorage else { return }
        guard let caretLine = writeLineTracker.fix(storage, profile: activeReadingProfile, caret: selectedRange().location) else { return }
        // After the storage's `endEditing`: the next characters typed take the line's size.
        typingAttributes = MarkdownWriteLineTracker.typingAttributes(for: caretLine, profile: activeReadingProfile)
    }
}
