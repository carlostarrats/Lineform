import LineformCore
import SwiftUI
import UIKit

/// Whether the open note has two or more slides, known BEFORE the word menu opens: nothing on the
/// menu's open path may walk the document text (`WordMenuTiming`). The answer is worked out off
/// the main thread after the text settles and kept for the last text checked, the way
/// `WordMenuStatusCounts` keeps the counts; asking again for the same text costs one comparison.
@MainActor
enum SlidesAvailability {
    private static var last: (text: String, isPresentable: Bool)?

    /// The answer for `text`, when it is already known.
    static func cached(for text: String) -> Bool? {
        guard let last, last.text == text else { return nil }
        return last.isPresentable
    }

    /// The last answer worked out, for whatever text it was. The menu shows it while the new text
    /// is checked, so a save or a keystroke never adds or removes a row as the menu opens (owner,
    /// 2026-11-28: the words jumped).
    static var lastAnswer: Bool? { last?.isPresentable }

    /// The answer for `text` right now: kept, or worked out here when the note is short enough to
    /// split in a fraction of a millisecond. Nil only for a long note not checked yet. The word
    /// menu asks this as it opens, so it never shows the last note's answer and then changes.
    static func answerNow(for text: String) -> Bool? {
        if let known = cached(for: text) { return known }
        guard text.utf8.count <= quickCheckLimit else { return nil }
        let presentable = MarkdownSlides.isPresentable(text)
        last = (text, presentable)
        return presentable
    }

    /// The longest note (UTF-8 bytes) split on the menu's open path.
    static let quickCheckLimit = 50_000

    /// Splits `text` in the background and keeps the answer.
    static func check(_ text: String) async {
        if cached(for: text) != nil { return }
        let presentable = await Task.detached(priority: .utility) { MarkdownSlides.isPresentable(text) }.value
        last = (text, presentable)
    }

    /// Tests start from nothing known.
    static func reset() { last = nil }
}

/// Keeps the screen awake while slides show, and puts the setting back as it was when they end
/// (also when the note closes mid-presentation and the cover goes).
@MainActor
final class SlidesIdleTimer {
    private let read: () -> Bool
    private let write: (Bool) -> Void
    private var previous: Bool?

    init(read: @escaping () -> Bool = { UIApplication.shared.isIdleTimerDisabled },
         write: @escaping (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }) {
        self.read = read
        self.write = write
    }

    func begin() {
        guard previous == nil else { return }
        previous = read()
        write(true)
    }

    func end() {
        guard let previous else { return }
        write(previous)
        self.previous = nil
    }
}

/// One presentation: the deck over the note's text and the slide on screen. Presenting only reads
/// the text; it never edits or saves the document.
@MainActor
@Observable
final class SlidesPresentation {
    private(set) var deck: SlideDeck
    private(set) var text: String
    /// Bumped by every move, so the view knows to show a new slide.
    private(set) var generation = 0

    init(text: String, startingAt location: Int) {
        self.text = text
        self.deck = SlideDeck(text: text, startingAt: location)
    }

    var index: Int { deck.index }
    var count: Int { deck.count }

    /// "Slide 3 of 8", what VoiceOver reads with the slide.
    var positionLabel: String {
        String(localized: "Slide \(deck.index + 1) of \(deck.count)")
    }

    @discardableResult
    func move(by delta: Int) -> Bool {
        guard deck.move(by: delta) else { return false }
        generation += 1
        return true
    }

    /// The note changed while presenting (a reload on becoming active): split again, keep the
    /// slide number, clamp.
    func update(text: String) {
        guard text != self.text else { return }
        self.text = text
        deck.update(text: text)
        generation += 1
    }
}

/// The slides, full screen over the document (slides spec §5.1, the mockup's sideways phone):
/// the slide on the page colour and the dots at the bottom, nothing else. Swipe or tap the sides
/// to move, tap the middle for Done; a hardware keyboard moves with → / ← and Page Down / Page Up,
/// and Esc ends. Portrait works too, smaller.
struct SlidesView: View {
    var presentation: SlidesPresentation
    var profile: ReadingProfile
    var documentDirectory: URL?
    var onEnd: () -> Void

