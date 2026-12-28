import SwiftUI
import StoreKit
import UniformTypeIdentifiers
import LineformCore

// `SplitScrollJumpPlan` lives in LineformCore (`Editor/SplitScrollJumpPlan.swift`), shared with
// the iPhone's top/bottom Preview.

struct EditorContainerView: View {
    @Binding var document: LineformDocument
    @StateObject private var readingProfileStore: ReadingProfileStore
    @ObservedObject private var documentSaveStatus = DocumentSaveStatus.shared
    @ObservedObject private var appReviewPromptStore = AppReviewPromptStore.shared
    /// Shared, so the same announcement is on screen in every window and dismissing it
    /// anywhere dismisses it everywhere — one announcement, one decision.
    @ObservedObject private var announcementStore = AnnouncementStore.shared
    /// Shared for the same reason as announcements: this is one app-level choice, not a
    /// per-document preference. The prompt is offered once; Settings remains the durable route.
    @ObservedObject private var defaultMarkdownApp: DefaultMarkdownAppStore
    @StateObject private var tabStore: EditorTabStore
    // Final-tab closure is an approved scene dismissal after any close alert has ended.
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The right-side inspector is open. It shows `inspectorContent`: the Reading Experience
    /// panel or the AI drawer, one at a time in the same slot (`EditorInspectorContent`).
    @State private var isShowingReadingInspector = false
    @State private var inspectorContent = EditorInspectorContent.readingExperience
    /// Settings or Connect Your AI — one value, so the two in-window modals can never stack.
    @State private var presentedAppModal: EditorAppModal?
    @State private var displayMode = EditorDisplayMode.write
    @State private var isShowingOutline: Bool
    @State private var outlineItems: [MarkdownOutlineItem] = []
    /// The source-text range of the heading (or nearest content) currently at the top of the
    /// editor viewport. Kept in sync across Write, Read, and Preview modes so the outline
    /// sidebar can bold the active item.
    @State private var activeOutlineSourceRange: NSRange?
    @State private var requestedSelection: NSRange?
    @State private var requestedScrollToTopRange: NSRange?
    /// Split owns one request channel per pane. Sharing the cross-mode channel lets whichever
    /// representable updates first clear the request before its sibling sees it.
    @State private var requestedSplitEditorScrollRange: NSRange?
    @State private var requestedSplitPreviewScrollRange: NSRange?
    @State private var areSplitScrollsLinked = true
    @State private var isSplitScrollLinkHovered = false
    @StateObject private var splitScrollSynchronizer = SplitScrollSynchronizer()
    @State private var searchQuery = ""
    @State private var searchScope: EditorSearchScope = .thisFile
    @StateObject private var crossFileSearchModel = CrossFileSearchModel()
    /// The toolbar search's tag tokens (All Files only) and the tags `#` offers, from every
    /// note's tags counted off the main thread while search is in use.
    @State private var searchTags: [EditorSearchTag] = []
    @State private var suggestedSearchTags: [EditorSearchTag] = []
    @StateObject private var tagIndex = MarkdownTagIndex()
    @State private var searchMatches: [NSRange] = []
    @State private var activeSearchIndex: Int?
    /// Spans written by Replace during the current replace run, in live-text coordinates. Cleared
    /// whenever the search is re-aimed (new query, new scope, tab switch, cross-file open). Both
    /// the resolver's wrap and the debounced auto-select consult it so Replace can never re-select
    /// text Replace itself produced.
    @State private var replacementInsertions: [NSRange] = []
    /// The last summary spoken by `announceSearchStatus`, so an unchanged status is not re-posted.
    @State private var lastAnnouncedSearchSummary: String?
    @FocusState private var isSearchFocused: Bool
    /// Whether the toolbar search is active (its This File / All Files bar showing). Bound so a
    /// close really leaves search: before, the bar stayed after Close and after a click in the
    /// text, and there was no clear way out (owner, 2026-11-28).
    @State private var isSearchPresented = false
    @State private var isShowingFindReplace = false
    @State private var isShowingQuickOpen = false
    @State private var quickOpenQuery = ""
    @State private var replaceText = ""
    @State private var requestedReplacement: MarkdownEdit?
    @FocusState private var isReplaceFocused: Bool
    @State private var documentStatistics = DocumentStatistics(text: "")
    /// The note has two or more slides (View ▸ Present), worked out with the other derived state.
    @State private var noteHasSlides = false
    /// Format ▸ Convert to Markdown applies: the note has text and no Markdown of its own.
    @State private var noteOffersMarkdown = false
    @State private var windowNumber: Int?
    @State private var currentFileURL: URL?
    @StateObject private var reloadController = DocumentReloadController()
    /// Per-passage History for the document on screen. Opened with the document's file on every
    /// swap (`registerReloadWatcher`), closed in `resetTransientDocumentState`. Nothing touches
    /// the store until a document is opened — never at launch.
    @StateObject private var historyController = DocumentHistoryController(store: DocumentHistoryController.sharedStore)
    /// The editor's requests to History's open replacement field (refocus it, or close it).
    @State private var historyReplacementFieldSignal = HistoryReplacementFieldSignal()
    /// AI actions and their review for the document on screen — one per editor. The connection
    /// store is the app's one connection; building this reads UserDefaults only (no Keychain, no
    /// network — those happen only when the writer chooses an action).
    @StateObject private var aiController = AIActionController(connectionStore: .shared)
    /// The review overlay's composition, rebuilt only when the session or the text changes.
    @State private var aiCompositionCache = AIReviewCompositionCache()
    /// This window's AI conversations, one per open document (memory only).
    @StateObject private var aiConversations = AIConversationStore()
    /// Whether an AI is connected: the toolbar's AI button exists only then.
    @ObservedObject private var aiConnection = AIConnectionStore.shared
    @StateObject private var speechController = SpeechController()
    /// This window's change marks, one set per open document (memory only, never saved): the
    /// orange a reload changed and the lighter AI ink. Kept across tab switches, dropped on close.
    @State private var changeMarksStore = ChangeMarksStore()
    @State private var statusFlash: EditorStatusFlash?
    @State private var updatedIndicatorWorkItem: DispatchWorkItem?
    // Coalesces the heavy per-edit derived work (word/char count, heading outline,
    // search-match recompute) behind a short typing-pause debounce so large documents
    // don't re-walk the whole text on every keystroke. Mirrors the existing debounce
    // idiom (DebouncedMarkdownPreviewView, scheduleMarkdownHighlighting). The dirty flag
    // and external-reload text tracking are deliberately NOT debounced (see onChange).
    @State private var pendingDerivedRefresh: DispatchWorkItem?
    private let derivedRefreshDelay: TimeInterval = 0.2
    @State private var sidebarDialog: SidebarFileDialog?
    @State private var renameText = ""
    /// Set when a PDF export write fails, driving a native in-window `.alert` (no app-icon
    /// NSAlert). Holds the destination file name for the message.
    @State private var pdfExportErrorFileName: String?
    /// Set when an RTF export write fails, driving a native in-window `.alert` (no app-icon
    /// NSAlert). Holds the destination file name for the message.
    @State private var rtfExportErrorFileName: String?
    @State private var textExportErrorFileName: String?
    /// Set when an HTML export write fails, driving a native in-window `.alert` (no app-icon
    /// NSAlert). Holds the destination file name for the message.
    @State private var htmlExportErrorFileName: String?
    /// Set when a Save As → Markdown save fails, driving a native in-window `.alert`.
    @State private var markdownSaveErrorFileName: String?
    /// Set when Save As targets a file already open in another tab of this window. Holds that
    /// tab's title for the refusal alert (see `SaveAsConflict`).
    @State private var saveAsConflictTabTitle: String?
    @State private var tabCloseDialog: TabCloseDialog?
    /// A sidebar click that would replace unsaved work in the current tab, parked until the
    /// user answers. Holds the destination so the switch can resume after a save.
    @State private var sidebarSwitchDialog: SidebarSwitchDialog?
    /// The one save flow in progress in this window, if any: save-then-switch (sidebar prompt),
    /// save-and-close-tab, or Save All before closing the window. All three save the window's ONE
    /// `NSDocument` and read its `fileURL` when the save completes; a second flow started while
    /// one waits on its save could repoint that document, so the first would record another tab's
    /// URL. A new flow is refused (beep, nothing changes) while one runs (2026-12-11 audit).
    @State private var saveFlows = SaveFlowGate()
    /// Intercepts window close to guard against losing non-active dirty tabs.
    @State private var windowCloseController: WindowCloseController?

    /// Owned here (not in the sidebar) so quick-open can read the scanned tree even with
    /// the sidebar closed. Passed down to OutlineSidebarView, which adopts an injected
    /// store instead of creating its own — one store per window either way.
    @StateObject private var fileBrowserStore: OutlineFileBrowserStore
    /// Held so the sidebar (Files tab) observes the SAME store this window was built
    /// with — tests inject an isolated store and it governs the whole view tree.
    /// Observed (not a plain `let`) so Automatic Dark Mode toggles apply to an open window live.
    @ObservedObject private var settings: LineformSettingsStore
    @ObservedObject private var systemAppearance = SystemAppearanceMonitor.shared

    init(
        document: Binding<LineformDocument>,
        readingProfileStore: ReadingProfileStore = ReadingProfileStore(),
        fileBrowserStore: OutlineFileBrowserStore? = nil,
        settings: LineformSettingsStore = .shared,
        defaultMarkdownApp: DefaultMarkdownAppStore = .shared
    ) {
        _document = document
        _readingProfileStore = StateObject(wrappedValue: readingProfileStore)
        _tabStore = StateObject(wrappedValue: EditorTabStore(initialDocument: document.wrappedValue))
        _fileBrowserStore = StateObject(
            wrappedValue: fileBrowserStore ?? OutlineFileBrowserStore(runsScanInBackground: true)
        )
        _settings = ObservedObject(wrappedValue: settings)
        self.defaultMarkdownApp = defaultMarkdownApp
        // New windows open with the sidebar in the user's preferred launch state
        // (Settings › Show sidebar on launch, default on). Initial value only;
        // once open, the user's ⌥⌘0 toggle takes over.
        _isShowingOutline = State(initialValue: settings.showSidebarOnLaunch)
    }

