import AppKit
import XCTest
@testable import Lineform
@testable import LineformCore

final class ThemeTests: XCTestCase {
    func testBuiltInThemesHaveDistinctForegroundAndBackgroundColors() {
        for theme in Theme.builtIn {
            XCTAssertNotEqual(theme.textColor, theme.backgroundColor, theme.name)
        }
    }

    /// Body text is the entire product, and it is the ONE pairing that was only ever asserted to
    /// be "not equal" — code tokens, diagram ink, and the Info tab all had a real ratio gate while
    /// the prose the reader actually looks at did not. A theme is a colour choice made by eye, and
    /// eyes are exactly what this check exists to not rely on.
    ///
    /// WCAG AA for body text is 4.5:1; the themes are deliberately soft (grey-on-charcoal rather
    /// than white-on-black) so this pins the floor, not the aesthetic.
    func testEveryThemeMeetsAAForBodyText() {
        for theme in Theme.builtIn {
            let ratio = Self.contrastRatio(theme.textColor, theme.backgroundColor)
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(theme.name) body text is \(ratio):1")
        }
    }

    /// The caret is a 1–3pt sliver, which makes it the easiest colour in the app to lose against
    /// the page — and losing it means not knowing where typing will land.
    func testEveryThemeCaretStaysVisible() {
        for theme in Theme.builtIn {
            let ratio = Self.contrastRatio(theme.caretColor, theme.backgroundColor)
            XCTAssertGreaterThanOrEqual(ratio, 3.0, "\(theme.name) caret is \(ratio):1")
        }
    }

    /// The accessibility high-contrast profile must be a real improvement on every theme it can be
    /// turned on over, not just a different palette.
    func testHighContrastBeatsEveryThemeItReplaces() {
        for id in ThemeID.allCases {
            var profile = ReadingProfile.original
            profile.themeID = id
            profile.highContrastEnabled = true
            let high = Theme.theme(for: profile)
            let ratio = Self.contrastRatio(high.textColor, high.backgroundColor)
            XCTAssertGreaterThanOrEqual(ratio, 7.0, "high contrast over \(id) is \(ratio):1")
        }
    }

    func testReaderThemesStaySmallAndAppleBooksStyle() {
        XCTAssertEqual(Theme.builtIn.map(\.id), [.system, .paper, .calm, .quiet, .night])
        XCTAssertEqual(Theme.builtIn.map(\.name), ["Original", "Paper", "Calm", "Quiet", "Night"])
    }

    func testReaderThemesUseRequestedBackgroundAndSoftTextColors() throws {
        assertSameRGB(Theme.system.backgroundColor, LineformColors.originalBackground)
        assertSameRGB(Theme.paper.backgroundColor, LineformColors.paperBackground)
        assertSameRGB(Theme.calm.backgroundColor, LineformColors.calmBackground)
        assertSameRGB(Theme.system.textColor, LineformColors.primaryText)
        assertSameRGB(Theme.paper.textColor, LineformColors.primaryText)
        assertSameRGB(Theme.calm.textColor, LineformColors.primaryText)
    }

    func testOriginalThemeStaysLightWhenPreviewedFromDarkChrome() throws {
        let darkAppearance = try XCTUnwrap(NSAppearance(named: .darkAqua))
        var resolvedBackground: NSColor?
        var resolvedText: NSColor?

        darkAppearance.performAsCurrentDrawingAppearance {
            resolvedBackground = Theme.system.backgroundColor.usingColorSpace(.sRGB)
            resolvedText = Theme.system.textColor.usingColorSpace(.sRGB)
        }

        assertSameRGB(try XCTUnwrap(resolvedBackground), LineformColors.originalBackground)
        assertSameRGB(try XCTUnwrap(resolvedText), LineformColors.primaryText)
    }

    func testQuietThemeUsesReadableCharcoalBackgroundNotBlack() {
        let quiet = Theme.quiet.backgroundColor.usingColorSpace(.deviceRGB)

        XCTAssertNotNil(quiet)
        XCTAssertGreaterThan(quiet?.redComponent ?? 0, 0.12)
        XCTAssertLessThan(quiet?.redComponent ?? 1, 0.30)
    }

