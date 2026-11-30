import LineformCore
import SwiftUI

/// An announcement on iPhone: a small one-time sheet, as tall as its content, on the plain sheet
/// surface the Themes sheet uses (`StylingSheet.surface(for:)`), never the word menu's wash, and
/// with no icon (§20, §23). The title, the body, the action as the full-width blue pill, and "Not now" under it as
/// the pill's grey twin (`WordMenuSecondaryButton`). When the action is the Lineform Guide, a
/// footnote says where the guide lives (About Lineform). Not now, a swipe down and the action all dismiss the announcement for good
/// (`PhoneAnnouncementStore`'s rules: dismissed ids are never pruned).
///
/// Title and body are remote input and render as plain `Text` (verbatim), never Markdown; the
/// store only lets an https link through. The screen presents it only when nothing else holds the
/// page (`DocumentScreen.canPresentAnnouncement`).
struct PhoneAnnouncementSheet: View {
    let announcement: Announcement
    let profile: ReadingProfile
    var onAction: () -> Void
    var onDismiss: () -> Void
    /// The content's height, for the sheet's one detent. Kept here, never in the screen: a
    /// change re-renders only the sheet.
    @State private var contentHeight: CGFloat = 0

    static var notNowTitle: String { String(localized: "Not now") }
    static var guideFootnote: String { String(localized: "You can find the guide anytime in About Lineform.") }
    static func accessibilityTitle(_ announcement: Announcement) -> String {
        String(localized: "Announcement: \(announcement.title)")
    }

    /// Whether the action opens the Lineform Guide (the footnote's case).
    static func isGuideAction(_ announcement: Announcement) -> Bool {
        isGuideURL(announcement.actionURL)
    }

    static func isGuideURL(_ url: URL?) -> Bool {
        guard let url, let guide = URL(string: LineformLinks.guideURL) else { return false }
        return url.host() == guide.host() && url.path().trimmingCharacters(in: ["/"]) == guide.path().trimmingCharacters(in: ["/"])
    }

    /// The sheet's height for content `height` tall: never under a small floor.
    static func detentHeight(for height: CGFloat) -> CGFloat { max(height, 180) }

    /// The sheet's surface for `theme`: the plain sheet surface, a step apart from the page.
    static func surface(for theme: Theme) -> UIColor { StylingSheet.surface(for: theme) }

    var body: some View {
        let theme = Theme.theme(for: profile)
        let palette = WordMenuPalette.forTheme(theme)
        // The title and body inks, measured on the sheet's own surface.
        let inks = StylingSheet.Inks(theme: theme)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // The optional picture (most announcements have none).
                if let imageURL = announcement.imageURL {
                    PhoneAnnouncementPicture(url: imageURL, description: announcement.imageDescription,
                                             placeholder: Color(uiColor: inks.secondary).opacity(0.12))
                        .padding(.bottom, 6)
                }
                Text(verbatim: announcement.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(uiColor: inks.primary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: announcement.body)
                    .font(.body)
                    .foregroundStyle(Color(uiColor: inks.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    if let label = announcement.actionLabel {
                        WordMenuPrimaryButton(title: label, action: onAction)
                            .accessibilityAddTraits(.isLink)
                            .accessibilityIdentifier("announcement.action")
                    }
                    // A real button under the action: its shape and size, the quiet grey fill.
                    WordMenuSecondaryButton(title: Self.notNowTitle, action: onDismiss)
                        .accessibilityIdentifier("announcement.notNow")
                }
                .padding(.top, 6)
                if Self.isGuideAction(announcement) {
                    Text(Self.guideFootnote)
                        .font(.footnote)
                        .foregroundStyle(Color(uiColor: inks.secondary))
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { height in
                if abs(height - contentHeight) > 1 { contentHeight = height }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Self.accessibilityTitle(announcement))
        }
        .scrollBounceBehavior(.basedOnSize)
        .environment(\.wordMenuPalette, palette)
        .environment(\.colorScheme, palette.colorScheme)
        .presentationBackground(Color(uiColor: Self.surface(for: theme)))
        .presentationDetents([.height(Self.detentHeight(for: contentHeight))])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(palette.colorScheme)
    }
}

/// The announcement's optional picture: fitted to the sheet's width, at most 240 pt tall, with
/// rounded corners. While it loads, a soft 16:9 placeholder holds its place; if it can't load, it
/// takes no space and the announcement reads as text alone. The Mac's `AnnouncementPicture` twin.
struct PhoneAnnouncementPicture: View {
    let url: URL
    let description: String?
    let placeholder: Color

    static let maximumHeight: CGFloat = 240

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: Self.maximumHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(description == nil)
                    .accessibilityLabel(Text(verbatim: description ?? ""))
            case .empty:
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(placeholder)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            default:
                EmptyView()
            }
        }
    }
}
