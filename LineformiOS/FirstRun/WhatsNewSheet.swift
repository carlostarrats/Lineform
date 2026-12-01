import LineformCore
import StoreKit
import SwiftUI
import UIKit
import WebKit

/// What's New on iPhone (spec `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`,
/// mockup `Lineform-mobile/docs/mockups/whats-new-and-reviews.html`): a sheet, once per release, for
/// people who already use Lineform. Step 1 is what's new; step 2 is the review ask, only when
/// `ReviewAskPolicy` allows it. Always light, like first run, in the system font.
enum WhatsNewCopy {
    struct Point: Equatable {
        var symbol: String
        var title: String
        var text: String
        /// "Get it on the App Store" after the text.
        var linksToStore = false
    }

    static func headline(release: WhatsNewRelease = .current) -> String {
        String(localized: "New in Lineform \(release.id)")
    }

    static var points: [Point] {
        [
            Point(symbol: "laptopcomputer",
                  title: String(localized: "Lineform for Mac"),
                  text: String(localized: "Your notes on your Mac too."),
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

    static func stepLabel(_ step: Int) -> String { String(localized: "Step \(step) of 2") }

    /// Every string the card can show (the iPhone-wording test reads these).
    static var allStrings: [String] {
        [headline(), getItOnTheAppStore, continueTitle, reviewTitle, reviewText, notHappy,
         sendFeedback, rate, notNow, sayMoreTitle, sayMoreText, writeReview, share, shareMessage]
            + points.flatMap { [$0.title, $0.text] } + facts
    }
}

/// The links and the review request the card and About share.
@MainActor
enum PhoneReviewActions {
    static let appStoreURL = URL(string: LineformLinks.appStoreURL)!
    static let writeReviewURL = URL(string: LineformLinks.writeReviewURL)!

    static var feedbackURL: URL? {
        LineformLinks.feedbackMailURL(
            appVersion: PhoneUpdateCommand.bundleShortVersion(),
            system: "iOS \(UIDevice.current.systemVersion)"
        )
    }

    /// Apple's own star sheet. Apple shows it at most three times a year (and never in TestFlight);
    /// when it has not come up a second later, the App Store's write-a-review page opens instead,
    /// so the tap always does something.
    static func rate(openURL: OpenURLAction) {
        ReviewAskPolicy.noteRateTapped(appVersion: PhoneUpdateCommand.bundleShortVersion())
        guard let scene = foregroundScene() else {
            openURL(writeReviewURL)
            return
        }
        let windowsBefore = Set(scene.windows.map(ObjectIdentifier.init))
        AppStore.requestReview(in: scene)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if !reviewSheetIsUp(in: scene, windowsBefore: windowsBefore) { openURL(writeReviewURL) }
        }
    }

    /// StoreKit draws its sheet in a window of its own: a new visible window since the request,
    /// or a StoreKit review controller on top, means it came up.
    static func reviewSheetIsUp(in scene: UIWindowScene, windowsBefore: Set<ObjectIdentifier>) -> Bool {
        if scene.windows.contains(where: { !windowsBefore.contains(ObjectIdentifier($0)) && !$0.isHidden }) {
            return true
        }
        return scene.windows.contains { window in
            guard !window.isHidden else { return false }
            if NSStringFromClass(type(of: window)).contains("Review") { return true }
            var top = window.rootViewController
            while let presented = top?.presentedViewController { top = presented }
            return top.map { NSStringFromClass(type(of: $0)).contains("Review") } ?? false
        }
    }

    private static func foregroundScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }
}

struct WhatsNewSheet: View {
    enum Step { case whatsNew, review, sayMore }

    /// Step 2 follows step 1 (the review policy allows it, or the Debug override is on).
    var includesReview: Bool
    var close: () -> Void

    @State private var step: Step = .whatsNew
    @Environment(\.openURL) private var openURL

