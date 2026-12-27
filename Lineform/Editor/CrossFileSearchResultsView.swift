import SwiftUI
import LineformCore

/// The All Files search results page: a transient, READ-ONLY layer over the current tab's
/// content area (never a floating card — that was explicitly rejected in brainstorming as
/// convoluted). Opaque theme background, editor-family typography, a responsive grid of
/// equal-height cards (one per matching file) so the page fills the available width and
/// wraps down to a single stacked column as the window narrows. Clicking a card is a
/// sidebar-click-equivalent open; Esc dismisses. This view never takes text input — typing
/// stays in the toolbar search field.
struct CrossFileSearchResultsView: View {
    let query: String
    /// The tag tokens, and how many notes carry them all (nil while unknown).
    var tags: [String] = []
    var taggedCount: Int? = nil
    let results: [CrossFileSearchResult]
    let isSearching: Bool
    let theme: Theme
    var onOpen: (CrossFileSearchResult) -> Void
    var onDismiss: () -> Void

    @State private var hoveredResultID: String?

    static let cardHeight: CGFloat = 220

    // User's design-file values, shared with the sidebar chrome (side-sheet background /
    // hairline stroke / snippet-pill fill / muted text). Two fixed variants keyed on
    // `theme.usesDarkChrome` — same approach as QuickOpenPalette / the Find & Replace card —
    // not per-theme tinting.
    private static let lightCardFill = Color(red: 0xFC / 255, green: 0xFC / 255, blue: 0xFC / 255)
    // A step lighter than the design file's #E4E4E4 — QA read the full-strength
    // hairline as too heavy against the #FCFCFC card.
    private static let lightCardStroke = Color(red: 0xEB / 255, green: 0xEB / 255, blue: 0xEB / 255)
    private static let lightPillFill = Color(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF2 / 255)
    private static let mutedTextColor = Color(red: 0x78 / 255, green: 0x78 / 255, blue: 0x78 / 255)

    private var usesDarkChrome: Bool { theme.usesDarkChrome }
    private var primaryColor: Color { Color(nsColor: theme.textColor) }
    private var secondaryColor: Color { usesDarkChrome ? primaryColor.opacity(0.55) : Self.mutedTextColor }

    /// The sidebar's "Sort folders by" label color — the card's match count and folder
    /// line share its grey and weight so the two surfaces read as one system.
    private var sortLabelColor: Color {
        OutlineSidebarView.tabTextColor(usesDarkChrome: usesDarkChrome, isSelected: false, isHovered: false)
    }

    private var cardFill: Color {
        usesDarkChrome ? Color(white: 0.15) : Self.lightCardFill
    }

    private var cardStroke: Color {
        usesDarkChrome ? Color.white.opacity(0.10) : Self.lightCardStroke
    }

    private var pillFill: Color {
        usesDarkChrome ? Color.white.opacity(0.08) : Self.lightPillFill
    }

