import LineformCore
import SwiftUI
import UIKit

/// The iPhone's AI card (owner, 2026-11-26, `Lineform-mobile/docs/mockups/popover-and-split.html`):
/// the Mac drawer's conversation (`AIConversationView`) in the lower card of a split. Ask opens
/// it; the page becomes the top card, the chat the bottom one, on a black seam, and the two melt
/// apart only while they move (`AISplit`). The grabber is the only control: drag it up to a full
/// sheet, down to close. There is no ✕ and no title. It cannot close while a request runs or a
/// suggestion waits for Accept or Reject (those live only here: closing then would leave the
/// read-only review with no way out). The conversation lives in `SelectionController.conversation`,
/// so closing keeps it until another document replaces this one. Thumb-sized targets
/// (`AIConversationMetrics`).
///
/// The card draws on its own surface, never the page (owner review 4, the approved prompt-words
/// mockup's `--chrome`): #FDFDFD on a light theme, #262626 on a dark one. The AI's bubble keeps the
/// page colour, so it reads as a card on the surface. Every ink is measured on both (`Inks`).
struct AISheetView: View {
    @ObservedObject var conversation: AIConversation
    let profile: ReadingProfile
    /// The writer is typing to the AI: the choices go and the box is the tall one.
    var isTyping = false
    /// The input area's height, for the card's height while typing.
    var onInputAreaHeight: (CGFloat) -> Void = { _ in }
    /// The page's selection controller: its AI changes and their ‹ › (nil in tests).
    var selection: SelectionController? = nil

    /// The surface on a light theme: the mockup's `--chrome` (#FDFDFD).
    static let lightSurface = UIColor(red: 0xFD / 255, green: 0xFD / 255, blue: 0xFD / 255, alpha: 1)
    /// The surface on a dark theme: the mockup's Quiet `--chrome` (#262626), a step apart from
    /// every dark page (Quiet's #303030 above it, Night's and the high-contrast black below).
    static let darkSurface = UIColor(red: 0x26 / 255, green: 0x26 / 255, blue: 0x26 / 255, alpha: 1)

    static func surface(for theme: Theme) -> UIColor {
        theme.usesDarkChrome ? darkSurface : lightSurface
    }

    /// A request is running or a suggestion waits for a decision: the card cannot be closed.
    static func locksDismissal(_ conversation: AIConversation) -> Bool {
        conversation.isWorking || conversation.pendingSuggestion != nil
    }

    var body: some View {
        let theme = Theme.theme(for: profile)
        let inks = Inks(theme: theme)
        AIConversationView(
            conversation: conversation,
            style: AIConversationStyle(surface: Color(uiColor: inks.surface), page: Color(uiColor: inks.page),
                                       ink: Color(uiColor: inks.primary), secondaryInk: Color(uiColor: inks.secondary),
                                       isDark: theme.usesDarkChrome),
            onClose: nil,
            phoneLayout: AIPhoneLayout(isTyping: isTyping, onInputAreaHeight: onInputAreaHeight),
            bottomAccessory: changeNavigator(inks: inks)
        )
        .environment(\.colorScheme, theme.usesDarkChrome ? .dark : .light)
    }
}

extension AISheetView {
    /// "Change 1 of 3" with ‹ ›, once the page holds accepted AI text and the writer is not typing.
    func changeNavigator(inks: Inks) -> AnyView? {
        guard let selection, !isTyping else { return nil }
        let count = selection.aiChanges().count
        guard count > 0 else { return nil }
        return AnyView(AIChangeNavigator(selection: selection, count: count,
                                         ink: Color(uiColor: inks.primary), secondaryInk: Color(uiColor: inks.secondary),
                                         bar: Color(uiColor: ChangeMarkPalette.aiUnderline(for: Theme.theme(for: profile)))))
    }
}

enum AIChangeNavigatorPresentation {
    static func position(_ index: Int, of count: Int) -> String {
        String(localized: "Change \(index) of \(count)")
    }
    static func count(_ count: Int) -> String {
        count == 1 ? String(localized: "1 AI change") : String(localized: "\(count) AI changes")
    }
    static var previousTitle: String { String(localized: "Previous Change") }
    static var nextTitle: String { String(localized: "Next Change") }
}

