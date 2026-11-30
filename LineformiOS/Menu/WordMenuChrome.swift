import LineformCore
import SwiftUI
import UIKit

/// The word menu's colours: the Mac's modal field wash (`ChromeWash`, the same definition the Mac's
/// ⌘K field draws from) and the surfaces drawn on it. The light wash takes the theme's hue (cool
/// blue for System, Quiet and Night; warm for Paper; mint for Calm), crossed by the Mac's two
/// diagonal washes; every dark theme has the one near-black wash. The menu never takes the page's
/// own colour, so the document screen never wears the wash.
///
/// Every ink is made readable on every surface it is drawn on with `Theme.readableInk` (text 4.5:1,
/// the large grey words 3:1 as large text, marks 3:1). `WordMenuPaletteTests` measures them.
struct WordMenuPalette {
    let isDark: Bool
    /// The theme whose hue the light wash takes (`Theme.chromeTintID`).
    let tintID: ThemeID
    /// The page colour the wash is laid over at `ChromeWash.fieldOpacity`, as the Mac's field is.
    let page: UIColor

    // MARK: Surfaces

    /// The wash's base, top to bottom (`ChromeWash.base`): #FFFFFF → #F1F7FF (Paper and Calm their
    /// own hues), or #313030 → #121212.
    let washTop: UIColor
    let washBottom: UIColor
    /// Rows, grey cards (Markdown Basics, History) and the Read Aloud pill.
    let soft: UIColor
    /// Document cards: white with a soft shadow in light; a lighter grey, no shadow, in dark.
    let card: UIColor
    /// The search and key fields: clearly darker than a card.
    let field: UIColor
    /// Hairlines and the outline's guide line.
    let hair: UIColor

    // MARK: Inks

    let ink: UIColor
    /// Notes, dates, counts, icons' text.
    let secondary: UIColor
    /// Group labels, the version line, placeholders.
    let tertiary: UIColor
    /// Themes and Settings: grey, still 3:1 as large text.
    let largeGrey: UIColor
    /// Icons and chevrons (non-text, 3:1).
    let icon: UIColor
    /// Lineform blue as a fill (the primary pill, switches), with white text on it (4.5:1).
    let blueFill: UIColor
    /// Lineform blue as a mark on the surfaces (the copy tick, the provider tick).
    let blueMark: UIColor
    /// Lineform blue as text on the surfaces (Choose, Change): 4.5:1.
    let blueText: UIColor
    /// Move to Trash and other destructive text.
    let destructive: UIColor
    /// "Saved" in the status line: the Mac's green.
    let saved: UIColor

    var cardHasShadow: Bool { !isDark }