    var body: some View {
        let theme = currentTheme

        NavigationSplitView(columnVisibility: outlineVisibility) {
            OutlineSidebarView(
                items: outlineItems,
                activeSourceRange: activeOutlineSourceRange,
                jumpToHeading: jumpToHeading,
                // Explicit closure, not a bare method reference: openSidebarFile carries defaulted
                // parameters now, and letting SwiftUI infer a function value through those times
                // out this body's type-checker.
                openFile: { url in openSidebarFile(url) },
                currentFileURL: currentFileURL,
                hasHistory: historyController.hasHistory,
                historyModel: historyController.sidebarModel,
                onSelectHistoryLevel: { level in historyController.selectLevel(level) },
                onSelectHistoryVersion: { index in selectHistoryVersion(index) },
                onDeleteHistoryVersion: { index in deleteHistoryVersion(index) },
                onExitHistory: { historyController.exitHistoryMode() },
                onAddHistoryReplacement: { replacement, id in historyController.addReplacement(replacement, for: id) },
                onHistoryReplacementFieldEnded: { historyReplacementFieldEnded() },
                onHistoryReplacementFieldBegan: { historyReplacementFieldBegan() },
                historyReplacementFieldSignal: historyReplacementFieldSignal,
                isHistoryModeActive: historyController.isHistoryModeActive,
                onSelectTab: { tab in selectSidebarTab(tab) },
                fileBrowserStore: fileBrowserStore,
                settings: settings,
                renameItem: { renameSidebarItem(at: $0.url, isDirectory: $0.isDirectory) },
                deleteItem: { deleteSidebarItem(at: $0.url) },
                revealItem: { SidebarFileActionPresenter.showInFinder($0.url) },
                openFileInNewTab: { url in openSidebarFile(url, intent: .newTab) },
                openFileInNewWindow: { url in openSidebarFile(url, intent: .newWindow) }
            )
                .environment(\.colorScheme, theme.usesDarkChrome ? .dark : .light)
                .modifier(SidebarToggleReplacement(
                    isShowingSidebar: isShowingOutline,
                    usesDarkChrome: theme.usesDarkChrome
                ))
                .navigationSplitViewColumnWidth(
                    min: OutlineSidebarView.minimumColumnWidth,
                    ideal: OutlineSidebarView.rememberedColumnWidth(),
                    max: OutlineSidebarView.maximumColumnWidth
                )
        } detail: {
            editorShell
                // Without an explicit width, NavigationSplitView applies its own default detail-column
                // minimum (~500pt, measured 2026-07-17), which — added to the sidebar column — forced
                // the whole window out to ~756pt whenever the sidebar opened on a small window. Our
                // content already carries its real minimum (EditorLayout.minimumContentWidth).
                .navigationSplitViewColumnWidth(
                    min: EditorLayout.minimumContentWidth,
                    ideal: 640,
                    max: .infinity
                )
        }
        .navigationSplitViewStyle(.balanced)
        // A single native SwiftUI alert (title + message + text field + buttons) — the
        // standard macOS confirmation look, no app icon. One `.alert` driven by one enum
        // state so rename and delete can never compete for the view's alert slot.
        .alert(sidebarDialogTitle, isPresented: sidebarDialogPresented, presenting: sidebarDialog) { dialog in
            switch dialog {
            case .rename(let request):
                TextField("Name", text: $renameText)
                Button(SidebarFileActionPresenter.cancelButtonTitle, role: .cancel) {
                    sidebarDialog = nil
                }
                Button(SidebarFileActionPresenter.renameButtonTitle) {
                    commitPendingRename(request)
                }
                .keyboardShortcut(.defaultAction)
            case .delete(let url):
                // Cancel is the Return default; deleting is deliberate and takes a click.
                Button(SidebarFileActionPresenter.cancelButtonTitle, role: .cancel) {
                    sidebarDialog = nil
                }
                .keyboardShortcut(.defaultAction)
                Button(SidebarFileActionPresenter.deleteButtonTitle, role: .destructive) {
                    performSidebarDelete(url)
                }
            }
        } message: { dialog in
            switch dialog {
            case .rename(let request):
                Text(request.isDirectory ? SidebarFileActionPresenter.renameFolderMessage : SidebarFileActionPresenter.renameFileMessage)
            case .delete:
                Text(SidebarFileActionPresenter.deleteMessage)
            }
        }
        // `WriteFailureAlert.title` is a `String`, which `.alert(_:isPresented:)` reads with its
        // verbatim overload — localize here, not by adding the key to the catalog.
        .modifier(WriteFailureAlert(title: String(localized: "Couldn\u{2019}t Export PDF"), fileName: $pdfExportErrorFileName))
        .modifier(WriteFailureAlert(title: String(localized: "Couldn\u{2019}t Export RTF"), fileName: $rtfExportErrorFileName))
        .modifier(WriteFailureAlert(title: String(localized: "Couldn\u{2019}t Export Plain Text"), fileName: $textExportErrorFileName))
        .modifier(WriteFailureAlert(title: String(localized: "Couldn\u{2019}t Export HTML"), fileName: $htmlExportErrorFileName))
        .modifier(WriteFailureAlert(title: String(localized: "Couldn\u{2019}t Save"), fileName: $markdownSaveErrorFileName))
        .alert(
            "File Already Open",
            isPresented: Binding(
                get: { saveAsConflictTabTitle != nil },
                set: { if !$0 { saveAsConflictTabTitle = nil } }
            ),
            presenting: saveAsConflictTabTitle
        ) { _ in
            Button("OK", role: .cancel) { saveAsConflictTabTitle = nil }
        } message: { tabTitle in
            Text("\u{201C}\(tabTitle)\u{201D} is open in another tab, so saving over it would discard that tab\u{2019}s contents. Close that tab first, or choose a different name.")
        }
        .alert(
            "Close Tab",
            isPresented: Binding(
                get: { tabCloseDialog != nil },
                set: { if !$0 { tabCloseDialog = nil } }
            ),
            presenting: tabCloseDialog
        ) { dialog in
            Button("Save", role: .none) {
                saveAndCloseTab(id: dialog.tabID)
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {
                tabCloseDialog = nil
            }
            Button("Don't Save", role: .destructive) {
                confirmCloseTab(id: dialog.tabID, owningWindow: dialog.owningWindow)
            }
        } message: { dialog in
            Text("Do you want to save changes to \u{201C}\(dialog.tabTitle)\u{201D} before closing?")
        }
        .alert(
            "Unsaved Changes",
            isPresented: Binding(
                get: { sidebarSwitchDialog != nil },
                set: { if !$0 { sidebarSwitchDialog = nil } }
            ),
            presenting: sidebarSwitchDialog
        ) { dialog in
            Button("Save", role: .none) {
                saveThenSwitch(to: dialog.url, whenOpenedHere: dialog.whenOpenedHere)
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {
                sidebarSwitchDialog = nil
            }
            Button("Don't Save", role: .destructive) {
                sidebarSwitchDialog = nil
                if replaceActiveTab(with: dialog.url) { dialog.whenOpenedHere() }
            }
        } message: { dialog in
            Text("Do you want to save changes to \u{201C}\(dialog.tabTitle)\u{201D} before opening \u{201C}\(dialog.url.lastPathComponent)\u{201D}?")
        }
        .environment(\.colorScheme, theme.usesDarkChrome ? .dark : .light)
        .preferredColorScheme(theme.usesDarkChrome ? .dark : .light)
        // The nav band must read as the SAME surface as the page — no darker strip, no shade
        // shift when tabs appear. Two pieces make that exact: the window's backgroundColor is
        // pinned to the theme page color (EditorWindowChrome.apply), and the toolbar MATERIAL
        // is hidden here so the band shows that backdrop directly instead of tinting it (the
        // dark material read visibly darker than the page on Quiet/Night; the light material
        // washed Paper's cream toward neutral). Visibility.hidden is spelled explicitly — the
        // bare `.hidden` overload is ambiguous against ShapeStyle and blows up type-checking.
        // Sonoma is the exception: its inspector separator continues through the titlebar and is
        // visible behind the translucent search field. While the inspector is open there, paint
        // this exact page color over the toolbar region so the separator ends at the content edge.
        // macOS 15+ keeps the pixel-verified transparent path. Do not reintroduce toolbar material:
        // with it, the band can never equal the page color in dark themes.
        .lineformToolbarBackground(
            pageBackground: theme.backgroundColor,
            inspectorIsPresented: isShowingReadingInspector
        )
        .background(WindowChromeReader(
            windowNumber: $windowNumber,
            usesDarkChrome: theme.usesDarkChrome,
            pageBackground: theme.backgroundColor
        ))
        .searchable(
            text: $searchQuery, tokens: $searchTags, suggestedTokens: $suggestedSearchTags,
            isPresented: $isSearchPresented, placement: .toolbar, prompt: "Search"
        ) { token in
            Text(verbatim: "#\(token.tag)")
        }
        .searchScopes($searchScope) {
            Text("This File").tag(EditorSearchScope.thisFile)
            Text("All Files").tag(EditorSearchScope.allFiles)
        }
        .searchFocusedCompat($isSearchFocused)
        .toolbar {
            ToolbarItem(placement: .principal) {
                EditorModePrincipalControl(
                    selection: $displayMode,
                    windowNumber: windowNumber,
                    usesDarkChrome: theme.usesDarkChrome,
                    reduceMotion: reduceMotion,
                    openReadingExperience: { setReadingInspectorVisible(true) }
                )
            }

            ToolbarItemGroup(placement: .primaryAction) {
                EditorReadingExperienceToolbarButton(windowNumber: windowNumber) {
                    ForEach(EditorToolbarAction.primaryActions(in: displayMode)) { action in
                        toolbarControl(for: action)
                    }
                    if aiConnection.isConnected {
                        aiToolbarControl
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showReadingExperience.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else {
                return
            }
            setReadingInspectorVisible(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.focusSearch.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else {
                return
            }
            isSearchPresented = true
            isSearchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showFindReplace.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else {
                return
            }
            // Replace needs the editor, which only exists in Write/Split; force Write so ⌥⌘F
            // always lands somewhere it can act (search likewise forces Write when it navigates
            // to a match, in refreshSearchMatches).
            if displayMode == .read {
                displayMode = .write
            }
            isShowingFindReplace = true
            isSearchPresented = true
            isSearchFocused = true
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showQuickOpen.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else {
                return
            }
            // First ⌘K of a session triggers the deferred iCloud scan — the same
            // user-gesture trigger the Files tab uses, so the iCloud-laziness
            // invariant (never scan at launch/construction) holds. Workspace was
            // already scanned at store init; refresh it here too so a session-old
            // tree gets one catch-up walk (background-scanning store, no hitch).
            if !fileBrowserStore.hasPerformedICloudScan {
                fileBrowserStore.reloadWorkspaceFolders()
                fileBrowserStore.refreshICloud()
                fileBrowserStore.refreshWorkspace()
            }
            quickOpenQuery = ""
            isShowingQuickOpen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.setDisplayMode.name)) { notification in
            guard
                notificationMatchesActiveWindow(notification),
                let rawValue = notificationPayloadValue(notification),
                let mode = EditorDisplayMode(rawValue: rawValue)
            else {
                return
            }
            displayMode = mode
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.convertTextFormat.name)) { notification in
            guard
                notificationMatchesActiveWindow(notification),
                let rawValue = notificationPayloadValue(notification),
                let format = LineformTextFormat(rawValue: rawValue)
            else {
                return
            }
            convertDocumentTextFormat(to: format, selectedRange: notificationPayloadSelectedRange(notification))
        }
        .onChange(of: displayMode) { _, mode in
            // AI actions, review and Mark live in Write; Read or Split ends them (undecided
            // changes rejected, i.e. the text left as it is).
            if mode != .write {
                // Read tears the Write text view down before this runs: accepted review
                // decisions then go into the document directly (one write, each edit reported to
                // History), never lost. Set only for this call — the closure captures the view.
                aiController.documentFallback = (
                    text: { document.text },
                    apply: { edits in
                        for edit in edits { historyController.noteUserEdit(edit.range, replacement: edit.replacement) }
                        document.text = AIActionController.applying(edits, to: document.text)
                    }
                )
                endAIForDocumentChange()
                aiController.documentFallback = nil
            }
            // History mode lives in Write; Read or Split leaves it.
            historyController.displayModeDidChange(to: mode)
            LineformDisplayModeMenuState.shared.setDisplayMode(mode)
            tabStore.updateActiveTabDisplayMode(mode)
            // Settle any pending debounced work so the outline/count are correct the
            // instant the user switches modes (rather than a debounce interval later).
            flushDerivedRefresh()
            // Remember the reading position across the switch: scroll the newly shown view to the
            // exact source line that was at the top of the outgoing view, so toggling Write/Read/
            // Split resumes where the reader was instead of jumping to the top. Tab switches clear
            // `activeOutlineSourceRange` first (resetTransientDocumentState) so a stale position is
            // never restored into a different document. Deferred one runloop tick: the incoming
            // view is created fresh by the mode switch and isn't sized yet this cycle, so a scroll
            // request applied now wouldn't stick — by the next tick it has a real viewport.
            if let target = activeOutlineSourceRange {
                DispatchQueue.main.async {
                    guard displayMode == mode else { return }
                    requestScrollToTop(target, in: mode)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.toggleOutline.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else {
                return
            }
            isShowingOutline.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showSettings.name)) { _ in
            presentAppModalInMainWindow(.settings)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showConnectAI.name)) { _ in
            presentAppModalInMainWindow(.connectAI)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.renameCurrentFile.name)) { notification in
            guard notificationMatchesActiveWindow(notification), let url = currentFileURL else {
                return
            }
            renameSidebarItem(at: url, isDirectory: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.deleteCurrentFile.name)) { notification in
            guard notificationMatchesActiveWindow(notification), let url = currentFileURL else {
                return
            }
            deleteSidebarItem(at: url)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.printDocument.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            printCurrentDocument()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.saveAsDocument.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            saveAsDocument()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.exportDocument.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            guard let raw = notificationPayloadValue(notification),
                  let value = Int(raw),
                  let format = ExportFormat(rawValue: value) else { return }
            exportDocument(format)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.newTab.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            createNewTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.openDocument.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            presentOpenDocumentsPanel()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.openFiles.name)) { notification in
            guard let payload = notification.object as? LineformAppNotification.OpenFilesPayload,
                  !payload.isHandled, payload.windowNumber == windowNumber else { return }
            payload.isHandled = true
            openFilesAsTabs(payload.urls)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.closeTab.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            requestCloseTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.selectNextTab.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            tabStore.selectNextTab()
            activateSelectedTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.selectPreviousTab.name)) { notification in
            guard notificationMatchesActiveWindow(notification) else { return }
            tabStore.selectPreviousTab()
            activateSelectedTab()
        }
        // Bundled as a modifier (same rationale as ReissueCrossFileSearchOnRootChange below):
        // four `.onReceive`s + one `.onChange` inline pushed this very large body expression's
        // type-checker over budget.
        .modifier(SpeechNotificationHandlers(
            windowNumber: windowNumber,
            speechController: speechController,
            isKeyWindow: { activeWindow?.isKeyWindow == true },
            startSpeaking: startSpeakingCurrentDocument,
            highlightsSpokenWord: readingProfileStore.activeProfile.wordHighlightEnabled,
            toggleWordHighlight: { readingProfileStore.update { $0.wordHighlightEnabled.toggle() } }
        ))
        .modifier(HistoryMenuHandlers(
            windowNumber: windowNumber,
            historyController: historyController,
            isKeyWindow: { activeWindow?.isKeyWindow == true },
            toggleHistory: toggleHistoryFromMenu,
            showHistory: { id in showHistory(focusing: id) }
        ))
        .modifier(PresentMenuHandlers(
            windowNumber: windowNumber,
            noteHasSlides: noteHasSlides,
            noteOffersMarkdown: noteOffersMarkdown,
            isKeyWindow: { activeWindow?.isKeyWindow == true },
            present: presentSlides,
            endPresentation: endPresentationOfThisWindow
        ))
        .modifier(AIActionModeHandlers(aiController: aiController, displayMode: $displayMode))
        .modifier(AskAIMenuHandlers(
            windowNumber: windowNumber,
            openDrawer: showAIDrawer,
            aiController: aiController,
            historyController: historyController,
            connectionStore: .shared,
            displayMode: displayMode,
            documentHasText: AskAICommand.hasText(document.text),
            isKeyWindow: { activeWindow?.isKeyWindow == true }
        ))
        .onChange(of: tabStore.selectedTabID) { _, newID in
            guard newID != nil else { return }
            activateSelectedTab()
            syncAIConversation()
        }
        // The AI drawer's observers, bundled as one modifier (same type-checker-budget rationale
        // as SpeechNotificationHandlers below: as four modifiers they tipped this body over
        // Xcode 26.6's budget on CI).
        .modifier(AIDrawerObservers(
            documentKeys: tabStore.tabs.map { "\($0.id)|\($0.document.id)" },
            aiState: aiController.state,
            isConnected: aiConnection.isConnected,
            syncConversation: { syncAIConversation() },
            aiActionStarted: {
                if !(isShowingReadingInspector && inspectorContent == .ai) { showAIDrawer() }
            },
            disconnected: {
                if inspectorContent == .ai, isShowingReadingInspector { isShowingReadingInspector = false }
            }
        ))
        // Both chrome-rebuild appearance re-asserts bundled as a modifier (same
        // type-checker-budget rationale as SpeechNotificationHandlers below).
        .modifier(ReassertWindowChromeOnHierarchyRebuild(
            isShowingOutline: isShowingOutline,
            shouldShowTabBar: tabStore.shouldShowTabBar,
            apply: {
                EditorWindowChrome.apply(
                    to: activeWindow,
                    usesDarkChrome: currentTheme.usesDarkChrome,
                    pageBackground: currentTheme.backgroundColor
                )
            }
        ))
        .onChange(of: currentFileURL) { _, newValue in
            // Keep the File-menu Rename…/Delete… enabled state tracking the key window.
            if activeWindow?.isKeyWindow == true {
                LineformCurrentFileMenuState.shared.setCurrentFileURL(newValue)
            }
            // URL changes during tab activation and a cancelled native Save panel are not
            // evidence that the selected tab was saved at that URL. The initial external-open
            // URL is captured once in registerReloadWatcher; successful saves retarget their
            // specific tab in their NSDocument completion callback.
            defaultMarkdownApp.recordMarkdownUse(fileURL: newValue)
            // The open document got, changed or lost its file: Spotlight's notes may have too.
            MacSpotlightIndex.shared.scheduleRefresh()
            // A window opened by Finder/CLI/App Intents for a file another window already holds
            // hands it back and closes, instead of becoming a second live copy that autosaves over
            // it. File > Open is intercepted before window creation and routes straight to tabs.
            // This edge still carries the URL for external opens — onAppear runs before it is known.
            handOffToExistingWindowIfDuplicate()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            guard (notification.object as? NSWindow)?.windowNumber == windowNumber else {
                return
            }
            LineformCurrentFileMenuState.shared.setCurrentFileURL(currentFileURL)
            LineformSpeechMenuState.shared.setState(speechController.state)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Finder or another editor can change the default while Lineform is inactive.
            // Re-query Launch Services on return; this is metadata-only and never scans files.
            defaultMarkdownApp.refresh()
            appReviewPromptStore.reconsiderPresentation()
            // A permanently deleted file reports no move, and AppKit answers an open of a new file at
            // that path with this existing document. Reconcile with disk on return so the window
            // shows the new file. Stat-only when nothing changed; unsaved edits are never replaced.
            reloadController.fileDidChange()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            guard let closingWindow = notification.object as? NSWindow else {
                return
            }
            // Compared against the store's own number, ahead of the view's guard: a hierarchy
            // rebuild can clear the view's `windowNumber`, and a missed retirement leaves this dead
            // window able to claim a file that is opened later.
            tabStore.retireIfOwned(byWindowNumber: closingWindow.windowNumber)
            guard closingWindow.windowNumber == windowNumber else {
                return
            }
            // Audio must never outlive the window it was started from.
            speechController.stop()
            // Nor a request or a review (its accepted changes are kept and recorded).
            endAIForDocumentChange()
            guard closingWindow.isKeyWindow || LineformCurrentFileMenuState.shared.currentFileURL == currentFileURL else {
                return
            }
            // Without this, closing the last window leaves File > Rename.../Delete...
            // enabled against a dead URL (a no-op menu command). Guarded so a background
            // window closing can't wipe the key window's state; if another window becomes
            // key next, its didBecomeKey update immediately repopulates it.
            LineformCurrentFileMenuState.shared.setCurrentFileURL(nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.sidebarItemRenamed.name)) { notification in
            guard let payload = notification.object as? LineformAppNotification.RenamePayload else {
                return
            }
            // Retarget ALL tabs that point to the moved file or any descendant of a moved folder,
            // so switching tabs later does not try to autosave to a stale path.
            //
            // UNCONDITIONAL, and before the window guard below: this is a TAB-level operation, and
            // gating it on the ACTIVE file being affected meant a file open only in a BACKGROUND
            // tab was never retargeted. Switching to that tab later pointed the window's NSDocument
            // at a path that no longer exists — exactly what the comment above promises it prevents.
            tabStore.retargetFileURL(from: payload.from, to: payload.to, isDirectory: payload.isDirectory)
            // History follows the file — and for a folder, every stored file under it, open or
            // not. Unconditional: the store retarget is idempotent, so every window running this
            // is harmless.
            if payload.isDirectory {
                historyController.directoryMoved(from: payload.from, to: payload.to)
                MacChangeMarks.records.lastSeen.movedDirectory(from: payload.from, to: payload.to)
            } else {
                historyController.fileMoved(from: payload.from, to: payload.to)
                MacChangeMarks.records.lastSeen.moved(from: payload.from, to: payload.to)
            }

            guard
                let newURL = payload.rebased(currentFileURL),
                let backingDocument = activeWindow?.windowController?.document as? NSDocument
            else {
                return
            }
            // This window's active document follows the rename so the title bar, autosave
            // target, selection highlight, and reload watcher all track the new location.
            // The reload watcher is re-pointed with noteMoved — NOT registerReloadWatcher/register,
            // whose new-URL path resets the synced baseline to the live text and would bless
            // unsaved edits as synced (letting a later external write clobber them).
            reloadController.discardPendingSourceWriteConfirmation()
            backingDocument.fileURL = newURL
            backingDocument.fileModificationDate = LineformDocument.modificationDate(at: newURL)
            activeWindow?.representedURL = newURL
            activeWindow?.setTitleWithRepresentedFilename(newURL.path)
            reloadController.noteMoved(to: newURL)
            currentFileURL = newURL
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.sidebarFileDeleted.name)) { notification in
            guard let deletedURL = notification.object as? URL else {
                return
            }
            // Clear the file URL for ALL tabs that pointed at this deleted file, so they become
            // untitled-with-content and the next save prompts for a location.
            //
            // UNCONDITIONAL, for the same reason as the rename above: a file trashed while it sits
            // in a BACKGROUND tab was left pointing into the Trash, and activating that tab later
            // repointed the window's NSDocument there — where the next autosave writes the file
            // back out, which is the resurrection this app deliberately avoids.
            tabStore.markFileDeleted(deletedURL)

            guard
                currentFileURL?.standardizedFileURL == deletedURL.standardizedFileURL,
                let backingDocument = activeWindow?.windowController?.document as? NSDocument
            else {
                return
            }
            // The file is in the Trash; keep the text in the window as unsaved content.
            backingDocument.fileURL = nil
            backingDocument.updateChangeCount(.changeDone)
            activeWindow?.representedURL = nil
            backingDocument.windowControllers.first?.synchronizeWindowTitleWithDocumentName()
            registerReloadWatcher()
        }
        .onAppear {
            fileBrowserStore.openFileURLs = { [tabStore] in tabStore.tabs.compactMap(\.fileURL) }
            reloadController.onConfirmedSourceWrite = {
                appReviewPromptStore.recordSuccessfulWrite()
                // The write is on disk now: record it again with the file's final size and date.
                MacChangeMarks.noteWrite(reloadController.lastSyncedText, to: reloadWatcherURL)
            }
            reloadController.onExternalMove = { from, to in
                tabStore.retargetFileURL(from: from, to: to, isDirectory: false)
                historyController.fileMoved(from: from, to: to)
                // The last-seen record follows a Finder move (so the file keeps no dot).
                MacChangeMarks.records.lastSeen.moved(from: from, to: to)
                currentFileURL = to
            }
            LineformTextFormatMenuState.shared.setTextFormat(document.textFormat)
            LineformDisplayModeMenuState.shared.setDisplayMode(displayMode)
            documentStatistics = DocumentStatistics(text: document.text)
            outlineItems = MarkdownOutlineParser().items(in: document.text)
            noteHasSlides = MarkdownSlides.isPresentable(document.text)
            noteOffersMarkdown = Self.offersConvertToMarkdown(document.text)
            // Registration fallback: covers a view recreated with windowNumber already set
            // (no nil→value transition) — e.g. the detail hierarchy rebuild that fires when
            // tabStore.shouldShowTabBar toggles (see the onChange below) tears down and
            // recreates this view's host, running onDisappear (which restores the window's
            // original delegate) without a matching windowNumber change to re-trigger the
            // onChange install below. Idempotent with the windowNumber onChange below.
            tabStore.windowNumber = windowNumber
            installNoteIntentBridge()
            registerReloadWatcher()
            installWindowCloseControllerIfNeeded()
            // Refresh BEFORE recording this window's URL: the first real Markdown use only makes
            // the NEXT launch eligible, so the suggestion never appears midway through session one.
            defaultMarkdownApp.refresh()
            defaultMarkdownApp.recordMarkdownUse(fileURL: currentFileURL)
        }
        .onChange(of: document.textFormat) { _, newValue in
            // SwiftUI may deliver an outgoing binding's change after a tab switch. Never let
            // that stale callback mutate menu/store state for the newly selected document.
            guard tabStore.selectedTab?.document.id == document.id else { return }
            LineformTextFormatMenuState.shared.setTextFormat(newValue)
            // The tab snapshot is otherwise only refreshed by the `document.text` observer below,
            // so a conversion that changes the FORMAT without changing the text — Convert to Plain
            // Text on a document that holds no markup — left the tab remembering the old format.
            // Switching away and back then restored the wrong one.
            tabStore.updateActiveTab(document: document)
        }
        .onChange(of: document.text) { _, newValue in
            // A delayed notification from the outgoing tab must not overwrite the incoming
            // tab's reload baseline, dirty state, derived UI, or document snapshot.
            guard tabStore.selectedTab?.document.id == document.id else { return }
            // Instant, cheap, must stay accurate on every keystroke: external-reload text
            // tracking and the dirty/unsaved flag. (The latter is load-bearing for autosave
            // and for future Read-mode checkbox edits — never debounce it.)
            reloadController.currentText = newValue
            // An edit means the next write is an autosave of this change, not the
            // earlier ⌘S/Save As — so a still-pending manual intent no longer applies.
            documentSaveStatus.noteUserEdit()
            tabStore.updateActiveTab(document: document)
            // A FileDocument binding marks its backing NSDocument edited as text changes.
            // That is correct for a real file (and enables native autosave), but an untitled tab
            // has no user-chosen destination. Leaving the change count set makes AppKit start an
            // automatic save and present a save panel while the writer is merely typing. Keep
            // untitled work in memory; WindowCloseController uses DocumentTab.hasUnsavedWork to
            // provide the user-initiated close/save prompt instead.
            clearUntitledAutosaveStateIfNeeded()
            // Heavy full-document work (count/outline/search) is coalesced to run once
            // after a brief typing pause instead of on every keystroke.
            scheduleDerivedRefresh(for: newValue)
        }
        .onChange(of: windowNumber) { _, newValue in
            // The store can't discover its own window; the view is what learns it. Needed so
            // app-wide open dedupe (EditorTabStore.locate) can bring the owning window forward.
            tabStore.windowNumber = newValue
            registerReloadWatcher()
            installWindowCloseControllerIfNeeded()
        }
        .onChange(of: reloadController.lastReload) { _, result in
            guard let result else { return }
            applyReload(result)
        }
        .onChange(of: documentSaveStatus.savedAt(for: document.id)) { _, _ in
            // A first save on an untitled doc (or any save) can create/replace the file URL;
            // re-point the watcher and refresh the synced baseline with the saved text.
            noteSavedToReloadWatcher()
            // Typing inside a passage edits its current version: store it with the file. Not
            // mid-Writing-Tools: the binding lags the text view then, and History would search
            // for its passages in stale text.
            if !reloadController.isWritingToolsSessionActive {
                historyController.documentSaved(text: document.text)
            }
            // Guarantee the displayed count/outline match the just-saved file rather than
            // lagging by a debounce interval.
            flushDerivedRefresh()
        }
        .onChange(of: documentSaveStatus.lastSaveEvent) { _, event in
            // Flash a green save confirmation only for this document's real writes.
            guard let event, event.documentID == document.id else { return }
            flashStatus(event.kind == .manual ? .saved : .autosaved)
        }
        .task(id: appReviewPromptStore.activityRevision) {
            await requestAppReviewAfterQuietPeriod()
        }
        .onDisappear {
            // Not `close`: a hierarchy rebuild also runs onDisappear/onAppear on a live window.
            historyController.documentSaved(text: document.text)
            reloadController.onConfirmedSourceWrite = nil
            reloadController.onExternalMove = nil
            reloadController.stop()
            // Drop any pending derived-refresh work for a window that's going away.
            pendingDerivedRefresh?.cancel()
            // Restore the original window delegate if our intercept is still installed.
            if let controller = windowCloseController, controller.window?.delegate === controller {
                controller.window?.delegate = controller.originalDelegate
            }
            windowCloseController = nil
        }
        // One modifier for the search field's observers: as separate modifiers they tipped
        // GitHub's Xcode 26.6 over its type-checking budget for this body (2026-12-27).
        .modifier(SearchFieldObservers(
            query: searchQuery, tags: searchTags, tagCounts: tagIndex.counts,
            scope: searchScope, isFocused: isSearchFocused,
            onQuery: handleSearchQueryChange, onTags: handleSearchTagsChange,
            onTagCounts: handleTagCountsChange, onScope: handleSearchScopeChange,
            onFocus: handleSearchFocusChange
        ))
        // When the deferred Workspace/iCloud scans land, the roots republish. If the user is
        // in All Files with a live query, re-issue the cross-file search so first-ever All
        // Files results are not stale against the pre-scan (empty) snapshot. The model is
        // debounced + latest-wins, so a burst of republishes collapses to one fresh scan.
        // Bundled in a ViewModifier so this large body expression gains only one modifier
        // (the two observers were tipping the type-checker's budget over).
        .modifier(ReissueCrossFileSearchOnRootChange(
            iCloudRoot: fileBrowserStore.iCloudRoot,
            workspaceRoots: fileBrowserStore.workspaceRoots,
            action: reissueCrossFileSearchIfActive
        ))
        .modifier(ReleaseWorkspaceScopesOnTabChange(
            tabFileURLs: tabStore.tabs.map(\.fileURL),
            release: { fileBrowserStore.releaseUnusedWorkspaceScopes() }
        ))
        .onSubmit(of: .search) {
            handleSearchSubmit()
        }
    }

