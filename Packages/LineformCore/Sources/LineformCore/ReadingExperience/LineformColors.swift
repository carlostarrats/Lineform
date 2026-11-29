import CoreGraphics

public enum LineformColors {
    public static let primaryText = color(hex: 0x1F1F1F)
    public static let originalBackground = color(hex: 0xFFFFFF)
    public static let paperBackground = color(hex: 0xF6F3ED)
    public static let calmBackground = color(hex: 0xF2F4F5)
    /// The Black page tint (`PageTint.night`): pure black, drawn with Quiet's ink.
    public static let blackPage = color(hex: 0x000000)

    /// How much stronger a translucent wash is on the Black page. A wash is a share of the ink over
    /// the page, and the same share that reads on Quiet's grey all but vanishes on pure black
    /// (owner, 2026-11-28: History's passages, the selected passage and the version bar could not
    /// be seen). Only the Black page is boosted; every other page keeps its strengths.
    public static let blackPageWashBoost: CGFloat = 2
    /// The selection's boost: smaller, since its blue already carries colour.
    public static let blackPageSelectionBoost: CGFloat = 1.5

    /// Whether `page` is the Black page (or as near black as makes no difference).
    public static func isBlackPage(_ page: PlatformColor) -> Bool {
        let rgb = page.lineformSRGBComponentsOrOwn
        return max(rgb.red, rgb.green, rgb.blue) < 0.06
    }

    /// A wash's alpha over `page`: unchanged, except boosted on the Black page.
    public static func washAlpha(_ alpha: CGFloat, over page: PlatformColor, boost: CGFloat = blackPageWashBoost) -> CGFloat {
        isBlackPage(page) ? min(1, alpha * boost) : alpha
    }
    public static let inspectorLightBackground = color(hex: 0xFDFDFD)
    public static let darkControlBackground = color(hex: 0x1A1A1A)

    private static func color(hex: Int) -> PlatformColor {
        PlatformColor.lineformSRGB(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