    @State private var idleTimer = SlidesIdleTimer()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = Theme.theme(for: profile)
        ZStack(alignment: .bottom) {
            Color(uiColor: theme.backgroundColor)
            SlideTextRepresentable(
                presentation: presentation,
                profile: profile,
                documentDirectory: documentDirectory,
                onEnd: onEnd
            )
            SlideDots(index: presentation.index, count: presentation.count, theme: theme, colorScheme: colorScheme)
                .padding(.bottom, 12)
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear { idleTimer.begin() }
        .onDisappear { idleTimer.end() }
    }
}

/// The dots under the slide: where you are in the deck. Hidden from VoiceOver (the slide says
/// "Slide 3 of 8").
private struct SlideDots: View {
    var index: Int
    var count: Int
    var theme: Theme
    var colorScheme: ColorScheme

    var body: some View {
        let off = PhoneInk(theme: theme, colorScheme: colorScheme).color(.controlEdge)
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { dot in
                Circle()
                    .fill(dot == index ? Color(uiColor: theme.textColor) : off)
                    .frame(width: 6, height: 6)
            }
        }
    }
}

/// The slide itself: a read-only TextKit 1 text view drawn by Read's renderer, vertically centred
/// when it fits and scrolling from its top when it does not.
struct SlideTextRepresentable: UIViewRepresentable {
    var presentation: SlidesPresentation
    var profile: ReadingProfile
    var documentDirectory: URL?
    var onEnd: () -> Void

    func makeUIView(context: Context) -> SlideTextView {
        SlideTextView.make()
    }

    func updateUIView(_ view: SlideTextView, context: Context) {
        _ = presentation.generation
        view.presentation = presentation
        view.onEnd = onEnd
        view.show(profile: profile, documentDirectory: documentDirectory)
    }
}

final class SlideTextView: UITextView {
    var presentation: SlidesPresentation?
    var onEnd: (() -> Void)?
    private var profile = ReadingProfile.original
    private var documentDirectory: URL?
    private let cache = SlideRenderCache()
    private let providers = SlideRenderProviders(
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    )
    private var shownKey: (SlideRenderCache.Key, Int)?
    private var storageOwner: NSTextStorage?
    /// Lets the side swipes work alongside the text view's own vertical scroll.
    private let gestureDelegate = SimultaneousGestures()