/// The card's way back to each AI change: the count (or the position once one is shown) and ‹ ›.
struct AIChangeNavigator: View {
    @ObservedObject var selection: SelectionController
    let count: Int
    let ink: Color
    let secondaryInk: Color
    let bar: Color

    var body: some View {
        let label = selection.aiChangeIndex.map { AIChangeNavigatorPresentation.position(min($0, count - 1) + 1, of: count) }
            ?? AIChangeNavigatorPresentation.count(count)
        HStack(spacing: 4) {
            Rectangle()
                .fill(bar)
                .frame(width: 2.5, height: 16)
                .clipShape(Capsule())
                .accessibilityHidden(true)
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(secondaryInk)
                .padding(.leading, 6)
            Spacer(minLength: 8)
            button("chevron.up", AIChangeNavigatorPresentation.previousTitle) { selection.showAIChange(step: -1) }
            button("chevron.down", AIChangeNavigatorPresentation.nextTitle) { selection.showAIChange(step: 1) }
        }
        .padding(.leading, 14)
        .padding(.trailing, 2)
        .frame(height: 40)
        // A backing of its own, so the bar reads as one control on the card (owner, 2026-11-28:
        // it floated).
        .background(Capsule().fill(ink.opacity(0.06)))
        .overlay(Capsule().strokeBorder(ink.opacity(0.08), lineWidth: 0.5))
        .accessibilityElement(children: .contain)
    }

    private func button(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - The split

/// The split's numbers: the mockup's, at its defaults.
enum AISplitMetrics {
    /// How far the card's top edge bends at full wobble. Big enough to read at an ordinary drag
    /// (owner, 2026-11-28 evening: 14 pt at /2200 was invisible).
    static let wobbleReach: CGFloat = 30
    /// The page's bottom edge bends the other way by this share of the card's bend, so the seam
    /// between them flexes like liquid: push up and the card bulges into it while the page gives
    /// way; pull down and the page sags after the card while the card's edge dips.
    static let pageWobbleShare: CGFloat = 0.7
    /// The bend for a drag's speed (pt/s, down positive): it leads the finger, so moving up bulges
    /// the edge up; capped at ±1.
    static func wobble(forVelocity velocity: CGFloat) -> CGFloat {
        max(-1, min(1, -velocity / 1300))
    }

    /// The card's inset from the screen's sides and bottom (the seam around it).
    static let inset: CGFloat = 6
    /// The seam between the page and the card once they have pulled apart.
    static let gap: CGFloat = 16
    /// The cards' corner radius.
    static let radius: CGFloat = 34
    /// The sheet's top, from the top of the screen.
    static let sheetTop: CGFloat = 58
    /// The card's height when it starts and ends (behind the keyboard or off the bottom).
    static let pill: CGFloat = 44
    /// The grabber strip; shorter while typing, when the input area's own 8 pt top padding makes
    /// the box sit 14 pt under the card's top, as it does at its sides and above the keyboard.
    static let head: CGFloat = 30
    static let typingHead: CGFloat = 6
    /// While typing in a conversation, this much of its end stays in view above the box, with the
    /// same 14 pt between them as around the box.
    static let typingTalk: CGFloat = 150 + 14
    /// How much of the screen the page keeps in the split: the card, where the writer works, gets
    /// the larger share (owner, 2026-11-28: 50/50 left the chat too small).
    static let pageShare: CGFloat = 0.40
    /// While typing in a conversation the page keeps at most this share, so more of the talk shows.
    static let typingPageShare: CGFloat = 0.30
    /// The seam (owner, 2026-11-28, replacing the all-black pick of 2026-11-26): on a light theme
    /// a deeper shade of the page's own colour (#D9DADD on white, `lightSeam`), black on a dark
    /// one (Quiet, night mode), a lighter grey on a black page.
    static let seamLight = UIColor(red: 0xD9 / 255, green: 0xDA / 255, blue: 0xDD / 255, alpha: 1)
    static let seamDark = UIColor.black
    /// On a black page (the Black tint, high contrast) a black seam hides the cards' shapes: a
    /// lighter grey shows them (owner, 2026-11-28).
    static let seamOnBlack = UIColor(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3C / 255, alpha: 1)
    /// How much darker than its page a light theme's seam is: #D9DADD is white at this level.
    static let seamLightLevel: CGFloat = 0xDA / 255
    static func seam(for theme: Theme) -> Color {
        guard theme.usesDarkChrome else { return Color(uiColor: lightSeam(on: theme.backgroundColor)) }
        return Color(uiColor: isBlackPage(theme) ? seamOnBlack : seamDark)
    }
    /// A light page's seam is a deeper shade of the page's OWN colour, as #D9DADD is of white
    /// (owner, 2026-11-28: grey under a cream or tinted page looked wrong; "a tint of that color,
    /// the same density"). A white page keeps #D9DADD itself.
    static func lightSeam(on page: UIColor) -> UIColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard page.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return seamLight }
        if min(red, green, blue) > 0.98 { return seamLight }
        return UIColor(red: red * seamLightLevel, green: green * seamLightLevel,
                       blue: blue * seamLightLevel, alpha: 1)
    }
    static func isBlackPage(_ theme: Theme) -> Bool {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard theme.backgroundColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        return max(red, green, blue) < 0.06
    }