    init(isDark: Bool, tintID: ThemeID = .system, page: UIColor? = nil) {
        self.isDark = isDark
        self.tintID = tintID
        let pageColor = page ?? (isDark ? Theme.quiet.backgroundColor : .white)
        self.page = pageColor
        func washColor(_ c: ChromeWash.RGB) -> UIColor {
            UIColor(red: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: 1)
        }
        // The surfaces the inks are measured on are the wash as it lands: the base at
        // `fieldOpacity` over the page.
        let base = ChromeWash.base(for: tintID, usesDarkChrome: isDark)
        func landed(_ c: ChromeWash.RGB) -> UIColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            pageColor.getRed(&r, green: &g, blue: &b, alpha: &a)
            let f = CGFloat(ChromeWash.fieldOpacity)
            return UIColor(red: CGFloat(c.red) * f + r * (1 - f), green: CGFloat(c.green) * f + g * (1 - f),
                           blue: CGFloat(c.blue) * f + b * (1 - f), alpha: 1)
        }
        washTop = landed(base.top)
        washBottom = landed(base.bottom)
        func rgb(_ hex: UInt32) -> UIColor {
            UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        }
        if isDark {
            soft = rgb(0x3B3B3B)
            card = rgb(0x3E3E3E)
            field = rgb(0x262626)
            hair = rgb(0x4A4A4A)
            ink = rgb(0xDBDBDB)
        } else {
            // A step darker than the mockup's #F2F3F5 / #F1F2F4 (on the tinted wash those rows
            // disappeared in light mode, owner review 4), and a warm grey (owner review 5).
            soft = rgb(0xEBEAE7)
            card = rgb(0xFFFFFF)
            field = rgb(0xEDECE9)
            hair = rgb(0xD8D6D2)
            ink = rgb(0x1F1F1F)
        }
        let surfaces = [washTop, washBottom, soft, card, field]
        func readable(_ base: UIColor, _ minimum: CGFloat, on grounds: [UIColor], ink: UIColor) -> UIColor {
            var color = base
            for ground in grounds {
                var theme = Theme.system
                theme.textColor = ink
                theme.backgroundColor = ground
                color = theme.readableInk(color, minimumRatio: minimum, on: ground)
            }
            return color
        }
        let ink = self.ink
        secondary = readable(isDark ? rgb(0xABABAB) : rgb(0x6A6C70), 4.5, on: surfaces, ink: ink)
        tertiary = readable(isDark ? rgb(0x9A9A9A) : rgb(0x74767A), 4.5, on: surfaces, ink: ink)
        largeGrey = readable(isDark ? rgb(0x8E8E8E) : rgb(0x808286), 3, on: [washTop, washBottom], ink: ink)
        icon = readable(isDark ? rgb(0x9A9A9A) : rgb(0x7A7C80), 3, on: surfaces, ink: ink)
        blueFill = rgb(0x2F6BDE)
        blueMark = readable(isDark ? rgb(0x7FA6F5) : rgb(0x2F6BDE), 3, on: surfaces, ink: ink)
        blueText = readable(isDark ? rgb(0x7FA6F5) : rgb(0x2F6BDE), 4.5, on: surfaces, ink: ink)
        destructive = readable(isDark ? rgb(0xFF8A80) : rgb(0xC93A3A), 4.5, on: surfaces, ink: ink)
        saved = readable(
            isDark ? EditorStatusGreen.dark : EditorStatusGreen.light, 4.5, on: [washTop, washBottom], ink: ink
        )
    }

    static func forTheme(_ theme: Theme) -> WordMenuPalette {
        WordMenuPalette(isDark: theme.usesDarkChrome, tintID: theme.chromeTintID, page: theme.backgroundColor)
    }

    var colorScheme: ColorScheme { isDark ? .dark : .light }

    // MARK: SwiftUI

    func color(_ ui: UIColor) -> Color { Color(uiColor: ui) }

    /// The wash: the base, top to bottom, crossed by the Mac field's two diagonal washes
    /// (`ChromeWash.diagonal`, at `ChromeWash.diagonalOpacity`), as `MuseModalScrim` lays them.
    var wash: some View {
        let diagonal = ChromeWash.diagonal(usesDarkChrome: isDark)
        func swatch(_ c: ChromeWash.RGB) -> Color { Color(.sRGB, red: c.red, green: c.green, blue: c.blue) }
        func crossing(_ start: UnitPoint, _ end: UnitPoint) -> some View {
            LinearGradient(colors: [swatch(diagonal.top), swatch(diagonal.bottom)], startPoint: start, endPoint: end)
                .opacity(ChromeWash.diagonalOpacity)
        }
        let base = ChromeWash.base(for: tintID, usesDarkChrome: isDark)
        // Full height and corner to corner, as the Mac's field; the whole wash at
        // `fieldOpacity` over the page.
        return LinearGradient(colors: [swatch(base.top), swatch(base.bottom)], startPoint: .top, endPoint: .bottom)
            .overlay { crossing(.topLeading, .bottomTrailing) }
            .overlay { crossing(.bottomLeading, .topTrailing) }
            .opacity(ChromeWash.fieldOpacity)
            .background(color(page))
            .allowsHitTesting(false)
    }

    // MARK: Contrast listing

    struct Entry {
        var name: String
        var color: UIColor
        var surface: UIColor
        var minimumRatio: CGFloat
    }

    /// Every ink on every surface it is drawn on, for the contrast test.
    var entries: [Entry] {
        let surfaces: [(String, UIColor)] = [
            ("washTop", washTop), ("washBottom", washBottom), ("soft", soft), ("card", card), ("field", field),
        ]
        var entries: [Entry] = []
        for (surfaceName, surface) in surfaces {
            entries.append(Entry(name: "ink/\(surfaceName)", color: ink, surface: surface, minimumRatio: 4.5))
            entries.append(Entry(name: "secondary/\(surfaceName)", color: secondary, surface: surface, minimumRatio: 4.5))
            entries.append(Entry(name: "tertiary/\(surfaceName)", color: tertiary, surface: surface, minimumRatio: 4.5))
            entries.append(Entry(name: "icon/\(surfaceName)", color: icon, surface: surface, minimumRatio: 3))
            entries.append(Entry(name: "blueMark/\(surfaceName)", color: blueMark, surface: surface, minimumRatio: 3))
            entries.append(Entry(name: "blueText/\(surfaceName)", color: blueText, surface: surface, minimumRatio: 4.5))
            entries.append(Entry(name: "destructive/\(surfaceName)", color: destructive, surface: surface, minimumRatio: 4.5))
        }
        for (surfaceName, surface) in surfaces.prefix(2) {
            entries.append(Entry(name: "largeGrey/\(surfaceName)", color: largeGrey, surface: surface, minimumRatio: 3))
            entries.append(Entry(name: "saved/\(surfaceName)", color: saved, surface: surface, minimumRatio: 4.5))
        }
        entries.append(Entry(name: "onBlue", color: .white, surface: blueFill, minimumRatio: 4.5))
        return entries
    }
}

