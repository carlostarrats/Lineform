import AppKit
import SwiftUI
import LineformCore

enum OutlineSidebarTab: String, CaseIterable, Identifiable {
    case outline = "Outline"
    case files = "Files"
    case markdownBasics = "Markdown Basics"
    case history = "History"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .outline: return "list.bullet"
        case .files: return "folder"
        case .markdownBasics: return "curlybraces"
        case .history: return "clock.arrow.circlepath"
        }
    }

    /// Display name. `rawValue` stays English forever — it is identity, not copy.
    var title: String {
        switch self {
        case .outline: return String(localized: "Outline")
        case .files: return String(localized: "Files")
        case .markdownBasics: return String(localized: "Markdown Basics")
        case .history: return String(localized: "History")
        }
    }

    /// The tabs the picker shows. History appears only while the document has any.
    /// Where the sidebar goes when History vanishes: back to the tab the user came from.
    static func tabAfterHistoryDisappears(selected: OutlineSidebarTab, previous: OutlineSidebarTab?) -> OutlineSidebarTab {
        guard selected == .history else { return selected }
        guard let previous, previous != .history else { return .outline }
        return previous
    }

    /// Where a tab click leaves the sidebar: on the tab, unless History mode declined to start
    /// (nothing locatable) — then back to the tab the user came from, never an inert History tab.
    static func tabAfterSelecting(_ tab: OutlineSidebarTab, accepted: Bool, previous: OutlineSidebarTab?) -> OutlineSidebarTab {
        guard tab == .history, !accepted else { return tab }
        return tabAfterHistoryDisappears(selected: .history, previous: previous)
    }

    /// The sidebar following History mode: entering it from another tab shows History and
    /// remembers that tab; leaving it (Exit, Esc, typing, a document swap) returns there.
    static func historyModeTransition(isActive: Bool, selected: OutlineSidebarTab, previous: OutlineSidebarTab?)
        -> (selected: OutlineSidebarTab, previous: OutlineSidebarTab?) {
        if isActive {
            guard selected != .history else { return (selected, previous) }
            return (.history, selected)
        }
        return (tabAfterHistoryDisappears(selected: selected, previous: previous), nil)
    }

    /// History's Exit capsule sits on the History row of the tab picker, and only while History
    /// is the tab on screen.
    static func showsHistoryExit(on tab: OutlineSidebarTab, effectiveTab: OutlineSidebarTab) -> Bool {
        tab == .history && effectiveTab == .history
    }

    static func visibleTabs(hasHistory: Bool) -> [OutlineSidebarTab] {
        hasHistory ? allCases : allCases.filter { $0 != .history }
    }
}

/// One visible row of the flattened file tree: an item plus its indent depth. Rendering the
/// tree from a flat list of these in a `LazyVStack` (rather than recursive `VStack`s) is what
/// virtualizes a large workspace so only on-screen rows are laid out.
struct OutlineFileTreeFlatRow: Identifiable {
    let item: OutlineFileTreeItem
    let depth: Int
    var id: String { item.id }
}

struct OutlineSidebarView: View {
    typealias OutlineNode = MarkdownOutlineTree.Node

    static let emptyStateInstruction = String(localized: "Add a heading (# or ##) to build an outline.")
    /// Matches the Markdown Basics section header exactly: size 12 medium, inactive-tab grey,
    /// same leading x (pillHorizontalInset + 10) and same y below the divider (tabDividerGap + 4).
    static let emptyStateFontSize: CGFloat = 12
    /// Every tab's lead line — Outline's first heading row or empty text, Files' "Sort folders by",
    /// Markdown Basics' first heading, History's "Versions of selected text" / empty text — sits
    /// this far under the tab divider, and the first row or card below it this far under the lead
    /// line, so switching tabs never shifts either (2026-11-13). The values are the Files tab's,
    /// which already looked balanced: its 16pt top padding + the sort row's 4pt inset, and 8pt
    /// stack spacing + that 4pt inset.
    static let sidebarLeadLineTop: CGFloat = 20
    static let sidebarLeadToFirstRow: CGFloat = 12
    /// One left edge and one right margin for every tab (2026-11-13). Lead/secondary text lines
    /// (Files' sort row, Markdown Basics' headings, History's lead line, empty text and hint) start
    /// on the icon column's left edge, `sidebarIconColumnLeading` (22 — where the tab icons' and
    /// the Workspace row's 18pt icon frames start, and the sort row's icon). Trailing controls
    /// (Exit, Add +, the Files Choose/Change capsule) and row backgrounds end
    /// `sidebarTrailingInset` from the sidebar's edge.
    static let sidebarLeadTextLeading: CGFloat = 22
    static let sidebarTrailingInset: CGFloat = 12
    /// The Files sort row's own vertical inset (its hover target), subtracted from both gaps.
    static let filesSortRowVerticalPadding: CGFloat = 4
    /// The small secondary lead-line label (Files' "Sort folders by", History's lead line): 12pt
    /// medium in the inactive-tab grey.
    static let sidebarLeadLabelFontSize: CGFloat = 12
    static let titleShowsIcon = false
    static let usesSubtleGradientBackground = false
    static let usesThemeIndependentLightChrome = false
    static let backgroundOpacity: Double = 0.94
    static let lightBackgroundWhiteComponent: CGFloat = 0.988
    // #313131, specified. A step BELOW the Quiet page it sits beside — which renders ≈#3F3F3F,
    // not #303030: `Theme.quiet` is `calibratedWhite: 0.19` and that space is NOT sRGB, so the
    // two numbers are not comparable as written. Under Night (≈#191919) the nav is the lighter
    // surface instead; both read as a distinct edge, which is what this is for.
    // An NSColor rather than a white scalar, and sRGB rather than `calibratedWhite`: the
    // calibrated grey space is a plain gamma-2.2 ramp, so the same number renders a visibly
    // different swatch. A hex the designer picked has to be built in the space they picked it in.
    static let darkBackgroundNSColor = NSColor(
        srgbRed: 49.0 / 255.0, green: 49.0 / 255.0, blue: 49.0 / 255.0, alpha: 1
    )
    static let primaryTextWhiteComponent: CGFloat = 0.16
    static let secondaryTextWhiteComponent: CGFloat = 0.43
    static let darkPrimaryTextWhiteComponent: CGFloat = 0.90
    static let darkSecondaryTextWhiteComponent: CGFloat = 0.68
    static let rowsShowHoverFeedback = true
    static let rowHoverFillOpacity = 0.08
    // The Files tree hovers FAINTER than the rest of the sidebar, because it is the only list
    // carrying a persistent selection fill and that fill is now a light grey: hover has to stay
    // clearly below it, or a merely-hovered row out-shouts the current file. The Outline tab has
    // no selection fill and keeps the standard strength.
    static let filesRowHoverFillOpacity = 0.045
    // Soft translucent accent tint for a selected row. The Files tree does NOT use this — it
    // takes the system unemphasized grey (see `rowSelectionFillColor`). Retained for the ⌘K
    // quick-open palette, which is a transient accent-tinted list, not a source list.
    static let rowSelectionFillOpacity = 0.15
    static let tabTitles = OutlineSidebarTab.visibleTabs(hasHistory: false).map(\.title)
    static let tabsFillAvailableWidth = true
    static let tabsUseNativeEqualWidthSegments = true
    static let tabsUseExplicitThemeAppearance = true
    static let chooseWorkspaceButtonTitle = String(localized: "Choose")
    static let changeWorkspaceButtonTitle = String(localized: "Change")
    static let filesRowsFillAvailableWidth = true
    /// Left inset of the Files tree from the sidebar edge. Sits at the CHEVRON column so
    /// disclosure chevrons hang here and the icons after them land on `sidebarIconColumnLeading`
    /// (6 + 10 chevron + 8 gap = 24), aligning file/folder icons with the tab icons above.
    static let filesContentHorizontalPadding: CGFloat = 6
    static let filesRootRowHeight: CGFloat = 28
    static let filesChildRowHeight: CGFloat = 26
    /// Workspace and iCloud roots sit on a soft card. A closed root uses the card's solid
    /// leading colour; an open root carries that colour into a downward fade so the section
    /// stays grouped without boxing in a long tree.
    static let filesRootCardCornerRadius: CGFloat = LineformDesign.Radius.card
    static let filesRowBackgroundHorizontalInset: CGFloat = 6
    /// The root card reaches equally beyond its header above and below, matching the Change
    /// pill's trailing inset.
    static let filesRootCardTopOutset: CGFloat = 3
    static let filesUnavailableRootOpacity = 0.56
    static let filesActionUsesPillStyle = true
    static let filesActionButtonsUseHighContrastFill = true
    static let filesActionButtonsReverseInDarkMode = true
    static let filesActionButtonsShowHoverState = true
    static let filesRootRowsShowLeadingIcons = true
    static let filesRootTextFollowsDisclosureDirectly = true
    static let filesRootDisclosureIsVisualOnly = true
    static let filesRootTextTogglesCollapse = true
    static let fileSelectionReplacesCurrentWindow = true
    static let fileSelectionUsesNativeSavePrompt = true
    static let workspaceDisconnectedSystemImage = "exclamationmark.triangle.fill"
    /// The sort row renders only under an expanded, connected, non-empty section — a
    /// disconnected/dimmed/empty section has nothing meaningful to reorder.
    static let filesSortRowShowsForAvailableRootsOnly = true

    /// Per-level horizontal indent for Files-tab tree rows. Nesting is carried by indentation +
    /// the folder/disclosure glyph (the native macOS source-list convention — Finder, Notes,
    /// Mail — no vertical guide lines), so the step is generous enough for the eye to track
    /// structure by row x-position.
    static let filesTreeIndentStep: CGFloat = 6

    static func filesRootCardStartColor(usesDarkChrome: Bool) -> Color {
        Color(nsColor: filesRootCardStartNSColor(usesDarkChrome: usesDarkChrome))
    }

    static func filesRootCardStartNSColor(usesDarkChrome: Bool) -> NSColor {
        NSColor(
            srgbRed: usesDarkChrome ? 43.0 / 255.0 : 245.0 / 255.0,
            green: usesDarkChrome ? 43.0 / 255.0 : 245.0 / 255.0,
            blue: usesDarkChrome ? 43.0 / 255.0 : 245.0 / 255.0,
            alpha: 1
        )
    }

    /// A root shows a disclosure chevron only when it has an expandable child area — i.e. it
    /// actually has files. Empty/unavailable/unassigned roots have nothing to expand.
    static func rootShowsDisclosure(state: OutlineFileRootState, isEmpty: Bool) -> Bool {
        (state == .available || state == .disconnected) && !isEmpty
    }

    /// The iCloud root reads as "inactive" (dimmed) when it is connected but has no files.
    static func iCloudRootIsDimmed(state: OutlineFileRootState, isEmpty: Bool) -> Bool {
        state == .available && isEmpty
    }

    /// The iCloud root is hidden entirely when its container can't resolve — i.e. the user has no
    /// iCloud / isn't signed in (in Debug there is no iCloud entitlement, so it is always hidden).
    /// Showing a dead root to someone without iCloud is just noise. Every other root/state shows.
    static func rootIsVisible(id: String, state: OutlineFileRootState) -> Bool {
        !(id == "icloud" && state == .unavailable)
    }

    /// The iCloud root shows only when its container resolves AND the user hasn't
    /// hidden it in Settings. Workspace visibility is unaffected by this setting.
    static func iCloudRootVisible(state: OutlineFileRootState, showICloudInSidebar: Bool) -> Bool {
        rootIsVisible(id: "icloud", state: state) && showICloudInSidebar
    }

    /// A root's collapse chevron is suppressed entirely when root collapsing is
    /// locked off (Settings › Allow root folders to expand and collapse — either
    /// turned off explicitly, or auto-locked while only the Workspace root shows).
    static func rootDisclosureVisible(state: OutlineFileRootState, isEmpty: Bool, lockExpanded: Bool) -> Bool {
        rootShowsDisclosure(state: state, isEmpty: isEmpty) && !lockExpanded
    }

    /// When roots are locked expanded, a root is never treated as collapsed even if
    /// its id lingers in the in-memory collapsed set (so toggling the setting back
    /// off restores the prior in-session state).
    static func rootIsCollapsed(isInCollapsedSet: Bool, lockExpanded: Bool) -> Bool {
        !lockExpanded && isInCollapsedSet
    }

    /// Card treatment follows the actual visible state: unavailable, empty iCloud, and
    /// collapsed roots stay solid; only a displayed tree receives the downward fade.
    static func rootCardIsExpanded(
        state: OutlineFileRootState,
        isCollapsed: Bool,
        isDimmed: Bool
    ) -> Bool {
        (state == .available || state == .disconnected) && !isCollapsed && !isDimmed
    }

    /// Flattens a file tree into the rows currently VISIBLE (depth-first: parent, then its
    /// children only when the folder is expanded), each tagged with its indent depth. The tree
    /// is rendered from this flat list in a `LazyVStack` so a large workspace only lays out the
    /// rows in the scroll viewport — the recursive non-lazy `VStack` rendering it replaced forced
    /// SwiftUI to lay out every row of a fully-expanded tree at once, which froze typing and
    /// file-switching on big workspaces (Task 5 — the real bottleneck, not the directory scan).
    static func visibleFileRows(
        _ items: [OutlineFileTreeItem],
        collapsedIDs: Set<String>,
        depth: Int = 1
    ) -> [OutlineFileTreeFlatRow] {
        var rows: [OutlineFileTreeFlatRow] = []
        for item in items {
            // Store a children-stripped copy: the row view never reads `children`, and keeping
            // the subtree would make SwiftUI's per-row diff O(subtree). Recurse over the
            // ORIGINAL children below so the flattened output is unchanged.
            rows.append(OutlineFileTreeFlatRow(item: item.withoutChildren, depth: depth))
            if item.isDirectory, !collapsedIDs.contains(item.id) {
                rows.append(contentsOf: visibleFileRows(item.children, collapsedIDs: collapsedIDs, depth: depth + 1))
            }
        }
        return rows
    }
    static let minimumColumnWidth: CGFloat = 220
    static let idealColumnWidth: CGFloat = 260
    static let maximumColumnWidth: CGFloat = 480

    /// The width the writer last dragged the sidebar to, in any window (app-wide, per device),
    /// used as the column's ideal width for new windows. Unset or out of range reads as the
    /// default ideal width.
    static func rememberedColumnWidth(defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.double(forKey: LineformSettingKeys.sidebarWidth)
        guard stored >= minimumColumnWidth, stored <= maximumColumnWidth else { return idealColumnWidth }
        return stored
    }

