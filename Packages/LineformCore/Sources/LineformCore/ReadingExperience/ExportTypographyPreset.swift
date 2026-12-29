import CoreGraphics

/// The body font faces an export preset may pin. System/bundled only — no new fonts.
public enum ExportFontFace: String, Equatable, CaseIterable, Sendable {
    case system        // San Francisco
    case serif         // New York (system serif)
    case atkinson      // Atkinson Hyperlegible Next (bundled)
    case openDyslexic  // OpenDyslexic (bundled)

    var fontID: FontID {
        switch self {
        case .system: return .sfPro
        case .serif: return .newYork
        case .atkinson: return .atkinsonHyperlegible
        case .openDyslexic: return .openDyslexic
        }
    }
}

/// A curated typographic style for PDF export / Print. Typography + layout ONLY; the page always
/// stays light with dark ink (`exportReadingProfile` pins `.system` + no high contrast, exactly
/// like the fixed export profile it replaces). `Standard` leaves `bodyFace`/`lineHeightMultiple`
/// nil so it inherits the user's reading profile and is a provable no-op.
public struct ExportTypographyPreset: Identifiable, Sendable {
    public let id: String
    let displayName: String
    /// nil = inherit the user's reading-profile font face.
    let bodyFace: ExportFontFace?
    public let bodyPointSize: CGFloat
    /// nil = inherit the line height of the profile this preset builds from.
    public let lineHeightMultiple: CGFloat?
    /// Multiplier on the per-level heading size boost over body (1.0 = unchanged).
    public let headingScale: CGFloat
    public let pageMargins: PlatformEdgeInsets
    /// When false ("Normal"), the export ignores the user's reading profile entirely and builds from
    /// the neutral `.original` defaults. When true ("Styled"), it starts from the user's SELECTED
    /// reading profile so their font + line height carry through.
    let inheritsUserProfile: Bool
    /// When false ("Normal"), the export prints the RAW markdown SOURCE text (visible `#`, `**`, etc.)
    /// in a monospaced document face — a plain-markdown printout. When true ("Styled"), it renders the
    /// document the way Read mode does.
    public let rendersMarkdown: Bool

    /// Plain document PDF ("Normal"): the system font, a small document body, and a document-tight
    /// line height so a normal amount of text fits per page. Ignores the user's reading style — this
    /// is the neutral default look.
    public static let standard = ExportTypographyPreset(
        id: "standard",
        displayName: "Normal",
        bodyFace: .system,
        bodyPointSize: 10,
        lineHeightMultiple: 1.2,
        headingScale: 1.0,
        pageMargins: PlatformEdgeInsets(top: 72, left: 72, bottom: 72, right: 72),
        inheritsUserProfile: false,
        rendersMarkdown: false
    )

    /// Styled PDF: Read mode at print size (owner, 2026-12-29: "the PDF should look like Read").
    /// The user's SELECTED reading style — font face and line height (`nil` = inherit) — with the
    /// body at 11 pt and Read's heading steps and spacing scaled by the same factor
    /// (`printScale(basedOn:)`). The page always stays light with dark ink.
    public static let styled = ExportTypographyPreset(
        id: "styled",
        displayName: "Styled",
        bodyFace: nil,
        bodyPointSize: 11,
        lineHeightMultiple: nil,
        headingScale: 1.0,
        pageMargins: PlatformEdgeInsets(top: 72, left: 72, bottom: 72, right: 72),
        inheritsUserProfile: true,
        rendersMarkdown: true
    )

    static let all: [ExportTypographyPreset] = [standard, styled]

    /// Resolve a persisted id to a preset; unknown/absent → `.standard`.
    static func preset(withID id: String?) -> ExportTypographyPreset {
        guard let id, let match = all.first(where: { $0.id == id }) else { return standard }
        return match
    }

    /// Build the export ReadingProfile: start from the user's profile, pin the light `.system`
    /// theme + no high contrast + the preset body size, and override face/line-height only when
    /// the preset declares them. `headingScale` and `pageMargins` are NOT ReadingProfile fields;
    /// they are threaded separately (renderer heading scale + DocumentExportRenderer margins).
    /// How much smaller the printed text is than the profile's Read text: 1 for the raw-source
    /// Normal preset, which has no Read look to follow.
    public func printScale(basedOn base: ReadingProfile) -> CGFloat {
        let source = inheritsUserProfile ? base : .original
        guard rendersMarkdown, source.fontSize > 0 else { return 1 }
        return bodyPointSize / CGFloat(source.fontSize)
    }

    /// The heading-step multiplier for this export: the preset's own times `printScale`, so a
    /// printed heading keeps Read's size relative to its body.
    public func exportHeadingScale(basedOn base: ReadingProfile) -> CGFloat {
        headingScale * printScale(basedOn: base)
    }

    public func exportReadingProfile(basedOn base: ReadingProfile) -> ReadingProfile {
        // "Normal" ignores the user's reading profile completely and renders plain markdown from the
        // neutral defaults; "Styled" carries the user's SELECTED profile through.
        var copy = inheritsUserProfile ? base : .original
        // Read's point-valued spacing shrinks with the text, so the page is Read scaled down.
        let scale = printScale(basedOn: base)
        copy.paragraphSpacing *= Double(scale)
        copy.letterSpacing *= Double(scale)
        copy.themeID = .system
        copy.highContrastEnabled = false
        // A PDF never comes out tinted, and Increase Contrast is display only.
        copy.pageTint = .themeOwn
        copy.increasesContrast = false
        copy.fontSize = Double(bodyPointSize)
        if let bodyFace {
            copy.fontID = bodyFace.fontID
        }
        if let lineHeightMultiple {
            copy.lineHeightMultiple = Double(lineHeightMultiple)
        }
        return copy
    }
}
