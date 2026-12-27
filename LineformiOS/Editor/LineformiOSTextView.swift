import LineformCore
import UIKit

/// The iPhone Markdown editor: a TextKit 1 `UITextView` (the `init(usingTextLayoutManager: false)` stack, see `makeTextKit1`)
/// styled from the reading profile, with the Mac editor's highlighting rules.
///
/// - **Base attributes are whole-document.** Every full pass (load, text replacement, profile
///   change) writes `MarkdownTextStyle.baseAttributes(for:)` over the whole document, so layout is
///   uniform everywhere. Only token inks are scoped: to the visible character range plus
///   `highlightMargin`, snapped to line boundaries (`MarkdownTokenScope`).
/// - **Debounced.** After an edit the token pass runs `typingHighlightDelay` (0.25 s) after the
///   last keystroke, as on the Mac. A scroll re-tokenizes only once the visible window is no
///   longer covered by the last pass. No edit forces a synchronous re-highlight.
/// - **IME-safe.** Every pass, the typing-delay one included, is skipped while an input method is
///   composing (`markedTextRange != nil`), so the composing range is never restyled. A skipped
///   full pass is remembered and the first pass after composition ends catches up.
final class LineformTextView: UITextView, MeasuredSafeAreaPage {
    /// Characters tokenized on each side of the visible range (the Mac's `highlightMargin`).
    static let highlightMargin = 3000
    /// The pause after the last edit before the visible window is re-tokenized (the Mac's 0.25 s).
    static let typingHighlightDelay: TimeInterval = 0.25
    /// Coalesces scroll ticks before the coverage check (the Mac's `scrollHighlightDebounce`).
    static let scrollHighlightDebounce: TimeInterval = 0.05
    /// Top and bottom page inset, in points. The horizontal inset comes from `EditorReadingLayout`.
    static let verticalInset: CGFloat = 20

    /// The reading profile. Setting a different one re-applies the base attributes over the whole
    /// document, the typing attributes, the page, caret and selection colours, and the column
    /// insets from `EditorReadingLayout`.
    var profile: ReadingProfile {
        get { state.profile }
        set {
            let oldValue = state.profile
            state.profile = newValue
            if newValue != oldValue || !hasAppliedProfile {
                let restoredOffset = updateTypewriterScrollState(from: oldValue, to: newValue)
                applyProfile()
                if let restoredOffset { restoreOffsetBeforeTypewriterMode(restoredOffset) }
            }
        }
    }

    // MARK: - Stored state

    /// Every piece of editor state that has a starting value. It lives in one object made on first
    /// use, never in stored properties with default values: UIKit builds this class through the
    /// `textViewUsingTextLayoutManager:` factory, and on that path Swift's property initializers
    /// do not run. Memory is zeroed instead, so a `let` with a default read as nil and crashed, and
    /// an optional `CGPoint` read as `(0, 0)` rather than nil. The only stored property is this
    /// optional class reference, whose zeroed value is nil on every path (`init(usingTextLayoutManager:)`,
    /// `init(frame:textContainer:)`, `init?(coder:)`). `EditorConstructionTests` reads every value
    /// through each path.
    final class State {
        var profile: ReadingProfile = .original
        var readingRulerView: UIView?
        var scrollOffsetBeforeTypewriterMode: CGPoint?
        var isKeyboardAnimating = false
        var spellCheck: SpellCheckPass?
        /// The Headings, Links and Lists rotors' items (`TextNavigationRotors`), made when VoiceOver asks.
        let navigationItems = NavigationItemsCache()
        /// Settings › Check spelling while typing. Off, no pass is scheduled or run.
        var checksSpellingWhileTyping = true
        var spellingUnderlines: CAShapeLayer?
        var needsSpellingUnderlineRedraw = false
        var lastHighlightedTokenRange: NSRange?
        var needsFullHighlight = false
        /// Styled Write's per-edit line check (`fixLineLayoutAfterEdit`): the characters edited
        /// since the last check, whether the next check must cover the whole note, and where the
        /// code blocks and front matter are (moved along with each edit, remade when one changes).
        var lineLayoutEdit: NSRange?
        var lineLayoutNeedsWholeCheck = false
        var protectedLineRanges: [NSRange]?
        var protectedLineRangesEndOpen = false
        /// The edit the writer's replace hook saw coming (`noteLineLayoutReplacing`): where, how
        /// long before, how long after. Only a storage edit matching it exactly counts as seen.
        var lineLayoutAnnouncedEdit: (location: Int, oldLength: Int, newLength: Int)?
        var hasAppliedProfile = false
        var lastLayoutSize: CGSize = .zero
        let pageInsets = PageInsets()
        weak var imageInsertionHost: (any ImageInsertionHost)?
        var imagePasteTask: Task<Void, Never>?
        var imageDropInteraction: UIDropInteraction?
        /// A cross-mode position restore, re-asserted for a few ticks (`scrollCharacterRangeToTopPersistently`).
        var persistentScrollTarget: NSRange?
        var persistentScrollReassertsRemaining = 0
        /// Preview's editor pane: after a size change (the keyboard, the split) the caret is
        /// scrolled back into view.
        var keepsCaretVisibleOnResize = false
        /// The open document's History (`PhoneHistoryController.attach`). Weak: the document owns it.
        weak var historyController: PhoneHistoryController?
        /// True while History applies its own edit (`performHistoryEdit`): the storage hook does
        /// not report it, and it never counts as typing.
        var isApplyingHistoryEdit = false
        /// History mode is ending because the writer typed: the typed character's own echo says
        /// so, and "History closed" would talk over it.
        var isLeavingHistoryForTyping = false
        /// True while `setDocumentText` replaces the whole text: reported as one whole-text
        /// replacement, never as an edit.
        var isReplacingWholeText = false
        /// The text before the next edit, while History listens: each report trims its edit to
        /// the minimal span against it (`textStorageDidProcessEditingForHistory`).
        var historyShadowText: NSMutableString?
        /// History mode's empty undo manager: steps are not undoable one by one. Made on first use.
        var historyStandInUndoManager: UndoManager?
        /// History mode as the view last showed it (read-only, washes, History keys).
        var isShowingHistoryMode = false
        /// The washes History mode draws behind the text. Made on first use.
        var historyWashView: HistoryWashView?
        var needsHistoryWashRedraw = false
        /// The tap that selects a passage in History mode. Made on first use.
        var historyTapRecognizer: UITapGestureRecognizer?
        // AI (logic in LineformiOS/AI/LineformiOSTextView+AI.swift).
        var isAIReviewActive = false
        var isApplyingAIEdit = false
        var aiMarkRanges: [NSRange] = []
        var aiMarkWashLayer: CAShapeLayer?
        var needsAIMarkWashRedraw = false
        var aiRefusalHandler: (() -> Void)?
        var aiDismissMarksHandler: (() -> Void)?
        /// A selection the app set itself (`selectProgrammatically`), and whether it is being set now.
        var programmaticSelection: NSRange?
        var isSettingSelectionProgrammatically = false
        /// The writer touched the app's selection or pressed a key (`SelectionController`).
        var writerInteractionHandler: (() -> Void)?
        // The highlighter selection (LineformiOSTextView+Highlighter.swift).
        var highlighterSelectionView: HighlighterSelectionView?
        /// UIKit's highlight stand-in: its live selection rects (`liveSelectionRange`).
        /// See `setShowsSelectionWithoutFocus`.
        var showsSelectionWithoutFocus = false
        weak var hiddenSelectionHighlightView: HiddenSelectionHighlightView?
        /// Read Aloud's spoken word in Write (`LineformiOSTextView+SpokenWord.swift`).
        var spokenWordStore: ReadSpokenWordState?
        /// The quote bars (`LineformiOSTextView+QuoteBars.swift`).
        var quoteBarsView: QuoteBarsView?
        /// Find: the matches the system find bar asked us to draw, by style.
        var foundTextStyles: [NSRange: UITextSearchFoundTextStyle] = [:]
        var findHighlightsView: FindHighlightsView?
        var needsFindHighlightsRedraw = false
        var findHighlightsDrawnOrigin: CGPoint = .zero
        var needsQuoteBarsRedraw = false
        var quoteBarsDrawnOrigin: CGPoint = .zero
        var replacesSystemSelectionHighlight = false
        var needsHighlighterSelectionRedraw = false
        var highlighterSelectionDrawnOrigin: CGPoint = .zero
        // Change marks (LineformiOSTextView+ChangeMarks.swift). The document owns the marks.
        weak var changeMarks: DocumentChangeMarks?
        var changeMarksView: HighlighterSelectionView?
        var needsChangeMarksRedraw = false
        var changeMarksDrawnOrigin: CGPoint = .zero
        /// The Image button's picker delegate, while a picker is up (LineformiOSTextView+ImagePicker.swift).
        var imagePickerCoordinator: ImagePickerCoordinator?
        /// The document's name at the top of the page (`DocumentNameTag`). Made on first use.
        var nameTag: DocumentNameTag?
        // Pictures in Write (LineformiOSTextView+EmbeddedImages.swift): the fold's layout
        // delegate and index, the chips, the pill, and Embed / Save as File.
        var embeddedFoldLayout: EmbeddedImageFoldLayout?
        var embeddedTextGeneration = 0
        var embeddedChipsView: EmbeddedImageChipsView?
        var needsEmbeddedChipsRedraw = false
        var embeddedChipsDrawnOrigin: CGPoint = .zero
        var lastEmbeddedFoldSelection: NSRange?
        var isSnappingEmbeddedFoldSelection = false
        var embeddedPictureCache: (key: EmbeddedPictureCacheKey, picture: ImageEmbedding.Picture?)?
        var embeddedPill: EmbeddedImagePillButton?
        var needsEmbeddedPillUpdate = false
        var embedSizeCache: [String: Int] = [:]
        var embedSizeInFlight: Set<String> = []
        var embeddedImageTask: Task<Void, Never>?
        /// The page name `setDocumentName` was last given (the large-images "Not Now" key).
        var documentName: String?
        /// "Loading images…" while a note with large embedded images opens.
        var largeImagesLoader: LargeImagesLoaderPill?
        /// `isEditable` from before that load (the page is read-only while it is empty).
        var editableBeforeLargeLoad: Bool?
        #if DEBUG
        var pasteboardForTesting: UIPasteboard?
        #endif
    }

