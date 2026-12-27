import LineformCore
import StoreKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The full-screen document. A normal launch opens a blank document; there is no bar across the
/// top of the text, and the page colour runs edge to edge under the status bar and home
/// indicator. The editor still resizes for the keyboard (only the container safe area is ignored).
///
/// The Write / Read / Preview pill (`ModeSwitch`) floats at the top centre, inside the safe area,
/// over the page. The mode is kept with the scene; a switch keeps the passage at the top of the
/// page (`ModePositionKeeper`), and ⌘E toggles Write and Read as on the Mac.
///
/// After iOS ends the app, the next launch reopens the document that was open: `@SceneStorage`
/// keeps a bookmark to its file, and the system discards it when the user force-quits, so a
/// normal launch is blank. Leaving the foreground (inactive or background) saves at once.
///
/// The reading profile comes from the per-device `ReadingProfileStore`, observed here, so a
/// profile change (the Styling sheet, roadmap step 7) re-applies to the editor without a relaunch.
/// What the page draws with is that profile with Automatic Dark Mode applied for the iPhone's
/// appearance (`AppSettings.displayProfile`, the Mac's rule): the colour scheme comes from the
/// trait collection's `userInterfaceStyle`, so the page re-renders when the appearance changes.
struct DocumentScreen: View {
    var document: OpenDocument
    @ObservedObject var profileStore: ReadingProfileStore
    /// The Files section's store. One for the app's lifetime, so a Workspace folder's access
    /// outlives the word menu.
    var files: FilesStore
    /// The Settings section's values: Automatic Dark Mode and the spelling switch apply here.
    @ObservedObject var settings: AppSettings
    /// The announcement card's store (`PhoneAnnouncementStore.shared` in the app).
    @ObservedObject var announcements: PhoneAnnouncementStore
    /// When to ask for the App Store review sheet (`PhoneReviewPromptStore.shared` in the app,
    /// inert in the test host).
    @ObservedObject var reviewPrompt: PhoneReviewPromptStore
    /// Check for Updates: its result shows here as the quiet notice when no alert could come up.
    @ObservedObject var updateCommand: PhoneUpdateCommand
    @Environment(\.colorScheme) private var colorScheme
    /// The phone's real Light/Dark setting, from the window (`SystemAppearanceReader`). The
    /// screen's own colour scheme follows the theme (for the status bar), so `colorScheme` stops
    /// reporting the phone once that applies; it stands in only until the window is known.
    @StateObject private var systemAppearance: SystemAppearance
    private var systemStyle: UIUserInterfaceStyle { systemAppearance.style ?? UIUserInterfaceStyle(colorScheme) }
    /// The phone's own Increase Contrast, which holds the Styling sheet's row on.
    @ObservedObject private var systemContrast = SystemContrast.shared
    private var profile: ReadingProfile {
        settings.displayProfile(
            profileStore.activeProfile, userInterfaceStyle: systemStyle,
            systemIncreasesContrast: systemContrast.increasesContrast
        )
    }
    @State private var isShowingMenu = false
    /// A close has begun and not yet finished (`closeWordMenu`): the page already takes touches.
    @State private var isMenuClosing = false
    /// The slide-over: 0 the page fills the screen, 1 the card sits at the strip with the words
    /// out (`MenuSlideOver`).
    @State private var menuReveal: CGFloat = 0
    /// Bumped by every menu move, so a close that a newer move overtook does not finish.
    @State private var menuMotion = 0
    /// Where the writer is in the word menu: fresh for every ⋯ open, kept after a card opens a
    /// document so the ← at the bottom left can reopen the menu exactly there.
    @State private var menuSession = WordMenuSession()
    /// The session the ← reopens, while it shows (nil: no ←).
    @State private var resumeSession: WordMenuSession?
    /// Hides the ← after `resumeButtonDuration` (never while VoiceOver runs).
    @State private var resumeHideTask: Task<Void, Never>?
    @State private var isShowingStyling = false
    /// Write, Read or Preview. Kept with the scene, so a Preview restored after iOS ended the app
    /// opens in Preview; a new scene starts in Write.
    @SceneStorage("displayMode") private var storedDisplayMode: EditorDisplayMode = .write
    /// The mode on screen: the stored one, adopted on appear, then every switch (written back to
    /// the scene). Plain state as well, because a screen hosted outside a SwiftUI scene (a test)
    /// has no scene storage to write to.
    @State private var shownDisplayMode: EditorDisplayMode?
    private var displayMode: EditorDisplayMode { shownDisplayMode ?? storedDisplayMode }
    /// Records the position at a mode switch and restores it on the new surface.
    @State private var positionKeeper = ModePositionKeeper()
    /// Preview's linked scrolling, linked by default.
    @State private var linkedScroll = LinkedScroll()
    /// The link button's state (mirrors `linkedScroll.isLinked`, which SwiftUI does not observe).
    @State private var arePanesLinked = true
    /// The image line whose Reconnect pill opened the image picker, and the source the Read view
    /// had rendered it from: a pick that returns after the text changed is refused.
    @State private var reconnectRange: NSRange?
    @State private var reconnectRenderedText: String?
    @State private var isPickingReconnectImage = false
    /// Export, Print, Share and read aloud for the open document. Made once, on first appear, so
    /// re-creating this view never makes a second speech controller.
    @State private var exportCommands: ExportCommands?
    @SceneStorage("openDocumentBookmark") private var openDocumentBookmark = ""
    /// The older form, a path. Read once for a scene stored before bookmarks, then cleared.
    @SceneStorage("openDocumentPath") private var legacyOpenDocumentPath = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// First run (roadmap step 11): decided once, then latched off for the session by a restored
    /// scene, an opened document or finishing (`FirstRunPresentation`); it never comes back.
    @State private var firstRun: FirstRunPresentation
    /// Whether `onAppear` has checked the restored scene against first run yet.
    @State private var hasCheckedFirstRunRestore = false
    /// The selection row and comment field over the bottom of the page (spec §5.5). While either
    /// shows, it replaces the bottom-right buttons.
    @StateObject private var selection: SelectionController
    /// The announcement sheet on screen.
    @State private var presentedAnnouncement: Announcement?
    /// What's New is still owed this launch (decided at launch; it waits for an idle page).
    @State private var whatsNewPending: Bool
    /// What's New is on screen.
    @State private var isShowingWhatsNew = false
    /// Its review step may follow (decided when it comes up).
    /// The keyboard is up: no announcement sheet comes up over typing.
    @State private var isKeyboardUp = false
    /// This launch still owes the keyboard on its blank page (`LaunchKeyboard`): decided once.
    @State private var launchKeyboardOwed: Bool
    /// The launch restore has finished, so a reopened document is in.
    @State private var isLaunchPrepared = false
    /// The page's find bar is up: the ⋯ button steps aside until it closes (owner, 2026-11-28).
    @State private var isFindBarUp = false
    /// The page name's Rename… (`DocumentNameTag`), shown with Files' own alerts.
    @State private var pageFileActions = FilesItemActions()
    /// Files' + ▸ Scan: the camera, the reading and the new note (iPhone only).
    @State private var scanFlow: ScanFlow
    /// ⋯ ▸ Present: the slides over the whole screen, while they show.
    @State private var slides: SlidesPresentation?
    /// The background check of whether the text has slides, after it settles (`SlidesAvailability`).
    @State private var slidesCheck: Task<Void, Never>?

    /// The quiet notice over the bottom of the page, if any: a failed save, else an image that
    /// could not be written beside the document, else a Check for Updates result whose alert
    /// could not come up.
    private var noticeMessage: String? {
        if document.saveFailed { return String(localized: "Couldn’t save this document. Your text is still here.") }
        if let exportFailure = exportCommands?.failureNotice { return exportFailure }
        if document.imageSaveFailed { return String(localized: "Can't save images beside this document.") }
        if let openNotice = document.openNotice { return openNotice }
        if let updateNotice = updateCommand.notice { return updateNotice }
        if let spellingNotice = selection.spellingNotice { return spellingNotice }
        return nil
    }

