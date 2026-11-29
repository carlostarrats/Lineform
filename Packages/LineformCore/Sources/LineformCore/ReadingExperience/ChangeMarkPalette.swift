import Foundation
import CoreGraphics

/// The change marks' inks (record item 10, change-marks spec §2.1): one definition both apps
/// read, beside `HighlighterSelection` and `HistoryPalette`. Light or dark follows the drawn page
/// (`Theme.usesDarkChrome`), the highlighter's rule. The marks themselves are drawn in Build 4.
///
/// Every value is approved (light / dark):
/// - orange highlight `rgba(246,146,28,.22)` / `rgba(255,172,72,.27)`: text changed outside
///   Lineform while the file is open, drawn like the blue selection highlighter;
/// - amber dot `#E0A100` / `#F2B83A`: the file changed while you weren't in it. The light dot is
///   darkened (hue kept) until it reaches 3:1 on the surface it sits on (record, "Calls made from
///   the build plan's cross-check" 1); the dark dot gets the same check;
/// - AI underline `#9B4DFF` / `#C69BFF`: a suggestion under review, at least 3:1 on the page;
/// - AI text: the theme's secondary ink, which darkens with Increase Contrast and stays AA.
public enum ChangeMarkPalette {
    /// The minimum a non-text mark (the dot, the underline) keeps against what is under it.
    public static let nonTextMinimumRatio: CGFloat = 3

    // MARK: Orange highlight

    static let orangeLight = (red: 246, green: 146, blue: 28)
    static let orangeDark = (red: 255, green: 172, blue: 72)
    static let orangeLightAlpha: CGFloat = 0.22
    static let orangeDarkAlpha: CGFloat = 0.27

    /// The orange fill's opacity. Increase Contrast steps it by the blue highlighter's own ratio
    /// (19 → 34 % light, 30 → 38 % dark).
    public static func orangeOpacity(usesDarkChrome: Bool, increasedContrast: Bool) -> CGFloat {
        let base = usesDarkChrome ? orangeDarkAlpha : orangeLightAlpha
        guard increasedContrast else { return base }
        let ratio = HighlighterSelection.opacity(usesDarkChrome: usesDarkChrome, increasedContrast: true)
            / HighlighterSelection.opacity(usesDarkChrome: usesDarkChrome, increasedContrast: false)
        return base * ratio
    }

    /// The orange fill for `theme`'s page. Increase Contrast: the theme's own, or `increasedContrast`.
    ///
    /// The stronger Increase Contrast fill is capped where the body ink would drop below AA
    /// (4.5:1) on it: on light pages the stepped orange alone would take black ink to about 4.2:1.
    public static func orangeFill(for theme: Theme, increasedContrast: Bool? = nil) -> PlatformColor {
        let dark = theme.usesDarkChrome
        let rgb = dark ? orangeDark : orangeLight
        let red = CGFloat(rgb.red) / 255, green = CGFloat(rgb.green) / 255, blue = CGFloat(rgb.blue) / 255
        // A Black page swallows a faint fill, so it is boosted there (still capped at AA below).
        var alpha = LineformColors.washAlpha(orangeOpacity(usesDarkChrome: dark, increasedContrast: increasedContrast ?? theme.increasesContrast), over: theme.backgroundColor)
        let page = theme.backgroundColor.lineformSRGBComponentsOrOwn
        func ground(_ alpha: CGFloat) -> PlatformColor {
            .lineformSRGB(red: page.red + (red - page.red) * alpha, green: page.green + (green - page.green) * alpha,
                          blue: page.blue + (blue - page.blue) * alpha, alpha: 1)
        }
        while alpha > 0.05, Theme.contrastRatio(theme.textColor, ground(alpha)) < 4.5 { alpha -= 0.01 }
        return .lineformSRGB(red: red, green: green, blue: blue, alpha: alpha)
    }

    // MARK: Amber dot

    static let dotLight = (red: 0xE0, green: 0xA1, blue: 0x00)
    static let dotDark = (red: 0xF2, green: 0xB8, blue: 0x3A)

    /// The dot on `surface` (the page, a card, a sidebar row; the theme's page by default): the
    /// approved amber, darkened on a light surface (lightened on a dark one) with its hue kept,
    /// just until it reaches 3:1.
    public static func dot(for theme: Theme, on surface: PlatformColor? = nil) -> PlatformColor {
        let ground = surface ?? theme.backgroundColor
        let dark = Theme.relativeLuminance(ground) < 0.18
        let rgb = dark ? dotDark : dotLight
        let base = (red: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255)
        // Scale toward black (light ground) or toward white (dark ground): the hue stays.
        var step: CGFloat = 0
        var color = PlatformColor.lineformSRGB(red: base.red, green: base.green, blue: base.blue, alpha: 1)
        while Theme.contrastRatio(color, ground) < nonTextMinimumRatio, step < 1 {
            step += 0.01
            if dark {
                color = .lineformSRGB(red: base.red + (1 - base.red) * step, green: base.green + (1 - base.green) * step,
                                      blue: base.blue + (1 - base.blue) * step, alpha: 1)
            } else {
                color = .lineformSRGB(red: base.red * (1 - step), green: base.green * (1 - step),
                                      blue: base.blue * (1 - step), alpha: 1)
            }
        }
        return color
    }

    // MARK: AI suggestions and AI text

    static let aiUnderlineLight = (red: 0x9B, green: 0x4D, blue: 0xFF)
    static let aiUnderlineDark = (red: 0xC6, green: 0x9B, blue: 0xFF)

    /// The underline of an AI suggestion under review: the approved purple, at least 3:1 on the
    /// page (`Theme.readableInk`).
    public static func aiUnderline(for theme: Theme) -> PlatformColor {
        let rgb = theme.usesDarkChrome ? aiUnderlineDark : aiUnderlineLight
        return theme.readableInk(
            .lineformSRGB(red: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255,
                          blue: CGFloat(rgb.blue) / 255, alpha: 1),
            minimumRatio: nonTextMinimumRatio
        )
    }

    /// Words accepted from an AI suggestion: the theme's secondary ink, AA, darker under
    /// Increase Contrast.
    public static func aiText(for theme: Theme) -> PlatformColor {
        theme.secondaryInk()
    }
}

extension ChangeMarkPalette {
    /// The part of `range` the AI underline runs under: without the white space at either end, so
    /// "( revised)" underlines "revised", not the space before it (owner, 2026-11-28).
    public static func underlineRange(_ range: NSRange, in text: NSString) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        guard start >= 0, end <= text.length else { return range }
        let blank = CharacterSet.whitespacesAndNewlines
        func isBlank(_ index: Int) -> Bool {
            guard let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
            return blank.contains(scalar)
        }
        while start < end, isBlank(start) { start += 1 }
        while end > start, isBlank(end - 1) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }
}

