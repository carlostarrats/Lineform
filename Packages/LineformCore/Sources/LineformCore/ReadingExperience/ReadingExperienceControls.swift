import Foundation

/// The Reading Experience panel's rules: slider ranges, value wording and the font the picker
/// shows. The Mac panel (`ReadingExperienceInspector`) and the iPhone Styling sheet both read
/// these, so a range or a unit can never differ between the two apps.
public enum ReadingExperienceControls {
    public static let fontSizeRange: ClosedRange<Double> = 12...48
    public static let lineHeightRange: ClosedRange<Double> = 0.5...1.8
    public static let blockSpacingRange: ClosedRange<Double> = 0...24
    public static let letterSpacingRange: ClosedRange<Double> = 0...1.2
    public static var columnWidthRange: ClosedRange<Double> {
        ReadingProfile.columnWidthMinimum...ReadingProfile.columnWidthMaximum
    }

    /// The Page tint row's circles, in order: the theme's own first, then the five light tints,
    /// then Quiet and Night.
    public static let pageTints: [PageTint] = PageTint.row
    /// The Line Focus row's choices.
    public static let lineFocusOptions: [LineFocus] = LineFocus.allCases
    /// The Increase Contrast row when its key is absent: off.
    public static let increaseContrastDefault = LineformSettingKeys.Defaults.increaseContrast

    /// A preset card whose preset was changed from its own defaults draws its outline dashed,
    /// short dashes with small gaps so it still reads as an outline (owner, 2026-11-29). Points,
    /// for a `StrokeStyle`; the Mac card and the iPhone card both read it.
    public static let editedPresetDash: [Double] = [5, 2.5]

    /// VoiceOver's value on a preset card: "Edited" when its preset was changed (the dash is
    /// its visual twin), else nothing.
    public static func presetValue(isEdited: Bool) -> String {
        isEdited ? String(localized: "Edited", bundle: .module) : String()
    }

    /// The Increase Contrast row's spoken hint while the system setting holds it on.
    public static var increaseContrastForcedHint: String {
        String(localized: "On because Increase Contrast is on in Settings", bundle: .module)
    }

    /// The font the picker shows. A profile persisted with a retired or unavailable font shows
    /// the default — the one `FontOption.resolved(for:)` actually renders.
    public static func visibleFontID(for profile: ReadingProfile) -> FontID {
        guard FontOption.option(for: profile.fontID)?.isAvailable == true else {
            // One definition of "the default", shared with `FontOption.resolved(for:)` — a second
            // hardcoded `.sfPro` here could drift out of agreement with what actually renders.
            return FontOption.defaultOption.id
        }
        return profile.fontID
    }

    public static func valueText(
        for keyPath: KeyPath<ReadingProfile, Double>,
        in profile: ReadingProfile,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let value = profile[keyPath: keyPath]

        switch keyPath {
        case \ReadingProfile.fontSize:
            return String(localized: "\(roundedInteger(value)) pt", bundle: .module, locale: locale)
        case \ReadingProfile.lineHeightMultiple:
            return decimalText(value, maximumFractionDigits: 2, locale: locale)
        case \ReadingProfile.columnWidth:
            return ReadingProfile.isFullWidthColumn(value)
                ? String(localized: "Full", bundle: .module, locale: locale)
                : String(localized: "\(roundedInteger(value)) px", bundle: .module, locale: locale)
        case \ReadingProfile.paragraphSpacing, \ReadingProfile.insertionPointWidth:
            return String(localized: "\(roundedInteger(value)) px", bundle: .module, locale: locale)
        case \ReadingProfile.letterSpacing:
            return decimalText(value, maximumFractionDigits: 1, locale: locale)
        default:
            return decimalText(value, maximumFractionDigits: 2, locale: locale)
        }
    }

    public static func decimalText(
        _ value: Double,
        maximumFractionDigits: Int,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(maximumFractionDigits)f", value)
    }

    public static func clamped(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func roundedInteger(_ value: Double) -> Int {
        Int(value.rounded())
    }
}