    /// `initialMode` is the mode of a scene with nothing stored: Write in the app; tests start
    /// elsewhere. `showsFirstRun` is the launch's answer from `FirstRunGate.shouldShowAtLaunch`,
    /// `opensKeyboardAtLaunch` the one from `LaunchKeyboard.isOwed`.
    init(
        document: OpenDocument,
        profileStore: ReadingProfileStore,
        files: FilesStore = .shared,
        settings: AppSettings = .shared,
        announcements: PhoneAnnouncementStore = .shared,
        reviewPrompt: PhoneReviewPromptStore = .shared,
        updateCommand: PhoneUpdateCommand = .shared,
        initialMode: EditorDisplayMode = .write,
        showsFirstRun: Bool = false,
        showsWhatsNew: Bool = false,
        opensKeyboardAtLaunch: Bool = false,
        selection: SelectionController? = nil,
        systemAppearance: SystemAppearance? = nil
    ) {
        self.document = document
        self.profileStore = profileStore
        self.files = files
        self.settings = settings
        self.announcements = announcements
        self.reviewPrompt = reviewPrompt
        self.updateCommand = updateCommand
        _storedDisplayMode = SceneStorage(wrappedValue: initialMode, "displayMode")
        _firstRun = State(initialValue: FirstRunPresentation(launchWantsFirstRun: showsFirstRun))
        _whatsNewPending = State(initialValue: showsWhatsNew)
        _launchKeyboardOwed = State(initialValue: opensKeyboardAtLaunch)
        _selection = StateObject(wrappedValue: selection ?? SelectionController())
        _scanFlow = State(initialValue: ScanFlow(document: document))
        _systemAppearance = StateObject(wrappedValue: systemAppearance ?? SystemAppearance())
    }

    private var presentsFirstRun: Bool {
        guard firstRun.isShowing else { return false }
        // Before `onAppear` latches the decision, a stored scene already hides first run, so a
        // restored document never flashes it.
        return hasCheckedFirstRunRestore || FirstRunGate.shouldPresent(
            launchWantsFirstRun: true,
            restoredBookmark: openDocumentBookmark,
            restoredPath: legacyOpenDocumentPath
        )
    }

    /// The fade first run leaves with (none under Reduce Motion).
    private var firstRunFade: Animation? {
        EditorMotionPolicy.animation(.easeInOut(duration: 0.32), reduceMotion: reduceMotion)
    }

    /// First run is over: fade it out and switch to Write if another mode was left on. The blank
    /// document opens WITHOUT the keyboard (and so without the format row, the owner's decision
    /// of 2026-11-24): a tap on the page raises them as usual.
    private func finishFirstRun() {
        withAnimation(firstRunFade) {
            firstRun.finished()
        }
        if displayMode != .write { switchMode(to: .write, announces: false) }
    }

    /// A document reached the screen some other way (restored, or opened): first run ends for
    /// good, and counts as completed.
    private func endFirstRun(_ ended: Bool) {
        guard ended else { return }
        FirstRunGate.markCompleted()
    }

    private var stylingSheet: some View {
        StylingSheet(store: profileStore, settings: settings, systemContrast: systemContrast,
                     darkModeHidesTint: darkModeHidesTint,
                     displayTheme: Theme.theme(for: profile))
            .stylingSheetChrome(theme: Theme.theme(for: profile))
    }

    /// Automatic Dark Mode draws the page dark over a light theme or tint (the Themes sheet says so).
    private var darkModeHidesTint: Bool {
        let stored: Theme = Theme.theme(for: profileStore.activeProfile)
        let shown: Theme = Theme.theme(for: profile)
        return !stored.usesDarkChrome && shown.usesDarkChrome
    }

    /// The mode control's binding: every switch goes through the position keeper first.
    private var modeSelection: Binding<EditorDisplayMode> {
        Binding(get: { displayMode }, set: { switchMode(to: $0) })
    }

    /// `announces` is false when the switch is a side effect of something that moves VoiceOver's
    /// focus itself (History mode's card, first run's end): two focus moves would race.
    private func switchMode(to mode: EditorDisplayMode, announces: Bool = true) {
        guard mode != displayMode else { return }
        let previous = displayMode
        // History mode is Write's: switching to Read or Preview leaves it (with the collapse).
        if mode != .write, let history = document.history, history.isHistoryModeActive {
            history.exitHistoryMode(text: editorText)
        }
        positionKeeper.switchMode(from: displayMode, to: mode)
        shownDisplayMode = mode
        storedDisplayMode = mode
        if announces { ChromeAnnouncer.modeDidChange(from: previous, to: mode) }
    }

    /// Makes the export commands once. Reading the previous document aloud stops whenever the
    /// document swaps (New Document, an open from the list or Files, the launch restore), and
    /// any export copy a share sheet (or Save As copy a picker) still held when iOS ended the app
    /// is deleted.
    private func makeExportCommandsIfNeeded() {
        guard exportCommands == nil else { return }
        let commands = ExportCommands(document: document, profile: { [profileStore] in profileStore.activeProfile })
        commands.removeExports()
        SaveAsStaging.removeAll()
        let selection = self.selection
        let endSlides = { slides = nil }
        document.onDocumentSwap = { [weak commands, weak selection] in
            commands?.documentWillChange()
            // The note closes: so does its presentation.
            endSlides()
            // The AI conversation belongs to the document being replaced.
            selection?.documentWillSwap()
        }
        exportCommands = commands
    }

    /// The image types Reconnect offers, as on the Mac.
    static let reconnectImageTypes: [UTType] = [.png, .jpeg, .gif, .heic, .tiff, .bmp, .image]