    static func split(screenHeight: CGFloat) -> CGFloat { (screenHeight * (1 - pageShare)).rounded() }
    static func sheet(screenHeight: CGFloat) -> CGFloat { screenHeight - sheetTop - inset }

    /// The card's height while typing: the grabber strip, the end of the conversation (when there
    /// is one), the input area, and the keyboard less the card's own inset, never above the sheet.
    static func typing(inputArea: CGFloat, keyboard: CGFloat, hasTalk: Bool, screenHeight: CGFloat) -> CGFloat {
        var height = typingHead + (hasTalk ? typingTalk : 0) + inputArea + max(0, keyboard - inset)
        if hasTalk { height = max(height, (screenHeight * (1 - typingPageShare)).rounded() - inset) }
        return min(height, sheet(screenHeight: screenHeight))
    }

    /// The closest rest to `projected` for a drag released there: closed, split or sheet.
    static func snap(_ projected: CGFloat, screenHeight: CGFloat) -> CGFloat {
        [pill, split(screenHeight: screenHeight), sheet(screenHeight: screenHeight)]
            .min { abs($0 - projected) < abs($1 - projected) } ?? pill
    }

    /// The card's motion (the mockup's spring: about a third of a second, barely any bounce).
    static func motion(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 2 * .pi / (320).squareRoot(), dampingFraction: 0.81)
    }

    /// Ask's open: the cards come apart over this, behind the height's spring (the melt shows).
    static let openSeparation = Animation.easeInOut(duration: 0.6)

    static func smooth(_ t: CGFloat) -> CGFloat {
        let e = min(max(t, 0), 1)
        return e * e * (3 - 2 * e)
    }

    /// How far the card has opened, 0 (closed) to 1 (its full height), eased.
    static func opened(_ height: CGFloat) -> CGFloat { smooth((height - pill) / 180) }

    /// How far it has gone from the split towards the sheet, eased.
    static func sheetness(_ height: CGFloat, screenHeight: CGFloat) -> CGFloat {
        let split = split(screenHeight: screenHeight)
        return smooth((height - split) / max(1, sheet(screenHeight: screenHeight) - split))
    }
}

/// The document screen as the split's top card and the AI card under it. `SelectionController.
/// isShowingAISheet` opens and closes it; the card's height follows the grabber, the keyboard
/// while the writer types to the AI, and the rests (split, sheet). The page itself is never
/// resized (it is only scaled, and its corners covered, never clipped: a clip breaks the
/// editor's safe-area inset), so its text never re-lays out.
struct AISplit: ViewModifier {
    @ObservedObject var selection: SelectionController
    @ObservedObject var conversation: AIConversation
    let profile: ReadingProfile
    let reduceMotion: Bool

