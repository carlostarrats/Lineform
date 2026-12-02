import Combine
import LineformCore
import SwiftUI
import UIKit

/// The writing bar (owner, 2026-12-02; `Lineform-mobile/docs/mockups/writing-bar-aa-paperclip.html`):
/// a floating Liquid Glass pill above the keyboard, as in Notes. 52 pt tall, 10 pt in from each
/// side, 8 pt above the keyboard, its items spread evenly across it. Native glass and native menus;
/// a pressed item only dims, with no tint of its own.
///
/// What it holds (`SelectionController.rowItems`): Ask (while an AI is connected), Aa, then —
/// typing: List (a menu: Bulleted List, Numbered List), Table, the paperclip (a menu: Add Photo,
/// Take Photo, Add File, Add Scanned Text); a selection: Bold, Italic, Link, Replace (a menu: Replace
/// With…, Another Word); the caret on a table row: + Row, + Column, Tidy. Aa swaps the keyboard
/// for the Format panel (`FormatPanel`).
///
/// It is the editor's `inputAccessoryView` (`FormatBarAccessoryView`), so UIKit keeps it on the
/// keyboard through every keyboard motion, the interactive swipe-down included.
///
/// Accessibility:
/// - **Text size.** The bar is chrome of a fixed height, like a toolbar: its text stops growing at
///   `maximumDynamicTypeSize` and every item shows the Large Content Viewer at the accessibility
///   sizes (touch and hold).
/// - **Targets.** Every item's button is at least 44 × 44 pt (`ChipTargetLayout`).
/// - **VoiceOver and Voice Control.** Each item's label names the command ("Insert Table", "Ask
///   Claude"); its input labels include the word on the key ("Table", "Ask"). The first time the
///   bar appears in a session (with VoiceOver on), a low-priority announcement says so.
struct SelectionRow: View {
    @ObservedObject var controller: SelectionController
    var profile: ReadingProfile

    /// The mockup's `.bar`: 52 pt tall, 26 pt corners (a capsule), 10 pt from the screen's sides,
    /// 8 pt above the keyboard, 6 pt inside padding.
    static let height: CGFloat = 52
    static let sideMargin: CGFloat = 10
    static let keyboardGap: CGFloat = 8
    static let horizontalPadding: CGFloat = 6
    /// The bar's whole height on the keyboard: the pill and its gap.
    static var accessoryHeight: CGFloat { height + keyboardGap }
    /// The mockup's `.it`: 40 pt drawn, 10 pt side padding.
    static let itemDrawnHeight: CGFloat = 40
    static let itemHorizontalPadding: CGFloat = 10
    /// The least each item's target is, whatever it draws.
    static let itemTargetSide: CGFloat = 44
    /// The bar's text grows to here and no further; past it the Large Content Viewer takes over.
    static let maximumDynamicTypeSize: DynamicTypeSize = .xxxLarge