    /// The words typed after the tokens, less a `#tag` being typed while it names a tag (it is
    /// picking one); `#define` or `issue #12` with no such tag is searched as typed.
    private var searchWords: String {
        guard let fragment = Self.typedTagFragment(in: searchQuery), !suggestedSearchTags.isEmpty else { return searchQuery }
        return String(searchQuery.dropLast(fragment.count + 1))
    }

    /// The `#frag` at the end of `query` (without the `#`), when the last word is one.
    static func typedTagFragment(in query: String) -> String? {
        let lastWord = query.split(whereSeparator: { $0 == " " || $0 == "\u{3000}" }).last.map(String.init) ?? ""
        guard query.last != " ", lastWord.hasPrefix("#"), !lastWord.hasPrefix("\\#") else { return nil }
        return String(lastWord.dropFirst())
    }

    /// Typing `#` offers the notes' tags, most used first, narrowed by what follows it.
    private func refreshSuggestedSearchTags() {
        guard let fragment = Self.typedTagFragment(in: searchQuery) else {
            if !suggestedSearchTags.isEmpty { suggestedSearchTags = [] }
            return
        }
        if tagIndex.counts.isEmpty, !tagIndex.isLoading { refreshTagIndex(scanning: true) }
        let key = MarkdownTags.key(fragment)
        let chosen = Set(searchTags.map(\.id))
        suggestedSearchTags = tagIndex.counts
            .filter { !chosen.contains($0.id) && (key.isEmpty || $0.id.hasPrefix(key)) }
            .prefix(8)
            .map { EditorSearchTag(tag: $0.tag) }
    }

    /// Counts every note's tags off the main thread (only changed files are read again). The
    /// first time, the folders are scanned as for All Files: typing `#` is a search gesture.
    private func refreshTagIndex(scanning: Bool = false) {
        if scanning, !fileBrowserStore.hasPerformedICloudScan {
            fileBrowserStore.reloadWorkspaceFolders()
            fileBrowserStore.refreshICloud()
            fileBrowserStore.refreshWorkspace()
        }
        _ = tagIndex.refresh(entries: QuickOpenIndex.flatten(roots: fileBrowserStore.searchableRoots))
    }

    /// A tag became a token (picked from `#`'s list) or one was removed: the `#frag` typed to
    /// pick it goes, and the search moves to All Files, the only place tags filter.
    private func handleSearchTagsChange() {
        if let fragment = Self.typedTagFragment(in: searchQuery), !searchTags.isEmpty {
            searchQuery = String(searchQuery.dropLast(fragment.count + 1))
        }
        suggestedSearchTags = []
        guard !searchTags.isEmpty || searchScope == .allFiles else { return }
        if searchScope != .allFiles {
            searchScope = .allFiles   // handleSearchScopeChange runs the search
        } else {
            updateCrossFileSearch()
        }
    }

    /// The tag counts landed (they are read off the main thread after the first `#`): offer them
    /// now, not at the next key, and search again if the `#word` turned out to name a tag or not.
    private func handleTagCountsChange() {
        guard Self.typedTagFragment(in: searchQuery) != nil else { return }
        let before = searchWords
        refreshSuggestedSearchTags()
        if searchScope == .allFiles, searchWords != before { updateCrossFileSearch() }
    }

    private func handleSearchQueryChange() {
        refreshSuggestedSearchTags()
        replacementInsertions = []
        if searchScope == .allFiles {
            updateCrossFileSearch()
        } else {
            refreshSearchMatches(selectFirstWhenNeeded: true, navigatesToActiveMatch: true)
        }
    }

    private func handleSearchScopeChange(_ newScope: EditorSearchScope) {
        switch newScope {
        case .allFiles:
            // Entering All Files: stop the in-file highlight machinery and, first time
            // in this window session, trigger the deferred scans — the same explicit
            // user-gesture trigger ⌘K uses, so the iCloud-laziness invariant holds.
            searchMatches = []
            activeSearchIndex = nil
            replacementInsertions = []
            if !fileBrowserStore.hasPerformedICloudScan {
                fileBrowserStore.reloadWorkspaceFolders()
                fileBrowserStore.refreshICloud()
                fileBrowserStore.refreshWorkspace()
            }
            updateCrossFileSearch()
        case .thisFile:
            // Tags filter notes, never this file's words: back in This File they go.
            if !searchTags.isEmpty { searchTags = [] }
            crossFileSearchModel.reset()
            refreshSearchMatches(selectFirstWhenNeeded: true, navigatesToActiveMatch: false)
        }
    }

    /// The full-bleed All Files results page must never outlive the search session it belongs
    /// to. The system search scope bar is only shown while `.searchable` is active/focused; if
    /// the user clears the query and defocuses the search field without explicitly navigating
    /// back to This File, the scope bar disappears but the page would otherwise stay stranded
    /// over the document with no visible search UI (final-review finding; spec "Backing out"
    /// clause — no search residue after dismissing search). A non-empty query keeps the page up,
    /// since the field still shows the query and search is still considered active in that case.
    private func handleSearchFocusChange(_ focused: Bool) {
        if focused { refreshTagIndex() }
        guard !focused, !isShowingFindReplace else { return }
        guard searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, searchTags.isEmpty else { return }
        // An empty search that loses focus is over, in either scope: leave search entirely so
        // the scope bar doesn't linger with nothing to search for.
        clearAllSearchState()
    }

    private func handleSearchSubmit() {
        guard searchScope == .thisFile else { return }
        advanceToNextSearchMatch()
    }