    /// The card's height (0: none).
    @State private var height: CGFloat = 0
    /// See `AISplitLayout.separation`.
    @State private var separation: CGFloat = 1
    /// The card's top edge bending with the drag, -1…1 (up is positive): it leads the finger and
    /// wobbles back when let go, so the card moves like liquid, not a rigid slab (owner,
    /// 2026-11-28). See `AISplitLayout.wobble`.
    @State private var wobble: CGFloat = 0
    /// Where it rests when the writer is not typing: the split or the sheet.
    @State private var rest: CGFloat = 0
    @State private var screen = CGSize(width: 402, height: 874)
    @State private var outsets = EdgeInsets()
    /// The keyboard's overlap with the bottom of the screen.
    @State private var keyboard: CGFloat = 0
    @State private var inputArea: CGFloat = 0
    @State private var dragStart: CGFloat?
    /// When the drag last moved: the keyboard going at a typing drag's start re-lays the card
    /// out, and SwiftUI can then drop the gesture with no onEnded (owner, 2026-11-28: the card
    /// closed but stayed "open", so the keyboard and format row never came back).
    @State private var lastDragChange = Date.distantPast
    @GestureState private var isDragging = false
    /// The page had the keyboard when Ask opened the card: it gets it back when the card closes.
    @State private var editorHadKeyboard = false

    private var isTyping: Bool {
        selection.isShowingAISheet && keyboard > 0 && selection.editor?.isFirstResponder != true
    }