    /// Remembers a settled sidebar width. Widths outside the column's range (the column
    /// collapsing while it hides) are ignored, so hiding the sidebar never resets the width.
    static func rememberColumnWidth(_ width: CGFloat, defaults: UserDefaults = .standard) {
        guard width >= minimumColumnWidth, width <= maximumColumnWidth else { return }
        let rounded = width.rounded()
        guard defaults.double(forKey: LineformSettingKeys.sidebarWidth) != rounded else { return }
        defaults.set(Double(rounded), forKey: LineformSettingKeys.sidebarWidth)
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var collapsedNodeIDs: Set<String> = []
    @State private var selectedTab = OutlineSidebarTab.outline
    @State private var tabBeforeHistory: OutlineSidebarTab?
    /// History vanishes with its last passage; fall back rather than strand the user on a hidden tab.
    private var effectiveTab: OutlineSidebarTab {
        selectedTab == .history && !hasHistory ? .outline : selectedTab
    }
    @State private var isSettingsHovered = false
    @StateObject private var fileBrowserStore: OutlineFileBrowserStore

    static func showsTitle(for items: [MarkdownOutlineItem]) -> Bool {
        MarkdownOutlineTree.showsTitle(for: items)
    }

    static func iconName(forHeadingLevel level: Int) -> String {
        switch level {
        case 1:
            return "textformat.size"
        case 2:
            return "list.bullet.indent"
        default:
            return "text.alignleft"
        }
    }

    /// VoiceOver label for a Files-tab row. Rows previously exposed only text + selection
    /// trait; folders and de-emphasized hidden items need to say what they are.
    static func fileRowAccessibilityLabel(name: String, isDirectory: Bool, isHidden: Bool,
                                          unread: UnreadState? = nil) -> String {
        let base = fileRowBaseAccessibilityLabel(name: name, isDirectory: isDirectory, isHidden: isHidden)
        guard !isDirectory, let unread, unread.isUnread else { return base }
        // The dot is never colour alone: its meaning, and the other editor when one is named.
        var parts = [base, String(localized: "Changed since you last opened it")]
        if let editor = unread.editorName { parts.append(String(localized: "Edited by \(editor)")) }
        return parts.joined(separator: ", ")
    }

    private static func fileRowBaseAccessibilityLabel(name: String, isDirectory: Bool, isHidden: Bool) -> String {
        switch (isDirectory, isHidden) {
        case (true, true): return String(localized: "\(name), hidden folder")
        case (true, false): return String(localized: "\(name), folder")
        case (false, true): return String(localized: "\(name), hidden")
        case (false, false): return name
        }
    }

    /// Whether a Files-tab row represents the document currently shown in the window. Folders
    /// are never selectable. Both URLs are standardized before comparison — the same normalization
    /// the sidebar file opener uses (see `replaceCurrentDocument`), so a file opened from the
    /// sidebar reliably matches its own row.
    static func fileRowIsSelected(itemURL: URL, isDirectory: Bool, currentFileURL: URL?) -> Bool {
        guard !isDirectory, let currentFileURL else {
            return false
        }
        return itemURL.standardizedFileURL == currentFileURL.standardizedFileURL
    }

    static func outlineTree(from items: [MarkdownOutlineItem]) -> [OutlineNode] {
        MarkdownOutlineTree.tree(from: items)
    }

    var items: [MarkdownOutlineItem]
    /// Source-text range of the heading currently at/near the top of the editor viewport.
    /// When nil, no outline item is highlighted as active.
    var activeSourceRange: NSRange? = nil
    var jumpToHeading: (MarkdownOutlineItem) -> Void
    var openFile: (URL) -> Void = { url in
        LineformSidebarFileOpener.open(url, replacing: nil)
    }
    /// The file currently shown in this window, so its Files-tab row can render the native
    /// selection highlight. `nil` for untitled documents (no on-disk URL to match).
    var currentFileURL: URL?
    /// History tab: shown only when `hasHistory`. Defaults render the empty state; the editor
    /// container supplies the live model and callbacks.
    var hasHistory: Bool = false
    var historyModel: HistorySidebarModel = HistorySidebarModel()
    var onSelectHistoryLevel: (HistoryLevel) -> Void = { _ in }
    var onSelectHistoryVersion: (Int) -> Void = { _ in }
    var onDeleteHistoryVersion: (Int) -> Void = { _ in }
    /// History's Exit (on the History tab row) and its replacement field (Return commits the typed text).
    var onExitHistory: () -> Void = {}
    var onAddHistoryReplacement: (String, UUID) -> Void = { _, _ in }
    /// The replacement field closed (committed or cancelled): the editor takes the keys back.
    var onHistoryReplacementFieldEnded: () -> Void = {}
    var onHistoryReplacementFieldBegan: () -> Void = {}
    /// The editor's requests to an open replacement field (see `HistoryReplacementFieldSignal`).
    var historyReplacementFieldSignal = HistoryReplacementFieldSignal()
    /// Whether the editor is in History mode. Leaving it (Esc, typing, a document swap) returns
    /// the sidebar to the tab the user came from; entering it from elsewhere shows History.
    var isHistoryModeActive: Bool = false
    /// Every tab click. The editor enters History mode for `.history` and leaves it otherwise;
    /// returning false (History mode declined) sends the sidebar back where it came from.
    var onSelectTab: (OutlineSidebarTab) -> Bool = { _ in true }
    /// Context-menu actions on Files-tab rows. The sidebar stays dumb: the window's
    /// editor container supplies these (it presents the dialogs, performs the file
    /// operation, and broadcasts the app-wide refresh/retarget notifications).
    var renameItem: (OutlineFileTreeItem) -> Void = { _ in }
    var deleteItem: (OutlineFileTreeItem) -> Void = { _ in }
    var revealItem: (OutlineFileTreeItem) -> Void = { _ in }
    /// Explicit "open somewhere else" actions. A plain click REPLACES the document in the
    /// current tab (Apple Notes-style, the documented behaviour); these are the opt-ins —
    /// Command-click and the context menu — for the other two destinations.
    var openFileInNewTab: (URL) -> Void = { url in
        LineformSidebarFileOpener.open(url, replacing: nil)
    }
    var openFileInNewWindow: (URL) -> Void = { url in
        LineformSidebarFileOpener.open(url, replacing: nil)
    }
    /// The app-wide settings store, injectable so hosted tests can isolate the two
    /// sidebar-affecting preferences (Show iCloud, Keep roots expanded) on their own
    /// defaults suite instead of leaking the developer's real prefs into test geometry.
    private let settings: LineformSettingsStore

    init(
        items: [MarkdownOutlineItem],
        activeSourceRange: NSRange? = nil,
        jumpToHeading: @escaping (MarkdownOutlineItem) -> Void,
        openFile: @escaping (URL) -> Void = { url in
            LineformSidebarFileOpener.open(url, replacing: nil)
        },
        currentFileURL: URL? = nil,
        hasHistory: Bool = false,
        historyModel: HistorySidebarModel = HistorySidebarModel(),
        onSelectHistoryLevel: @escaping (HistoryLevel) -> Void = { _ in },
        onSelectHistoryVersion: @escaping (Int) -> Void = { _ in },
        onDeleteHistoryVersion: @escaping (Int) -> Void = { _ in },
        onExitHistory: @escaping () -> Void = {},
        onAddHistoryReplacement: @escaping (String, UUID) -> Void = { _, _ in },
        onHistoryReplacementFieldEnded: @escaping () -> Void = {},
        onHistoryReplacementFieldBegan: @escaping () -> Void = {},
        historyReplacementFieldSignal: HistoryReplacementFieldSignal = HistoryReplacementFieldSignal(),
        isHistoryModeActive: Bool = false,
        onSelectTab: @escaping (OutlineSidebarTab) -> Bool = { _ in true },
        fileBrowserStore: OutlineFileBrowserStore? = nil,
        settings: LineformSettingsStore = .shared,
        renameItem: @escaping (OutlineFileTreeItem) -> Void = { _ in },
        deleteItem: @escaping (OutlineFileTreeItem) -> Void = { _ in },
        revealItem: @escaping (OutlineFileTreeItem) -> Void = { _ in },
        openFileInNewTab: @escaping (URL) -> Void = { url in
            LineformSidebarFileOpener.open(url, replacing: nil)
        },
        openFileInNewWindow: @escaping (URL) -> Void = { url in
            LineformSidebarFileOpener.open(url, replacing: nil)
        }
    ) {
        self.items = items
        self.activeSourceRange = activeSourceRange
        self.jumpToHeading = jumpToHeading
        self.openFile = openFile
        self.currentFileURL = currentFileURL
        self.hasHistory = hasHistory
        self.historyModel = historyModel
        self.onSelectHistoryLevel = onSelectHistoryLevel
        self.onSelectHistoryVersion = onSelectHistoryVersion
        self.onDeleteHistoryVersion = onDeleteHistoryVersion
        self.onExitHistory = onExitHistory
        self.onAddHistoryReplacement = onAddHistoryReplacement
        self.onHistoryReplacementFieldEnded = onHistoryReplacementFieldEnded
        self.onHistoryReplacementFieldBegan = onHistoryReplacementFieldBegan
        self.historyReplacementFieldSignal = historyReplacementFieldSignal
        self.isHistoryModeActive = isHistoryModeActive
        self.onSelectTab = onSelectTab
        self.settings = settings
        self.renameItem = renameItem
        self.deleteItem = deleteItem
        self.revealItem = revealItem
        self.openFileInNewTab = openFileInNewTab
        self.openFileInNewWindow = openFileInNewWindow
        // Production passes nil → a real store is created lazily on first render. Tests inject
        // a store on an isolated defaults suite so they never resolve the user's real workspace
        // bookmark (which would touch ~/Documents and prompt for access).
        // Production opts into background scanning: the recursive directory walk must not block
        // the main thread (typing/file-switching) on large workspaces (Task 5). Tests default to
        // synchronous scanning (never a race, and they keep asserting inline).
        _fileBrowserStore = StateObject(wrappedValue: fileBrowserStore ?? OutlineFileBrowserStore(runsScanInBackground: true))
    }

    var body: some View {
        ZStack {
            sidebarBackground
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                tabPicker

                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    // safeAreaInset reserves space for the Settings bar so the last scroll row
                    // can't hide behind it (a plain ZStack overlay let content underlap the bar).
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        bottomBar
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: Self.minimumColumnWidth, idealWidth: Self.rememberedColumnWidth(), maxWidth: Self.maximumColumnWidth)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            Self.rememberColumnWidth(width)
        }
        // A container element first: a label on a plain stack is copied onto every child, which
        // made VoiceOver call the Files, Markdown Basics and Settings buttons "Document outline".
        // The group holds every tab, so it is named for what it is.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Sidebar"))
        .onChange(of: hasHistory) { _, nowHasHistory in
            guard !nowHasHistory else { return }
            selectedTab = OutlineSidebarTab.tabAfterHistoryDisappears(selected: selectedTab, previous: tabBeforeHistory)
            tabBeforeHistory = nil
        }
        .onChange(of: isHistoryModeActive) { _, isActive in
            let next = OutlineSidebarTab.historyModeTransition(isActive: isActive, selected: selectedTab, previous: tabBeforeHistory)
            selectedTab = next.selected
            tabBeforeHistory = next.previous
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch effectiveTab {
        case .outline:
            outlineContent
        case .files:
            filesContent
        case .markdownBasics:
            OutlineMarkdownBasicsTabView(usesDarkChrome: usesDarkChrome)
        case .history:
            HistorySidebarView(
                model: historyModel,
                usesDarkChrome: usesDarkChrome,
                onSelectLevel: onSelectHistoryLevel,
                onSelectVersion: onSelectHistoryVersion,
                onDeleteVersion: onDeleteHistoryVersion,
                onAddReplacement: onAddHistoryReplacement,
                onReplacementFieldEnded: onHistoryReplacementFieldEnded,
                onReplacementFieldBegan: onHistoryReplacementFieldBegan,
                replacementFieldSignal: historyReplacementFieldSignal
            )
        }
    }

    @ViewBuilder
    private var filesContent: some View {
        OutlineFileBrowserView(
            store: fileBrowserStore,
            openFile: openFile,
            currentFileURL: currentFileURL,
            settings: settings,
            usesDarkChrome: usesDarkChrome,
            renameItem: renameItem,
            deleteItem: deleteItem,
            revealItem: revealItem,
            openFileInNewTab: openFileInNewTab,
            openFileInNewWindow: openFileInNewWindow
        )
        .onAppear {
            // Reconcile the app-wide "Show Hidden Folders" preference (driven from
            // the View menu) each time the Files tab becomes visible, then run the
            // deferred iCloud scan exactly once. Only an OFF→ON change scans iCloud
            // via the store's `didSet` (it must enumerate previously-skipped hidden
            // entries); every other path — unchanged, or a change toward OFF whose
            // `didSet` only filters cached items — still needs the sanctioned
            // `refreshICloud()` here. The scan stays deferred to this point, so it
            // never runs for windows whose Files tab isn't shown.
            let desired = HiddenFoldersMenuState.shared.isOn
            let turnedOn = desired && !fileBrowserStore.showsHiddenFolders
            fileBrowserStore.showsHiddenFolders = desired
            // Reconcile BOTH roots on every appearance (previously only iCloud
            // refreshed here, so workspace changes made while the tab was hidden
            // never showed). When the toggle just turned ON, its didSet already
            // re-scanned both roots — don't walk them twice in one appearance.
            if !turnedOn {
                fileBrowserStore.refreshICloud()
                fileBrowserStore.refreshWorkspace()
            }
            // Settings or another window may have changed the Workspace Folders list or switch
            // while this tab was hidden. Folders added now are scanned once by the reconcile.
            fileBrowserStore.reloadWorkspaceFolders()
            // Start live watching after the refresh above so the resolved
            // iCloud container URL is available to watch.
            fileBrowserStore.beginWatchingForExternalChanges()
            // The amber dots are worked out only while this tab is on screen.
            fileBrowserStore.setShowsUnreadDots(true)
        }
        .onDisappear {
            fileBrowserStore.endWatchingForExternalChanges()
            fileBrowserStore.setShowsUnreadDots(false)
        }
        .onChange(of: currentFileURL) { _, _ in
            // A file just opened (no dot now) or the one left was seen.
            fileBrowserStore.refreshUnread()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.toggleHiddenFolders.name)) { _ in
            // Live update while the Files tab is visible (its iCloud container is
            // already resolved, so the store's re-scan matches the old in-sidebar
            // toggle's cost). Windows on the Outline tab or with the sidebar collapsed
            // don't observe this, preserving the deferred-scan invariant; they
            // reconcile via .onAppear when the Files tab next appears.
            fileBrowserStore.showsHiddenFolders = HiddenFoldersMenuState.shared.isOn
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.workspaceFoldersChanged.name)) { _ in
            // The Workspace Folders list or switch changed (Settings, or another window's Add
            // Folder…). Only visible Files tabs observe this, like Show Hidden Folders; hidden
            // ones reconcile on their next appearance.
            fileBrowserStore.reloadWorkspaceFolders()
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.refreshSidebarFiles.name)) { notification in
            // An in-app rename/delete happened (any window). Refresh
            // immediately — the FSEvents path would also catch it, but only
            // after its coalescing latency. Scoped to the root containing the
            // affected URL; only visible Files tabs observe this, preserving
            // the deferred-scan invariant.
            fileBrowserStore.refreshRoots(affecting: notification.object as? URL)
        }
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            sidebarDivider

            Button {
                LineformAppNotification.showSettings.post()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 18, alignment: .center)

                    Text(String(localized: "Settings"))
                        .font(.system(size: 13, weight: .medium))

                    Spacer(minLength: 0)
                }
                // Settings reads dark by default and LIGHTENS on hover (the reverse of the
                // tabs): not hovered → darkest (isSelected), hovered → the quiet grey.
                .foregroundStyle(OutlineSidebarView.tabTextColor(
                    usesDarkChrome: usesDarkChrome,
                    isSelected: !isSettingsHovered,
                    isHovered: false
                ))
                .padding(.leading, OutlineSidebarView.pillInnerLeading)
                .padding(.trailing, OutlineSidebarView.pillInnerLeading)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Hover scoped to the button itself, not the whole bar/divider, so only hovering
            // the Settings row highlights it.
            .onHover { hovering in
                withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) {
                    isSettingsHovered = hovering
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .background(sidebarBackground)
    }

    private var tabPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(OutlineSidebarTab.visibleTabs(hasHistory: hasHistory)) { tab in
                    SidebarTabButton(
                        tab: tab,
                        isSelected: effectiveTab == tab,
                        usesDarkChrome: usesDarkChrome,
                        action: {
                            if tab == .history, selectedTab != .history { tabBeforeHistory = selectedTab }
                            selectedTab = tab
                            let accepted = onSelectTab(tab)
                            selectedTab = OutlineSidebarTab.tabAfterSelecting(tab, accepted: accepted, previous: tabBeforeHistory)
                            if selectedTab != .history { tabBeforeHistory = nil }
                        }
                    )
                    // Exit rides the History row itself (trailing edge) while History is the tab
                    // on screen — History's content draws no header of its own, so the word
                    // "History" appears once. An overlay, so the row keeps its geometry.
                    .overlay(alignment: .trailing) {
                        if OutlineSidebarTab.showsHistoryExit(on: tab, effectiveTab: effectiveTab) {
                            Button(HistorySidebarPresentation.exitTitle, action: onExitHistory)
                                .buttonStyle(SidebarCapsuleButtonStyle(usesDarkChrome: usesDarkChrome, emphasis: .quiet))
                                // The row ends at the picker's 14pt inset; the capsule ends on the
                                // shared trailing inset.
                                .padding(.trailing, -(Self.pillHorizontalInset - Self.sidebarTrailingInset))
                        }
                    }
                }
            }
            .padding(.bottom, Self.tabDividerGap)

            sidebarDivider
                .padding(.horizontal, 0)
        }
        .padding(.horizontal, Self.pillHorizontalInset)
        .padding(.top, 12)
    }

    private var sidebarDivider: some View {
        Rectangle()
            .fill(OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome).opacity(0.10))
            .frame(height: 0.5)
            .frame(maxWidth: .infinity)
    }

    /// Heading items shown in the outline, with the first H1 (document title/page name)
    /// omitted — it is already visible at the top of the editor.
    private var displayedItems: [MarkdownOutlineItem] {
        if items.first?.level == 1 {
            return Array(items.dropFirst())
        }
        return items
    }

    /// The outline item nearest the top of the current viewport, if any. Choosing the last
    /// heading whose source position is at or before the viewport top means the heading
    /// currently being read is bolded, even when its text line has just scrolled past the top.
    private var activeItemID: String? {
        guard let activeSourceRange else { return nil }
        return displayedItems.last { $0.characterRange.location <= activeSourceRange.location }?.id
    }

    @ViewBuilder
    private var outlineContent: some View {
        if items.isEmpty {
            Text(Self.emptyStateInstruction)
                .font(.system(size: Self.emptyStateFontSize, weight: .medium))
                .foregroundStyle(Self.tabTextColor(usesDarkChrome: usesDarkChrome, isSelected: false, isHovered: false))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Self.pillHorizontalInset + 10)
                .padding(.trailing, Self.pillHorizontalInset)
                .padding(.top, Self.sidebarLeadLineTop)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Self.outlineTree(from: displayedItems)) { node in
                        OutlineSidebarNodeView(
                            node: node,
                            depth: 0,
                            activeItemID: activeItemID,
                            collapsedNodeIDs: $collapsedNodeIDs,
                            usesDarkChrome: usesDarkChrome,
                            jumpToHeading: jumpToHeading
                        )
                    }
                }
                .padding(.horizontal, Self.pillHorizontalInset)
                .padding(.top, Self.sidebarLeadLineTop)
            }
            .scrollContentBackground(.hidden)
        }
    }

    /// Dark chrome draws its background OPAQUE. The 0.94 veil lets the window behind bleed
    /// through, and what is behind differs per theme (Quiet's page is 0.19, Night's 0.09), so a
    /// translucent nav cannot land on one specified hex — it would render two different greys and
    /// neither would be #232323. Light chrome keeps its translucency.
    private var sidebarBackground: Color {
        Self.backgroundColor(usesDarkChrome: usesDarkChrome)
            .opacity(usesDarkChrome ? 1 : Self.backgroundOpacity)
    }

    private var usesDarkChrome: Bool {
        colorScheme == .dark
    }

    static func backgroundColor(usesDarkChrome: Bool) -> Color {
        if usesDarkChrome {
            return Color(nsColor: darkBackgroundNSColor)
        }
        return Color(nsColor: NSColor(calibratedWhite: lightBackgroundWhiteComponent, alpha: 1))
    }

    static func tabAppearanceName(usesDarkChrome: Bool) -> NSAppearance.Name {
        usesDarkChrome ? .darkAqua : .aqua
    }

    static func primaryTextColor(usesDarkChrome: Bool) -> Color {
        Color(nsColor: NSColor(
            calibratedWhite: usesDarkChrome ? darkPrimaryTextWhiteComponent : primaryTextWhiteComponent,
            alpha: 1
        ))
    }

    static func secondaryTextColor(usesDarkChrome: Bool) -> Color {
        Color(nsColor: NSColor(
            calibratedWhite: usesDarkChrome ? darkSecondaryTextWhiteComponent : secondaryTextWhiteComponent,
            alpha: 1
        ))
    }

    /// The selected file row's fill. LIGHT chrome takes AppKit's unemphasized source-list
    /// selection grey — the same swatch Finder and Notes draw — resolved against the sidebar's
    /// OWN themed appearance, never the ambient one: a dynamic `NSColor` read outside
    /// `performAsCurrentDrawingAppearance` picks up the system light/dark, which is the
    /// `usesDarkChrome` threading rule stated for every other colour in this file. Deliberately
    /// grey rather than accent-tinted — accent fill under an accent label is what made the row
    /// hard to read on the dark themes.
    /// Resolved ONCE per appearance rather than per call: this is read from `rowBackgroundStyle`,
    /// which SwiftUI re-evaluates on every body pass of every visible row, and each miss would
    /// allocate an `NSAppearance` and re-resolve a dynamic colour on the main thread.
    /// The light swatch is then lifted toward the sidebar page by this fraction — a
    /// lighter, quieter grey than AppKit's, which reads heavy against this sidebar's near-white
    /// (0.988) page.
    static let rowSelectionFillLightening: CGFloat = 0.55
    /// DARK chrome does not use AppKit's grey at all: that swatch is LIGHTER than this nav, so a
    /// selected row glowed. It recesses instead — a well cut into the nav, darker than both the
    /// nav and the hover fill. That also puts the blue label at ~4.3:1 here, against 2.8:1 on the
    /// grey it replaces. Light chrome is UNCHANGED by this.
    /// #282828 — neutral, like the nav, and sRGB for the same reason.
    static let darkRowSelectionFillWhiteComponent: CGFloat = 40.0 / 255.0
    static func rowSelectionFillNSColor(usesDarkChrome: Bool) -> NSColor {
        if let cached = cachedRowSelectionFill[usesDarkChrome] { return cached }
        if usesDarkChrome {
            let recessed = NSColor(
                srgbRed: darkRowSelectionFillWhiteComponent,
                green: darkRowSelectionFillWhiteComponent,
                blue: darkRowSelectionFillWhiteComponent,
                alpha: 1
            )
            cachedRowSelectionFill[true] = recessed
            return recessed
        }
        var resolved = NSColor.unemphasizedSelectedContentBackgroundColor
        NSAppearance(named: tabAppearanceName(usesDarkChrome: usesDarkChrome))?
            .performAsCurrentDrawingAppearance {
                resolved = NSColor.unemphasizedSelectedContentBackgroundColor
                    .usingColorSpace(.sRGB) ?? resolved
            }
        if !usesDarkChrome {
            let page = NSColor(calibratedWhite: lightBackgroundWhiteComponent, alpha: 1)
                .usingColorSpace(.sRGB) ?? .white
            resolved = resolved.blended(withFraction: rowSelectionFillLightening, of: page)
                ?? resolved
        }
        cachedRowSelectionFill[usesDarkChrome] = resolved
        return resolved
    }

    static func rowSelectionFillColor(usesDarkChrome: Bool) -> Color {
        Color(nsColor: rowSelectionFillNSColor(usesDarkChrome: usesDarkChrome))
    }

    /// The selected file row's label and icon: the system blue Finder draws over that same grey.
    /// `systemBlue` rather than `controlAccentColor` — this is specified as *blue*, so it must not
    /// follow a pink or graphite accent setting. Dynamic like the fill, so it is resolved against
    /// the sidebar's OWN appearance (the light and dark system blues differ) and memoized per
    /// appearance for the same reason: this is read on every body pass of every visible row.
    static func rowSelectionLabelNSColor(usesDarkChrome: Bool) -> NSColor {
        if let cached = cachedRowSelectionLabel[usesDarkChrome] { return cached }
        var resolved = NSColor.systemBlue
        NSAppearance(named: tabAppearanceName(usesDarkChrome: usesDarkChrome))?
            .performAsCurrentDrawingAppearance {
                resolved = NSColor.systemBlue.usingColorSpace(.sRGB) ?? resolved
            }
        cachedRowSelectionLabel[usesDarkChrome] = resolved
        return resolved
    }

    static func rowSelectionLabelColor(usesDarkChrome: Bool) -> Color {
        Color(nsColor: rowSelectionLabelNSColor(usesDarkChrome: usesDarkChrome))
    }

    /// Main-thread only (SwiftUI body evaluation and the tests that mirror it), which is what
    /// makes these unsynchronised dictionaries safe.
    @MainActor private static var cachedRowSelectionFill: [Bool: NSColor] = [:]
    @MainActor private static var cachedRowSelectionLabel: [Bool: NSColor] = [:]

    /// `~`-relative, and clipped from the LEFT when long so the tail — the part that actually
    /// distinguishes `Test Folder` from `Test Folder/Test Folder` — always survives.
    /// Static so it is unit-testable without building a view.
    static func abbreviatedWorkspacePath(
        _ path: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path,
        limit: Int = 44
    ) -> String {
        // Match the home directory only on a COMPONENT boundary. A bare `hasPrefix` abbreviates
        // `/Users/carlostarrats/x` against a home of `/Users/carlos` into `~tarrats/x` — a path
        // that never existed, in the one message whose whole job is to name the real folder.
        var display = path
        if path == homeDirectory {
            display = "~"
        } else if path.hasPrefix(homeDirectory + "/") {
            display = "~" + path.dropFirst(homeDirectory.count)
        }
        if display.count > limit {
            display = "…" + display.suffix(limit)
        }
        return display
    }

    // MARK: - Unified leading geometry

    /// The single icon column every section aligns to (icon left edge, measured from the
    /// sidebar's content edge). Disclosure chevrons hang in the reserved slot to the LEFT of
    /// this column (the Finder/Xcode source-list convention), so tab icons, Settings, outline
    /// rows, the Files sort row, root icons, and file/folder icons all share one vertical line.
    static let sidebarIconColumnLeading: CGFloat = 22
    /// Disclosure chevron (Files tree AND root headers): a small glyph right-aligned in this slot
    /// with `filesChevronToIconGap` to the icon, so the chevron sits close to the folder/doc icon
    /// it discloses. Slot + gap = 16 = the icon column's offset from the content edge, so the icon
    /// column is unchanged whether or not a chevron is drawn.
    /// Command-click on a file row opens it in a NEW TAB instead of replacing the current one —
    /// the browser/Finder convention. Static and flag-taking so it is testable without an event.
    /// Option and Control are excluded deliberately: Option-click is a system drag-copy modifier
    /// and Control-click IS the context menu, which must not also open a tab behind the menu.
    static func opensInNewTab(modifiers: NSEvent.ModifierFlags) -> Bool {
        modifiers.contains(.command) && !modifiers.contains(.control) && !modifiers.contains(.option)
    }
    static let filesChevronSlotWidth: CGFloat = 12
    static let filesChevronToIconGap: CGFloat = 4
    /// Horizontal inset of the tab-picker / Settings / outline pills from the sidebar edge.
    /// The pill's own internal leading padding then carries the icon to `sidebarIconColumnLeading`.
    static let pillHorizontalInset: CGFloat = 14
    static let pillInnerLeading: CGFloat = 8
    /// Symmetric breathing room above and below the divider under the three tabs. Applied as
    /// the tabs' bottom padding AND each tab-content's top padding so the line sits centered.
    static let tabDividerGap: CGFloat = 16

    // MARK: - Tab / Settings text states (no pill; state is carried by text color)

    static let tabSelectedLightWhite: CGFloat = 0.16
    static let tabUnselectedLightWhite: CGFloat = 0.56
    static let tabUnselectedHoverLightWhite: CGFloat = 0.30
    static let tabSelectedDarkWhite: CGFloat = 0.93
    static let tabUnselectedDarkWhite: CGFloat = 0.56
    static let tabUnselectedHoverDarkWhite: CGFloat = 0.82

    /// Text/icon color for a tab or the Settings button. Selected reads darkest; an
    /// unselected item is a quiet grey that darkens on hover (never a background fill).
    static func tabTextColor(usesDarkChrome: Bool, isSelected: Bool, isHovered: Bool) -> Color {
        let white: CGFloat
        if isSelected {
            white = usesDarkChrome ? tabSelectedDarkWhite : tabSelectedLightWhite
        } else if isHovered {
            white = usesDarkChrome ? tabUnselectedHoverDarkWhite : tabUnselectedHoverLightWhite
        } else {
            white = usesDarkChrome ? tabUnselectedDarkWhite : tabUnselectedLightWhite
        }
        return Color(nsColor: NSColor(calibratedWhite: white, alpha: 1))
    }
}