    private var outlineVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { isShowingOutline ? .all : .detailOnly },
            set: { visibility in
                isShowingOutline = visibility != .detailOnly
            }
        )
    }

    private var editorShell: some View {
        let theme = currentTheme

        // The tab bar lives INSIDE the view the inspector attaches to, so the Reading drawer
        // presents as a full-height trailing column beside (tab bar + editor) — rising up under
        // the toolbar/search exactly like the no-tab case, with the tab strip ending at the
        // drawer's edge. When the tab bar instead sat ABOVE the inspector's anchor (the old
        // structure), the drawer was pushed below the tab strip and drew its own rounded
        // corner + hairline (a floating panel with "a line around it"), while the toolbar's
        // native inspector section still tinted the area behind the search field — leaving a
        // hard-edged dark patch up there aligned with nothing beneath it.
        // The modal layers (Settings, ⌘K) live INSIDE the inspector's anchor, so their
        // GeometryReader spans only the page column — the card centers between the sidebar
        // edge and the drawer edge, exactly as it already centers beside the sidebar. As
        // ZStack siblings OUTSIDE the inspector they spanned the full detail width, so an
        // open Reading drawer visibly pushed the "centered" card off the page's midline.
        return ZStack {
            VStack(spacing: 0) {
                if tabStore.shouldShowTabBar {
                    TabBarView(
                        tabStore: tabStore,
                        documentSaveStatus: documentSaveStatus,
                        usesDarkChrome: theme.usesDarkChrome,
                        pageBackground: theme.backgroundColor,
                        onSelectTab: switchToTab,
                        onCloseTab: requestCloseTab
                    )
                }
                editorPrimaryShell
            }

            // Settings uses the shared Muse modal language: scrim + centered light
            // card + Esc/outside-click dismissal.
            if presentedAppModal == .settings {
                museModalLayer(scrimZIndex: 3, modalZIndex: 4, onDismiss: { presentedAppModal = nil }) { geometry in
                    SettingsModal(
                        settings: settings,
                        usesDarkChrome: theme.usesDarkChrome,
                        availableWidth: geometry.size.width,
                        availableHeight: geometry.size.height
                    ) {
                        presentedAppModal = nil
                    }
                }
            }

            // Connect Your AI: the same Muse modal language and presentation as Settings.
            if presentedAppModal == .connectAI {
                museModalLayer(scrimZIndex: 3, modalZIndex: 4, onDismiss: { presentedAppModal = nil }) { geometry in
                    ConnectAIView(
                        store: .shared,
                        usesDarkChrome: theme.usesDarkChrome,
                        availableSize: geometry.size
                    ) {
                        presentedAppModal = nil
                    }
                }
            }

            // An announcement: the same Muse modal, only while nothing else holds the window
            // (owner review B, 2026-11-27; the iPhone's announcement sheet is the model).
            // It also waits a day after What's New or the review sheet (`PromptSpacing`).
            if let announcement = announcementStore.visible,
               presentedAppModal == nil, !isShowingQuickOpen, !defaultMarkdownApp.isPromptVisible,
               PromptSpacing.allowsAnnouncement(id: announcement.id) {
                museModalLayer(scrimZIndex: 3, modalZIndex: 4, onDismiss: { announcementStore.dismiss(announcement) }) { geometry in
                    AnnouncementModal(
                        announcement: announcement,
                        usesDarkChrome: theme.usesDarkChrome,
                        availableWidth: geometry.size.width,
                        availableHeight: geometry.size.height,
                        onAction: { announcementStore.performAction(for: announcement) },
                        onDismiss: { announcementStore.dismiss(announcement) }
                    )
                    .onAppear { PromptSpacing.noteAnnouncementShown(id: announcement.id) }
                }
            }

            // Quick open (⌘K) uses the same shared Muse modal language as Settings:
            // scrim + centered card + Esc/outside-click dismissal.
            if isShowingQuickOpen {
                museModalLayer(scrimZIndex: 5, modalZIndex: 6, onDismiss: { dismissQuickOpen() }) { geometry in
                    QuickOpenPalette(
                        entries: QuickOpenIndex.flatten(roots: fileBrowserStore.searchableRoots),
                        query: $quickOpenQuery,
                        usesDarkChrome: theme.usesDarkChrome,
                        availableWidth: geometry.size.width,
                        onOpen: { entry in
                            openSidebarFile(entry.url)
                            dismissQuickOpen()
                        },
                        onDismiss: { dismissQuickOpen() }
                    )
                }
            }
        }
        // NOTE: no SwiftUI background on the anchor can theme the nav band. Without tabs the
        // nav color comes from AppKit extending the detail's root SCROLL VIEW under the
        // titlebar; with the tab strip as the topmost view that extension stops, and a
        // `.background(color)` — with or without .ignoresSafeArea(.top) — never reaches
        // the titlebar region from inside the inspector container (both pixel-verified
        // 2026-07-18). The themed band with tabs comes from the WINDOW's backgroundColor,
        // set to the theme page color in EditorWindowChrome.apply.
        .inspector(isPresented: $isShowingReadingInspector) {
            Group {
                switch inspectorContent {
                case .readingExperience:
                    ReadingExperienceInspector(
                        store: readingProfileStore,
                        settings: settings,
                        systemAppearance: systemAppearance,
                        usesDarkChrome: theme.usesDarkChrome,
                        pageBackground: theme.backgroundColor,
                        onClose: { setReadingInspectorVisible(false) }
                    )
                case .ai:
                    AIDrawerView(
                        conversation: activeConversation,
                        theme: theme,
                        pageBackground: Color(nsColor: theme.backgroundColor),
                        changeMarks: changeMarksStore.marks(for: document.id),
                        editor: aiController.editor as? LineformTextView,
                        onClose: { setReadingInspectorVisible(false) }
                    )
                }
            }
                .inspectorColumnWidth(
                    min: EditorAuxiliaryPresentation.readingExperience.minimumWidth ?? 280,
                    ideal: EditorAuxiliaryPresentation.readingExperience.idealWidth ?? 320,
                    max: EditorAuxiliaryPresentation.readingExperience.maximumWidth ?? 380
                )
                .id(theme.usesDarkChrome)
                .accessibilityLabel(inspectorContent == .ai
                    ? AIConversationPresentation.conversationLabel
                    : EditorAuxiliaryPresentation.readingExperience.accessibilityLabel)
        }
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: SettingsModal.animationDuration), reduceMotion: reduceMotion),
            value: presentedAppModal
        )
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: SettingsModal.animationDuration), reduceMotion: reduceMotion),
            value: isShowingQuickOpen
        )
    }

    /// Present in the MAIN window, not via key-window payload matching: still works when a
    /// panel (About, open/save) is key, and can never match several windows at once the way a
    /// nil window number could.
    private func presentAppModalInMainWindow(_ modal: EditorAppModal) {
        guard activeWindow?.isMainWindow == true else {
            return
        }
        presentedAppModal = modal
    }

    /// The shared presentation for a Muse-style modal (Info, Settings): a tap-to-dismiss
    /// scrim beneath a centered card that fades and slides up on entry. Callers supply the
    /// card via `modal`, sized against the window's `GeometryProxy`, plus the z-indices that
    /// stack scrim below card (and one modal above another when both can appear).
    @ViewBuilder
    private func museModalLayer<Modal: View>(
        scrimZIndex: Double,
        modalZIndex: Double,
        onDismiss: @escaping () -> Void,
        @ViewBuilder modal: @escaping (GeometryProxy) -> Modal
    ) -> some View {
        MuseModalScrim(
            usesDarkChrome: currentTheme.usesDarkChrome,
            themeID: currentTheme.chromeTintID,
            dismiss: onDismiss
        )
            .zIndex(scrimZIndex)
            .transaction { transaction in
                transaction.animation = nil
            }

        GeometryReader { geometry in
            modal(geometry)
                .transition(
                    .asymmetric(
                        insertion: EditorMotionPolicy.fadeAndMoveTransition(
                            y: MuseModalChrome.entranceYOffset,
                            reduceMotion: reduceMotion
                        ),
                        removal: EditorMotionPolicy.fadeAndMoveTransition(
                            y: MuseModalChrome.entranceYOffset / 2,
                            reduceMotion: reduceMotion
                        )
                    )
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                // Keep the arrow cursor over the card too (the editor I-beam otherwise lingers).
                .modalArrowCursor()
        }
        .zIndex(modalZIndex)
    }

    private var editorPrimaryShell: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                editorContent
                    .frame(minWidth: EditorLayout.minimumContentWidth, minHeight: EditorLayout.minimumContentHeight)
                    // The default-app card hangs off the CONTENT, not the outer ZStack, so
                    // it can never overlap the status bar below it. Still an overlay rather
                    // than a laid-out row, so the top edge of the shell — what the
                    // translucent toolbar samples — is unchanged whether it is up or not.
                    // (Announcements are a centred modal now: see `AnnouncementModal`.)
                    .overlay(alignment: .bottomTrailing) {
                        if defaultMarkdownApp.isPromptVisible {
                            DefaultMarkdownAppCard(
                                status: defaultMarkdownApp.status,
                                usesDarkChrome: currentTheme.usesDarkChrome,
                                onMakeDefault: {
                                    Task { await defaultMarkdownApp.makeLineformDefault() }
                                },
                                onNotNow: { defaultMarkdownApp.dismissPrompt() }
                            )
                            .padding(DefaultMarkdownAppCard.edgeInset)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .opacity.combined(with: .offset(y: 8))
                            )
                        }
                    }

                if EditorStatusBar.isVisible(in: displayMode) {
                    EditorStatusBar(
                        lastSavedDisplay: lastSavedDisplay,
                        statisticsText: statisticsText,
                        statusAccessibilityLabel: statusAccessibilityLabel,
                        indicator: statusIndicator
                    )
                }
            }

            // Find & Replace floats OVER the page as a small panel (Safari-⌘F style). It is
            // deliberately an overlay, NOT a row in the VStack: a full-width strip at the top of
            // the layout becomes what the translucent toolbar samples for its own color, so a
            // laid-out bar visibly recolored the navigation whenever it opened. An overlay leaves
            // the view hierarchy at the top edge identical to when the bar is closed — the header
            // cannot change.
            if isShowingFindReplace && displayMode != .read {
                findReplaceBar
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 10)
                    .padding(.trailing, 14)
            }

            // All Files search results: a transient READ-ONLY page over the content area
            // (spec: never a floating card, never a laid-out top strip — as a full-bleed
            // opaque layer inside the existing ZStack it leaves the top-edge hierarchy
            // unchanged, so the translucent toolbar's sampled color cannot shift).
            if searchScope == .allFiles {
                CrossFileSearchResultsView(
                    query: searchWords,
                    tags: searchTags.map(\.tag),
                    taggedCount: crossFileSearchModel.taggedCount,
                    results: crossFileSearchModel.results,
                    isSearching: crossFileSearchModel.isSearching,
                    theme: currentTheme,
                    onOpen: { result in
                        // Only wipe THIS window's results when the document actually landed here.
                        // If it was revealed in another window, the user is still looking at this
                        // results list and will want to click a second hit.
                        openSidebarFile(result.url, whenOpenedHere: clearAllSearchState)
                    },
                    onDismiss: { clearAllSearchState() }
                )
            }
        }
        .background(Color(nsColor: currentTheme.backgroundColor))
        .animation(
            EditorMotionPolicy.animation(
                .easeOut(duration: 0.24),
                reduceMotion: reduceMotion
            ),
            value: displayMode
        )
        .animation(
            EditorMotionPolicy.animation(
                .easeOut(duration: 0.24),
                reduceMotion: reduceMotion
            ),
            value: announcementStore.visible
        )
        .animation(
            EditorMotionPolicy.animation(
                .easeOut(duration: 0.24),
                reduceMotion: reduceMotion
            ),
            value: defaultMarkdownApp.isPromptVisible
        )
    }

    private var currentTheme: Theme {
        Theme.theme(for: displayProfile)
    }

    /// What the editor and preview draw with: the stored profile, with Automatic Dark Mode
    /// applied. Export and print use `readingProfileStore.activeProfile` directly — a PDF
    /// should not come out dark because the Mac happened to be in Dark Mode.
    private var displayProfile: ReadingProfile {
        readingProfileStore.activeProfile.displayProfile(
            automaticDarkMode: settings.automaticDarkMode,
            systemIsDark: systemAppearance.isDark,
            increaseContrast: IncreaseContrast.isEffective(
                setting: settings.increaseContrast,
                system: systemAppearance.increasesContrast
            )
        )
    }

    /// Toggle a Read-mode task checkbox as a normal document edit: swap `[ ]`↔`[x]` at the clicked
    /// marker's source range. Because it mutates `document.text` through the binding like any edit,
    /// dirty-tracking, autosave, and undo (single ⌘Z) all apply. A stale range (the text changed
    /// out from under the render) yields nil and is ignored.
    private func toggleCheckbox(at range: NSRange) {
        guard let newText = CheckboxToggle.toggledText(in: document.text, at: range) else { return }
        aiController.abandon()
        noteBindingWriteForChangeMarks(from: document.text, to: newText)
        document.text = newText
        // Written through the binding, not the text view: History re-finds its passages.
        historyController.noteWholeTextReplacement()
    }

    /// Reconnect a broken/unresolved image placeholder: present an image-restricted `NSOpenPanel`,
    /// compute the new link (relative to the document's folder when the picked file is under it,
    /// otherwise absolute), and rewrite `![alt](old)` -> `![alt](new)` at the clicked source range.
    /// Because it mutates `document.text` through the binding like any edit, dirty-tracking,
    /// autosave, and undo (single ⌘Z) all apply. A stale range (the text changed out from under the
    /// render) is a no-op. The `NSOpenPanel` grant gives the app a security scope for the picked
    /// file, so the very next re-render resolves and loads it — no network access.
    private func reconnectImage(at range: NSRange) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .gif, .heic, .tiff, .bmp, .image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let picked = panel.url else { return }
        let dir = currentFileURL?.deletingLastPathComponent()
        let newPath = ImageLinkRewrite.linkPath(for: picked, documentDirectory: dir)
        guard let newText = ImageLinkRewrite.rewritten(in: document.text, at: range, newPath: newPath) else { return }
        aiController.abandon()
        noteBindingWriteForChangeMarks(from: document.text, to: newText)
        document.text = newText
        historyController.noteWholeTextReplacement()
    }

    // The Find & Replace panel. The FIND term stays in the existing native toolbar search
    // field (`searchQuery`); this adds only the replacement field + actions beside it, so the
    // settled search UX is untouched. Rendered as a compact FLOATING card over the page (see the
    // overlay comment in editorPrimaryShell — never a laid-out top strip, which recolors the
    // toolbar). The card is the app's theme-independent light chrome (same family as the Muse
    // modals), so it looks identical on every page and its controls are always legible.
    private var findReplaceBar: some View {
        HStack(spacing: 8) {
            TextField("Replace", text: $replaceText)
                .textFieldStyle(.roundedBorder)
                // Compressible so the card fits a narrow editor pane (minimum content width is
                // 300pt): the field shrinks before the card can overflow and clip off-screen.
                .frame(minWidth: 80, idealWidth: 190, maxWidth: 190)
                .focused($isReplaceFocused)
                .onSubmit { replaceCurrentMatch() }
                .accessibilityLabel("Replacement text")

            Button("Replace") { replaceCurrentMatch() }
                .disabled(activeSearchRange == nil)
                .accessibilityLabel("Replace")

            Button("Replace All") { replaceAllMatches() }
                .disabled(searchMatches.isEmpty)
                .accessibilityLabel("Replace all")

            if let countLabel = replaceMatchCountLabel {
                Text(countLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // First to give way when the card is squeezed in a narrow window.
                    .layoutPriority(-1)
            }

            Button {
                dismissFindReplace()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Close find and replace")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        // Two fixed card variants (user-requested): a light card for the light themes and a
        // darker card for the dark-chrome themes (Quiet/Night) so the panel isn't a bright block
        // on a dark page. Keyed on usesDarkChrome — two variants, not per-theme tinting — and the
        // controls are pinned to the matching appearance so field borders/labels always read.
        // Floating overlay, so neither variant can affect the toolbar (see editorPrimaryShell).
        .environment(\.colorScheme, currentTheme.usesDarkChrome ? .dark : .light)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    currentTheme.usesDarkChrome
                        ? Color(white: 0.15)
                        : Color(white: MuseModalChrome.backgroundWhiteComponent)
                )
                .shadow(color: .black.opacity(0.28), radius: 10, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    currentTheme.usesDarkChrome
                        ? Color.white.opacity(0.14)
                        : Color.black.opacity(0.10)
                )
        )
        .onExitCommand { dismissFindReplace() }
    }

    // Quiet count hint that informs the Replace All decision. Nil (no label) until the user
    // has typed a find term, so an empty bar reads as calm rather than "No matches".
    private var replaceMatchCountLabel: String? {
        guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let count = searchMatches.count
        guard count > 0 else {
            return String(localized: "No matches")
        }
        // One key with catalog plural variations rather than a `== 1` ternary: the ternary
        // hard-codes English's plural rule onto every language.
        return String(localized: "\(count) found")
    }

    private func dismissFindReplace() {
        isShowingFindReplace = false
        isReplaceFocused = false
    }

    private func dismissQuickOpen() {
        isShowingQuickOpen = false
        quickOpenQuery = ""
    }

    // Replace the current active match with the replacement text, then move to the next match
    // ("Replace & find next"). One undo step (routes through applyExternalReplacement).
    private func replaceCurrentMatch() {
        // Replacing is an edit, and the document is read-only during a review: it ends the review
        // first, like typing (accepted changes stay). Otherwise the backstop refuses the edit
        // after the search state below has already moved on.
        endAIForDocumentChange()
        guard let currentIndex = activeSearchIndex, searchMatches.indices.contains(currentIndex) else {
            return
        }
        let matchRange = searchMatches[currentIndex]
        // Re-resolve against LIVE text: a body edit within the search debounce can shift offsets,
        // and replaceMatch only bounds-checks — replacing a stale range would overwrite non-matching
        // characters. Only proceed if the highlighted range is still a real match; otherwise resync.
        let liveMatches = EditorSearchResolver.matches(in: document.text, query: searchQuery)
        guard
            liveMatches.contains(matchRange),
            let result = EditorSearchResolver.replaceMatch(
                in: document.text,
                matchRange: matchRange,
                replacement: replaceText
            )
        else {
            searchMatches = liveMatches
            activeSearchIndex = liveMatches.isEmpty ? nil : min(currentIndex, liveMatches.count - 1)
            return
        }

        let newMatches = EditorSearchResolver.matches(in: result.text, query: searchQuery)
        let replacementLength = (replaceText as NSString).length
        let nextIndex = EditorSearchResolver.nextActiveIndexAfterReplacement(
            matches: newMatches,
            replacedLocation: matchRange.location,
            replacementLength: replacementLength,
            priorInsertions: replacementInsertions
        )
        replacementInsertions = EditorSearchResolver.insertionsAfterReplacement(
            priorInsertions: replacementInsertions,
            matchRange: matchRange,
            replacementLength: replacementLength
        )
        applyReplacement(result: result, newMatches: newMatches, activeIndex: nextIndex)
    }

    private func replaceAllMatches() {
        endAIForDocumentChange()  // as in replaceCurrentMatch
        guard let result = EditorSearchResolver.replaceAll(
            in: document.text,
            query: searchQuery,
            replacement: replaceText
        ) else {
            return
        }
        let newMatches = EditorSearchResolver.matches(in: result.text, query: searchQuery)
        applyReplacement(result: result, newMatches: newMatches, activeIndex: newMatches.isEmpty ? nil : 0)
    }

    // Shared tail for both replace actions. Refreshes search state against the post-replace text
    // now so highlights don't lag a debounce interval on the new text (the debounced recompute from
    // the text change reproduces the same result, so this is stable, not a race), then hands the
    // edit to the text view via the undoable `requestedReplacement` channel — a single ⌘Z step that
    // syncs `document.text` through didChangeText. `document.text` is deliberately NOT set here.
    private func applyReplacement(
        result: EditorSearchResolver.ReplacementResult,
        newMatches: [NSRange],
        activeIndex: Int?
    ) {
        searchMatches = newMatches
        activeSearchIndex = activeIndex
        let selection = activeIndex.map { newMatches[$0] } ?? result.selectedRange
        requestedReplacement = MarkdownEdit(text: result.text, selectedRange: selection)
    }

    /// Each mode's view, swapped in one frame. The mode animation used to cross-fade the two
    /// layouts, so for a moment both texts showed at once, offset (owner, 2026-11-28: "the text
    /// flashes"). A Group hands `.transition(.identity)` to every branch; the status bar and
    /// other chrome keep their animation.
    private var editorContent: some View {
        Group { editorContentForMode }
            .transition(.identity)
    }

    @ViewBuilder
    private var editorContentForMode: some View {
        switch displayMode {
        case .write:
            markdownEditor(
                requestedScrollRange: $requestedScrollToTopRange,
                onVisibleTopRangeChanged: { activeOutlineSourceRange = $0 }
            )
        case .read:
            HStack {
                DebouncedMarkdownPreviewView(
                    text: document.text,
                    profile: displayProfile,
                    onCheckboxToggle: toggleCheckbox,
                    onImageReconnect: reconnectImage,
                    onVisibleTopRangeChanged: { activeOutlineSourceRange = $0 },
                    documentDirectory: currentFileURL?.deletingLastPathComponent(),
                    requestedScrollToTopRange: $requestedScrollToTopRange,
                    isReadMode: true,
                    speechController: speechController,
                    changeMarks: changeMarksStore.marks(for: document.id),
                    showsChangeMarks: historyController.display == nil
                )
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .split:
            HStack(spacing: 0) {
                markdownEditor(
                    requestedScrollRange: $requestedSplitEditorScrollRange,
                    onVisibleTopRangeChanged: { activeOutlineSourceRange = $0 },
                    splitScrollSynchronizer: splitScrollSynchronizer
                )
                Divider()
                DebouncedMarkdownPreviewView(
                    text: document.text,
                    profile: displayProfile,
                    onCheckboxToggle: toggleCheckbox,
                    onImageReconnect: reconnectImage,
                    onVisibleTopRangeChanged: { activeOutlineSourceRange = $0 },
                    splitScrollSynchronizer: splitScrollSynchronizer,
                    documentDirectory: currentFileURL?.deletingLastPathComponent(),
                    requestedScrollToTopRange: $requestedSplitPreviewScrollRange,
                    changeMarks: changeMarksStore.marks(for: document.id),
                    showsChangeMarks: historyController.display == nil
                )
            }
            .overlay(alignment: .bottomTrailing) {
                splitScrollLinkButton
                    .padding(12)
            }
        }
    }

    private func markdownEditor(
        requestedScrollRange: Binding<NSRange?>,
        onVisibleTopRangeChanged: @escaping (NSRange) -> Void,
        splitScrollSynchronizer: SplitScrollSynchronizer? = nil
    ) -> some View {
        MarkdownTextViewRepresentable(
            text: $document.text,
            textFormat: $document.textFormat,
            plainTextConversion: $document.plainTextConversion,
            requestedSelection: $requestedSelection,
            requestedReplacement: $requestedReplacement,
            requestedScrollToTopRange: requestedScrollRange,
            profile: displayProfile,
            documentDirectory: currentFileURL?.deletingLastPathComponent(),
            documentURL: currentFileURL,
            smoothsHorizontalInsetChanges: false,
            searchRanges: searchMatches,
            activeSearchRange: activeSearchRange,
            activeTabID: tabStore.selectedTabID,
            liveTabIDs: Set(tabStore.tabs.map(\.id)),
            onWritingToolsSessionChange: { active in
                // Binding writes are deferred during a Writing Tools session, so the reload
                // dirty gate can't see the in-progress edits; suspend external reloads until
                // the session ends (the controller reconciles once on resume).
                reloadController.isWritingToolsSessionActive = active
            },
            onVisibleTopRangeChanged: onVisibleTopRangeChanged,
            splitScrollSynchronizer: splitScrollSynchronizer,
            historyController: historyController,
            aiController: aiController,
            isAIChatOpen: isShowingReadingInspector && inspectorContent == .ai,
            speechController: speechController,
            changeMarks: changeMarksStore.marks(for: document.id)
        )
        // The review overlay lies exactly over the editor (Write only). It is a sibling layer,
        // not a modifier on the text view's accessibility: the editor stays a plain text area.
        .overlay { aiReviewSurface }
        .overlay(alignment: .bottom) {
            if !(isShowingReadingInspector && inspectorContent == .ai), activeConversationKey != nil {
                AIPendingChangeBar(
                    conversation: activeConversation,
                    aiController: aiController,
                    usesDarkChrome: currentTheme.usesDarkChrome,
                    showChat: { showAIDrawer() }
                )
            }
        }
        // No SwiftUI accessibility modifiers here, deliberately. `LineformTextView` sets its own
        // label, role, and help through AppKit, and it is a real `NSTextView`: VoiceOver reads it
        // by character, word, and line, and tracks the caret, because the system text-area
        // implementation is intact. Wrapping it in a SwiftUI accessibility element to restate the
        // label buys nothing and risks flattening that. The search summary especially does not
        // belong here — the AX *value* of a text area is its text; announcing match counts through
        // it would replace what a VoiceOver user is trying to read. It is spoken as an
        // announcement instead (`announceSearchStatus`).
    }

    private var activeSearchRange: NSRange? {
        guard let activeSearchIndex, searchMatches.indices.contains(activeSearchIndex) else {
            return nil
        }
        return searchMatches[activeSearchIndex]
    }

    private var searchAccessibilitySummary: String? {
        EditorSearchResolver.accessibilitySummary(
            query: searchQuery,
            matchCount: searchMatches.count,
            activeIndex: activeSearchIndex
        )
    }

    private func jumpToHeading(_ item: MarkdownOutlineItem) {
        requestScrollToTop(item.characterRange, in: displayMode)
        // Bold the clicked heading immediately rather than waiting for the post-scroll report —
        // the report then confirms the same heading (it now parks at the viewport top), so the
        // selection never flickers to a neighbor.
        activeOutlineSourceRange = item.characterRange
        // No mode switch: the Read/Preview view honors the scroll request in place (it maps the
        // source heading range back to rendered position), so an outline click no longer kicks
        // the reader out of Read mode into Write.
    }

    private var splitScrollLinkButton: some View {
        let actionTitle = String(localized: areSplitScrollsLinked
            ? "Unlink split scrolling"
            : "Link split scrolling")
        let activeBlue = Color(nsColor: .systemBlue)
        let iconColor = areSplitScrollsLinked || isSplitScrollLinkHovered
            ? activeBlue
            : Color(nsColor: currentTheme.textColor).opacity(0.62)

        return Button {
            areSplitScrollsLinked.toggle()
            splitScrollSynchronizer.isLinked = areSplitScrollsLinked
            guard areSplitScrollsLinked else { return }

            // The source pane is the writing surface and the stable source-of-truth after edits.
            // Re-linking therefore brings Preview back to wherever the writer currently is.
            splitScrollSynchronizer.alignPreviewToEditor()
        } label: {
            ZStack {
                Image(systemName: "link")
                if !areSplitScrollsLinked {
                    Capsule()
                        .fill(iconColor)
                        .frame(width: 1.7, height: 20)
                        .rotationEffect(.degrees(-45))
                }
            }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background {
            ZStack {
                Circle()
                    .fill(areSplitScrollsLinked
                        ? activeBlue.opacity(currentTheme.usesDarkChrome
                            ? (isSplitScrollLinkHovered ? 0.28 : 0.20)
                            : (isSplitScrollLinkHovered ? 0.17 : 0.11))
                        : (isSplitScrollLinkHovered
                            ? activeBlue.opacity(currentTheme.usesDarkChrome ? 0.16 : 0.08)
                            : Color(nsColor: currentTheme.backgroundColor).opacity(0.92)))
                CursorRectView(cursor: .arrow) { hovering in
                    isSplitScrollLinkHovered = hovering
                }
            }
        }
        .overlay {
            Circle()
                .stroke(
                    areSplitScrollsLinked
                        ? activeBlue.opacity(isSplitScrollLinkHovered ? 0.95 : 0.72)
                        : (isSplitScrollLinkHovered
                            ? activeBlue.opacity(0.55)
                            : Color(nsColor: currentTheme.textColor).opacity(0.18)),
                    lineWidth: areSplitScrollsLinked || isSplitScrollLinkHovered ? 1.25 : 0.75
                )
        }
        .help(actionTitle)
        .accessibilityLabel(actionTitle)
    }

    private func requestScrollToTop(_ range: NSRange, in mode: EditorDisplayMode) {
        if mode == .split {
            requestedScrollToTopRange = nil
            let plan = SplitScrollJumpPlan(range: range, isLinked: areSplitScrollsLinked)
            requestedSplitEditorScrollRange = plan.editorRange
            requestedSplitPreviewScrollRange = plan.previewRange
        } else {
            requestedSplitEditorScrollRange = nil
            requestedSplitPreviewScrollRange = nil
            requestedScrollToTopRange = range
        }
    }

    /// `whenOpenedHere` runs only if the document ends up in THIS window, so a caller clearing
    /// window-local state (the cross-file search results page) doesn't wipe it when the document was
    /// revealed in another window. It is a callback rather than a return value because the reveal
    /// path can defer a tick (`.retryReveal`) — a Bool would have to be returned before that
    /// resolves, and the deferred outcome would be silently dropped.
    private func openSidebarFile(
        _ url: URL,
        intent: SidebarOpenIntent = .replaceCurrent,
        revealAttemptsRemaining: Int = revealRetryBudget,
        whenOpenedHere: @escaping () -> Void = {}
    ) {
        // "Open in New Window" is the one route that leaves this window entirely: hand the URL
        // to the document controller and let it mint a window, exactly as File ▸ Open would.
        // It deliberately skips the dedupe below — asking for a new window is explicit.
        if intent == .newWindow {
            LineformSidebarFileOpener.open(url, replacing: nil)
            return
        }
        // Already open somewhere? Reveal it instead of opening a second copy. Two windows holding
        // one file means two in-memory snapshots autosaving over each other — the same data loss the
        // Save As guard refuses, reached from the other direction — so dedupe is app-wide, not just
        // within this window. `preferring: tabStore` keeps a file this window already has from
        // sending the user to some other window that also has it.
        let located = EditorTabStore.locate(url, preferring: tabStore)
        // Resolved ONCE and reused below: re-reading `.window` inside the case would scan
        // NSApp.windows again and could disagree with the decision just made, which would drop the
        // click entirely (no open here, no reveal there).
        let revealWindow = located?.store === tabStore ? nil : located?.store.window
        switch SidebarOpenRoute.route(
            locatedTabID: located?.tabID,
            isOwnStore: located?.store === tabStore,
            revealWindowAvailable: revealWindow != nil,
            canRetry: revealAttemptsRemaining > 0
        ) {
        case .selectHere(let tabID):
            tabStore.selectTab(id: tabID)
            whenOpenedHere()
            return
        case .reveal(let tabID):
            located?.store.selectTab(id: tabID)
            // makeKeyAndOrderFront alone leaves a MINIMIZED window in the Dock, so the click would
            // produce no visible result at all — the file neither opening here nor appearing there.
            if revealWindow?.isMiniaturized == true { revealWindow?.deminiaturize(nil) }
            revealWindow?.makeKeyAndOrderFront(nil)
            return
        case .retryReveal:
            // Re-locates from scratch next tick (deliberately not caching this result): if a second
            // click already opened the file here, the retry finds THAT tab and selects it instead of
            // adding a duplicate.
            DispatchQueue.main.async {
                openSidebarFile(
                    url,
                    // Forward the ORIGINAL intent: without it the retry re-enters as the
                    // `.replaceCurrent` default, so a Cmd-click / "Open in New Tab" whose reveal
                    // never resolved would replace the current tab (and prompt over its unsaved
                    // work) instead of opening the new tab the gesture asked for.
                    intent: intent,
                    revealAttemptsRemaining: revealAttemptsRemaining - 1,
                    whenOpenedHere: whenOpenedHere
                )
            }
            return
        case .openHere:
            break
        }
        // A plain click SWITCHES the current tab (Apple Notes-style) rather than adding one:
        // browsing a workspace used to leave a tab behind for every file touched. Command-click
        // and the context menu keep the additive behaviour.
        if intent == .replaceCurrent, let activeTab = tabStore.selectedTab {
            if activeTab.hasUnsavedWork(documentSaveStatus: documentSaveStatus) {
                // The continuation rides along: the file still lands HERE once the user answers,
                // so a cross-file search result must still clear its results list — just later.
                sidebarSwitchDialog = SidebarSwitchDialog(
                    url: url,
                    tabTitle: activeTab.title,
                    whenOpenedHere: whenOpenedHere
                )
                return
            }
            if replaceActiveTab(with: url) { whenOpenedHere() }
            return
        }
        do {
            let loadedDocument = try LineformDocument(contentsOf: url)
            let modificationDate = LineformDocument.modificationDate(at: url) ?? Date()
            DocumentSaveStatus.shared.markSaved(
                documentID: loadedDocument.id,
                at: modificationDate,
                text: loadedDocument.text
            )
            tabStore.openTab(document: loadedDocument, fileURL: url)
            whenOpenedHere()
        } catch {
            // Unreadable file: nothing opened anywhere, so the caller keeps its state.
        }
    }

    /// Swaps the file showing in the CURRENT tab. Goes through `activateSelectedTab` rather than
    /// writing `document` directly, so the incoming file gets the same treatment a tab switch
    /// gives it: the NSDocument is repointed before the text changes (no autosave crossing files),
    /// transient state is reset, the reload watcher is retargeted, and the window title follows.
    /// Returns whether the swap actually happened. A caller's `whenOpenedHere` (e.g. clearing the
    /// cross-file results page) must run ONLY on success: if the file failed to load the current
    /// tab is untouched, and wiping the results page while opening nothing would strand the user on
    /// a blank screen.
    @discardableResult
    private func replaceActiveTab(with url: URL) -> Bool {
        guard let activeID = tabStore.selectedTabID else { return false }
        do {
            let loadedDocument = try LineformDocument(contentsOf: url)
            let discardedDraftURLs = DiscardedDraftAutosave.urls(
                for: tabStore.selectedTab,
                backingDocument: activeWindow?.windowController?.document as? NSDocument
            )
            if !discardedDraftURLs.isEmpty,
               let backingDocument = activeWindow?.windowController?.document as? NSDocument {
                DiscardedDraftAutosave.detachNativeDraft(from: backingDocument)
            }
            DocumentSaveStatus.shared.markSaved(
                documentID: loadedDocument.id,
                at: LineformDocument.modificationDate(at: url) ?? Date(),
                text: loadedDocument.text
            )
            tabStore.replaceTab(id: activeID, document: loadedDocument, fileURL: url)
            activateSelectedTab()
            if !discardedDraftURLs.isEmpty {
                DispatchQueue.main.async {
                    DiscardedDraftAutosave.removeIfUnowned(discardedDraftURLs)
                }
            }
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            return true
        } catch {
            // Unreadable file: the current tab keeps its document, unchanged.
            return false
        }
    }

    /// "Save" from the switch prompt. The save can present a panel (an untitled tab), so the
    /// switch resumes only in the success callback — a cancelled panel leaves the user where
    /// they were, with nothing written and nothing swapped.
    private func saveThenSwitch(to url: URL, whenOpenedHere: @escaping () -> Void) {
        sidebarSwitchDialog = nil
        saveFlows.start { onFinish in
            guard let savingTabID = tabStore.selectedTabID,
                  let owningWindow = activeWindow,
                  let backingDocument = owningWindow.windowController?.document as? NSDocument
            else {
                return nil
            }
            return .switching(SaveThenContinueCoordinator(
                document: backingDocument,
                saveOverride: { document, completion in
                    saveUntitledTabIfNeeded(
                        id: savingTabID,
                        document: document,
                        owningWindow: owningWindow,
                        completion: completion
                    )
                },
                onSaved: {
                    if replaceActiveTab(with: url) { whenOpenedHere() }
                },
                didSaveSource: confirmExplicitSourceWrite,
                onFinish: onFinish
            ))
        }
    }

    /// Hands this window's file back to the window that already had it, then closes this one — the
    /// after-the-fact half of open dedupe, covering Finder/CLI/App Intents, which build their
    /// window through DocumentGroup before any of our code can intervene.
    ///
    /// Called from the `currentFileURL` change rather than `onAppear`: a freshly opened window runs
    /// onAppear with BOTH its window number and its file still nil (verified by trace), so there is
    /// nothing to decide on yet.
    ///
    /// Deferred a runloop turn so AppKit has finished opening this window before it is closed, and
    /// re-checked after the hop — closing a window is destructive, so every condition is confirmed
    /// twice and `shouldHandOff` refuses anything but a single-tab, unedited window that lost the
    /// window-number tie-break.
    private func handOffToExistingWindowIfDuplicate() {
        DispatchQueue.main.async {
            guard let url = currentFileURL,
                  let myWindow = activeWindow,
                  let other = EditorTabStore.locate(url, excluding: tabStore),
                  let otherWindow = other.store.window,
                  DuplicateWindowMerge.shouldHandOff(
                    incomingTabCount: tabStore.tabCount,
                    incomingIsEdited: myWindow.isDocumentEdited,
                    incomingWindowNumber: myWindow.windowNumber,
                    existingWindowNumber: otherWindow.windowNumber
                  )
            else { return }

            other.store.selectTab(id: other.tabID)
            if otherWindow.isMiniaturized { otherWindow.deminiaturize(nil) }
            otherWindow.makeKeyAndOrderFront(nil)
            // Close the DOCUMENT, not just the window: this window came from DocumentGroup and its
            // NSDocument would otherwise outlive it. Safe without a save prompt because the guard
            // established the window is unedited and holds nothing but this one file.
            (myWindow.windowController?.document as? NSDocument)?.close()
        }
    }

    /// How many runloop turns a reveal will wait for the owning window to resolve before giving up
    /// and opening the file here. The store learns its window from a binding SwiftUI publishes a
    /// tick or more after the view re-attaches, and re-attach happens on every detail-hierarchy
    /// rebuild (tab bar appearing, reading inspector opening) — one tick is not reliably enough.
    /// Exhausting the budget opens a duplicate, which is the failure this trades against a click
    /// that appears to do nothing; more attempts make that outcome rarer without ever hanging.
    private static let revealRetryBudget = 3

    private func switchToTab(id: UUID) {
        guard id != tabStore.selectedTabID else { return }
        // The outgoing tab's document/displayMode/fileURL are already kept current in the
        // store by the .onChange(of:) syncs, so no explicit snapshot is needed here.
        tabStore.selectTab(id: id)
    }

    private func activateSelectedTab() {
        guard let tab = tabStore.selectedTab else { return }

        guard let backingDocument = activeWindow?.windowController?.document as? NSDocument else {
            // No backing document yet (view appearing before window bind); just load the tab state.
            resetTransientDocumentState()
            document = tab.document
            displayMode = tab.displayMode
            recomputeDerivedNow(for: tab.document.text)
            LineformTextFormatMenuState.shared.setTextFormat(document.textFormat)
            LineformDisplayModeMenuState.shared.setDisplayMode(displayMode)
            return
        }

        // A shared NSDocument loses its current draft URL when repointed to the next tab.
        // Capture that URL on the outgoing Untitled tab before the fileURL assignment below.
        if let outgoing = tabStore.tabs.first(where: { $0.document.id == document.id }),
           outgoing.id != tab.id, outgoing.fileURL == nil {
            for draftURL in DiscardedDraftAutosave.currentURLs(
                for: outgoing,
                backingDocument: backingDocument
            ) {
                tabStore.recordDraftAutosaveURL(draftURL, forTabID: outgoing.id)
            }
            DiscardedDraftAutosave.detachNativeDraft(from: backingDocument)
        }

        // Repoint the NSDocument to the incoming tab's file FIRST, before mutating the
        // binding's document text, so any autosave/Versions operation that fires in this
        // window cannot write the new tab's text to the outgoing tab's file.
        backingDocument.fileURL = tab.fileURL
        // NSDocument is shared by all custom tabs. `fileURL` alone does not clear its draft bit;
        // without this a clean real file inherits the outgoing Untitled draft's native Save panel.
        backingDocument.isDraft = false
        backingDocument.fileType = tab.fileURL.map { LineformDocument.contentType(for: $0).identifier }
        backingDocument.fileModificationDate = tab.fileURL.flatMap { LineformDocument.modificationDate(at: $0) }

        resetTransientDocumentState()
        document = tab.document
        displayMode = tab.displayMode
        recomputeDerivedNow(for: tab.document.text)

        // Sync the system dirty state with the incoming tab. An untitled tab is deliberately
        // kept clear in NSDocument: setting its change count starts AppKit's automatic save flow
        // and can show a save panel without a user action. WindowCloseController guards its
        // in-memory work through DocumentTab.hasUnsavedWork instead. A clean saved file is NOT
        // edited (an unconditional emptiness check here previously marked every real file
        // edited, forcing spurious autosaves).
        let isEdited = tab.hasUnsavedWork(documentSaveStatus: documentSaveStatus)
        let shouldUseNativeAutosave = isEdited && tab.fileURL != nil
        if shouldUseNativeAutosave {
            backingDocument.updateChangeCount(.changeDone)
        } else {
            backingDocument.updateChangeCount(.changeCleared)
        }
        activeWindow?.isDocumentEdited = shouldUseNativeAutosave
        // KNOWN LIMITATION (intentional): tabs share the window's single undo manager, so
        // switching tabs clears undo history — a user cannot ⌘Z edits made in a tab after
        // switching away and back. Per-tab undo stacks are a large, regression-prone change
        // deliberately out of scope. See docs/superpowers/specs/2026-07-18-review-followups-design.md.
        backingDocument.undoManager?.removeAllActions()

        activeWindow?.representedURL = tab.fileURL
        activeWindow?.setTitleWithRepresentedFilename(tab.fileURL?.path ?? tab.title)

        // Defensive re-clear after SwiftUI's async binding registration, but this time
        // preserving the dirty state we just set.
        DispatchQueue.main.async { [weak backingDocument, weak window = activeWindow] in
            guard let backingDocument else { return }
            backingDocument.undoManager?.removeAllActions()
            window?.isDocumentEdited = shouldUseNativeAutosave
        }

        registerReloadWatcher()
        // A background tab is not watched while inactive, so its file may have been rewritten on
        // disk (Lineform's core use case: an agent edits the .md). registerReloadWatcher just
        // blessed the tab's in-memory snapshot as the synced baseline WITHOUT reading disk, so —
        // for a CLEAN incoming tab — reconcile with disk now. Without this, switching to a clean
        // tab whose file changed externally shows stale content, and the next keystroke autosaves
        // over the external rewrite (silent data loss). A dirty tab is deliberately left untouched:
        // its unsaved edits win, exactly like live reload's .ignoreDirty policy.
        if !isEdited {
            reloadController.fileDidChange()
            // What the writer now has on screen (the reconcile above records a newer version).
            MacChangeMarks.noteSeen(tab.document.text, at: tab.fileURL)
        }
        LineformTextFormatMenuState.shared.setTextFormat(document.textFormat)
        LineformDisplayModeMenuState.shared.setDisplayMode(displayMode)
    }

    private func requestCloseTab(id: UUID? = nil) {
        let targetID = id ?? tabStore.selectedTabID
        guard let targetID, let tabIndex = tabStore.tabs.firstIndex(where: { $0.id == targetID }) else { return }
        let tab = tabStore.tabs[tabIndex]
        let isDirty = tab.hasUnsavedWork(documentSaveStatus: documentSaveStatus)

        if isDirty {
            // Keep the exact owning window through the SwiftUI sheet lifecycle. The view can be
            // rebuilt as the tab bar disappears, clearing both its cached controller and
            // `windowNumber` before the destructive button's action finishes.
            let owningWindow = windowCloseController?.window
                ?? tabStore.window
                ?? activeWindow
                ?? NSApp.keyWindow?.sheetParent
                ?? NSApp.mainWindow
            tabCloseDialog = TabCloseDialog(
                tabID: targetID,
                tabTitle: tab.title,
                owningWindow: owningWindow
            )
        } else {
            performCloseTab(id: targetID)
        }
    }

    private func performCloseTab(
        id: UUID,
        owningWindow: NSWindow? = nil,
        didApproveDiscard: Bool = false
    ) {
        // Capture this BEFORE mutating the published tab array. Removing the final tab can tear
        // down this SwiftUI hierarchy immediately, clearing `windowNumber`; resolving
        // `activeWindow` afterward then returns nil and leaves an empty, permanently uncloseable
        // window on screen.
        let windowBeforeTabRemoval = owningWindow
            ?? windowCloseController?.window
            ?? tabStore.window
            ?? activeWindow
            ?? NSApp.keyWindow?.sheetParent
            ?? NSApp.mainWindow
        // Re-activate ONLY when the closed tab was the selected one (closeTab then moves the
        // selection to a sibling). Closing a BACKGROUND tab leaves selectedTabID unchanged, so
        // activating again would needlessly re-run activateSelectedTab against the still-active
        // tab — which clears its live search/Find&Replace + caret (resetTransientDocumentState)
        // and wipes its undo stack (undoManager.removeAllActions). None of that should happen
        // just because the user closed a different tab.
        let wasSelected = (id == tabStore.selectedTabID)
        // Closing a clean file: the writer saw this version (the amber dot's baseline).
        if let closing = tabStore.tabs.first(where: { $0.id == id }), let url = closing.fileURL,
           !closing.hasUnsavedWork(documentSaveStatus: documentSaveStatus) {
            MacChangeMarks.noteSeen(wasSelected ? document.text : closing.document.text, at: url)
            MacChangeMarks.existing?.flushNow()
        }
        let discardedDraftURLs = didApproveDiscard
            ? DiscardedDraftAutosave.urls(
                for: tabStore.tabs.first { $0.id == id },
                backingDocument: windowBeforeTabRemoval?.windowController?.document as? NSDocument
            )
            : []
        if didApproveDiscard, wasSelected,
           let backingDocument = windowBeforeTabRemoval?.windowController?.document as? NSDocument {
            DiscardedDraftAutosave.detachNativeDraft(from: backingDocument)
        }
        if tabStore.tabs.count == 1 {
            guard let windowBeforeTabRemoval else { return }
            // Keep the final tab and its DocumentGroup scene state alive until SwiftUI's native
            // window delegate completes the close. The tab-level alert (when needed) has already
            // made the save/discard decision, so restore that delegate and ask it to close once.
            if let controller = windowBeforeTabRemoval.delegate as? WindowCloseController {
                controller.prepareForTabApprovedClose(windowBeforeTabRemoval)
            } else {
                (windowBeforeTabRemoval.windowController?.document as? NSDocument)?
                    .updateChangeCount(.changeCleared)
            }
            // Closing NSWindow/NSDocument directly makes SwiftUI install a replacement Untitled
            // file. After an explicit Don't Save choice, SwiftUI's interactive dismissal can
            // show a second native save panel for the same untitled document. Only that approved
            // discard uses destructive dismissal; a clean or newly saved tab stays interactive.
            DispatchQueue.main.async {
                if didApproveDiscard {
                    if !discardedDraftURLs.isEmpty {
                        DiscardedDraftAutosave.removeAfterWindowCloses(
                            discardedDraftURLs,
                            window: windowBeforeTabRemoval
                        )
                    }
                    withTransaction(\.dismissBehavior, .destructive) {
                        dismissWindow()
                    }
                } else {
                    dismissWindow()
                }
            }
            return
        }

        tabStore.closeTab(id: id)
        // The closed tab's marks go with it.
        changeMarksStore.retain(Set(tabStore.tabs.map(\.document.id)))
        if wasSelected {
            activateSelectedTab()
        }
        if !discardedDraftURLs.isEmpty {
            // A nonfinal tab reuses the same NSDocument for its successor. Wait until it has
            // been repointed so AppKit cannot write the discarded draft back after deletion.
            DispatchQueue.main.async {
                DiscardedDraftAutosave.removeIfUnowned(discardedDraftURLs)
            }
        }
    }

    private func confirmCloseTab(id: UUID, owningWindow: NSWindow?) {
        tabCloseDialog = nil
        guard let owningWindow else {
            DispatchQueue.main.async {
                performCloseTab(id: id, didApproveDiscard: true)
            }
            return
        }
        // The alert button runs before AppKit has ended its sheet. Even one main-queue hop can
        // reach dismissWindow while the sheet is still attached, when interactive dismissal may
        // refuse the close. Continue after AppKit reports that the owning sheet has ended.
        WindowSheetDismissalGate(window: owningWindow) {
            performCloseTab(
                id: id,
                owningWindow: owningWindow,
                didApproveDiscard: true
            )
        }.start()
    }

    private func saveAndCloseTab(id: UUID) {
        let owningWindow = tabCloseDialog?.owningWindow
            ?? windowCloseController?.window
            ?? tabStore.window
            ?? activeWindow
        tabCloseDialog = nil
        saveFlows.start { onFinish in
            // The document backing the window must be the one we save. Switch first, then
            // save; the coordinator closes the right tab after the save completes.
            if id != tabStore.selectedTabID {
                switchToTab(id: id)
                activateSelectedTab()
            }

            guard let backingDocument = owningWindow?.windowController?.document as? NSDocument else {
                return nil
            }

            return .closingTab(SaveAndCloseCoordinator(
                targetID: id,
                tabStore: tabStore,
                document: backingDocument,
                saveOverride: { document, completion in
                    saveUntitledTabIfNeeded(
                        id: id,
                        document: document,
                        owningWindow: owningWindow,
                        completion: completion
                    )
                },
                closeSavedTab: { savedID in performCloseTab(id: savedID, owningWindow: owningWindow) },
                didSaveSource: confirmExplicitSourceWrite,
                onFinish: onFinish
            ))
        }
    }

    private func createNewTab() {
        let newDocument = LineformDocument()
        tabStore.openTab(document: newDocument)
    }

    private func presentOpenDocumentsPanel() {
        // Ask the document controller for its native, type-filtered Open panel and take only the
        // authorized URLs. Calling `openDocument` would hand them back to DocumentGroup, which is
        // exactly what creates a second window before Lineform can place the file in a tab.
        NSDocumentController.shared.beginOpenPanel { urls in
            guard let urls else { return }
            openFilesAsTabs(urls)
        }
    }

    /// Places files the way File ▸ Open does: the first replaces a disposable blank tab, the rest
    /// (and every file when there is no blank) open as new tabs in this window.
    private func openFilesAsTabs(_ urls: [URL]) {
        let shouldReplaceActiveTab: Bool
        if let activeTab = tabStore.selectedTab {
            shouldReplaceActiveTab = OpenDocumentTabPlacement.shouldReplaceActiveTab(
                activeTabHasFile: activeTab.fileURL != nil,
                activeTabTextIsEmpty: activeTab.document.text.isEmpty,
                activeTabHasUnsavedWork: activeTab.hasUnsavedWork(
                    documentSaveStatus: documentSaveStatus
                )
            )
        } else {
            shouldReplaceActiveTab = false
        }

        for (index, url) in urls.enumerated() {
            let intent: SidebarOpenIntent = shouldReplaceActiveTab && index == 0
                ? .replaceCurrent
                : .newTab
            openSidebarFile(
                url,
                intent: intent,
                whenOpenedHere: {
                    NSDocumentController.shared.noteNewRecentDocumentURL(url)
                }
            )
        }
    }

    private func renameSidebarItem(at url: URL, isDirectory: Bool) {
        renameText = SidebarFileRenaming.displayName(for: url, isDirectory: isDirectory)
        sidebarDialog = .rename(SidebarRenameRequest(url: url, isDirectory: isDirectory))
    }

    private func deleteSidebarItem(at url: URL) {
        sidebarDialog = .delete(url)
    }

    private var sidebarDialogPresented: Binding<Bool> {
        Binding(get: { sidebarDialog != nil }, set: { if !$0 { sidebarDialog = nil } })
    }

    private var sidebarDialogTitle: String {
        switch sidebarDialog {
        case .rename(let request):
            return request.isDirectory
                ? SidebarFileActionPresenter.renameFolderTitle
                : SidebarFileActionPresenter.renameFileTitle
        case .delete(let url):
            return SidebarFileActionPresenter.deleteTitle(for: url)
        case nil:
            return ""
        }
    }

    private func commitPendingRename(_ request: SidebarRenameRequest) {
        guard let destination = SidebarFileRenaming.validatedDestination(
            for: request.url,
            isDirectory: request.isDirectory,
            newDisplayName: renameText
        ) else {
            // Empty / unchanged / invalid name — dismiss without touching disk.
            sidebarDialog = nil
            return
        }
        performSidebarRename(request, to: destination)
    }

    private func performSidebarRename(_ request: SidebarRenameRequest, to destination: URL) {
        sidebarDialog = nil
        do {
            try SidebarFileOperations().rename(request.url, to: destination)
        } catch {
            presentSidebarOperationError(error)
            return
        }
        // Every window (including this one) retargets via the rename broadcast; every
        // visible Files tab re-scans via the refresh broadcast (FSEvents deliberately
        // ignores our own process's events).
        LineformAppNotification.sidebarItemRenamed.post(
            object: LineformAppNotification.RenamePayload(from: request.url, to: destination, isDirectory: request.isDirectory)
        )
        LineformAppNotification.refreshSidebarFiles.post(object: destination)
    }

    private func performSidebarDelete(_ url: URL) {
        sidebarDialog = nil
        do {
            try SidebarFileOperations().trash(url)
        } catch {
            presentSidebarOperationError(error)
            return
        }
        LineformAppNotification.sidebarFileDeleted.post(object: url)
        LineformAppNotification.refreshSidebarFiles.post(object: url)
    }

    /// The rare failure path (name collision, no permission). A system error alert is
    /// fine here — it's an error, not the primary Muse-style action dialog.
    private func presentSidebarOperationError(_ error: Error) {
        NSAlert(error: error).runModal()
    }

    private func replaceDocumentFromSidebar(_ replacement: LineformDocument) -> UUID {
        let documentID = document.id
        resetTransientDocumentState()
        document.text = replacement.text
        document.textFormat = replacement.textFormat
        document.plainTextConversion = replacement.plainTextConversion
        // Show the newly-opened file's outline/count at once, like a fresh window's .onAppear.
        recomputeDerivedNow(for: replacement.text)
        // Re-point the watcher at the newly-swapped file. Async so it runs after the sidebar
        // opener has retargeted the window's NSDocument.fileURL.
        DispatchQueue.main.async { registerReloadWatcher() }
        return documentID
    }

    private var reloadWatcherURL: URL? {
        (activeWindow?.windowController?.document as? NSDocument)?.fileURL
    }

    private func registerReloadWatcher() {
        // Appear/open/sidebar-swap registration. `register` resets the baseline only for a
        // NEW url (a memory==disk moment); re-appearing at the same url preserves baselines
        // so unsaved edits are never blessed as synced. Saves go through noteSavedToReloadWatcher.
        let url = reloadWatcherURL
        tabStore.captureInitialFileURL(url, forDocumentID: document.id)
        reloadController.register(url: url, syncedText: document.text)
        // A no-op for the document already open (appear, window bind).
        historyController.open(url: url, text: document.text, documentID: document.id)
        // Same source of truth drives the Files-tab selection highlight; keep it in step with
        // every watcher retarget (appear, window bind, sidebar swap) so the blue row follows
        // the document actually on screen.
        currentFileURL = url
    }

    private func installWindowCloseControllerIfNeeded() {
        guard let window = activeWindow, windowCloseController?.window !== window else { return }
        let controller = WindowCloseController()
        controller.window = window
        controller.originalDelegate = window.delegate
        controller.tabStore = tabStore
        controller.documentSaveStatus = documentSaveStatus
        controller.saveTabsAndClose = { ids in saveDirtyTabsThenCloseWindow(ids) }
        window.delegate = controller
        windowCloseController = controller
    }

    /// Saves every unsaved tab in `ids` (each made the backing document in turn), then closes
    /// the window. Backs the close-window "Save All" choice. If a save panel is cancelled the
    /// coordinator stops and the window stays open.
    private func saveDirtyTabsThenCloseWindow(_ ids: [UUID]) {
        saveFlows.start { onFinish in
            guard !ids.isEmpty else {
                activeWindow?.performClose(nil)
                return nil
            }
            let owningWindow = activeWindow
            return .savingAll(SaveTabsBeforeCloseCoordinator(
                tabIDs: ids,
                activateTab: { id in activateTabReturningDocument(id) },
                didSaveTab: { id, url in tabStore.updateFileURL(url, forTabID: id) },
                didSaveSource: confirmExplicitSourceWrite,
                saveOverride: { id, document, completion in
                    saveUntitledTabIfNeeded(
                        id: id,
                        document: document,
                        owningWindow: owningWindow,
                        completion: completion
                    )
                },
                window: owningWindow,
                onFinish: onFinish
            ))
        }
    }

    /// Makes the given tab the window's active/backing document and returns that NSDocument,
    /// so the close-window save loop can save each tab's real document in turn.
    private func activateTabReturningDocument(_ id: UUID) -> NSDocument? {
        if id != tabStore.selectedTabID {
            switchToTab(id: id)
            activateSelectedTab()
        }
        return activeWindow?.windowController?.document as? NSDocument
    }

    private func noteSavedToReloadWatcher() {
        // Deferred one runloop turn so AppKit has retargeted NSDocument.fileURL (first save of
        // an untitled document, Save As) before we re-point the watcher — the same ordering
        // heuristic replaceDocumentFromSidebar uses. (SwiftUI's DocumentGroup exposes no
        // fileURL-change hook to close this deterministically; a late retarget self-heals at
        // the next save.) The baseline is the exact text the save wrote, not the live text,
        // which may already have newer keystrokes.
        DispatchQueue.main.async {
            let savedText = documentSaveStatus.savedText(for: document.id) ?? document.text
            reloadController.noteSaved(url: reloadWatcherURL, savedText: savedText)
            // Lineform's own write: its bytes are never marked or dotted as someone else's.
            MacChangeMarks.noteWrite(savedText, to: reloadWatcherURL)
            // A first save on an untitled doc (or Save As) mints/retargets the file URL — refresh
            // the highlight so the newly-real file shows as selected in the Files tab.
            currentFileURL = reloadWatcherURL
            // A first save of an untitled document by a path that did not report it (e.g. the
            // native panel): its in-memory history is stored with the new file.
            if historyController.url == nil, let url = reloadWatcherURL {
                historyController.documentGotFile(url, text: document.text)
            }
        }
    }

    private func confirmExplicitSourceWrite() {
        reloadController.discardPendingSourceWriteConfirmation()
        appReviewPromptStore.recordSuccessfulWrite()
    }

    /// An untitled tab shares one backing NSDocument with every sibling tab in the window.
    /// After another tab was active, AppKit's implicit save panel could inherit that outgoing
    /// file's name (for example `beta.md`) even though `fileURL` had been cleared. Accepting the
    /// suggestion could overwrite the sibling. Own the native panel for untitled tabs so its
    /// identity and destination are explicit; saved tabs still use ordinary NSDocument saving.
    @discardableResult
    private func saveUntitledTabIfNeeded(
        id: UUID,
        document backingDocument: NSDocument,
        owningWindow: NSWindow?,
        completion: @escaping (Bool) -> Void
    ) -> Bool {
        guard let tab = tabStore.tabs.first(where: { $0.id == id }), tab.fileURL == nil else {
            return false
        }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(String(localized: "Untitled")).md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.directoryURL = NewDocumentSaveLocation.preferredDirectory(
            showICloudInSidebar: settings.showICloudInSidebar,
            workspaceURL: fileBrowserStore.workspaceURL,
            documentsDirectory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        )

        let save: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else {
                completion(false)
                return
            }
            if let conflictingTab = SaveAsConflict.conflictingTabTitle(
                destination: url,
                tabs: EditorTabStore.allOpenTabs,
                activeTabID: id
            ) {
                saveAsConflictTabTitle = conflictingTab
                completion(false)
                return
            }
            let fileType = LineformDocument.contentType(for: url).identifier
            backingDocument.save(to: url, ofType: fileType, for: .saveAsOperation) { error in
                if error != nil {
                    markdownSaveErrorFileName = url.lastPathComponent
                    completion(false)
                } else {
                    if id == tabStore.selectedTabID {
                        historyController.documentGotFile(url, text: document.text)
                    }
                    completion(true)
                }
            }
        }

        if let owningWindow {
            panel.beginSheetModal(for: owningWindow, completionHandler: save)
        } else {
            save(panel.runModal())
        }
        return true
    }

    /// Suppresses NSDocument autosave only until the writer has explicitly chosen a destination.
    /// Existing files retain the system's native autosave behavior.
    private func clearUntitledAutosaveStateIfNeeded() {
        guard currentFileURL == nil,
              let backingDocument = activeWindow?.windowController?.document as? NSDocument
        else { return }
        backingDocument.updateChangeCount(.changeCleared)
        activeWindow?.isDocumentEdited = false
    }

    private func applyReload(_ result: ReloadResult) {
        // This disk change is external, not the completion of Lineform's pending serialization.
        reloadController.discardPendingSourceWriteConfirmation()
        // Defensive identity re-check at APPLY time. applyDiskSnapshot guards snapshotURL==url at
        // PUBLISH time and sets lastSyncedText to exactly the published text, but a tab switch
        // interleaving between the @Published mutation and this onChange delivery resets
        // lastSyncedText to the incoming tab's text (via register→update). If that happened this
        // result belongs to a file we're no longer showing, so dropping it prevents writing the
        // previous tab's disk content into the now-active document. (The per-tab activation
        // reconcile fires a disk read on every clean switch, widening this window.)
        guard result.text == reloadController.lastSyncedText else {
            reloadController.clearLastReload()
            return
        }
        // Reload wins over AI too: a request is cancelled and a review or marks leave, with
        // nothing applied and nothing recorded.
        aiController.abandon()
        // The change marks: what the reload changed turns orange, off the main thread.
        startChangeMarksDiff(from: document.text, to: result.text)
        // No selection request is pending in the common case, so the text replacement takes
        // MarkdownTextViewRepresentable's scroll-preserving branch (requestedSelection == nil).
        // A pending outline/search jump is deliberately left alone — the user's navigation wins.
        document.plainTextConversion = nil
        document.text = result.text
        reloadController.currentText = result.text
        // Reload wins: History mode closes without its collapse, and passages are re-found.
        historyController.documentReloaded(text: result.text)
        // Live reload is a discrete, non-typing change — refresh outline/count/search now so
        // they match the reloaded text immediately (they did before the debounce), rather than
        // lagging the "Updated" flash by the debounce interval.
        recomputeDerivedNow(for: result.text)

        if let backingDocument = activeWindow?.windowController?.document as? NSDocument {
            backingDocument.fileModificationDate = result.modificationDate
            backingDocument.updateChangeCount(.changeCleared)
        }
        DocumentSaveStatus.shared.markSaved(documentID: document.id, at: result.modificationDate ?? Date(), text: result.text)
        flashStatus(.updated)
        // The writer has now seen this version of the file (no amber dot for it).
        MacChangeMarks.noteSeen(result.text, at: reloadWatcherURL)
        reloadController.clearLastReload()
    }

    /// A reload replaced `old` with `new`: the marks wait (none drawn) while the diff runs OFF the
    /// main thread, then land only if the document still holds exactly `new` and no newer reload
    /// started; earlier orange and AI ink are carried through the change. A VoiceOver user hears
    /// how many places changed (an announcement, never the text area's value).
    private func startChangeMarksDiff(from old: String, to new: String) {
        let documentID = document.id
        let marks = changeMarksStore.marks(for: documentID)
        let earlier = marks.marks(forTextLength: (old as NSString).length)
        let newLength = (new as NSString).length
        let generation = marks.beginReload(textLength: newLength)
        Task { @MainActor in
            let (fresh, changed, ai) = await Task.detached(priority: .userInitiated) {
                (ChangedRanges.marks(from: old, to: new),
                 ChangedRanges.marks(from: old, to: new, carrying: earlier.changed),
                 ChangedRanges.carry(earlier.ai, from: old, to: new))
            }.value
            guard marks.reloadGeneration == generation,
                  let current = currentText(ofDocument: documentID),
                  current.utf16.elementsEqual(new.utf16)
            else { return }
            marks.set(changed: changed, ai: ai, textLength: newLength, generation: generation)
            announceChanges(fresh.count)
        }
    }

    /// The text of open document `id` now: the one on screen, or a background tab's.
    private func currentText(ofDocument id: UUID) -> String? {
        if document.id == id { return document.text }
        return tabStore.tabs.first(where: { $0.document.id == id })?.document.text
    }

    private func announceChanges(_ count: Int) {
        guard count > 0 else { return }
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: String(localized: "Updated, \(count) changes"),
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }

    /// A Read checkbox, a Reconnect or another one-span write through the binding: the marks
    /// follow it like an edit in the text view (trimmed to the span that changed).
    /// Add to Lineform Note and Get Note Text reach this window's on-screen tab through here
    /// (`NoteIntentEditorBridge`).
    private func installNoteIntentBridge() {
        tabStore.intentBridge = NoteIntentEditorBridge(
            text: { document.text },
            append: { addition in appendFromNoteIntent(addition) },
            noteBackgroundEdit: { documentID, old, new in
                let marks = changeMarksStore.marks(for: documentID)
                let oldText = old as NSString
                let edit = DocumentChangeMarks.minimalEdit(in: NSRange(location: 0, length: oldText.length), replacement: new, of: oldText)
                marks.applyEdit(in: edit.range, replacementLength: edit.replacementLength, newText: new as NSString)
            }
        )
    }

    /// Add to Lineform Note on the tab on screen: a binding write, like a Read-mode checkbox, so it
    /// is ONE ⌘Z and autosave writes it. Refused (nothing written) while an AI request runs or its
    /// suggestion is under review, in History mode, and while an input method is composing.
    private func appendFromNoteIntent(_ addition: String) -> Bool {
        let editor = aiController.editor as? LineformTextView
        guard !NoteIntentEditRefusal.refuses(
            aiState: aiController.state,
            isHistoryModeActive: historyController.isHistoryModeActive,
            hasMarkedText: editor?.hasMarkedText() ?? false
        ) else { return false }
        let newText = NoteTextAppend.appending(addition, to: document.text)
        guard newText != document.text else { return true }
        // A Find's marks or a message would point at text that moved.
        aiController.abandon()
        noteBindingWriteForChangeMarks(from: document.text, to: newText)
        document.text = newText
        // Written through the binding, not the text view: History re-finds its passages.
        historyController.noteWholeTextReplacement()
        return true
    }

    private func noteBindingWriteForChangeMarks(from old: String, to new: String) {
        let marks = changeMarksStore.marks(for: document.id)
        let oldText = old as NSString
        let edit = DocumentChangeMarks.minimalEdit(in: NSRange(location: 0, length: oldText.length), replacement: new, of: oldText)
        marks.applyEdit(in: edit.range, replacementLength: edit.replacementLength, newText: new as NSString)
    }

    // Schedules the heavy derived recompute (stats/outline/search) after a typing pause,
    // cancelling any earlier pending pass so a burst of keystrokes coalesces to one run.
    private func scheduleDerivedRefresh(for text: String) {
        pendingDerivedRefresh?.cancel()
        let work = DispatchWorkItem {
            pendingDerivedRefresh = nil
            recomputeDerived(from: text)
        }
        pendingDerivedRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + derivedRefreshDelay, execute: work)
    }

    // The actual derived work: word/char count, heading outline, and search-match recompute.
    // Parse logic is unchanged from the old per-keystroke path — only its timing moved.
    // Keep the search refresh NON-navigating (navigatesToActiveMatch: false): it must never
    // move the caret/scroll. This is load-bearing now that recomputeDerivedNow reuses this on
    // reload and format-conversion, whose own caret placement and scroll preservation must be
    // left untouched (a `true` here would hijack the selection on those paths).
    /// The longest note (UTF-16) checked for Convert to Markdown; quick notes are far shorter.
    static let convertToMarkdownLimit = 100_000

    static func offersConvertToMarkdown(_ text: String) -> Bool {
        (text as NSString).length <= convertToMarkdownLimit && NotesToMarkdown.isOffered(for: text)
    }

    private func recomputeDerived(from text: String) {
        // After the first keystroke `text` is the text view's own NSString; counting and parsing
        // it natively is many times slower than on a native copy (`TextIdentity.native`).
        let nativeText = TextIdentity.native(text)
        documentStatistics = DocumentStatistics(text: nativeText)
        outlineItems = MarkdownOutlineParser().items(in: nativeText)
        noteHasSlides = MarkdownSlides.isPresentable(nativeText)
        noteOffersMarkdown = Self.offersConvertToMarkdown(nativeText)
        // A presentation of this note follows the change (same slide, clamped).
        if let presentation = PresentationWindowController.current,
           windowNumber != nil, presentation.documentWindowNumber == windowNumber {
            presentation.documentTextChanged(text)
        }
        // A nil `activeSearchIndex` left by a replacement is a DECISION, not an absence: the
        // resolver declined to select a match because the only ones left are inside text Replace
        // just wrote. Auto-selecting "the first match" here re-armed exactly that match one
        // debounce later, re-enabling Replace and reinstating the cat→cats→catss loop the nil
        // exists to prevent. Only auto-select when no replacement is holding the index open.
        refreshSearchMatches(
            selectFirstWhenNeeded: activeSearchIndex == nil && replacementInsertions.isEmpty,
            navigatesToActiveMatch: false
        )
    }

    // Runs any pending derived recompute immediately (on the live text) and clears the
    // timer. Called at moments the values must be current now — mode switch, save.
    private func flushDerivedRefresh() {
        guard let work = pendingDerivedRefresh else { return }
        work.cancel()
        pendingDerivedRefresh = nil
        recomputeDerived(from: document.text)
    }

    // A programmatic (non-typing) replacement of document.text — opening a file, an external
    // reload, a format conversion. Recompute the derived state at once: the debounce exists
    // only to smooth the continuous keystroke stream, not to lag these discrete changes (they
    // refreshed synchronously before the debounce, and the outline/count/search should settle
    // immediately). Cancels any pass still pending from prior edits so its captured older text
    // can't clobber the fresh values when it fires; the change's own onChange will schedule one
    // more identical pass a beat later, which is harmless.
    private func recomputeDerivedNow(for text: String) {
        pendingDerivedRefresh?.cancel()
        pendingDerivedRefresh = nil
        recomputeDerived(from: text)
    }

    private func flashStatus(_ flash: EditorStatusFlash) {
        updatedIndicatorWorkItem?.cancel()
        withAnimation(EditorMotionPolicy.animation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion)) {
            statusFlash = flash
        }
        let token = flash
        let work = DispatchWorkItem {
            // Only clear if still showing the same flash; a newer edit/flash may have replaced it.
            guard statusFlash == token else { return }
            withAnimation(EditorMotionPolicy.animation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion)) {
                statusFlash = nil
            }
        }
        updatedIndicatorWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
    }

    private var activeWindow: NSWindow? {
        guard let windowNumber else {
            return nil
        }

        return NSApp.windows.first { $0.windowNumber == windowNumber }
    }

    /// Ask only from the active, unobstructed editor after saves have been quiet for a
    /// few seconds. A new real write changes the task id and cancels/restarts this delay.
    private func requestAppReviewAfterQuietPeriod() async {
        guard appReviewPromptStore.isEligible() else { return }
        do {
            try await Task.sleep(for: AppReviewPromptStore.presentationDelay)
        } catch {
            return
        }
        #if DEBUG
        if AppReviewPromptStore.debugForcePrompt {
            AppReviewPromptStore.debugLog("quiet period ended; presentation ready = \(canPresentAppReviewPrompt)")
        }
        #endif
        guard !Task.isCancelled, canPresentAppReviewPrompt else { return }
        guard let viewController = activeWindow?.contentViewController else { return }
        guard appReviewPromptStore.claimPromptIfEligible() else { return }
        #if DEBUG
        if AppReviewPromptStore.debugForcePrompt {
            AppReviewPromptStore.debugLog("requesting StoreKit system sheet")
        }
        #endif
        AppStore.requestReview(in: viewController)
    }

    private var canPresentAppReviewPrompt: Bool {
        guard let window = activeWindow else { return false }
        let hasInAppObstruction = presentedAppModal != nil
            || isShowingQuickOpen
            || isShowingFindReplace
            || isShowingReadingInspector
            || isSearchFocused
            || sidebarDialog != nil
            || pdfExportErrorFileName != nil
            || rtfExportErrorFileName != nil
            || textExportErrorFileName != nil
            || htmlExportErrorFileName != nil
            || markdownSaveErrorFileName != nil
            || saveAsConflictTabTitle != nil
            || tabCloseDialog != nil
            || sidebarSwitchDialog != nil
            || defaultMarkdownApp.isPromptVisible
            || announcementStore.visible != nil
        return AppReviewPromptStore.canPresent(
            isApplicationActive: NSApp.isActive,
            isMainWindow: window.isMainWindow,
            hasAttachedSheet: window.attachedSheet != nil,
            hasModalWindow: NSApp.modalWindow != nil,
            hasInAppObstruction: hasInAppObstruction
        )
    }

    // MARK: - AI

    /// Ends whatever AI work is up for the document on screen: a review ends (undecided changes
    /// rejected; accepted ones stay and are recorded in History), then a request is cancelled and
    /// marks or a message are dropped.
    private func endAIForDocumentChange() {
        aiController.endReview()
        aiController.abandon()
    }

    /// The review overlay, while a review is up and the editor is in Write.
    @ViewBuilder
    private var aiReviewSurface: some View {
        if displayMode == .write, case .reviewing(let session) = aiController.state {
            AIReviewSurfaceRepresentable(
                composition: aiCompositionCache.composition(text: aiController.editor?.string ?? document.text,
                                                            session: session),
                currentID: session.currentID,
                pendingCount: session.pending.count,
                // The decision lives in the AI drawer now; nothing covers the editor's bottom.
                bottomObscured: 0,
                profile: displayProfile,
                editor: aiController.editor as? NSTextView,
                onCommand: { command in aiController.handle(command) }
            )
        }
    }

    /// The conversation for the document on screen (one per tab and document).
    private var activeConversation: AIConversation {
        aiConversations.conversation(for: activeConversationKey ?? AIConversationStore.Key(tab: UUID(), document: document.id))
    }

    private var activeConversationKey: AIConversationStore.Key? {
        guard let tab = tabStore.selectedTab else { return nil }
        return AIConversationStore.Key(tab: tab.id, document: tab.document.id)
    }

    /// Wires the document's conversation to this window's controller and editor, and drops the
    /// conversations of documents no longer open here (closed tabs, replaced documents).
    private func syncAIConversation() {
        let live = Set(tabStore.tabs.map { AIConversationStore.Key(tab: $0.id, document: $0.document.id) })
        aiConversations.keepOnly(live)
        guard activeConversationKey != nil else { return }
        let conversation = activeConversation
        conversation.attach(aiController)
        conversation.target = { [weak aiController] in
            guard let textView = aiController?.editor as? LineformTextView, textView.isEditable else { return nil }
            return AIConversation.Target(range: textView.selectedRange(), text: textView.string)
        }
        conversation.confirmWholeDocument = { [weak aiController] words, proceed in
            guard let provider = AIConnectionStore.shared.connectedProvider else { return }
            let alert = AskAICommand.confirmationAlert(
                words: words,
                recipient: WholeDocumentAIPolicy.recipient(for: provider, otherEndpoint: AIConnectionStore.shared.otherEndpoint)
            )
            let window = (aiController?.editor as? NSView)?.window
            if let window {
                alert.beginSheetModal(for: window) { response in
                    if response == .alertFirstButtonReturn { proceed() }
                }
            } else if alert.runModal() == .alertFirstButtonReturn {
                proceed()
            }
        }
    }

    /// Opens the right-side inspector on the AI drawer (Edit ▸ Ask AI…, the toolbar's AI
    /// button, the selection toolbar's Ask, or an AI action started from the context menu).
    private func showAIDrawer() {
        syncAIConversation()
        inspectorContent = .ai
        if !isShowingReadingInspector { isShowingReadingInspector = true }
    }

    /// The toolbar's AI button: an icon only (its title is for VoiceOver, help and the overflow menu).
    private var aiToolbarControl: some View {
        let isActive = isShowingReadingInspector && inspectorContent == .ai
        return Button {
            let next = EditorInspectorContent.toggled(.ai, isOpen: isShowingReadingInspector, showing: inspectorContent)
            if next.isOpen { syncAIConversation() }
            inspectorContent = next.content
            isShowingReadingInspector = next.isOpen
        } label: {
            Label {
                Text(AIConversationPresentation.toolbarTitle)
            } icon: {
                EditorToolbarIcon(systemImage: AIAskSymbol.name, usesDarkChrome: currentTheme.usesDarkChrome)
            }
        }
        .help(AIConversationPresentation.toolbarTitle)
        .accessibilityLabel(AIConversationPresentation.toolbarTitle)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - History

    /// What History edits: the live text view when there is one, else the document.
    private var historyEditorText: String {
        historyController.editor?.string ?? document.text
    }

    /// Sidebar tab clicks. History runs in Write mode, so entering it from Read or Split switches
    /// to Write first; any other tab leaves History mode.
    /// Returns whether the sidebar may stay on `tab`.
    private func selectSidebarTab(_ tab: OutlineSidebarTab) -> Bool {
        guard tab == .history else {
            historyController.exitHistoryMode()
            return true
        }
        // History mode and AI never overlap: a review ends (keeping what was accepted) first.
        endAIForDocumentChange()
        if displayMode != .write {
            displayMode = .write
        }
        return historyController.enterHistoryModeFromTab(text: historyEditorText)
    }

    /// View ▸ History: enters History mode with the sidebar showing its History tab, or leaves it.
    private func toggleHistoryFromMenu() {
        if historyController.isHistoryModeActive {
            historyController.exitHistoryMode()
            return
        }
        guard historyController.hasHistory else { return }
        // The sidebar follows `isHistoryModeActive` onto its History tab (and back afterwards).
        guard selectSidebarTab(.history) else { return }
        showSidebarIfHidden()
    }

    /// Add to History, and the first accepted AI review: History mode focused on passage `id`,
    /// with the sidebar shown on its History tab (it follows `isHistoryModeActive`).
    private func showHistory(focusing id: UUID) {
        // History mode and AI never overlap: a request or review ends, Mark's wash is dismissed,
        // and a message (the first-accept intro's) stays (`yieldToHistory`).
        aiController.yieldToHistory()
        if displayMode != .write {
            displayMode = .write
        }
        guard historyController.showPassage(id, text: historyEditorText) else { return }
        showSidebarIfHidden()
        focusEditorForHistory()
    }

    /// Opens the sidebar the way its toolbar toggle does — AppKit's `toggleSidebar:`, so it slides
    /// in — and only when it is hidden (a toggle on a shown sidebar would close it).
    private func showSidebarIfHidden() {
        guard !isShowingOutline else { return }
        // Nil-targeted: reaches the KEY window's split view controller, which is the requesting
        // window in every current trigger (a menu command, Add to History, an accepted review).
        NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
    }

    /// The sidebar's replacement field opened: until it closes, keys that reach the text view
    /// type nothing and leave nothing — they ask the field for focus (Esc closes it).
    private func historyReplacementFieldBegan() {
        historyController.alternativeFieldDidOpen()
        guard let textView = historyController.editor as? LineformTextView else { return }
        textView.historyReplacementFieldIsOpen = true
        textView.historyReplacementFieldHandler = { request in
            historyReplacementFieldSignal.send(request)
        }
    }

    private func historyReplacementFieldEnded() {
        let textView = historyController.editor as? LineformTextView
        textView?.historyReplacementFieldIsOpen = false
        // The handler captures this view; drop it with the field.
        textView?.historyReplacementFieldHandler = nil
        focusEditorForHistory()
    }

    /// History's keys (← → ↑ ↓ Esc) are the text view's: after the sidebar's replacement field
    /// closes, or History opens from a menu, the editor takes first responder back.
    private func focusEditorForHistory() {
        guard let view = historyController.editor as? NSView, let window = view.window,
              window.firstResponder !== view else { return }
        window.makeFirstResponder(view)
    }

    private func selectHistoryVersion(_ index: Int) {
        historyController.selectVersion(index, text: historyEditorText)
    }

    private func deleteHistoryVersion(_ index: Int) {
        historyController.deleteVersion(index, text: historyEditorText)
    }

    /// Ends a presentation started from this window, if one is showing.
    private func endPresentationOfThisWindow() {
        guard let presentation = PresentationWindowController.current, windowNumber != nil,
              presentation.documentWindowNumber == windowNumber else { return }
        presentation.end()
    }

    /// View ▸ Present: full screen on this window's screen, from the slide holding the top
    /// visible line (Read, the Split preview, or Write's editor).
    private func presentSlides() {
        flushDerivedRefresh()
        PresentationWindowController.present(
            text: document.text,
            startingAt: activeOutlineSourceRange?.location ?? 0,
            profile: displayProfile,
            documentDirectory: currentFileURL?.deletingLastPathComponent(),
            from: activeWindow
        )
    }

    private func resetTransientDocumentState() {
        // The outgoing document is still on screen here. A review ends FIRST, so its accepted
        // changes are recorded in the outgoing History before that History closes.
        endAIForDocumentChange()
        // The note on screen is going: so does its presentation.
        endPresentationOfThisWindow()
        // History mode leaves (its collapse lands on the outgoing text and undo stack) and the
        // outgoing history is stored.
        historyController.close(text: document.text)
        // A pending disk confirmation belongs to the outgoing document. Never let a later file
        // event for the incoming tab turn an earlier failed serialization into engagement.
        reloadController.discardPendingSourceWriteConfirmation()
        // Read-aloud belongs to the DOCUMENT, not the window. This is the single choke point every
        // document swap goes through (tab activate, tab close, sidebar open, cross-file open), and
        // `stop()` was wired only to `NSWindow.willCloseNotification` — so switching files kept
        // reading the previous document aloud to the end, with the menu's Pause/Stop acting on a
        // document no longer on screen. Dropped here for the same reason the stale scroll anchor is.
        speechController.stop()
        requestedSelection = NSRange(location: 0, length: 0)
        searchQuery = ""
        searchTags = []
        suggestedSearchTags = []
        searchMatches = []
        activeSearchIndex = nil
        replacementInsertions = []
        lastAnnouncedSearchSummary = nil
        isShowingFindReplace = false
        isReplaceFocused = false
        replaceText = ""
        requestedReplacement = nil
        isShowingQuickOpen = false
        quickOpenQuery = ""
        searchScope = .thisFile
        crossFileSearchModel.reset()
        // Drop the cross-mode scroll anchor so a mode switch in the incoming tab never restores
        // the previous document's reading position (activateSelectedTab calls this before setting
        // the tab's displayMode, so the onChange restore sees a cleared anchor).
        activeOutlineSourceRange = nil
        requestedScrollToTopRange = nil
        requestedSplitEditorScrollRange = nil
        requestedSplitPreviewScrollRange = nil
    }

    /// Locked spec behavior: after opening a cross-file result (or backing out), NO search
    /// residue may remain anywhere — empty query, no highlights, scope back to This File
    /// (which also dismisses the results page and, because search deactivates, the system
    /// scope bar), search focus resigned.
    private func clearAllSearchState() {
        searchQuery = ""
        searchTags = []
        suggestedSearchTags = []
        searchMatches = []
        activeSearchIndex = nil
        replacementInsertions = []
        lastAnnouncedSearchSummary = nil
        searchScope = .thisFile
        crossFileSearchModel.reset()
        isSearchFocused = false
        isSearchPresented = false
    }

    private func refreshSearchMatches(selectFirstWhenNeeded: Bool, navigatesToActiveMatch: Bool = true) {
        let matches = EditorSearchResolver.matches(in: document.text, query: searchQuery)
        searchMatches = matches

        let refresh = EditorSearchResolver.refreshState(
            currentActiveIndex: activeSearchIndex,
            matches: matches,
            selectFirstWhenNeeded: selectFirstWhenNeeded,
            navigatesToActiveMatch: navigatesToActiveMatch
        )
        activeSearchIndex = refresh.activeIndex

        if let requestedSelection = refresh.requestedSelection {
            if displayMode == .read {
                displayMode = .write
            }
            self.requestedSelection = requestedSelection
        }

        announceSearchStatus()
    }

    /// Speak "3 matches, result 1 of 3" when the in-file search result set or the active match
    /// changes.
    ///
    /// Sighted users read this off the match counter beside the field; without an announcement a
    /// VoiceOver user pressing Return in the search field hears nothing at all and cannot tell a
    /// jump from a dead end. It is posted as an `.announcementRequested` rather than attached to
    /// the editor's AX value, which is the document text (see `markdownEditor`). Announcements are
    /// dropped silently when VoiceOver is off, so this costs nothing in the common case.
    private func announceSearchStatus() {
        guard let summary = searchAccessibilitySummary else { return }
        // Only on CHANGE. `refreshSearchMatches` runs from the debounced derived refresh, so
        // leaving a query in the toolbar field and going back to writing re-posted the identical
        // "Search for foo. 3 matches. Result 1 of 3." after every typing pause — an unbounded
        // stream of duplicate announcements interrupting the typing echo for the whole session.
        guard summary != lastAnnouncedSearchSummary else { return }
        lastAnnouncedSearchSummary = summary
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: summary,
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
    }

    /// Kicks off (or re-kicks, debounced inside the model) an All Files scan against the
    /// current sidebar-scanned tree — the same entries ⌘K's QuickOpenPalette uses.
    private func updateCrossFileSearch() {
        crossFileSearchModel.search(
            query: searchWords,
            tags: searchTags.map(\.tag),
            entries: QuickOpenIndex.flatten(roots: fileBrowserStore.searchableRoots)
        )
    }

    /// Re-runs the All Files scan when the scanned roots change, but only while All Files is
    /// the active scope with a non-empty query — otherwise there is nothing to refresh.
    private func reissueCrossFileSearchIfActive() {
        if isSearchFocused || !searchTags.isEmpty { refreshTagIndex() }
        guard searchScope == .allFiles,
              !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !searchTags.isEmpty else {
            return
        }
        updateCrossFileSearch()
    }

    private func advanceToNextSearchMatch() {
        guard
            let next = EditorSearchResolver.nextIndex(
                after: activeSearchIndex,
                matchCount: searchMatches.count
            )
        else {
            return
        }
        selectSearchMatch(at: next)
    }

    private func selectSearchMatch(at index: Int) {
        guard searchMatches.indices.contains(index) else {
            return
        }

        activeSearchIndex = index
        if displayMode == .read {
            displayMode = .write
        }
        requestedSelection = searchMatches[index]
        announceSearchStatus()
    }

    private var statisticsText: String {
        EditorStatusFormatter.statisticsText(for: documentStatistics)
    }

    private var lastSavedDisplay: EditorStatusFormatter.LastSavedDisplay {
        EditorStatusFormatter.lastSavedDisplay(for: documentSaveStatus.savedAt(for: document.id))
    }

    private var isDocumentDirty: Bool {
        documentSaveStatus.isDirty(documentID: document.id, currentText: document.text)
    }

    private var statusIndicator: EditorStatusIndicator {
        EditorStatusFormatter.indicator(
            savedAt: documentSaveStatus.savedAt(for: document.id),
            isDirty: isDocumentDirty,
            flash: statusFlash
        )
    }

    private var statusAccessibilityLabel: String {
        EditorStatusFormatter.statusAccessibilityText(for: documentStatistics)
    }

    private func notificationMatchesActiveWindow(_ notification: Notification) -> Bool {
        guard let payload = notification.object as? LineformAppNotification.Payload else {
            return false
        }
        return payload.matches(windowNumber: windowNumber)
    }

    // MARK: - Print / PDF export

    /// Presents the standard print panel for the rich rendered document (white page, black ink,
    /// the reader's typography). Paper size, copies, and the OS "Save as PDF" come from the panel.
    ///
    /// The offscreen view is built once for `defaultExportPaperSize`. Prose and tables are live
    /// text and re-paginate to whatever paper the user picks in the panel, but rasterized mermaid/
    /// math images keep the width they were fit to — so changing paper size mid-print on a
    /// diagram-heavy document may scale those images slightly. Minor and cosmetic; Export as PDF,
    /// which fixes the paper before building the view, is unaffected.
    ///
    private func startSpeakingCurrentDocument(_ notification: Notification) {
        guard let payload = notification.object as? LineformAppNotification.Payload else { return }
        // The mapped extractor speaks the same words as before and records where each run came
        // from (with the start's base offset), so Read can highlight the spoken word.
        var map = SpeechTextExtractor.mapped(from: document.text, range: speechSourceRange(for: payload))
        // A caret with nothing to read after it (at the end): the whole document, as on iPhone.
        if payload.selectedRange?.length == 0,
           map.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            map = SpeechTextExtractor.mapped(from: document.text)
        }
        speechController.startSpeaking(map, documentText: document.text)
    }

    /// The source range to speak, per the start-point rule: selection → caret-to-end
    /// (Write/Split) → whole document (Read / no caret, nil).
    private func speechSourceRange(for payload: LineformAppNotification.Payload) -> NSRange? {
        let ns = document.text as NSString
        // In Read mode the selection range comes from the rendered preview text view
        // (rendered coordinates — markup stripped, images become attachments), while
        // `document.text` is in SOURCE coordinates. The two are not comparable, so a
        // Read-mode selection must never be used to substring source text (it would
        // speak the wrong passage or fail the bounds guard) — fall through to the
        // whole-document branch below. Write/Split selections ARE source-coordinate.
        if displayMode != .read, let range = payload.selectedRange, range.length > 0, NSMaxRange(range) <= ns.length {
            return range
        }
        if displayMode != .read, let range = payload.selectedRange, range.location <= ns.length {
            return NSRange(location: range.location, length: ns.length - range.location)
        }
        return nil
    }

    /// Styled export/print pre-flight: if the document references local images the app can't
    /// currently read, present ONE NSOpenPanel (its `message` is the whole explanation; Cancel =
    /// "continue without") so the user can grant access to include them. Retains the granted
    /// security scopes for the duration of `perform`, then releases them. In-scope documents (the
    /// common case) never see a prompt.
    private func withImageAccessGrantsIfNeeded(documentDirectory: URL?, perform: () -> Void) {
        let unresolved = ImageExportPreflight.unresolvedLocalReferences(
            in: document.text, documentDirectory: documentDirectory)
        var granted: [URL] = []
        if !unresolved.isEmpty {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.prompt = String(localized: "Grant Access")
            // The plural is a catalog variation, not a `+ "s"` in the format string: a
            // concatenated suffix is untranslatable (no other language pluralizes by appending
            // one letter to the noun), and it left the catalog holding a `%@` placeholder that
            // carried no meaning of its own.
            panel.message = String(localized: "This document uses \(unresolved.count) images stored outside the folders Lineform can access. Choose the folder or files to include them in the PDF, or Cancel to export without them.")
            if panel.runModal() == .OK {
                for url in panel.urls where url.startAccessingSecurityScopedResource() {
                    granted.append(url)
                }
            }
        }
        defer { granted.forEach { $0.stopAccessingSecurityScopedResource() } }
        perform()
    }

    private func printCurrentDocument() {
        // Print renders the document the way Read mode does (the "Styled" preset uses the user's
        // selected reading profile at document size) — printing what you read, not the raw source.
        let dir = currentFileURL?.deletingLastPathComponent()
        withImageAccessGrantsIfNeeded(documentDirectory: dir) {
            DocumentExportRenderer.runInteractivePrint(
                text: document.text,
                profile: readingProfileStore.activeProfile,
                paper: defaultExportPaperSize,
                preset: .styled,
                documentDirectory: dir
            )
        }
    }

    /// File ▸ Save As… — retargets the document's own .md file. Markdown only: every other
    /// format is File ▸ Export As, which writes a COPY and leaves this document alone.
    private func saveAsDocument() {
        let savingTabID = tabStore.selectedTabID
        let previousURL = currentFileURL
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        let base = currentFileURL?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled")
        panel.nameFieldStringValue = "\(base).md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        // A hidden iCloud root must not remain the implied destination for a new file. This only
        // proposes a local/workspace folder; the native panel still lets the writer explicitly
        // navigate to iCloud or any other permitted destination.
        if currentFileURL == nil {
            panel.directoryURL = NewDocumentSaveLocation.preferredDirectory(
                showICloudInSidebar: settings.showICloudInSidebar,
                workspaceURL: fileBrowserStore.workspaceURL,
                documentsDirectory: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            )
        }

        let write: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            // The panel's own "Replace?" warning is about the file on DISK; it says nothing about
            // that file also being open in another tab, whose stale snapshot would autosave right
            // back over whatever we write here. Refuse and name the tab instead of clobbering.
            // Checked against EVERY window's tabs, not just this one's: the other window has no idea
            // its file was rewritten, so a cross-window save is the same data loss. Export needs no
            // such guard — .html/.pdf/.rtf are not openable document types, so no tab holds one.
            if let conflictingTab = SaveAsConflict.conflictingTabTitle(
                destination: url, tabs: EditorTabStore.allOpenTabs, activeTabID: tabStore.selectedTabID) {
                saveAsConflictTabTitle = conflictingTab
                return
            }
            // A real macOS "Save As": drive the backing document's own save-as so the write goes
            // through the FileDocument machinery (recordWrite → the savedAt observer re-points the
            // reload watcher and currentFileURL), and AppKit retargets NSDocument.fileURL — so the
            // open document (and an Untitled one) actually BECOMES this file, autosave following it.
            // A raw Data.write would leave the in-app document detached from the file on disk.
            if let backingDocument = activeWindow?.windowController?.document as? NSDocument {
                let fileType = LineformDocument.contentType(for: url).identifier
                backingDocument.save(to: url, ofType: fileType, for: .saveAsOperation) { error in
                    if error != nil {
                        markdownSaveErrorFileName = url.lastPathComponent
                    } else {
                        if let savingTabID {
                            tabStore.updateFileURL(url, forTabID: savingTabID)
                        }
                        // History follows a Save As to the file the document now lives in.
                        if savingTabID == tabStore.selectedTabID {
                            if let previousURL {
                                historyController.fileMoved(from: previousURL, to: url)
                            } else {
                                historyController.documentGotFile(url, text: document.text)
                            }
                        }
                        confirmExplicitSourceWrite()
                    }
                }
            } else {
                do {
                    try Data(document.text.utf8).write(to: url, options: .atomic)
                    MacChangeMarks.noteWrite(document.text, to: url)
                    confirmExplicitSourceWrite()
                } catch {
                    markdownSaveErrorFileName = url.lastPathComponent
                }
            }
        }

        if let window = activeWindow {
            panel.beginSheetModal(for: window, completionHandler: write)
        } else {
            write(panel.runModal())
        }
    }

    /// File ▸ Export As ▸ … — writes a COPY in the chosen format. The open document is never
    /// retargeted and never marked dirty.
    private func exportDocument(_ format: ExportFormat) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        let base = currentFileURL?.deletingPathExtension().lastPathComponent ?? String(localized: "Untitled")
        let controller = ExportPanelController(
            panel: panel,
            baseName: base,
            format: format,
            paperTitles: ExportPaperSize.allCases.map(\.displayName),
            selectedPaper: ExportPaperSize.allCases.firstIndex(of: defaultExportPaperSize) ?? 0
        )

        let write: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let paperIndex = controller.paperPopup.indexOfSelectedItem
            let paper = ExportPaperSize.allCases.indices.contains(paperIndex)
                ? ExportPaperSize.allCases[paperIndex] : .usLetter
            let dir = currentFileURL?.deletingLastPathComponent()

            switch format {
            case .html:
                // The <title> is the document's own name, not the export destination's — the user
                // may be naming the .html file something else entirely.
                let data = DocumentExportRenderer.htmlData(text: document.text, title: base)
                do {
                    // Atomic: a failed write leaves no partial file, and any file being
                    // overwritten survives intact unless the write fully succeeds.
                    try data.write(to: url, options: .atomic)
                } catch {
                    htmlExportErrorFileName = url.lastPathComponent
                }
            case .pdf, .styledPDF:
                let preset: ExportTypographyPreset = (format == .styledPDF) ? .styled : .standard
                // NSPrintOperation writes straight to its target, so a mid-write failure (disk full,
                // render error, crash) would leave a truncated PDF — and when overwriting, it would
                // have already destroyed the file that was there. Staging the render and moving it
                // into place on success means a failed export leaves the destination untouched.
                let runExport = {
                    let succeeded = DocumentExportRenderer.writePDFAtomically(
                        text: document.text,
                        profile: readingProfileStore.activeProfile,
                        paper: paper,
                        preset: preset,
                        documentDirectory: dir,
                        to: url
                    )
                    if !succeeded {
                        pdfExportErrorFileName = url.lastPathComponent
                    }
                }
                if format == .styledPDF {
                    withImageAccessGrantsIfNeeded(documentDirectory: dir, perform: runExport)
                } else {
                    runExport()
                }
            case .rtf:
                do {
                    let data = try DocumentExportRenderer.rtfData(for: document, profile: readingProfileStore.activeProfile, paper: paper)
                    try data.write(to: url, options: .atomic)
                } catch {
                    rtfExportErrorFileName = url.lastPathComponent
                }
            case .plainText:
                // The iPhone's Export Plain Text (owner, 2026-11-28): a copy without the Markdown
                // marks; the document itself is never rewritten (Convert to Plain Text does that).
                do {
                    let data = Data(MarkdownPlainTextConverter.plainText(from: document.text).utf8)
                    try data.write(to: url, options: .atomic)
                } catch {
                    textExportErrorFileName = url.lastPathComponent
                }
            }
        }

        if let window = activeWindow {
            panel.beginSheetModal(for: window, completionHandler: write)
        } else {
            write(panel.runModal())
        }
    }

    /// Defaults to whichever offered paper best matches the system's default (A4 in most of the
    /// world, Letter in the US/Canada). Compared on portrait dimensions so a landscape default
    /// printer isn't misread.
    private var defaultExportPaperSize: ExportPaperSize {
        ExportPaperSize.closest(toPortrait: NSPrintInfo.shared.paperSize)
    }

    private func notificationPayloadValue(_ notification: Notification) -> String? {
        (notification.object as? LineformAppNotification.Payload)?.value
    }

    private func notificationPayloadSelectedRange(_ notification: Notification) -> NSRange? {
        (notification.object as? LineformAppNotification.Payload)?.selectedRange
    }

    private func convertDocumentTextFormat(to format: LineformTextFormat, selectedRange: NSRange?) {
        // A wholesale rewrite: a running request's reply or a review would aim at the old text.
        aiController.abandon()
        historyController.exitHistoryMode()
        defer {
            // A wholesale rewrite of the text that is not reported edit by edit.
            historyController.noteWholeTextReplacement()
        }
        switch format {
        case .markdown:
            requestedSelection = document.restoreConvertedMarkdown()
        case .plainText:
            requestedSelection = document.convertMarkdownToPlainText(selectedRange: selectedRange)
        }
        LineformTextFormatMenuState.shared.setTextFormat(document.textFormat)
        // Format conversion is a discrete command whose result the user expects settled at
        // once — refresh outline/count/search for the converted text immediately.
        recomputeDerivedNow(for: document.text)
    }

    @ViewBuilder
    private func toolbarControl(for action: EditorToolbarAction) -> some View {
        switch action {
        case .readingExperience:
            let isActive = toolbarActionIsActive(action)
            Button {
                handleToolbarAction(action)
            } label: {
                // A real Label (title + icon), NOT the bare icon view: the toolbar shows the
                // icon as before, but the native "»" overflow popover renders the item from its
                // label — a bare icon view appeared there as a tiny orphaned "Aa" glyph, while
                // a Label gets a proper "Reading Experience" menu row.
                Label {
                    Text(action.title)
                } icon: {
                    EditorToolbarIcon(
                        systemImage: action.systemImage,
                        usesDarkChrome: currentTheme.usesDarkChrome
                    )
                }
            }
            .help(toolbarHelp(for: action))
            .accessibilityLabel(action.title)
            .accessibilityAddTraits(isActive ? .isSelected : [])
        }
    }

    private func handleToolbarAction(_ action: EditorToolbarAction) {
        switch action {
        case .readingExperience:
            let next = EditorInspectorContent.toggled(.readingExperience, isOpen: isShowingReadingInspector,
                                                      showing: inspectorContent)
            inspectorContent = next.content
            isShowingReadingInspector = next.isOpen
        }
    }

    private func setReadingInspectorVisible(_ isVisible: Bool) {
        // Opening it (the menu, the mode control) shows the Reading Experience panel.
        if isVisible { inspectorContent = .readingExperience }
        guard isShowingReadingInspector != isVisible else {
            return
        }

        isShowingReadingInspector = isVisible
    }


    private func toolbarActionIsActive(_ action: EditorToolbarAction) -> Bool {
        EditorToolbarPressedState.isActive(
            action,
            isShowingReadingInspector: isShowingReadingInspector && inspectorContent == .readingExperience
        )
    }

    private func toolbarHelp(for action: EditorToolbarAction) -> String {
        switch action {
        case .readingExperience:
            return action.title
        }
    }
}