/// The Mac's save-confirmation green (`EditorStatusColors.saved`): #147A3D on light, #66D18C on
/// dark.
enum EditorStatusGreen {
    static let light = UIColor(red: 0.08, green: 0.47, blue: 0.24, alpha: 1)
    static let dark = UIColor(red: 0.40, green: 0.82, blue: 0.55, alpha: 1)
}

extension EnvironmentValues {
    /// The word menu's palette, for its pages and their rows.
    @Entry var wordMenuPalette = WordMenuPalette(isDark: false)
}

// MARK: - Layout constants

/// The word menu's measurements, from the approved mockup.
enum WordMenuMetrics {
    /// The words' and the status line's leading edge.
    static let wordInset: CGFloat = 28
    /// A section page's side margin.
    static let pageInset: CGFloat = 18
    /// The section title's side margin.
    static let titleInset: CGFloat = 24
    /// Above the status line and the section title, below the safe area.
    static let headerTop: CGFloat = 14
    static let largeWordSize: CGFloat = 34
    static let smallWordSize: CGFloat = 19
    /// A small word's drawn row (§19: "slightly tighter, 40 pt rows"; the mockup's `min-height`).
    static let smallWordRowHeight: CGFloat = 40
    static let sectionTitleSize: CGFloat = 30
    static let rowRadius: CGFloat = 14
    static let rowSpacing: CGFloat = 8
    static let cardHeight: CGFloat = 150
    static let cardSpacing: CGFloat = 10
    static let minimumTarget: CGFloat = 44
    /// The round bottom-right button (⋯, ✕, ←).
    static let cornerButtonDiameter: CGFloat = 48
    /// Below a page's title. With `rowSpacing` it puts a page's first group label (or grey note)
    /// in the same place on every page; a page that starts with rows leaves a label's room on top.
    static let titleBottom: CGFloat = 14
    /// Room below a page's last row for the corner button.
    static let bottomClearance: CGFloat = 110
}

// MARK: - Components