    /// The page with its overlays, slide-overs and background. Split out of `body` so each
    /// half of the long modifier chain type-checks in reasonable time on CI.
    private var decoratedPage: some View {
        page
        .modifier(KeyboardClearance(keyboard: selection.keyboard))
        .filesItemAlerts(pageFileActions, store: files)
        // The status bar (and the word menu over the page) follow the display theme, not the
        // phone: a light theme on a dark phone gets dark status text. The phone's own setting is
        // read from the window instead (`SystemAppearanceReader`), so Automatic Dark Mode still sees it.
        .modifier(ThemeChromeScheme(systemAppearance: systemAppearance,
                                    scheme: Self.chromeColorScheme(for: profile, systemStyle: systemStyle)))
        // The page makes room for the keyboard itself (`KeyboardClearance`): SwiftUI's own
        // keyboard avoidance, under `.ignoresSafeArea(.container)`, stopped the page 34 pt (the
        // home indicator's band) above the keyboard and its format row, cutting off the lines and
        // the selection there (owner review, 2026-11-24).
        .ignoresSafeArea()
        // The page colour reaches under the keyboard too: without `ignoresSafeArea()` here the
        // background stopped at the keyboard's edge and the window's black showed through the
        // translucent keyboard (and in screenshots).
        .background(Color(uiColor: Theme.theme(for: profile).backgroundColor).ignoresSafeArea())
        .overlay {
            if document.downloadingName != nil {
                DownloadingView(profile: profile)
            } else if let name = document.openingName {
                OpeningView(name: name, profile: profile)
            }
        }
        .overlay(alignment: .bottom) {
            // While scanned pages are read, the progress line (with Cancel) takes the place.
            if let reading = scanFlow.readingMessage {
                QuietNotice(message: reading, profile: profile,
                            action: (ScanFlow.cancelTitle, { scanFlow.cancelReading() }))
                    .padding(.bottom, MarkdownEditor.chromeMargin + MoreButton.diameter + 12)
                    .padding(.horizontal, MarkdownEditor.chromeMargin)
                    .transition(.opacity)
            } else if let message = noticeMessage {
                // A failed save matters more than a failed image, and stays until a save succeeds.
                QuietNotice(message: message, profile: profile)
                    .padding(.bottom, MarkdownEditor.chromeMargin + MoreButton.diameter + 12)
                    .padding(.horizontal, MarkdownEditor.chromeMargin)
                    .transition(.opacity)
            }
        }
        .animation(EditorMotionPolicy.animation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion), value: noticeMessage)
        .animation(EditorMotionPolicy.animation(.easeInOut(duration: 0.2), reduceMotion: reduceMotion), value: scanFlow.readingMessage)
        .onChange(of: noticeMessage) { _, message in
            // The notice never takes the focus; VoiceOver hears it as it appears.
            if let message { ChromeAnnouncer.announce(message) }
        }
        .onChange(of: scanFlow.readingMessage) { _, message in
            if let message { ChromeAnnouncer.announce(message) }
        }
        .overlay(alignment: .top) {
            // The control's touch band is taller than the drawn capsule: the capsule still sits
            // `topMargin` below the safe area.
            ModeSwitch(mode: modeSelection, usesDarkChrome: Theme.theme(for: profile).usesDarkChrome)
                .padding(.top, ModeSwitch.topMargin - ModeSwitch.verticalTouchOutset)
        }
        .overlay(alignment: .bottom) {
            // History mode's bar replaces the bottom chrome while it is up (Done leaves).
            if let history = document.history, history.isHistoryModeActive {
                historyCard(history)
                    .padding(.horizontal, HistoryCard.sideInset)
                    .padding(.bottom, 12)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The comment field and a running request or review take the bottom in turn. While
            // the selection row shows (a selection, or a caret with the software keyboard up)
            // these float just above it, so ⋯ stays reachable. A message or Find's marks leave
            // these reachable: that card sits above them (`SelectionBottomChrome`). History's
            // card replaces them all, the ⋯ button included, so nothing sits behind its Done.
            if !isHistoryModeActive, !isFindBarUp,
               SelectionController.showsBottomButtons(phase: selection.phase, aiState: selection.aiState) {
                // The bottom row's glass (←, Read aloud's pill, the link button, ⋯) renders as one
                // set; a spacing of 0 keeps each piece its own shape (none blends into another).
                GlassEffectContainer(spacing: 0) {
                // The link button's touch square is wider than its circle: the gap to ⋯ shrinks
                // by the difference, so the circles stay `bottomChromeSpacing` apart.
                HStack(spacing: Self.bottomChromeSpacing - PreviewLinkButton.horizontalTouchOutset) {
                    // The way back to the word menu, mirroring ⋯ at the bottom left.
                    if let resumeSession {
                        ResumeMenuButton(profile: profile, label: resumeSession.resumeAccessibilityLabel) {
                            resumeWordMenu()
                        }
                        .padding(.trailing, PreviewLinkButton.horizontalTouchOutset)
                        // It takes the place of the menu's own ← as the menu closes, so it is
                        // simply there (a fade-in read as a new button being built); it still
                        // fades when it goes.
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    }
                    // Read aloud's pill: on the ⋯ button's line, from the left margin up to it.
                    // It stays after the end (to read again) until its ✕ or a document swap.
                    if let exportCommands, exportCommands.readAloudPill != .hidden {
                        ReadAloudPill(commands: exportCommands, profile: profile)
                            .padding(.trailing, PreviewLinkButton.horizontalTouchOutset)
                    } else if resumeSession != nil {
                        Spacer(minLength: 0)
                    }
                    if displayMode == .split {
                        PreviewLinkButton(isLinked: arePanesLinked, profile: profile) {
                            linkedScroll.toggleLink()
                            arePanesLinked = linkedScroll.isLinked
                        }
                    }
                    if let exportCommands, exportCommands.readAloudPill != .hidden {
                        WordHighlightButton(profile: profile, isOn: profileStore.activeProfile.wordHighlightEnabled) {
                            profileStore.update { $0.wordHighlightEnabled.toggle() }
                        }
                    } else {
                        MoreButton(profile: profile) { openWordMenu() }
                    }
                }
                }
                .padding(MarkdownEditor.chromeMargin)
                .modifier(SelectionRowClearance(keyboard: selection.keyboard, rowShows: selection.phase == .row))
                // ⋯ fades as the card moves out (the strip is the way back).
                .opacity(isShowingMenu ? max(0, 1 - menuReveal * 3) : 1)
                .transition(.opacity)
            }
        }
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: LineformDesign.Motion.standard), reduceMotion: reduceMotion),
            value: selection.phase
        )
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: Self.resumeFadeDuration), reduceMotion: reduceMotion),
            value: resumeSession == nil
        )
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: LineformDesign.Motion.standard), reduceMotion: reduceMotion),
            value: SelectionController.showsBottomButtons(phase: selection.phase, aiState: selection.aiState)
        )
        .overlay {
            SelectionBottomChrome(controller: selection, profile: profile)
        }
        // Ask AI: the page becomes the top card of a split, the conversation the bottom one.
        .modifier(AISplit(selection: selection, conversation: selection.conversation,
                          profile: profile, reduceMotion: reduceMotion))
        // The word menu is a slide-over: everything above is the page card, which shrinks and
        // moves right to show the words behind it, or shows a section inside it. Over every other
        // chrome but first run.
        .modifier(MenuSlideOver(
            reveal: menuReveal,
            isActive: isShowingMenu,
            isClosing: isMenuClosing,
            showsPage: !menuSession.navigation.isOnWordList,
            isPageParked: menuSession.navigation.isParked,
            stripLabel: menuSession.navigation.isParked
                ? menuSession.resumeAccessibilityLabel
                : WordMenuCornerButton.Glyph.close.accessibilityLabel,
            cardColor: Color(uiColor: Theme.theme(for: profile).backgroundColor),
            cornerFill: AnyView(WordMenuPalette.forTheme(Theme.theme(for: profile)).wash),
            words: wordMenu(.words),
            page: wordMenu(.pages),
            onStripTap: { leaveMenuWords() },
            onStripDrag: { reveal in
                menuMotion += 1
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { menuReveal = min(max(reveal, 0), 1) }
            },
            onStripDragEnd: { reveal in
                if reveal < 0.5 {
                    leaveMenuWords()
                } else {
                    withAnimation(MenuSlideOverMotion.move(reduceMotion: reduceMotion)) { menuReveal = 1 }
                }
            }
        ))
        .overlay {
            // Above all the other chrome, so nothing of the document shows through or takes taps.
            if presentsFirstRun {
                FirstRunOverlay(onFinish: finishFirstRun)
                    .transition(.opacity)
            }
        }
        .background {
            // ⌘E on a hardware keyboard: Write ↔ Read, and Preview to Write, as on the Mac.
            Button(String(localized: "Toggle Write / Read")) {
                switchMode(to: displayMode.toggledWriteRead)
            }
            .keyboardShortcut(Self.toggleWriteReadShortcut)
            .disabled(presentsFirstRun || isShowingMenu)
            .hidden()
        }
    }

    var body: some View {
        decoratedPage
        // An announcement is a small one-time sheet, shown only when the page is idle (never over
        // first run, the menu, History, an AI review or the keyboard); it waits until then.
        .onChange(of: canPresentAnnouncement, initial: true) { _, can in
            if can, presentedAnnouncement == nil, let shown = shownAnnouncement {
                PromptSpacing.noteAnnouncementShown(id: shown.id)
                presentedAnnouncement = shown
            }
        }
        .onChange(of: shownAnnouncement?.id) {
            // Switched off (or dismissed elsewhere): the sheet goes too.
            if shownAnnouncement == nil { presentedAnnouncement = nil }
        }
        // What's New: once, at the first idle moment (never over first run, the menu, a sheet or the
        // keyboard). Announcements wait for it.
        .onChange(of: canPresentWhatsNew, initial: true) { _, can in
            guard can else { return }
            whatsNewPending = false
            WhatsNewGate.markSeen()
            // Announcements and the review sheet wait their turn after it (`PromptSpacing`).
            PromptSpacing.noteShown()
            isShowingWhatsNew = true
        }
        .sheet(isPresented: $isShowingWhatsNew) {
            WhatsNewSheet { isShowingWhatsNew = false }
        }
        .sheet(item: $presentedAnnouncement) { announcement in
            PhoneAnnouncementSheet(
                announcement: announcement,
                profile: profile,
                onAction: {
                    announcements.performAction(for: announcement)
                    presentedAnnouncement = nil
                },
                onDismiss: {
                    announcements.dismiss(announcement)
                    presentedAnnouncement = nil
                }
            )
            // Not now, a swipe down and the action all dismiss it for good (idempotent).
            .onDisappear { announcements.dismiss(announcement) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
        }
        // Typing means styling is done: the sheet leaves when the keyboard comes up, rather than
        // staying half-hidden behind it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            if isShowingStyling { isShowingStyling = false }
        }
        // A tap on the page above the Themes sheet closes it (the mockup's `.tscrim`).
        .modifier(StylingSheetTapCatcher(isShowing: $isShowingStyling))
        .sheet(isPresented: $isShowingStyling, onDismiss: {
            // A Reconnect tapped on the page beside the open sheet waits for it to close: a view
            // already presenting cannot present the image picker too.
            if reconnectRange != nil, !isPickingReconnectImage { isPickingReconnectImage = true }
        }) {
            // The live profile's theme: the sheet recolours as a preset is picked.
            // The display theme for the inks too, so they always match the surface.
            stylingSheet
        }
        .modifier(EditTablePresentation(selection: selection))
        .modifier(ReconnectImagePicker(
            isPresented: $isPickingReconnectImage,
            types: Self.reconnectImageTypes,
            onPicked: { result in
                defer { endReconnect() }
                guard let range = reconnectRange, case .success(let urls) = result, let picked = urls.first else { return }
                document.reconnectImage(at: range, with: picked, renderedFrom: reconnectRenderedText)
            },
            // A cancel ends the Reconnect too. Left set, it blocked What's New, announcements and
            // the review prompt for the rest of the session (2026-12-11 audit).
            onCancel: { endReconnect() }
        ))
        .fullScreenCover(isPresented: Binding(get: { slides != nil }, set: { if !$0 { slides = nil } })) {
            if let slides {
                SlidesView(presentation: slides, profile: profile, documentDirectory: document.documentDirectory) {
                    self.slides = nil
                }
            }
        }
        .onChange(of: document.textRevision, initial: true) {
            // A reload while presenting (becoming active): split again, same slide, clamped.
            slides?.update(text: document.text)
            scheduleSlidesCheck()
        }
        .onChange(of: orientationContext, initial: true) { _, context in
            OrientationGate.shared.update(context)
        }
        .fullScreenCover(isPresented: $scanFlow.isShowingCamera) {
            DocumentCamera { scanFlow.cameraFinished($0) }
                .ignoresSafeArea()
        }
        .alert(ScanFlow.cameraOffNotice, isPresented: $scanFlow.isShowingCameraOff) {
            Button(ScanFlow.settingsTitle) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button(ScanFlow.cancelTitle, role: .cancel) {}
        }
        .onChange(of: document.saveFailed) { _, failed in
            // Saving works again: a scanned note that could not be written anywhere goes now.
            if !failed, scanFlow.heldNote != nil { Task { await scanFlow.retryHeldNote() } }
        }
        .alert(
            String(localized: "That file couldn't be opened in Lineform."),
            isPresented: Binding(
                get: { document.failedOpenURL != nil },
                set: { if !$0 { document.failedOpenURL = nil } }
            )
        ) {
            Button(String(localized: "OK"), role: .cancel) {}
        }
        .onAppear {
            if !hasCheckedFirstRunRestore {
                endFirstRun(firstRun.restored(bookmark: openDocumentBookmark, path: legacyOpenDocumentPath))
                hasCheckedFirstRunRestore = true
            }
            makeExportCommandsIfNeeded()
            // Scan: Save closes the menu to the page (the progress shows there); the note opens in Read.
            scanFlow.onWillRead = { closeWordMenu() }
            scanFlow.onShowInRead = { switchMode(to: .read) }
            // Lineform announcements off takes the card away at once (the request is gated at the check).
            announcements.follow(settings)
            // A write that reached disk is use, for the review prompt (single subscriber).
            document.onConfirmedWrite = { [reviewPrompt] in reviewPrompt.recordSuccessfulWrite() }
            // History for AI actions: the document's, the ONE assignment (`SelectionController`).
            selection.aiHistory = document.history
            shownDisplayMode = shownDisplayMode ?? storedDisplayMode
            selection.displayModeDidChange(to: displayMode)
            positionKeeper.adopt(displayMode)
            let linkedScroll = linkedScroll
            positionKeeper.isPreviewLinked = { [weak linkedScroll] in linkedScroll?.isLinked ?? true }
            // A selection carried back from Read raises its row once the keyboard is up.
            positionKeeper.onSelectionRestored = { [weak selection] in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.45))
                    selection?.showRowNow()
                }
            }
        }
        // Apple's age-range ask (AB 1043), once per launch, after first run (`AgeSignalCheck`).
        .modifier(AgeSignalLaunchCheck(
            isReady: isLaunchPrepared && !presentsFirstRun && !LineformiOSApp.isRunningUnderTests))
        .task {
            await document.prepare(
                restoringBookmark: openDocumentBookmark,
                restoringStoredPath: legacyOpenDocumentPath
            )
            legacyOpenDocumentPath = ""
            openDocumentBookmark = document.storedBookmark
            // Shortcuts' New Lineform Note and Open in Lineform reach the document from here on,
            // after the launch restore (one that arrived earlier runs now).
            await PhoneIntentRouter.shared.attach(document)
            isLaunchPrepared = true
        }
        // A launch onto the blank page is a launch to write: the caret goes in and the keyboard
        // comes up, once (`LaunchKeyboard`). A new answer cancels the wait for the old one.
        .task(id: launchKeyboardDecision) {
            switch launchKeyboardDecision {
            case .wait:
                return
            case .drop:
                launchKeyboardOwed = false
            case .raise:
                // A sheet that is still leaving (What's New, an announcement) holds the focus
                // until it is gone, and the editor needs its window.
                for _ in 0..<30 {
                    if let editor = positionKeeper.editor, editor.window != nil, !Self.isSheetOnScreen() {
                        launchKeyboardOwed = false
                        if editor.isEditable, !editor.isFirstResponder { editor.becomeFirstResponder() }
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                    if Task.isCancelled { return }
                }
                launchKeyboardOwed = false
            }
        }
        .onChange(of: document.url) {
            openDocumentBookmark = document.storedBookmark
            // A new file, a first-line rename or a deleted file: Spotlight's titles follow.
            PhoneSpotlightIndex.shared.scheduleRefresh()
            // A removed Workspace Folder's scope was kept while this document lived in it.
            files.releaseUnusedWorkspaceScopes(keeping: document.url)
            if document.url != nil {
                withAnimation(firstRunFade) {
                    endFirstRun(firstRun.documentOpened())
                }
            }
        }
        .onChange(of: displayMode) {
            // Read has no editor on screen to hold a selection row, and allows no AI: a review
            // ends (keeping what was accepted), a request or marks are dropped.
            selection.displayModeDidChange(to: displayMode)
        }
        .onChange(of: scenePhase) { _, phase in
            if OpenDocument.savesImmediately(on: phase) { document.flushForBackground() }
            // Back in the foreground: an eligible prompt schedules again (never counts as use).
            if phase == .active { reviewPrompt.reconsiderPresentation() }
            // The file may have changed on another device meanwhile: re-read it (off the main
            // thread, never over unsaved edits), and bring iCloud's newer version in.
            if phase == .active { Task { await document.reconcileWithDisk() } }
            if phase == .active, scanFlow.heldNote != nil { Task { await scanFlow.retryHeldNote() } }
        }
        .task(id: reviewPrompt.activityRevision) {
            // A new write restarts the quiet period; the sheet comes up only with nothing in the way.
            await reviewPrompt.requestAfterQuietPeriod(
                canPresent: { canPresentReviewPrompt },
                request: { requestReviewSheet() }
            )
        }
        .onChange(of: isHistoryModeActive) { _, active in
            // History mode is Write's: the row's Replace With… in Preview's editor lands here too.
            // The History card takes VoiceOver's focus itself.
            if active, displayMode != .write { switchMode(to: .write, announces: false) }
        }
    }

    private var isHistoryModeActive: Bool { document.history?.isHistoryModeActive == true }

    /// The review sheet may come up: the scene is in the foreground with nothing presented over
    /// the page, and nothing of Lineform's holds the screen (the Mac's obstruction list, in iPhone
    /// terms: a sheet or picker, first run, History, the selection row or comment field, an AI
    /// card, an announcement, a notice or alert, a download, an update check).
    private var canPresentReviewPrompt: Bool {
        let obstructed = isShowingMenu || isShowingStyling || isPickingReconnectImage || reconnectRange != nil
            || presentsFirstRun || isHistoryModeActive || whatsNewPending || isShowingWhatsNew
            || selection.phase != .hidden || selection.aiState != .idle
            || announcements.visible != nil || noticeMessage != nil
            || document.failedOpenURL != nil || document.downloadingName != nil
            || updateCommand.isChecking
        let presenter = ActivityShareSheet.topPresenter()
        return PhoneReviewPromptStore.canPresent(
            isSceneActive: scenePhase == .active && Self.foregroundScene() != nil,
            hasPresentedController: presenter == nil || presenter?.presentingViewController != nil,
            hasInAppObstruction: obstructed
        )
    }

    /// StoreKit's system sheet, in the foreground scene. StoreKit decides whether it shows.
    private func requestReviewSheet() {
        guard let scene = Self.foregroundScene() else { return }
        AppStore.requestReview(in: scene)
    }

    private static func foregroundScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }

    /// Whether the launch's keyboard comes up now, waits, or is no longer owed.
    private var launchKeyboardDecision: LaunchKeyboard.Decision {
        guard launchKeyboardOwed else { return .drop }
        return LaunchKeyboard.decide(LaunchKeyboard.Page(
            isPrepared: isLaunchPrepared,
            isSceneActive: scenePhase == .active,
            hasFile: document.url != nil,
            hasText: !document.text.isEmpty,
            mode: displayMode,
            isOpening: document.openingName != nil || document.downloadingName != nil || document.failedOpenURL != nil,
            hasLeftThePage: isShowingMenu || isShowingStyling || isHistoryModeActive || presentsFirstRun,
            isShowingPrompt: whatsNewPending || isShowingWhatsNew || presentedAnnouncement != nil,
            isKeyboardUp: isKeyboardUp
        ))
    }

    /// A sheet is over the page, one that is still sliding away included.
    private static func isSheetOnScreen() -> Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController?.presentedViewController != nil
    }

    /// What's New may come up: owed, and the page is idle (the announcement's rule, minus the
    /// announcement itself).
    private var canPresentWhatsNew: Bool {
        whatsNewPending && presentedAnnouncement == nil
            && !presentsFirstRun && !isShowingMenu && !isShowingStyling && !isHistoryModeActive
            && !isKeyboardUp && !isPickingReconnectImage && reconnectRange == nil
            && selection.phase == .hidden && selection.aiState == .idle && !selection.isShowingAISheet
            && noticeMessage == nil && document.downloadingName == nil && document.failedOpenURL == nil
    }

    /// The announcement the store holds, while Lineform announcements is on.
    private var shownAnnouncement: Announcement? {
        guard let visible = announcements.visible, settings.checksForAnnouncements else { return nil }
        return visible
    }

    /// The announcement sheet may come up: the page is idle. Never over first run, the word menu,
    /// the Styling sheet, History mode, the selection row or comment field, an AI request or
    /// review, a notice, a download, or the keyboard; it waits for the next idle moment instead.
    private var canPresentAnnouncement: Bool {
        shownAnnouncement.map { PromptSpacing.allowsAnnouncement(id: $0.id) } == true
            && !whatsNewPending && !isShowingWhatsNew
            && !presentsFirstRun && !isShowingMenu && !isShowingStyling && !isHistoryModeActive
            && !isKeyboardUp && !isPickingReconnectImage && reconnectRange == nil
            && selection.phase == .hidden && selection.aiState == .idle && !selection.isShowingAISheet
            && noticeMessage == nil && document.downloadingName == nil && document.failedOpenURL == nil
    }

    /// The editor's text now (the document's before the editor exists).
    private var editorText: String { positionKeeper.editor?.textStorage.string ?? document.text }

    // MARK: - The word menu

    /// The ⋯ button: the keyboard goes first (the menu covers the screen), then the menu opens.
    private func openWordMenu() {
        WordMenuTiming.tapped()
        positionKeeper.editor?.resignFirstResponder()
        // Save first, so the name and "Saved" never change after the menu shows.
        document.saveBeforeMenu()
        // ⋯ starts at the word list; the ← (if it showed) goes, and its session with it.
        endResumeOffer()
        menuSession = WordMenuSession()
        menuMotion += 1
        isMenuClosing = false
        isShowingMenu = true
        MenuSlideOverMotion.bump()
        // The words are built in this pass with the card still full screen; the slide starts on
        // the next run-loop turn, so building them never stalls the card mid-move (owner review
        // B, 2026-11-27: the open "jumped").
        let animation = MenuSlideOverMotion.open(reduceMotion: reduceMotion)
        DispatchQueue.main.async {
            guard isShowingMenu, menuReveal == 0 else { return }
            withAnimation(animation) { menuReveal = 1 }
        }
    }

    /// The ←: the menu opens again on the session the writer left it in (page, search, scroll).
    private func resumeWordMenu() {
        guard let session = resumeSession else { return }
        WordMenuTiming.tapped()
        resumeHideTask?.cancel()
        resumeHideTask = nil
        resumeSession = nil
        positionKeeper.editor?.resignFirstResponder()
        session.resumed()
        menuSession = session
        // Straight back to the page the writer left, inside the card: no motion.
        menuMotion += 1
        menuReveal = 0
        isMenuClosing = false
        isShowingMenu = true
    }

    /// The latest a close ends, whether or not its animation reported completion.
    static let menuCloseFallback: TimeInterval = 0.9

    /// How long the ← stays when it is not used.
    static let resumeButtonDuration: Duration = .seconds(4)
    /// The ←'s fade in and out, as one layer (`ResumeMenuButton`).
    static let resumeFadeDuration: TimeInterval = 0.22

    /// The menu closed after a card or search result opened a document: the ← shows at the bottom
    /// left. It fades after `resumeButtonDuration`, or at once when the writer types; while
    /// VoiceOver runs it never times out and stays until the next action.
    private func offerResume(_ session: WordMenuSession) {
        resumeHideTask?.cancel()
        // No animation: the ← stands where the menu's ← stood (`.animation(value:)` would fade it
        // and its glass in).
        var appear = Transaction()
        appear.disablesAnimations = true
        withTransaction(appear) { resumeSession = session }
        document.onWriterEdit = { endResumeOffer() }
        guard !UIAccessibility.isVoiceOverRunning else {
            resumeHideTask = nil
            return
        }
        resumeHideTask = Task { @MainActor in
            try? await Task.sleep(for: Self.resumeButtonDuration)
            guard !Task.isCancelled else { return }
            endResumeOffer()
        }
    }

    /// The ← goes, and the search it would have reopened stops.
    private func endResumeOffer() {
        resumeHideTask?.cancel()
        resumeHideTask = nil
        document.onWriterEdit = nil
        guard let session = resumeSession else { return }
        resumeSession = nil
        session.end()
    }

    /// Closes the menu. From the words, the card slides back over them first and `then` runs
    /// once it is (nearly) home: Themes, Read Aloud and the rest act on the page that came back.
    /// From a section (already inside the card) it is at once: a card or search result that
    /// opened a document lands straight on the page (the owner's review of 2026-11-24).
    /// `overlapping`: `then` starts with the close rather than once the card has settled —
    /// for a sheet that rises over the page (Themes). Waiting for the spring's tail left a
    /// beat where ⋯ came back and nothing moved before the sheet rose (owner TestFlight
    /// review, 2026-11-27: "going to themes… things need to be better").
    private func closeWordMenu(overlapping: Bool = false, then action: (() -> Void)? = nil) {
        // Closed from the words with a section parked in the card (Themes, Read Aloud…): the
        // section fades out of the card as it slides home, so the document is what lands.
        if menuSession.navigation.isParked {
            withAnimation(EditorMotionPolicy.animation(.easeOut(duration: LineformDesign.Motion.standard),
                                                       reduceMotion: reduceMotion)) {
                menuSession.navigation.leaveParked()
            }
        }
        // A card or search result opened a document: the ← offers the way back.
        if menuSession.openedDocument {
            WordMenuTiming.end(.openCard)
            offerResume(menuSession)
        } else {
            menuSession.end()
        }
        menuMotion += 1
        let motion = menuMotion
        var actionRan = false
        let runAction = {
            guard !actionRan else { return }
            actionRan = true
            action?()
        }
        let finish = {
            guard motion == menuMotion else { return }
            isMenuClosing = false
            isShowingMenu = false
            runAction()
        }
        isMenuClosing = true
        // The close animation's completion is the usual end; if it never comes (an interrupted
        // spring, a drag on the strip in the same moment), the menu still ends, so the page is
        // never left believing the menu is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.menuCloseFallback) {
            guard isMenuClosing, isShowingMenu else { return }
            isMenuClosing = false
            isShowingMenu = false
            runAction()
        }
        if menuReveal > 0.001, let animation = MenuSlideOverMotion.move(reduceMotion: reduceMotion) {
            // A sheet takes a few frames to start rising: begun with the close, it rises as the
            // card lands.
            if overlapping { runAction() }
            withAnimation(animation, completionCriteria: .logicallyComplete) {
                menuReveal = 0
            } completion: {
                finish()
            }
        } else {
            menuReveal = 0
            finish()
        }
    }

    /// A tap (or drag) on the card at the strip: back to the section parked in it, or, with none,
    /// the menu closes to the document.
    private func leaveMenuWords() {
        if menuSession.navigation.isParked {
            returnToParkedMenuPage()
        } else {
            closeWordMenu()
        }
    }

    /// The card slides back over the words, showing the section that was parked in it.
    private func returnToParkedMenuPage() {
        guard menuSession.navigation.isParked else { return }
        menuSession.navigation.unpark()
        menuMotion += 1
        MenuSlideOverMotion.bump()
        withAnimation(MenuSlideOverMotion.move(reduceMotion: reduceMotion)) { menuReveal = 0 }
    }

    private func wordMenu(_ layer: WordMenu.Layer) -> some View {
        menuSession.findInDocument = { query in findInDocument(query) }
        return WordMenu(
            document: document,
            editor: LiveEditorCommands(positionKeeper: positionKeeper, document: document, mode: displayMode),
            files: files,
            settings: settings,
            profile: profile,
            exportCommands: exportCommands,
            mode: displayMode,
            aiStore: selection.aiConnectionStore,
            updateCommand: updateCommand,
            onClose: { closeWordMenu() },
            onThemes: {
                WordMenuTiming.begin(.themes)
                closeWordMenu(overlapping: true) { isShowingStyling = true }
            },
            onReadAloud: { readAloudFromMenu() },
            onPresent: { presentFromMenu() },
            onConvertImages: { convertImagesFromMenu() },
            onShowHistoryPassage: { id in showHistoryFromMenu(passage: id) },
            onAskAI: {
                closeWordMenu()
                // Once the menu is gone: the policy may ask for a confirmation.
                Task { @MainActor in selection.askAIForWholeDocument() }
            },
            session: menuSession,
            layer: layer,
            onPageOpened: {
                MenuSlideOverMotion.bump()
                withAnimation(MenuSlideOverMotion.move(reduceMotion: reduceMotion)) { menuReveal = 0 }
            },
            onBackToWords: {
                menuMotion += 1
                withAnimation(MenuSlideOverMotion.move(reduceMotion: reduceMotion)) { menuReveal = 1 }
            },
            onReturnToPage: { returnToParkedMenuPage() }
        )
        .environment(\.scanFlow, scanFlow)
    }

    /// "Search this document": the menu closes, then the system find bar opens on the page (the
    /// editor, or Read's text) with the query typed so far. Done, or a tap in the text, closes it.
    private func findInDocument(_ query: String) {
        closeWordMenu {
            let view: UITextView? = positionKeeper.editor ?? positionKeeper.reader
            guard let view else { return }
            view.isFindInteractionEnabled = true
            guard let find = view.findInteraction else { return }
            find.searchText = query
            find.presentFindNavigator(showingReplace: false)
            isFindBarUp = true
            PageFindEnd.watch(view) { isFindBarUp = false }
        }
    }

    /// Read Aloud: the menu closes and reading starts (the selection in Write and Preview, the
    /// whole document in Read); its pill shows beside the ⋯ button. Already reading, the pill is
    /// already there.
    private func readAloudFromMenu() {
        // Reading starts as the card comes home, so the pill and its 👁 fade in with the card.
        // Started once it had landed, ⋯ came back first and was then swapped for 👁 (owner,
        // 2026-11-29: a button that "rebuilds itself").
        closeWordMenu(overlapping: true) {
            guard let exportCommands, exportCommands.speechState == .idle else { return }
            ExportRows.perform(.start, commands: exportCommands, selection: positionKeeper.editor?.selectedRange, mode: displayMode)
        }
    }

    /// Convert to Linked Images: the menu closes, then the editor writes the note's embedded
    /// images into `images/` beside it and links them (one undo step).
    private func convertImagesFromMenu() {
        closeWordMenu {
            positionKeeper.editor?.convertAllEmbeddedImagesToLinked()
        }
    }

    /// Present: the menu closes, then the slides cover the screen from the slide the writer is
    /// reading (the top of Read; the top visible line of the editor in Write and Preview).
    private func presentFromMenu() {
        closeWordMenu {
            let location = positionKeeper.topSourceLocation(in: displayMode) ?? 0
            let presentation = SlidesPresentation(text: document.text, startingAt: location)
            guard presentation.count >= 2 else { return }
            positionKeeper.editor?.resignFirstResponder()
            slides = presentation
        }
    }

    /// Whether the settled text has slides, worked out in the background so the menu's open path
    /// only reads the answer.
    private func scheduleSlidesCheck() {
        slidesCheck?.cancel()
        let text = document.text
        slidesCheck = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await SlidesAvailability.check(text)
        }
    }

    /// What the orientation gate needs to know (`OrientationGate.mask(for:)`).
    private var orientationContext: OrientationGate.Context {
        OrientationGate.Context(
            displayMode: displayMode,
            isShowingSlides: slides != nil,
            isShowingMenu: isShowingMenu,
            isShowingStyling: isShowingStyling,
            isShowingFirstRun: presentsFirstRun,
            isShowingOtherSheet: presentedAnnouncement != nil || isShowingWhatsNew || isPickingReconnectImage
                || scanFlow.isShowingCamera || document.failedOpenURL != nil
        )
    }

    /// The word menu's History (D10): the menu closes, Write comes up, and History mode opens on
    /// the passage.
    private func showHistoryFromMenu(passage: UUID?) {
        guard let history = document.history else { return }
        HistoryEntry.enterFromMenu(
            history: history,
            text: { editorText },
            passage: passage,
            dismissMenu: { closeWordMenu() },
            endAI: { selection.endAIForHistory() },
            switchToWrite: { switchMode(to: .write, announces: false) }
        )
        // Hardware ← / → and Esc reach the read-only editor once it is first responder.
        Task { @MainActor in
            if history.isHistoryModeActive { positionKeeper.editor?.becomeFirstResponder() }
        }
    }

    private func historyCard(_ history: PhoneHistoryController) -> some View {
        let text = { [positionKeeper, document] in positionKeeper.editor?.textStorage.string ?? document.text }
        return HistoryCard(
            model: HistoryCardModel(controller: history),
            profile: profile,
            onSelectLevel: { level in history.selectLevel(level) },
            onStep: { delta in history.step(by: delta, text: text()) },
            onAddReplacement: { replacement, id in history.addReplacement(replacement, text: text(), for: id) },
            onReplacementFieldOpened: { history.replacementFieldDidOpen() },
            onDone: { history.exitHistoryMode(text: text()) }
        )
    }
}