    private var stateStorage: State?

    var state: State {
        if let stateStorage { return stateStorage }
        let state = State()
        stateStorage = state
        return state
    }

    // MARK: Reading assists state (logic in LineformiOSTextView+ReadingAssists.swift)

    /// The Reading Ruler band: the lowest subview, so it sits behind the text. Made on first use.
    var readingRulerView: UIView? {
        get { state.readingRulerView }
        set { state.readingRulerView = newValue }
    }
    /// Where the page was when Typewriter Mode came on; turning it off scrolls back here.
    var scrollOffsetBeforeTypewriterMode: CGPoint? {
        get { state.scrollOffsetBeforeTypewriterMode }
        set { state.scrollOffsetBeforeTypewriterMode = newValue }
    }
    /// The keyboard is animating its frame; Typewriter Mode waits so it does not fight keyboard
    /// avoidance.
    var isKeyboardAnimating: Bool {
        get { state.isKeyboardAnimating }
        set { state.isKeyboardAnimating = newValue }
    }

    // MARK: Spell-check state (logic in LineformiOSTextView+SpellCheck.swift)

    /// This document's spell-check pass and checker, made on first use.
    var spellCheck: SpellCheckPass {
        if let pass = state.spellCheck { return pass }
        let pass = SpellCheckPass()
        state.spellCheck = pass
        return pass
    }
    /// The shape layer that strokes the misspelling underlines. Made on first use.
    var spellingUnderlines: CAShapeLayer? {
        get { state.spellingUnderlines }
        set { state.spellingUnderlines = newValue }
    }
    /// An edit or a re-style moved the text; the next layout pass re-strokes the underlines.
    var needsSpellingUnderlineRedraw: Bool {
        get { state.needsSpellingUnderlineRedraw }
        set { state.needsSpellingUnderlineRedraw = newValue }
    }

    // MARK: Image paste state (logic in LineformiOSTextView+ImagePaste.swift)

    /// The document a pasted or dropped image is saved beside. `MarkdownEditor` sets it to the
    /// open `OpenDocument`; without one, an image paste does nothing.
    var imageInsertionHost: (any ImageInsertionHost)? {
        get { state.imageInsertionHost }
        set { state.imageInsertionHost = newValue }
    }
    /// The image paste or drop in flight, if any (reading the image, saving a new document,
    /// writing the file). Tests await it.
    var imagePasteTask: Task<Void, Never>? {
        get { state.imagePasteTask }
        set { state.imagePasteTask = newValue }
    }

    // MARK: Highlighting state

    /// The range the last token pass covered; a scroll inside it does no work.
    private(set) var lastHighlightedTokenRange: NSRange? {
        get { state.lastHighlightedTokenRange }
        set { state.lastHighlightedTokenRange = newValue }
    }
    #if DEBUG
    /// Lets a test make the next scroll pass find its window uncovered.
    var lastHighlightedTokenRangeForTesting: NSRange? {
        get { lastHighlightedTokenRange }
        set { lastHighlightedTokenRange = newValue }
    }
    #endif
    /// A full pass was skipped during composition; the next pass runs it instead.
    private(set) var needsFullHighlight: Bool {
        get { state.needsFullHighlight }
        set { state.needsFullHighlight = newValue }
    }
    private(set) var hasAppliedProfile: Bool {
        get { state.hasAppliedProfile }
        set { state.hasAppliedProfile = newValue }
    }
    private(set) var lastLayoutSize: CGSize {
        get { state.lastLayoutSize }
        set { state.lastLayoutSize = newValue }
    }