    func body(content: Content) -> some View {
        let theme = Theme.theme(for: profile)
        content
            .modifier(AISplitLayout(
                height: height,
                separation: separation,
                wobble: wobble,
                screen: screen,
                outsets: outsets,
                keyboard: isTyping ? keyboard : 0,
                isTyping: isTyping,
                pageColor: Color(uiColor: theme.backgroundColor),
                cardColor: Color(uiColor: AISheetView.surface(for: theme)),
                seamColor: AISplitMetrics.seam(for: theme),
                card: AnyView(card),
                head: AnyView(head)
            ))
            .onGeometryChange(for: CGSize.self) { proxy in
                CGSize(width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                       height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom)
            } action: { screen = $0 }
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { outsets = $0 }
            .onChange(of: selection.isShowingAISheet) { _, showing in
                showing ? open() : close()
            }
            .onAppear { if selection.isShowingAISheet { open() } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                keyboardChanged(to: Self.keyboardOverlap(from: note))
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardChanged(to: 0)
            }
            .onChange(of: inputArea) {
                // The box grew or shrank while typing: the card follows at once.
                if isTyping, dragStart == nil { height = typingHeight }
            }
            .onChange(of: conversation.hasStarted) {
                if isTyping, dragStart == nil, !conversation.isWorking { animate(to: typingHeight) }
            }
            .onChange(of: conversation.isWorking) { _, working in
                // Sent: the keyboard goes at once, so the card settles back to its rest in one
                // move and the answer lands there (owner, 2026-11-28: the card dropped when the
                // reply came, with the box still below).
                if working, isTyping {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
            .onChange(of: conversation.pendingSuggestion != nil) { _, pending in
                // Accept or Reject while the box had the keyboard: the decision is made, so the
                // keyboard goes too; a tap on the box brings it back (owner, 2026-11-28).
                if !pending, isTyping {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
    }

    // MARK: Parts

    private var card: some View {
        AISheetView(conversation: conversation, profile: profile, isTyping: isTyping,
                    onInputAreaHeight: { inputArea = $0 }, selection: selection)
    }

    /// The grabber strip: drag up to the sheet, down to close (or back to the split while a
    /// decision waits).
    private var head: some View {
        let theme = Theme.theme(for: profile)
        return ZStack(alignment: .top) {
            Color.clear
            Capsule()
                .fill(Color(uiColor: theme.usesDarkChrome ? UIColor(white: 1, alpha: 0.28) : UIColor(white: 0, alpha: 0.18)))
                .frame(width: 36, height: 5)
                .padding(.top, isTyping ? 5 : 9)
        }
        .frame(height: isTyping ? AISplitMetrics.typingHead : AISplitMetrics.head)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if dragStart == nil {
                        dragStart = height
                        // A drag ends typing: the keyboard goes and the card follows the finger.
                        if isTyping { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    }
                    let sheet = AISplitMetrics.sheet(screenHeight: screen.height)
                    var next = (dragStart ?? height) - value.translation.height
                    if next > sheet { next = sheet + (next - sheet) * 0.2 }
                    if next < AISplitMetrics.pill { next = AISplitMetrics.pill - (AISplitMetrics.pill - next) * 0.2 }
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { height = next }
                    if !reduceMotion {
                        let bend = AISplitMetrics.wobble(forVelocity: value.velocity.height)
                        withAnimation(.interactiveSpring(response: 0.2, dampingFraction: 0.75)) { wobble = bend }
                    }
                    lastDragChange = Date()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { settleIfDropped() }
                }
                .updating($isDragging) { _, dragging, _ in dragging = true }
                .onEnded { value in settleDrag(velocity: value.velocity.height) }
        )
        // A drag the system cancelled (it ended over the home indicator) never reaches onEnded:
        // it settles from where it is, or the card would stay shrunk out of sight while still
        // "open" (and the format row would never come back).
        .onChange(of: isDragging) { _, dragging in
            if !dragging, dragStart != nil { settleDrag(velocity: 0) }
        }
        .accessibilityElement()
        .accessibilityLabel(String(localized: "AI conversation"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(String(localized: "Drag up for more room or down to close"))
        .accessibilityAction(named: String(localized: "Close")) {
            if !AISheetView.locksDismissal(conversation) { selection.isShowingAISheet = false }
        }
        .accessibilityAction(named: String(localized: "More room")) {
            rest = AISplitMetrics.sheet(screenHeight: screen.height)
            animate(to: rest)
        }
    }

    // MARK: Moves

    private func settleDrag(velocity: CGFloat) {
        dragStart = nil
        // Let go: the edge springs back past flat and settles, a small jelly wobble.
        if wobble != 0 || velocity != 0 {
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.32)) { wobble = 0 }
        }
        let target = AISplitMetrics.snap(height - velocity * 0.2, screenHeight: screen.height)
        if target <= AISplitMetrics.pill {
            if AISheetView.locksDismissal(conversation) {
                rest = AISplitMetrics.split(screenHeight: screen.height)
                animate(to: rest)
            } else {
                selection.isShowingAISheet = false
            }
        } else {
            rest = target
            animate(to: target)
        }
    }

    /// A drag that stopped moving while no gesture is live was dropped: settle it.
    private func settleIfDropped() {
        guard dragStart != nil, Date().timeIntervalSince(lastDragChange) >= 0.24 else { return }
        if !isDragging { settleDrag(velocity: 0) }
    }

    private var typingHeight: CGFloat {
        AISplitMetrics.typing(inputArea: inputArea, keyboard: keyboard,
                              hasTalk: conversation.hasStarted, screenHeight: screen.height)
    }

    private func animate(to target: CGFloat, completion: (() -> Void)? = nil) {
        if let animation = AISplitMetrics.motion(reduceMotion: reduceMotion) {
            withAnimation(animation) { height = target } completion: { completion?() }
        } else {
            height = target
            completion?()
        }
        reportTop(for: target)
    }

    /// Ask: the keyboard goes down while the card grows into the split.
    private func open() {
        // Only the writer's Ask puts the keyboard away. A request or review that brings the card
        // back leaves the focus alone: the review overlay records whether the editor had it and
        // hands it back when the review ends.
        // After an earlier answer or message the controller is not idle, but that is still the
        // writer's Ask (owner, 2026-11-28: closing the card then left the selection with no
        // keyboard and no format row).
        switch selection.aiController.state {
        case .running, .reviewing:
            editorHadKeyboard = false
        case .idle, .marking, .message, .answer:
            editorHadKeyboard = selection.editor?.isFirstResponder == true
            selection.editor?.resignFirstResponder()
        }
        rest = AISplitMetrics.split(screenHeight: screen.height)
        if height < AISplitMetrics.pill {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                height = AISplitMetrics.pill
                separation = reduceMotion ? 1 : 0
            }
        }
        animate(to: rest)
        if separation < 1 { withAnimation(AISplitMetrics.openSeparation) { separation = 1 } }
    }

    private func close() {
        if isTyping { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        // Opened from the format row: the keyboard (and the row) come back as the card goes.
        // Taking the focus scrolls to the caret (after a review, at the change's end): the page
        // stays where the writer left it.
        if editorHadKeyboard, let editor = selection.editor, editor.window != nil {
            let restored = editor.contentOffset
            editor.becomeFirstResponder()
            AIReviewOverlay.holdOffset(restored, of: editor)
        }
        editorHadKeyboard = false
        animate(to: AISplitMetrics.pill) {
            guard !selection.isShowingAISheet else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { height = 0 }
        }
        selection.aiCardTopInWindow = .infinity
    }

    private func keyboardChanged(to overlap: CGFloat) {
        guard overlap != keyboard else { return }
        keyboard = overlap
        guard selection.isShowingAISheet, dragStart == nil else { return }
        if selection.editor?.isFirstResponder == true {
            // The page took the keyboard: the card makes way, unless a decision waits in it.
            if overlap > 0, !AISheetView.locksDismissal(conversation) { selection.isShowingAISheet = false }
            return
        }
        // Typing to the AI: the card sinks onto the keyboard; done typing, it goes back to rest.
        animate(to: overlap > 0 ? typingHeight : rest)
    }

    /// The review overlay keeps the current change above the card's top.
    private func reportTop(for target: CGFloat) {
        selection.aiCardTopInWindow = selection.isShowingAISheet && target > AISplitMetrics.pill
            ? screen.height - AISplitMetrics.inset - target
            : .infinity
    }

    /// The keyboard's overlap with the bottom of the key window, from a frame notification.
    static func keyboardOverlap(from note: Notification) -> CGFloat {
        guard let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow)
        else { return 0 }
        return max(0, window.bounds.maxY - window.convert(frame, from: window.screen.coordinateSpace).minY)
    }
}

/// The split drawn at one card height (animatable, so every frame is laid out from the height,
/// as the mockup's spring does): the page clipped above the card (and, towards the sheet, scaled
/// back and dimmed), the card, the black seam behind both, and the melt between them while they
/// pull apart.
private struct AISplitLayout: ViewModifier, @preconcurrency Animatable {
    var height: CGFloat
    /// How far the cards have pulled apart, 0–1. 1 at rest and while dragging (the height alone
    /// decides); Ask's open runs it slower than the height, so the two cards open stuck together
    /// and the melt's neck stretches and snaps as on a drag (owner, 2026-11-28).
    var separation: CGFloat
    /// The card's top edge bend, -1…1: up bulges it above the card, down dips into it.
    var wobble: CGFloat
    let screen: CGSize
    let outsets: EdgeInsets
    let keyboard: CGFloat
    let isTyping: Bool
    let pageColor: Color
    let cardColor: Color
    let seamColor: Color
    let card: AnyView
    let head: AnyView

    /// The wobble is NOT part of this: it animates in its own views (`EdgeBendView`). Sharing one
    /// animatable value, the wobble's spring also drove the height, so the card trailed the finger
    /// and felt sticky (owner, 2026-11-28).
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(height, separation) }
        set { height = newValue.first; separation = newValue.second }
    }