    var body: some View {
        let theme = Theme.theme(for: profile)
        let isDark = theme.usesDarkChrome
        let inks = PhoneInk(theme: theme, userInterfaceStyle: isDark ? .dark : .light)
        let blue = inks.color(.lineformBlue)
        let ink = isDark ? Color.white : Color(red: 0x1F / 255, green: 0x1F / 255, blue: 0x1F / 255)
        HStack(spacing: 0) {
            ForEach(Array(controller.items.enumerated()), id: \.element) { index, item in
                if index > 0 { Spacer(minLength: 0) }
                button(for: item, blue: blue, isDark: isDark)
                    .accessibilityShowsLargeContentViewer {
                        if let symbol = item.largeContentSymbol { Image(systemName: symbol) }
                        Text(item.title(aiName: controller.model.aiName))
                    }
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, Self.sideMargin)
        .buttonStyle(FormatChipStyle())
        .foregroundStyle(ink)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Format"))
        .accessibilityIdentifier("selection.row")
        .onAppear { Self.announceAppearance() }
    }

    /// What VoiceOver hears when the bar rises.
    static var appearanceAnnouncement: String {
        String(localized: "Formatting options available at the bottom of the screen.")
    }

    /// Whether the bar has already told VoiceOver it is there in this app session.
    @MainActor static var didAnnounceThisSession = false

    /// Queues `appearanceAnnouncement` at low priority while VoiceOver runs, once per app session;
    /// returns whether it did. `post` is the system's announcement (replaced by the tests).
    @MainActor @discardableResult
    static func announceAppearance(
        isVoiceOverRunning: Bool = UIAccessibility.isVoiceOverRunning,
        post: @MainActor (AttributedString) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) -> Bool {
        guard isVoiceOverRunning, !didAnnounceThisSession else { return false }
        didAnnounceThisSession = true
        var announcement = AttributedString(appearanceAnnouncement)
        announcement.accessibilitySpeechAnnouncementPriority = .low
        post(announcement)
        return true
    }

    @ViewBuilder
    private func button(for item: SelectionRowItem, blue: Color, isDark: Bool) -> some View {
        let title = item.title(aiName: controller.model.aiName)
        ChipTargetLayout {
            switch item {
            case .list:
                Menu {
                    Button(String(localized: "Bulleted List"), systemImage: "list.bullet") { controller.applyList(ordered: false) }
                    Button(String(localized: "Numbered List"), systemImage: "list.number") { controller.applyList(ordered: true) }
                } label: {
                    face(item, blue: blue, isDark: isDark)
                }
                .menuStyle(.button)
                // The mockup's order, top to bottom, even though the menu opens upward.
                .menuOrder(.fixed)
            case .attach:
                Menu {
                    Button(String(localized: "Add Photo"), systemImage: "photo.on.rectangle") { controller.pickImage(from: .photos) }
                    // The camera's two, each hidden where the system can't do it (the Simulator).
                    if LineformTextView.canTakePhoto {
                        Button(String(localized: "Take Photo"), systemImage: "camera") { controller.pickImage(from: .camera) }
                    }
                    Button(String(localized: "Add File"), systemImage: "folder") { controller.pickImage(from: .files) }
                    if controller.canAddScannedText {
                        Button(String(localized: "Add Scanned Text"), systemImage: "text.viewfinder") { controller.addScannedText() }
                    }
                } label: {
                    face(item, blue: blue, isDark: isDark)
                }
                .menuStyle(.button)
                // The mockup's order, top to bottom, even though the menu opens upward.
                .menuOrder(.fixed)
            case .replace:
                Menu {
                    ForEach(controller.replaceChoices, id: \.self) { choice in
                        Button(choice.title(aiName: controller.model.aiName)) { controller.perform(choice) }
                    }
                } label: {
                    face(item, blue: blue, isDark: isDark)
                }
                .menuStyle(.button)
                // The mockup's order, top to bottom, even though the menu opens upward.
                .menuOrder(.fixed)
            default:
                Button {
                    controller.perform(item)
                } label: {
                    face(item, blue: blue, isDark: isDark)
                }
            }
        }
        .accessibilityLabel(title)
        .accessibilityInputLabels([Text(title), Text(item.keyText)])
    }

    /// One item: 40 pt tall, 10 pt side padding, no fill.
    private func face(_ item: SelectionRowItem, blue: Color, isDark: Bool) -> some View {
        label(for: item, blue: blue)
            .padding(.horizontal, Self.itemHorizontalPadding)
            .frame(minWidth: Self.itemTargetSide, minHeight: Self.itemDrawnHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    /// The item's face, as in the mockup: Ask with its sparkle in blue, Aa, B bold, icons for List,
    /// Table, Link and the paperclip, and words for Replace and the table commands.
    @ViewBuilder
    private func label(for item: SelectionRowItem, blue: Color) -> some View {
        switch item {
        case .askAI:
            HStack(spacing: 5) {
                Image(systemName: "sparkles.2")
                    .font(.system(size: 13, weight: .medium))
                word(SelectionRowItem.askShortTitle, weight: .semibold, size: 16)
            }
            .foregroundStyle(blue)
        case .format:
            symbol("textformat", size: 19)
        case .bold:
            symbol("bold")
        case .italic:
            symbol("italic")
        case .list:
            symbol("list.bullet")
        case .insertTable:
            symbol("tablecells")
        case .attach:
            symbol("paperclip")
        case .link:
            symbol("link")
        default:
            word(item.keyText, size: 15)
        }
    }

    private func symbol(_ name: String, size: CGFloat = 17) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .regular))
            .dynamicTypeSize(...Self.maximumDynamicTypeSize)
    }

    private func word(_ text: String, weight: Font.Weight = .regular, size: CGFloat) -> some View {
        Text(verbatim: text)
            .font(.system(size: size, weight: weight))
            .lineLimit(1)
            .fixedSize()
            .dynamicTypeSize(...Self.maximumDynamicTypeSize)
    }
}