    /// Rows of four on a roomy window, stepping down responsively to a single stacked
    /// column as the window narrows.
    static func columnCount(for availableWidth: CGFloat) -> Int {
        switch availableWidth {
        case ..<560: return 1
        case ..<820: return 2
        case ..<1080: return 3
        default: return 4
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    content(availableWidth: geometry.size.width)
                }
                .padding(.horizontal, 32)
                .padding(.top, 28)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: theme.backgroundColor))
        // The editor NSTextView underneath leaves its I-beam behind when this page covers
        // it (its cursorUpdate never fires over an overlay) — reassert the arrow the same
        // way the app's modals do.
        .modalArrowCursor()
        .onExitCommand { onDismiss() }
        .accessibilityLabel("All files search results")
    }

    static var closeTitle: String { String(localized: "Close Search") }

    /// The count line, with a visible way out on the right (owner, 2026-11-28: there was no
    /// clear way to leave search; Esc was the only exit).
    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(headerText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(secondaryColor)
            Spacer(minLength: 12)
            Button(action: onDismiss) {
                Label(Self.closeTitle, systemImage: "xmark")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(Self.closeTitle + " (Esc)")
            .accessibilityIdentifier("crossFileSearch.close")
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerText: String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, tags.isEmpty { return String(localized: "Search All Files") }
        if isSearching && results.isEmpty { return String(localized: "Searching\u{2026}") }
        if !tags.isEmpty, let taggedCount {
            // "12 notes tagged #harbour · 3 mention “tide”" (the iPhone's words).
            let names = tags.map { "#\($0)" }.formatted(.list(type: .and))
            let tagged = String(localized: "\(taggedCount) notes tagged \(names)")
            guard !trimmed.isEmpty else { return tagged }
            return tagged + " · " + String(localized: "\(results.count) mention \u{201C}\(trimmed)\u{201D}")
        }
        // The count goes through catalog plural variations, not a `== 1` ternary.
        let files = String(localized: "\(results.count) files")
        return String(localized: "\(files) matching \u{201C}\(trimmed)\u{201D}")
    }

    @ViewBuilder
    private func content(availableWidth: CGFloat) -> some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, tags.isEmpty {
            hint(String(localized: "Type to search all files…"))
        } else if results.isEmpty && !isSearching {
            hint(String(localized: "No matches in any file."))
        } else {
            // Rows of four equal-width cards, stepping down to fewer columns (and
            // eventually one) as the window narrows.
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: 12),
                    count: Self.columnCount(for: availableWidth)
                ),
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(results) { result in
                    resultCard(result)
                }
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(secondaryColor)
    }

    private func resultCard(_ result: CrossFileSearchResult) -> some View {
        let isHovered = hoveredResultID == result.id
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                cardHeader(result)
                Text(locationText(result))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(sortLabelColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.bottom, 16)
            // A real NSScrollView (see the page-level comment): AppKit delivers the wheel
            // to the scroll view under the cursor, so pills scroll inside the card.
            AppKitVerticalScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(result.snippets.enumerated()), id: \.offset) { _, snippet in
                        Text(snippetText(snippet))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(pillFill)
                            )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // Clicks land on the AppKit hosting view, not the SwiftUI card behind it,
                // so the pills area needs its own open gesture to keep "click anywhere on
                // the card opens the file" true.
                .contentShape(Rectangle())
                .onTapGesture { onOpen(result) }
                // The pills live in a separate NSHostingView (AppKitVerticalScrollView), which
                // starts a fresh SwiftUI environment seeded from that NSView's effectiveAppearance
                // — the drift this codebase guards against elsewhere. Every pill color here is
                // already explicit/theme-derived, but pin the scheme so a later switch to an
                // ambient color (.primary/.secondary) can't render pills against the wrong chrome.
                .environment(\.colorScheme, usesDarkChrome ? .dark : .light)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(12)
        .frame(height: Self.cardHeight, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Same recipe as QuickOpenPalette/MuseModalCard: flat fill, clip, hairline stroke,
        // then the shadow applied to the CLIPPED shape (shadowing the background directly
        // reads blurry/muddy).
        .background(cardFill)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(cardStroke, lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(primaryColor.opacity(isHovered ? 0.04 : 0))
        )
        .shadow(color: Color.black.opacity(0.09), radius: 6, x: 0, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture { onOpen(result) }
        .onHover { hovering in
            hoveredResultID = hovering ? result.id : (hoveredResultID == result.id ? nil : hoveredResultID)
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(accessibilityText(result))
    }

    private func cardHeader(_ result: CrossFileSearchResult) -> some View {
        HStack(spacing: 8) {
            Text(filenameText(result))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            // One key with catalog plural variations, not a `== 1` ternary in Swift: the
            // ternary hard-codes English's "singular is exactly 1" rule, and French puts 0 in
            // the singular category too ("0 match"). Letting the catalog pick the form is the
            // only way the other four languages get their own rule.
            // A note found by its tag alone has no word matches to count.
            if !showsTagOnly(result) {
                Text("\(result.matchCount) matches")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(sortLabelColor)
            }
        }
    }

    /// Filename hits are highlighted in the card title itself, rather than manufactured
    /// into source-text snippets. That keeps a filename-only result truthful while still
    /// making it immediately clear why the file appears in the All Files results.
    private func filenameText(_ result: CrossFileSearchResult) -> AttributedString {
        var attributed = AttributedString(result.name)
        attributed.font = .system(size: 13, weight: .semibold)
        attributed.foregroundColor = primaryColor
        for match in result.filenameMatches.reversed() {
            guard let range = Range(match, in: attributed) else { continue }
            attributed[range].font = .system(size: 13, weight: .bold)
        }
        return attributed
    }

    /// The file's directory within its root — never repeats the filename. A root-level
    /// file (relativePath == name) shows the root title instead.
    private func locationText(_ result: CrossFileSearchResult) -> String {
        if result.relativePath == result.name {
            return result.rootTitle
        }
        let directory = (result.relativePath as NSString).deletingLastPathComponent
        return directory.isEmpty ? result.rootTitle : directory
    }

    /// The snippet line with the matched substring emphasized (semibold, primary color).
    private func snippetText(_ snippet: CrossFileSearchSnippet) -> AttributedString {
        // The base font/color are set as attributes on the FULL string, not as a `.font()`/
        // `.foregroundStyle()` modifier on the Text view: a whole-view modifier overrides
        // per-run attributes on a Text(AttributedString), which silently stomped the match
        // run's semibold weight. Setting both base and match-run attributes directly on the
        // AttributedString lets the match run's bold survive.
        var attributed = AttributedString(snippet.lineText)
        attributed.font = .system(size: 11.5)
        attributed.foregroundColor = secondaryColor
        // Exactly ONE bold per pill — the pill's own anchor match. Pills are one-per-
        // match now, so bolds tally 1:1 with the header's match count; bolding every
        // occurrence in a shared line would double-count across its sibling pills.
        let nsLine = snippet.lineText as NSString
        guard snippet.matchRange.location != NSNotFound,
              NSMaxRange(snippet.matchRange) <= nsLine.length,
              let range = Range(snippet.matchRange, in: attributed) else {
            return attributed
        }
        attributed[range].font = .system(size: 11.5, weight: .semibold)
        attributed[range].foregroundColor = primaryColor
        return attributed
    }

    private func accessibilityText(_ result: CrossFileSearchResult) -> String {
        guard !showsTagOnly(result) else { return "\(result.name), \(locationText(result))" }
        let matches = String(localized: "\(result.matchCount) matches")
        return "\(result.name), \(locationText(result)), \(matches)"
    }

    private func showsTagOnly(_ result: CrossFileSearchResult) -> Bool {
        !tags.isEmpty && result.matchCount == 0
    }
}

/// AppKit-backed vertical scroller for each card's snippet pills. A real NSScrollView
/// receives the wheel for the area under the cursor directly from AppKit, and — the part
/// that actually broke — its document is sized by content (`intrinsicContentSize`), so
/// overflowing pills genuinely scroll instead of compressing to fit the card. The page
/// around it stays an ordinary SwiftUI ScrollView (an AppKit page scroller was tried and
/// mis-laid-out the LazyVGrid — lazy containers don't report a usable intrinsic height).
/// Transparent background, arrow document cursor so the page's cursor policy holds.
private struct AppKitVerticalScrollView<Content: View>: NSViewRepresentable {
    let showsScroller: Bool
    let content: Content

    init(showsScroller: Bool = false, @ViewBuilder content: () -> Content) {
        self.showsScroller = showsScroller
        self.content = content()
    }

    final class Coordinator {
        var monitor: Any?
        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        // SwiftUI's native page ScrollView claims wheel events at hit-test level before
        // AppKit routing ever reaches this nested scroll view (verified empirically: the
        // event lands in SwiftUI's PlatformGroupContainer and the page scrolls; the card
        // never does). A local monitor sees the event first: if it is over this card and
        // the card can scroll in that direction, the card consumes it; otherwise the
        // event passes through untouched and the page scrolls as usual.
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak scrollView] event in
            guard let scrollView, let window = scrollView.window, event.window === window else { return event }
            let locationInScroll = scrollView.convert(event.locationInWindow, from: nil)
            guard scrollView.bounds.contains(locationInScroll),
                  let documentView = scrollView.documentView else { return event }
            let clipView = scrollView.contentView
            let maxOffset = max(0, documentView.frame.height - clipView.bounds.height)
            guard maxOffset > 0 else { return event }
            let current = clipView.bounds.origin.y
            let scrollingDown = event.scrollingDeltaY < 0
            let canConsume = scrollingDown ? current < maxOffset : current > 0
            guard canConsume else { return event }
            scrollView.scrollWheel(with: event)
            return nil
        }
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = showsScroller
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .automatic
        scrollView.contentView.documentCursor = .arrow

        let hostingView = NSHostingView(rootView: content)
        // The document must be sized by its CONTENT height, not fitted to available
        // bounds: the default sizing options let the hosting view compress to the clip
        // view's height, which left every card with document == viewport (nothing to
        // scroll — the pills silently dropped instead of overflowing).
        hostingView.sizingOptions = [.intrinsicContentSize]
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = hostingView
        // Pin the document to the clip view's edges (top-anchored; NSHostingView is
        // flipped, so content grows downward) and match widths so pills fill the card.
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            hostingView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
        ])
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let hostingView = scrollView.documentView as? NSHostingView<Content> else {
            return
        }
        hostingView.rootView = content
    }
}
