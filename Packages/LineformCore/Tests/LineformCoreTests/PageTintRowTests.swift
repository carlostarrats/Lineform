import XCTest
@testable import LineformCore

/// The tint row is the themes' own colours plus black, in one fixed order; a theme only moves the
/// selection (owner TestFlight review, 2026-11-28).
final class PageTintRowTests: XCTestCase {
    func testRowIsFixedThemeColoursPlusBlack() {
        XCTAssertEqual(PageTint.row, [.original, .paper, .calm, .quiet, .night])
        XCTAssertEqual(PageTint.original.page, Theme.system.backgroundColor)
        XCTAssertEqual(PageTint.paper.page, Theme.paper.backgroundColor)
        XCTAssertEqual(PageTint.calm.page, Theme.calm.backgroundColor)
        XCTAssertEqual(PageTint.quiet.page, Theme.quiet.backgroundColor)
        XCTAssertEqual(PageTint.night.page, LineformColors.blackPage)
        // The swatches never depend on the theme.
        for theme in Theme.builtIn {
            for tint in PageTint.row {
                XCTAssertEqual(tint.swatch(for: theme), tint.page)
            }
        }
    }

    func testThemeSelectsItsOwnColour() {
        for (themeID, tint) in [(ThemeID.system, PageTint.original), (.paper, .paper), (.calm, .calm), (.quiet, .quiet), (.night, .night)] {
            var profile = ReadingProfile.original
            profile.themeID = themeID
            XCTAssertEqual(profile.shownPageTint, tint)
            // Choosing the theme's own colour stores no tint.
            profile.choosePageTint(tint)
            XCTAssertEqual(profile.pageTint, .themeOwn)
        }
    }

    func testTintCarriesItsChromeHue() {
        var profile = ReadingProfile.original
        profile.themeID = .system
        profile.choosePageTint(.paper)
        XCTAssertEqual(Theme.theme(for: profile).chromeTintID, .paper)
        profile.choosePageTint(.night)
        let black = Theme.theme(for: profile)
        XCTAssertTrue(black.usesDarkChrome)
        XCTAssertEqual(black.textColor, Theme.quiet.textColor)
    }

    func testOldTintsDecodeToNearestColour() throws {
        func decode(_ raw: String) throws -> PageTint {
            try JSONDecoder().decode(PageTint.self, from: Data("\"\(raw)\"".utf8))
        }
        XCTAssertEqual(try decode("cream"), .paper)
        XCTAssertEqual(try decode("mint"), .calm)
        XCTAssertEqual(try decode("blue"), .themeOwn)
        XCTAssertEqual(try decode("peach"), .themeOwn)
        XCTAssertEqual(try decode("grey"), .themeOwn)
        XCTAssertEqual(try decode("night"), .night)
    }
}