/// Lays its one subview (an item's button) out at the size it draws, but gives the button at
/// least `SelectionRow.itemTargetSide` square, centred: the target overflows evenly and never
/// moves the item.
struct ChipTargetLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.unspecified) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let drawn = subview.sizeThatFits(.unspecified)
        let side = SelectionRow.itemTargetSide
        subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                      proposal: ProposedViewSize(width: max(drawn.width, side), height: max(drawn.height, side)))
    }
}

/// A bar item while pressed: dimmed, as the system's bar buttons do — never tinted.
struct FormatChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.45 : 1)
    }
}

/// The bar's home: the editor's input accessory view, so it moves with the keyboard (or the Format
/// panel), the interactive swipe-down included. `SelectionRow.accessoryHeight` tall while the bar
/// shows (the pill and the gap under it, both see-through around the pill), 0 otherwise.
final class FormatBarAccessoryView: UIInputView {
    /// The reading profile the bar draws for (`SelectionController.showRowNow` sets it).
    final class Style: ObservableObject {
        @Published var profile: ReadingProfile = .original
    }

    let style = Style()
    private weak var controller: SelectionController?
    private let host: UIHostingController<FormatBarContent>
    private var phaseObservation: AnyCancellable?
    /// The bar shows: the view is `SelectionRow.accessoryHeight` tall.
    private(set) var isShowing = false

    init(controller: SelectionController) {
        host = UIHostingController(rootView: FormatBarContent(controller: controller, style: style))
        self.controller = controller
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 0), inputViewStyle: .default)
        allowsSelfSizing = true
        autoresizingMask = .flexibleHeight
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        clipsToBounds = false
        // The bar's SwiftUI content must never move for the keyboard or the home indicator: a
        // hosting controller inside the keyboard's accessory otherwise gets the keyboard's (and,
        // with a hardware keyboard, the home indicator's) safe area and shifts the bar up.
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.isHidden = true
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.view.topAnchor.constraint(equalTo: topAnchor),
            host.view.heightAnchor.constraint(equalToConstant: SelectionRow.height),
        ])
        phaseObservation = controller.$phase.sink { [weak self] phase in
            MainActor.assumeIsolated { self?.setShowing(phase == .row) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Touches in the see-through margins around the pill reach nothing here (the gap under it,
    /// the sides): only the pill itself is the bar.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isShowing else { return false }
        return point.y <= SelectionRow.height && super.point(inside: point, with: event)
    }

    /// With a hardware keyboard UIKit puts the accessory at the very bottom of the screen, over
    /// the home indicator: the bar grows by the bottom safe area so it sits above it. With the
    /// software keyboard it never does (mid swipe-down that made the bar jump by 34 pt).
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric,
               height: isShowing ? SelectionRow.accessoryHeight + hardwareKeyboardInset : 0)
    }

    /// The bottom safe area, only while no software keyboard is up (a hardware keyboard alone).
    var hardwareKeyboardInset: CGFloat {
        let software = controller?.hasSoftwareKeyboard ?? false
        return software ? 0 : safeAreaInsets.bottom
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        invalidateIntrinsicContentSize()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        controller?.formatBarDidLayout(self)
    }

    private func setShowing(_ shows: Bool) {
        guard shows != isShowing else { return }
        isShowing = shows
        host.view.isHidden = !shows
        invalidateIntrinsicContentSize()
    }
}

/// The accessory's SwiftUI content: the bar, for the style's profile, while it shows.
struct FormatBarContent: View {
    @ObservedObject var controller: SelectionController
    @ObservedObject var style: FormatBarAccessoryView.Style

    var body: some View {
        if controller.phase == .row {
            SelectionRow(controller: controller, profile: style.profile)
        }
    }
}

/// What the selection puts at the bottom of the page besides the format row (which rides on the
/// keyboard as its accessory): the comment field. (The AI's requests, replies and decisions live
/// in the AI sheet, `AISheetView`.) It ignores the keyboard's safe area and places itself from the keyboard's frame
/// (`SelectionRowPlacement`), so it sits just above the keyboard, or above the home indicator.
/// Transitions are `LineformDesign.Motion.standard` through `EditorMotionPolicy` (a plain fade
/// under Reduce Motion).
struct SelectionBottomChrome: View {
    @ObservedObject var controller: SelectionController
    @ObservedObject private var keyboard: SelectionKeyboardTracker
    var profile: ReadingProfile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(controller: SelectionController, profile: ReadingProfile) {
        self.controller = controller
        _keyboard = ObservedObject(wrappedValue: controller.keyboard)
        self.profile = profile
    }

