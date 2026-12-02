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
/// Take Photo, Add File, Add Scanned Text); a selection: Bold, Link, Replace (a menu: Replace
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
        .accessibilityAddTraits(item == .format && controller.isFormatPanelOpen ? .isSelected : [])
    }

    /// One item: 40 pt tall, 10 pt side padding, no fill — except Aa while its panel is up, which
    /// sits on a faint capsule so the writer sees where the keyboard went.
    private func face(_ item: SelectionRowItem, blue: Color, isDark: Bool) -> some View {
        label(for: item, blue: blue)
            .padding(.horizontal, Self.itemHorizontalPadding)
            .frame(minWidth: Self.itemTargetSide, minHeight: Self.itemDrawnHeight)
            .background {
                if item == .format, controller.isFormatPanelOpen {
                    Capsule().fill(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08))
                }
            }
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
            word("B", weight: .bold, size: 17)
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

// MARK: - The Format panel

/// Aa's panel, in place of the keyboard (owner, 2026-12-02): the editor's `inputView` while it is
/// up, exactly the software keyboard's height on this device (`SelectionController
/// .softwareKeyboardHeight`), never taller. The bar stays on top of it as the accessory.
final class FormatPanelInputView: UIInputView {
    private let host: UIHostingController<FormatPanelContent>
    private var height: CGFloat = SelectionController.fallbackKeyboardHeight

    init(controller: SelectionController) {
        host = UIHostingController(rootView: FormatPanelContent(controller: controller, style: controller.formatBar.style))
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: height), inputViewStyle: .default)
        allowsSelfSizing = true
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.view.topAnchor.constraint(equalTo: topAnchor),
            host.view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The keyboard's measured height: the panel's own, from the next time it comes up.
    func setHeight(_ newHeight: CGFloat) {
        guard newHeight != height else { return }
        height = newHeight
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: height)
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

/// The mockup's `.panel`: Format and ✕; the heading styles in one sideways row, each drawn at its
/// real size and opening scrolled to the current one; B, I, S, Code; Quote, Link, Spelling. Its
/// contents scroll inside it at large text sizes rather than growing it.
struct FormatPanel: View {
    @ObservedObject var controller: SelectionController
    var profile: ReadingProfile

    /// The mockup's sizes: 10 pt top, 16 pt sides, 8 pt between rows, a 50 pt levels strip, 42 pt
    /// button rows, 28 pt top corners.
    static let topPadding: CGFloat = 10
    static let sidePadding: CGFloat = 16
    static let rowSpacing: CGFloat = 8
    static let levelsHeight: CGFloat = 50
    static let groupHeight: CGFloat = 42
    static let cornerRadius: CGFloat = 28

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
        let ink = isDark ? Color.white : Color(red: 0x1F / 255, green: 0x1F / 255, blue: 0x1F / 255)
        let chip = isDark ? Color.white.opacity(0.10) : Color(red: 0xED / 255, green: 0xEE / 255, blue: 0xF0 / 255)
        let raised = isDark ? Color.white.opacity(0.18) : Color.white
        let separator = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
        ScrollView(.vertical) {
            VStack(spacing: Self.rowSpacing) {
                header(chip: chip)
                levels(chip: chip, raised: raised)
                group(chip: chip, separator: separator, items: [.bold, .italic, .strikethrough, .code])
                group(chip: chip, separator: separator, items: [.blockquote, .link, .checkSpelling])
            }
            .padding(.top, Self.topPadding)
            .padding(.horizontal, Self.sidePadding)
            .padding(.bottom, Self.topPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Self.cornerRadius, topTrailingRadius: Self.cornerRadius,
                                   style: .continuous)
                .fill(Color(uiColor: theme.backgroundColor))
                .shadow(color: .black.opacity(isDark ? 0.4 : 0.08), radius: 12, y: -3)
                .ignoresSafeArea()
        }
        .buttonStyle(FormatChipStyle())
        .foregroundStyle(ink)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("format.panel")
    }

    private func header(chip: Color) -> some View {
        HStack {
            Text(String(localized: "Format"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            ChipTargetLayout {
                Button {
                    controller.closeFormatPanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(chip))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
            }
            .accessibilityLabel(String(localized: "Close"))
        }
    }

    private func levels(chip: Color, raised: Color) -> some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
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
                                .foregroundStyle(entry.level == 6 ? .secondary : .primary)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 44)
                                .background {
                                    if isCurrent {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(raised)
                                            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .id(entry.level ?? 0)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                }
                .padding(3)
            }
            .scrollIndicators(.hidden)
            .frame(height: Self.levelsHeight)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(chip))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            // Opens scrolled to the current style (Notes does the same).
            .onAppear { scroller.scrollTo(controller.headingLevelAtSelection ?? 0, anchor: .center) }
            .onChange(of: controller.isFormatPanelOpen) { _, open in
                if open { scroller.scrollTo(controller.headingLevelAtSelection ?? 0, anchor: .center) }
            }
        }
    }

    private func group(chip: Color, separator: Color, items: [SelectionRowItem]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                if index > 0 {
                    Rectangle().fill(separator).frame(width: 1).accessibilityHidden(true)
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
        .frame(minHeight: Self.groupHeight)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(chip))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func groupFace(_ item: SelectionRowItem) -> some View {
        switch item {
        case .bold: Text(verbatim: "B").font(.system(size: 17, weight: .bold))
        case .italic: Text(verbatim: "I").font(.system(size: 17, design: .serif).italic())
        case .strikethrough: Text(verbatim: "S").font(.system(size: 17)).strikethrough()
        case .code: Text(String(localized: "Code")).font(.system(size: 15, design: .monospaced))
        case .blockquote:
            Label(String(localized: "Quote"), systemImage: "text.quote").font(.system(size: 16))
        case .link:
            Label(String(localized: "Link"), systemImage: "link").font(.system(size: 16))
        default:
            Text(item.keyText).font(.system(size: 16))
        }
    }
}