    static let paper = FirstRunOverlay.paper
    static let ink = FirstRunOverlay.ink
    static let secondaryInk = FirstRunOverlay.secondaryInk
    static let blue = FirstRunOverlay.lineformBlue
    static let quietFill = Color(red: 0xE8 / 255, green: 0xE6 / 255, blue: 0xDF / 255)

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                Group {
                    switch step {
                    case .whatsNew: whatsNewStep
                    case .review, .sayMore: reviewStep
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 28)
                .padding(.top, 34)
                .padding(.bottom, 24)
                // The buttons sit at the bottom of the sheet (the mockup's `margin-top: auto`);
                // at large text sizes the card scrolls instead.
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .top)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Self.ink)
        .background(Self.paper)
        .environment(\.colorScheme, .light)
        .presentationBackground(Self.paper)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.light)
    }

    // MARK: Step 1

    private var whatsNewStep: some View {
        VStack(spacing: 0) {
            Image("LineformWordmark")
                .renderingMode(.template)
                .resizable()
                .aspectRatio(639.0 / 255.0, contentMode: .fit)
                .frame(width: 150)
                .padding(.bottom, 34)
                .accessibilityLabel(Text(verbatim: "Lineform"))
            Text(WhatsNewCopy.headline())
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 26)
            VStack(alignment: .leading, spacing: 20) {
                ForEach(WhatsNewCopy.points, id: \.title) { point in row(point) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 12) {
                pill(WhatsNewCopy.continueTitle, primary: true) {
                    if includesReview {
                        ReviewAskPolicy.noteCardShown()
                        withAnimation(.easeInOut(duration: 0.25)) { step = .review }
                    } else {
                        close()
                    }
                }
                if includesReview { pager }
            }
            .padding(.top, 34)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func row(_ point: WhatsNewCopy.Point) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: point.symbol)
                .font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.75))
                        .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(point.title).font(.body.weight(.semibold))
                Text(point.text)
                    .font(.subheadline)
                    .foregroundStyle(Self.secondaryInk)
                if point.linksToStore {
                    Button(WhatsNewCopy.getItOnTheAppStore) { openURL(PhoneReviewActions.appStoreURL) }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Self.blue)
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(.isLink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Step 2

    private var reviewStep: some View {
        VStack(spacing: 0) {
            // The wordmark sits low in the band, near the title (owner, 2026-11-30).
            IntroArtworkView()
                .frame(height: IntroArtworkView.pageHeight)
                .offset(y: 56)
                .frame(height: 280)
                .clipped()
                .padding(.horizontal, -28)
                .padding(.top, -20)
                .mask(
                    LinearGradient(
                        stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                                .init(color: .black, location: 0.72), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .padding(.horizontal, -28)
                )
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(step == .sayMore ? WhatsNewCopy.sayMoreTitle : WhatsNewCopy.reviewTitle)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(step == .sayMore ? WhatsNewCopy.sayMoreText : WhatsNewCopy.reviewText)
                    .font(.callout)
                    .foregroundStyle(Self.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 6) {
                ForEach(WhatsNewCopy.facts, id: \.self) { fact in
                    Text(fact)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.75)))
                        .overlay(Capsule().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .combine)
            VStack(spacing: 12) {
                Button {
                    if let url = PhoneReviewActions.feedbackURL { openURL(url) }
                } label: {
                    HStack(spacing: 4) {
                        Text(WhatsNewCopy.notHappy).foregroundStyle(Self.secondaryInk)
                        Text(WhatsNewCopy.sendFeedback).foregroundStyle(Self.blue).fontWeight(.medium)
                    }
                    .font(.subheadline)
                    .padding(4)
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                if step == .sayMore {
                    pill(WhatsNewCopy.writeReview, primary: true) {
                        openURL(PhoneReviewActions.writeReviewURL)
                        close()
                    }
                    ShareLink(item: PhoneReviewActions.appStoreURL, message: Text(WhatsNewCopy.shareMessage)) {
                        pillLabel(WhatsNewCopy.share, primary: false)
                    }
                    .buttonStyle(.plain)
                } else {
                    pill(WhatsNewCopy.rate, primary: true) {
                        PhoneReviewActions.rate(openURL: openURL)
                        withAnimation(.easeInOut(duration: 0.25)) { step = .sayMore }
                    }
                    pill(WhatsNewCopy.notNow, primary: false, action: close)
                }
                if step == .review { pager }
            }
            .padding(.top, 34)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    // MARK: Pieces

    private func pill(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { pillLabel(title, primary: primary) }
            .buttonStyle(.plain)
    }

    private func pillLabel(_ title: String, primary: Bool) -> some View {
        Text(title)
            .font(.body.weight(.medium))
            .foregroundStyle(primary ? Color.white : Self.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(primary ? Self.blue : Self.quietFill))
            .contentShape(Capsule())
    }

    private var pager: some View {
        let current = step == .whatsNew ? 1 : 2
        return HStack(spacing: 6) {
            ForEach(1...2, id: \.self) { index in
                Circle()
                    .fill(Self.secondaryInk.opacity(index == current ? 0.85 : 0.3))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WhatsNewCopy.stepLabel(current)))
    }
}

/// The first-launch intro (`FirstLaunchIntro/index.html`, the Mac's files) as artwork: the
/// wordmark writes itself over the glass shader at the welcome's colour (`IntroArtworkScript`).
/// Shows only: no taps, no VoiceOver, no network (first run's content rules and file-only
/// navigation).
struct IntroArtworkView: UIViewRepresentable {
    /// The page is laid out at a phone screen's height (`pageHeight`) and the card shows its
    /// middle band: the shader's swirls scale with the page, so a short page drew them small and
    /// pale. That band is the calmest part of the welcome, so its colour is a little stronger
    /// than the welcome's 1.8 (checked side by side in the simulator, 2026-11-30).
    static let colorBoost = 2.4
    static let pageHeight: CGFloat = 760

    func makeCoordinator() -> FirstRunLineView.Coordinator { FirstRunLineView.Coordinator(onWritten: {}) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(WKUserScript(
            source: IntroArtworkScript.source(wordmarkWidthPercent: 60, colorBoost: Self.colorBoost),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        webView.navigationDelegate = context.coordinator
        guard let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "FirstLaunchIntro")
        else { return webView }
        Task { @MainActor [weak webView] in
            if let rules = try? await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: FirstRunLineView.contentRuleListIdentifier,
                encodedContentRuleList: FirstRunLineView.localOnlyContentRules
            ) {
                webView?.configuration.userContentController.add(rules)
            }
            webView?.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: FirstRunLineView.Coordinator) {
        webView.stopLoading()
        webView.navigationDelegate = nil
    }
}