    func testDarkThemesRequestDarkWindowChrome() {
        XCTAssertFalse(Theme.theme(for: .system).usesDarkChrome)
        XCTAssertFalse(Theme.theme(for: .paper).usesDarkChrome)
        XCTAssertFalse(Theme.theme(for: .calm).usesDarkChrome)
        XCTAssertTrue(Theme.theme(for: .quiet).usesDarkChrome)
        XCTAssertTrue(Theme.theme(for: .night).usesDarkChrome)
    }

    /// The selection is the highlighter stroke drawn behind the text; AppKit's own fill is clear
    /// in every theme, so it never paints over the stroke.
    @MainActor
    func testEditorSelectionFillIsClearBehindTheHighlighter() throws {
        for dark in [false, true] {
            let fill = try XCTUnwrap(
                LineformTextView.selectedTextAttributes(usesDarkChrome: dark)[.backgroundColor] as? NSColor
            )
            XCTAssertEqual(fill.alphaComponent, 0, accuracy: 0.001)
        }
    }

    func testCodeAccentBlueMaintainsTextContrastAcrossReaderThemes() {
        for theme in Theme.builtIn {
            let contrast = Self.contrastRatio(
                MarkdownSyntaxHighlighter.inlineCodeColor(for: theme),
                theme.backgroundColor
            )

            XCTAssertGreaterThanOrEqual(contrast, 4.5, theme.name)
        }
    }

