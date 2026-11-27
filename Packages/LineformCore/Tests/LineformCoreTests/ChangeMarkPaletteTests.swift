import XCTest
@testable import LineformCore

/// Thresholds that protect people (change-marks spec §13): body ink stays AA on the orange in
/// every theme and page tint, at both strengths; AI ink is AA; the purple underline and the dot
/// keep 3:1 against what they sit on.
final class ChangeMarkPaletteTests: XCTestCase {
    private var themes: [Theme] {
        Theme.builtIn.flatMap { theme in PageTint.allCases.map { $0.applied(to: theme) } }
    }

    func testBodyInkStaysAAOnTheOrange() throws {
        for theme in themes {
            for increased in [false, true] {
                let fill = try XCTUnwrap(ChangeMarkPalette.orangeFill(for: theme, increasedContrast: increased).lineformSRGBComponents)
                let page = theme.backgroundColor.lineformSRGBComponentsOrOwn
                func mix(_ p: CGFloat, _ f: CGFloat) -> CGFloat { p + (f - p) * fill.alpha }
                let ground = PlatformColor.lineformSRGB(red: mix(page.red, fill.red), green: mix(page.green, fill.green),
                                                        blue: mix(page.blue, fill.blue), alpha: 1)
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(theme.textColor, ground), 4.5, "\(theme.name) \(increased)")
            }
        }
    }

    func testAIInkIsAA() {
        for theme in themes {
            XCTAssertGreaterThanOrEqual(Theme.contrastRatio(ChangeMarkPalette.aiText(for: theme), theme.backgroundColor), 4.5, theme.name)
        }
    }

    func testUnderlineAndDotKeepThreeToOne() {
        let cards = [PlatformColor.lineformSRGB(red: 1, green: 1, blue: 1, alpha: 1),
                     PlatformColor.lineformSRGB(red: 0x3E / 255, green: 0x3E / 255, blue: 0x3E / 255, alpha: 1),
                     PlatformColor.lineformSRGB(red: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255, alpha: 1)]
        for theme in themes {
            XCTAssertGreaterThanOrEqual(Theme.contrastRatio(ChangeMarkPalette.aiUnderline(for: theme), theme.backgroundColor), 3, theme.name)
            XCTAssertGreaterThanOrEqual(Theme.contrastRatio(ChangeMarkPalette.dot(for: theme), theme.backgroundColor), 3, theme.name)
            for card in cards {
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(ChangeMarkPalette.dot(for: theme, on: card), card), 3, theme.name)
            }
        }
    }
}