/// Entering History mode from the word menu (D10), apart from the screen so it can be tested: the
/// menu closes, the screen switches to Write, then History mode opens — on `passage` when one was
/// tapped, else selecting a passage an AI accept left remembered. False when there was nothing to
/// show.
@MainActor
enum HistoryEntry {
    @discardableResult
    static func enterFromMenu(
        history: PhoneHistoryController,
        text: () -> String,
        passage: UUID? = nil,
        dismissMenu: () -> Void,
        endAI: () -> Void,
        switchToWrite: () -> Void
    ) -> Bool {
        dismissMenu()
        endAI()
        switchToWrite()
        if let passage { return history.showPassage(passage, text: text()) }
        return history.enterHistoryModeFromMenu(text: text())
    }
}

extension DocumentScreen {
    /// The gap between the bottom-trailing controls: Read aloud's pill, Preview's link, and ⋯.
    static let bottomChromeSpacing: CGFloat = 12
    /// The bottom-trailing controls' bottom padding change while the format row shows. The row is
    /// the keyboard's accessory, so the keyboard's safe area already lifts them above it; this
    /// only brings them to `bottomChromeSpacing` above the row instead of the usual margin.
    static var selectionRowClearance: CGFloat {
        bottomChromeSpacing - MarkdownEditor.chromeMargin
    }
    /// The room the Read view (and Preview's lower pane) keeps below its last line, so it scrolls
    /// clear of the floating buttons: the taller of ⋯ and the link button.
    static var bottomChromeClearance: CGFloat {
        MarkdownEditor.chromeMargin + max(MoreButton.diameter, PreviewLinkButton.diameter) + 8
    }