private extension View {
    /// Binds the search field's focus state where supported. `searchFocused` is
    /// macOS 15+, so on macOS 14 this is a no-op: search still works via
    /// `.searchable`, only the programmatic focus binding is inactive.
    @ViewBuilder
    func searchFocusedCompat(_ binding: FocusState<Bool>.Binding) -> some View {
        if #available(macOS 15.0, *) {
            searchFocused(binding)
        } else {
            self
        }
    }
}

struct TabCloseDialog: Identifiable {
    let id = UUID()
    let tabID: UUID
    let tabTitle: String
    let owningWindow: NSWindow?
}

/// Where a sidebar click should put the file. A plain click replaces the current tab's
/// document; Command-click and the context menu ask for the additive destinations.
enum SidebarOpenIntent {
    case replaceCurrent
    case newTab
    case newWindow
}

/// A sidebar switch waiting on the unsaved-changes answer for the tab it would replace.
/// Carries the caller's "it landed here" continuation, which must still run after the answer —
/// a cross-file search result clears its results list through it.
struct SidebarSwitchDialog: Identifiable {
    let id = UUID()
    let url: URL
    let tabTitle: String
    var whenOpenedHere: () -> Void = {}
}

/// An AI action chosen in Split runs in Write: the editor switches to Write as the request
/// starts. Bundled as a modifier for the same type-checker-budget reason as the others here.
private struct AIActionModeHandlers: ViewModifier {
    @ObservedObject var aiController: AIActionController
    @Binding var displayMode: EditorDisplayMode

