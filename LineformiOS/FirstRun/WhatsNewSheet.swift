import LineformCore
import StoreKit
import SwiftUI
import UIKit

/// What's New on iPhone (spec `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`,
/// mockup `Lineform-mobile/docs/mockups/whats-new-and-reviews.html`): a sheet, once per release, for
/// people who already use Lineform. It says what is new and nothing else: the review ask is Apple's
/// automatic sheet, spaced well apart from it (owner, 2026-12-01; `PromptSpacing`). Always light,
/// like first run, in the system font.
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

    static var shareMessage: String { String(localized: "Lineform is a free Markdown editor for Mac and iPhone.") }

    /// The card's strings and About's share message (the iPhone-wording test reads these).
    static var allStrings: [String] {
        [headline(), getItOnTheAppStore, continueTitle, shareMessage] + points.flatMap { [$0.title, $0.text] }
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
        ReviewAskPolicy.noteRateTapped()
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
    var close: () -> Void
    @Environment(\.openURL) private var openURL

    static let paper = FirstRunOverlay.paper
    static let ink = FirstRunOverlay.ink
    static let secondaryInk = FirstRunOverlay.secondaryInk
    static let blue = FirstRunOverlay.lineformBlue
    static let quietFill = Color(red: 0xE8 / 255, green: 0xE6 / 255, blue: 0xDF / 255)

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                whatsNewStep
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
                pill(WhatsNewCopy.continueTitle, primary: true, action: close)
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
}