    /// ⌘E, the Mac's Toggle Write / Read.
    static let toggleWriteReadShortcut = KeyboardShortcut("e", modifiers: .command)

    /// The editor and the Read view, placed for the mode (`PreviewSplit`).
    private var page: some View {
        PreviewSplit(mode: displayMode, profile: profile) {
            editor
        } reader: {
            reader
        }
        // The pill animates; the page itself switches at once, so the restore lands on settled
        // frames.
        .transaction { $0.animation = nil }
    }

    private var editor: some View {
        MarkdownEditor(
            text: Binding(get: { document.text }, set: { document.edit($0) }),
            profile: profile,
            imageHost: document,
            positionKeeper: positionKeeper,
            linkedScroll: displayMode == .split ? linkedScroll : nil,
            keepsCaretVisibleOnResize: displayMode == .split,
            topChromeInset: ModeSwitch.pageTopClearance,
            readEditDocument: document,
            checksSpelling: settings.checksSpellingWhileTyping,
            history: document.history,
            selectionController: selection,
            documentName: FilesSearchScope.fileName(for: document.url),
            canRename: document.url != nil,
            onRename: { renameOpenDocument() },
            speechController: displayMode == .write ? exportCommands?.speechForReading : nil
        )
        // Above the editor (Write, and Preview's top pane) and below the chrome, which overlays
        // the whole page.
        .overlay { aiReviewOverlay }
    }