    func body(content: Content) -> some View {
        content
            .onChange(of: aiController.state) { _, state in
                switch state {
                case .running, .reviewing, .marking:
                    if displayMode == .split { displayMode = .write }
                case .idle, .message, .answer:
                    break
                }
            }
    }
}

/// Edit ▸ Ask AI… for this window (`AskAICommand`): the command, and the menu's enabled state
/// tracking the key window. The state is published when the editor appears (and once more on the
/// next turn, when the editor view is wired), when it changes, and when the window becomes key:
/// at launch with an AI already connected the item is enabled without a click first. Bundled as
/// a modifier for the same type-checker-budget reason as `HistoryMenuHandlers`.
struct AskAIMenuHandlers: ViewModifier {
    let windowNumber: Int?
    /// Opens the AI drawer (Edit ▸ Ask AI…, the selection toolbar's Ask).
    let openDrawer: () -> Void
    @ObservedObject var aiController: AIActionController
    @ObservedObject var historyController: DocumentHistoryController
    @ObservedObject var connectionStore: AIConnectionStore
    let displayMode: EditorDisplayMode
    /// The document has text to send (`AskAICommand.hasText`).
    let documentHasText: Bool
    let isKeyWindow: () -> Bool

    private var isEnabled: Bool {
        AskAICommand.isEnabled(isConnected: connectionStore.isConnected,
                               isHistoryModeActive: historyController.isHistoryModeActive,
                               state: aiController.state, displayMode: displayMode,
                               isEditable: (aiController.editor as? NSTextView)?.isEditable ?? false,
                               hasText: documentHasText)
    }