/// A section page: the title, then the rows in a scroll view, on the wash (drawn by the menu).
struct WordMenuPageScaffold<Content: View>: View {
    var title: String
    /// A page whose rows start right under the title (no grey note between) gets a little more
    /// room there (owner, 2026-11-28: Settings, About). Files keeps its own spacing.
    var startsWithRows = false
    @ViewBuilder var content: () -> Content
    @Environment(\.wordMenuPalette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = WordMenuMetrics.sectionTitleSize
    @Environment(\.wordMenuSession) private var session
    @Environment(\.wordMenuPageDepth) private var depth
    /// Kept in the session as the page scrolls, and restored when the page comes back (the ←
    /// after a card opened a document, or back from a folder).
    @State private var position = ScrollPosition(edge: .top)
    @State private var hasRestoredScroll = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: WordMenuMetrics.rowSpacing) {
                Text(title)
                    .font(.system(size: titleSize))
                    .tracking(-0.6)
                    .foregroundStyle(palette.color(palette.ink))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, WordMenuMetrics.titleInset - WordMenuMetrics.pageInset)
                    .padding(.top, WordMenuMetrics.headerTop)
                    .padding(.bottom, WordMenuMetrics.titleBottom)
                if startsWithRows {
                    // Room for a group label, so the first row lands exactly where Markdown
                    // Basics' first card does, at every text size (owner, 2026-11-28: one place
                    // for every page's first line of content).
                    WordMenuGroupLabel(title: " ", isTight: true)
                        .hidden()
                        .accessibilityHidden(true)
                }
                content()
            }
            .padding(.horizontal, WordMenuMetrics.pageInset)
            .padding(.bottom, WordMenuMetrics.bottomClearance)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            // Until the kept offset is back, the page's first layout (at the top) is not news.
            guard let session, depth > 0, hasRestoredScroll else { return }
            session.scrollOffsets[depth] = max(0, offset)
        }
        .onAppear {
            WordMenuTiming.end(.openPage)
            guard let offset = session?.scrollOffsets[depth], offset > 0 else {
                hasRestoredScroll = true
                return
            }
            // After the first layout, so the content is tall enough to scroll there.
            Task { @MainActor in
                position.scrollTo(y: offset)
                await Task.yield()
                hasRestoredScroll = true
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// What sits at a row's trailing edge.
enum WordMenuRowAccessory {
    case none
    case chevron
    /// Opens outside the app (Safari).
    case external
    case text(String)
    case progress
}

/// One row: an optional icon, the title (and an optional note), and its accessory, on the soft
/// fill. At least 44 pt tall.
struct WordMenuRow: View {
    var title: String
    var note: String? = nil
    var systemImage: String? = nil
    var accessory: WordMenuRowAccessory = .chevron
    var isDestructive = false
    var action: () -> Void

    @Environment(\.wordMenuPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            WordMenuRowLabel(
                title: title, note: note, systemImage: systemImage, accessory: accessory, isDestructive: isDestructive
            )
        }
        .buttonStyle(WordMenuPressStyle())
        .accessibilityAddTraits(accessory.isExternal ? .isLink : [])
    }
}

extension WordMenuRowAccessory {
    var isExternal: Bool {
        if case .external = self { return true }
        return false
    }
}

/// A row's look, shared by `WordMenuRow` and rows that are menus or links.
struct WordMenuRowLabel: View {
    var title: String
    var note: String? = nil
    var systemImage: String? = nil
    var accessory: WordMenuRowAccessory = .chevron
    var isDestructive = false
    /// A count beside the chevron (a folder's files).
    var count: Int? = nil

    @Environment(\.wordMenuPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let ink = isDestructive ? palette.destructive : palette.ink
        HStack(alignment: .center, spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.body)
                    .foregroundStyle(palette.color(isDestructive ? palette.destructive : palette.icon))
                    .frame(minWidth: 22)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .foregroundStyle(palette.color(ink))
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(palette.color(palette.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let count {
                Text(count, format: .number)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(palette.color(palette.secondary))
            }
            accessoryView
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: WordMenuMetrics.minimumTarget, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous)
                .fill(palette.color(palette.soft))
        )
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous))
    }

    @ViewBuilder
    private var accessoryView: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .chevron:
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.color(palette.icon))
                .accessibilityHidden(true)
        case .external:
            Image(systemName: "arrow.up.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.color(palette.icon))
                .accessibilityHidden(true)
        case .text(let text):
            Text(text)
                .font(.subheadline)
                .foregroundStyle(palette.color(palette.secondary))
                .lineLimit(1)
        case .progress:
            ProgressView()
        }
    }
}

/// A switch row: the title (and an optional note), the switch tinted Lineform blue. VoiceOver reads
/// the title as the label and `hint` (else the note) as the hint, so a row can drop its visible
/// note and keep the explanation for VoiceOver. At accessibility sizes the switch goes under the
/// text.
struct WordMenuToggleRow: View {
    var title: String
    var note: String?
    /// Spoken only: VoiceOver's hint when no note is drawn.
    var hint: String? = nil
    @Binding var isOn: Bool