    /// The review overlay, while a review is up and an editor is on screen (Read allows no AI).
    @ViewBuilder
    private var aiReviewOverlay: some View {
        if displayMode != .read, case .reviewing(let session) = selection.aiState, let editor = selection.editor {
            AIReviewOverlay(
                composition: selection.compositionCache.composition(text: editor.string, session: session),
                currentID: session.currentID,
                pendingCount: session.pending.count,
                profile: profile,
                editor: editor,
                bottomObscured: { [selection] view in
                    // The card, plus a little air: the current change is revealed above it.
                    let frame = view.convert(view.bounds, to: nil)
                    return max(0, frame.maxY - selection.aiCardTopInWindow + 8)
                },
                onCommand: { [selection] command in selection.aiController.handle(command) },
                onRefused: { [selection] in selection.editRefusedDuringReview() }
            )
            .ignoresSafeArea(.keyboard)
        }
    }

    /// Read's Reconnect is over (picked, failed or cancelled).
    private func endReconnect() {
        reconnectRange = nil
        reconnectRenderedText = nil
    }

    private var reader: some View {
        ReadViewRepresentable(
            text: document.text,
            profile: profile,
            documentDirectory: document.documentDirectory,
            onCheckboxToggle: { range, renderedFrom in
                document.toggleCheckbox(at: range, renderedFrom: renderedFrom)
            },
            onImageReconnect: { range, renderedFrom in
                reconnectRange = range
                reconnectRenderedText = renderedFrom
                if isShowingStyling {
                    isShowingStyling = false
                } else {
                    isPickingReconnectImage = true
                }
            },
            // One undo history in every mode: the editor's, which applied the Read edits.
            undoManager: { [positionKeeper] in positionKeeper.editor?.undoManager },
            positionKeeper: positionKeeper,
            topChromeInset: displayMode == .split ? 0 : ModeSwitch.pageTopClearance,
            bottomChromeInset: Self.bottomChromeClearance,
            linkedScroll: displayMode == .split ? linkedScroll : nil,
            textDelay: displayMode == .split ? LineformReadView.previewTextDelay : 0,
            // Read shows the name as Write does; Preview's lower pane does not repeat it.
            documentName: displayMode == .split ? nil : FilesSearchScope.fileName(for: document.url),
            canRename: document.url != nil,
            onRename: { renameOpenDocument() },
            speechController: displayMode == .split ? nil : exportCommands?.speechForReading,
            changeMarks: readChangeMarks
        )
    }