private struct OutlineSidebarNodeView: View {
    var node: OutlineSidebarView.OutlineNode
    var depth: Int
    var activeItemID: String?
    @Binding var collapsedNodeIDs: Set<String>
    // Threaded from the theme (see SidebarTabButton) rather than read from ambient colorScheme,
    // which a nested Button re-derives from the window's drift-prone effectiveAppearance.
    var usesDarkChrome: Bool
    var jumpToHeading: (MarkdownOutlineItem) -> Void

    private var isCollapsed: Bool {
        collapsedNodeIDs.contains(node.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            OutlineSidebarRow(
                node: node,
                depth: depth,
                isActive: node.id == activeItemID,
                isCollapsed: isCollapsed,
                usesDarkChrome: usesDarkChrome,
                toggleCollapsed: toggleCollapsed,
                jumpToHeading: jumpToHeading
            )

            if !isCollapsed {
                ForEach(node.children) { child in
                    OutlineSidebarNodeView(
                        node: child,
                        depth: depth + 1,
                        activeItemID: activeItemID,
                        collapsedNodeIDs: $collapsedNodeIDs,
                        usesDarkChrome: usesDarkChrome,
                        jumpToHeading: jumpToHeading
                    )
                }
            }
        }
    }

    private func toggleCollapsed() {
        if isCollapsed {
            collapsedNodeIDs.remove(node.id)
        } else {
            collapsedNodeIDs.insert(node.id)
        }
    }
}

private struct OutlineSidebarRow: View {
    var node: OutlineSidebarView.OutlineNode
    var depth: Int
    var isActive: Bool
    var isCollapsed: Bool
    var usesDarkChrome: Bool
    var toggleCollapsed: () -> Void
    var jumpToHeading: (MarkdownOutlineItem) -> Void
    @State private var isHovered = false

    var body: some View {
        Button {
            jumpToHeading(node.item)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(rowForegroundColor)
                    .frame(width: 18)

                Text(node.item.title)
                    .font(.system(size: 13, weight: isActive ? .bold : baseFontWeight))
                    .foregroundStyle(rowForegroundColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            // Icon rides the shared column: pill inner leading (8) + depth indent, inside the
            // outline content's 14pt inset, lands the icon at `sidebarIconColumnLeading` (22).
            .padding(.leading, OutlineSidebarView.pillInnerLeading + CGFloat(depth) * OutlineSidebarView.filesTreeIndentStep)
            .padding(.trailing, OutlineSidebarView.pillInnerLeading)
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome)
                        .opacity(isHovered ? OutlineSidebarView.rowHoverFillOpacity : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) {
                isHovered = hovering
            }
        }
        .accessibilityLabel(String(localized: "Jump to heading \(node.item.title)"))
    }

    /// The non-active weight; the active heading swaps to `.bold` (see body).
    private var baseFontWeight: Font.Weight {
        node.item.level == 1 ? .medium : .regular
    }

    private var rowForegroundColor: Color {
        OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome)
    }
}

private struct SidebarTabButton: View {
    let tab: OutlineSidebarTab
    let isSelected: Bool
    // Threaded from the theme, NOT read from @Environment(\.colorScheme): this Button's label is a
    // nested SwiftUI control whose colorScheme re-derives from the window's effectiveAppearance,
    // which can lag/drift from the active theme (see WindowChromeReader). Passing the theme's value
    // keeps the selected/hover text color correct even mid-transition.
    let usesDarkChrome: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18, alignment: .center)

                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))

                Spacer(minLength: 0)
            }
            // No pill: the selected tab reads darkest, unselected tabs are a quiet grey that
            // darkens on hover. The icon rides the shared `sidebarIconColumnLeading`.
            .foregroundStyle(foregroundColor)
            .padding(.leading, OutlineSidebarView.pillInnerLeading)
            .padding(.trailing, OutlineSidebarView.pillInnerLeading)
            .frame(height: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) {
                isHovered = hovering
            }
        }
    }

    private var foregroundColor: Color {
        OutlineSidebarView.tabTextColor(
            usesDarkChrome: usesDarkChrome,
            isSelected: isSelected,
            isHovered: isHovered
        )
    }
}

/// Abstraction over security-scoped URL access so tests can observe the scope lifecycle.
/// The workspace folder's scope must be HELD while the workspace is set — not flashed on
/// transiently around a directory scan — or file reads (document open, live reload) fail
/// with "you don't have permission" after every relaunch.
protocol SecurityScopedResourceAccessing {
    /// Begins security-scoped access. Returns false when the URL carries no scope
    /// (e.g. a plain path or a same-session NSOpenPanel URL, which needs none).
    func beginAccess(to url: URL) -> Bool
    /// Ends access previously begun with `beginAccess(to:)`. Only call after a `true` return.
    func endAccess(to url: URL)
}

struct URLSecurityScopedResourceAccessor: SecurityScopedResourceAccessing {
    func beginAccess(to url: URL) -> Bool { url.startAccessingSecurityScopedResource() }
    func endAccess(to url: URL) { url.stopAccessingSecurityScopedResource() }
}

/// One Workspace Folder's live state inside a window's `OutlineFileBrowserStore`. Every rule the
/// single workspace had holds per workspace: its own held security scope, FSEvents monitor,
/// debounced rescan, scan generation, cached snapshot (keyed by `id`, never the path) and root.
final class WorkspaceSlot {
    let id: UUID
    var folder: WorkspaceFolder
    /// Written ONLY through `OutlineFileBrowserStore.setURL(_:for:)`, which retargets this
    /// workspace's watcher on every write.
    fileprivate(set) var url: URL?
    var heldScopeURL: URL?
    var monitor: DirectoryChangeMonitoring?
    var pendingRescan: DispatchWorkItem?
    var generation: UInt64 = 0
    var lastItems: [OutlineFileTreeItem] = []
    var root: OutlineFileRoot

    init(folder: WorkspaceFolder) {
        id = folder.id
        self.folder = folder
        root = OutlineFileRoot(
            id: OutlineFileBrowserStore.workspaceRootID(for: folder.id),
            title: folder.name,
            systemImage: "folder",
            state: .unassigned,
            items: []
        )
    }
}

