import Foundation

public struct ReadingPreset: Equatable, Identifiable, Sendable {
    /// Which group of the panel a preset's card sits in.
    public enum Group: Equatable, Sendable {
        /// "Themes": today's six.
        case themes
        /// "Accessibility": Low vision, Dyslexia, Listening, one full row.
        case accessibility
    }

    public var id: UUID { profile.id }
    public var profile: ReadingProfile
    public var group: Group = .themes

    static let original = ReadingPreset(profile: .original)

    static let paper = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "B596C72F-418E-48B1-A857-6A8D639252C8")!,
        name: "Paper",
        fontID: .newYork,
        themeID: .paper,
        fontSize: 18,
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
    ))

    static let quiet = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "06D3C3F5-3165-47BB-83D4-581030358012")!,
        name: "Quiet",
        fontID: .newYork,
        themeID: .quiet,
        fontSize: 18,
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
    ))

    static let code = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "7634B98A-89F3-4E24-86F9-DC985A6C0873")!,
        name: "Code",
        fontID: .jetBrainsMono,
        themeID: .system,
        fontSize: 16,
        lineHeightMultiple: PageDefaults.lineHeightMultiple,
        paragraphSpacing: PageDefaults.paragraphSpacing,
        letterSpacing: 0,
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
    ))

    static let calm = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "547D4201-F235-4902-AC84-60FAD895E275")!,
        name: "Calm",
        fontID: .atkinsonHyperlegible,
        themeID: .calm,
        fontSize: 18,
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
    ))

    static let focus = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "F3130E1E-9805-4105-9787-3C7E5E1190F7")!,
        name: "Focus",
        fontID: .atkinsonHyperlegible,
        themeID: .system,
        fontSize: 18,
        lineHeightMultiple: PageDefaults.lineHeightMultiple,
        paragraphSpacing: PageDefaults.paragraphSpacing,
        letterSpacing: PageDefaults.letterSpacing,
        columnWidth: PageDefaults.columnWidth,
        marginWidth: 40,
        insertionPointWidth: 2,
        focusMode: .off,
        typewriterModeEnabled: true,
        readingRulerEnabled: true,
        reduceMarkdownNoise: false,
        highContrastEnabled: false,
        reduceMotionEnabled: false,
        adaptiveReadabilityEnabled: false
    ))

    // MARK: - Accessibility presets
    //
    // Shortcuts like the six themes: tapping one sets the controls, every control stays below,
    // and each keeps its own edits. New UUIDs: the four presets hidden since May 2026
    // (Accessible, Dyslexia, Low Light, High Contrast) are retired and their ids never reused, so
    // an old override saved under one can never load under a new card. These are starting
    // values; the owner tunes them in the simulator review, and no test pins them.

    /// Bigger Atkinson Hyperlegible Next, more line height, full-contrast text.
    static let lowVision = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "C74826C5-696A-447F-8783-ABC39B667F79")!,
        name: "Low vision",
        fontID: .atkinsonHyperlegible,
        themeID: .system,
        fontSize: 21,
        lineHeightMultiple: 1.55,
        paragraphSpacing: 12,
        letterSpacing: 0.5,
        columnWidth: 720,
        marginWidth: 40,
        insertionPointWidth: 2,
        focusMode: .off,
        typewriterModeEnabled: false,
        readingRulerEnabled: false,
        reduceMarkdownNoise: false,
        highContrastEnabled: true,
        reduceMotionEnabled: false,
        adaptiveReadabilityEnabled: false
    ), group: .accessibility)

    /// OpenDyslexic, more letter and line spacing, a narrower column, Line focus at 1 line.
    static let dyslexia = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "4C7F564C-9687-4BB3-A5D5-971CCBF031A9")!,
        name: "Dyslexia",
        fontID: .openDyslexic,
        themeID: .calm,
        fontSize: 19,
        lineHeightMultiple: 1.6,
        paragraphSpacing: 14,
        letterSpacing: 0.25,
        columnWidth: 740,
        marginWidth: 40,
        insertionPointWidth: 2,
        focusMode: .off,
        typewriterModeEnabled: false,
        readingRulerEnabled: false,
        reduceMarkdownNoise: false,
        highContrastEnabled: false,
        reduceMotionEnabled: false,
        adaptiveReadabilityEnabled: false,
        storedLineFocus: .one
    ), group: .accessibility)

    /// Read-aloud word highlight on, and Line focus on so the band follows the voice.
    static let listening = ReadingPreset(profile: ReadingProfile(
        id: UUID(uuidString: "2D35DC03-8C75-49FB-9022-61B803BF3D48")!,
        name: "Listening",
        fontID: .sfPro,
        themeID: .system,
        fontSize: 19,
        lineHeightMultiple: 1.5,
        paragraphSpacing: 12,
        letterSpacing: 0.5,
        columnWidth: 820,
        marginWidth: 40,
        insertionPointWidth: 2,
        focusMode: .off,
        typewriterModeEnabled: false,
        readingRulerEnabled: false,
        reduceMarkdownNoise: false,
        highContrastEnabled: false,
        reduceMotionEnabled: false,
        adaptiveReadabilityEnabled: false,
        storedLineFocus: .one
        // The word highlight is on by default now (nil), as in every profile.
    ), group: .accessibility)

    /// Every preset, in panel order. One list with a group tag, so `applyPreset`,
    /// `resetCurrentPreset` and `matchingPresetID` need no second path.
    public static let builtIn: [ReadingPreset] = [
        .original,
        .quiet,
        .paper,
        .code,
        .calm,
        .focus,
        .lowVision,
        .dyslexia,
        .listening
    ]

    /// What a Themes preset was before the tighter page (2026-12-26): 30 pt lines, +0.5 letter
    /// spacing (Code: none), a 12 pt paragraph gap, an 820 pt column. A saved copy equal to it was
    /// never really edited (opening the sliders saves one), so the store treats it as the preset's
    /// own. nil for the Accessibility presets, whose page did not change.
    static func pageBeforeTightening(_ preset: ReadingPreset) -> ReadingProfile? {
        guard preset.group == .themes else { return nil }
        var profile = preset.profile
        profile.lineHeightMultiple = 1.5
        profile.paragraphSpacing = 12
        profile.letterSpacing = preset.id == code.id ? 0 : 0.5
        profile.columnWidth = 820
        return profile
    }

    /// The "Themes" group's cards.
    public static var themes: [ReadingPreset] { builtIn.filter { $0.group == .themes } }
    /// The "Accessibility" group's cards.
    public static var accessibility: [ReadingPreset] { builtIn.filter { $0.group == .accessibility } }

    /// Display name. `profile.name` stays English forever — `ReadingProfile` is `Codable` and
    /// the name is written into the persisted active profile, so translating it would rewrite
    /// stored user data and break the equality-based preset match. The `OutlineSidebarTab`
    /// treatment: identity stays put, a separate `title` localizes. Keyed off the profile's
    /// stable UUID rather than its name, so the mapping cannot drift with the copy.
    public var title: String {
        switch profile.id {
        case Self.original.profile.id: return String(localized: "Original", bundle: .module)
        case Self.quiet.profile.id: return String(localized: "Quiet", bundle: .module)
        case Self.paper.profile.id: return String(localized: "Paper", bundle: .module)
        case Self.code.profile.id: return String(localized: "Code", bundle: .module)
        case Self.calm.profile.id: return String(localized: "Calm", bundle: .module)
        case Self.focus.profile.id: return String(localized: "Focus", bundle: .module)
        case Self.lowVision.profile.id: return String(localized: "Low vision", bundle: .module)
        case Self.dyslexia.profile.id: return String(localized: "Dyslexia", bundle: .module)
        case Self.listening.profile.id: return String(localized: "Listening", bundle: .module)
        default: return profile.name
        }
    }

    public static func matchingPresetID(for profile: ReadingProfile) -> UUID? {
        builtIn.first { preset in
            var presetProfile = preset.profile
            presetProfile.applyTheme(profile.themeID)
            return presetProfile == profile
        }?.profile.id
    }
}