    private var transition: AnyTransition {
        EditorMotionPolicy.fadeAndMoveTransition(y: 24, reduceMotion: reduceMotion)
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 8) {
                Spacer(minLength: 0)
                switch controller.phase {
                case .hidden, .row:
                    // The row is the keyboard's accessory (`FormatBarAccessoryView`), never here.
                    EmptyView()
                case .comment:
                    CommentField(controller: controller, profile: profile)
                        .padding(.horizontal, 8)
                        .transition(transition)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, SelectionRowPlacement.bottomPadding(
                keyboardOverlap: keyboard.overlap, safeAreaBottom: proxy.safeAreaInsets.bottom
            ))
        }
        .ignoresSafeArea(.keyboard)
        .onPreferenceChange(AIReviewCardTopKey.self) { [controller] top in
            MainActor.assumeIsolated { controller.aiCardTopInWindow = top }
        }
        .animation(
            EditorMotionPolicy.animation(.easeOut(duration: LineformDesign.Motion.standard), reduceMotion: reduceMotion),
            value: controller.phase
        )
        .animation(EditorMotionPolicy.animation(.easeOut(duration: 0.2), reduceMotion: reduceMotion), value: controller.aiStatus)
        .animation(EditorMotionPolicy.animation(.easeOut(duration: LineformDesign.Motion.standard), reduceMotion: reduceMotion),
                   value: controller.aiState == .idle)
    }
}

extension View {
    /// The floating-card chrome of the Menu and Aa buttons: the page colour, the hairline and the
    /// soft shadow (`LineformDesign.FloatingCard`).
    func floatingCardChrome(theme: Theme, cornerRadius: CGFloat) -> some View {
        let isDark = theme.usesDarkChrome
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(shape.fill(Color(uiColor: theme.backgroundColor)))
            .overlay(
                shape.strokeBorder(
                    isDark
                        ? Color.white.opacity(LineformDesign.FloatingCard.hairlineOpacityDark)
                        : Color.black.opacity(LineformDesign.FloatingCard.hairlineOpacityLight),
                    lineWidth: LineformDesign.FloatingCard.hairlineWidth
                )
            )
            .clipShape(shape)
            .shadow(
                color: .black.opacity(
                    isDark ? LineformDesign.FloatingCard.shadowOpacityDark : LineformDesign.FloatingCard.shadowOpacityLight
                ),
                radius: LineformDesign.FloatingCard.shadowRadius,
                x: LineformDesign.FloatingCard.shadowOffset.width,
                y: LineformDesign.FloatingCard.shadowOffset.height
            )
    }
}

// MARK: - The Format sheet

/// Aa's Format sheet, Notes' own treatment (owner, 2026-12-02): Apple's standard sheet, titled
/// Format, with the system ✕. The keyboard and the bar go while it is up, the caret stays in the
/// page, and the page behind is never dimmed: the writer sees and taps the text being formatted.
/// ✕ or a swipe down closes it and the keyboard comes back. It is as tall as its contents.
final class FormatSheetController: UINavigationController {
    private let content: UIHostingController<FormatPanelContent>
    private let onClose: () -> Void
    private var laidOutBarHeight: CGFloat = 0
    private weak var controller: SelectionController?
    private var undoItem: UIBarButtonItem?
    /// Changes made while the sheet is up: undo is dimmed until there is one, so it never reaches
    /// back past the sheet into the writer's typing.
    private var changesInSheet = 0
    nonisolated(unsafe) private var undoObservers: [NSObjectProtocol] = []

