import LineformCore
import UIKit

/// The iPhone Read view: the Mac's `MarkdownPreviewTextView` on UIKit. A non-editable, selectable
/// TextKit 1 `UITextView` (`init(usingTextLayoutManager: false)`, the same stack as the Mac's),
/// filled by the shared `MarkdownPreviewRenderer` with the real providers.
///
/// - **Renders only when an input changes** (`apply`): the text, the profile, the document's
///   folder, or the display scale, as the Mac's `apply` does. The blanket text colour is set only
///   on that path, right before the storage is replaced, because it would flatten the code
///   colours. Rendering waits until the view is in a window, so every render passes real
///   `RenderDisplayMetrics`: the view's `displayScale` and its window's height.
/// - **A width change** (rotation, a split) keeps the character at the top of the page where it
///   was (the Mac's reflow anchor; a page at the very top stays pinned at the top), refits block
///   diagrams, equations and images (`BlockAttachmentRefit`), and refits table rows.
/// - **Edits only through checkboxes and Reconnect.** A tap inside a task checkbox's glyph calls
///   `onCheckboxToggle` with its `.checkboxSourceRange`; a Reconnect pill calls
///   `onImageReconnect` with the image's `.imageSourceRange`. The Copy pill copies the code body's
///   source to the pasteboard and never edits.
/// - **Tables** are the shared iOS tab-stop rows, with a hairline grid drawn behind them.
/// - **Accessibility:** every pill and checkbox has a mirror custom action, named as on the Mac.
/// - **Position:** `onVisibleTopSourceLocationChanged` reports the source offset at the top of
///   the page 0.08 s after scrolling stops; `scrollSourceLocationToTop` parks a source offset at
///   the top, retrying until the view has a size.
///
/// UIKit can build this class through the `textViewUsingTextLayoutManager:` factory, on which
/// Swift's property initializers never run (see `LineformTextView`). All state with a starting
/// value therefore lives in `State`, behind the one optional stored property.
final class LineformReadView: UITextView, MeasuredSafeAreaPage {
    /// Bottom page inset, the Mac Read view's 32 pt. The sides come from `EditorReadingLayout`.
    static let verticalInset: CGFloat = 32
    /// Room between a sideways screen's safe-area edge (the Dynamic Island side) and the text.
    static let safeAreaSidePadding: CGFloat = 16
    /// Top page inset: the editor's (`LineformTextView.pageTopInset`), so the first line stays put
    /// when the page switches between Write and Read (owner review 4: it dropped 12 pt in Read).
    static var topInset: CGFloat { LineformTextView.pageTopInset }
    /// The visible-top report waits this long after the last scroll (the Mac's 0.08 s).
    static let visibleTopReportDebounce: TimeInterval = 0.08
    /// Preview renders a text change this long after the last edit (the Mac's preview debounce).
    static let previewTextDelay: TimeInterval = 0.12
    /// How long a Copy pill shows its checkmark (the Mac's 1.0 s).
    static let copiedFeedbackDuration: TimeInterval = 1.0
    /// A scroll-to-source parks the line this far below the top of the page (the Mac's 8 pt).
    static let scrollTopMargin: CGFloat = 8
    /// How far below the exact top the position probe reads (the Mac editor's
    /// `visibleTopProbeInset`); it must exceed `scrollTopMargin`.
    static let visibleTopProbeInset: CGFloat = 14
    /// The grid's ink: the theme ink at this alpha, through `readableInk` at `tableGridMinimumRatio`.
    /// `nonisolated`: Print draws the same grid on the print system's threads.
    nonisolated static let tableGridAlpha: CGFloat = 0.15
    nonisolated static let tableGridMinimumRatio: CGFloat = 1.5

    // MARK: - Stored state

    @MainActor
    final class State {
        var profile: ReadingProfile = .original
        let pageInsets = PageInsets()
        /// What `apply` was last given.
        var desiredText: String?
        var desiredDocumentDirectory: URL?
        /// What the text storage holds now.
        var renderedText: String?
        var renderedProfile: ReadingProfile?
        var renderedDocumentDirectory: URL?
        var renderedScale: CGFloat = 0
        var hasRendered = false
        /// Write's selection, shown here once the render is in (`showSourceSelection`).
        var pendingSourceSelection: NSRange?
        var lastRenderMetrics: RenderDisplayMetrics?
        /// The column width the table rows' tab stops are placed for.
        var tableBoxes: [ReadTableScrollBox] = []
        /// The text storage of the stack `make` builds (a container-made UITextView does not own it).
        var textStorageOwner: NSTextStorage?
        /// Each box's sideways offset by table location, kept across a re-render of unchanged text.
        var tableOffsets: [Int: CGFloat] = [:]
        /// Where the copy and reconnect pills go (display range, source range), found once per
        /// render from the rendered text (see `overlayPills`).
        var copyPillSources: [(range: NSRange, source: NSRange)] = []
        var reconnectPillSources: [(range: NSRange, source: NSRange)] = []
        let mermaidProvider = MermaidImageProvider()
        let mathProvider = MathImageProvider()
        /// The document's name at the top of the page (`DocumentNameTag`). Made on first use.
        var nameTag: DocumentNameTag?
        let imageProvider = ImageAttachmentProvider()
        /// Base64 pictures in the document (`data:image`): ONE background provider per view, made
        /// on first render. A small picture decodes during the render; a big one decodes off main
        /// and `embeddedImageDidDecode` re-renders once.
        var embeddedImageProvider: EmbeddedImageProvider?
        /// A background decode landed: the next `renderIfNeeded` runs even for unchanged inputs.
        var needsEmbeddedImageRender = false
        let diagramLog = DiagramLogStore()
        var onCheckboxToggle: (NSRange) -> Void = { _ in }
        var onImageReconnect: (NSRange) -> Void = { _ in }
        var onVisibleTopSourceLocationChanged: ((Int) -> Void)?
        var lastReportedVisibleTop: Int?
        var pendingScrollSourceLocation: Int?
        /// The pending scroll is a jump (Outline, Search): with Line focus on, its line lands in
        /// the band rather than at the top, where the wash dimmed the heading just jumped to.
        var pendingScrollIntoLineFocus = false
        /// Made by a switch into Read: kept invisible until the kept place is scrolled to.
        var revealsOnPosition = false
        /// An offset set from code while the layout below it may still grow `contentSize`; the
        /// next layout pass sets it once more (UITextView can put a scroll past the laid-out
        /// content back while it grows).
        var pendingContentOffsetY: CGFloat?
        var isHandlingWidthChange = false
        var lastLayoutWidth: CGFloat = 0
        var needsOverlayLayout = true
        /// The characters the pills and the table grid were last placed for (`overlayWindow`); a
        /// scroll that leaves it places them again.
        var overlayCoveredRange: NSRange?
        var overlayButtons: [ReadOverlayButton] = []
        var copiedSourceRange: NSRange?
        var copyFeedbackGeneration = 0
        var tableGridView: ReadTableGridView?
        var checkboxTap: UITapGestureRecognizer?
        /// Read (true) or Preview's lower pane (false): Line focus and the word highlight are Read only.
        var isReadMode = false
        var lineFocusOverlay: ReadLineFocusOverlay?
        var lineFocusTap: UITapGestureRecognizer?
        let spokenWord = ReadSpokenWordState()
        // Change marks (ReadChangeMarksView.swift): the marks handed over with the text, their
        // rendered orange runs, the AI marks inked into this render, and the orange strokes.
        var changeMarks = ReadChangeMarks()
        var renderedChangedRanges = TextMarks()
        /// The Headings, Links and Lists rotors' items for this render (`TextNavigationRotors`).
        let navigationItems = NavigationItemsCache()
        var inkedAIMarks = TextMarks()
        var changeMarksView: HighlighterSelectionView?
        /// Become first responder once in a window (Read was chosen before the view was mounted).
        var wantsFocus = false
        /// Every scroll, for Preview's linked scrolling. Not called for the offset changes a render,
        /// a refit or a width change make on their own.
        var onScroll: ((UIScrollView) -> Void)?
        /// Set while the view moves its own offset for a layout change (no linked-scroll report).
        var isAdjustingLayout = false
        /// Set while an explicit position restore (`scrollSourceLocationToTop`) moves the page,
        /// which Preview's linked scrolling does follow.
        var isRestoringPosition = false
        /// Set from a tap on the status bar until the page reaches the top.
        var isScrollingToTop = false
        /// Called once, after the first render (Preview aligns itself to the editor then).
        var onFirstRender: (() -> Void)?
        /// The undo manager of the editor under Read: the document's one undo history.
        var undoManagerProvider: (() -> UndoManager?)?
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