final class OutlineFileBrowserStore: ObservableObject {
    // Production container. Debug builds intentionally ship no iCloud entitlement,
    // so this resolves to nil there and the Files sidebar shows iCloud as
    // unavailable — which keeps local/CI build churn from ever touching (and
    // letting macOS purge) the real users' production container.
    static let iCloudContainerIdentifier = "iCloud.com.lineform.app"
    static let iCloudSnapshotDefaultsKey = LineformSettingKeys.iCloudSnapshot
    static let workspaceBookmarkDefaultsKey = LineformSettingKeys.workspaceBookmark
    static let workspaceSnapshotDefaultsKey = LineformSettingKeys.workspaceSnapshot
    static let showsHiddenFoldersDefaultsKey = LineformSettingKeys.showsHiddenFolders
    static let iCloudSortOrderDefaultsKey = LineformSettingKeys.iCloudSortOrder
    static let workspaceSortOrderDefaultsKey = LineformSettingKeys.workspaceSortOrder
    static let lastKnownICloudAvailableDefaultsKey = LineformSettingKeys.lastKnownICloudAvailable
    static let maximumTreeDepth = OutlineFileScanner.maximumTreeDepth
    /// Trailing debounce for FSEvents-driven rescans (Task 5). Autosave-while-typing writes
    /// fire the monitor; without a debounce each coalesced tick ran the recursive directory
    /// walk synchronously on the main thread ~every `DirectoryEventMonitor.coalescingLatency`
    /// (0.5s), which is the large-workspace typing hitch. MUST exceed that latency: during
    /// continuous churn FSEvents delivers a callback roughly every `coalescingLatency`, so a
    /// longer debounce is guaranteed to keep resetting (never fire) until the churn stops —
    /// converting the mid-typing hitch into a single settle-after-pause rescan.
    static let directoryRescanDebounceInterval: TimeInterval = 0.75
    static let supportedFileExtensions = OutlineFileScanner.supportedFileExtensions
    /// Directory names always hidden from the tree, even with "Show hidden folders" on —
    /// build/vcs noise that is never useful reading material.
    static let excludedDirectoryNames = OutlineFileScanner.excludedDirectoryNames
    static let workspacePickerTitle = String(localized: "Choose a Lineform Workspace")
    static let workspacePickerMessage = String(localized: "Select the folder you want to show in Lineform's Files sidebar. Your files stay where they are.")
    static let workspacePickerPrompt = String(localized: "Add")

    @Published var iCloudRoot = OutlineFileRoot(
        id: "icloud",
        title: "Lineform",
        systemImage: "icloud",
        state: .unavailable,
        items: []
    )
    /// One root per Workspace Folder, in the order they were added (empty while the Workspace
    /// Folders switch is off or no folder is added). Published from `slots` by `publishWorkspaceRoots`.
    @Published private(set) var workspaceRoots: [OutlineFileRoot] = []

    /// The root the sidebar shows when there is no workspace to show: the "Workspace" header with
    /// the Choose pill (which opens Add Folder…), so the Files tab is never blank.
    static var unassignedWorkspaceRoot: OutlineFileRoot {
        OutlineFileRoot(
            id: workspacePlaceholderRootID,
            title: String(localized: "Workspace"),
            systemImage: "folder",
            state: .unassigned,
            items: []
        )
    }
    static let workspacePlaceholderRootID = "workspace"
    /// A workspace root's id: stable per workspace (its UUID), never its path, so collapse state
    /// and the cached tree survive a rename in Finder.
    static func workspaceRootID(for id: UUID) -> String { "workspace:" + id.uuidString }
    static func isWorkspaceRootID(_ id: String) -> Bool {
        id == workspacePlaceholderRootID || id.hasPrefix("workspace:")
    }

    /// The first workspace's root, or the unassigned placeholder.
    var workspaceRoot: OutlineFileRoot { workspaceRoots.first ?? Self.unassignedWorkspaceRoot }

    /// The roots ⌘K and All Files search read: iCloud, then every workspace.
    var searchableRoots: [OutlineFileRoot] { [iCloudRoot] + workspaceRoots }

    @Published var showsHiddenFolders = false {
        didSet {
            guard oldValue != showsHiddenFolders else { return }
            defaults.set(showsHiddenFolders, forKey: Self.showsHiddenFoldersDefaultsKey)
            // Showing hidden entries needs a scan (they were never enumerated); hiding them
            // re-scans live roots too so the backing snapshot and the display stay in sync.
            // Cached/disconnected fallbacks still filter in memory because no live scan is
            // possible there. Same path as the Files tab appearing (main-actor, user-initiated).
            refreshICloudRoot()
            refreshAllWorkspaceRoots()
        }
    }

    /// Whether the iCloud container resolved on this machine the LAST time any scan
    /// ran, persisted across launches. Surfaces that need "is iCloud a thing here"
    /// BEFORE the deferred Files-tab scan (the adaptive root-collapse lock, the
    /// Settings modal's first frame) read this instead of live root state — which is
    /// hardcoded `.unavailable` until a scan and would otherwise flash locked/wrong
    /// UI on iCloud machines. Optimistic `true` when never recorded, so fresh
    /// installs (mostly real users with iCloud) don't flash either.
    @Published private(set) var lastKnownICloudAvailable = true

    /// True once refreshICloud() has run this session. Quick-open (⌘K) reads this to
    /// trigger the deferred iCloud scan exactly once per session instead of on every
    /// palette open — the Files tab's every-appearance refresh is unchanged.
    private(set) var hasPerformedICloudScan = false

    private func recordICloudAvailability(_ available: Bool) {
        guard available != lastKnownICloudAvailable else { return }
        lastKnownICloudAvailable = available
        defaults.set(available, forKey: Self.lastKnownICloudAvailableDefaultsKey)
    }

    /// Per-section sort preferences (spec: independent for iCloud and workspace, like Muse).
    @Published var iCloudSortOrder = OutlineFileSortOrder.name {
        didSet {
            guard oldValue != iCloudSortOrder else { return }
            defaults.set(iCloudSortOrder.rawValue, forKey: Self.iCloudSortOrderDefaultsKey)
            applySortOrderChange(toICloudRoot: true)
        }
    }
    @Published var workspaceSortOrder = OutlineFileSortOrder.name {
        didSet {
            guard oldValue != workspaceSortOrder else { return }
            defaults.set(workspaceSortOrder.rawValue, forKey: Self.workspaceSortOrderDefaultsKey)
            applySortOrderChange(toICloudRoot: false)
        }
    }

    /// A sort change re-scans a live root so its snapshot, dates, and directory contents are
    /// refreshed together. Only cached/disconnected trees fall back to an in-memory re-sort.
    private func applySortOrderChange(toICloudRoot: Bool) {
        if toICloudRoot {
            if resolvedICloudDocumentsURL != nil {
                refreshICloudRoot()
            } else {
                lastICloudItems = OutlineFileSortOrder.sorted(lastICloudItems, by: iCloudSortOrder)
                if iCloudRoot.showsTree {
                    iCloudRoot.items = filteredForDisplay(lastICloudItems)
                }
            }
        } else {
            for slot in slots {
                if slot.url != nil, slot.root.state == .available {
                    refreshWorkspaceRoot(slot)
                } else {
                    slot.lastItems = OutlineFileSortOrder.sorted(slot.lastItems, by: workspaceSortOrder)
                    if slot.root.showsTree {
                        slot.root.items = filteredForDisplay(slot.lastItems)
                    }
                }
            }
            publishWorkspaceRoots()
        }
    }

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let iCloudDocumentsURLProvider: (FileManager) -> URL?
    private let iCloudDownloader: UbiquitousItemDownloader
    private let scopeAccessor: SecurityScopedResourceAccessing
    private let directoryMonitorFactory: DirectoryChangeMonitorFactory
    /// Trailing debounce interval for monitor-driven rescans (0 → run synchronously, the
    /// test fast-path). Only the FSEvents `onChange` path is debounced; every user-initiated
    /// refresh stays instant.
    private let directoryRescanDebounce: TimeInterval
    private var pendingICloudRescan: DispatchWorkItem?
    /// When true (production), the recursive `items(in:)` walk runs on `scanQueue` and its
    /// result is applied back on the main thread — so a ~35ms+ scan of thousands of files never
    /// blocks typing/file-switching (Task 5 escalation). Default false keeps the walk inline
    /// and synchronous: concurrency is opt-in at the one production site, and the existing test
    /// suite keeps asserting synchronously (never a race by default).
    private let runsScanInBackground: Bool
    private let scanQueue = DispatchQueue(label: "com.lineform.outline.directory-scan", qos: .userInitiated)
    /// Latest-wins guards: bumped at each refresh entry so a background scan whose apply arrives
    /// after a newer refresh started (e.g. the workspace was reassigned meanwhile) is discarded.
    private(set) var iCloudScanGeneration: UInt64 = 0
    private var iCloudMonitor: DirectoryChangeMonitoring?
    /// Whether the Files tab wants live watching right now. Tracked separately from the
    /// monitors because a root can be watchable-but-unassigned (no workspace chosen yet):
    /// choosing one mid-session must start its monitor even though none existed before.
    private var isWatchingForExternalChanges = false
    /// The resolved iCloud Documents URL from the last successful refresh; nil until the
    /// deferred first scan has run (so watching can never resolve the container itself).
    private var resolvedICloudDocumentsURL: URL?
    private var lastICloudItems: [OutlineFileTreeItem] = []
    /// This window's workspaces, in order. Each carries every per-folder rule the single workspace
    /// had (held scope, monitor, debounced rescan, generation, snapshot, root).
    private var slots: [WorkspaceSlot] = []
    /// Scopes of removed workspaces still held because a tab in this window has a file under
    /// them: releasing one would bring back "you don't have permission" mid-session (the 1.1.1
    /// bug). Released by `releaseUnusedWorkspaceScopes()` once no tab holds such a file.
    private var deferredScopeReleases: [URL] = []
    /// The files this window's tabs hold, read when a workspace's scope would be released.
    /// Set by `EditorContainerView`; empty in tests unless they set it.
    var openFileURLs: () -> [URL] = { [] }
    /// The Workspace Folders switch as this store last applied it.
    @Published private(set) var workspaceFoldersEnabled = false

    // MARK: Amber dots (change marks)

    /// Each listed document's dot, keyed by `FileIdentity.key`, as last worked out. Folders never
    /// get one; a file open in any tab or window never does.
    @Published private(set) var unreadStates: [String: UnreadState] = [:]
    /// True only while a Files tab shows this store's tree: the dots are worked out then and
    /// never otherwise (the deferred-scan rule; nothing at launch or view construction).
    private var showsUnreadDots = false
    private var unreadGeneration: UInt64 = 0
    private var fingerprintObserver: NSObjectProtocol?

    func unreadState(for url: URL) -> UnreadState? {
        unreadStates[FileIdentity.key(for: url)]
    }

    /// The Files tab appeared (true) or went (false).
    func setShowsUnreadDots(_ shows: Bool) {
        guard shows != showsUnreadDots else { return }
        showsUnreadDots = shows
        if shows {
            // Another device's fingerprints arrived: a dot shown before them may go.
            // Delivered on the main queue, where the store runs.
            nonisolated(unsafe) weak let store = self
            fingerprintObserver = NotificationCenter.default.addObserver(
                forName: SaveFingerprintStore.didChangeNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { store?.refreshUnread() }
            }
            refreshUnread()
        } else if let observer = fingerprintObserver {
            NotificationCenter.default.removeObserver(observer)
            fingerprintObserver = nil
        }
    }

    /// Works out every listed document's dot OFF the main thread (the scanner stats, and hashes
    /// only a file whose size or date moved, cached), then publishes on the main thread. A newer
    /// refresh drops an older one's result.
    func refreshUnread() {
        guard showsUnreadDots else { return }
        let roots = [iCloudRoot] + workspaceRoots
        let urls = roots.flatMap { Self.dotCandidates(in: $0.items) }
        guard !urls.isEmpty else {
            if !unreadStates.isEmpty { unreadStates = [:] }
            return
        }
        // The store runs on the main thread (its scans apply there); a file open in any tab or
        // window never gets a dot.
        let open = MainActor.assumeIsolated {
            Set(EditorTabStore.allOpenTabs.compactMap(\.fileURL).map { FileIdentity.key(for: $0) })
        }
        unreadGeneration &+= 1
        let generation = unreadGeneration
        // The same main-thread convention as `performScan` (the store is not @MainActor).
        nonisolated(unsafe) weak let store = self
        DispatchQueue.global(qos: .utility).async {
            // Made here on first use, off the main thread.
            let scanner = MacChangeMarks.records.unread
            var found: [String: UnreadState] = [:]
            for url in urls {
                let key = FileIdentity.key(for: url)
                let state = scanner.state(for: url, isOpen: open.contains(key))
                if state.isUnread { found[key] = state }
            }
            DispatchQueue.main.async {
                guard let store, store.showsUnreadDots, generation == store.unreadGeneration else { return }
                if found != store.unreadStates { store.unreadStates = found }
            }
        }
    }

    private static let dotExtensions: Set<String> = ["md", "markdown", "txt"]

    private static func dotCandidates(in items: [OutlineFileTreeItem]) -> [URL] {
        var result: [URL] = []
        var stack = items
        while let item = stack.popLast() {
            if item.isDirectory {
                stack.append(contentsOf: item.children)
            } else if dotExtensions.contains(item.url.pathExtension.lowercased()) {
                result.append(item.url)
            }
        }
        return result
    }

    /// The first workspace's folder (the save panel's proposal), or nil.
    var workspaceURL: URL? { slots.first?.url }

    /// The folder a workspace root scans, for the path shown on the row and in the empty state.
    func workspaceURL(forRootID id: String) -> URL? {
        slots.first { $0.root.id == id }?.url
    }

    /// Where a workspace root's folder lives ("Dropbox", "This Mac"), or nil.
    func workspaceLocation(forRootID id: String) -> String? {
        slots.first { $0.root.id == id }?.folder.location
    }

