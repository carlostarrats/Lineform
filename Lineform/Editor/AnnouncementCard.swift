import SwiftUI
import LineformCore

/// An announcement on the Mac: a one-time Muse-style modal (the Settings modal's card over its
/// scrim), centred in the window, matching the iPhone's announcement sheet. An optional picture
/// sits above the title; then the body, the action as a full-width prominent button, and
/// "Not now" under it. Not now, Escape, a click on the scrim and the action all dismiss the
/// announcement for good (`AnnouncementStore`'s rules).
///
/// Owner review B (2026-11-27): the bottom-corner card was easy to miss and had no room for a
/// picture; the modal is the iPhone's model.
///
/// Title and body are remote input and render as plain `Text` (verbatim), never Markdown.
/// `usesDarkChrome` is THREADED from the theme, never read from `@Environment(\.colorScheme)`.
struct AnnouncementModal: View {
    let announcement: Announcement
    let usesDarkChrome: Bool
    let availableWidth: CGFloat
    var availableHeight: CGFloat = 800
    var onAction: () -> Void
    var onDismiss: () -> Void

    static let idealWidth: CGFloat = 420
    static var notNowTitle: String { String(localized: "Not now") }

    static func cardWidth(availableWidth: CGFloat) -> CGFloat {
        min(idealWidth, max(196, availableWidth - 24))
    }

    /// Card padding (28 × 2), the gap above the buttons (10 + 8), two large buttons and the gap
    /// between them (~64), plus a 24pt margin above and below the card.
    static let verticalChrome: CGFloat = 28 * 2 + 18 + 64 + 24 * 2
    /// Picture, title and body scroll once the window is too short; the buttons stay put.
    static func messageMaxHeight(availableHeight: CGFloat) -> CGFloat {
        max(100, availableHeight - verticalChrome)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MuseModalScrollArea(
                maxHeight: Self.messageMaxHeight(availableHeight: availableHeight),
                scrollerInset: 18
            ) {
                message
            }
            buttons
        }
        .environment(\.colorScheme, usesDarkChrome ? .dark : .light)
        .museModalCard(
            width: Self.cardWidth(availableWidth: availableWidth),
            accessibilityLabel: String(localized: "Announcement: \(announcement.title)"),
            padding: 28,
            usesDarkChrome: usesDarkChrome
        )
        .onExitCommand(perform: onDismiss)
        .accessibilityIdentifier("announcement.modal")
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let imageURL = announcement.imageURL {
                AnnouncementPicture(url: imageURL, description: announcement.imageDescription,
                                    placeholder: usesDarkChrome ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
                    .padding(.bottom, 6)
            }
            Text(verbatim: announcement.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: announcement.body)
                .font(.system(size: 13))
                .lineSpacing(2)
                .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            if let label = announcement.actionLabel {
                Button(action: onAction) {
                    Text(verbatim: label).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("announcement.action")
            }
            Button(action: onDismiss) {
                Text(Self.notNowTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("announcement.notNow")
        }
        .padding(.top, 8)
    }
}

/// The announcement's optional picture: fitted to the card's width, at most 240 pt tall, with
/// rounded corners. While it loads, a soft 16:9 placeholder holds its place; if it can't load,
/// it takes no space and the announcement reads as text alone.
struct AnnouncementPicture: View {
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
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(description == nil)
                    .accessibilityLabel(Text(verbatim: description ?? ""))
            case .empty:
                RoundedRectangle(cornerRadius: 10, style: .continuous)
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

/// A one-time, quiet invitation shown only after the user has already worked with a Markdown
/// document in an earlier launch. It shares the announcement card's bottom-corner visual language,
/// but the document glyph and explicit two-choice footer make this a local app preference rather
/// than product news.
struct DefaultMarkdownAppCard: View {
    let status: DefaultMarkdownAppStatus
    let usesDarkChrome: Bool
    var onMakeDefault: () -> Void
    var onNotNow: () -> Void

    static let title = String(localized: "Make Lineform your default Markdown app?")
    static let body = String(localized: "Double-clicking .md and .markdown files will open them in Lineform.")
    static let failureBody = String(localized: "Lineform couldn't change the default app. Try again.")
    static let makeDefaultTitle = String(localized: "Make Default")
    static let notNowTitle = String(localized: "Not Now")
    static let maximumWidth: CGFloat = 344
    static let edgeInset: CGFloat = 16

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "doc.text")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.accentColor.opacity(usesDarkChrome ? 0.17 : 0.10)))
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(Self.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                Text(status == .failed ? Self.failureBody : Self.body)
                    .font(.system(size: 11.5))
                    .lineSpacing(2)
                    .foregroundStyle(secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button(Self.makeDefaultTitle, action: onMakeDefault)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(status == .requesting)

                    if status == .requesting {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(SettingsModal.changingDefaultTitle)
                    }

                    Button(Self.notNowTitle, action: onNotNow)
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .disabled(status == .requesting)
                }
                .padding(.top, 5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: Self.maximumWidth, alignment: .leading)
        .modifier(FloatingCardChrome(usesDarkChrome: usesDarkChrome))
        .onExitCommand(perform: onNotNow)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Self.title)
    }

    private var primaryInk: Color {
        MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome)
    }

    private var secondaryInk: Color {
        MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome)
    }
}

/// The chrome every floating bottom card shares (announcement, default app, AI): Liquid Glass on
/// macOS 26 (before it, an opaque two-variant fill, a hairline and the shadow), the corner, and
/// the arrow cursor. One definition, so the cards cannot drift apart. `usesDarkChrome` is THREADED
/// from the theme.
struct FloatingCardChrome: ViewModifier {
    let usesDarkChrome: Bool

    func body(content: Content) -> some View {
        content
            // Pin the controls to the matching appearance so every glyph reads against the
            // card, whichever page theme is active.
            .environment(\.colorScheme, usesDarkChrome ? .dark : .light)
            .modifier(FloatingCardSurface(usesDarkChrome: usesDarkChrome))
            // The card floats over the text view, whose I-beam otherwise wins the cursor over
            // the whole content area (see CursorRectView — it tracks geometrically).
            .background(CursorRectView(cursor: .arrow))
    }
}

/// The floating card's material. macOS 26: Liquid Glass in the card's shape, in the pinned light
/// or dark. Earlier: an OPAQUE fill, matching `findReplaceBar`'s two-variant treatment (a
/// `.regularMaterial` was tried underneath and removed: the opaque fill above it occluded it
/// completely, so it drew nothing and cost a blur layer), the hairline and the soft shadow.
private struct FloatingCardSurface: ViewModifier {
    let usesDarkChrome: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: LineformDesign.FloatingCard.radius, style: .continuous)
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background(shape.fill(usesDarkChrome ? Color(white: 0.17) : Color(white: 0.99)))
                .overlay(
                    shape.strokeBorder(
                        usesDarkChrome
                            ? Color.white.opacity(LineformDesign.FloatingCard.hairlineOpacityDark)
                            : Color.black.opacity(LineformDesign.FloatingCard.hairlineOpacityLight),
                        lineWidth: LineformDesign.FloatingCard.hairlineWidth
                    )
                )
                .clipShape(shape)
                .shadow(
                    color: .black.opacity(
                        usesDarkChrome
                            ? LineformDesign.FloatingCard.shadowOpacityDark
                            : LineformDesign.FloatingCard.shadowOpacityLight
                    ),
                    radius: LineformDesign.FloatingCard.shadowRadius,
                    x: LineformDesign.FloatingCard.shadowOffset.width,
                    y: LineformDesign.FloatingCard.shadowOffset.height
                )
        }
    }
}
