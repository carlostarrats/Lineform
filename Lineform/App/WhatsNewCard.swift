import AppKit
import LineformCore
import StoreKit
import SwiftUI
import WebKit

/// What's New on the Mac (spec `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`,
/// mockup `Lineform-mobile/docs/mockups/whats-new-and-reviews.html`): the welcome card's look, over
/// the first editor window, once per release, for people who already use Lineform. Step 1 is
/// what's new; step 2 is the review ask, only when `ReviewAskPolicy` allows it. The iPhone's
/// `WhatsNewSheet` has the same steps and words (only the other app's name differs).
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

    static var reviewTitle: String { String(localized: "Help Lineform grow") }
    static var reviewText: String { String(localized: "It's free, with no ads or account. Reviews help people find it.") }
    static var facts: [String] {
        [String(localized: "Free"), String(localized: "No ads"), String(localized: "Mac and iPhone")]
    }
    static var notHappy: String { String(localized: "Not happy?") }
    static var sendFeedback: String { String(localized: "Send feedback") }
    static var rate: String { String(localized: "Rate Lineform") }
    static var notNow: String { String(localized: "Not now") }

    static var sayMoreTitle: String { String(localized: "Want to say more?") }
    static var sayMoreText: String { String(localized: "A few words in a review help people decide. Sharing helps too.") }
    static var writeReview: String { String(localized: "Write a review") }
    static var share: String { String(localized: "Share Lineform") }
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
        ReviewAskPolicy.noteRateTapped(appVersion: AppReviewPromptStore.bundleShortVersion())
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
        WhatsNewGate.markSeen()
        let includesReview = ReviewAskPolicy.canShowCard(appVersion: AppReviewPromptStore.bundleShortVersion())
            || WhatsNewGate.isForced(allowsForcing: LineformAppDelegate.allowsDebugForcing)
        let view = WhatsNewKeyHost(rootView: WhatsNewCardView(
            includesReview: includesReview,
            close: { [weak self] in self?.close() }
        ))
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
    enum Step { case whatsNew, review, sayMore }

    var includesReview: Bool
    var close: () -> Void

    @State private var step: Step = .whatsNew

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
        VStack(spacing: 0) {
            switch step {
            case .whatsNew: whatsNewStep
            case .review, .sayMore: reviewStep
            }
        }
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
        // Esc closes the card at any step.
        .background(Button("", action: close).keyboardShortcut(.cancelAction).hidden())
    }

    // MARK: Step 1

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
                pill(WhatsNewCopy.continueTitle, primary: true) {
                    if includesReview {
                        ReviewAskPolicy.noteCardShown()
                        step = .review
                    } else {
                        close()
                    }
                }
                .keyboardShortcut(.defaultAction)
                if includesReview { pager(current: 1).padding(.top, 6) }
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

    // MARK: Step 2

    private var reviewStep: some View {
        VStack(spacing: 0) {
            // Laid out at a window's height and cropped to the band: the shader's swirls scale with
            // the page, so a 190 pt page drew them small and pale (the iPhone card does the same).
            // The wordmark sits low in the band, near the title (owner, 2026-11-30).
            MacIntroArtworkView()
                .frame(height: 560)
                .offset(y: 34)
                .frame(height: 180)
                .clipped()
                .padding(.horizontal, -28)
                .padding(.top, -26)
                .mask(
                    LinearGradient(
                        stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72),
                                .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .padding(.horizontal, -28)
                    .padding(.top, -26)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16, style: .continuous))
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(step == .sayMore ? WhatsNewCopy.sayMoreTitle : WhatsNewCopy.reviewTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(step == .sayMore ? WhatsNewCopy.sayMoreText : WhatsNewCopy.reviewText)
                    .font(.system(size: 13))
                    .foregroundStyle(Style.secondaryInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 6) {
                ForEach(WhatsNewCopy.facts, id: \.self) { fact in
                    Text(fact)
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.white.opacity(0.75)))
                        .overlay(Capsule().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
                }
            }
            .padding(.top, 12)
            .accessibilityElement(children: .combine)
            VStack(spacing: 8) {
                Button(action: MacReviewActions.sendFeedback) {
                    HStack(spacing: 3) {
                        Text(WhatsNewCopy.notHappy).foregroundStyle(Style.secondaryInk)
                        Text(WhatsNewCopy.sendFeedback).foregroundStyle(Style.blue).fontWeight(.medium)
                    }
                    .font(.system(size: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .padding(.top, 4)
                if step == .sayMore {
                    pill(WhatsNewCopy.writeReview, primary: true) {
                        MacReviewActions.writeReview()
                        close()
                    }
                    .keyboardShortcut(.defaultAction)
                    pill(WhatsNewCopy.share, primary: false, action: MacReviewActions.share)
                } else {
                    pill(WhatsNewCopy.rate, primary: true) {
                        MacReviewActions.rate()
                        step = .sayMore
                    }
                    .keyboardShortcut(.defaultAction)
                    pill(WhatsNewCopy.notNow, primary: false, action: close)
                }
                if step == .review { pager(current: 2).padding(.top, 6) }
            }
            .padding(.top, 24)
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

    private func pager(current: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(1...2, id: \.self) { index in
                Circle()
                    .fill(index == current ? Color(red: 0x7A / 255, green: 0x77 / 255, blue: 0x6F / 255)
                                           : Color(red: 0xD2 / 255, green: 0xCF / 255, blue: 0xC7 / 255))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(String(localized: "Step \(current) of 2")))
    }
}

/// The first-launch intro as artwork for the review step: the wordmark writes itself over the
/// glass shader at the iPhone welcome's colour (`IntroArtworkScript`). Shows only: no clicks, no
/// VoiceOver, file URLs only.
struct MacIntroArtworkView: NSViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(WKUserScript(
            source: IntroArtworkScript.source(wordmarkWidthPercent: 46, colorBoost: 2.4),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        let webView = ArtworkWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.setAccessibilityElement(false)
        webView.navigationDelegate = context.coordinator
        if let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "FirstLaunchIntro") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {}

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            decisionHandler(navigationAction.request.url?.isFileURL == true ? .allow : .cancel)
        }
    }

    /// Never takes a click from the card's buttons.
    private final class ArtworkWebView: WKWebView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