    init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        iCloudDocumentsURLProvider: @escaping (FileManager) -> URL? = OutlineFileBrowserStore.lineformICloudDocumentsURL,
        iCloudDownloader: UbiquitousItemDownloader? = nil,
        scopeAccessor: SecurityScopedResourceAccessing = URLSecurityScopedResourceAccessor(),
        directoryMonitorFactory: DirectoryChangeMonitorFactory? = nil,
        directoryRescanDebounce: TimeInterval = OutlineFileBrowserStore.directoryRescanDebounceInterval,
        runsScanInBackground: Bool = false
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        self.iCloudDocumentsURLProvider = iCloudDocumentsURLProvider
        self.iCloudDownloader = iCloudDownloader ?? fileManager
        self.scopeAccessor = scopeAccessor
        self.directoryRescanDebounce = directoryRescanDebounce
        self.runsScanInBackground = runsScanInBackground
        // The background scan path uses FileManager.default (FileManager isn't Sendable), so an
        // injected non-default FileManager is honored ONLY on the synchronous path. Guard the
        // mismatch: a test/variant injecting a fake FileManager with background scanning would
        // silently diverge (sync branch uses the fake, background branch uses .default).
        assert(
            !runsScanInBackground || fileManager === FileManager.default,
            "runsScanInBackground uses FileManager.default; injecting a non-default FileManager is unsupported"
        )
        self.directoryMonitorFactory = directoryMonitorFactory ?? { url, onChange in
            DirectoryEventMonitor(url: url, onChange: onChange)
        }
        // Set before any refresh. IMPORTANT: `didSet` observers on @Published properties DO
        // fire for plain assignments made in init (the assignment goes through the wrapper's
        // setter — unlike plain stored properties), so initialize the backing storage
        // directly. A persisted showsHiddenFolders=true would otherwise trigger the
        // init-forbidden main-thread iCloud scan via its didSet.
        _showsHiddenFolders = Published(initialValue: defaults.bool(forKey: Self.showsHiddenFoldersDefaultsKey))
        // One global Sort row now drives both roots, so the two persisted keys must agree. They
        // could disagree only on a profile carried over from 1.2.0, which had a separate row per
        // section: the row reads the iCloud key while the workspace tree is SCANNED with the
        // workspace key, so the label described an order the files were not in. Reconcile once
        // at load, preferring the workspace value: a user with no iCloud
        // root visible could only ever have set that one.
        //
        // Assigned through the `Published(initialValue:)` backing storage, never by plain
        // assignment — a plain assignment here fires the didSet observers, and theirs run the
        // init-forbidden iCloud scan.
        let storedICloudSort = OutlineFileSortOrder(rawValue: defaults.string(forKey: Self.iCloudSortOrderDefaultsKey) ?? "")
        let storedWorkspaceSort = OutlineFileSortOrder(rawValue: defaults.string(forKey: Self.workspaceSortOrderDefaultsKey) ?? "")
        let sortOrder = storedWorkspaceSort ?? storedICloudSort ?? .name
        if storedICloudSort != storedWorkspaceSort {
            defaults.set(sortOrder.rawValue, forKey: Self.iCloudSortOrderDefaultsKey)
            defaults.set(sortOrder.rawValue, forKey: Self.workspaceSortOrderDefaultsKey)
        }
        _iCloudSortOrder = Published(initialValue: sortOrder)
        _workspaceSortOrder = Published(initialValue: sortOrder)
        _lastKnownICloudAvailable = Published(
            initialValue: defaults.object(forKey: Self.lastKnownICloudAvailableDefaultsKey) as? Bool ?? true
        )
        loadICloudSnapshot()
        // One-time move of the single workspace bookmark into the list (switch stored ON only
        // when a bookmark existed). Reads defaults and resolves one bookmark; scans nothing.
        WorkspaceFolderList.migrateIfNeeded(in: defaults) { data in
            Self.resolveWorkspaceBookmark(data)?.url.lastPathComponent
        }
        _workspaceFoldersEnabled = Published(initialValue: WorkspaceFolderList.isEnabled(in: defaults))
        // Each workspace: its cached snapshot, its bookmark resolved and its scope HELD, then the
        // same workspace refresh init always ran. The live iCloud scan resolves the ubiquity
        // container and enumerates the directory, which is expensive and must not run on the
        // main thread at construction (it blocks launch and perturbs hosted-view layout). It is
        // deferred to refreshICloud(), called when the Files tab is actually shown.
        reconcileWorkspaceSlots(with: currentWorkspaceFolders())
    }

    /// Performs the live iCloud container scan. Call this when the Files tab
    /// becomes visible (or from tests); it is intentionally not run at init.
    func refreshICloud() {
        hasPerformedICloudScan = true
        refreshICloudRoot()
    }

    /// Re-scans the workspace folder (same path init uses). Exposed for tests that
    /// assert the held security scope survives re-scans.
    func refreshWorkspace() {
        refreshAllWorkspaceRoots()
    }

    private func refreshAllWorkspaceRoots() {
        for slot in slots {
            refreshWorkspaceRoot(slot)
        }
    }

    /// Starts watching every root for external file-system changes. Called when the
    /// Files tab becomes visible, AFTER refreshICloud() has resolved the container —
    /// this never resolves or scans anything itself, preserving the deferred-scan
    /// invariant. Idempotent while watching.
    func beginWatchingForExternalChanges() {
        isWatchingForExternalChanges = true
        for slot in slots {
            startMonitor(for: slot)
        }
        if iCloudMonitor == nil, let url = resolvedICloudDocumentsURL {
            iCloudMonitor = directoryMonitorFactory(url) { [weak self] in
                self?.scheduleICloudRescan()
            }
        }
    }

    /// Stops watching (Files tab hidden / view gone). Cheap to call repeatedly. Also cancels
    /// any pending debounced rescan: once the tab is hidden a late walk is wasted work, and
    /// the next tab-appear rescans anyway.
    func endWatchingForExternalChanges() {
        isWatchingForExternalChanges = false
        for slot in slots {
            slot.monitor?.stop()
            slot.monitor = nil
            slot.pendingRescan?.cancel()
            slot.pendingRescan = nil
        }
        iCloudMonitor?.stop()
        iCloudMonitor = nil
        pendingICloudRescan?.cancel()
        pendingICloudRescan = nil
    }

    /// Starts one workspace's FSEvents monitor on its CURRENT url (no-op without one, or while
    /// the Files tab is not watching).
    private func startMonitor(for slot: WorkspaceSlot) {
        guard isWatchingForExternalChanges, slot.monitor == nil, let url = slot.url else { return }
        slot.monitor = directoryMonitorFactory(url) { [weak self, weak slot] in
            guard let slot else { return }
            self?.scheduleWorkspaceRescan(slot)
        }
    }

    /// Trailing-debounced rescan for one workspace root, fed by its FSEvents monitor only.
    /// Autosave-while-typing churn keeps resetting the timer so the recursive directory walk
    /// runs once after the burst settles instead of on every coalesced tick (Task 5). Mirrors
    /// `DocumentReloadController`'s debounce, including the `interval == 0` synchronous
    /// fast-path used by tests. User-initiated refreshes call `refreshWorkspaceRoot(_:)` directly.
    private func scheduleWorkspaceRescan(_ slot: WorkspaceSlot) {
        slot.pendingRescan?.cancel()
        guard directoryRescanDebounce > 0 else {
            refreshWorkspaceRoot(slot)
            return
        }
        let work = DispatchWorkItem { [weak self, weak slot] in
            guard let self, let slot else { return }
            slot.pendingRescan = nil
            self.refreshWorkspaceRoot(slot)
        }
        slot.pendingRescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + directoryRescanDebounce, execute: work)
    }

    /// Trailing-debounced rescan for the iCloud root, fed by the FSEvents monitor only.
    private func scheduleICloudRescan() {
        pendingICloudRescan?.cancel()
        guard directoryRescanDebounce > 0 else {
            refreshICloudRoot()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingICloudRescan = nil
            self?.refreshICloudRoot()
        }
        pendingICloudRescan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + directoryRescanDebounce, execute: work)
    }

    /// Targeted refresh after an in-app rename/delete: re-scan only the root containing
    /// `url` (nil or unmatched → both), keeping the app-wide broadcast cheap when several
    /// windows show Files tabs. Only called from visible Files tabs, so the iCloud
    /// resolution stays as sanctioned as the tab-appear refresh.
    func refreshRoots(affecting url: URL?) {
        func rootContains(_ root: URL?) -> Bool {
            guard let root, let path = url?.standardizedFileURL.path else { return false }
            let rootPath = root.standardizedFileURL.path
            return path == rootPath || path.hasPrefix(rootPath + "/")
        }

        let containing = slots.filter { rootContains($0.url) }
        let inICloud = rootContains(resolvedICloudDocumentsURL)
        if containing.isEmpty, !inICloud {
            // Nil or unmatched: every root, as before.
            refreshAllWorkspaceRoots()
            refreshICloudRoot()
            return
        }
        for slot in containing {
            refreshWorkspaceRoot(slot)
        }
        if inICloud {
            refreshICloudRoot()
        }
    }

    // MARK: - Workspace Folders

    /// The sidebar's Choose / Change pill: Add Folder… (the same panel as Settings). Adding from
    /// the sidebar also turns the Workspace Folders switch on, so the folder shows.
    @MainActor
    func chooseWorkspaceFolder() {
        Self.presentAddWorkspaceFolderPanel(defaults: defaults, turnsSwitchOn: true)
    }

    /// The native folder panel, as a sheet on the key Lineform window (asynchronous `begin` when
    /// there is none, never `runModal()`), with New Folder. Nothing is scanned before the writer
    /// accepts a folder. Then the folder is checked (not twice, not inside or holding another
    /// workspace or Lineform's iCloud folder), bookmarked with its security scope, appended, and
    /// every window is told; each window's store resolves the bookmark and holds its own scope.
    /// A refused folder shows the reason in an alert on the same window and nothing is added.
    @MainActor
    static func presentAddWorkspaceFolderPanel(
        defaults: UserDefaults = .standard,
        turnsSwitchOn: Bool = false,
        completion: @escaping (WorkspaceFolder?) -> Void = { _ in }
    ) {
        let panel = folderSelectionPanel()
        let presentingWindow = NSApp.keyWindow
        let handle: (NSApplication.ModalResponse) -> Void = { [weak panel] response in
            guard response == .OK, let url = panel?.url else { return completion(nil) }
            switch addWorkspaceFolder(url, defaults: defaults, ownFolders: lineformOwnFolders()) {
            case .success(let folder):
                if turnsSwitchOn { defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders) }
                LineformAppNotification.workspaceFoldersChanged.post()
                NSAccessibility.post(
                    element: NSApp as Any,
                    notification: .announcementRequested,
                    userInfo: [.announcement: String(localized: "Added \(folder.name)"), .priority: NSAccessibilityPriorityLevel.high.rawValue]
                )
                completion(folder)
            case .failure(let refusal):
                let alert = NSAlert()
                alert.messageText = refusal.message
                alert.addButton(withTitle: String(localized: "OK"))
                if let presentingWindow {
                    alert.beginSheetModal(for: presentingWindow) { _ in }
                } else {
                    alert.runModal()
                }
                completion(nil)
            }
        }

        // This folder augments the already-open editor window, so keep the native browser visibly
        // attached to that window. The former application-modal `runModal()` floated on its own and
        // could read as Finder rather than as the result of Lineform's Choose button.
        if let presentingWindow {
            panel.beginSheetModal(for: presentingWindow, completionHandler: handle)
        } else {
            // A defensive fallback for tests or an unusual responder-chain invocation with no key
            // window. It remains asynchronous so selecting a folder never nests the app's run loop.
            panel.begin(completionHandler: handle)
        }
    }

    /// Lineform's own folders, which already show as their own root: its iCloud folder when the
    /// container resolves (only after the writer accepted a folder — never at launch).
    static func lineformOwnFolders(fileManager: FileManager = .default) -> [WorkspaceFolderList.ShownFolder] {
        lineformICloudDocumentsURL(fileManager: fileManager).map { [.init(name: "Lineform", url: $0)] } ?? []
    }

    /// Checks and appends an accepted folder: the add rules, a security-scoped bookmark, the
    /// location label, then the list is saved. Internal so tests can add without a panel.
    static func addWorkspaceFolder(
        _ url: URL,
        defaults: UserDefaults,
        ownFolders: [WorkspaceFolderList.ShownFolder]
    ) -> Result<WorkspaceFolder, WorkspaceFolderList.Refusal> {
        var list = WorkspaceFolderList.load(from: defaults)
        let existing = list.folders.compactMap { folder -> WorkspaceFolderList.ShownFolder? in
            guard let resolved = resolveWorkspaceBookmark(folder.bookmark)?.url else { return nil }
            return .init(name: folder.name, url: resolved)
        }
        if let refusal = WorkspaceFolderList.refusal(adding: url, existing: existing, own: ownFolders) {
            return .failure(refusal)
        }
        guard let bookmark = try? url.bookmarkData(
            options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil
        ) else {
            return .failure(.unreadable(url.lastPathComponent))
        }
        let folder = WorkspaceFolder(
            bookmark: bookmark,
            name: url.lastPathComponent,
            location: WorkspaceLocationLabel.label(for: url, localName: thisMacLabel)
        )
        list.append(folder)
        list.save(to: defaults)
        return .success(folder)
    }

    /// Removes a workspace from the list (Settings' ×). Only stops showing it: nothing on disk
    /// is touched. Its cached tree goes too; each window drops its monitor and releases its
    /// scope once no tab there holds a file under it.
    static func removeWorkspaceFolder(id: UUID, defaults: UserDefaults = .standard) {
        var list = WorkspaceFolderList.load(from: defaults)
        guard let removed = list.remove(id: id) else { return }
        list.save(to: defaults)
        defaults.removeObject(forKey: WorkspaceFolderList.snapshotKey(for: id))
        LineformAppNotification.workspaceFoldersChanged.post()
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: String(localized: "Removed \(removed.name)"), .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    static var thisMacLabel: String { String(localized: "This Mac") }

    @MainActor
    private static func folderSelectionPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        // Apple's picker has New Folder built in: the answer to "the folder doesn't exist yet".
        panel.canCreateDirectories = true
        panel.title = Self.workspacePickerTitle
        panel.message = Self.workspacePickerMessage
        panel.prompt = Self.workspacePickerPrompt
        return panel
    }

    /// Resolves a workspace bookmark with its security scope. Does NOT begin access.
    static func resolveWorkspaceBookmark(_ data: Data) -> (url: URL, isStale: Bool)? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        return (url, isStale)
    }

    /// The folders this store should show now: the list, while the switch is on.
    private func currentWorkspaceFolders() -> [WorkspaceFolder] {
        WorkspaceFolderList.isEnabled(in: defaults) ? WorkspaceFolderList.load(from: defaults).folders : []
    }

    /// Re-reads the switch and the list (Settings or another window changed them). Called by the
    /// Files tab while it is visible and on its next appearance, like Show Hidden Folders, and
    /// before ⌘K / All Files' first scan. Unchanged folders are left alone (no re-resolve).
    func reloadWorkspaceFolders() {
        let enabled = WorkspaceFolderList.isEnabled(in: defaults)
        if enabled != workspaceFoldersEnabled { workspaceFoldersEnabled = enabled }
        reconcileWorkspaceSlots(with: currentWorkspaceFolders())
    }

    /// Makes `slots` match `folders`: removed ones are torn down (scope released only when no tab
    /// holds a file under it), new ones load their snapshot, resolve, hold their scope and scan.
    private func reconcileWorkspaceSlots(with folders: [WorkspaceFolder]) {
        let wanted = Set(folders.map(\.id))
        for slot in slots where !wanted.contains(slot.id) {
            tearDown(slot)
        }
        var next: [WorkspaceSlot] = []
        var added: [WorkspaceSlot] = []
        for folder in folders {
            if let slot = slots.first(where: { $0.id == folder.id }) {
                // Another window may have refreshed a stale bookmark or a new name.
                slot.folder = folder
                next.append(slot)
            } else {
                let slot = WorkspaceSlot(folder: folder)
                slot.lastItems = OutlineFileSortOrder.sorted(
                    loadSnapshot(defaultsKey: WorkspaceFolderList.snapshotKey(for: folder.id)),
                    by: workspaceSortOrder
                )
                setURL(resolveAndHold(slot), for: slot)
                next.append(slot)
                added.append(slot)
            }
        }
        slots = next
        for slot in added {
            refreshWorkspaceRoot(slot)
            startMonitor(for: slot)
        }
        releaseUnusedWorkspaceScopes()
        publishWorkspaceRoots()
    }

    /// Stops a removed workspace: its monitor and pending rescan go, a late scan is dropped (the
    /// generation moves on), and its scope is released now or deferred while a tab holds a file
    /// under it.
    private func tearDown(_ slot: WorkspaceSlot) {
        retargetWorkspaceWatcher(slot)
        slot.generation &+= 1
        if let held = slot.heldScopeURL {
            slot.heldScopeURL = nil
            deferredScopeReleases.append(held)
        }
    }

    /// Releases every deferred scope no open tab in this window still reads under. Call when a
    /// tab closes or moves to another file.
    func releaseUnusedWorkspaceScopes() {
        guard !deferredScopeReleases.isEmpty else { return }
        let open = openFileURLs().map { FileIdentity.key(for: $0) }
        deferredScopeReleases.removeAll { scope in
            let scopeKey = FileIdentity.key(for: scope)
            guard !open.contains(where: { $0 == scopeKey || WorkspaceFolderList.isInside($0, scopeKey) }) else {
                return false
            }
            scopeAccessor.endAccess(to: scope)
            return true
        }
    }

    /// Resolves a workspace's bookmark, refreshes it when stale (and its name after a rename),
    /// and HOLDS its scope. A transient start/stop around the directory scan is NOT enough: the
    /// moment the scope is stopped, file reads under the workspace (opening a document from the
    /// sidebar, live reload) fail with "you don't have permission" — which is exactly what users
    /// hit on every launch after a relaunch, since only the bookmark carries the sandbox grant
    /// across launches.
    private func resolveAndHold(_ slot: WorkspaceSlot) -> URL? {
        guard let (url, isStale) = Self.resolveWorkspaceBookmark(slot.folder.bookmark) else { return nil }
        var refreshed = slot.folder
        if isStale, let fresh = try? url.bookmarkData(
            options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil
        ) {
            refreshed.bookmark = fresh
        }
        if refreshed.name != url.lastPathComponent { refreshed.name = url.lastPathComponent }
        if refreshed != slot.folder {
            slot.folder = refreshed
            var list = WorkspaceFolderList.load(from: defaults)
            list.update(refreshed)
            list.save(to: defaults)
        }
        holdScope(for: url, in: slot)
        return url
    }

    /// Begins (and keeps) security-scoped access to `url` for one workspace, releasing that
    /// workspace's previously held scope first. No-ops when `url` is already held.
    private func holdScope(for url: URL, in slot: WorkspaceSlot) {
        guard slot.heldScopeURL != url else { return }
        if let held = slot.heldScopeURL {
            scopeAccessor.endAccess(to: held)
            slot.heldScopeURL = nil
        }
        if scopeAccessor.beginAccess(to: url) {
            slot.heldScopeURL = url
        }
    }

    /// Publishes each slot's root, skipping an identical list so SwiftUI does not re-diff it.
    private func publishWorkspaceRoots() {
        let roots = slots.map(\.root)
        if roots != workspaceRoots { workspaceRoots = roots }
    }

    deinit {
        iCloudMonitor?.stop()
        pendingICloudRescan?.cancel()
        for slot in slots {
            slot.monitor?.stop()
            slot.pendingRescan?.cancel()
            if let held = slot.heldScopeURL { scopeAccessor.endAccess(to: held) }
        }
        for scope in deferredScopeReleases {
            scopeAccessor.endAccess(to: scope)
        }
    }

    private func loadICloudSnapshot() {
        // Snapshots were saved under whatever sort order was active then; re-sort so a
        // changed preference applies to the cached tree before any live scan runs.
        lastICloudItems = OutlineFileSortOrder.sorted(
            loadSnapshot(defaultsKey: Self.iCloudSnapshotDefaultsKey),
            by: iCloudSortOrder
        )
    }

    private func loadSnapshot(defaultsKey: String) -> [OutlineFileTreeItem] {
        guard let data = defaults.data(forKey: defaultsKey),
              let items = try? JSONDecoder().decode([OutlineFileTreeItem].self, from: data)
        else {
            return []
        }

        return items
    }

    private func saveSnapshot(_ items: [OutlineFileTreeItem], defaultsKey: String) {
        pendingSnapshotSaves.removeValue(forKey: defaultsKey)?.cancel()
        guard let data = try? JSONEncoder().encode(items) else {
            return
        }

        defaults.set(data, forKey: defaultsKey)
    }

    /// Snapshot saves waiting out `datesOnlySnapshotDelay`, by defaults key.
    private var pendingSnapshotSaves: [String: DispatchWorkItem] = [:]
    static let datesOnlySnapshotDelay: TimeInterval = 5

    /// A scan that differs from the last one only in dates: the writer's own autosave of the open
    /// file, every time. The snapshot (a cache for the next launch) still follows, but once the
    /// saves stop, encoded off the main thread: encoding the whole tree and rewriting preferences
    /// on main after every autosave was work the size of the folder, per save, per window.
    private func saveSnapshotSoon(_ items: [OutlineFileTreeItem], defaultsKey: String) {
        pendingSnapshotSaves.removeValue(forKey: defaultsKey)?.cancel()
        let generation = snapshotGeneration[defaultsKey] ?? 0
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.snapshotGeneration[defaultsKey] == generation else { return }
            self.pendingSnapshotSaves[defaultsKey] = nil
            // Same convention as `performScan`: everything but the encoding runs on main.
            nonisolated(unsafe) let store = { [weak self] (data: Data) in
                // A newer scan since then wins, and a removed workspace keeps no snapshot.
                guard let self, self.snapshotGeneration[defaultsKey] == generation,
                      self.keepsSnapshot(forKey: defaultsKey)
                else { return }
                self.defaults.set(data, forKey: defaultsKey)
            }
            DispatchQueue.global(qos: .utility).async {
                guard let data = try? JSONEncoder().encode(items) else { return }
                DispatchQueue.main.async { store(data) }
            }
        }
        pendingSnapshotSaves[defaultsKey] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.datesOnlySnapshotDelay, execute: work)
    }

    /// iCloud's snapshot always; a workspace's only while that workspace is still listed.
    private func keepsSnapshot(forKey defaultsKey: String) -> Bool {
        defaultsKey == Self.iCloudSnapshotDefaultsKey
            || slots.contains { WorkspaceFolderList.snapshotKey(for: $0.id) == defaultsKey }
    }

    /// Bumped by every scan applied for a key, so a deferred save never lands over a newer tree.
    private var snapshotGeneration: [String: Int] = [:]

    /// Whether two scans list the same files and folders, whatever their dates.
    static func sameStructure(_ lhs: [OutlineFileTreeItem], _ rhs: [OutlineFileTreeItem]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (left, right) in zip(lhs, rhs) {
            guard left.url == right.url, left.name == right.name, left.isDirectory == right.isDirectory,
                  left.isHidden == right.isHidden, left.isICloudPlaceholder == right.isICloudPlaceholder,
                  sameStructure(left.children, right.children)
            else { return false }
        }
        return true
    }

    /// The snapshot follows a changed scan: at once when files or folders changed, a little
    /// later when only dates did. Returns whether the structure changed.
    @discardableResult
    private func snapshotChangedScan(_ items: [OutlineFileTreeItem], previous: [OutlineFileTreeItem], defaultsKey: String) -> Bool {
        snapshotGeneration[defaultsKey, default: 0] += 1
        if Self.sameStructure(items, previous) {
            saveSnapshotSoon(items, defaultsKey: defaultsKey)
            return false
        }
        saveSnapshot(items, defaultsKey: defaultsKey)
        return true
    }

    /// Filter a cached tree for display against the current toggle. Live scans already honor
    /// `showsHiddenFolders`, but a snapshot may have been saved under a different toggle value;
    /// this keeps a stale cache (e.g. the disconnected-workspace fallback) consistent.
    private func filteredForDisplay(_ items: [OutlineFileTreeItem]) -> [OutlineFileTreeItem] {
        guard !showsHiddenFolders else { return items }
        return items.compactMap { item in
            guard !item.isHidden else { return nil }
            var visible = item
            visible.children = filteredForDisplay(item.children)
            return visible
        }
    }

    /// Tears down ONE workspace's FSEvents stream (and its pending rescan) so the next
    /// `startMonitor(for:)` creates one on that workspace's CURRENT url. Other workspaces keep
    /// theirs.
    ///
    /// Every write to a workspace's url must call this (`setURL(_:for:)` is the only writer).
    /// `DirectoryEventMonitor` binds the stream to a path string and does not set
    /// `kFSEventStreamCreateFlagWatchRoot`, so a stream on a moved or renamed folder is silently
    /// dead — the tab keeps looking correct while it stops refreshing.
    private func retargetWorkspaceWatcher(_ slot: WorkspaceSlot) {
        slot.monitor?.stop()
        slot.monitor = nil
        // Drop any debounced rescan queued against the old monitor; the caller re-scans directly,
        // so a late fire would only be redundant work.
        slot.pendingRescan?.cancel()
        slot.pendingRescan = nil
    }

    /// The ONLY write to a workspace's url. Always retargets that workspace's watcher.
    private func setURL(_ url: URL?, for slot: WorkspaceSlot) {
        retargetWorkspaceWatcher(slot)
        slot.url = url
    }

    /// Runs the recursive `items(in:)` walk and hands the result to `apply`. In production
    /// (`runsScanInBackground`) the walk runs on `scanQueue` — a ~35ms+ scan of thousands of
    /// files must not block the main thread (typing/file-switching) — and `apply` is invoked
    /// back on the main thread. Otherwise (tests, default) it runs inline and synchronously.
    ///
    /// `apply` is ALWAYS invoked on the main thread here (inline from a main-thread caller, or
    /// via `DispatchQueue.main.async`), so the `nonisolated(unsafe)` capture is safe: the
    /// closure mutates the store only on the main thread. The background path uses
    /// `FileManager.default` rather than the injected `fileManager` because `FileManager` is
    /// not `Sendable`; production always injects `.default` (equivalent), and test doubles use
    /// the synchronous path with their injected `fileManager`.
    private func performScan(
        in url: URL,
        showsHidden: Bool,
        sortOrder: OutlineFileSortOrder,
        apply: @escaping ([OutlineFileTreeItem]) -> Void
    ) {
        // The store isn't @MainActor, so the "everything but the walk runs on main" invariant
        // is convention. Assert it so a future off-main caller crashes loudly (in Debug/CI)
        // instead of racing silently — the `nonisolated(unsafe)` below disables the compiler's
        // one guard against exactly that.
        assert(Thread.isMainThread, "performScan must be called on the main thread")
        guard runsScanInBackground else {
            apply(Self.items(in: url, fileManager: fileManager, showsHiddenFolders: showsHidden, sortOrder: sortOrder))
            return
        }
        nonisolated(unsafe) let applyOnMain = apply
        scanQueue.async {
            let items = OutlineFileBrowserStore.items(
                in: url, fileManager: .default, showsHiddenFolders: showsHidden, sortOrder: sortOrder
            )
            DispatchQueue.main.async { applyOnMain(items) }
        }
    }

    private func refreshICloudRoot() {
        // Bumped up front so an in-flight background scan from a prior refresh is discarded
        // by the generation guard in applyICloudScan (latest-wins).
        iCloudScanGeneration &+= 1
        let generation = iCloudScanGeneration

        // Cleared up front so every early return leaves it nil; only a successful scan
        // (re)establishes the resolved URL the watcher is allowed to use.
        resolvedICloudDocumentsURL = nil

        guard let url = iCloudDocumentsURLProvider(fileManager) else {
            recordICloudAvailability(false)
            iCloudRoot = OutlineFileRoot(
                id: "icloud",
                title: "Lineform",
                systemImage: "icloud",
                state: .unavailable,
                items: []
            )
            return
        }

        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)

        var isDirectory: ObjCBool = false
        guard
            fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            recordICloudAvailability(false)
            iCloudRoot = OutlineFileRoot(
                id: "icloud",
                title: "Lineform",
                systemImage: "icloud",
                state: .unavailable,
                items: []
            )
            return
        }

        recordICloudAvailability(true)
        resolvedICloudDocumentsURL = url
        performScan(in: url, showsHidden: showsHiddenFolders, sortOrder: iCloudSortOrder) { [weak self] items in
            self?.applyICloudScan(items, generation: generation)
        }
    }

    /// Applies a completed iCloud scan on the main thread. Internal + generation-guarded so it
    /// is synchronously unit-testable and so a stale background scan (an older generation, e.g.
    /// after a newer refresh started) is dropped. Mirrors `DocumentReloadController.applyDiskSnapshot`.
    func applyICloudScan(_ items: [OutlineFileTreeItem], generation: UInt64) {
        assert(Thread.isMainThread, "applyICloudScan must run on the main thread (@Published mutation)")
        guard generation == iCloudScanGeneration else { return }
        let previousItems = lastICloudItems
        lastICloudItems = items
        if items != previousItems,
           snapshotChangedScan(items, previous: previousItems, defaultsKey: Self.iCloudSnapshotDefaultsKey) {
            // Keep the user's iCloud working set materialized locally. Evicted
            // (dataless) files otherwise show in search but fail to open or drag,
            // which is one of the failure modes that made files feel "lost."
            // Only when files or folders changed: a scan that differs in dates alone is the
            // writer's own autosave, and re-requesting every file after each one was wasted work.
            Self.ensureDownloaded(items, using: iCloudDownloader)
        }

        let newRoot = OutlineFileRoot(
            id: "icloud",
            title: "Lineform",
            systemImage: "icloud",
            state: .available,
            items: items
        )
        // FSEvents ticks fire for any churn under the tree (temp files, non-Markdown
        // writes); skip the publish when the visible tree is identical so SwiftUI
        // doesn't re-diff it for nothing.
        if newRoot != iCloudRoot {
            iCloudRoot = newRoot
        }
        refreshUnread()
    }

    /// The workspace root's display title: the chosen folder's name, or "Workspace" when unassigned.
    static func workspaceTitle(for url: URL?) -> String {
        url?.lastPathComponent ?? String(localized: "Workspace")
    }

    private func refreshWorkspaceRoot(_ slot: WorkspaceSlot) {
        // Bumped up front so an in-flight background scan from a prior refresh (or from before
        // the workspace was moved or removed) is discarded by the generation guard in
        // applyWorkspaceScan (latest-wins).
        slot.generation &+= 1
        let generation = slot.generation
        let rootID = slot.root.id

        if slot.url == nil, let resolved = resolveAndHold(slot) {
            // A bookmark that did not resolve before (a server not mounted then) may now.
            setURL(resolved, for: slot)
            startMonitor(for: slot)
        }
        guard let workspaceURL = slot.url else {
            // The bookmark no longer resolves: the folder stays listed, unavailable, with its
            // cached tree; it is never removed silently.
            slot.root = OutlineFileRoot(
                id: rootID,
                title: slot.folder.name,
                systemImage: "folder.badge.questionmark",
                state: .disconnected,
                items: filteredForDisplay(slot.lastItems)
            )
            publishWorkspaceRoots()
            return
        }

        if let resolvedURL = resolveAndHold(slot), resolvedURL != workspaceURL {
            // The bookmark followed the folder to a new path, so the FSEvents stream — created
            // with the OLD path string and no `kFSEventStreamCreateFlagWatchRoot` — is now dead
            // and will never fire again. `setURL` retargets THIS workspace's watcher (every url
            // write must); renaming the workspace in Finder used to kill live refresh for the
            // rest of the session while the tree still looked right.
            setURL(resolvedURL, for: slot)
            refreshWorkspaceRoot(slot)
            startMonitor(for: slot)
            return
        }

        var isDirectory: ObjCBool = false
        guard
            fileManager.fileExists(atPath: workspaceURL.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else {
            slot.root = OutlineFileRoot(
                id: rootID,
                title: Self.workspaceTitle(for: workspaceURL),
                systemImage: "folder.badge.questionmark",
                state: .disconnected,
                // Cached snapshot may have been saved while the toggle was ON; re-filter it so
                // hidden items don't leak into a toggle-OFF view while disconnected.
                items: filteredForDisplay(slot.lastItems)
            )
            publishWorkspaceRoots()
            return
        }

        // No transient start/stop here: the workspace scope is held for the store's
        // lifetime (see holdScope(for:in:)), which is what keeps file OPENS working —
        // a scope that ends when this scan returns leaves NSDocumentController reading
        // the user's files with no grant at all. The held scope is a PROCESS-wide grant, so
        // it also covers the background scan thread.
        let url = workspaceURL

        // Seed the visible root from the cached snapshot synchronously so the first frame after
        // launch shows the saved tree and folder name — NOT a "Choose folder"/empty flash —
        // while the background scan runs (the scan is off-main now, so it lands a frame + ~35ms
        // later). On a normal rescan the root is already `.available`, so this is skipped and
        // the background scan reconciles in place.
        if slot.root.state != .available {
            let seededRoot = OutlineFileRoot(
                id: rootID,
                title: Self.workspaceTitle(for: url),
                systemImage: "folder",
                state: .available,
                items: filteredForDisplay(slot.lastItems)
            )
            if seededRoot != slot.root {
                slot.root = seededRoot
                publishWorkspaceRoots()
            }
        }

        performScan(in: url, showsHidden: showsHiddenFolders, sortOrder: workspaceSortOrder) { [weak self, weak slot] items in
            guard let self, let slot else { return }
            self.applyWorkspaceScan(items, url: url, generation: generation, to: slot)
        }
    }

    /// Applies a completed scan to ONE workspace on the main thread. Generation-guarded so a
    /// stale background scan is dropped (one dispatched before the workspace moved or was
    /// removed), and url-guarded (belt-and-suspenders): a scan never lands in a workspace whose
    /// folder is no longer the one scanned, and never in another workspace.
    private func applyWorkspaceScan(_ items: [OutlineFileTreeItem], url: URL, generation: UInt64, to slot: WorkspaceSlot) {
        assert(Thread.isMainThread, "applyWorkspaceScan must run on the main thread (@Published mutation)")
        guard generation == slot.generation, slot.url == url, slots.contains(where: { $0 === slot }) else { return }
        if items != slot.lastItems {
            snapshotChangedScan(items, previous: slot.lastItems, defaultsKey: WorkspaceFolderList.snapshotKey(for: slot.id))
        }
        slot.lastItems = items

        let newRoot = OutlineFileRoot(
            id: slot.root.id,
            title: Self.workspaceTitle(for: url),
            systemImage: "folder",
            state: .available,
            items: items
        )
        // Same publish guard as the iCloud root: don't re-diff an identical tree on
        // every coalesced FSEvents tick.
        if newRoot != slot.root {
            slot.root = newRoot
            publishWorkspaceRoots()
        }
        refreshUnread()
    }

    /// Test hooks: the generation of the workspace whose root has `rootID`, and a direct apply.
    func workspaceScanGeneration(forRootID rootID: String) -> UInt64? {
        slots.first { $0.root.id == rootID }?.generation
    }

    func applyWorkspaceScan(_ items: [OutlineFileTreeItem], url: URL, generation: UInt64, rootID: String) {
        guard let slot = slots.first(where: { $0.root.id == rootID }) else { return }
        applyWorkspaceScan(items, url: url, generation: generation, to: slot)
    }

    /// Internal (not private) so the Settings iCloud probe resolves the SAME folder
    /// the sidebar renders — the container-relative path must live in one place.
    static func lineformICloudDocumentsURL(fileManager: FileManager) -> URL? {
        fileManager
            .url(forUbiquityContainerIdentifier: iCloudContainerIdentifier)?
            .appendingPathComponent("Documents", isDirectory: true)
    }

    /// Requests that every file in the tree be downloaded/kept local. Returns the
    /// files that were successfully requested. Folders are descended into but not
    /// themselves requested; items that cannot be materialized are skipped.
    @discardableResult
    static func ensureDownloaded(
        _ items: [OutlineFileTreeItem],
        using downloader: UbiquitousItemDownloader
    ) -> [URL] {
        var requested: [URL] = []
        for item in items {
            if item.isDirectory {
                requested.append(contentsOf: ensureDownloaded(item.children, using: downloader))
            } else if (try? downloader.startDownloadingUbiquitousItem(at: item.url)) != nil {
                requested.append(item.url)
            }
        }
        return requested
    }

    /// Whether a documents folder has no display-worthy content — used by the
    /// Settings iCloud toggle to decide if the user may hide the iCloud root.
    /// Deliberately CONSERVATIVE: scans with hidden folders INCLUDED (regardless of
    /// the user's Show Hidden Folders setting), so a folder whose only content is
    /// dot-folder Markdown still counts as non-empty — the guard must never allow
    /// hiding a root the sidebar could visibly render files under. It inspects one
    /// child-folder level, matching the document-only sidebar definition without
    /// walking a whole large iCloud tree. Read-only; never writes.
    static func documentsFolderIsEmpty(at url: URL, fileManager: FileManager) -> Bool {
        OutlineFileScanner.documentsFolderIsEmpty(at: url, fileManager: fileManager)
    }

    /// The scan itself lives in the package (`OutlineFileScanner`), shared with the iPhone.
    private static func items(
        in url: URL,
        fileManager: FileManager,
        showsHiddenFolders: Bool,
        sortOrder: OutlineFileSortOrder = .name
    ) -> [OutlineFileTreeItem] {
        OutlineFileScanner.items(in: url, showsHidden: showsHiddenFolders, sortOrder: sortOrder, fileManager: fileManager)
    }
}