    /// Called with a checkbox's `[ ]`/`[x]` source range when a tap lands inside its glyph.
    var onCheckboxToggle: (NSRange) -> Void {
        get { state.onCheckboxToggle }
        set { state.onCheckboxToggle = newValue }
    }
    /// Called with an image line's source range when its Reconnect pill is tapped.
    var onImageReconnect: (NSRange) -> Void {
        get { state.onImageReconnect }
        set { state.onImageReconnect = newValue }
    }
    /// Called with the source offset at the top of the page, 0.08 s after scrolling stops, when it
    /// changed.
    var onVisibleTopSourceLocationChanged: ((Int) -> Void)? {
        get { state.onVisibleTopSourceLocationChanged }
        set { state.onVisibleTopSourceLocationChanged = newValue }
    }
    /// Every scroll the reader makes, or a position restore (Preview's linked scrolling).
    var onScroll: ((UIScrollView) -> Void)? {
        get { state.onScroll }
        set { state.onScroll = newValue }
    }
    /// The editor's undo manager, so a shake, ⌘Z or a three-finger swipe in Read undoes a
    /// checkbox toggle or a Reconnect, and the typing before it: the editor applied them, and a
    /// document has one undo history in every mode.
    var undoManagerProvider: (() -> UndoManager?)? {
        get { state.undoManagerProvider }
        set { state.undoManagerProvider = newValue }
    }
    /// Called once, after the first render.
    var onFirstRender: (() -> Void)? {
        get { state.onFirstRender }
        set { state.onFirstRender = newValue }
    }
    /// The source text the storage was rendered from; nil before the first render.
    var renderedSourceText: String? { state.renderedText }
    /// The metrics the last render passed to the renderer.
    var lastRenderMetrics: RenderDisplayMetrics? { state.lastRenderMetrics }
    /// The Copy and Reconnect pills, in reading order (Copy pills first, as the attributes are
    /// enumerated).
    var overlayButtons: [ReadOverlayButton] { state.overlayButtons }
    #if DEBUG
    /// Lets a test copy into its own pasteboard, never the user's.
    var pasteboardForTesting: UIPasteboard? {
        get { state.pasteboardForTesting }
        set { state.pasteboardForTesting = newValue }
    }
    #endif

    override var undoManager: UndoManager? {
        state.undoManagerProvider?() ?? super.undoManager
    }

    // MARK: - Undo keys

    /// ⌘Z and ⇧⌘Z while Read has the focus: the editor's undo (a non-editable text view offers no
    /// undo of its own). In Write, and in Preview's editor, the editor answers them itself.
    private static let undoKeyCommands: [UIKeyCommand] = {
        let undo = UIKeyCommand(title: String(localized: "Undo"), action: #selector(undoDocumentEdit(_:)),
                                input: "z", modifierFlags: .command)
        let redo = UIKeyCommand(title: String(localized: "Redo"), action: #selector(redoDocumentEdit(_:)),
                                input: "z", modifierFlags: [.command, .shift])
        undo.wantsPriorityOverSystemBehavior = true
        redo.wantsPriorityOverSystemBehavior = true
        return [undo, redo]
    }()

    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + Self.undoKeyCommands + lineFocusKeyCommands
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(undoDocumentEdit(_:)) { return undoManager?.canUndo ?? false }
        if action == #selector(redoDocumentEdit(_:)) { return undoManager?.canRedo ?? false }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc func undoDocumentEdit(_ sender: Any?) {
        guard let undoManager, undoManager.canUndo else { return }
        undoManager.undo()
    }

    @objc func redoDocumentEdit(_ sender: Any?) {
        guard let undoManager, undoManager.canRedo else { return }
        undoManager.redo()
    }

    // MARK: - Making

    /// A configured Read view. Separate from `ReadViewRepresentable.makeUIView` so tests build
    /// one directly.
    static func make(profile: ReadingProfile = .original) -> LineformReadView {
        // TextKit 1 through its own stack, so the layout manager is `ReadLayoutManager`, which
        // draws a wide table's rows clear under its scroll box. (UITextView keeps the layout
        // manager it was made with; swapping one into its container later throws.) The view
        // holds the storage through `State`.
        let storage = NSTextStorage()
        let layoutManager = ReadLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        layoutManager.addTextContainer(container)
        let view = LineformReadView(frame: .zero, textContainer: container)
        view.state.textStorageOwner = storage
        view.configure()
        NotificationCenter.default.addObserver(view, selector: #selector(stylingDragDidEnd),
                                               name: StylingDrag.didEndNotification, object: nil)
        view.state.profile = profile
        view.applyChrome()
        return view
    }