    @MainActor
    func testMarkdownMarkersMaintainTextContrastWhenLegacyNoiseSettingIsEnabled() throws {
        for preset in ReadingPreset.builtIn {
            let textView = LineformTextView()
            textView.string = "# Title"
            var profile = preset.profile
            profile.reduceMarkdownNoise = true
            textView.applyTypography(profile)

            let theme = Theme.theme(for: profile)
            let markerColor = try XCTUnwrap(textView.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            let renderedMarkerColor = Self.color(markerColor, compositedOver: theme.backgroundColor)
            let contrast = Self.contrastRatio(renderedMarkerColor, theme.backgroundColor)

            XCTAssertGreaterThanOrEqual(contrast, 4.5, preset.profile.name)
        }
    }

    func testThemeIDsOnlyRepresentNormalReaderThemes() {
        XCTAssertEqual(ThemeID.allCases, [.system, .paper, .calm, .quiet, .night])
    }

    /// Full-contrast text (`highContrastEnabled`, Low vision): pure ink on the page as it is —
    /// black on a light page, white on a dark one; the page keeps its colour.
    func testHighContrastProfileDrawsPureInkOnItsOwnPage() {
        for themeID in ThemeID.allCases {
            var profile = ReadingProfile.original
            profile.themeID = themeID
            profile.highContrastEnabled = true
            let theme = Theme.theme(for: profile)
            let page = Theme.theme(for: themeID).backgroundColor

            XCTAssertEqual(theme.backgroundColor, page, "\(themeID)")
            let pure: NSColor = theme.usesDarkChrome ? .white : .black
            XCTAssertEqual(Theme.contrastRatio(theme.textColor, pure), 1, accuracy: 0.01, "\(themeID)")
            XCTAssertGreaterThanOrEqual(Theme.contrastRatio(theme.textColor, page),
                                        Theme.contrastRatio(Theme.theme(for: themeID).textColor, page), "\(themeID)")
        }
    }

    /// Every tint is a page-and-ink pair at AA or better, and every reader ink made by
    /// `readableInk` on every preset under every tint stays AA.
    func testEveryPageTintPairAndReaderInkMeetsAA() {
        for tint in PageTint.allCases {
            for preset in ReadingPreset.builtIn {
                var profile = preset.profile
                profile.pageTint = tint
                let theme = Theme.theme(for: profile)
                let page = theme.backgroundColor
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(theme.textColor, page), 4.5, "\(tint) on \(preset.profile.name)")
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(theme.readableInk(.linkColor), page), 4.5, "link, \(tint)")
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(theme.secondaryInk(), page), 4.5, "secondary, \(tint)")
            }
        }
    }

    /// Increase Contrast darkens grey text and hairlines, never the page or the body ink, and
    /// text stays AA either way.
    func testIncreaseContrastDarkensGreysAndKeepsThePage() {
        for themeID in ThemeID.allCases {
            for tint in PageTint.allCases {
                var profile = ReadingProfile.original
                profile.themeID = themeID
                profile.pageTint = tint
                let plain = Theme.theme(for: profile.displayProfile(automaticDarkMode: false, systemIsDark: false))
                let increased = Theme.theme(for: profile.displayProfile(automaticDarkMode: false, systemIsDark: false, increaseContrast: true))
                let page = plain.backgroundColor
                let label = "\(themeID) / \(tint)"

                XCTAssertEqual(increased.backgroundColor, page, label)
                XCTAssertEqual(increased.textColor, plain.textColor, label)
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(increased.secondaryInk(), page),
                                            Theme.contrastRatio(plain.secondaryInk(), page) - 0.001, label)
                XCTAssertGreaterThanOrEqual(Theme.contrastRatio(increased.secondaryInk(), page), 4.5, label)
                let flatPlain = plain.readableInk(plain.hairline(alpha: 0.22), minimumRatio: 1)
                let flatIncreased = increased.readableInk(increased.hairline(alpha: 0.22), minimumRatio: 1)
                XCTAssertGreaterThan(Theme.contrastRatio(flatIncreased, page), Theme.contrastRatio(flatPlain, page), label)
            }
        }
    }

    private func assertSameRGB(_ first: NSColor, _ second: NSColor, file: StaticString = #filePath, line: UInt = #line) {
        let firstRGB = first.usingColorSpace(.sRGB)
        let secondRGB = second.usingColorSpace(.sRGB)
        XCTAssertEqual(firstRGB?.redComponent ?? -1, secondRGB?.redComponent ?? -2, accuracy: 0.005, file: file, line: line)
        XCTAssertEqual(firstRGB?.greenComponent ?? -1, secondRGB?.greenComponent ?? -2, accuracy: 0.005, file: file, line: line)
        XCTAssertEqual(firstRGB?.blueComponent ?? -1, secondRGB?.blueComponent ?? -2, accuracy: 0.005, file: file, line: line)
    }

    private static func contrastRatio(_ first: NSColor, _ second: NSColor) -> CGFloat {
        let firstLuminance = relativeLuminance(first)
        let secondLuminance = relativeLuminance(second)
        return (max(firstLuminance, secondLuminance) + 0.05) / (min(firstLuminance, secondLuminance) + 0.05)
    }

    private static func relativeLuminance(_ color: NSColor) -> CGFloat {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        return 0.2126 * linearized(rgb.redComponent)
            + 0.7152 * linearized(rgb.greenComponent)
            + 0.0722 * linearized(rgb.blueComponent)
    }

    private static func linearized(_ component: CGFloat) -> CGFloat {
        component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }

    private static func color(_ foreground: NSColor, compositedOver background: NSColor) -> NSColor {
        let fg = foreground.usingColorSpace(.sRGB) ?? foreground
        let bg = background.usingColorSpace(.sRGB) ?? background
        let alpha = fg.alphaComponent

        return NSColor(
            srgbRed: fg.redComponent * alpha + bg.redComponent * (1 - alpha),
            green: fg.greenComponent * alpha + bg.greenComponent * (1 - alpha),
            blue: fg.blueComponent * alpha + bg.blueComponent * (1 - alpha),
            alpha: 1
        )
    }

    /// Link/image ink and the diagram fallback caption were the two reader inks never put under the
    /// contrast gate — the first because it was the only ink not derived from the theme, the second
    /// because a flat 0.6 alpha reads as a style choice rather than a contrast decision.
    func testEveryReaderInkMeetsAAOnEveryTheme() {
        for theme in Theme.builtIn {
            let link = theme.readableInk(NSColor.linkColor)
            XCTAssertGreaterThanOrEqual(
                Theme.contrastRatio(link, theme.backgroundColor), 4.5,
                "link ink on \(theme.name)"
            )

            let caption = theme.readableInk(theme.textColor.withAlphaComponent(0.6))
            XCTAssertGreaterThanOrEqual(
                Theme.contrastRatio(caption, theme.backgroundColor), 4.5,
                "diagram/math fallback caption on \(theme.name)"
            )
        }
    }

    /// The contrast math now lives in `Theme` so production and tests share one definition.
    func testThemeContrastRatioMatchesTheKnownWCAGEndpoints() {
        XCTAssertEqual(Theme.contrastRatio(.white, .black), 21, accuracy: 0.01)
        XCTAssertEqual(Theme.contrastRatio(.white, .white), 1, accuracy: 0.01)
    }

    // MARK: - Automatic Dark Mode

    /// Every light preset keeps its own font and layout and only trades its page/ink for Quiet's.
    func testAutomaticDarkModeSwapsOnlyTheThemeOfLightPresets() {
        for preset in ReadingPreset.builtIn where preset.profile.themeID != .quiet && !preset.profile.highContrastEnabled {
            let stored = preset.profile
            let shown = stored.displayProfile(automaticDarkMode: true, systemIsDark: true)
            XCTAssertEqual(shown.themeID, .quiet, preset.profile.name)
            var expected = stored
            expected.themeID = .quiet
            XCTAssertEqual(shown, expected, "only the theme may change for \(preset.profile.name)")
            XCTAssertEqual(Theme.theme(for: shown).backgroundColor, Theme.quiet.backgroundColor)
            XCTAssertEqual(Theme.theme(for: shown).textColor, Theme.quiet.textColor)
        }
    }

    func testAutomaticDarkModeLeavesProfileAloneInLightModeOrWhenOff() {
        let code = ReadingPreset.code.profile
        XCTAssertEqual(code.displayProfile(automaticDarkMode: true, systemIsDark: false), code)
        XCTAssertEqual(code.displayProfile(automaticDarkMode: false, systemIsDark: true), code)
    }

    func testAutomaticDarkModeKeepsAlreadyDarkThemes() {
        var night = ReadingProfile.original
        night.themeID = .night
        XCTAssertEqual(night.displayProfile(automaticDarkMode: true, systemIsDark: true).themeID, .night)
        night.themeID = .quiet
        XCTAssertEqual(night.displayProfile(automaticDarkMode: true, systemIsDark: true), night)
    }

    /// Full-contrast text under Automatic Dark Mode: Quiet's page with pure white ink.
    func testAutomaticDarkModeKeepsFullContrastInkOnQuiet() {
        var stored = ReadingProfile.original
        stored.highContrastEnabled = true
        let theme = Theme.theme(for: stored.displayProfile(automaticDarkMode: true, systemIsDark: true))
        XCTAssertEqual(theme.backgroundColor, Theme.quiet.backgroundColor)
        XCTAssertEqual(Theme.contrastRatio(theme.textColor, .white), 1, accuracy: 0.01)
    }

    /// Tints follow the drawn page: a light tint displays as Quiet when the system is dark, a
    /// Quiet or Night tint is left alone, and the stored profile is never changed.
    func testAutomaticDarkModeFollowsTheTintedPage() {
        for tint in PageTint.allCases {
            var stored = ReadingProfile.original
            stored.pageTint = tint
            let shown = stored.displayProfile(automaticDarkMode: true, systemIsDark: true)
            let theme = Theme.theme(for: shown)
            if tint.isDark {
                XCTAssertEqual(shown, stored, "\(tint)")
            } else {
                XCTAssertEqual(theme.backgroundColor, Theme.quiet.backgroundColor, "\(tint)")
                XCTAssertEqual(theme.textColor, Theme.quiet.textColor, "\(tint)")
            }
            XCTAssertEqual(stored.pageTint, tint)
        }
    }
}