    /// A configured editor. Separate from `MarkdownEditor.makeUIView` so tests build one directly.
    /// The TextKit 1 stack `init(usingTextLayoutManager: false)` builds (container as wide as the
    /// view and endless, padding 5, non-contiguous layout, no suspicious-contents limit), except
    /// that its layout manager is `EmbeddedFoldLayoutManager`, which never draws a big embedded
    /// picture's hidden glyphs. The text view keeps the storage.
    static func makeTextKit1() -> LineformTextView {
        let storage = NSTextStorage()
        let manager = EmbeddedFoldLayoutManager()
        manager.allowsNonContiguousLayout = true
        manager.limitsLayoutForSuspiciousContents = false
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        manager.addTextContainer(container)
        return LineformTextView(frame: .zero, textContainer: container)
    }

    static func make(profile: ReadingProfile = .original) -> LineformTextView {
        let textView = makeTextKit1()
        textView.configureForMarkdownEditing()
        textView.observeKeyboardForTypewriterMode()
        textView.observeTextStorageForSpellCheck()
        textView.observeTextStorageForHistory()
        textView.observeTextStorageForLineLayout()
        textView.observeTextStorageForChangeMarks()
        textView.configureImagePasteAndDrop()
        textView.configureEmbeddedImageFolds()
        textView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (textView: LineformTextView, _) in
            textView.redrawSpellingUnderlines()
            textView.setNeedsEmbeddedChipsRedraw()
            textView.setNeedsEmbeddedPillUpdate()
            textView.setNeedsHistoryWashRedraw()
            textView.setNeedsHighlighterSelectionRedraw()
            textView.setNeedsChangeMarksRedraw()
        }
        // Increase Contrast strengthens the highlighter's stroke (and the orange one).
        textView.registerForTraitChanges([UITraitAccessibilityContrast.self]) { (textView: LineformTextView, _) in
            textView.setNeedsHighlighterSelectionRedraw()
            textView.setNeedsChangeMarksRedraw()
        }
        textView.profile = profile
        if !textView.hasAppliedProfile { textView.applyProfile() }
        return textView
    }

    /// The Mac's `configureForMarkdownEditing`: no silent rewrites (autocorrection, smart quotes,
    /// dashes and inserts are off), the system spell checker off because it cannot skip Markdown
    /// (the app's `SpellCheckPass` replaces it), and Writing Tools off with `writingToolsBehavior
    /// = .none` (the Mac's `configureWritingTools`).
    private func configureForMarkdownEditing() {
        autocapitalizationType = .sentences
        autocorrectionType = .no
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        writingToolsBehavior = .none
        allowedWritingToolsResultOptions = [.plainText, .list]
        alwaysBounceVertical = true
        measureSafeAreaItself()
        keyboardDismissMode = .interactive
        textContainer.lineFragmentPadding = 0
        accessibilityLabel = String(localized: "Markdown editor")
    }

    // MARK: - Profile

    private func applyProfile() {
        hasAppliedProfile = true
        let theme = Theme.theme(for: profile)
        backgroundColor = theme.backgroundColor
        // On iOS the tint colours the caret and the selection handles: the highlighter's blue.
        tintColor = HighlighterSelection.caretColor(for: theme)
        // Never `.default`: it follows the phone, so a light theme on a dark phone got a dark
        // keyboard under the light format bar (and the mirror).
        keyboardAppearance = theme.usesDarkChrome ? .dark : .light
        typingAttributes = MarkdownTextStyle.baseAttributes(for: profile)
        updateEmbeddedFoldMetrics()
        updateTextContainerInset()
        refreshHighlighting()
        refreshReadingAssists()
        setNeedsSpellingUnderlineRedraw()
        setNeedsHistoryWashRedraw()
        setNeedsAIMarkWashRedraw()
        setNeedsHighlighterSelectionRedraw()
        setNeedsChangeMarksRedraw()
        settleContentSizeToLayout()
        // Once more after UITextView's own pass: it re-measures the re-styled text lazily.
        DispatchQueue.main.async { [weak self] in self?.settleContentSizeToLayout() }
    }

    /// A whole-document re-style (a theme or tint change) invalidates layout, and UITextView then
    /// measures `contentSize` from what TextKit 1's lazy layout has redone — sometimes only the
    /// first lines. It grows it back only when a scroll reaches past it, so on a page that fits the
    /// screen nothing ever did: the text canvas stayed that short and the lines below it were not
    /// drawn (owner, 2026-11-28: lines vanished after a page tint change). This lays out the
    /// visible window only (cheap on any length) and grows `contentSize` to cover it; never shrinks.
    func settleContentSizeToLayout() {
        guard textStorage.length > 0, bounds.height > 0 else { return }
        let top = max(0, contentOffset.y + adjustedContentInset.top - textContainerInset.top)
        let visible = CGRect(x: 0, y: top, width: max(1, textContainer.size.width), height: bounds.height)
        layoutManager.ensureLayout(forBoundingRect: visible, in: textContainer)
        let needed = layoutManager.usedRect(for: textContainer).maxY + textContainerInset.top + textContainerInset.bottom
        if needed > contentSize.height + 0.5 {
            contentSize = CGSize(width: contentSize.width, height: needed)
        }
    }

    /// The page's top inset: the margin, then the document's name line (`DocumentNameTag`). The
    /// Read view uses the same, so the first line never moves between Write and Read.
    static var pageTopInset: CGFloat { verticalInset + DocumentNameTag.topSpace }

    /// The document's name at the top of the page; nil hides it (its room stays). `canRename`
    /// offers Rename…, which calls `onRename`.
    func setDocumentName(_ name: String?, canRename: Bool, onRename: (() -> Void)?) {
        state.documentName = name
        guard let name else {
            state.nameTag?.removeFromSuperview()
            state.nameTag = nil
            return
        }
        let tag = state.nameTag ?? {
            let made = DocumentNameTag.make()
            addSubview(made)
            state.nameTag = made
            return made
        }()
        let theme = Theme.theme(for: profile)
        tag.update(name: name, ink: theme.readableInk(theme.textColor.withAlphaComponent(0.6), minimumRatio: 4.5),
                   canRename: canRename)
        tag.onRename = onRename
        setNeedsLayout()
    }

    private func updateTextContainerInset() {
        let side = EditorReadingLayout.horizontalInset(forContainerWidth: bounds.width, profile: profile.onPhone)
        let inset = UIEdgeInsets(top: Self.pageTopInset, left: side, bottom: Self.verticalInset, right: side)
        if textContainerInset != inset {
            textContainerInset = inset
        }
    }

    var pageInsets: PageInsets { state.pageInsets }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        updateMeasuredSafeArea()
        updateTextContainerInset()
        super.layoutSubviews()
        layoutDocumentNameTag(state.nameTag, top: Self.verticalInset)
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            // A new size can uncover lines the last pass never reached. Deferred: no storage
            // writes from inside layout.
            visibleRangeDidChange()
            refreshReadingAssists()
            needsSpellingUnderlineRedraw = true
            state.needsHistoryWashRedraw = true
            state.needsHighlighterSelectionRedraw = true
            state.needsChangeMarksRedraw = true
            state.needsEmbeddedChipsRedraw = true
            state.needsEmbeddedPillUpdate = true
            if state.keepsCaretVisibleOnResize, isFirstResponder {
                // Deferred: never scroll from inside layout.
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isFirstResponder else { return }
                    self.scrollRangeToVisible(self.selectedRange)
                }
            }
        }
        // After super: the underlines follow this layout pass (an edit, a re-style, a new size).
        redrawSpellingUnderlinesIfNeeded()
        redrawHistoryWashIfNeeded()
        redrawAIMarkWashIfNeeded()
        redrawChangeMarksIfNeeded()
        redrawHighlighterSelectionIfNeeded()
        refreshSpokenWordIfScrolled()
        redrawQuoteBarsIfNeeded()
        redrawFindHighlightsIfNeeded()
        redrawEmbeddedChipsIfNeeded()
        updateEmbeddedPillIfNeeded()
    }

    // MARK: Find highlights
    // The system's find marks are drawn from the line fragment, so with Lineform's line height
    // they reach far above the words and run into the line above (owner, 2026-11-28). We draw
    // our own, fitted to the glyphs (`LineformTextView+FindHighlights`).

    // UIKit's Swift overlay wraps this one as non-open, so it is replaced by its selector: the
    // find session calls the Objective-C method.
    @objc(decorateFoundTextRange:inDocument:usingStyle:)
    func lineformDecorate(foundTextRange range: UITextRange, inDocument document: Any?,
                          usingStyle style: UITextSearchFoundTextStyle) {
        let location = offset(from: beginningOfDocument, to: range.start)
        let length = offset(from: range.start, to: range.end)
        guard location >= 0, length > 0 else { return }
        let key = NSRange(location: location, length: length)
        if style == .normal { state.foundTextStyles[key] = nil } else { state.foundTextStyles[key] = style }
        setNeedsFindHighlightsRedraw()
    }

    override func clearAllDecoratedFoundText() {
        guard !state.foundTextStyles.isEmpty else { return }
        state.foundTextStyles = [:]
        setNeedsFindHighlightsRedraw()
    }

    // The highlighter follows the focus, as UIKit's own selection does.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        setNeedsHighlighterSelectionRedraw()
        setNeedsEmbeddedPillUpdate()
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        setNeedsHighlighterSelectionRedraw()
        setNeedsEmbeddedPillUpdate()
        return resigned
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateReadingRulerColor()
    }

    // MARK: - Key commands (rules in LineformiOSTextView+Editing.swift)

    private static let markdownKeyCommands = makeMarkdownKeyCommands()

    override var keyCommands: [UIKeyCommand]? {
        // History mode's ← / → / Esc first, so they win over the text view's own arrow handling.
        (state.isShowingHistoryMode ? Self.historyKeyCommands : []) + (super.keyCommands ?? []) + Self.markdownKeyCommands
    }

    /// In History mode the steps are not undoable one by one (the Mac's stand-in manager): ⌘Z,
    /// shake and the undo key find an empty manager. History's own edits and its exit use the real
    /// one, so the session collapses into ONE undoable edit on the document's own stack.
    override var undoManager: UndoManager? {
        if state.historyController?.isHistoryModeActive == true, !state.isApplyingHistoryEdit {
            if let standIn = state.historyStandInUndoManager { return standIn }
            let standIn = UndoManager()
            state.historyStandInUndoManager = standIn
            return standIn
        }
        return super.undoManager
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        canPerformDuringAIReview(action)
            ?? canPerformMarkdownAction(action)
            ?? canPerformImagePaste(action)
            ?? super.canPerformAction(action, withSender: sender)
    }

    // MARK: - Text

    /// Replaces the whole text, styled with the base attributes, then runs a full pass. The
    /// selection is kept where it was, clamped to the new text, so a live reload does not throw
    /// the caret to the end. Another document (`isNewDocument`) starts at its top instead: the
    /// caret at 0, nothing selected, the page scrolled to the top, and the reading assists placed
    /// for that caret (Typewriter Mode then has nothing to move).
    func setDocumentText(_ text: String, isNewDocument: Bool = false) {
        let selection = isNewDocument ? NSRange(location: 0, length: 0) : selectedRange
        let attributes = MarkdownTextStyle.baseAttributes(for: profile)
        // Styled BEFORE it reaches the view: a full pass on the view's own storage made UITextView
        // re-measure the whole text a SECOND time (`_updateContentSize` lays out to the end), which
        // doubled the open of a note with embedded pictures (2 MB of base64: ~1.1 s per layout,
        // measured 2026-11-30). A standalone storage has no layout manager, so styling it is cheap.
        let ns = text as NSString
        let around: NSRange
        if !isNewDocument, let visible = visibleCharacterRange() {
            let location = min(visible.location, ns.length)
            around = NSRange(location: location, length: min(visible.length, ns.length - location))
        } else {
            around = NSRange(location: 0, length: 0)
        }
        let preScope = MarkdownTokenScope.scopedTokenRange(in: ns, around: around, margin: Self.highlightMargin)
        // A plain attributed string, not an `NSTextStorage`: a text storage fixes its fonts
        // lazily, so 1 MB of Japanese (kanji, kana and `、。` each fall back to a different font)
        // arrived as ~300,000 font runs, and UITextView inserted them one by one into a storage
        // already holding as many: a 69 s freeze on a reload with the page near the end
        // (measured 2026-12-26). Unfixed, it arrives as a few runs and is fixed once in place.
        let styled = NSMutableAttributedString(string: text, attributes: attributes)
        MarkdownTokenStyler.apply(to: styled, profile: profile, tokenScope: preScope, writeLayout: true)
        state.isReplacingWholeText = true
        attributedText = styled
        state.isReplacingWholeText = false
        state.lineLayoutEdit = nil
        state.lineLayoutNeedsWholeCheck = false
        state.protectedLineRanges = nil
        typingAttributes = attributes
        let length = (text as NSString).length
        let location = min(selection.location, length)
        // The app's own selection (a position restore): it never raises the selection row.
        selectProgrammatically(NSRange(location: location, length: min(selection.length, length - location)))
        if isNewDocument {
            // No persistent restore of the old document may pull the page back down.
            state.persistentScrollTarget = nil
            scrollToDocumentTop()
        }
        finishPrestyledHighlighting()
        refreshReadingAssists()
        scheduleSpellCheck()
    }

    /// The page at its very top, now and once more on the next turn: UITextView settles the new
    /// text's content size after this, and can nudge the offset as it does. A touch on the page
    /// meanwhile wins.
    private func scrollToDocumentTop() {
        // Twice: past what was laid out, the first set makes UITextView grow `contentSize` and put
        // the old offset back (as `scrollForTypewriter` measured); the second sticks.
        for _ in 0..<2 where abs(contentOffset.y + adjustedContentInset.top) > 0.5 {
            setContentOffset(CGPoint(x: contentOffset.x, y: -adjustedContentInset.top), animated: false)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isTracking, !self.isDecelerating, self.selectedRange == NSRange(location: 0, length: 0) else { return }
            let top = -self.adjustedContentInset.top
            if abs(self.contentOffset.y - top) > 0.5 {
                self.setContentOffset(CGPoint(x: self.contentOffset.x, y: top), animated: false)
            }
        }
    }

    // MARK: - Highlighting

    /// Full pass: base attributes over the whole document, token inks over the visible window
    /// plus margin. Skipped (and remembered) while an input method is composing.
    func refreshHighlighting() {
        guard markedTextRange == nil else {
            needsFullHighlight = true
            return
        }
        needsFullHighlight = false
        let scope = currentTokenScope()
        MarkdownTokenStyler.apply(to: textStorage, profile: profile, tokenScope: scope, writeLayout: true)
        // After the token colours, in the same scope: the lighter AI ink.
        applyAIInk(in: scope)
        setNeedsQuoteBarsRedraw()
        lastHighlightedTokenRange = scope
        typingAttributes = MarkdownTextStyle.baseAttributes(for: profile)
    }

    /// The rest of a full pass for text `setDocumentText` already styled: the real visible window
    /// (a folded picture can put far-away text on screen) goes through the diffing typing pass,
    /// which writes nothing when the pre-styled window already covers it.
    private func finishPrestyledHighlighting() {
        guard markedTextRange == nil else {
            needsFullHighlight = true
            return
        }
        needsFullHighlight = false
        let scope = currentTokenScope()
        MarkdownTokenStyler.applyTokens(to: textStorage, profile: profile, scope: scope, writeLayout: true)
        applyAIInk(in: scope)
        setNeedsQuoteBarsRedraw()
        lastHighlightedTokenRange = scope
        typingAttributes = MarkdownTextStyle.baseAttributes(for: profile)
    }

    /// Typing-pause pass: re-tokenizes only the visible window. Base is already whole-document
    /// from the last full pass and edits insert base-styled text, so nothing else is written.
    @objc func refreshHighlightingAfterTypingDelay() {
        guard markedTextRange == nil else { return }
        guard !needsFullHighlight else {
            refreshHighlighting()
            return
        }
        let scope = currentTokenScope()
        MarkdownTokenStyler.applyTokens(to: textStorage, profile: profile, scope: scope, writeLayout: true)
        applyAIInk(in: scope)
        setNeedsQuoteBarsRedraw()
        lastHighlightedTokenRange = scope
    }

    /// Scroll pass: re-tokenizes only when the visible window is no longer covered by the last
    /// pass, so an ordinary in-margin scroll does no work.
    @objc func refreshVisibleTokensIfNeeded() {
        guard markedTextRange == nil else { return }
        guard !needsFullHighlight else {
            refreshHighlighting()
            return
        }
        let scope = currentTokenScope()
        if let last = lastHighlightedTokenRange, MarkdownTokenScope.range(last, covers: scope) {
            return
        }
        MarkdownTokenStyler.applyTokens(to: textStorage, profile: profile, scope: scope, writeLayout: true)
        applyAIInk(in: scope)
        setNeedsQuoteBarsRedraw()
        lastHighlightedTokenRange = scope
    }

    /// Called for every text change: schedules the typing-delay pass and the spell-check pass,
    /// never a synchronous one.
    func textDidChangeForHighlighting() {
        fixLineLayoutAfterEdit()
        let selector = #selector(refreshHighlightingAfterTypingDelay)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        perform(selector, with: nil, afterDelay: Self.typingHighlightDelay, inModes: [.common])
        scheduleSpellCheck()
    }

    /// The instant half of Write's line layout (`MarkdownWriteLayout`): right after each edit,
    /// every line the edit touched gets its heading size (or loses it) NOW, so `## ` grows as it
    /// is typed and a join or split never shows the old size until the pause. Each line is read
    /// within a few thousand characters of the edit (a 6 MB picture line is never scanned) and
    /// against the remembered code blocks, so a keystroke never searches the whole note.
    /// An edit that can move a code block or the front matter, a paste, an undo or a History
    /// restore checks every heading-shaped line in the note once instead: a fence opened far up
    /// changes lines far below. Skipped while an input method is composing; the pause pass
    /// catches up.
    func fixLineLayoutAfterEdit() {
        guard markedTextRange == nil, let edit = state.lineLayoutEdit else { return }
        state.lineLayoutEdit = nil
        let text = textStorage.string as NSString
        guard text.length > 0 else { return }
        var whole = state.lineLayoutNeedsWholeCheck
        state.lineLayoutNeedsWholeCheck = false
        // Where code blocks were before this edit (moved along with it); nil: not known.
        let before = state.protectedLineRanges
        var lines: [(range: NSRange, line: MarkdownWriteLayout.Line?)] = []
        var location = min(edit.location, text.length)
        let end = min(NSMaxRange(edit), text.length)
        if !whole {
            let protected = protectedLineRanges(in: text)
            while lines.count <= 64 {
                guard let found = MarkdownWriteLayout.line(in: text, at: location, protected: protected) else { break }
                if found.range.length > 0, Self.changesBlocks(text, line: found.range) { whole = true; break }
                lines.append(found)
                location = NSMaxRange(found.range)
                guard location <= end, location < text.length, found.range.length > 0 else { break }
            }
            if lines.count > 64 { whole = true }
        }
        if whole {
            // Code blocks before this edit (moved along with it) and after: only where they
            // disagree can a heading have turned into code or back. Unknown before: everywhere.
            state.protectedLineRanges = nil
            let protected = protectedLineRanges(in: text)
            let spans = before.map { MarkdownWriteLayout.changedSpans($0, protected) }
                ?? [NSRange(location: 0, length: text.length)]
            lines = spans.flatMap { span in
                MarkdownWriteLayout.headingShapedLines(in: text, scope: span).map {
                    ($0.range, MarkdownWriteLayout.isProtected($0.range.location, in: protected) ? nil : $0.line)
                }
            }
            // And every line of the edit itself (a paste brings its own headings). A line longer
            // than the per-line limit is a paragraph, never a heading to find here: skip it.
            var location = min(edit.location, text.length)
            while location < text.length, location <= end {
                if let found = MarkdownWriteLayout.line(in: text, at: location, protected: protected) {
                    guard found.range.length > 0 else { break }
                    lines.append(found)
                    location = NSMaxRange(found.range)
                } else {
                    let newline = text.range(of: "\n", options: .literal, range: NSRange(location: location, length: text.length - location))
                    guard newline.location != NSNotFound else { break }
                    location = newline.location + 1
                }
            }
        }
        let base = MarkdownTextStyle.baseAttributes(for: profile)
        let caret = selectedRange.location
        var changed = false
        var caretLine: MarkdownWriteLayout.Line?? // set when the caret's line changed size
        for (range, line) in lines where range.length > 0 {
            let wanted = line.map { MarkdownWriteLayout.rawValue(of: $0) }
            // The whole line must show one kind: a join leaves a heading's end body-sized.
            var shown = NSRange()
            let current = textStorage.attribute(.writeLine, at: range.location, longestEffectiveRange: &shown, in: range) as? Int
            if current == wanted, NSEqualRanges(shown, range) { continue }
            if !changed { textStorage.beginEditing(); changed = true }
            textStorage.removeAttribute(.writeLine, range: range)
            textStorage.addAttributes(MarkdownWriteLayout.attributes(for: nil, profile: profile), range: range)
            if let line {
                textStorage.addAttributes(MarkdownWriteLayout.attributes(for: line, profile: profile), range: range)
            }
            if NSLocationInRange(caret, range) || caret == NSMaxRange(range) { caretLine = .some(line) }
        }
        guard changed else { return }
        textStorage.endEditing()
        // After `endEditing`: setting typing attributes can make the view lay out, which is not
        // allowed while the storage is mid-edit.
        if let caretLine {
            typingAttributes = base.merging(caretLine.map { MarkdownWriteLayout.attributes(for: $0, profile: profile) } ?? [:]) { $1 }
        }
    }

    /// The remembered code blocks and front matter, found again when unknown.
    private func protectedLineRanges(in text: NSString) -> [NSRange] {
        if let known = state.protectedLineRanges { return known }
        let found = MarkdownWriteLayout.protectedRangesAndOpenEnd(in: text)
        state.protectedLineRanges = found.ranges
        state.protectedLineRangesEndOpen = found.endsOpen
        return found.ranges
    }

    /// A line that is (or now looks like) a fence or a `---` delimiter: lines below may have
    /// moved into or out of a code block or the front matter.
    private static func changesBlocks(_ text: NSString, line: NSRange) -> Bool {
        var cursor = line.location
        let end = NSMaxRange(line)
        while cursor < end, [0x20, 0x09, 0xFEFF].contains(text.character(at: cursor)) { cursor += 1 }
        guard cursor + 3 <= end else { return false }
        let first = text.character(at: cursor)
        guard first == 0x60 || first == 0x7E || first == 0x2D else { return false }
        return text.character(at: cursor + 1) == first && text.character(at: cursor + 2) == first
    }

    /// The writer is about to replace `range` (Return, typing, Delete, paste, a rule edit): text
    /// leaving that held a fence or `---` can change lines anywhere below, and a long replacement
    /// is checked whole.
    func noteLineLayoutReplacing(_ range: NSRange, replacementLength: Int) {
        state.lineLayoutAnnouncedEdit = nil
        let text = textStorage.string as NSString
        guard NSMaxRange(range) <= text.length else { return }
        if range.length > Self.lineLayoutLocalLimit || replacementLength > Self.lineLayoutLocalLimit
            || (range.length > 0 && MarkdownWriteLayout.mayChangeBlocks(text.substring(with: range) as NSString)) {
            state.lineLayoutNeedsWholeCheck = true
            return
        }
        // A line the edit touches that IS a fence or `---` line now: changing it (one backtick
        // deleted, a character typed before it, a join) can open or close a block. Only each
        // touched line's first characters matter, so a long line (a picture's data) is never
        // read: its start is looked for at most a few thousand characters back.
        state.lineLayoutAnnouncedEdit = (range.location, range.length, replacementLength)
        var starts: [Int] = []
        let back = max(0, range.location - Self.lineLayoutLineLimit)
        if range.location == 0 {
            starts.append(0)
        } else {
            let newline = text.range(of: "\n", options: [.literal, .backwards],
                                     range: NSRange(location: back, length: range.location - back))
            if newline.location != NSNotFound {
                starts.append(newline.location + 1)
            } else if back == 0 {
                starts.append(0)
            } // else: the line starts too far back for this edit to reach its first characters.
        }
        var from = range.location
        while from < NSMaxRange(range) {
            let newline = text.range(of: "\n", options: .literal, range: NSRange(location: from, length: NSMaxRange(range) - from))
            guard newline.location != NSNotFound else { break }
            starts.append(newline.location + 1)
            from = newline.location + 1
        }
        for start in starts where start < text.length {
            let prefix = NSRange(location: start, length: min(64, text.length - start))
            if Self.changesBlocks(text, line: prefix) {
                state.lineLayoutNeedsWholeCheck = true
                return
            }
        }
    }

    /// An edit longer than this (a paste, a restore) is checked over the whole note.
    static let lineLayoutLocalLimit = 2_000
    /// How far the per-edit check reads to find a line's start or end (`MarkdownWriteLayout.line`).
    static let lineLayoutLineLimit = 4_096

    func observeTextStorageForLineLayout() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textStorageDidProcessEditingForLineLayout(_:)),
            name: NSTextStorage.didProcessEditingNotification,
            object: textStorage
        )
    }

    @objc private func textStorageDidProcessEditingForLineLayout(_ notification: Notification) {
        let storage = textStorage
        guard storage.editedMask.contains(.editedCharacters), !state.isReplacingWholeText else { return }
        let edited = storage.editedRange
        guard edited.location != NSNotFound else { return }
        let delta = storage.changeInLength
        if let known = state.protectedLineRanges {
            state.protectedLineRanges = MarkdownWriteLayout.shifted(
                known, editedRange: edited, changeInLength: delta,
                endsOpen: state.protectedLineRangesEndOpen, textLength: storage.length)
        }
        if let pending = state.lineLayoutEdit {
            // An earlier edit not yet checked: cover both (its end moved with this edit's length).
            let movedEnd = NSMaxRange(pending) >= edited.location ? NSMaxRange(pending) + delta : NSMaxRange(pending)
            let start = min(pending.location, edited.location)
            state.lineLayoutEdit = NSRange(location: start, length: max(movedEnd, NSMaxRange(edited)) - start)
        } else {
            state.lineLayoutEdit = edited
        }
        // Undo, redo, History's own edits, and any edit the replace hook did not see first (a
        // drop, an AI accept): what left the text is unknown, so check whole.
        let announcement = state.lineLayoutAnnouncedEdit
        state.lineLayoutAnnouncedEdit = nil
        let announced = announcement.map {
            $0.location == edited.location && $0.newLength == edited.length && $0.oldLength == edited.length - delta
        } ?? false
        if !announced || undoManager?.isUndoing == true || undoManager?.isRedoing == true || state.isApplyingHistoryEdit
            || edited.length > Self.lineLayoutLocalLimit || -delta > Self.lineLayoutLocalLimit {
            state.lineLayoutNeedsWholeCheck = true
        }
    }

    /// Called from `scrollViewDidScroll` and on a size change.
    func visibleRangeDidChange() {
        let selector = #selector(refreshVisibleTokensIfNeeded)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        perform(selector, with: nil, afterDelay: Self.scrollHighlightDebounce, inModes: [.common])
        scheduleSpellCheck()
    }

    /// The visible character range expanded by `highlightMargin` and snapped to line boundaries.
    /// Before the view has a size, the window is the caret's neighbourhood, never the whole
    /// document; the first layout schedules a coverage check that fills in the real window.
    func currentTokenScope() -> NSRange {
        let text = textStorage.string as NSString
        let visible = visibleCharacterRange()
            ?? NSRange(location: min(selectedRange.location, text.length), length: 0)
        return MarkdownTokenScope.scopedTokenRange(in: text, around: visible, margin: Self.highlightMargin)
    }

    /// The on-screen character range. `glyphRange(forBoundingRect:)` lays out lazily, only what
    /// the rect needs, so this stays cheap on a large document.
    func visibleCharacterRange() -> NSRange? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        var rect = bounds
        rect.origin.x -= textContainerInset.left
        rect.origin.y -= textContainerInset.top
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    // MARK: - Position (the mode switch)

    /// Space left above a line scrolled to the top, as on the Mac and in Read.
    static let scrollTopMargin: CGFloat = 8
    /// How far below the exact top the position probe reads (the Mac's `visibleTopProbeInset`):
    /// a line parked 8 pt below the top is the one found, not the sliver of the line above.
    static let visibleTopProbeInset: CGFloat = 14
    /// How many runloop ticks a cross-mode restore is re-asserted for (the Mac's 5).
    static let persistentScrollReasserts = 5

    /// The source offset of the first line at the top of the page (the editor's text is the
    /// source), read `visibleTopProbeInset` below the exact top as on the Mac; nil before the view
    /// has a size.
    func topVisibleSourceLocation() -> Int? {
        let length = textStorage.length
        guard length > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        let probe = Self.visibleTopProbeInset
        let visibleHeight = max(1, bounds.height - adjustedContentInset.top - adjustedContentInset.bottom - probe)
        let rect = CGRect(
            x: 0,
            y: max(0, contentOffset.y + adjustedContentInset.top + probe - textContainerInset.top),
            width: max(1, textContainer.size.width),
            height: visibleHeight
        )
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return min(max(0, characters.location), length - 1)
    }

    /// Parks the line holding `range`'s start at the top of the page, 8 pt below it (the Mac's
    /// `scrollCharacterRangeToTop`), clamped to the laid-out page. Never selects text.
    func scrollCharacterRangeToTop(_ range: NSRange) {
        let length = textStorage.length
        let top = -adjustedContentInset.top
        guard length > 0, bounds.height > 0 else {
            setContentOffset(CGPoint(x: contentOffset.x, y: top), animated: false)
            return
        }
        let location = min(max(0, range.location), length - 1)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: location, length: 1),
            actualCharacterRange: nil
        )
        // The prefix through the target is laid out, so its line's position is exact (TextKit 1
        // layout here is non-contiguous), then one page below it, never the rest of the document:
        // laying out the whole text cost about 600 ms on 1 MB for a target near the top.
        layoutManager.ensureLayout(forGlyphRange: NSRange(location: 0, length: NSMaxRange(glyphRange)))
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let targetTop = max(0, rect.minY + textContainerInset.top - Self.scrollTopMargin)
        let y = max(top, targetTop - adjustedContentInset.top)
        let page = CGRect(x: 0, y: rect.minY, width: max(1, textContainer.size.width), height: bounds.height + Self.scrollTopMargin)
        layoutManager.ensureLayout(forBoundingRect: page, in: textContainer)
        let pageGlyphs = layoutManager.glyphRange(forBoundingRect: page, in: textContainer)
        if NSMaxRange(pageGlyphs) < layoutManager.numberOfGlyphs {
            // More than a page follows: the offset can never pass the end.
            if abs(contentOffset.y - y) > 0.5 {
                setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: false)
            }
            return
        }
        // The document ends within the page, and all of it is laid out now: clamp to its end.
        let contentHeight = layoutManager.usedRect(for: textContainer).height
            + textContainerInset.top + textContainerInset.bottom
        let maximumY = max(top, contentHeight + adjustedContentInset.bottom - bounds.height)
        let clamped = min(y, maximumY)
        if abs(contentOffset.y - clamped) > 0.5 {
            setContentOffset(CGPoint(x: contentOffset.x, y: clamped), animated: false)
        }
    }

    /// Scrolls `range` to the top and keeps it there for the next few runloop ticks (the Mac's
    /// `scrollCharacterRangeToTopPersistently`): a view just resized by the mode switch, or UIKit
    /// growing `contentSize` behind it, can put the offset back a tick later. A touch on the page
    /// ends the re-asserting at once.
    func scrollCharacterRangeToTopPersistently(_ range: NSRange) {
        state.persistentScrollTarget = range
        state.persistentScrollReassertsRemaining = Self.persistentScrollReasserts
        reassertPersistentScrollIfNeeded()
    }

    /// Scrolls to the page's very top (the name and the first line in view), and holds it across
    /// the next layout turns as `scrollCharacterRangeToTopPersistently` does.
    func scrollToPageTopPersistently() {
        state.persistentScrollTarget = nil
        func toTop() {
            let top = -adjustedContentInset.top
            if abs(contentOffset.y - top) > 0.5 { setContentOffset(CGPoint(x: contentOffset.x, y: top), animated: false) }
        }
        toTop()
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isTracking, !self.isDecelerating else { return }
            toTop()
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isTracking, !self.isDecelerating else { return }
                toTop()
            }
        }
    }

    private func reassertPersistentScrollIfNeeded() {
        guard let range = state.persistentScrollTarget,
              state.persistentScrollReassertsRemaining > 0,
              !isTracking, !isDecelerating
        else {
            state.persistentScrollTarget = nil
            return
        }
        state.persistentScrollReassertsRemaining -= 1
        scrollCharacterRangeToTop(range)
        DispatchQueue.main.async { [weak self] in
            self?.reassertPersistentScrollIfNeeded()
        }
    }

    /// Preview's editor pane keeps the caret in view when its size changes (the keyboard).
    var keepsCaretVisibleOnResize: Bool {
        get { state.keepsCaretVisibleOnResize }
        set { state.keepsCaretVisibleOnResize = newValue }
    }
}