private struct OutlineFileBrowserView: View {
    @ObservedObject var store: OutlineFileBrowserStore
    var openFile: (URL) -> Void
    var currentFileURL: URL?
    /// Injected from OutlineSidebarView (which defaults it to .shared for the app) so
    /// tests and previews can isolate the sidebar-affecting settings. Declared before
    /// the defaulted closures so the memberwise init's parameter order matches call sites.
    @ObservedObject var settings: LineformSettingsStore
    // Threaded from the theme (see SidebarTabButton) rather than read from ambient colorScheme:
    // nested rows here are Buttons whose colorScheme re-derives from the window's drift-prone
    // effectiveAppearance, which would flash near-black text on the near-black dark sidebar.
    var usesDarkChrome: Bool
    var renameItem: (OutlineFileTreeItem) -> Void = { _ in }
    var deleteItem: (OutlineFileTreeItem) -> Void = { _ in }
    var revealItem: (OutlineFileTreeItem) -> Void = { _ in }
    var openFileInNewTab: (URL) -> Void = { _ in }
    var openFileInNewWindow: (URL) -> Void = { _ in }
    @State private var collapsedIDs: Set<String> = []
    @State private var isSortHovered = false

    var body: some View {
        // "Show Hidden Folders" now lives in the View menu (⌘⇧.), so the Files tab is just
        // the file tree — no in-sidebar toggle chrome.
        ScrollView {
            LazyVStack(alignment: .leading,
                       spacing: OutlineSidebarView.sidebarLeadToFirstRow - OutlineSidebarView.filesSortRowVerticalPadding) {
                globalSortRow

                if iCloudRootIsVisible {
                    rootView(store.iCloudRoot)
                }
                ForEach(displayedWorkspaceRoots) { root in
                    rootView(root)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OutlineSidebarView.filesContentHorizontalPadding)
            .padding(.top, OutlineSidebarView.sidebarLeadLineTop - OutlineSidebarView.filesSortRowVerticalPadding)
            .padding(.bottom, 14)
        }
        .scrollContentBackground(.hidden)
    }

    private var globalSortRow: some View {
        Menu {
            // An inline Picker (not hand-rolled Buttons) so the checkmark uses the OS's native
            // selection gutter — matching the Font menu in the Reading Experience panel. The
            // hidden label keeps it header-free, and the custom trigger below is unaffected.
            Picker(String(localized: "Sort folders by"), selection: globalSortOrder) {
                ForEach(OutlineFileSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 10, weight: .semibold))
                Text(String(localized: "Sort folders by: \(globalSortOrder.wrappedValue.title)"))
                    .font(.system(size: OutlineSidebarView.sidebarLeadLabelFontSize, weight: .medium))
            }
            // Same quiet grey as the inactive tabs above, darkening on hover.
            .foregroundStyle(OutlineSidebarView.tabTextColor(
                usesDarkChrome: usesDarkChrome,
                isSelected: false,
                isHovered: isSortHovered
            ))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        // Align the sort icon to the shared icon column (content inset 6 + 18 = 24).
        .padding(.leading, OutlineSidebarView.sidebarIconColumnLeading - OutlineSidebarView.filesContentHorizontalPadding)
        .padding(.trailing, 6)
        .padding(.vertical, OutlineSidebarView.filesSortRowVerticalPadding)
        .onHover { hovering in
            withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) {
                isSortHovered = hovering
            }
        }
        .accessibilityLabel(String(localized: "Sort folders by"))
        .accessibilityValue(globalSortOrder.wrappedValue.title)
    }