    private func publish() {
        if isKeyWindow() { LineformAIMenuState.shared.setCanAskAI(isEnabled) }
    }

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.askAI.name)) { notification in
                guard let payload = notification.object as? LineformAppNotification.Payload,
                      payload.matches(windowNumber: windowNumber), isEnabled else { return }
                openDrawer()
            }
            .onAppear {
                publish()
                // The editor view is wired to the controller as it is made, which can follow this.
                DispatchQueue.main.async { publish() }
            }
            .onChange(of: isEnabled) { _, _ in publish() }
            .onChange(of: windowNumber) { _, _ in publish() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                guard let number = windowNumber, (notification.object as? NSWindow)?.windowNumber == number else { return }
                LineformAIMenuState.shared.setCanAskAI(isEnabled)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
                guard let window = notification.object as? NSWindow, let number = windowNumber,
                      window.windowNumber == number, window.isKeyWindow else { return }
                LineformAIMenuState.shared.setCanAskAI(false)
            }
    }
}

/// View ▸ History for this window: the command, and the menu's enabled state tracking the key
/// window's document. Bundled as a modifier for the same type-checker-budget reason as
/// `SpeechNotificationHandlers`.
private struct HistoryMenuHandlers: ViewModifier {
    let windowNumber: Int?
    @ObservedObject var historyController: DocumentHistoryController
    let isKeyWindow: () -> Bool
    let toggleHistory: () -> Void
    /// Add to History and the first accepted AI review ask to show History on a passage.
    let showHistory: (UUID) -> Void

