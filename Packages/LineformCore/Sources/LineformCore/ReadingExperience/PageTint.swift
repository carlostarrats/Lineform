import Foundation

/// A page colour the writer can lay under any preset. The set is the themes' own pages, in one
/// fixed order — Original's, Paper's, Calm's and Quiet's — plus pure black;
/// choosing a theme only moves the selection to its own colour (owner TestFlight review,
/// 2026-11-28: the old row's colours and order changed with the theme, and its tints never
/// reached the menu). Every pair is at least AA (`ThemeTests`).
///
/// The tint changes the page, the ink and the chrome's hue (the menu's wash, the sheets); font,
/// size, spacing and the rest stay the preset's. It is a reading-profile value, so each preset
/// keeps its own tint and Reset clears it. The raw values are persisted identity: never rename or
/// localize them (`title` localizes).
public enum PageTint: String, Codable, CaseIterable, Equatable, Sendable {
    /// No tint: the theme's own page and ink (the row shows the theme's own colour selected).
    case themeOwn
    /// Original's page.
    case original
    /// Paper's page.
    case paper
    /// Calm's page.
    case calm
    /// `Theme.quiet`'s page and ink.
    case quiet
    /// Pure black, with Quiet's ink and chrome: only the page goes black. Raw value kept from the
    /// old Night tint, so a saved Night reads as Black.
    case night

    /// The row, in its one order.
    public static let row: [PageTint] = [.original, .paper, .calm, .quiet, .night]

    /// An unknown value (a newer build, then a downgrade) reads as the theme's own, never as a
    /// failed profile: a failed decode resets the whole profile to Original. The old light tints
    /// map to their nearest theme colour (cream → Paper, mint → Calm), the rest to the theme's own.
    public init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        switch rawValue {
        case "cream": self = .paper
        case "mint": self = .calm
        default: self = PageTint(rawValue: rawValue) ?? .themeOwn
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The theme whose colours the tint borrows (Black borrows Quiet's ink and chrome).
    var sourceTheme: Theme? {
        switch self {
        case .themeOwn: return nil
        case .original: return .system
        case .paper: return .paper
        case .calm: return .calm
        case .quiet, .night: return .quiet
        }
    }

    /// The colour in the row that is `themeID`'s own page (Night's own is Black's).
    public static func matching(_ themeID: ThemeID) -> PageTint {
        switch themeID {
        case .system: return .original
        case .paper: return .paper
        case .calm: return .calm
        case .quiet: return .quiet
        case .night: return .night
        }
    }

    /// The tint's page, or nil for the theme's own.
    public var page: PlatformColor? {
        switch self {
        case .night: return LineformColors.blackPage
        default: return sourceTheme?.backgroundColor
        }
    }

    /// The ink the tint brings: its theme's.
    public var ink: PlatformColor? { sourceTheme?.textColor }

    var caret: PlatformColor? { sourceTheme?.caretColor }

    /// Whether the tint's page is dark (Quiet and Black).
    public var isDark: Bool {
        self == .quiet || self == .night
    }

    /// `theme` with this tint's page, ink and chrome hue, or `theme` itself for the theme's own.
    public func applied(to theme: Theme) -> Theme {
        guard let source = sourceTheme, let page, let ink, let caret else { return theme }
        var tinted = theme
        tinted.backgroundColor = page
        tinted.textColor = ink
        tinted.caretColor = caret
        tinted.chromeTintOverride = source.id
        return tinted
    }

    /// The swatch a circle draws: the tint's page (the theme's own for `.themeOwn`).
    public func swatch(for theme: Theme) -> PlatformColor {
        page ?? theme.backgroundColor
    }

    /// The tint's name.
    public var title: String {
        switch self {
        case .themeOwn: return String(localized: "Theme’s own", bundle: .module)
        case .original: return String(localized: "Original", bundle: .module)
        case .paper: return String(localized: "Paper", bundle: .module)
        case .calm: return String(localized: "Calm", bundle: .module)
        case .quiet: return String(localized: "Quiet", bundle: .module)
        case .night: return String(localized: "Black", bundle: .module)
        }
    }

    /// The circle's spoken name: "Paper page", "Black page".
    public var accessibilityLabel: String {
        switch self {
        case .themeOwn: return String(localized: "Theme’s own page", bundle: .module)
        case .original: return String(localized: "Original page", bundle: .module)
        case .paper: return String(localized: "Paper page", bundle: .module)
        case .calm: return String(localized: "Calm page", bundle: .module)
        case .quiet: return String(localized: "Quiet page", bundle: .module)
        case .night: return String(localized: "Black page", bundle: .module)
        }
    }
}

extension ReadingProfile {
    /// The colour the tint row shows selected: the chosen tint, or the theme's own colour.
    public var shownPageTint: PageTint {
        pageTint == .themeOwn ? PageTint.matching(themeID) : pageTint
    }

    /// Chooses `tint` from the row: the theme's own colour stores no tint, so the preset stays
    /// pristine.
    public mutating func choosePageTint(_ tint: PageTint) {
        pageTint = tint == PageTint.matching(themeID) ? .themeOwn : tint
    }
}

/// Line focus in Read (record item 5): the band's height in lines, or off. A reading-profile
/// value, so each preset keeps its own. The band itself is drawn by the Read view (Build 2).
/// The raw values are persisted identity.
public enum LineFocus: Int, Codable, CaseIterable, Equatable, Sendable {
    case off = 0
    case one = 1
    case three = 3
    case five = 5

    /// An unknown value reads as off, never as a failed profile.
    public init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(Int.self)
        self = LineFocus(rawValue: rawValue) ?? .off
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The number of lines in the band; 0 when off.
    public var lineCount: Int { rawValue }

    /// The control's value text: "Off", "1 Line", "3 Lines", "5 Lines".
    public var title: String {
        switch self {
        case .off: return String(localized: "Off", bundle: .module)
        case .one: return String(localized: "1 Line", bundle: .module)
        case .three: return String(localized: "3 Lines", bundle: .module)
        case .five: return String(localized: "5 Lines", bundle: .module)
        }
    }
}