    /// The open document's change marks for Read and Preview. History mode and an AI review draw
    /// only themselves, so the orange waits for them to end.
    private var readChangeMarks: ReadChangeMarks {
        let marks = document.changeMarks
        var isReviewing = false
        if case .reviewing = selection.aiState { isReviewing = true }
        return ReadChangeMarks(changed: marks.changed, ai: marks.ai.marks, sourceLength: marks.textLength,
                               showsChanged: !isHistoryModeActive && !isReviewing)
    }

    /// The page's name was tapped: Files' Rename, for the open document (the document follows the
    /// move and stops naming itself from its first line).
    private func renameOpenDocument() {
        guard let url = document.url else { return }
        files.openDocument = document
        pageFileActions.perform(.rename, on: OutlineFileTreeItem(
            url: url, name: url.lastPathComponent, isDirectory: false, children: []
        ))
    }
}

/// Shown in place of the text while iCloud downloads the file being opened: quiet, no buttons.
/// Covers the previous document while a long file the writer chose is laid out, so the page
/// never shows the old file while the new one loads (`OpenDocument.openingName`).
private struct OpeningView: View {
    var name: String
    var profile: ReadingProfile
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = Theme.theme(for: profile)
        VStack(spacing: 12) {
            ProgressView()
            Text(name)
                .font(.callout)
                .lineLimit(1)
                .foregroundStyle(PhoneInk(theme: theme, colorScheme: colorScheme).secondary)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: theme.backgroundColor))
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(String(localized: "Opening \(name)"))
    }
}

private struct DownloadingView: View {
    var profile: ReadingProfile
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = Theme.theme(for: profile)
        VStack(spacing: 12) {
            ProgressView()
            Text(String(localized: "Downloading…"))
                .font(.callout)
                .foregroundStyle(PhoneInk(theme: theme, colorScheme: colorScheme).secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: theme.backgroundColor))
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
    }
}