    private func configure() {
        isEditable = false
        isSelectable = true
        delegate = self
        dataDetectorTypes = []
        alwaysBounceVertical = true
        measureSafeAreaItself()
        textContainer.lineFragmentPadding = 0
        textContainer.widthTracksTextView = true
        accessibilityLabel = String(localized: "Markdown read view")

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCheckboxTap(_:)))
        addGestureRecognizer(tap)
        state.checkboxTap = tap

        let lineTap = UITapGestureRecognizer(target: self, action: #selector(handleLineFocusTap(_:)))
        addGestureRecognizer(lineTap)
        state.lineFocusTap = lineTap

        let grid = ReadTableGridView()
        insertSubview(grid, at: 0)
        state.tableGridView = grid

        registerForTraitChanges([UITraitDisplayScale.self]) { (view: LineformReadView, _) in
            view.renderIfNeeded()
        }
    }

    // MARK: - Rendering

    /// Shows `text` rendered for `profile`, resolving relative images against
    /// `documentDirectory`. Renders only when an input changed (or the display scale did); the
    /// render itself waits until the view is in a window, so it always has real metrics.
    ///
    /// With a `textDelay` (Preview: `previewTextDelay`), a change of the text alone renders that
    /// long after the last one, so typing in the editor above does not re-render per keystroke;
    /// any other change renders at once.
    func apply(text: String, profile: ReadingProfile, documentDirectory: URL?, textDelay: TimeInterval = 0) {
        let selector = #selector(renderAfterTextDelay)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        let onlyTextChanged = state.hasRendered
            && !TextIdentity.same(text, state.renderedText)
            && profile == state.renderedProfile
            && documentDirectory == state.renderedDocumentDirectory
        let deferredForDrag = StylingDrag.isActive && state.hasRendered && profile != state.renderedProfile
        state.profile = profile
        state.desiredText = text
        state.desiredDocumentDirectory = documentDirectory
        // A Styling slider drag: a render costs over a second on 1 MB, so the newest profile waits
        // for the drag's end (`stylingDragDidEnd`), chrome included (new insets re-lay the text).
        if deferredForDrag { return }
        applyChrome()
        if textDelay > 0, onlyTextChanged {
            perform(selector, with: nil, afterDelay: textDelay, inModes: [.common])
        } else {
            renderIfNeeded()
        }
    }

    @objc private func renderAfterTextDelay() {
        renderIfNeeded()
    }

    @objc func stylingDragDidEnd() {
        applyChrome()
        renderIfNeeded()
    }

    private func applyChrome() {
        let theme = Theme.theme(for: state.profile)
        backgroundColor = theme.backgroundColor
        // On iOS the tint colours the selection handles: the highlighter's blue, as in Write.
        tintColor = HighlighterSelection.caretColor(for: theme)
        indicatorStyle = theme.usesDarkChrome ? .white : .black
        updateTextContainerInset()
    }

    /// The display scale renders are drawn for: the view's own `displayScale`.
    private var currentDisplayScale: CGFloat {
        let scale = traitCollection.displayScale
        return scale > 0 ? scale : (window?.screen.scale ?? 1)
    }

    /// The view's one background provider for base64 pictures (`EmbeddedImageProvider`).
    var embeddedImageProvider: EmbeddedImageProvider {
        if let provider = state.embeddedImageProvider { return provider }
        let provider = EmbeddedImageProvider(mode: .background(onDecoded: { [weak self] in
            self?.embeddedImageDidDecode()
        }))
        state.embeddedImageProvider = provider
        return provider
    }

    /// A big embedded picture finished decoding: render once more so it replaces its placeholder.
    /// The "nothing changed" guard is bypassed for this one render only.
    func embeddedImageDidDecode() {
        guard state.hasRendered else { return }
        state.needsEmbeddedImageRender = true
        renderIfNeeded()
    }

    func renderIfNeeded() {
        guard let text = state.desiredText, let window else { return }
        let profile = state.profile
        let directory = state.desiredDocumentDirectory
        let scale = currentDisplayScale
        guard !state.hasRendered
            || !TextIdentity.same(text, state.renderedText)
            || profile != state.renderedProfile
            || directory != state.renderedDocumentDirectory
            || scale != state.renderedScale
            || state.needsEmbeddedImageRender
        else { return }
        state.needsEmbeddedImageRender = false

        // A new profile (a font size, a theme) rewraps everything: keep the passage at the top by
        // its SOURCE position, which survives the new storage.
        let sourceAnchor = (state.hasRendered && profile != state.renderedProfile) ? sourceAnchorAtTop() : nil

        let isFirstRender = !state.hasRendered
        state.isAdjustingLayout = true
        defer { state.isAdjustingLayout = false }
        let metrics = RenderDisplayMetrics(scale: scale, visibleViewportHeight: window.bounds.height)
        let columnWidth = renderColumnWidth(for: profile, window: window)
        let rendered = MarkdownPreviewRenderer().render(
            text,
            profile: profile,
            columnWidth: columnWidth,
            mermaidProvider: state.mermaidProvider,
            mathProvider: state.mathProvider,
            diagramLog: state.diagramLog,
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            documentDirectory: directory,
            imageProvider: state.imageProvider,
            embeddedImageProvider: embeddedImageProvider,
            displayMetrics: metrics
        )
        // Only here, right before the storage is replaced: the blanket colour would flatten the
        // code colours. The rendered string carries the ink on every run; this is a backstop.
        textColor = Theme.theme(for: profile).textColor
        // A table box keeps its sideways offset across a re-render of the same text (a profile
        // change); new text starts every table at its leading edge.
        if TextIdentity.same(text, state.renderedText) {
            for box in state.tableBoxes { state.tableOffsets[box.tableLocation] = box.horizontalOffset }
        } else {
            state.tableOffsets = [:]
        }
        for box in state.tableBoxes { box.tableLocation = NSNotFound }
        let marked = Self.markingHeadingLevels(in: rendered, source: text)
        recordPillSources(in: marked)
        textStorage.setAttributedString(marked)
        spokenWordTextDidChange()
        state.renderedText = text
        state.renderedProfile = profile
        state.renderedDocumentDirectory = directory
        state.renderedScale = scale
        state.hasRendered = true
        state.lastRenderMetrics = metrics
        state.lastReportedVisibleTop = nil

        updateTextContainerInset()
        refitBlockAttachments()
        if let sourceAnchor { restoreSourceAnchor(sourceAnchor) }
        changeMarksRenderDidReplaceText()
        setNeedsOverlayLayout()
        applyPendingScrollIfPossible()
        applyPendingSourceSelection()
        if isFirstRender, let onFirstRender = state.onFirstRender {
            // Next turn, once laid out, so the page has its whole content size (an offset past
            // the laid-out content would be clamped short).
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.layoutManager.ensureLayout(for: self.textContainer)
                self.layoutIfNeeded()
                onFirstRender()
            }
        }
    }

    /// `rendered` with each heading's text carrying `.accessibilityTextHeadingLevel` (1–6), so
    /// VoiceOver's Headings rotor moves between them in Read as it does on a web page. The level
    /// is read from the heading's own source line (`.headingSourceRange`) with
    /// `MarkdownHeadingParser`, the one heading definition. Speech only; nothing is drawn.
    /// The render is marked in place when it is mutable (it is the renderer's fresh output), so a
    /// large document is not copied once more on every render.
    static func markingHeadingLevels(in rendered: NSAttributedString, source: String) -> NSAttributedString {
        let sourceText = source as NSString
        let full = NSRange(location: 0, length: rendered.length)
        var levels: [(NSRange, Int)] = []
        rendered.enumerateAttribute(.headingSourceRange, in: full, options: []) { value, range, _ in
            guard let lineRange = (value as? NSValue)?.rangeValue,
                  lineRange.location >= 0, NSMaxRange(lineRange) <= sourceText.length
            else { return }
            let line = sourceText.substring(with: lineRange).trimmingCharacters(in: .newlines)
            guard let level = MarkdownHeadingParser.heading(in: line)?.level else { return }
            levels.append((range, level))
        }
        guard !levels.isEmpty else { return rendered }
        let marked = (rendered as? NSMutableAttributedString) ?? NSMutableAttributedString(attributedString: rendered)
        for (range, level) in levels {
            marked.addAttribute(.accessibilityTextHeadingLevel, value: level, range: range)
        }
        return marked
    }

    /// The column the renderer fits to: the profile's reading column (as on the Mac), but never
    /// wider than the window's longest side, so a Full Width profile still gets real raster and
    /// table sizes. The width-change refit then fits it to the view.
    private func renderColumnWidth(for profile: ReadingProfile, window: UIWindow) -> CGFloat {
        let longestSide = max(window.bounds.width, window.bounds.height, 1)
        return min(EditorReadingLayout.textColumnMaxWidth(for: profile), longestSide)
    }

    /// The profile the on-screen render is laid out for. During a Styling slider drag the newest
    /// profile waits (`apply`), so a layout pass in the meantime (a scroll, a rotation) keeps the
    /// rendered profile's column and fit width instead of re-wrapping the old render at new ones.
    private var layoutProfile: ReadingProfile {
        (StylingDrag.isActive ? state.renderedProfile : nil) ?? state.profile
    }

    /// The document's name at the top of the page (Read; never Preview's lower pane), as the
    /// editor shows it (`LineformTextView.setDocumentName`).
    func setDocumentName(_ name: String?, canRename: Bool, onRename: (() -> Void)?) {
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
        let theme = Theme.theme(for: state.profile)
        tag.update(name: name, ink: theme.readableInk(theme.textColor.withAlphaComponent(0.6), minimumRatio: 4.5),
                   canRename: canRename)
        tag.onRename = onRename
        setNeedsLayout()
    }

    private func updateTextContainerInset() {
        let side = EditorReadingLayout.horizontalInset(forContainerWidth: bounds.width, profile: layoutProfile.onPhone)
        // Read fills the screen under the safe area; sideways, the Dynamic Island and the rounded
        // corners sit on the left and right, so the text keeps clear of them. Upright the side
        // insets are zero and nothing changes.
        let safe = window?.safeAreaInsets ?? .zero
        let left = max(side, safe.left + Self.safeAreaSidePadding)
        let right = max(side, safe.right + Self.safeAreaSidePadding)
        // Line focus adds room below the text so the last line can reach the band.
        let inset = UIEdgeInsets(top: Self.topInset, left: left, bottom: Self.verticalInset + lineFocusBottomRoom, right: right)
        if textContainerInset != inset {
            textContainerInset = inset
        }
    }

    /// Scale block diagrams, equations and images to the view's width, in place, without
    /// re-rendering (the Mac's `refitBlockAttachments`). Inline math is never touched. A block
    /// image's height is also capped to the visible page (`ImageFit.maxHeight`).
    private func refitBlockAttachments() {
        guard textStorage.length > 0, bounds.width > 1 else { return }
        let fitWidth = EditorReadingLayout.blockAttachmentFitWidth(forContainerWidth: bounds.width, profile: layoutProfile.onPhone)
        let viewportHeight = bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
        let imageMaxHeight = ImageFit.maxHeight(visibleViewportHeight: viewportHeight > 1 ? viewportHeight : bounds.height)
        // Found by their character (U+FFFC), never by asking for `.attachment` over the whole
        // text: that asks the storage to settle its fonts everywhere first, which for 1 MB of
        // Japanese (three fallback fonts, ~300,000 runs) took 1.3 s on every visit to Read once
        // lines were tighter than 1.5 (measured 2026-12-26). Each lookup settles one paragraph.
        let text = textStorage.string as NSString
        var from = 0
        while from < text.length {
            let found = text.range(of: "\u{FFFC}", options: .literal, range: NSRange(location: from, length: text.length - from))
            guard found.location != NSNotFound else { break }
            from = NSMaxRange(found)
            let range = found
            let value = textStorage.attribute(.attachment, at: range.location, effectiveRange: nil)
            guard let attachment = value as? BlockRenderedAttachment, let image = attachment.image else { continue }
            guard let newBounds = BlockAttachmentRefit.refittedBounds(
                naturalSize: image.size,
                currentBounds: attachment.bounds,
                fitWidth: fitWidth,
                maxHeight: attachment.appliesViewportHeightCap ? imageMaxHeight : .infinity
            ) else { continue }
            attachment.bounds = newBounds
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
    }

    // MARK: - Width changes

    override var frame: CGRect {
        get { super.frame }
        set {
            let oldWidth = super.frame.width
            handleWidthChange(from: oldWidth, to: newValue.width) { super.frame = newValue }
        }
    }

    override var bounds: CGRect {
        get { super.bounds }
        set {
            let oldWidth = super.bounds.width
            handleWidthChange(from: oldWidth, to: newValue.width) { super.bounds = newValue }
        }
    }

    /// Captures the reading position BEFORE the width changes (a narrower column rewraps, so the
    /// same offset would show another passage), applies the change, refits, then restores it.
    private func handleWidthChange(from oldWidth: CGFloat, to newWidth: CGFloat, _ change: () -> Void) {
        guard abs(newWidth - oldWidth) > 0.5, stateStorage != nil, !state.isHandlingWidthChange else {
            change()
            return
        }
        state.isHandlingWidthChange = true
        state.isAdjustingLayout = true
        defer {
            state.isHandlingWidthChange = false
            state.isAdjustingLayout = false
        }
        let anchor = reflowAnchor()
        change()
        updateTextContainerInset()
        let containerWidth = max(0, bounds.width - textContainerInset.left - textContainerInset.right)
        if abs(textContainer.size.width - containerWidth) > 0.5 {
            textContainer.size = CGSize(width: containerWidth, height: textContainer.size.height)
        }
        refitBlockAttachments()
        if let anchor { restoreReflowAnchor(anchor) }
        setNeedsOverlayLayout()
        applyPendingScrollIfPossible()
    }

    /// The character at the top of the page and its offset from the page top.
    struct ReflowAnchor {
        let characterIndex: Int
        let offsetFromViewportTop: CGFloat
        /// A page at the very top stays pinned there outright: character-anchoring wobbles by a
        /// line per frame, which at the top reads as bouncing (the Mac's rule).
        let capturedAtTop: Bool
    }

    /// The top of the visible page in view (content) coordinates.
    private var visibleTopY: CGFloat { contentOffset.y + adjustedContentInset.top }
    /// The offset that shows the very top of the page.
    private var topContentOffsetY: CGFloat { -adjustedContentInset.top }

    /// The first character on the page, or nil. `probeInset` reads that far below the exact top.
    private func topCharacterIndex(probeInset: CGFloat = 0) -> Int? {
        guard textStorage.length > 0, bounds.height > 0 else { return nil }
        let visibleHeight = max(1, bounds.height - adjustedContentInset.top - adjustedContentInset.bottom - probeInset)
        let rect = CGRect(
            x: 0,
            y: max(0, visibleTopY + probeInset - textContainerInset.top),
            width: max(1, textContainer.size.width),
            height: visibleHeight
        )
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return min(max(0, characters.location), textStorage.length - 1)
    }

    func reflowAnchor() -> ReflowAnchor? {
        guard let index = topCharacterIndex(), let y = anchorY(forCharacterAt: index) else { return nil }
        return ReflowAnchor(
            characterIndex: index,
            offsetFromViewportTop: y + textContainerInset.top - visibleTopY,
            capturedAtTop: contentOffset.y <= topContentOffsetY + 1
        )
    }

    private func restoreReflowAnchor(_ anchor: ReflowAnchor) {
        guard anchor.characterIndex < textStorage.length else { return }
        if anchor.capturedAtTop {
            setContentOffsetY(topContentOffsetY)
            return
        }
        guard let y = anchorY(forCharacterAt: anchor.characterIndex) else { return }
        let restoredTop = y + textContainerInset.top - anchor.offsetFromViewportTop
        setContentOffsetY(max(topContentOffsetY, restoredTop - adjustedContentInset.top))
    }

    /// The passage at the top by source position, for a re-render.
    private struct SourceAnchor {
        let sourceLocation: Int
        let offsetFromViewportTop: CGFloat
        let capturedAtTop: Bool
    }

    private func sourceAnchorAtTop() -> SourceAnchor? {
        guard let anchor = reflowAnchor(),
              let location = SourcePosition.sourceLocation(atRenderedIndex: anchor.characterIndex, in: textStorage)
        else { return nil }
        return SourceAnchor(sourceLocation: location, offsetFromViewportTop: anchor.offsetFromViewportTop, capturedAtTop: anchor.capturedAtTop)
    }

    private func restoreSourceAnchor(_ anchor: SourceAnchor) {
        if anchor.capturedAtTop {
            setContentOffsetY(topContentOffsetY)
            return
        }
        guard let index = SourcePosition.renderedIndex(forSourceLocation: anchor.sourceLocation, in: textStorage),
              let y = anchorY(forCharacterAt: index)
        else { return }
        let restoredTop = y + textContainerInset.top - anchor.offsetFromViewportTop
        setContentOffsetY(max(topContentOffsetY, restoredTop - adjustedContentInset.top))
    }

    /// The top of `characterIndex`'s glyph in container coordinates, laying out only up to it.
    private func anchorY(forCharacterAt characterIndex: Int) -> CGFloat? {
        guard characterIndex < textStorage.length else { return nil }
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: characterIndex + 1))
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: characterIndex, length: 1),
            actualCharacterRange: nil
        )
        return layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer).minY
    }

    private func setContentOffsetY(_ y: CGFloat) {
        if abs(contentOffset.y - y) > 0.5 {
            contentOffset = CGPoint(x: contentOffset.x, y: y)
        }
        state.pendingContentOffsetY = y
        // Only the layout passes of this turn may put it back; after that the page belongs to the
        // reader (and to Preview's linked scrolling), and an old target must never pull it back.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state.pendingContentOffsetY == y else { return }
            self.state.pendingContentOffsetY = nil
        }
    }

    // MARK: - Layout

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    var pageInsets: PageInsets { state.pageInsets }

    override func layoutSubviews() {
        updateMeasuredSafeArea()
        updateTextContainerInset()
        super.layoutSubviews()
        layoutDocumentNameTag(state.nameTag, top: LineformTextView.verticalInset)
        if let pending = state.pendingContentOffsetY {
            state.pendingContentOffsetY = nil
            if abs(contentOffset.y - pending) > 0.5 {
                state.isAdjustingLayout = true
                contentOffset = CGPoint(x: contentOffset.x, y: pending)
                state.isAdjustingLayout = false
            }
        }
        if abs(bounds.width - state.lastLayoutWidth) > 0.5 {
            state.lastLayoutWidth = bounds.width
            state.needsOverlayLayout = true
        }
        if state.needsOverlayLayout {
            state.needsOverlayLayout = false
            layoutOverlays()
        } else {
            // A taller page with no scroll (SwiftUI's first short pass, Preview's pane growing as
            // the keyboard goes down) can show characters the pills were not placed for.
            placeOverlaysIfUncovered()
            if state.needsOverlayLayout {
                state.needsOverlayLayout = false
                layoutOverlays()
            }
        }
        // The orange follows this layout pass (a scroll, a new width) over the visible lines.
        if !state.renderedChangedRanges.isEmpty { showChangeMarkStrokes() }
        applyPendingScrollIfPossible()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, state.wantsFocus {
            state.wantsFocus = false
            // Next tick: a view just mounted by SwiftUI cannot hold first responder yet.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.becomeFirstResponder()
            }
        }
        renderIfNeeded()
        applyPendingScrollIfPossible()
    }

    /// A focus request that never reached a window (the writer left Read first) is dropped, so a
    /// later mount of this view (Preview's pane) cannot take the focus from the editor.
    func cancelPendingFocus() {
        state.wantsFocus = false
    }

    /// Whether a focus request is waiting for a window (tests).
    var hasPendingFocus: Bool { state.wantsFocus }

    /// Takes the keyboard focus (so a shake or ⌘Z reaches the document's undo), now or as soon as
    /// the view is in a window. Not editable, so no keyboard appears.
    func takeFocusWhenInWindow() {
        if window != nil {
            becomeFirstResponder()
        } else {
            state.wantsFocus = true
        }
    }

    func setNeedsOverlayLayout() {
        state.needsOverlayLayout = true
        setNeedsLayout()
    }

    // MARK: - Pills

    struct Pill {
        let kind: ReadOverlayButton.Kind
        let rect: CGRect
        let sourceRange: NSRange
        /// A Copy pill's code block, counted from the document's start (1-based); 0 for Reconnect.
        var codeBlockNumber = 0
    }

    /// Every pill for the current layout, in view (content) coordinates: one Copy pill per
    /// `.codeBlockSourceRange` run, pinned to the column's right edge at the block's top, and one
    /// Reconnect pill per `.imageReconnect` placeholder, after its run (the Mac's geometry).
    ///
    /// With a `window`, only the runs that touch it get a rect: measuring a run lays the text out
    /// down to it, so pills for the whole of a long document laid it all out (about 330 ms on
    /// 1 MB). Copy pills keep their number counted from the document's start.
    /// The copy and reconnect pills' places, read from the rendered text before it goes into
    /// the text storage. Asking the storage instead (`enumerateAttribute` over all of it) makes it
    /// settle fonts everywhere first: 1 MB of Japanese took 1.3 s on every Read layout pass once
    /// lines were tighter than 1.5 (measured 2026-12-26).
    private func recordPillSources(in text: NSAttributedString) {
        let full = NSRange(location: 0, length: text.length)
        var copies: [(range: NSRange, source: NSRange)] = []
        text.enumerateAttribute(.codeBlockSourceRange, in: full, options: []) { value, range, _ in
            if let value = value as? NSValue { copies.append((range, value.rangeValue)) }
        }
        var reconnects: [(range: NSRange, source: NSRange)] = []
        text.enumerateAttribute(.imageReconnect, in: full, options: []) { value, range, _ in
            guard value != nil, let source = text.attribute(.imageSourceRange, at: range.location, effectiveRange: nil) as? NSValue else { return }
            reconnects.append((range, source.rangeValue))
        }
        state.copyPillSources = copies
        state.reconnectPillSources = reconnects
    }

    func overlayPills(in window: NSRange? = nil) -> [Pill] {
        guard textStorage.length > 0 else { return [] }
        var pills: [Pill] = []
        let origin = CGPoint(x: textContainerInset.left, y: textContainerInset.top)
        func isMeasured(_ range: NSRange) -> Bool {
            guard let window else { return true }
            return NSIntersectionRange(range, window).length > 0 || NSLocationInRange(range.location, window)
        }

        for (index, item) in state.copyPillSources.enumerated() where isMeasured(item.range) {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
            let blockRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                .offsetBy(dx: origin.x, dy: origin.y)
            let size = ReadOverlayButton.copyPillSize
            // The column's right edge, not the end of the code: a short line ends mid-column.
            let columnRightEdge = origin.x + textContainer.size.width - textContainer.lineFragmentPadding
            let rect = CGRect(
                x: columnRightEdge - size.width - ReadOverlayButton.pillInset,
                y: blockRect.minY + ReadOverlayButton.pillInset,
                width: size.width,
                height: size.height
            )
            pills.append(Pill(kind: .copy, rect: rect, sourceRange: item.source, codeBlockNumber: index + 1))
        }

        for item in state.reconnectPillSources where isMeasured(item.range) {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
            let runRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                .offsetBy(dx: origin.x, dy: origin.y)
            let rect = Self.reconnectPillRect(after: runRect, columnMinX: origin.x, columnMaxX: origin.x + textContainer.size.width)
            pills.append(Pill(kind: .reconnect, rect: rect, sourceRange: item.source))
        }
        return pills
    }

    /// The Reconnect pill for a placeholder run: after the run, as on the Mac, while it fits inside
    /// the reading column; otherwise (a long label on a narrow phone) under the run, 4 pt below
    /// it, at the run's start, never past the column's right edge.
    static func reconnectPillRect(after runRect: CGRect, columnMinX: CGFloat, columnMaxX: CGFloat) -> CGRect {
        let width = ReadOverlayButton.reconnectPillWidth
        let height = ReadOverlayButton.reconnectPillHeight
        let afterX = runRect.maxX + ReadOverlayButton.reconnectPillLeadingGap
        if afterX + width <= columnMaxX {
            return CGRect(
                x: afterX,
                y: runRect.midY - height / 2 + ReadOverlayButton.reconnectPillVerticalNudge,
                width: width,
                height: height
            )
        }
        let x = max(columnMinX, min(runRect.minX, columnMaxX - width))
        return CGRect(x: x, y: runRect.maxY + 4, width: width, height: height)
    }

    /// Places the pills and redraws the table grid for the current layout, for the characters
    /// within a page of the visible one (`overlayWindow`). Pills are subviews in content
    /// coordinates, so a scroll inside that window needs no work; one that leaves it places them
    /// again (`scrollViewDidScroll`). This also runs after a render, a refit, a width change or a
    /// profile change.
    func layoutOverlays() {
        let window = overlayWindow()
        state.overlayCoveredRange = window
        let pills = overlayPills(in: window)
        let theme = Theme.theme(for: state.profile)
        var reusable = state.overlayButtons
        var placed: [ReadOverlayButton] = []
        for pill in pills {
            let button: ReadOverlayButton
            if let index = reusable.firstIndex(where: { $0.kind == pill.kind }) {
                button = reusable.remove(at: index)
            } else {
                button = ReadOverlayButton(kind: pill.kind, sourceRange: pill.sourceRange)
                button.addTarget(self, action: #selector(overlayButtonTapped(_:)), for: .touchUpInside)
                addSubview(button)
            }
            button.sourceRange = pill.sourceRange
            if pill.kind == .copy {
                button.codeBlockNumber = pill.codeBlockNumber
                button.isShowingCopied = state.copiedSourceRange.map { NSEqualRanges($0, pill.sourceRange) } ?? false
            }
            button.apply(theme: theme)
            button.frame = pill.rect
            bringSubviewToFront(button)
            placed.append(button)
        }
        for leftover in reusable {
            leftover.removeFromSuperview()
        }
        state.overlayButtons = placed
        layoutTableGrid(theme: theme, window: window)
        updateLineFocus()
        updateSpokenWord()
    }

    /// The characters from a page above the visible one to a page below it; nil (everything)
    /// before the view has a size. Only that stretch is laid out to find it.
    func overlayWindow() -> NSRange? {
        guard textStorage.length > 0, bounds.width > 1, bounds.height > 1 else { return nil }
        let page = bounds.height
        let top = contentOffset.y + adjustedContentInset.top - textContainerInset.top
        let rect = CGRect(x: 0, y: max(0, top - page), width: max(1, textContainer.size.width), height: page * 3)
        // TextKit 1 layout here is non-contiguous: past the laid-out prefix a position is an
        // estimate (after a re-render that kept a deep offset, hundreds of thousands of points
        // off), and a pill placed from it would sit on the wrong line. When the stretch starts
        // inside the laid-out prefix, the prefix is extended through it (a page or two);
        // otherwise the whole text is laid out first, as placing every pill always did.
        var glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        if glyphs.length > 0, glyphs.location <= layoutManager.firstUnlaidGlyphIndex() {
            layoutManager.ensureLayout(forGlyphRange: NSRange(location: 0, length: NSMaxRange(glyphs)))
        } else {
            layoutManager.ensureLayout(for: textContainer)
        }
        glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// A scroll that shows characters the pills were not placed for places them again.
    private func placeOverlaysIfUncovered() {
        guard let covered = state.overlayCoveredRange, bounds.height > 1, textStorage.length > 0 else { return }
        let top = contentOffset.y + adjustedContentInset.top - textContainerInset.top
        let rect = CGRect(x: 0, y: max(0, top), width: max(1, textContainer.size.width), height: bounds.height)
        let glyphs = layoutManager.glyphRange(forBoundingRect: rect, in: textContainer)
        let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let coversStart = visible.location >= covered.location || covered.location == 0
        let coversEnd = NSMaxRange(visible) <= NSMaxRange(covered) || NSMaxRange(covered) >= textStorage.length
        if !(coversStart && coversEnd) { setNeedsOverlayLayout() }
    }

    @objc private func overlayButtonTapped(_ button: ReadOverlayButton) {
        switch button.kind {
        case .copy: copyCodeBlockShowingFeedback(button)
        case .reconnect: onImageReconnect(button.sourceRange)
        }
    }

    private var pasteboard: UIPasteboard {
        #if DEBUG
        if let pasteboardForTesting { return pasteboardForTesting }
        #endif
        return UIPasteboard.general
    }

    /// Copies a code block's source (sliced from the source this view rendered) to the
    /// pasteboard. False, and nothing copied, when the range is stale. Never edits.
    @discardableResult
    func copyCodeBlock(sourceRange: NSRange) -> Bool {
        guard let source = state.renderedText as NSString?,
              sourceRange.location >= 0,
              NSMaxRange(sourceRange) <= source.length
        else { return false }
        pasteboard.string = source.substring(with: sourceRange)
        return true
    }

    /// What VoiceOver hears after a copy (the checkmark is only seen).
    static var copiedAnnouncement: String { String(localized: "Copied") }

    private func copyCodeBlockShowingFeedback(_ button: ReadOverlayButton) {
        guard copyCodeBlock(sourceRange: button.sourceRange) else { return }
        ChromeAnnouncer.announce(Self.copiedAnnouncement)
        state.copiedSourceRange = button.sourceRange
        button.isShowingCopied = true
        state.copyFeedbackGeneration += 1
        let generation = state.copyFeedbackGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFeedbackDuration) { [weak self] in
            guard let self, self.state.copyFeedbackGeneration == generation else { return }
            self.state.copiedSourceRange = nil
            for button in self.state.overlayButtons where button.kind == .copy {
                button.isShowingCopied = false
            }
        }
    }

    // MARK: - Checkboxes

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === state.checkboxTap {
            let point = gestureRecognizer.location(in: self)
            return checkboxSourceRange(at: point) != nil || linkURL(at: point) != nil
        }
        if gestureRecognizer === state.lineFocusTap {
            return lineFocusTapApplies(at: gestureRecognizer.location(in: self))
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func handleCheckboxTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        if activateCheckbox(at: point) { return }
        if let url = linkURL(at: point) { UIApplication.shared.open(url) }
    }

    /// The web or mail address of the link whose text `point` (view coordinates) lands on, or nil.
    /// The tap must fall inside the tapped glyph's rect, so empty space after a link opens nothing.
    func linkURL(at point: CGPoint) -> URL? {
        guard textStorage.length > 0 else { return nil }
        let containerPoint = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyphIndex = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
        guard glyphRect.insetBy(dx: -4, dy: -6).contains(containerPoint) else { return nil }
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        guard characterIndex < textStorage.length else { return nil }
        return textStorage.attribute(.lineformLinkURL, at: characterIndex, effectiveRange: nil) as? URL
    }

    @objc private func handleLineFocusTap(_ recognizer: UITapGestureRecognizer) {
        moveTappedLineIntoFocus(at: recognizer.location(in: self))
    }

    /// Read or Preview's lower pane (set by `ReadViewRepresentable`).
    var isReadMode: Bool {
        get { state.isReadMode }
        set {
            guard newValue != state.isReadMode else { return }
            state.isReadMode = newValue
            updateTextContainerInset()
            updateLineFocus()
        }
    }

    /// The tap's work: toggles the checkbox whose glyph contains `point` (view coordinates).
    /// Returns false, and does nothing, anywhere else.
    @discardableResult
    func activateCheckbox(at point: CGPoint) -> Bool {
        guard let range = checkboxSourceRange(at: point) else { return false }
        onCheckboxToggle(range)
        return true
    }

    /// The smallest touch target around a task's box (the iPhone 44 pt rule).
    static let checkboxMinimumTarget: CGFloat = 44

    /// The source range of the task checkbox whose touch target `point` lands inside, or nil. The
    /// target is the box's rect grown to at least 44 × 44 pt, but never past the start of the
    /// item's text, so a tap on the words or in empty space beside them never toggles (the Mac's
    /// rule, with the iPhone's minimum). Where two targets meet, the nearer box wins.
    func checkboxSourceRange(at point: CGPoint) -> NSRange? {
        guard textStorage.length > 0 else { return nil }
        let containerPoint = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyphIndex = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        let string = textStorage.string as NSString
        guard characterIndex < string.length else { return nil }
        // The tapped paragraph and its neighbours: a grown target reaches at most half a line
        // into the next one.
        let here = string.paragraphRange(for: NSRange(location: characterIndex, length: 0))
        let start = here.location > 0 ? string.paragraphRange(for: NSRange(location: here.location - 1, length: 0)).location : here.location
        let end = NSMaxRange(here) < string.length
            ? NSMaxRange(string.paragraphRange(for: NSRange(location: NSMaxRange(here), length: 0)))
            : NSMaxRange(here)
        var best: (range: NSRange, distance: CGFloat)?
        textStorage.enumerateAttribute(.checkboxSourceRange, in: NSRange(location: start, length: end - start)) { value, range, _ in
            guard let value = value as? NSValue,
                  let target = checkboxTarget(atCharacter: range.location),
                  target.target.contains(containerPoint)
            else { return }
            let distance = hypot(containerPoint.x - target.box.midX, containerPoint.y - target.box.midY)
            if best == nil || distance < best!.distance { best = (value.rangeValue, distance) }
        }
        return best?.range
    }

    /// A box's own rect and its grown touch target, in text-container coordinates.
    private func checkboxTarget(atCharacter location: Int) -> (box: CGRect, target: CGRect)? {
        let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return nil }
        let box = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let minimum = Self.checkboxMinimumTarget
        var target = box.insetBy(dx: -max(0, (minimum - box.width) / 2), dy: -max(0, (minimum - box.height) / 2))
        // Never over the item's words: the target stops where the tab after the box ends.
        let textStart: CGFloat
        if location + 1 < textStorage.length {
            let tabGlyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location + 1, length: 1), actualCharacterRange: nil)
            textStart = layoutManager.boundingRect(forGlyphRange: tabGlyphs, in: textContainer).maxX
        } else {
            textStart = target.maxX
        }
        target.size.width = max(box.maxX - target.minX, min(target.maxX, textStart) - target.minX)
        return (box, target)
    }

    /// The rect of the checkbox glyph for `sourceRange`, in view coordinates (tests aim taps).
    func checkboxGlyphRect(forSourceRange sourceRange: NSRange) -> CGRect? {
        var found: CGRect?
        textStorage.enumerateAttribute(.checkboxSourceRange, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            guard let value = value as? NSValue, NSEqualRanges(value.rangeValue, sourceRange) else { return }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: range.location, length: 1), actualCharacterRange: nil)
            found = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                .offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            stop.pointee = true
        }
        return found
    }

    // MARK: - Accessibility

    /// The pills and checkboxes as custom actions, named as on the Mac. Each range is captured
    /// now and checked again when invoked, so a stale one is a safe no-op.
    /// Headings, Links, Lists and Changed text over the render on screen (`TextNavigationRotors`).
    /// The heading-level attributes stay: they give each heading its level when VoiceOver reads it.
    override var accessibilityCustomRotors: [UIAccessibilityCustomRotor]? {
        get {
            (super.accessibilityCustomRotors ?? []) + TextNavigationRotors.rotors(
                for: self,
                items: { view in
                    guard let read = view as? LineformReadView, let source = read.state.renderedText else {
                        return MarkdownNavigationItems()
                    }
                    return read.state.navigationItems.items(forRendered: read.textStorage, source: source)
                },
                changed: { view in (view as? LineformReadView)?.state.renderedChangedRanges.ranges ?? [] },
                start: { view in TextNavigationRotors.visibleTop(of: view) }
            )
        }
        set { super.accessibilityCustomRotors = newValue }
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            let actions = readAccessibilityActions()
            return actions + (super.accessibilityCustomActions ?? [])
        }
        set { super.accessibilityCustomActions = newValue }
    }

    func readAccessibilityActions() -> [UIAccessibilityCustomAction] {
        guard textStorage.length > 0 else { return [] }
        var actions: [UIAccessibilityCustomAction] = []
        let full = NSRange(location: 0, length: textStorage.length)
        let string = textStorage.string as NSString

        var codeBlockNumber = 0
        textStorage.enumerateAttribute(.codeBlockSourceRange, in: full, options: []) { value, _, _ in
            guard let value = value as? NSValue else { return }
            codeBlockNumber += 1
            let sourceRange = value.rangeValue
            actions.append(UIAccessibilityCustomAction(name: String(localized: "Copy code block \(codeBlockNumber)")) { [weak self] _ in
                guard let self, self.copyCodeBlock(sourceRange: sourceRange) else { return false }
                ChromeAnnouncer.announce(Self.copiedAnnouncement)
                return true
            })
        }

        textStorage.enumerateAttribute(.imageReconnect, in: full, options: []) { value, range, _ in
            guard value != nil,
                  let sourceValue = textStorage.attribute(.imageSourceRange, at: range.location, effectiveRange: nil) as? NSValue
            else { return }
            let sourceRange = sourceValue.rangeValue
            actions.append(UIAccessibilityCustomAction(name: String(localized: "Reconnect image")) { [weak self] _ in
                self?.onImageReconnect(sourceRange)
                return true
            })
        }

        textStorage.enumerateAttribute(.checkboxSourceRange, in: full, options: []) { value, range, _ in
            guard let value = value as? NSValue else { return }
            let sourceRange = value.rangeValue
            // The rendered line starts with the box (an attachment, U+FFFC), which VoiceOver
            // would read: the action's name says the task's state in words instead.
            let lineText = MarkdownPreviewRenderer.taskLineText(string.substring(with: string.lineRange(for: range)))
            let name = Self.taskActionName(isDone: isTaskDone(sourceRange: sourceRange), lineText: lineText)
            actions.append(UIAccessibilityCustomAction(name: name) { [weak self] _ in
                self?.onCheckboxToggle(sourceRange)
                return true
            })
        }
        return actions
    }

    /// The task action's name: what it will do, from the task's state. "Mark task done: water
    /// the plants" on an open task, "Mark task not done: …" on a done one.
    static func taskActionName(isDone: Bool, lineText: String) -> String {
        switch (isDone, lineText.isEmpty) {
        case (false, true): String(localized: "Mark task done")
        case (true, true): String(localized: "Mark task not done")
        case (false, false): String(localized: "Mark task done: \(lineText)")
        case (true, false): String(localized: "Mark task not done: \(lineText)")
        }
    }

    /// Whether the task whose `[ ]` / `[x]` sits at `sourceRange` (in the source this view
    /// rendered) is checked.
    func isTaskDone(sourceRange: NSRange) -> Bool {
        guard let source = state.renderedText as NSString?,
              sourceRange.location >= 0, NSMaxRange(sourceRange) <= source.length
        else { return false }
        let marker = source.substring(with: sourceRange)
        return marker.contains("x") || marker.contains("X")
    }

    // MARK: - Position

    /// The source offset of the first line at the top of the page, or nil. Read 14 pt below the
    /// exact top, the Mac editor's `visibleTopProbeInset`: a line parked 8 pt below the top (a
    /// scroll to a source location) is the one found, not the sliver of the line above it, so a
    /// Write → Read → Write round trip never drifts up a line.
    func sourceLocationAtTopOfViewport() -> Int? {
        guard let index = topCharacterIndex(probeInset: Self.visibleTopProbeInset) else { return nil }
        return SourcePosition.sourceLocation(atRenderedIndex: index, in: textStorage)
    }

    fileprivate func scheduleVisibleTopReport() {
        let selector = #selector(reportVisibleTop)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
        perform(selector, with: nil, afterDelay: Self.visibleTopReportDebounce, inModes: [.common])
    }

    @objc private func reportVisibleTop() {
        guard let location = sourceLocationAtTopOfViewport(), location != state.lastReportedVisibleTop else { return }
        state.lastReportedVisibleTop = location
        onVisibleTopSourceLocationChanged?(location)
    }

    /// Shows Write's selection (source coordinates) as Read's selection, once rendered
    /// (owner, 2026-11-28: the selection is kept across Write ↔ Read).
    func showSourceSelection(_ range: NSRange) {
        state.pendingSourceSelection = range
        applyPendingSourceSelection()
    }

    private func applyPendingSourceSelection() {
        guard let range = state.pendingSourceSelection, state.hasRendered,
              let source = state.renderedText else { return }
        state.pendingSourceSelection = nil
        guard let rendered = Self.renderedRange(forSourceRange: range, source: source, in: textStorage) else { return }
        selectedRange = rendered
    }

    /// Read's selection in source coordinates (for Write), or nil when nothing is selected.
    var sourceSelection: NSRange? {
        let range = selectedRange
        guard range.length > 0, NSMaxRange(range) <= textStorage.length,
              let start = SourcePosition.sourceLocation(atRenderedIndex: range.location, in: textStorage),
              let end = SourcePosition.sourceLocation(atRenderedIndex: NSMaxRange(range) - 1, in: textStorage)
        else { return nil }
        let length = (state.renderedText as NSString?)?.length ?? 0
        let upper = min(length, end + 1)
        return upper > start ? NSRange(location: start, length: upper - start) : nil
    }

    /// The rendered text a source range shows: the span positions give the start and end, then
    /// the selection's own words (markers removed) are looked for near there, so a heading's `#`
    /// or a `**` does not shift it. Nil when nothing maps.
    static func renderedRange(forSourceRange range: NSRange, source: String, in rendered: NSAttributedString) -> NSRange? {
        let sourceText = source as NSString
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: sourceText.length))
        guard clamped.length > 0, rendered.length > 0,
              let start = SourcePosition.renderedIndex(forSourceLocation: clamped.location, in: rendered),
              let end = SourcePosition.renderedIndex(forSourceLocation: NSMaxRange(clamped) - 1, in: rendered)
        else { return nil }
        let words = MarkdownPlainTextConverter.plainText(from: sourceText.substring(with: clamped))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let renderedText = rendered.string as NSString
        if !words.isEmpty {
            let lower = max(0, start - 200)
            let window = NSRange(location: lower, length: min(renderedText.length, max(end, start) + 200 + (words as NSString).length) - lower)
            let found = renderedText.range(of: words, options: [], range: window)
            if found.location != NSNotFound { return found }
        }
        let upper = min(renderedText.length, max(start, end) + 1)
        return upper > start ? NSRange(location: start, length: upper - start) : nil
    }

    /// Parks the source line at or above `location` at the top of the page (8 pt below it, as on
    /// the Mac), with sub-line precision. Before the view has a size or a render, the request
    /// waits and is retried from layout. Never selects text.
    func scrollSourceLocationToTop(_ location: Int, intoLineFocus: Bool = false) {
        state.pendingScrollSourceLocation = location
        state.pendingScrollIntoLineFocus = intoLineFocus
        applyPendingScrollIfPossible()
    }

    private func applyPendingScrollIfPossible() {
        guard let target = state.pendingScrollSourceLocation,
              state.hasRendered,
              window != nil,
              bounds.width > 1,
              bounds.height > 1
        else { return }
        state.pendingScrollSourceLocation = nil
        let intoLineFocus = state.pendingScrollIntoLineFocus
        state.pendingScrollIntoLineFocus = false
        state.isRestoringPosition = true
        defer { state.isRestoringPosition = false }
        performScrollToSourceLocation(target, intoLineFocus: intoLineFocus)
        revealIfHeld()
    }

    /// A switch into Read makes this view over the editor and scrolls it to the kept place a
    /// tick later: drawn before that, it showed the note's start for a frame or two, then jumped
    /// (owner, build 52: "everything jumps and flashes"). It stays invisible, with Write still
    /// showing under it, until the place lands; never longer than `positionWaitLimit`.
    func hideUntilPositioned() {
        guard !state.revealsOnPosition else { return }
        state.revealsOnPosition = true
        alpha = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.positionWaitLimit) { [weak self] in
            self?.revealIfHeld()
        }
    }

    /// Shows a view `hideUntilPositioned` hid.
    func revealIfHeld() {
        guard state.revealsOnPosition else { return }
        state.revealsOnPosition = false
        alpha = 1
    }

    /// The longest a switch into Read keeps the new view hidden while its render and place land.
    static let positionWaitLimit: TimeInterval = 0.6

    private func performScrollToSourceLocation(_ target: Int, intoLineFocus: Bool = false) {
        // `ModePositionKeeper.pageTop`: the page's very top.
        guard target >= 0, textStorage.length > 0 else {
            setContentOffsetY(topContentOffsetY)
            return
        }
        layoutManager.ensureLayout(for: textContainer)
        let targetTop: CGFloat
        if let renderedIndex = SourcePosition.renderedIndex(forSourceLocation: target, in: textStorage) {
            let glyphRange = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: renderedIndex, length: 1),
                actualCharacterRange: nil
            )
            if intoLineFocus, lineFocusLineCount > 0, glyphRange.location < layoutManager.numberOfGlyphs {
                // A jump with Line focus on puts the target's line in the band, not above it.
                let line = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
                targetTop = line.minY + textContainerInset.top - lineFocusBandOffset
            } else {
                let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
                targetTop = max(0, rect.minY + textContainerInset.top - Self.scrollTopMargin)
            }
        } else {
            targetTop = 0
        }
        // Never past the end of the laid-out page (the Mac's clip view clamps the same way).
        let contentHeight = layoutManager.usedRect(for: textContainer).height + textContainerInset.top + textContainerInset.bottom
        let maximumY = max(topContentOffsetY, contentHeight + adjustedContentInset.bottom - bounds.height)
        setContentOffsetY(min(max(topContentOffsetY, targetTop - adjustedContentInset.top), maximumY))
        if intoLineFocus { updateLineFocus() }
    }

    // MARK: - Tables

    /// Quieter rules behind the tables that fit (a heavier one under the header, hairlines between
    /// rows, no column lines), and a sideways scroll box over each table wider than the column,
    /// for the tables touching `window` only. Boxes are reused as the reader scrolls.
    private func layoutTableGrid(theme: Theme, window: NSRange?) {
        guard let grid = state.tableGridView else { return }
        sendSubviewToBack(grid)
        let tables = ReadTableGeometry.tables(in: window, textStorage: textStorage,
                                              layoutManager: layoutManager, textContainer: textContainer)
        let available = textContainer.size.width
        let paths = tableRulePaths(tables.filter { !$0.layout.isWide(forContainerWidth: available) })
        grid.apply(header: paths.header, rows: paths.rows, theme: theme)
        let height = max(contentSize.height, bounds.height, paths.header.bounds.maxY + 2, paths.rows.bounds.maxY + 2)
        grid.frame = CGRect(x: 0, y: 0, width: max(bounds.width, 1), height: height)

        var reusable = state.tableBoxes
        var placed: [ReadTableScrollBox] = []
        var coveredRows: [NSRange] = []
        for table in tables where table.layout.isWide(forContainerWidth: available) {
            let location = table.characterRange.location
            coveredRows.append(table.characterRange)
            let box: ReadTableScrollBox
            if let index = reusable.firstIndex(where: { $0.tableLocation == location }) ?? reusable.indices.first {
                box = reusable.remove(at: index)
            } else {
                box = ReadTableScrollBox(frame: .zero)
                addSubview(box)
            }
            let isNewTable = box.tableLocation != location
            box.tableLocation = location
            box.frame = CGRect(x: textContainerInset.left, y: textContainerInset.top + table.frame.minY,
                               width: max(1, available), height: table.frame.height)
            var rows = table.characterRange
            if rows.length > 0, (textStorage.string as NSString).character(at: NSMaxRange(rows) - 1) == 10 { rows.length -= 1 }
            let firstGlyph = layoutManager.glyphIndexForCharacter(at: location)
            let glyphTop = layoutManager.lineFragmentUsedRect(forGlyphAt: firstGlyph, effectiveRange: nil).minY - table.frame.minY
            box.show(rows: textStorage.attributedSubstring(from: rows), theme: theme, glyphOffsetY: glyphTop)
            if isNewTable { box.horizontalOffset = state.tableOffsets[location] ?? 0 }
            bringSubviewToFront(box)
            placed.append(box)
        }
        for leftover in reusable {
            state.tableOffsets[leftover.tableLocation] = leftover.horizontalOffset
            leftover.removeFromSuperview()
        }
        state.tableBoxes = placed
        // Only the box shows a wide table: the text's copy of its rows (still laid out, read and
        // selected there) is drawn clear, or it ran on past the box to the screen edge.
        (layoutManager as? ReadLayoutManager)?.hiddenCharacterRanges = coveredRows
        for button in state.overlayButtons { bringSubviewToFront(button) }
    }

    /// The sideways scroll boxes on screen now (tests).
    var tableBoxes: [ReadTableScrollBox] { state.tableBoxes }

    private func tableRulePaths(_ tables: [ReadTableGeometry.Table]) -> (header: UIBezierPath, rows: UIBezierPath) {
        let header = UIBezierPath()
        let rows = UIBezierPath()
        for table in tables {
            ReadTableRulePaths.add(table, header: header, rows: rows,
                                   originX: textContainerInset.left, originY: textContainerInset.top)
        }
        return (header, rows)
    }

    /// The rules of the tables that fit, in view coordinates (header rule and hairlines in one
    /// path). With a `window`, only the tables that touch it.
    func tableGridPath(in window: NSRange? = nil) -> UIBezierPath {
        let tables = ReadTableGeometry.tables(in: window, textStorage: textStorage,
                                              layoutManager: layoutManager, textContainer: textContainer)
        let paths = tableRulePaths(tables.filter { !$0.layout.isWide(forContainerWidth: textContainer.size.width) })
        paths.header.append(paths.rows)
        return paths.header
    }
}

