import SwiftUI
import LineformCore

/// The app's Settings surface (⌘, / Lineform › Settings…), presented as a
/// Muse-style in-window modal (`MuseModalChrome` card over a `MuseModalScrim`):
/// light card, scrim, close button, Esc dismissal — deliberately NOT the native
/// macOS settings window, so every modal in the app looks and behaves the same.
struct SettingsModal: View {
    @ObservedObject var settings: LineformSettingsStore
    @ObservedObject private var defaultMarkdownApp: DefaultMarkdownAppStore
    @StateObject private var iCloud: ICloudSettingViewModel
    @State private var isConfirmingClearHistory = false
    @StateObject private var workspaceFolders = WorkspaceFoldersSettingsModel()
    private let historyStore: PassageHistoryPersisting
    /// THREADED from the theme, never read from `@Environment(\.colorScheme)` — see
    /// `MuseModalChrome.primaryTextColor(usesDarkChrome:)`.
    var usesDarkChrome: Bool
    var dismiss: () -> Void

    static let title = String(localized: "Settings")
    static let contentWidth: CGFloat = 460
    /// The card fits inside narrow windows (the page column can be 220pt with the sidebar open):
    /// it takes its ideal width when the window allows, else shrinks with 12pt margins.
    static func cardWidth(availableWidth: CGFloat) -> CGFloat {
        min(contentWidth, max(196, availableWidth - 24))
    }
    /// Card padding (24 × 2), the header row (28) and the gap under it (18), plus a 24pt margin
    /// above and below the card, so the card never touches the toolbar or the window's bottom.
    static let verticalChrome: CGFloat = 24 * 2 + 28 + 18 + 24 * 2
    /// The rows scroll under the pinned header once the window is too short to show them all.
    static func rowsMaxHeight(availableHeight: CGFloat) -> CGFloat {
        max(120, availableHeight - verticalChrome)
    }
    /// The scroller sits in the card's trailing padding, clear of the switches.
    static let scrollerInset: CGFloat = 18
    static let animationDuration = MuseModalChrome.animationDuration
    static let entranceYOffset = MuseModalChrome.entranceYOffset

    static let automaticDarkModeTitle = String(localized: "Automatic Dark Mode")
    static let automaticDarkModeNote = String(localized: "Goes dark when your Mac is in Dark Mode, including at night if your Mac's appearance is set to Auto.")
    static let showSidebarOnLaunchTitle = String(localized: "Show sidebar on launch")
    static let showSidebarOnLaunchNote = String(localized: "New windows open with the sidebar visible.")
    static let allowCollapseTitle = String(localized: "Allow root folders to expand and collapse")
    static let allowCollapseNote = String(localized: "When off, the iCloud and Workspace sections in the Files sidebar always stay expanded.")
    static let showICloudTitle = String(localized: "Show iCloud in sidebar")
    static let iCloudCheckingNote = String(localized: "Checking…")
    static let iCloudUnavailableNote = String(localized: "iCloud is not available on this Mac.")
    static let iCloudEnabledNote = String(localized: "Hides iCloud in Lineform's sidebar. Saving a new document starts outside Lineform iCloud; you can still choose iCloud.")
    static let announcementsTitle = String(localized: "Lineform announcements")
    static let announcementsNote = String(localized: "Occasional news about new versions, checked once a day. Nothing about you or your documents is sent. When off, Lineform makes no automatic network request.")
    static let defaultMarkdownTitle = String(localized: "Default Markdown app")
    static let defaultMarkdownNote = String(localized: "Double-clicking .md and .markdown files will open them in Lineform.")
    static let defaultMarkdownActiveNote = String(localized: "Lineform opens Markdown files when you double-click them.")
    static let defaultMarkdownFailureNote = String(localized: "Lineform couldn't change the default app. Try again.")
    static let makeDefaultTitle = String(localized: "Make Default")
    static let defaultStatusTitle = String(localized: "Default")
    static let changingDefaultTitle = String(localized: "Changing…")
    static let clearHistoryTitle = String(localized: "Clear Version History")
    static let clearHistoryNote = String(localized: "Deletes the earlier versions Lineform kept of passages you changed. Your documents stay exactly as they are.")
    static let clearHistoryButtonTitle = String(localized: "Clear…")
    static let clearHistoryConfirmTitle = String(localized: "Clear version history?")
    static let clearHistoryConfirmMessage = String(localized: "Earlier versions of passages in every document will be removed. This can't be undone. Your documents aren't changed.")
    static let cancelTitle = String(localized: "Cancel")
    static let filesGroupTitle = String(localized: "Files")
    static let workspaceGroupTitle = String(localized: "Workspace")
    static let historyGroupTitle = String(localized: "History")