/// A small, calm notice: after a save failed (the text is still in memory, the next save tries
/// again, and it goes away once a save succeeds), or for a few seconds after an image could not be
/// saved beside the document. It never blocks typing.
private struct QuietNotice: View {
    var message: String
    var profile: ReadingProfile
    /// A button at its end (Scan's Cancel while pages are read); nil for a plain notice.
    var action: (title: String, perform: () -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // A capsule for the usual one or two lines; at the accessibility sizes the text wraps to
        // many lines, where a capsule's round ends would cut into it.
        if dynamicTypeSize.isAccessibilitySize {
            notice(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            notice(in: Capsule())
        }
    }

    private func notice<Shape: InsettableShape>(in shape: Shape) -> some View {
        let theme = Theme.theme(for: profile)
        let isDark = theme.usesDarkChrome
        return HStack(spacing: 12) {
            Text(message)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isStaticText)
            if let action {
                Button(action.title, action: action.perform)
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
            .font(.footnote)
            .foregroundStyle(Color(uiColor: theme.textColor))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(shape.fill(Color(uiColor: theme.backgroundColor)))
            .overlay(
                shape.strokeBorder(
                    isDark
                        ? Color.white.opacity(LineformDesign.FloatingCard.hairlineOpacityDark)
                        : Color.black.opacity(LineformDesign.FloatingCard.hairlineOpacityLight),
                    lineWidth: LineformDesign.FloatingCard.hairlineWidth
                )
            )
            .allowsHitTesting(action != nil)
            .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}

/// The chrome's spoken announcements: a mode switch, a notice, a copy in Read. Every string is
/// localized by the caller. `post` is the one way out, so tests can record what was said.
@MainActor
enum ChromeAnnouncer {
    /// Posts a notification to VoiceOver. Tests replace it.
    static var post: (UIAccessibility.Notification, Any?) -> Void = { notification, argument in
        UIAccessibility.post(notification: notification, argument: argument)
    }

    /// Speaks `message` without moving the VoiceOver cursor.
    static func announce(_ message: String) {
        post(.announcement, message)
    }

    /// The writer switched modes: VoiceOver says the new mode's name (Write, Read, Preview).
    static func modeDidChange(from old: EditorDisplayMode, to new: EditorDisplayMode) {
        post(modeChangeNotification(from: old, to: new), new.title)
    }

    /// How a switch is spoken. Read replaces the editor (and Write or Preview replace Read's own
    /// view), so the element under VoiceOver's cursor may be gone: `.layoutChanged` names the mode
    /// and keeps the cursor where it is if that element is still there (the mode control), or
    /// moves it to the new page if not. Write ↔ Preview keeps the editor on screen, so the name is
    /// only announced and the cursor never moves. `.screenChanged` is never used: it sends the
    /// cursor back to the top of the screen, away from the control just used.
    static func modeChangeNotification(from old: EditorDisplayMode, to new: EditorDisplayMode) -> UIAccessibility.Notification {
        (old == .read) != (new == .read) ? .layoutChanged : .announcement
    }
}
/// The page, its bottom kept clear of the keyboard (and the format row on it) by exactly the
/// keyboard's overlap with the window, animated with the keyboard (`SelectionKeyboardTracker`),
/// and only while that keyboard is the editor's (`pageOverlap`): the AI sheet's field, Files'
/// search and History's field never resize the page.
/// A modifier, never a wrapper that rebuilds its content: rebuilding the page on every keyboard
/// change re-ran the editor's update mid-edit and broke Preview's one undo history
/// (`ModeSwitchTests.testPreviewTypeThenTickUndoesInOrder`).
private struct KeyboardClearance: ViewModifier {
    @ObservedObject var keyboard: SelectionKeyboardTracker

    func body(content: Content) -> some View {
        content.padding(.bottom, keyboard.pageOverlap)
    }
}

/// The screen's colour scheme from the display theme (`DocumentScreen.chromeColorScheme`), set on
/// the root view controller by the reader that also keeps the phone's own style known
/// (`SystemAppearance`).
private struct ThemeChromeScheme: ViewModifier {
    let systemAppearance: SystemAppearance
    var scheme: ColorScheme

    func body(content: Content) -> some View {
        content
            .background(SystemAppearanceReader(appearance: systemAppearance, scheme: scheme))
    }
}

/// The bottom-trailing buttons sit `bottomChromeSpacing` above whatever is under them while a
/// keyboard is up: the format row, or the software keyboard itself when the row is hidden (the
/// edit menu, a composing input method). The same gap every time (owner, 2026-11-28: ⋯ floated
/// higher above a bare keyboard). A row left behind by a keyboard going down never holds the
/// buttons off their margin.
private struct SelectionRowClearance: ViewModifier {
    @ObservedObject var keyboard: SelectionKeyboardTracker
    var rowShows: Bool

    private var lifted: Bool {
        (rowShows && keyboard.overlap > 0) || keyboard.overlap >= SelectionController.minimumSoftwareKeyboardOverlap
    }

    func body(content: Content) -> some View {
        content
            .padding(.bottom, (lifted ? DocumentScreen.selectionRowClearance : 0)
                + max(0, keyboard.overlap - keyboard.windowBottomInset))
            // The lift is the measured overlap above; SwiftUI's own keyboard inset is ignored.
            // Right after a sheet closed, SwiftUI's inset counted the format row twice and ⋯
            // floated about 50 pt high until the next keystroke (owner, 2026-11-28).
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .ignoresSafeArea(.keyboard)
    }
}

/// The page's find bar closing (Done, or a tap in the text): the bar is gone. In Write the
/// keyboard comes back with the caret where the search left it. Two signals, whichever comes
/// first: the bar's field stops editing, or (Done with no field editing, as after a hardware
/// keyboard) the navigator is simply no longer visible, checked a few times a second while it is.
@MainActor
enum PageFindEnd {
    private static var observer: NSObjectProtocol?
    private static var poll: Timer?
    private static weak var view: UITextView?
    private static var onEnd: (@MainActor () -> Void)?

    static func watch(_ view: UITextView, onEnd: @escaping @MainActor () -> Void) {
        stop()
        Self.view = view
        Self.onEnd = onEnd
        observer = NotificationCenter.default.addObserver(
            forName: UITextField.textDidEndEditingNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { DispatchQueue.main.async { endIfClosed() } }
        }
        // The navigator appears a moment after it is asked for: polling starts after that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard observer != nil, poll == nil else { return }
            poll = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
                MainActor.assumeIsolated { endIfClosed() }
            }
        }
    }

    /// The match the find bar shows (its query and which occurrence), noted while it is up: the
    /// bar highlights a match without selecting it, so the caret is placed from this.
    private static var shown: (query: String, index: Int)?

    private static func endIfClosed() {
        guard let view else { return stop() }
        if let find = view.findInteraction, find.isFindNavigatorVisible {
            if let session = find.activeFindSession, let query = find.searchText, !query.isEmpty {
                shown = (query, session.highlightedResultIndex)
            }
            return
        }
        let onEnd = onEnd
        let shown = shown
        stop()
        onEnd?()
        // The caret goes after the match the bar showed (else after the selection).
        let match = shown.flatMap { Self.range(of: $0.query, occurrence: $0.index, in: view.text) } ?? view.selectedRange
        // Tear the find session down fully (owner, 2026-11-28: after search + ✓ a single tap no
        // longer placed the caret and the format row came back short): the found-text marks go,
        // the interaction is switched off until the next search, and the editor's own accessory
        // (the format row) is put back on the keyboard.
        view.findInteraction?.dismissFindNavigator()
        view.clearAllDecoratedFoundText()
        view.isFindInteractionEnabled = false
        view.reloadInputViews()
        if view.isEditable, !view.isFirstResponder { _ = view.becomeFirstResponder() }
        if view.isEditable { view.selectedRange = NSRange(location: NSMaxRange(match), length: 0) }
        view.scrollRangeToVisible(match)
    }

    /// The `occurrence`-th match of `query` in `text`, matched as the find bar does (case and
    /// diacritics ignored).
    static func range(of query: String, occurrence: Int, in text: String) -> NSRange? {
        guard occurrence >= 0 else { return nil }
        let string = text as NSString
        var searchStart = 0
        var found = 0
        while searchStart < string.length {
            let hit = string.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                                   range: NSRange(location: searchStart, length: string.length - searchStart))
            guard hit.location != NSNotFound else { return nil }
            if found == occurrence { return hit }
            found += 1
            searchStart = NSMaxRange(hit)
        }
        return nil
    }

    private static func stop() {
        shown = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        poll?.invalidate()
        poll = nil
        view = nil
        onEnd = nil
    }
}

/// The image picker for Reconnect, as its own modifier: written inline in `DocumentScreen.body`,
/// the long modifier chain took the compiler too long to type-check on CI.
private struct ReconnectImagePicker: ViewModifier {
    @Binding var isPresented: Bool
    let types: [UTType]
    let onPicked: (Result<[URL], Error>) -> Void
    let onCancel: () -> Void

    func body(content: Content) -> some View {
        content.fileImporter(
            isPresented: $isPresented,
            allowedContentTypes: types,
            allowsMultipleSelection: false,
            onCompletion: onPicked,
            onCancellation: onCancel
        )
    }
}

/// The Edit Table sheet and its notice (owner, 2026-12-27). Split out of `body` to keep the
/// modifier chain cheap to type-check on CI.
private struct EditTablePresentation: ViewModifier {
    @ObservedObject var selection: SelectionController

    func body(content: Content) -> some View {
        content
            .sheet(item: $selection.editingTable, onDismiss: { selection.tableSheetDidClose() }) { session in
                EditTableSheet(
                    grid: session.grid,
                    onCancel: { selection.editingTable = nil },
                    onDone: { selection.commitTableEdit($0) }
                )
            }
            .alert(
                selection.tableNotice?.title ?? "",
                isPresented: Binding(
                    get: { selection.tableNotice != nil },
                    set: { if !$0 { selection.tableNotice = nil } }
                ),
                presenting: selection.tableNotice
            ) { _ in
                Button(String(localized: "OK"), role: .cancel) {}
            } message: { notice in
                Text(notice.message)
            }
    }
}