// MARK: - Scrolling

extension LineformReadView: UITextViewDelegate {
    /// Only the reader's own scrolling (a drag, its deceleration, a tap on the status bar) and an
    /// explicit position restore reach Preview's linked scrolling. An offset UIKit or a layout pass
    /// changes (content growing, a render, a refit) never drives the editor.
    var forwardsScrollToLink: Bool {
        guard !state.isAdjustingLayout else { return false }
        return isTracking || isDragging || isDecelerating || state.isRestoringPosition || state.isScrollingToTop
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        scheduleVisibleTopReport()
        updateLineFocus()
        refreshSpokenWordStrokes()
        placeOverlaysIfUncovered()
        if forwardsScrollToLink { state.onScroll?(scrollView) }
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        state.isScrollingToTop = true
        return true
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        state.isScrollingToTop = false
    }

    /// Line focus: the drag settles so a line's top meets the band.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if let snapped = snappedLineFocusOffset(forTarget: targetContentOffset.pointee.y) {
            targetContentOffset.pointee.y = snapped
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        readerStartedScrolling()
        state.isScrollingToTop = false
    }
}

/// The table rules' layers: the lowest subview of the Read view, behind the text, never touched.
/// `shapeLayer` holds the hairlines between rows; `headerLayer` the heavier rule under each header.
final class ReadTableGridView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }
    var shapeLayer: CAShapeLayer { layer as! CAShapeLayer }
    let headerLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
        shapeLayer.fillColor = nil
        headerLayer.fillColor = nil
        layer.addSublayer(headerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ReadTableGridView is made in code")
    }

    func apply(header: UIBezierPath, rows: UIBezierPath, theme: Theme) {
        shapeLayer.strokeColor = ReadTableGeometry.rowRuleColor(theme: theme).cgColor
        shapeLayer.lineWidth = ReadTableGeometry.rowRuleWidth
        shapeLayer.path = rows.isEmpty ? nil : rows.cgPath
        headerLayer.strokeColor = ReadTableGeometry.headerRuleColor(theme: theme).cgColor
        headerLayer.lineWidth = ReadTableGeometry.headerRuleWidth
        headerLayer.path = header.isEmpty ? nil : header.cgPath
    }
}