// MARK: - Accessibility: rotors and History's actions

/// The non-visual paths to what the editor only DRAWS (the accessibility mirror rule): custom
/// rotors over the misspellings (`SpellCheckPass`'s results — the system checker is off, so
/// VoiceOver's own Misspelled Words rotor would find nothing), Mark's sentences while they show,
/// and History's passages in History mode; and History mode's commands as custom actions (the
/// Mac's `HistoryModeAccessibilityAction`). The text view's accessibility VALUE is its text and is
/// never overridden.
extension LineformTextView {
    override var accessibilityCustomRotors: [UIAccessibilityCustomRotor]? {
        get {
            var rotors: [UIAccessibilityCustomRotor] = [misspellingRotor()]
            if !state.aiMarkRanges.isEmpty { rotors.append(markedSentenceRotor()) }
            if isShowingHistoryMode { rotors.append(historyPassageRotor()) }
            rotors += TextNavigationRotors.rotors(
                for: self,
                items: { view in
                    (view as? LineformTextView)?.state.navigationItems.items(forSource: view.textStorage.string)
                        ?? MarkdownNavigationItems()
                },
                changed: { view in (view as? LineformTextView)?.shownChangedMarks.ranges ?? [] }
            )
            return rotors
        }
        set {}
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            let base = super.accessibilityCustomActions ?? []
            return base + historyAccessibilityActions() + embeddedImageAccessibilityActions()
        }
        set {}
    }

    /// The rotor's name for Mark's sentences.
    static var markedSentencesRotorName: String { String(localized: "Marked sentences") }
    /// The rotor's name for History's passages.
    static var historyPassagesRotorName: String { String(localized: "Passages") }

    /// The range a rotor lands on from `current` (nil: the rotor starts at `caret`): the first of
    /// `ranges` after it going forward, the last before it going back. Nil at either end.
    static func rotorTarget(in ranges: [NSRange], from current: NSRange?, caret: Int, forward: Bool) -> NSRange? {
        MarkdownNavigationItems.rotorTarget(in: ranges, from: current, caret: caret, forward: forward)
    }

    /// The text range of `range`, clamped to the text; nil when it falls outside.
    func accessibilityTextRange(for range: NSRange) -> UITextRange? {
        guard range.location != NSNotFound, NSMaxRange(range) <= textStorage.length,
              let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else { return nil }
        return textRange(from: start, to: end)
    }

    /// A rotor over `ranges()` (read each time it moves). `landed` runs on the range it lands on.
    private func rangeRotor(
        _ make: (@escaping UIAccessibilityCustomRotor.Search) -> UIAccessibilityCustomRotor,
        ranges: @escaping @MainActor (LineformTextView) -> [NSRange],
        landed: (@MainActor (LineformTextView, NSRange) -> Void)? = nil
    ) -> UIAccessibilityCustomRotor {
        make { [weak self] predicate in
            guard let self else { return nil }
            return MainActor.assumeIsolated {
                var current: NSRange?
                if let item = predicate.currentItem.targetRange, predicate.currentItem.targetElement === self {
                    current = NSRange(location: self.offset(from: self.beginningOfDocument, to: item.start),
                                      length: self.offset(from: item.start, to: item.end))
                }
                guard let target = Self.rotorTarget(in: ranges(self), from: current, caret: self.selectedRange.location,
                                                    forward: predicate.searchDirection == .next),
                      let textRange = self.accessibilityTextRange(for: target) else { return nil }
                landed?(self, target)
                return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: textRange)
            }
        }
    }

    private func misspellingRotor() -> UIAccessibilityCustomRotor {
        rangeRotor({ search in UIAccessibilityCustomRotor(systemType: .misspelledWord, itemSearch: search) },
                   ranges: { view in view.spellCheck.misspelledRanges })
    }

    private func markedSentenceRotor() -> UIAccessibilityCustomRotor {
        rangeRotor({ search in UIAccessibilityCustomRotor(name: Self.markedSentencesRotorName, itemSearch: search) },
                   ranges: { view in view.aiMarkRanges })
    }

    /// History's passages in text order. Landing on one selects it, as a tap on its wash does, so
    /// the card shows its versions. The selection waits for the next turn of the run loop (after
    /// VoiceOver has the item), and it is quiet: VoiceOver is reading the passage, and the card's
    /// "Paragraph, version 2 of 3" would talk over it.
    private func historyPassageRotor() -> UIAccessibilityCustomRotor {
        rangeRotor({ search in UIAccessibilityCustomRotor(name: Self.historyPassagesRotorName, itemSearch: search) },
                   ranges: { view in view.historyWashDisplay?.passages.map(\.range) ?? [] },
                   landed: { view, range in
                       guard let display = view.historyWashDisplay,
                             let passage = display.passages.first(where: { $0.range == range }),
                             view.historyController?.selectedPassageID != passage.id else { return }
                       let id = passage.id
                       Task { @MainActor [weak view] in
                           view?.historyController?.select(id, announces: false)
                       }
                   })
    }

    /// History mode's commands, in the Mac's rotor order: Select Next / Previous Passage, then
    /// (a passage selected) Previous / Next Version, then Exit History. None outside History mode.
    func historyAccessibilityActions() -> [UIAccessibilityCustomAction] {
        guard isShowingHistoryMode, let controller = historyController, controller.isHistoryModeActive else { return [] }
        var actions: [(String, @MainActor (LineformTextView) -> Void)] = [
            (HistoryCardModel.nextPassageTitle, { view in view.historyController?.moveSelection(by: 1) }),
            (HistoryCardModel.previousPassageTitle, { view in view.historyController?.moveSelection(by: -1) }),
        ]
        if controller.selectedPassageID != nil {
            actions.append((String(localized: "Previous Version"), { view in view.historyPreviousVersion(nil) }))
            actions.append((String(localized: "Next Version"), { view in view.historyNextVersion(nil) }))
        }
        actions.append((HistoryCardModel.exitTitle, { view in
            view.historyController?.exitHistoryMode(text: view.textStorage.string)
        }))
        return actions.map { name, perform in
            UIAccessibilityCustomAction(name: name) { [weak self] _ in
                guard let self else { return false }
                MainActor.assumeIsolated { perform(self) }
                return true
            }
        }
    }
}