    init(controller: SelectionController, onClose: @escaping () -> Void) {
        content = UIHostingController(rootView: FormatPanelContent(controller: controller, style: controller.formatBar.style))
        self.onClose = onClose
        self.controller = controller
        super.init(rootViewController: content)
        content.view.backgroundColor = .clear
        // Notes' title: "Format" at the leading edge, title-3 bold, with no glass behind it.
        content.title = String(localized: "Format")
        content.navigationItem.largeTitleDisplayMode = .never
        content.navigationItem.titleView = UIView()
        let title = UILabel()
        title.text = String(localized: "Format")
        title.font = UIFontMetrics(forTextStyle: .title3)
            .scaledFont(for: .systemFont(ofSize: 20, weight: .bold), maximumPointSize: 28)
        title.adjustsFontForContentSizeCategory = true
        title.accessibilityTraits = .header
        let titleItem = UIBarButtonItem(customView: title)
        titleItem.hidesSharedBackground = true
        content.navigationItem.leftBarButtonItem = titleItem
        let close = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) }
        )
        // Undo beside ✕ (owner, 2026-12-02): the keyboard is away, so the sheet carries it.
        let undo = UIBarButtonItem(
            image: UIImage(systemName: "arrow.uturn.backward"),
            primaryAction: UIAction { [weak self] _ in
                guard let self, self.changesInSheet > 0 else { return }
                self.controller?.undoFromFormatSheet()
                self.refreshUndo()
            }
        )
        undo.accessibilityLabel = String(localized: "Undo")
        undoItem = undo
        content.navigationItem.rightBarButtonItems = [close, .fixedSpace(0), undo]
        refreshUndo()
        if let manager = controller.editor?.undoManager {
            let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange,
                                              .NSUndoManagerDidRedoChange, .NSUndoManagerCheckpoint]
            undoObservers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: manager, queue: .main) { [weak self, weak manager] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        switch name {
                        case .NSUndoManagerDidCloseUndoGroup where manager?.groupingLevel == 0,
                             .NSUndoManagerDidRedoChange:
                            self.changesInSheet += 1
                        case .NSUndoManagerDidUndoChange:
                            self.changesInSheet = max(0, self.changesInSheet - 1)
                        default:
                            break
                        }
                        self.refreshUndo()
                    }
                }
            }
        }
        modalPresentationStyle = .pageSheet
        let detent = UISheetPresentationController.Detent.Identifier("lineform.format")
        sheetPresentationController?.largestUndimmedDetentIdentifier = detent
        sheetPresentationController?.detents = [
            .custom(identifier: detent) { [weak self] context in
                guard let self else { return nil }
                return min(self.fittedHeight, context.maximumDetentValue)
            }
        ]
        view.accessibilityIdentifier = "format.panel"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit { undoObservers.forEach(NotificationCenter.default.removeObserver) }

    /// Undo is dimmed until something changes in the sheet, and again once those changes are undone.
    private func refreshUndo() {
        undoItem?.isEnabled = changesInSheet > 0 && (controller?.editor?.undoManager?.canUndo ?? false)
    }

    /// The title bar plus the panel's rows.
    private var fittedHeight: CGFloat {
        let bar = navigationBar.bounds.height > 0 ? navigationBar.bounds.height : 56
        return bar + FormatPanel.naturalHeight
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard navigationBar.bounds.height != laidOutBarHeight else { return }
        laidOutBarHeight = navigationBar.bounds.height
        sheetPresentationController?.invalidateDetents()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { onClose() }
    }
}

/// The panel's SwiftUI content, for the bar's reading profile.
struct FormatPanelContent: View {
    @ObservedObject var controller: SelectionController
    @ObservedObject var style: FormatBarAccessoryView.Style

    var body: some View {
        FormatPanel(controller: controller, profile: style.profile)
    }
}

/// The Format sheet's rows, as Notes draws its own (owner's screenshots, 2026-12-02): the
/// heading styles in one sideways capsule, each at its real size, the current one a filled capsule
/// in Lineform blue with white text, scrolled into view; then pill-shaped groups of icon buttons
/// with thin separators — B I S | Code, then Quote Link | Spelling. Contents scroll inside the
/// sheet at large text sizes.
struct FormatPanel: View {
    @ObservedObject var controller: SelectionController
    var profile: ReadingProfile

    static let topPadding: CGFloat = 4
    static let bottomPadding: CGFloat = 16
    static let sidePadding: CGFloat = 16
    static let rowSpacing: CGFloat = 10
    static let groupSpacing: CGFloat = 10
    static let levelsHeight: CGFloat = 46
    static let groupHeight: CGFloat = 46

    /// The rows' height under the sheet's title bar, grown with the writer's text size.
    static var naturalHeight: CGFloat {
        let group = UIFontMetrics.default.scaledValue(for: groupHeight)
        let levels = UIFontMetrics.default.scaledValue(for: levelsHeight)
        return topPadding + levels + rowSpacing + group + rowSpacing + group + bottomPadding
    }

    /// Each level's size in the strip: the reader's heading scale, drawn small enough to fit.
    static func levelFontSize(_ level: Int?) -> CGFloat {
        switch level {
        case 1: return 26
        case 2: return 21
        case 3: return 18
        case 4: return 16
        case 5: return 14
        case 6: return 13
        default: return 16
        }
    }