    @Environment(\.wordMenuPalette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let text = VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .foregroundStyle(palette.color(palette.ink))
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(palette.color(palette.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    text
                    Toggle(isOn: $isOn) { Text(title) }
                        .labelsHidden()
                }
            } else {
                Toggle(isOn: $isOn) { text }
            }
        }
        .tint(palette.color(palette.blueFill))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: WordMenuMetrics.minimumTarget, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous)
                .fill(palette.color(palette.soft))
        )
        // A tap anywhere on the row flips the switch, as the row is one control.
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
        // One switch for VoiceOver, the size of the whole row: the title is the label, the note
        // the hint (the drawn switch alone is a 51 × 31 target).
        .accessibilityRepresentation {
            Toggle(isOn: $isOn) { Text(title) }
        }
        .accessibilityHint((hint ?? note).map { Text($0) } ?? Text(verbatim: ""))
    }
}

/// A small group label above a run of rows.
struct WordMenuGroupLabel: View {
    var title: String
    var systemImage: String? = nil
    /// No space above or below (a label whose group sets its own gaps, as Markdown Basics does).
    var isTight = false
    @Environment(\.wordMenuPalette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(title)
                .textCase(.uppercase)
                .tracking(0.6)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(palette.color(palette.tertiary))
        .padding(.horizontal, 4)
        .padding(.top, isTight ? 0 : 10)
        .padding(.bottom, isTight ? 0 : 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A short explanatory paragraph at the top of a page.
struct WordMenuNote: View {
    var text: String
    @Environment(\.wordMenuPalette) private var palette

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(palette.color(palette.secondary))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            // Clear room before the choices under it, on every page (owner, 2026-11-28: the grey
            // text sat tight against them).
            .padding(.bottom, WordMenuNote.gapBelow)
    }

    /// Always clearly more than the title-to-note gap above it (owner, 2026-11-28 evening: equal gaps
    /// read as "no space").
    static let gapBelow: CGFloat = 24
}

/// The one primary button style: a full-width Lineform-blue pill (Connect, New Document).
struct WordMenuPrimaryButton: View {
    var title: String
    var systemImage: String? = nil
    var action: () -> Void
    @Environment(\.wordMenuPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            WordMenuPrimaryButtonLabel(title: title, systemImage: systemImage)
        }
        .buttonStyle(WordMenuPressStyle())
        .padding(.top, 4)
    }
}

/// The primary pill's face, shared with the + pop-up (`NewDocumentChoices`).
struct WordMenuPrimaryButtonLabel: View {
    var title: String
    var systemImage: String? = nil
    @Environment(\.wordMenuPalette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
            }
            Text(title)
                .multilineTextAlignment(.center)
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Capsule().fill(palette.color(palette.blueFill)))
        .opacity(isEnabled ? 1 : 0.5)
        .contentShape(Capsule())
    }
}

/// The primary pill's quiet twin (an announcement's Not now): the same height, width and capsule,
/// in a light grey with the ink (the row grey in dark). The light rows' grey (#F2F3F5) all but
/// vanishes on the wash, so light mode takes a clearly visible #E6E7EA.
struct WordMenuSecondaryButton: View {
    var title: String
    var action: () -> Void
    @Environment(\.wordMenuPalette) private var palette

    static let lightFill = UIColor(red: 0xE6 / 255, green: 0xE7 / 255, blue: 0xEA / 255, alpha: 1)

    private var fill: Color {
        palette.isDark ? palette.color(palette.soft) : Color(uiColor: Self.lightFill)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .multilineTextAlignment(.center)
                .font(.body.weight(.semibold))
                .foregroundStyle(palette.color(palette.ink))
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
        }
        .buttonStyle(WordMenuPressStyle())
    }
}

/// A small round Lineform-blue button with a white glyph (a root's "+" in Files, the same blue as
/// the New Document pill): drawn 30 pt, a 44 pt target.
struct WordMenuRoundButton: View {
    var systemImage: String
    var label: String
    var action: () -> Void
    @Environment(\.wordMenuPalette) private var palette

