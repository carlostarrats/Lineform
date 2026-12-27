import Foundation

public enum FontID: String, Codable, Equatable, CaseIterable, Sendable {
    case sfPro
    case newYork
    case jetBrainsMono
    case lexend
    case atkinsonHyperlegible
    case openDyslexic
    case comicSans
}

public enum FocusMode: String, Codable, Equatable, CaseIterable, Sendable {
    case off
    case currentLine
    case currentSentence
    case currentParagraph

    var displayName: String {
        switch self {
        case .off:
            return "No Focus"
        case .currentLine:
            return "Current Line"
        case .currentSentence:
            return "Current Sentence"
        case .currentParagraph:
            return "Current Paragraph"
        }
    }
}

public struct ReadingProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    var name: String
    public var fontID: FontID
    public var themeID: ThemeID
    public var fontSize: Double
    public var lineHeightMultiple: Double
    public var paragraphSpacing: Double
    public var letterSpacing: Double
    public var columnWidth: Double
    public var marginWidth: Double
    public var insertionPointWidth: Double
    public var focusMode: FocusMode
    public var typewriterModeEnabled: Bool
    public var readingRulerEnabled: Bool
    var reduceMarkdownNoise: Bool
    public var highContrastEnabled: Bool
    var reduceMotionEnabled: Bool
    var adaptiveReadabilityEnabled: Bool
    /// The page tint (`PageTint`). Optional so every profile saved before tints decodes, as the
    /// theme's own; an unknown stored value decodes as the theme's own too. Read and written
    /// through `pageTint`, which stores the theme's own as nil so a preset's pristine profile
    /// still compares equal after a tint is chosen and cleared.
    var storedPageTint: PageTint? = nil
    /// Line focus in Read (`LineFocus`). Optional for the same reason; nil is off.
    var storedLineFocus: LineFocus? = nil
    /// The read-aloud word highlight in Read. Optional for the same reason; nil is off.
    var storedWordHighlight: Bool? = nil
    /// Increase Contrast, effective (the in-app row or the system setting). DISPLAY ONLY: set by
    /// `displayProfile(…increaseContrast:)`, never persisted (it is a per-device setting, not a
    /// preset value) and never set on a stored profile, so preset matching never sees it.
    public var increasesContrast = false

    enum CodingKeys: String, CodingKey {
        case id, name, fontID, themeID, fontSize, lineHeightMultiple, paragraphSpacing, letterSpacing
        case columnWidth, marginWidth, insertionPointWidth, focusMode, typewriterModeEnabled
        case readingRulerEnabled, reduceMarkdownNoise, highContrastEnabled, reduceMotionEnabled
        case adaptiveReadabilityEnabled
        case storedPageTint = "pageTint"
        case storedLineFocus = "lineFocus"
        case storedWordHighlight = "wordHighlightEnabled"
    }

    /// The page tint; `.themeOwn` when none.
    public var pageTint: PageTint {
        get { storedPageTint ?? .themeOwn }
        set { storedPageTint = newValue == .themeOwn ? nil : newValue }
    }

    /// Line focus in Read; `.off` when none.
    public var lineFocus: LineFocus {
        get { storedLineFocus ?? .off }
        set { storedLineFocus = newValue == .off ? nil : newValue }
    }

    /// The read-aloud word highlight; ON when none (owner, 2026-11-28: the spoken word shows by
    /// default, and the eye turns it off). A stored `true` from before still reads as on.
    public var wordHighlightEnabled: Bool {
        get { storedWordHighlight ?? true }
        set { storedWordHighlight = newValue ? nil : false }
    }

    mutating func applyTheme(_ themeID: ThemeID) {
        self.themeID = themeID
    }

    // MARK: - Automatic Dark Mode

    /// Themes whose own page is already dark: with no tint they keep their own colors under
    /// Automatic Dark Mode (the rule below decides by the drawn page, which agrees for them).
    static let automaticDarkModeExemptThemes: Set<ThemeID> = [.quiet, .night]

    /// The profile the editor and preview DRAW with. With Automatic Dark Mode on and the Mac in
    /// Dark Mode, a light DRAWN page — a light theme with no tint, or any light tint — is swapped
    /// for Quiet; a page already dark (Quiet, Night, or their tints) is left alone. Font, size,
    /// spacing and every other field stay the preset's own. `increaseContrast` is the effective
    /// Increase Contrast (`IncreaseContrast.isEffective`), carried to every ink through
    /// `Theme.theme(for:)`. This is a display-time copy: the stored profile keeps the user's theme
    /// and tint (so the picker still shows their selection and Light Mode restores it), and
    /// export/print deliberately use the stored profile, never this one.
    public func displayProfile(
        automaticDarkMode: Bool,
        systemIsDark: Bool,
        increaseContrast: Bool = false
    ) -> ReadingProfile {
        var profile = self
        profile.increasesContrast = increaseContrast
        guard automaticDarkMode, systemIsDark, !Theme.theme(for: self).usesDarkChrome else {
            return profile
        }
        profile.themeID = .quiet
        profile.pageTint = .themeOwn
        return profile
    }

    // MARK: - Column width range

    /// Narrowest reading column the slider allows.
    public static let columnWidthMinimum: Double = 460
    /// Slider maximum. The top of the slider (at or above `columnWidthFullThreshold`) means **Full**
    /// width — the reading column fills to the margins on any window size — rather than a fixed
    /// pixel width. Fixed widths run from the minimum up to just below the threshold.
    public static let columnWidthMaximum: Double = 1200
    /// At or above this, the column is "Full" (unbounded → clamps to the margins), not a fixed width.
    static let columnWidthFullThreshold: Double = 1160

    /// Whether a stored column width means "Full width" (fill to the margins) rather than a fixed px.
    public static func isFullWidthColumn(_ columnWidth: Double) -> Bool {
        columnWidth >= columnWidthFullThreshold
    }

    public static let original = ReadingProfile(
        id: UUID(uuidString: "1C7B19CC-A1ED-4828-8F77-94B6769F7260")!,
        name: "Original",
        fontID: .sfPro,
        themeID: .system,
        fontSize: 17,
        lineHeightMultiple: PageDefaults.lineHeightMultiple,
        paragraphSpacing: PageDefaults.paragraphSpacing,
        letterSpacing: PageDefaults.letterSpacing,
        columnWidth: PageDefaults.columnWidth,
        marginWidth: 40,
        insertionPointWidth: 2,
        focusMode: .off,
        typewriterModeEnabled: false,
        readingRulerEnabled: false,
        reduceMarkdownNoise: false,
        highContrastEnabled: false,
        reduceMotionEnabled: false,
        adaptiveReadabilityEnabled: false
    )
}

/// The page of the Themes presets (Original, Quiet, Paper, Code, Calm, Focus); the Accessibility
/// presets keep their own. The tighter page chosen 2026-12-26 (mockup v2, "Tighter"), on both
/// apps: about 26 pt lines at 17 pt instead of 30, no added letter spacing, an 8 pt paragraph gap
/// in Read, and on the Mac a column of about 600 pt (~68 characters) instead of 820.
enum PageDefaults {
    static let lineHeightMultiple = 1.3
    static let letterSpacing = 0.0
    static let paragraphSpacing = 8.0
    /// The iPhone keeps 820: its column only limits landscape Read and print.
    #if os(iOS)
    static let columnWidth = 820.0
    #else
    static let columnWidth = 600.0
    #endif
}
