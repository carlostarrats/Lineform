import CoreGraphics

public enum LineformColors {
    public static let primaryText = color(hex: 0x1F1F1F)
    public static let originalBackground = color(hex: 0xFFFFFF)
    public static let paperBackground = color(hex: 0xF6F3ED)
    public static let calmBackground = color(hex: 0xF2F4F5)
    /// The five light page tints (`PageTint`), each drawn with `primaryText`. Quiet and Night are
    /// the themes' own pages.
    public static let creamTint = color(hex: 0xF7F1E1)
    public static let blueTint = color(hex: 0xE6EEF6)
    public static let peachTint = color(hex: 0xF8E8DE)
    public static let mintTint = color(hex: 0xE5F1EA)
    public static let greyTint = color(hex: 0xECECEC)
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