    var body: some View {
        let theme = Theme.theme(for: profile)
        let isDark = theme.usesDarkChrome
        // The current style's pill: Lineform's solid blue with white text in every theme, as Notes
        // fills its own with its app colour (a paler dark-theme blue read as washed out).
        let blue = FirstRunOverlay.lineformBlue
        let chip = Color(uiColor: .tertiarySystemFill)
        let separator = Color(uiColor: .systemBackground).opacity(isDark ? 0.5 : 0.9)
        ScrollView(.vertical) {
            VStack(spacing: Self.rowSpacing) {
                levels(chip: chip, selected: blue)
                WeightedRow(weights: [3, 1], spacing: Self.groupSpacing) {
                    group(chip: chip, separator: separator, items: [.bold, .italic, .strikethrough])
                    group(chip: chip, separator: separator, items: [.code])
                }
                WeightedRow(weights: [2, 1], spacing: Self.groupSpacing) {
                    group(chip: chip, separator: separator, items: [.blockquote, .link])
                    group(chip: chip, separator: separator, items: [.checkSpelling])
                }
            }
            .padding(.top, Self.topPadding)
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, Self.bottomPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .buttonStyle(FormatChipStyle())
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
    }

    private func levels(chip: Color, selected: Color) -> some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(SelectionController.headingLevels, id: \.title) { entry in
                        let isCurrent = entry.level == controller.headingLevelAtSelection
                        Button {
                            controller.setHeading(entry.level)
                        } label: {
                            Text(entry.title)
                                .font(.system(size: Self.levelFontSize(entry.level),
                                              weight: entry.level == nil ? .regular : .bold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundStyle(isCurrent ? AnyShapeStyle(Color.white)
                                                 : entry.level == 6 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 16)
                                .frame(minHeight: Self.levelsHeight - 8)
                                .background {
                                    if isCurrent { Capsule().fill(selected) }
                                }
                                .contentShape(Capsule())
                        }
                        .id(entry.level ?? 0)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            .frame(height: Self.levelsHeight)
            .background(Capsule().fill(chip))
            .clipShape(Capsule())
            // Opens scrolled to the current style, and follows the caret (Notes does the same).
            .onAppear { scroller.scrollTo(controller.headingLevelAtSelection ?? 0, anchor: .center) }
            .onChange(of: controller.headingLevelAtSelection) { _, level in
                withAnimation { scroller.scrollTo(level ?? 0, anchor: .center) }
            }
        }
    }

    private func group(chip: Color, separator: Color, items: [SelectionRowItem]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                if index > 0 {
                    Rectangle().fill(separator).frame(width: 1.5).accessibilityHidden(true)
                }
                Button {
                    controller.perform(item)
                } label: {
                    groupFace(item)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(item.title)
                .accessibilityShowsLargeContentViewer {
                    if let symbol = item.largeContentSymbol { Image(systemName: symbol) }
                    Text(item.title)
                }
            }
        }
        .frame(height: UIFontMetrics.default.scaledValue(for: Self.groupHeight))
        .background(Capsule().fill(chip))
        .clipShape(Capsule())
    }

    /// Notes' faces: the letters B, I, S and icons for the rest.
    @ViewBuilder
    private func groupFace(_ item: SelectionRowItem) -> some View {
        switch item {
        case .bold: Image(systemName: "bold").font(.system(size: 19, weight: .medium))
        case .italic: Image(systemName: "italic").font(.system(size: 19, weight: .medium))
        case .strikethrough: Image(systemName: "strikethrough").font(.system(size: 19, weight: .medium))
        case .code: Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 18))
        case .blockquote: Image(systemName: "text.quote").font(.system(size: 19))
        case .link: Image(systemName: "link").font(.system(size: 19))
        case .checkSpelling: Image(systemName: "textformat.abc.dottedunderline").font(.system(size: 19))
        default: Text(item.keyText).font(.system(size: 16))
        }
    }
}

/// Lays groups out side by side, each as wide as its weight (its button count) allows, so every
/// button in the row is the same width, as in Notes' Format sheet.
struct WeightedRow: Layout {
    var weights: [CGFloat]
    var spacing: CGFloat

    private func widths(for total: CGFloat, count: Int) -> [CGFloat] {
        let w = Array(weights.prefix(count)) + Array(repeating: 1, count: max(0, count - weights.count))
        let sum = w.reduce(0, +)
        let free = max(0, total - spacing * CGFloat(max(0, count - 1)))
        return w.map { free * $0 / max(sum, 1) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let ws = widths(for: width, count: subviews.count)
        let height = zip(subviews, ws).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(for: bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}