    /// Identifies THIS view's show-History hook, so its disappear clears only its own.
    @State private var handlerOwner = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                // Deferred a turn: the request fires from inside the controller's add / the AI
                // review's end, which must finish before History mode starts.
                historyController.setShowHistoryHandler(owner: handlerOwner) { id in
                    DispatchQueue.main.async { showHistory(id) }
                }
            }
            // The hook captures the whole editor view (every @StateObject, this controller
            // included): a retain cycle until it is cleared.
            .onDisappear {
                historyController.clearShowHistoryHandler(owner: handlerOwner)
            }
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.showHistory.name)) { notification in
                guard let payload = notification.object as? LineformAppNotification.Payload,
                      payload.matches(windowNumber: windowNumber) else { return }
                toggleHistory()
            }
            .onChange(of: historyController.hasHistory) { _, hasHistory in
                if isKeyWindow() {
                    LineformHistoryMenuState.shared.setHasHistory(hasHistory)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                guard let number = windowNumber, (notification.object as? NSWindow)?.windowNumber == number else { return }
                LineformHistoryMenuState.shared.setHasHistory(historyController.hasHistory)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
                // Closing the key window leaves View ▸ History disabled until the next key window
                // reports its own state (as File ▸ Rename/Delete do).
                guard let window = notification.object as? NSWindow, let number = windowNumber,
                      window.windowNumber == number, window.isKeyWindow else { return }
                LineformHistoryMenuState.shared.setHasHistory(false)
            }
    }
}

/// View ▸ Present for this window: the command, and the menu's enabled state while this window is
/// key. Closing the window ends its presentation. Bundled as a modifier for the same
/// type-checker-budget reason as `HistoryMenuHandlers`.
private struct PresentMenuHandlers: ViewModifier {
    let windowNumber: Int?
    let noteHasSlides: Bool
    /// Also keeps Format ▸ Convert to Markdown's enabled state for the key window.
    let noteOffersMarkdown: Bool
    let isKeyWindow: () -> Bool
    let present: () -> Void
    let endPresentation: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.present.name)) { notification in
                guard let payload = notification.object as? LineformAppNotification.Payload,
                      payload.matches(windowNumber: windowNumber), noteHasSlides else { return }
                present()
            }
            .onChange(of: noteHasSlides, initial: true) { _, hasSlides in
                if isKeyWindow() { LineformPresentMenuState.shared.setCanPresent(hasSlides) }
            }
            .onChange(of: noteOffersMarkdown, initial: true) { _, offers in
                if isKeyWindow() { LineformTextFormatMenuState.shared.setCanConvertNotes(offers) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                guard let number = windowNumber, (notification.object as? NSWindow)?.windowNumber == number else { return }
                LineformPresentMenuState.shared.setCanPresent(noteHasSlides)
                LineformTextFormatMenuState.shared.setCanConvertNotes(noteOffersMarkdown)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
                guard let window = notification.object as? NSWindow, let number = windowNumber,
                      window.windowNumber == number else { return }
                endPresentation()
                if window.isKeyWindow {
                    LineformPresentMenuState.shared.setCanPresent(false)
                    LineformTextFormatMenuState.shared.setCanConvertNotes(false)
                }
            }
    }
}

/// Re-runs the cross-file search when either scanned root changes. Bundled as a modifier so
/// EditorContainerView's very large `body` expression takes only one added modifier rather
/// than two `.onChange`s inline (which pushed the type-checker over its budget).
/// Wires the three Edit ▸ Speech notifications (Start Speaking / Pause·Resume / Stop) plus the
/// menu-state sync for this window's `SpeechController`. Bundled as a modifier for the same
/// type-checker-budget reason as `ReissueCrossFileSearchOnRootChange`.
private struct SpeechNotificationHandlers: ViewModifier {
    let windowNumber: Int?
    @ObservedObject var speechController: SpeechController
    let isKeyWindow: () -> Bool
    let startSpeaking: (Notification) -> Void
    let highlightsSpokenWord: Bool
    let toggleWordHighlight: () -> Void

    private func matchesActiveWindow(_ notification: Notification) -> Bool {
        guard let payload = notification.object as? LineformAppNotification.Payload else {
            return false
        }
        return payload.matches(windowNumber: windowNumber)
    }

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.startSpeaking.name)) { notification in
                guard matchesActiveWindow(notification) else { return }
                startSpeaking(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.pauseResumeSpeech.name)) { notification in
                guard matchesActiveWindow(notification) else { return }
                speechController.pauseOrResume()
            }
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.stopSpeech.name)) { notification in
                guard matchesActiveWindow(notification) else { return }
                speechController.stop()
            }
            .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.toggleWordHighlight.name)) { notification in
                guard matchesActiveWindow(notification) else { return }
                toggleWordHighlight()
            }
            .onChange(of: highlightsSpokenWord, initial: true) { _, isOn in
                if isKeyWindow() { LineformSpeechMenuState.shared.setHighlightsSpokenWord(isOn) }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                if isKeyWindow() { LineformSpeechMenuState.shared.setHighlightsSpokenWord(highlightsSpokenWord) }
            }
            .onChange(of: speechController.state) { _, newState in
                if isKeyWindow() {
                    LineformSpeechMenuState.shared.setState(newState)
                }
            }
    }
}

/// A tag token in the toolbar search: notes carrying it are the only ones searched.
struct EditorSearchTag: Identifiable, Hashable {
    let tag: String
    var id: String { MarkdownTags.key(tag) }
}

/// The toolbar search's observers, as one modifier (see the call site).
private struct SearchFieldObservers: ViewModifier {
    let query: String
    let tags: [EditorSearchTag]
    let tagCounts: [MarkdownTagCount]
    let scope: EditorSearchScope
    let isFocused: Bool
    let onQuery: () -> Void
    let onTags: () -> Void
    let onTagCounts: () -> Void
    let onScope: (EditorSearchScope) -> Void
    let onFocus: (Bool) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: query) { _, _ in onQuery() }
            .onChange(of: tags) { _, _ in onTags() }
            .onChange(of: tagCounts) { _, _ in onTagCounts() }
            .onChange(of: scope) { _, newScope in onScope(newScope) }
            .onChange(of: isFocused) { _, focused in onFocus(focused) }
    }
}

private struct ReissueCrossFileSearchOnRootChange: ViewModifier {
    let iCloudRoot: OutlineFileRoot
    let workspaceRoots: [OutlineFileRoot]
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: iCloudRoot) { _, _ in action() }
            .onChange(of: workspaceRoots) { _, _ in action() }
    }
}

/// A removed workspace's security scope stays held while a tab in this window has a file under
/// it; each change to the tabs' files lets the store release the scopes no tab reads under now.
private struct ReleaseWorkspaceScopesOnTabChange: ViewModifier {
    let tabFileURLs: [URL?]
    let release: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: tabFileURLs) { _, _ in release() }
    }
}

/// Re-asserts the themed window chrome after the two hierarchy rebuilds that can make AppKit
/// reset it: the tab bar appearing/disappearing and the sidebar column collapsing/expanding.
///
/// The window APPEARANCE is healed deterministically by `WindowChromeReader.ChromeView`'s
/// direct `window.appearance` observation — this modifier does not race that and must never be
/// grown back into a timing-based re-assert (a next-tick + 0.35s pair used to chase the
/// sidebar's mid-animation reset and still lost; see the ChromeView comment for why the drift
/// is invisible to `viewDidChangeEffectiveAppearance`). What remains here covers the rest of
/// `EditorWindowChrome.apply` — notably the window `backgroundColor` that paints the nav band —
/// which no observation watches.
private struct ReassertWindowChromeOnHierarchyRebuild: ViewModifier {
    let isShowingOutline: Bool
    let shouldShowTabBar: Bool
    let apply: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: shouldShowTabBar) { _, _ in
                DispatchQueue.main.async { apply() }
            }
            .onChange(of: isShowingOutline) { _, _ in
                DispatchQueue.main.async { apply() }
            }
    }
}

/// The export/save write-failure alerts are identical apart from their title and which piece of
/// state drives them. Extracted into one modifier both to remove four copies of the same block and
/// because four inline `.alert`s in `body` exceeded the type-checker's budget — that fails the
/// BUILD, not just readability.
private struct WriteFailureAlert: ViewModifier {
    let title: String
    @Binding var fileName: String?

    func body(content: Content) -> some View {
        content.alert(
            title,
            isPresented: Binding(
                get: { fileName != nil },
                set: { if !$0 { fileName = nil } }
            ),
            presenting: fileName
        ) { _ in
            Button("OK", role: .cancel) { fileName = nil }
        } message: { name in
            Text("Lineform couldn\u{2019}t write \u{201C}\(name)\u{201D}. Choose a different location and try again.")
        }
    }
}

/// The AI drawer's observers on the editor window: a replaced or closed document's conversation
/// goes with it, an AI action started anywhere (the context menu, Another Word) opens the drawer
/// on it, and a disconnect closes the drawer.
private struct AIDrawerObservers: ViewModifier {
    let documentKeys: [String]
    let aiState: AIActionController.State
    let isConnected: Bool
    let syncConversation: () -> Void
    let aiActionStarted: () -> Void
    let disconnected: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: documentKeys) { _, _ in syncConversation() }
            .onAppear { syncConversation() }
            .onChange(of: aiState) { _, state in
                if case .running = state { aiActionStarted() }
            }
            .onChange(of: isConnected) { _, connected in
                if !connected { disconnected() }
            }
    }
}