    /// A slide view on its own TextKit 1 stack (as Read is).
    static func make() -> SlideTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        layoutManager.addTextContainer(container)
        let view = SlideTextView(frame: .zero, textContainer: container)
        view.storageOwner = storage
        view.configure()
        return view
    }

    private func configure() {
        isEditable = false
        isSelectable = false
        dataDetectorTypes = []
        alwaysBounceVertical = false
        backgroundColor = .clear
        textContainer.lineFragmentPadding = 0
        textContainer.widthTracksTextView = true
        isAccessibilityElement = true
        accessibilityTraits = [.staticText]

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = direction
            swipe.delegate = gestureDelegate
            addGestureRecognizer(swipe)
        }
    }

    // MARK: Showing a slide

    func show(profile: ReadingProfile, documentDirectory: URL?) {
        self.profile = profile
        self.documentDirectory = documentDirectory
        renderIfNeeded()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        renderIfNeeded()
        centre()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        renderIfNeeded()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.becomeFirstResponder() } }
    }

    private var sideInset: CGFloat {
        let fraction = SlideRendering.sideMarginFraction(isCompact: true) * bounds.width
        return max(fraction, max(safeAreaInsets.left, safeAreaInsets.right) + 16)
    }

    private func renderIfNeeded() {
        guard let presentation, let window, bounds.width > 0, let slide = presentation.deck.current else { return }
        let key = SlideRenderCache.Key(text: presentation.text, profile: profile, width: bounds.width,
                                       documentDirectory: documentDirectory)
        let index = presentation.index
        if let shownKey, shownKey.0 == key, shownKey.1 == index { return }
        let isMove = shownKey.map { $0.0 == key && $0.1 != index } ?? false
        let metrics = RenderDisplayMetrics(scale: traitCollection.displayScale, visibleViewportHeight: window.bounds.height)
        let areaWidth = bounds.width
        let column = max(1, areaWidth - 2 * sideInset)
        let deck = presentation.deck
        let text = presentation.text
        let render: (Int) -> NSAttributedString = { [profile, documentDirectory, providers] i in
            SlideRendering.render(deck.slides[i], in: text, profile: profile, areaWidth: areaWidth,
                                  columnWidth: column, providers: providers,
                                  documentDirectory: documentDirectory, displayMetrics: metrics)
        }
        let rendered = cache.slide(at: index, key: key, render: render)
        _ = slide
        shownKey = (key, index)
        let apply = { [self] in
            textStorage.setAttributedString(rendered)
            contentOffset = .zero
            centre()
        }
        if isMove, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: self, duration: 0.2, options: .transitionCrossDissolve, animations: apply)
        } else {
            apply()
        }
        accessibilityLabel = presentation.positionLabel
        accessibilityValue = rendered.string
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "Next Slide")) { [weak self] _ in self?.step(1) ?? false },
            UIAccessibilityCustomAction(name: String(localized: "Previous Slide")) { [weak self] _ in self?.step(-1) ?? false },
            UIAccessibilityCustomAction(name: String(localized: "End")) { [weak self] _ in self?.end(); return true }
        ]
        DispatchQueue.main.async { [cache, weak self] in
            guard let self, let presentation = self.presentation else { return }
            cache.prefetch(around: presentation.index, count: presentation.count, key: key, render: render)
        }
    }

    /// Centred when it fits; from its top (scrolling) when it does not. Room is kept for the dots.
    private func centre() {
        guard bounds.height > 0 else { return }
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer).height
        let minimumTop = max(safeAreaInsets.top, 24)
        let minimumBottom = max(safeAreaInsets.bottom, 24) + 24
        let free = bounds.height - used
        let top = max(minimumTop, free / 2)
        let bottom = max(minimumBottom, free / 2)
        let inset = UIEdgeInsets(top: top, left: sideInset, bottom: bottom, right: sideInset)
        if textContainerInset != inset { textContainerInset = inset }
    }

    // MARK: Moving

    @discardableResult
    private func step(_ delta: Int) -> Bool {
        guard let presentation, presentation.move(by: delta) else { return false }
        renderIfNeeded()
        ChromeAnnouncer.announce(presentation.positionLabel)
        return true
    }

    private func end() { onEnd?() }

    @objc private func handleTap(_ tap: UITapGestureRecognizer) {
        let x = tap.location(in: self).x - contentOffset.x
        let third = bounds.width / 3
        if x < third {
            step(-1)
        } else if x > 2 * third {
            step(1)
        } else {
            end()
        }
    }

    @objc private func handleSwipe(_ swipe: UISwipeGestureRecognizer) {
        step(swipe.direction == .left ? 1 : -1)
    }

    // MARK: Keys and VoiceOver

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        let commands: [(String, Selector)] = [
            (UIKeyCommand.inputRightArrow, #selector(nextKey)),
            (UIKeyCommand.inputPageDown, #selector(nextKey)),
            (UIKeyCommand.inputLeftArrow, #selector(previousKey)),
            (UIKeyCommand.inputPageUp, #selector(previousKey)),
            (UIKeyCommand.inputEscape, #selector(endKey))
        ]
        return commands.map { input, action in
            let command = UIKeyCommand(input: input, modifierFlags: [], action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func nextKey() { step(1) }
    @objc private func previousKey() { step(-1) }
    @objc private func endKey() { end() }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: step(1)
        case .right, .previous: step(-1)
        default: false
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        end()
        return true
    }
}

private final class SimultaneousGestures: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