    static let drawnDiameter: CGFloat = 30

    var body: some View {
        Button(action: action) {
            WordMenuRoundButtonLabel(systemImage: systemImage)
        }
        .buttonStyle(WordMenuPressStyle())
        .accessibilityLabel(label)
    }
}

/// The round button's face, shared with the + pop-up (`NewDocumentChoices`).
struct WordMenuRoundButtonLabel: View {
    var systemImage: String
    @Environment(\.wordMenuPalette) private var palette

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: WordMenuRoundButton.drawnDiameter, height: WordMenuRoundButton.drawnDiameter)
            .background(Circle().fill(palette.color(palette.blueFill)))
            .frame(width: WordMenuMetrics.minimumTarget, height: WordMenuMetrics.minimumTarget)
            .contentShape(Rectangle())
    }
}

/// Files' + (a root's round + and a folder's New Document pill): where Apple's document camera
/// works, a tap opens the system pop-up with Document and Scan (scan spec §3.1); elsewhere (the
/// Simulator) it makes a document at once, as before. The new note saves in `folder` either way.
struct NewDocumentChoices<Label: View>: View {
    var folder: URL
    var accessibilityLabel: String
    var onDocument: () -> Void
    @ViewBuilder var label: () -> Label
    @Environment(\.scanFlow) private var scanFlow

    /// How long the system pop-up takes to fade after a choice (measured: about 0.22 s).
    static var popUpFade: TimeInterval { 0.25 }

    var body: some View {
        if let scanFlow, ScanFlow.isAvailable {
            Menu {
                // The pop-up finishes fading over Files before the page changes: started at the
                // tap, its words faded out over the new blank page (owner, 2026-11-29: "does
                // anything like this pop up anywhere else").
                Button(ScanFlow.documentChoice, systemImage: "doc") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.popUpFade) { onDocument() }
                }
                .menuIconMatchesText()
                Button(ScanFlow.scanChoice, systemImage: "doc.viewfinder") { scanFlow.begin(in: folder) }
                    .menuIconMatchesText()
            } label: {
                label()
            }
            .menuOrder(.fixed)
            .buttonStyle(WordMenuPressStyle())
            .accessibilityLabel(accessibilityLabel)
        } else {
            Button(action: onDocument) { label() }
                .buttonStyle(WordMenuPressStyle())
                .accessibilityLabel(accessibilityLabel)
        }
    }
}

/// A search or key field: the field fill, darker than the cards.
struct WordMenuFieldBackground: ViewModifier {
    @Environment(\.wordMenuPalette) private var palette

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(minHeight: WordMenuMetrics.minimumTarget)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.color(palette.field))
            )
    }
}

extension View {
    func wordMenuField() -> some View { modifier(WordMenuFieldBackground()) }
}

/// A quiet press: the row dims while held. No motion.
struct WordMenuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A grid of document cards: a lone card spans the full width; two or more are always half width,
/// two across, all the same height.
struct WordMenuCardGrid<Item: Identifiable, Card: View>: View {
    var items: [Item]
    @ViewBuilder var card: (Item) -> Card

    static func columnCount(for itemCount: Int) -> Int { itemCount == 1 ? 1 : 2 }

    var body: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: WordMenuMetrics.cardSpacing, alignment: .top),
            count: Self.columnCount(for: items.count)
        )
        LazyVGrid(columns: columns, alignment: .leading, spacing: WordMenuMetrics.cardSpacing) {
            ForEach(items) { item in
                card(item)
                    .frame(height: WordMenuMetrics.cardHeight)
            }
        }
    }
}

/// The round button in the bottom-right corner of the document and the menu: ⋯ on the document,
/// ✕ on the word list, ← inside a section. Drawn on Liquid Glass, in the theme's (on the document)
/// or the menu's (in the menu) light or dark.
struct WordMenuCornerButton: View {
    enum Glyph {
        case more, close, back, document
        /// Read aloud's word highlight, on and off (it takes ⋯'s place while reading aloud).
        case wordHighlightOn, wordHighlightOff