    func body(content: Content) -> some View {
        let active = height > AISplitMetrics.pill + 0.5
        let w = screen.width, h = screen.height
        let inset = AISplitMetrics.inset
        let ee = min(AISplitMetrics.opened(height), AISplitMetrics.smooth(separation))
        let cardHeight = AISplitMetrics.pill + (max(AISplitMetrics.pill, height) - AISplitMetrics.pill) * ee
        let cardTop = h - inset - cardHeight
        let cardRadius = 22 + (AISplitMetrics.radius - 22) * ee
        let gap = AISplitMetrics.gap * ee
        let splitPage = h + (cardTop - gap - h) * ee
        // Towards the sheet the card only grows: the page keeps the top of the screen, behind the
        // status bar too, in its own colour (owner, 2026-11-28: the scaled-back page left black or
        // mismatched greys above it, with square corners).
        let pageHeight = max(110, splitPage)
        let scale: CGFloat = 1
        let shift: CGFloat = 0
        let bottomRadius = AISplitMetrics.radius * ee
        let topRadius: CGFloat = 0
        let melting = active && ee > 0.001 && ee < 0.999
        // The page on screen (scaled about its frame's centre, then moved down). It is never
        // clipped — a clip moves the editor's text up under the mode switch — so everything
        // outside it is covered by the seam instead.
        let centreY = outsets.top + (h - outsets.top - outsets.bottom) / 2
        let pageRect = CGRect(x: w * (1 - scale) / 2, y: centreY * (1 - scale) + shift,
                              width: w * scale, height: pageHeight * scale)
        let screenRect = CGRect(x: -20, y: -20, width: w + 40, height: h + 40)
        let pageShape = Path(roundedRect: pageRect, cornerRadii: RectangleCornerRadii(
            topLeading: topRadius, bottomLeading: bottomRadius, bottomTrailing: bottomRadius, topTrailing: topRadius
        ), style: .continuous)
        content
            .scaleEffect(scale, anchor: .center)
            .offset(y: shift)
            .overlay {
                if active {
                    ZStack {
                        // The seam: everything but the page.
                        OutsidePage(screen: screenRect, page: pageShape)
                            .fill(seamColor, style: FillStyle(eoFill: true))
                        if melting {
                            SplitMelt(pageRect: CGRect(x: 0, y: -40, width: w, height: pageHeight + 40),
                                      cardRect: CGRect(x: inset, y: cardTop, width: w - 2 * inset, height: cardHeight),
                                      pageColor: pageColor, cardColor: cardColor,
                                      pageRadius: bottomRadius, cardRadius: cardRadius)
                                .mask { OutsidePage(screen: screenRect, page: pageShape).fill(style: FillStyle(eoFill: true)) }
                        }
                        // Below the page: a lens of page colour (sag) or of seam (give).
                        EdgeBendView(edge: .pageBottom(pageRect), cornerRadius: bottomRadius,
                                     amount: -wobble * AISplitMetrics.wobbleReach * AISplitMetrics.pageWobbleShare,
                                     outward: pageColor, inward: seamColor)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topLeading) {
                if active {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        VStack(spacing: 0) {
                            head
                            card
                                .opacity(Double(min(max((height - AISplitMetrics.pill - 60) / 120, 0), 1)))
                            Color.clear.frame(height: max(0, keyboard - inset))
                        }
                        .frame(width: w - 2 * inset, height: cardHeight, alignment: .top)
                        .background(cardColor)
                        // The bottom corners follow the screen's own (a fixed radius inside them
                        // was cut off diagonally by the display); laid out in place, not offset,
                        // so the corners are measured where the card is.
                        .clipShape(ConcentricRectangle(uniformTopCorners: .fixed(cardRadius),
                                                       uniformBottomCorners: .concentric(minimum: .fixed(cardRadius))))
                        .padding(.leading, inset)
                        .padding(.top, cardTop)
                    }
                    // Pinned to the screen: the page under it may be laid out shorter (the
                    // keyboard), and a taller stack would be centred on it, lifting the card.
                    .frame(width: w, height: h, alignment: .topLeading)
                    .ignoresSafeArea()
                }
            }
            .overlay {
                // Over the card (a dip must cut into it): a lens of card colour (bulge) or of
                // seam (dip) at its top edge.
                if active {
                    EdgeBendView(edge: .cardTop(CGRect(x: inset, y: cardTop, width: w - 2 * inset, height: cardHeight)),
                                 cornerRadius: cardRadius, amount: wobble * AISplitMetrics.wobbleReach,
                                 outward: cardColor, inward: seamColor)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// One edge bent by `amount` points between its corners, drawn as the lens between the straight
/// edge and the curve. Positive bends outward (the card's top up into the seam, the page's bottom
/// down into it), filled with the edge's own colour; negative gives way inward, filled with the
/// seam. Animatable on its own, so the wobble's spring never touches the card's height, and it
/// stays in place at rest (nothing drawn at 0) so the spring back past flat shows.
private struct EdgeBendView: View, @preconcurrency Animatable {
    enum Edge { case cardTop(CGRect), pageBottom(CGRect) }
    let edge: Edge
    let cornerRadius: CGFloat
    var amount: CGFloat
    let outward: Color
    let inward: Color

    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    var body: some View {
        if abs(amount) > 0.15 {
            EdgeBendShape(edge: edge, cornerRadius: cornerRadius, amount: amount)
                .fill(amount > 0 ? outward : inward)
        }
    }
}

private struct EdgeBendShape: Shape {
    let edge: EdgeBendView.Edge
    let cornerRadius: CGFloat
    let amount: CGFloat

    func path(in _: CGRect) -> Path {
        let rect: CGRect, y: CGFloat, control: CGFloat
        switch edge {
        case .cardTop(let r): rect = r; y = r.minY; control = y - amount * 2
        case .pageBottom(let r): rect = r; y = r.maxY; control = y + amount * 2
        }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + cornerRadius * 0.6, y: y))
        // A quadratic's peak is half its control's offset.
        path.addQuadCurve(to: CGPoint(x: rect.maxX - cornerRadius * 0.6, y: y), control: CGPoint(x: rect.midX, y: control))
        path.closeSubpath()
        return path
    }
}

/// The screen with the page cut out of it (fill with the even-odd rule).
private struct OutsidePage: Shape {
    var screen: CGRect
    var page: Path

    func path(in _: CGRect) -> Path {
        var path = Path(screen)
        path.addPath(page)
        return path
    }
}

/// The liquid between the page and the card while they pull apart: both shapes blurred together
/// and their edges sharpened again, so a neck of colour stretches across the seam and snaps. Drawn
/// only while the cards move; at rest the edges are the cards' own, clean.
private struct SplitMelt: View {
    let pageRect: CGRect
    let cardRect: CGRect
    let pageColor: Color
    let cardColor: Color
    let pageRadius: CGFloat
    let cardRadius: CGFloat

    var body: some View {
        Canvas { context, _ in
            // Applied last to first: the blur spreads both shapes, the matrix makes the alpha a
            // hard edge again (colour kept).
            var sharpen = ColorMatrix()
            sharpen.a4 = 18
            sharpen.a5 = -8
            context.addFilter(.colorMatrix(sharpen))
            context.addFilter(.blur(radius: 9))
            context.drawLayer { layer in
                layer.fill(Path(roundedRect: pageRect, cornerRadius: pageRadius, style: .continuous), with: .color(pageColor))
                layer.fill(Path(roundedRect: cardRect, cornerRadius: cardRadius, style: .continuous), with: .color(cardColor))
            }
        }
    }
}

extension AISheetView {
    /// Every ink the sheet draws text with, made readable (AA) on the sheet's surface AND on the
    /// page-coloured AI bubble. `AISheetTests` measures `entries`.
    @MainActor
    struct Inks {
        let surface: UIColor
        /// The AI's bubble: the page colour (light), or the dark bubble's wash over the surface.
        let page: UIColor
        let primary: UIColor
        let secondary: UIColor

        /// The dark bubble as it lands (`AIConversationStyle.aiBubble`: white at 7.5% over the surface).
        static let darkBubbleWhiteAlpha: CGFloat = 0.075

        init(theme: Theme) {
            let style: UIUserInterfaceStyle = theme.usesDarkChrome ? .dark : .light
            var sheet = PhoneInk(theme: theme, userInterfaceStyle: style).theme
            let page = sheet.backgroundColor
            let surface = AISheetView.surface(for: sheet)
            sheet.backgroundColor = surface
            self.surface = surface
            self.page = page
            let bubble = sheet.usesDarkChrome
                ? PhoneInk.flatten(.white, alpha: Self.darkBubbleWhiteAlpha, over: surface)
                : page
            func readable(_ base: UIColor) -> UIColor {
                let onSurface = sheet.readableInk(base, minimumRatio: PhoneInk.Role.textMinimum)
                return sheet.readableInk(onSurface, minimumRatio: PhoneInk.Role.textMinimum, on: bubble)
            }
            primary = readable(sheet.textColor)
            secondary = readable(sheet.textColor.withAlphaComponent(0.6))
            bubbleSurface = bubble
        }

        /// The bubble's colour as measured.
        let bubbleSurface: UIColor

        var entries: [PhoneInk.Entry] {
            [
                PhoneInk.Entry(name: "primary", color: primary, surface: surface, minimumRatio: PhoneInk.Role.textMinimum),
                PhoneInk.Entry(name: "secondary", color: secondary, surface: surface, minimumRatio: PhoneInk.Role.textMinimum),
                PhoneInk.Entry(name: "primaryOnBubble", color: primary, surface: bubbleSurface, minimumRatio: PhoneInk.Role.textMinimum),
                PhoneInk.Entry(name: "secondaryOnBubble", color: secondary, surface: bubbleSurface,
                               minimumRatio: PhoneInk.Role.textMinimum),
            ]
        }
    }
}
