import Foundation

/// A page colour the writer can lay under any preset: a curated page-and-ink pair, never a free
/// colour, so no unreadable pair is possible (every pair is at least AA, `ThemeTests`).
///
/// The tint changes only the page and the ink; font, size, spacing and the rest stay the preset's.
/// It is a reading-profile value, so each preset keeps its own tint and Reset clears it. The raw
/// values are persisted identity: never rename or localize them (`title` localizes).
public enum PageTint: String, Codable, CaseIterable, Equatable, Sendable {
    /// No tint: the theme's own page and ink.
    case themeOwn
    case cream
    case blue
    case peach
    case mint
    case grey
    /// `Theme.quiet`'s page and ink.
    case quiet
    /// `Theme.night`'s page and ink. A tint is the only way to choose Night.
    case night

    /// An unknown value (a newer build, then a downgrade) reads as the theme's own, never as a
    /// failed profile: a failed decode resets the whole profile to Original.
    public init(from decoder: Decoder) throws {
        let rawValue = try decoder.singleValueContainer().decode(String.self)
        self = PageTint(rawValue: rawValue) ?? .themeOwn
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The tint's page, or nil for the theme's own.
    public var page: PlatformColor? {
        switch self {
        case .themeOwn: return nil
        case .cream: return LineformColors.creamTint
        case .blue: return LineformColors.blueTint
        case .peach: return LineformColors.peachTint
        case .mint: return LineformColors.mintTint
        case .grey: return LineformColors.greyTint
        case .quiet: return Theme.quiet.backgroundColor
        case .night: return Theme.night.backgroundColor
        }
    }

    /// The ink the tint brings: light tints the light ink, Quiet and Night their themes' inks.
    public var ink: PlatformColor? {
        switch self {
        case .themeOwn: return nil
        case .cream, .blue, .peach, .mint, .grey: return LineformColors.primaryText
        case .quiet: return Theme.quiet.textColor
        case .night: return Theme.night.textColor
        }
    }

    var caret: PlatformColor? {
        switch self {
        case .quiet: return Theme.quiet.caretColor
        case .night: return Theme.night.caretColor
        default: return ink
        }
    }

    /// Whether the tint's page is dark (Quiet and Night).
    public var isDark: Bool {
        self == .quiet || self == .night
    }

    /// `theme` with this tint's page and ink, or `theme` itself for the theme's own.
    public func applied(to theme: Theme) -> Theme {
        guard let page, let ink, let caret else { return theme }
        var tinted = theme
        tinted.backgroundColor = page
        tinted.textColor = ink
        tinted.caretColor = caret
        return tinted
    }

    /// The swatch a circle draws for this tint over `theme`: the tint's page, or the theme's own.
    public func swatch(for theme: Theme) -> PlatformColor {
        page ?? theme.backgroundColor
    }

    /// The tint's name.
    public var title: String {
        switch self {
        case .themeOwn: return String(localized: "Theme’s own", bundle: .module)
        case .cream: return String(localized: "Cream", bundle: .module)
        case .blue: return String(localized: "Blue", bundle: .module)
        case .peach: return String(localized: "Peach", bundle: .module)
        case .mint: return String(localized: "Mint", bundle: .module)
        case .grey: return String(localized: "Grey", bundle: .module)
        case .quiet: return String(localized: "Quiet", bundle: .module)
        case .night: return String(localized: "Night", bundle: .module)
        }
    }

    /// The circle's spoken name: "Cream page", "Theme’s own page".
    public var accessibilityLabel: String {
        switch self {
        case .themeOwn: return String(localized: "Theme’s own page", bundle: .module)
        case .cream: return String(localized: "Cream page", bundle: .module)
        case .blue: return String(localized: "Blue page", bundle: .module)
        case .peach: return String(localized: "Peach page", bundle: .module)
        case .mint: return String(localized: "Mint page", bundle: .module)
        case .grey: return String(localized: "Grey page", bundle: .module)
        case .quiet: return String(localized: "Quiet page", bundle: .module)
        case .night: return String(localized: "Night page", bundle: .module)
        }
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