    /// The confirmed Clear History: empties the store and refreshes every open editor's History.
    @MainActor
    static func clearHistory(store: PassageHistoryPersisting, center: NotificationCenter = .default) {
        DocumentHistoryController.clearAllHistory(in: store, center: center)
    }

    /// Window width the presenting container offers (via GeometryReader).
    var availableWidth: CGFloat
    /// Window height the presenting container offers; the rows scroll past it.
    var availableHeight: CGFloat

    init(
        settings: LineformSettingsStore,
        usesDarkChrome: Bool = false,
        availableWidth: CGFloat = SettingsModal.contentWidth + 24,
        availableHeight: CGFloat = 800,
        defaultMarkdownApp: DefaultMarkdownAppStore = .shared,
        historyStore: PassageHistoryPersisting = DocumentHistoryController.sharedStore,
        // Autoclosure so the default view-model is built at most once, inside
        // StateObject's own lazy storage — not on every SettingsModal init.
        iCloudViewModel: @autoclosure @escaping () -> ICloudSettingViewModel = ICloudSettingViewModel(),
        dismiss: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.defaultMarkdownApp = defaultMarkdownApp
        self.historyStore = historyStore
        self.usesDarkChrome = usesDarkChrome
        self.availableWidth = availableWidth
        self.availableHeight = availableHeight
        _iCloud = StateObject(wrappedValue: iCloudViewModel())
        self.dismiss = dismiss
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            MuseModalHeader(title: Self.title, usesDarkChrome: usesDarkChrome, dismiss: dismiss)

            // Grouped in iPhone Settings' order (owner, 2026-11-28): the general switches, then
            // Files, Workspace (a group of its own) and History, each under a small label.
            // The header stays put; the rows scroll when the window is too short for them.
            MuseModalScrollArea(
                maxHeight: Self.rowsMaxHeight(availableHeight: availableHeight),
                scrollerInset: Self.scrollerInset
            ) {
                VStack(alignment: .leading, spacing: 0) {
                    settingRow(
                        title: Self.automaticDarkModeTitle,
                        note: Self.automaticDarkModeNote,
                        isOn: $settings.automaticDarkMode
                    )

                    rowDivider

                    settingRow(
                        title: Self.announcementsTitle,
                        note: Self.announcementsNote,
                        isOn: $settings.checksForAnnouncements
                    )
                    .onChange(of: settings.checksForAnnouncements) { _, isEnabled in
                        // Turning the feature OFF retracts any card already on screen (the
                        // request gate lives in the store; this is the display side). Turning
                        // it back on defers to the normal launch check / cache restore.
                        if !isEnabled { AnnouncementStore.shared.retractForDisabledSetting() }
                    }

                    rowDivider

                    settingRow(
                        title: Self.showSidebarOnLaunchTitle,
                        note: Self.showSidebarOnLaunchNote,
                        isOn: $settings.showSidebarOnLaunch
                    )

                    rowDivider

                    defaultMarkdownRow

                    groupLabel(Self.filesGroupTitle)

                    settingRow(
                        title: Self.showICloudTitle,
                        note: iCloudNote,
                        isOn: $settings.showICloudInSidebar,
                        disabled: iCloudToggleDisabled
                    )

                    rowDivider

                    settingRow(
                        title: Self.allowCollapseTitle,
                        note: Self.allowCollapseNote,
                        isOn: allowCollapseBinding
                    )

                    groupLabel(Self.workspaceGroupTitle)

                    WorkspaceFoldersSettingsRows(model: workspaceFolders, usesDarkChrome: usesDarkChrome)

                    // Clear Version History deletes, so it sits in its own group, last.
                    groupLabel(Self.historyGroupTitle)

                    clearHistoryRow
                }
            }
        }
        .museModalCard(
            width: Self.cardWidth(availableWidth: availableWidth),
            accessibilityLabel: Self.title,
            usesDarkChrome: usesDarkChrome
        )
        .task {
            defaultMarkdownApp.refresh(allowsPrompt: false)
            await iCloud.refresh()
        }
    }

    /// Reads the EFFECTIVE collapse behavior (the user's saved choice, or the
    /// adaptive default: collapsible while more than one root is visible) and
    /// writes an explicit, persisted choice on toggle — so a lone Workspace root
    /// auto-locks open until the user says otherwise, and their say sticks.
    private var allowCollapseBinding: Binding<Bool> {
        Binding(
            get: {
                LineformSettingsStore.effectiveAllowRootFolderCollapse(
                    choice: settings.allowRootFolderCollapseChoice,
                    visibleRootCount: (!iCloud.isUnavailable && settings.showICloudInSidebar ? 1 : 0)
                        + (workspaceFolders.isEnabled ? max(1, workspaceFolders.folders.count) : 1)
                )
            },
            set: { settings.setAllowRootFolderCollapse($0) }
        )
    }

    /// Single derivation shared by the row's disabled state AND its caption, so the
    /// two can never disagree.
    private var iCloudToggleDisabled: Bool {
        iCloud.isToggleDisabled(currentlyShown: settings.showICloudInSidebar)
    }

    /// The iCloud row's explanatory line tracks the probe state: checking →
    /// unavailable → the plain description.
    private var iCloudNote: String {
        if iCloud.isChecking {
            return Self.iCloudCheckingNote
        }
        if iCloud.isUnavailable {
            return Self.iCloudUnavailableNote
        }
        return Self.iCloudEnabledNote
    }

    private var defaultMarkdownNote: String {
        switch defaultMarkdownApp.status {
        case .isDefault:
            return Self.defaultMarkdownActiveNote
        case .failed:
            return Self.defaultMarkdownFailureNote
        case .unknown, .notDefault, .requesting:
            return Self.defaultMarkdownNote
        }
    }

    /// The narrowest the title and note may get with a button beside them. Narrower than this
    /// (a long German or Spanish button label, or a narrow window) and the button goes under the
    /// text instead, so neither the label nor the note is squeezed into one word per line.
    static let actionRowMinimumTextWidth: CGFloat = 160

    /// A row with a title, a note and a button (or status) beside it, or under it when the two
    /// don't fit side by side. Decided by fit, per language and per status, not by window width.
    private func actionRow<Control: View>(
        title: String,
        note: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        let text = VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome))
            Text(note)
                .font(.system(size: 11))
                .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                .fixedSize(horizontal: false, vertical: true)
        }
        let control = control()
        // The text states an ideal width, or its ideal would be the whole note on one line and
        // side by side would never fit.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                text.frame(idealWidth: Self.actionRowMinimumTextWidth, maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 12)
                control.fixedSize()
            }
            // Under the text the control is capped at the row width (it truncates, never clips).
            VStack(alignment: .leading, spacing: 8) {
                text
                control
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var defaultMarkdownRow: some View {
        actionRow(title: Self.defaultMarkdownTitle, note: defaultMarkdownNote) {
            switch defaultMarkdownApp.status {
            case .isDefault:
                Label(Self.defaultStatusTitle, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
            case .requesting:
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(Self.changingDefaultTitle)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
            case .unknown, .notDefault, .failed:
                Button(Self.makeDefaultTitle) {
                    Task { await defaultMarkdownApp.makeLineformDefault() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityHint(Self.defaultMarkdownNote)
            }
        }
        // The AppKit-backed button/progress control can otherwise leave the editor's I-beam
        // over this row while Settings is presented. Match the existing setting rows.
        .background(CursorRectView(cursor: .arrow))
    }

    private var clearHistoryRow: some View {
        actionRow(title: Self.clearHistoryTitle, note: Self.clearHistoryNote) {
            Button(Self.clearHistoryButtonTitle, role: .destructive) {
                isConfirmingClearHistory = true
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .controlSize(.small)
            .accessibilityLabel(Self.clearHistoryTitle)
            .accessibilityHint(Self.clearHistoryNote)
        }
        // Same reason as the Make Default row: the AppKit-backed button would otherwise leave the
        // editor's I-beam over this row.
        .background(CursorRectView(cursor: .arrow))
        .alert(Self.clearHistoryConfirmTitle, isPresented: $isConfirmingClearHistory) {
            // Cancel is the Return default (as for sidebar Delete); clearing takes a click.
            Button(Self.cancelTitle, role: .cancel) {}
                .keyboardShortcut(.defaultAction)
            Button(Self.clearHistoryTitle, role: .destructive) {
                Self.clearHistory(store: historyStore)
            }
        } message: {
            Text(Self.clearHistoryConfirmMessage)
        }
    }

    private var rowDivider: some View {
        Divider().padding(.vertical, 12)
    }

    /// A group's small capitals label, with room above it (iPhone's `WordMenuGroupLabel`).
    private func groupLabel(_ title: String) -> some View {
        Text(title)
            .textCase(.uppercase)
            .tracking(0.6)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
            .padding(.top, 26)
            .padding(.bottom, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private func settingRow(title: String, note: String, isOn: Binding<Bool>, disabled: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome))
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(disabled)
        }
        .opacity(disabled ? 0.55 : 1)
        // The switch swallows the mouse-moved stream the card's `modalArrowCursor` rides on,
        // so without this the editor's I-beam is what you see over every toggle. See
        // `CursorRectView` — it tracks geometrically and keeps winning over the control.
        .background(CursorRectView(cursor: .arrow))
        .accessibilityElement(children: .combine)
    }
}