    private var globalSortOrder: Binding<OutlineFileSortOrder> {
        Binding(
            get: { store.iCloudSortOrder },
            set: { newValue in
                store.iCloudSortOrder = newValue
                store.workspaceSortOrder = newValue
            }
        )
    }

    /// The real folder a root is scanning, for the disambiguating path shown on the row and in
    /// the empty state. Only the workspace root has a user-chosen (and therefore ambiguous)
    /// location; the iCloud root is a fixed app container, so it has nothing to disambiguate.
    private func rootPath(for root: OutlineFileRoot) -> URL? {
        store.workspaceURL(forRootID: root.id)
    }

    /// Every workspace root, or the unassigned "Workspace" header (Choose → Add Folder…) when
    /// there is none to show, so the Files tab is never blank.
    private var displayedWorkspaceRoots: [OutlineFileRoot] {
        store.workspaceRoots.isEmpty ? [OutlineFileBrowserStore.unassignedWorkspaceRoot] : store.workspaceRoots
    }

    private var visibleRootCount: Int {
        (iCloudRootIsVisible ? 1 : 0) + displayedWorkspaceRoots.count
    }

    @ViewBuilder
    private func rootView(_ root: OutlineFileRoot) -> some View {
        // Whether root collapsing is allowed only decides if a chevron is drawn; the chevron
        // slot is ALWAYS reserved so root/file/folder icons stay pinned to the shared icon
        // column whether or not a chevron is visible (no left-shift on lock).
        let usesMinimalWorkspaceChrome = OutlineFileBrowserStore.isWorkspaceRootID(root.id) && visibleRootCount == 1
        // A lone workspace is the Files tab's fixed context, so it stays expanded with no
        // disclosure affordance. With more than one root, every root honors the collapse setting.
        let lockExpanded = self.lockExpanded || usesMinimalWorkspaceChrome

        let isExpanded = OutlineSidebarView.rootCardIsExpanded(
            state: root.state,
            isCollapsed: isRootCollapsed(root.id, lockExpanded: lockExpanded),
            isDimmed: rootIsDimmed(root)
        )

        VStack(alignment: .leading, spacing: 2) {
            OutlineFileRootRow(
                root: root,
                isCollapsed: isRootCollapsed(root.id, lockExpanded: lockExpanded),
                lockExpanded: lockExpanded,
                usesMinimalWorkspaceChrome: usesMinimalWorkspaceChrome,
                usesDarkChrome: usesDarkChrome,
                toggleCollapsed: { toggle(root.id) },
                location: store.workspaceLocation(forRootID: root.id),
                isPrimaryWorkspace: root.id == store.workspaceRoot.id,
                chooseWorkspaceFolder: store.chooseWorkspaceFolder
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            // The row prints only the folder's LAST path component, so two folders of the same
            // name — including a folder nested inside its own namesake — are indistinguishable.
            // NSOpenPanel's `url` is the SELECTED row, not the directory on screen, so expanding
            // a subfolder's disclosure triangle and pressing Choose silently targets that
            // subfolder. Surface the full path so the sidebar can't misrepresent which folder is
            // actually the workspace.
            .help(rootPath(for: root).map { String(localized: "Workspace: \($0.path)") } ?? root.title)

            // A dimmed iCloud root (unavailable or connected-but-empty) reads as inactive: no
            // expandable tree, no empty-state line — just the quiet header.
            if root.showsTree, !isRootCollapsed(root.id, lockExpanded: lockExpanded), !rootIsDimmed(root) {
                if root.items.isEmpty {
                    // Only a connected (.available) empty folder is genuinely "no Markdown." A
                    // disconnected folder's emptiness just means the cached snapshot is empty — the
                    // header's disconnected icon already signals that, so don't claim it's empty.
                    if root.state == .available {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "No Markdown files"))
                            // "No Markdown files" under a name that matches the folder the user
                            // believes they picked reads as a scan failure. Naming the scanned
                            // path is the only thing that distinguishes "this folder is empty"
                            // from "you are looking at a different folder than you think".
                            if let path = rootPath(for: root)?.path {
                                Text(OutlineSidebarView.abbreviatedWorkspacePath(path))
                                    .font(.system(size: 11))
                                    .textSelection(.enabled)
                                    .help(path)
                                    // The visible string is elided from the left; announcing
                                    // "…older/Test Folder" would strand a VoiceOver user with
                                    // exactly the ambiguity this line exists to resolve.
                                    .accessibilityLabel(String(localized: "Scanned folder: \(path)"))
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                        .padding(.leading, OutlineSidebarView.sidebarIconColumnLeading - OutlineSidebarView.filesContentHorizontalPadding)
                        .padding(.trailing, 8)
                        .padding(.vertical, 4)
                    }
                } else {
                    // Render the tree from a FLATTENED list of visible rows in a LazyVStack, so a
                    // large fully-expanded workspace only lays out the rows in the viewport. The
                    // old recursive non-lazy VStacks laid out every row at once (~3,840 on a big
                    // workspace), which froze typing/file-switching (Task 5's real cause). Direct
                    // children start at depth 1 so they indent one step past the root's icon.
                    let rows = OutlineSidebarView.visibleFileRows(root.items, collapsedIDs: collapsedIDs)
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(rows) { flatRow in
                            OutlineFileTreeNodeView(
                                item: flatRow.item,
                                depth: flatRow.depth,
                                collapsedIDs: $collapsedIDs,
                                openFile: openFile,
                                currentFileURL: currentFileURL,
                                usesDarkChrome: usesDarkChrome,
                                renameItem: renameItem,
                                deleteItem: deleteItem,
                                revealItem: revealItem,
                                openFileInNewTab: openFileInNewTab,
                                openFileInNewWindow: openFileInNewWindow,
                                unread: flatRow.item.isDirectory ? nil : store.unreadState(for: flatRow.item.url)
                            )
                        }
                    }
                    .opacity(root.state == .disconnected ? 0.48 : 1)
                    .allowsHitTesting(root.state != .disconnected)
                }
            }
        }
        .opacity(rootIsDimmed(root) ? OutlineSidebarView.filesUnavailableRootOpacity : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            rootCardBackground(isExpanded: isExpanded)
                // Keep the root header centered in its card: the card extends equally beyond
                // the row above and below, without changing content or hit-target geometry.
                .padding(.vertical, -OutlineSidebarView.filesRootCardTopOutset)
        }
    }

    private func rootIsDimmed(_ root: OutlineFileRoot) -> Bool {
        if root.id == "icloud" {
            return OutlineSidebarView.iCloudRootIsDimmed(state: root.state, isEmpty: root.items.isEmpty)
        }
        return root.state == .unavailable
    }

    private var iCloudRootIsVisible: Bool {
        OutlineSidebarView.iCloudRootVisible(
            state: store.iCloudRoot.state,
            showICloudInSidebar: settings.showICloudInSidebar
        )
    }

    /// Whether the root sections are locked open right now: the user's explicit
    /// Settings choice wins; with no choice, a lone Workspace root (iCloud
    /// unavailable or hidden) auto-locks — one section has nothing to collapse
    /// against, and dropping the chevrons reclaims their column. Reads the store's
    /// PERSISTED last-known iCloud availability, not live root state: live state is
    /// hardcoded `.unavailable` until the deferred Files-tab scan, which would
    /// flash locked geometry on every first tab reveal on iCloud machines.
    private var lockExpanded: Bool {
        !LineformSettingsStore.effectiveAllowRootFolderCollapse(
            choice: settings.allowRootFolderCollapseChoice,
            visibleRootCount: (settings.showICloudInSidebar && store.lastKnownICloudAvailable ? 1 : 0)
                + max(1, store.workspaceRoots.count)
        )
    }

    private func isRootCollapsed(_ id: String, lockExpanded: Bool) -> Bool {
        OutlineSidebarView.rootIsCollapsed(
            isInCollapsedSet: collapsedIDs.contains(id),
            lockExpanded: lockExpanded
        )
    }

    private func toggle(_ id: String) {
        if collapsedIDs.contains(id) {
            collapsedIDs.remove(id)
        } else {
            collapsedIDs.insert(id)
        }
    }

    @ViewBuilder
    private func rootCardBackground(isExpanded: Bool) -> some View {
        let shape = RoundedRectangle(
            cornerRadius: OutlineSidebarView.filesRootCardCornerRadius,
            style: .continuous
        )
        if isExpanded {
            shape.fill(
                LinearGradient(
                    colors: [
                        OutlineSidebarView.filesRootCardStartColor(usesDarkChrome: usesDarkChrome),
                        OutlineSidebarView.filesRootCardStartColor(usesDarkChrome: usesDarkChrome).opacity(0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else {
            shape.fill(OutlineSidebarView.filesRootCardStartColor(usesDarkChrome: usesDarkChrome))
        }
    }
}

private struct OutlineFileRootRow: View {
    var root: OutlineFileRoot
    var isCollapsed: Bool
    var lockExpanded: Bool = false
    /// A lone workspace is already the Files tab's context, so it needs no hierarchy chrome. Its
    /// desktop glyph distinguishes the user-selected workspace from a folder in the file tree.
    var usesMinimalWorkspaceChrome = false
    // Threaded from the theme (see SidebarTabButton) rather than read from ambient colorScheme,
    // which a nested Button re-derives from the window's drift-prone effectiveAppearance.
    var usesDarkChrome: Bool
    var toggleCollapsed: () -> Void
    /// Where a workspace lives ("Dropbox"), drawn after its name in the secondary ink.
    var location: String? = nil
    /// The first workspace keeps the tray; each Workspace Folder added after it is a plain folder,
    /// as on the iPhone (owner, 2026-11-28). Neither icon changes when the root opens; only the
    /// folders inside it open and close.
    var isPrimaryWorkspace = true
    var chooseWorkspaceFolder: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // An expandable root uses a chevron; a non-expandable header renders as plain views
            // so VoiceOver doesn't announce an "Expand/Collapse" affordance it can't honor.
            if usesMinimalWorkspaceChrome {
                rootLeadingContent(showsChevron: false)
            } else if showsDisclosure {
                Button(action: toggleCollapsed) {
                    rootLeadingContent(showsChevron: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed
                    ? String(localized: "Expand \(root.title)")
                    : String(localized: "Collapse \(root.title)"))
            } else {
                // The chevron slot is ALWAYS reserved (even when collapse is locked off) so the
                // root icon stays pinned to the shared icon column, aligned with the file/folder
                // icons below it.
                rootLeadingContent(showsChevron: false)
            }

            Spacer(minLength: 0)

            if OutlineFileBrowserStore.isWorkspaceRootID(root.id), root.state != .unavailable {
                if root.state == .disconnected {
                    // The only signal that the workspace folder is gone is this glyph's shape, so
                    // it carries a label rather than being decorative — an unlabelled icon is the
                    // state simply not existing for a VoiceOver user.
                    Image(systemName: OutlineSidebarView.workspaceDisconnectedSystemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                        .accessibilityLabel(String(localized: "Workspace folder unavailable"))
                }

                Button {
                    // Both "Choose" (first assign) and "Change" (swap) open the picker; the assign
                    // path overwrites the bookmark in place, and cancelling leaves the current folder.
                    chooseWorkspaceFolder()
                } label: {
                    Text(workspaceActionTitle)
                }
                .buttonStyle(SidebarCapsuleButtonStyle(
                    usesDarkChrome: usesDarkChrome,
                    emphasis: isChooseAction ? .prominent : .quiet
                ))
            }
        }
        // Chevron hangs at the content edge (the LazyVStack already insets by the chevron
        // column); only a trailing inset, so the Change button ends on the shared trailing inset.
        .padding(.trailing, OutlineSidebarView.sidebarTrailingInset - OutlineSidebarView.filesContentHorizontalPadding)
        .frame(maxWidth: .infinity, minHeight: OutlineSidebarView.filesRootRowHeight, maxHeight: OutlineSidebarView.filesRootRowHeight, alignment: .leading)
        // Root headers are quiet section labels, not file rows — no hover fill (per design:
        // a non-openable folder header shouldn't light up like a selectable row).
        .contentShape(Rectangle())
    }

    private var titleLabel: some View {
        Text(root.title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome))
            .lineLimit(1)
            .opacity(root.state == .disconnected ? 0.48 : 1)
    }

    /// Chevron slot + root icon + title, using the same geometry as the file-tree rows: a small
    /// disclosure glyph right-aligned in a wider slot (nudged toward the icon), with slot + gap
    /// summing to 18 so the root icon stays on the shared icon column. `showsChevron` is false for
    /// a non-collapsible (locked/empty) root, which still reserves the slot so nothing shifts.
    @ViewBuilder
    private func rootLeadingContent(showsChevron: Bool) -> some View {
        HStack(spacing: 0) {
            Group {
                if showsChevron {
                    Image(systemName: chevronSystemImage)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                } else {
                    Color.clear
                }
            }
            .frame(width: OutlineSidebarView.filesChevronSlotWidth, alignment: .trailing)
            .accessibilityHidden(true)

            rootIcon
                .padding(.leading, OutlineSidebarView.filesChevronToIconGap)

            titleLabel
                .padding(.leading, 8)

            if let location {
                // "Notes · Dropbox": tells two same-named workspaces apart.
                Text(verbatim: " · \(location)")
                    .font(.system(size: 12))
                    .foregroundStyle(OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    @ViewBuilder
    private var rootIcon: some View {
        if root.id == "icloud", root.state != .unavailable {
            Image(systemName: "icloud")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                .frame(width: 18, alignment: .center)
                .opacity(root.state == .disconnected ? 0.48 : 1)
                .accessibilityHidden(true)
        } else if OutlineFileBrowserStore.isWorkspaceRootID(root.id), root.state != .unavailable {
            // This denotes the selected workspace rather than a folder in its file tree.
            Image(systemName: isPrimaryWorkspace ? "tray.full" : "folder")
                .font(.system(size: 13, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome))
                .frame(width: 18, alignment: .center)
                .opacity(root.state == .disconnected ? 0.48 : 1)
                .accessibilityHidden(true)
        }
    }

    private var showsDisclosure: Bool {
        OutlineSidebarView.rootDisclosureVisible(
            state: root.state,
            isEmpty: root.items.isEmpty,
            lockExpanded: lockExpanded
        )
    }

    private var chevronSystemImage: String {
        isCollapsed ? "chevron.right" : "chevron.down"
    }

    private var workspaceActionTitle: String {
        root.state == .unassigned
            ? OutlineSidebarView.chooseWorkspaceButtonTitle
            : OutlineSidebarView.changeWorkspaceButtonTitle
    }

    /// The first-time "Choose" call-to-action is the only high-contrast (near-black) button.
    /// Once a workspace exists, "Change" is a secondary action, so it reads as a quiet grey.
    private var isChooseAction: Bool {
        root.state == .unassigned
    }
}

/// The sidebar's small capsule button: Files' Change/Choose and History's Exit and Add
/// Replacement are one control, so they cannot drift apart. `.quiet` is the secondary grey
/// ("Change"); `.prominent` is the first-time near-black call-to-action ("Choose").
struct SidebarCapsuleButtonStyle: ButtonStyle {
    enum Emphasis { case quiet, prominent }

    var usesDarkChrome: Bool
    var emphasis: Emphasis = .quiet

    static let fontSize: CGFloat = 11
    static let horizontalPadding: CGFloat = 10
    static let height: CGFloat = 22

    static func backgroundWhite(usesDarkChrome: Bool, emphasis: Emphasis, isHovered: Bool) -> CGFloat {
        switch emphasis {
        case .prominent:
            // Prominent CTA: near-black (light) / near-white (dark).
            return usesDarkChrome ? (isHovered ? 1.0 : 0.92) : (isHovered ? 0.12 : 0.20)
        case .quiet:
            // Quiet secondary: light grey that shifts on hover.
            return usesDarkChrome ? (isHovered ? 0.48 : 0.40) : (isHovered ? 0.86 : 0.91)
        }
    }

    static func textWhite(usesDarkChrome: Bool, emphasis: Emphasis) -> CGFloat {
        switch emphasis {
        case .prominent: return usesDarkChrome ? 0.10 : 1.0
        // Softer than pure black/white on the light-grey fill.
        case .quiet: return usesDarkChrome ? 0.98 : 0.34
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        CapsuleBody(configuration: configuration, usesDarkChrome: usesDarkChrome, emphasis: emphasis)
    }

    private struct CapsuleBody: View {
        let configuration: ButtonStyleConfiguration
        let usesDarkChrome: Bool
        let emphasis: Emphasis
        @State private var isHovered = false

        var body: some View {
            let style = SidebarCapsuleButtonStyle.self
            configuration.label
                .font(.system(size: style.fontSize, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, style.horizontalPadding)
                .frame(height: style.height)
                .background {
                    Capsule().fill(Color(nsColor: NSColor(calibratedWhite: style.backgroundWhite(
                        usesDarkChrome: usesDarkChrome, emphasis: emphasis, isHovered: isHovered), alpha: 1)))
                }
                .foregroundStyle(Color(nsColor: NSColor(calibratedWhite: style.textWhite(
                    usesDarkChrome: usesDarkChrome, emphasis: emphasis), alpha: 1)))
                .contentShape(Capsule())
                .onHover { hovering in
                    withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) { isHovered = hovering }
                }
        }
    }
}

private struct OutlineFileTreeNodeView: View {
    var item: OutlineFileTreeItem
    var depth: Int
    @Binding var collapsedIDs: Set<String>
    var openFile: (URL) -> Void
    var currentFileURL: URL?
    // Threaded from the theme (see SidebarTabButton) rather than read from ambient colorScheme,
    // which a nested Button re-derives from the window's drift-prone effectiveAppearance — this
    // is the bulk of the Files tab, so a mis-derived value renders the whole tree near-invisible.
    var usesDarkChrome: Bool
    var renameItem: (OutlineFileTreeItem) -> Void = { _ in }
    var deleteItem: (OutlineFileTreeItem) -> Void = { _ in }
    var revealItem: (OutlineFileTreeItem) -> Void = { _ in }
    var openFileInNewTab: (URL) -> Void = { _ in }
    var openFileInNewWindow: (URL) -> Void = { _ in }
    /// The amber dot: changed since it was last opened here (change marks). Never on the file
    /// shown, never on a folder.
    var unread: UnreadState? = nil
    @State private var isHovered = false

    private var isCollapsed: Bool {
        collapsedIDs.contains(item.id)
    }

    private var isSelected: Bool {
        OutlineSidebarView.fileRowIsSelected(
            itemURL: item.url,
            isDirectory: item.isDirectory,
            currentFileURL: currentFileURL
        )
    }

    // A single flat row. Children are NOT rendered here — the parent flattens the visible tree
    // (see OutlineSidebarView.visibleFileRows) and renders every row in one LazyVStack, so the
    // whole tree virtualizes. This view stays responsible for its own row's chrome, indentation
    // (by `depth`), collapse toggle, selection, hover, context menu, and accessibility.
    var body: some View {
        row
    }

    private var row: some View {
        // Keep the reserved disclosure slot so files and folders share the root's fixed icon
        // column. A folder uses that icon column itself: closed shows a folder until hover reveals
        // a right chevron; expanded shows the open folder.
        HStack(spacing: 0) {
            // The dot sits in the file's empty disclosure slot, before its icon and name, so the
            // shared icon column stays where it is.
            ZStack {
                if let dot = shownUnread {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                        .help(dot.editorName.map { String(localized: "Edited by \($0)") }
                              ?? String(localized: "Changed since you last opened it"))
                }
            }
            .frame(width: OutlineSidebarView.filesChevronSlotWidth)

            treeItemImage
                .font(.system(size: treeItemUsesDisclosureGlyph ? 9 : 11, weight: .semibold))
                .foregroundStyle(rowForegroundColor)
                .frame(width: 18)
                .padding(.leading, 2)

            Text(item.name)
                // Selected rows carry weight as well as colour, matching the sidebar's tab
                // buttons — so selection survives being read at a glance, on a grey-only
                // screenshot, or by anyone who can't separate the blue from the fill.
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(rowForegroundColor)
                .lineLimit(1)
                .padding(.leading, 4)

            Spacer(minLength: 0)
        }
        // depth starts at 1 for a root's direct children; the whole child tree begins 6pt past
        // the root chrome, and each deeper level indents one `filesTreeIndentStep` from there.
        .padding(.leading, 6 + CGFloat(depth - 1) * OutlineSidebarView.filesTreeIndentStep)
        .padding(.trailing, 6)
        .frame(maxWidth: .infinity, minHeight: OutlineSidebarView.filesChildRowHeight, maxHeight: OutlineSidebarView.filesChildRowHeight, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(rowBackgroundStyle)
                // The highlight is deliberately inset from the root card's edges. The row's
                // layout remains full width, preserving the shared icon column and hit target.
                .padding(.horizontal, OutlineSidebarView.filesRowBackgroundHorizontalInset)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if item.isDirectory {
                toggleCollapsed()
            } else if OutlineSidebarView.opensInNewTab(modifiers: NSEvent.modifierFlags) {
                openFileInNewTab(item.url)
            } else {
                openFile(item.url)
            }
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: LineformDesign.Motion.hover)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            rowActionButtons(ellipsized: true)
                // macOS 27 hides symbol images in most SwiftUI menus by default. These icons are
                // part of the Files menu's object/destination vocabulary and every row is iconed
                // by design, so opt this one menu back into title-and-icon presentation.
                .labelStyle(.titleAndIcon)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(OutlineSidebarView.fileRowAccessibilityLabel(name: item.name, isDirectory: item.isDirectory,
                                                                         isHidden: item.isHidden, unread: shownUnread))
        .accessibilityHint(item.isDirectory
            ? (isCollapsed ? String(localized: "Expands the folder") : String(localized: "Collapses the folder"))
            : String(localized: "Opens the file"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction {
            if item.isDirectory {
                toggleCollapsed()
            } else {
                openFile(item.url)
            }
        }
        // Right-click must not be the only path to these; VoiceOver users get the same
        // action set (un-ellipsized) from the actions rotor.
        .accessibilityActions {
            rowActionButtons(ellipsized: false)
        }
    }

    /// The single source of truth for a row's actions — used by both the context menu
    /// (ellipsized, matching the File menu's "..." convention) and the VoiceOver rotor,
    /// so the two can't drift apart.
    @ViewBuilder
    private func rowActionButtons(ellipsized: Bool) -> some View {
        // Icons on every row, not just the new ones: a menu with some items iconed and some
        // not reads as broken, and this menu is the only place the two "open elsewhere"
        // destinations exist besides Command-click.
        if !item.isDirectory {
            Button {
                openFileInNewTab(item.url)
            } label: {
                Label(String(localized: "Open in New Tab"), systemImage: "plus.rectangle.on.rectangle")
            }
            Button {
                openFileInNewWindow(item.url)
            } label: {
                Label(String(localized: "Open in New Window"), systemImage: "macwindow.badge.plus")
            }
            Divider()
        }
        Button {
            renameItem(item)
        } label: {
            Label(ellipsized ? String(localized: "Rename...") : String(localized: "Rename"), systemImage: "pencil")
        }
        if !item.isDirectory {
            // No folder delete (spec): a folder's files are too much to trash from a
            // quiet sidebar menu. Files go to the Trash, behind a confirmation.
            Button(role: .destructive) {
                deleteItem(item)
            } label: {
                Label(ellipsized ? String(localized: "Delete...") : String(localized: "Delete"), systemImage: "trash")
            }
        }
        Button {
            revealItem(item)
        } label: {
            Label(String(localized: "Show in Finder"), systemImage: "folder")
        }
    }

    private func toggleCollapsed() {
        if collapsedIDs.contains(item.id) {
            collapsedIDs.remove(item.id)
        } else {
            collapsedIDs.insert(item.id)
        }
    }

    /// One icon column communicates a folder's state: a closed folder keeps the familiar folder
    /// glyph and hover previews its right-facing disclosure chevron; an expanded folder shows
    /// Lineform's open folder (`folder.open`, a custom symbol in the asset catalog: Apple has
    /// none), and hovering it changes only the row's ink. Files remain document glyphs.
    @ViewBuilder
    private var treeItemImage: some View {
        if item.isDirectory, !isCollapsed {
            Image("folder.open")
        } else {
            Image(systemName: treeItemSystemImage)
        }
    }

    private var treeItemSystemImage: String {
        guard item.isDirectory else { return "doc.text" }
        return isHovered ? "chevron.right" : "folder"
    }

    private var shownUnread: UnreadState? {
        guard !item.isDirectory, !isSelected, let unread, unread.isUnread else { return nil }
        return unread
    }

    /// The amber at 3:1 on the row's surface (the sidebar card), resolved for the THREADED
    /// chrome, never the ambient colour scheme.
    private var dotColor: Color {
        let surface = OutlineSidebarView.filesRootCardStartNSColor(usesDarkChrome: usesDarkChrome)
        return Color(nsColor: ChangeMarkPalette.dot(for: Theme.theme(for: .original), on: surface))
    }

    private var treeItemUsesDisclosureGlyph: Bool {
        item.isDirectory && isCollapsed && isHovered
    }

    /// The row fill: the macOS sidebar selection — the system unemphasized selection grey on the
    /// currently-shown file (like Finder/Notes source lists), a fainter text-colored tint on hover
    /// otherwise. Selection wins over hover. Folders take NO fill — they convey hover by darkening
    /// their text/icon instead (they're collapse targets, not openable rows), leaving the settled
    /// `.md` file look untouched.
    private var rowBackgroundStyle: Color {
        if isSelected {
            return OutlineSidebarView.rowSelectionFillColor(usesDarkChrome: usesDarkChrome)
        }
        if item.isDirectory {
            return Color.clear
        }
        return OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome)
            .opacity(isHovered ? OutlineSidebarView.filesRowHoverFillOpacity : 0)
    }

    private var rowForegroundColor: Color {
        if isSelected {
            // Blue label + icon over the grey fill: the pairing Finder's sidebar draws for the
            // selected row. It is the specified look, and it is BELOW WCAG AA (~2.9:1 light,
            // ~2.8:1 dark) — acceptable here only because selection is also carried by the fill,
            // so no information depends on reading the blue. Do not copy this pairing into
            // document ink, which goes through `Theme.readableInk`.
            return OutlineSidebarView.rowSelectionLabelColor(usesDarkChrome: usesDarkChrome)
        }
        if item.isDirectory {
            // Subfolders read a step lighter than files; hovering darkens the whole row
            // (chevron + folder icon + name) toward primary, cueing that it's collapsible.
            return isHovered
                ? OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome)
                : OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome)
        }
        return item.isHidden
            ? OutlineSidebarView.secondaryTextColor(usesDarkChrome: usesDarkChrome)
            : OutlineSidebarView.primaryTextColor(usesDarkChrome: usesDarkChrome)
    }
}

@MainActor
protocol LineformDocumentOpening: AnyObject {
    func openDocument(
        withContentsOf url: URL,
        display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void
    )

    func noteNewRecentDocumentURL(_ url: URL)
}

extension NSDocumentController: LineformDocumentOpening {}

enum LineformSidebarFileOpener {
    @MainActor
    static func open(
        _ url: URL,
        replacing window: NSWindow?,
        updateEditorDocument: @escaping (LineformDocument) -> UUID? = { _ in nil },
        documentController: LineformDocumentOpening = NSDocumentController.shared
    ) {
        guard let window else {
            open(url, documentController: documentController)
            return
        }

        let session = LineformSidebarFileReplacementSession(
            url: url,
            window: window,
            updateEditorDocument: updateEditorDocument,
            documentController: documentController
        )
        session.begin()
    }

    @MainActor
    fileprivate static func open(
        _ url: URL,
        documentController: LineformDocumentOpening
    ) {
        documentController.openDocument(withContentsOf: url, display: true) { _, _, _ in }
    }

    @MainActor
    static func replaceCurrentDocument(
        with url: URL,
        backingDocument: NSDocument,
        window: NSWindow? = nil,
        updateEditorDocument: (LineformDocument) -> UUID?,
        documentController: LineformDocumentOpening = NSDocumentController.shared
    ) throws {
        let loadedDocument = try LineformDocument(contentsOf: url)
        let activeDocumentID = updateEditorDocument(loadedDocument) ?? loadedDocument.id

        backingDocument.fileURL = url
        backingDocument.fileType = LineformDocument.contentType(for: url).identifier
        backingDocument.fileModificationDate = LineformDocument.modificationDate(at: url)
        backingDocument.undoManager?.removeAllActions()
        backingDocument.updateChangeCount(.changeCleared)

        let targetWindow = window ?? backingDocument.windowControllers.first?.window
        targetWindow?.representedURL = url
        targetWindow?.setTitleWithRepresentedFilename(url.path)
        targetWindow?.isDocumentEdited = false
        // SwiftUI's DocumentGroup registers the binding writes made by updateEditorDocument
        // with this NSDocument's undo/change machinery asynchronously — after the
        // synchronous clears above. Without this deferred re-clear the swapped-in document
        // reads as edited though the user typed nothing, and the NEXT sidebar switch shows
        // a spurious unsaved-changes sheet for a file the user never touched.
        DispatchQueue.main.async { [weak backingDocument, weak targetWindow] in
            backingDocument?.undoManager?.removeAllActions()
            backingDocument?.updateChangeCount(.changeCleared)
            targetWindow?.isDocumentEdited = false
        }
        documentController.noteNewRecentDocumentURL(url)
        DocumentSaveStatus.shared.markSaved(
            documentID: activeDocumentID,
            at: LineformDocument.modificationDate(at: url) ?? Date(),
            text: loadedDocument.text
        )
    }
}

@MainActor
private final class LineformSidebarFileReplacementSession: NSObject {
    private let url: URL
    private weak var window: NSWindow?
    private let updateEditorDocument: (LineformDocument) -> UUID?
    private let documentController: LineformDocumentOpening
    private var retainedSession: LineformSidebarFileReplacementSession?

    init(
        url: URL,
        window: NSWindow,
        updateEditorDocument: @escaping (LineformDocument) -> UUID?,
        documentController: LineformDocumentOpening
    ) {
        self.url = url
        self.window = window
        self.updateEditorDocument = updateEditorDocument
        self.documentController = documentController
    }

    func begin() {
        retainedSession = self

        guard let document = window?.windowController?.document else {
            LineformSidebarFileOpener.open(url, documentController: documentController)
            finish()
            return
        }

        if document.fileURL?.standardizedFileURL == url.standardizedFileURL {
            finish()
            return
        }

        document.canClose(
            withDelegate: self,
            shouldClose: #selector(document(_:shouldClose:contextInfo:)),
            contextInfo: nil
        )
    }

    @objc private func document(
        _ document: NSDocument,
        shouldClose: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        guard shouldClose else {
            finish()
            return
        }

        do {
            try LineformSidebarFileOpener.replaceCurrentDocument(
                with: url,
                backingDocument: document,
                window: window,
                updateEditorDocument: updateEditorDocument,
                documentController: documentController
            )
        } catch {
            document.presentError(error)
        }

        finish()
    }

    private func finish() {
        retainedSession = nil
    }
}