        var systemImage: String {
            switch self {
            case .more: "ellipsis"
            case .close: "xmark"
            case .back: "arrow.left"
            case .document: "doc.text"
            case .wordHighlightOn: "eye"
            case .wordHighlightOff: "eye.slash"
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .more: String(localized: "Menu")
            case .close: String(localized: "Close menu")
            case .back: String(localized: "Back")
            case .document: String(localized: "Back to the document")
            case .wordHighlightOn: String(localized: "Hide word highlight")
            case .wordHighlightOff: String(localized: "Show word highlight")
            }
        }
    }

    var glyph: Glyph
    var ink: UIColor
    var isDark: Bool
    /// VoiceOver's name, when it says more than the glyph's ("Back to Files").
    var label: String? = nil
    var action: () -> Void

    static let diameter = WordMenuMetrics.cornerButtonDiameter

    var body: some View {
        Button(action: action) {
            Image(systemName: glyph.systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color(uiColor: ink))
                .frame(width: Self.diameter, height: Self.diameter)
                // Liquid Glass (iOS 26), in the theme's light or dark so the ink reads on it.
                .glassEffect(.regular, in: Circle())
                .environment(\.colorScheme, isDark ? .dark : .light)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? glyph.accessibilityLabel)
        // Fixed-size floating chrome: a long press at accessibility sizes shows it enlarged.
        .accessibilityShowsLargeContentViewer {
            Label(label ?? glyph.accessibilityLabel, systemImage: glyph.systemImage)
        }
    }
}

/// The ⋯ button on the document: opens the word menu. It replaces the Menu and Aa buttons.
struct MoreButton: View {
    var profile: ReadingProfile
    var action: () -> Void

    static let diameter = WordMenuMetrics.cornerButtonDiameter
    static var accessibilityTitle: String { WordMenuCornerButton.Glyph.more.accessibilityLabel }

    var body: some View {
        let theme = Theme.theme(for: profile)
        WordMenuCornerButton(
            glyph: .more,
            ink: theme.textColor,
            isDark: theme.usesDarkChrome,
            action: action
        )
        .accessibilityIdentifier("document.more")
    }
}

/// While reading aloud the ⋯ button's place holds the word highlight's switch: an eye while
/// the spoken word is highlighted, the eye crossed out while it is not (owner review B,
/// 2026-11-27). The pill's ✕ ends reading and ⋯ comes back.
struct WordHighlightButton: View {
    var profile: ReadingProfile
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        let theme = Theme.theme(for: profile)
        WordMenuCornerButton(
            glyph: isOn ? .wordHighlightOn : .wordHighlightOff,
            ink: theme.textColor,
            isDark: theme.usesDarkChrome,
            action: action
        )
        .accessibilityIdentifier("readAloud.wordHighlight")
    }
}

/// The ← at the bottom left of the document after a card or search result in the word menu opened
/// a document: it reopens the menu where the writer was. The ⋯ button's twin (same size, look and
/// margins), mirrored to the other corner. VoiceOver reads "Back to Files" (or the page's name).
struct ResumeMenuButton: View {
    var profile: ReadingProfile
    var label: String
    var action: () -> Void

    var body: some View {
        let theme = Theme.theme(for: profile)
        WordMenuCornerButton(
            glyph: .back,
            ink: theme.textColor,
            isDark: theme.usesDarkChrome,
            label: label,
            action: action
        )
        // The glass and the arrow are one view, so they fade in and out together. (A compositing
        // group, which the drawn fill, hairline and shadow needed, would flatten the glass.)
        .accessibilityIdentifier("document.backToMenu")
    }
}

extension View {
    /// A menu item's icon in the ink of its own text: the label's ink beside ordinary text, red
    /// beside a destructive item's red. Without it the app's accent made every menu icon Lineform
    /// blue (owner, 2026-11-29: "the trash can should be red and the writing symbol should be
    /// white"). Goes on each `Button` inside a `Menu` or `.contextMenu`.
    func menuIconMatchesText(isDestructive: Bool = false) -> some View {
        tint(Color(uiColor: isDestructive ? .systemRed : .label))
    }
}
