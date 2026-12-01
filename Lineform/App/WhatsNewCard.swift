import AppKit
import LineformCore
import StoreKit
import SwiftUI

/// What's New on the Mac (spec `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`,
/// mockup `Lineform-mobile/docs/mockups/whats-new-and-reviews.html`): the welcome card's look, over
/// the first editor window, once per release, for people who already use Lineform. It says what is
/// new and nothing else: the review ask is Apple's automatic sheet, spaced well apart from it
/// (owner, 2026-12-01; `PromptSpacing`). The iPhone's `WhatsNewSheet` has the same words (only the
/// other app's name differs).
enum WhatsNewCopy {
    struct Point: Equatable {
        var symbol: String
        var title: String
        var text: String
        var linksToStore = false
    }

    static func headline(release: WhatsNewRelease = .current) -> String {
        String(localized: "New in Lineform \(release.id)")
    }

    static var points: [Point] {
        [
            Point(symbol: "iphone",
                  title: String(localized: "Lineform for iPhone"),
                  text: String(localized: "Your notes on your phone too."),
                  linksToStore: true),
            Point(symbol: "sparkles",
                  title: String(localized: "Bring your own AI"),
                  text: String(localized: "Connect your own provider to ask about or edit a note.")),
            Point(symbol: "folder",
                  title: String(localized: "More than one workspace"),
                  text: String(localized: "Add folders from the cloud services you use, in Settings.")),
        ]
    }

    static var getItOnTheAppStore: String { String(localized: "Get it on the App Store") }
    static var continueTitle: String { String(localized: "Continue") }

    static var shareMessage: String { String(localized: "Lineform is a free Markdown editor for Mac and iPhone.") }
}

/// The links and the review request the card and the Help menu share.
@MainActor
enum MacReviewActions {
    static let appStoreURL = URL(string: LineformLinks.appStoreURL)!
    static let writeReviewURL = URL(string: LineformLinks.macWriteReviewURL)!

    static var feedbackURL: URL? {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return LineformLinks.feedbackMailURL(
            appVersion: AppReviewPromptStore.bundleShortVersion(),
            system: "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        )
    }

    static func sendFeedback() {
        if let url = feedbackURL { NSWorkspace.shared.open(url) }
    }

    static func openAppStore() { NSWorkspace.shared.open(appStoreURL) }
    static func writeReview() { NSWorkspace.shared.open(writeReviewURL) }

    /// Apple's own star sheet. Apple shows it at most three times a year (never in TestFlight);
    /// when no new window has come up a second later, the Mac App Store's write-a-review page
    /// opens instead, so the click always does something.
    static func rate() {
        ReviewAskPolicy.noteRateTapped()
        let window = NSApp.keyWindow ?? NSApp.mainWindow
            ?? NSApp.windows.first { $0.isVisible && $0.windowController?.document != nil }
        guard let viewController = window?.contentViewController else {
            writeReview()
            return
        }
        let before = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
        let sheetsBefore = window?.attachedSheet != nil
        AppStore.requestReview(in: viewController)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            let appeared = NSApp.windows.contains { $0.isVisible && !before.contains(ObjectIdentifier($0)) }
                || (!sheetsBefore && window?.attachedSheet != nil)
            if !appeared { writeReview() }
        }
    }

    /// The system share picker with the App Store link, from the key window's content.
    static func share() {
        guard let view = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentView else { return }
        let picker = NSSharingServicePicker(items: [shareMessage, appStoreURL])
        picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1),
                    of: view, preferredEdge: .minY)
    }

    private static var shareMessage: String { WhatsNewCopy.shareMessage }
}

/// Puts the card over the first editor window at launch, once, and takes it away.
@MainActor
final class WhatsNewPresenter {
    static let shared = WhatsNewPresenter()

    private var host: NSView?

    /// Waits for the first editor window, then shows the card.
    func showWhenWindowAppears(attempt: Int = 0) {
        guard host == nil else { return }
        if let window = NSApp.windows.first(where: { $0.isVisible && $0.windowController?.document != nil }) {
            show(over: window)
        } else if attempt < 40 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.showWhenWindowAppears(attempt: attempt + 1)
            }
        }
    }

    private func show(over window: NSWindow) {
        guard let content = window.contentView?.superview ?? window.contentView else { return }
        // An announcement came up since launch: the card waits for a later launch.
        guard PromptSpacing.allowsShowing() else { return }
        WhatsNewGate.markSeen()
        PromptSpacing.noteShown()
        let view = WhatsNewKeyHost(rootView: WhatsNewCardView(close: { [weak self] in self?.close() }))
        view.frame = content.bounds
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        content.addSubview(view, positioned: .above, relativeTo: nil)
        host = view
        window.makeFirstResponder(view)
    }

    private func close() {
        guard let view = host else { return }
        host = nil
        let window = view.window
        view.removeFromSuperview()
        if let window, let editor = Self.firstTextView(in: window.contentView) {
            window.makeFirstResponder(editor)
        }
    }

    private static func firstTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let text = view as? NSTextView, text.isEditable { return text }
        for sub in view.subviews { if let found = firstTextView(in: sub) { return found } }
        return nil
    }
}

/// The card's host takes the keyboard, so typing never reaches the page behind it.
final class WhatsNewKeyHost: NSHostingView<WhatsNewCardView> {
    override var acceptsFirstResponder: Bool { true }
}

struct WhatsNewCardView: View {
    var close: () -> Void

    private typealias Style = FirstLaunchWelcomeView

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .contentShape(Rectangle())
                .onTapGesture {}
                .accessibilityHidden(true)
            card
        }
        .environment(\.colorScheme, .light)
    }

    private var card: some View {
        whatsNewStep
        .padding(.top, 26)
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .frame(width: Style.cardWidth)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Style.paper)
                .shadow(color: .black.opacity(0.25), radius: 20, y: 18)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
        )
        .foregroundStyle(Style.ink)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        // Esc closes the card.
        .background(Button("", action: close).keyboardShortcut(.cancelAction).hidden())
    }

    private var whatsNewStep: some View {
        VStack(spacing: 0) {
            Image("LineformWordmark")
                .renderingMode(.template)
                .resizable()
                .aspectRatio(639.0 / 255.0, contentMode: .fit)
                .frame(width: 112)
                .padding(.bottom, 22)
                .accessibilityLabel(Text(verbatim: "Lineform"))
            Text(WhatsNewCopy.headline())
                .font(.system(size: 17, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, -6)
                .padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(WhatsNewCopy.points, id: \.title) { point in row(point) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                pill(WhatsNewCopy.continueTitle, primary: true, action: close)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 24)
        }
    }

    private func row(_ point: WhatsNewCopy.Point) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: point.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.75))
                        .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(point.title).font(.system(size: 14, weight: .semibold))
                Text(point.text)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Style.secondaryInk)
                if point.linksToStore {
                    Button(WhatsNewCopy.getItOnTheAppStore, action: MacReviewActions.openAppStore)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Style.blue)
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(.isLink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Pieces

    private func pill(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(primary ? Color.white : Style.ink)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(Capsule().fill(primary ? Style.blue : Style.quietFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
