import XCTest
@testable import LineformCore

final class ReadingProfileTests: XCTestCase {
    func testOriginalPresetUsesReadableDefaults() {
        let profile = ReadingProfile.original

        XCTAssertEqual(profile.name, "Original")
        XCTAssertGreaterThanOrEqual(profile.fontSize, 16)
        XCTAssertGreaterThan(profile.lineHeightMultiple, 1)
        XCTAssertEqual(profile.columnWidth, PageDefaults.columnWidth)
    }

    func testReadingProfileCodableRoundTripPreservesValues() throws {
        let profile = ReadingProfile.original
        let encoded = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(ReadingProfile.self, from: encoded)

        XCTAssertEqual(decoded, profile)
    }

    func testLegacyLowLightThemeDecodesAsNight() throws {
        let json = """
        {
          "id": "1C7B19CC-A1ED-4828-8F77-94B6769F7260",
          "name": "Legacy Low Light",
          "fontID": "sfPro",
          "themeID": "lowLight",
          "fontSize": 18,
          "lineHeightMultiple": 1.45,
          "paragraphSpacing": 10,
          "letterSpacing": 0,
          "columnWidth": 680,
          "marginWidth": 52,
          "insertionPointWidth": 2,
          "focusMode": "off",
          "typewriterModeEnabled": false,
          "readingRulerEnabled": false,
          "reduceMarkdownNoise": true,
          "highContrastEnabled": false,
          "reduceMotionEnabled": false,
          "adaptiveReadabilityEnabled": false
        }
        """

        let profile = try JSONDecoder().decode(ReadingProfile.self, from: Data(json.utf8))

        XCTAssertEqual(profile.themeID, .night)
        XCTAssertEqual(profile.name, "Legacy Low Light")
        XCTAssertEqual(profile.fontSize, 18)
    }

    func testLegacyAccessibilityThemeDecodesAsOriginalTheme() throws {
        let json = """
        {
          "id": "3BE5704B-B4DC-468B-A1B1-28031C046946",
          "name": "Legacy Dyslexia",
          "fontID": "openDyslexic",
          "themeID": "dyslexia",
          "fontSize": 19,
          "lineHeightMultiple": 1.6,
          "paragraphSpacing": 14,
          "letterSpacing": 0.25,
          "columnWidth": 740,
          "marginWidth": 64,
          "insertionPointWidth": 2,
          "focusMode": "currentLine",
          "typewriterModeEnabled": false,
          "readingRulerEnabled": true,
          "reduceMarkdownNoise": true,
          "highContrastEnabled": false,
          "reduceMotionEnabled": true,
          "adaptiveReadabilityEnabled": false
        }
        """

        let profile = try JSONDecoder().decode(ReadingProfile.self, from: Data(json.utf8))

        XCTAssertEqual(profile.themeID, .system)
        XCTAssertEqual(profile.fontID, .openDyslexic)
        XCTAssertTrue(profile.readingRulerEnabled)
    }

    // MARK: - Page tint, Line focus, word highlight (2026-11 round)

    /// A profile saved before this round (no tint, Line focus or word-highlight keys) decodes
    /// with the theme's own page, Line focus off and the highlight on (its default since
    /// 2026-11-28).
    func testProfileSavedBeforeTintsDecodesWithDefaults() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ReadingProfile.original)) as? [String: Any])
        object["pageTint"] = nil
        object["lineFocus"] = nil
        object["wordHighlightEnabled"] = nil
        let decoded = try JSONDecoder().decode(ReadingProfile.self, from: JSONSerialization.data(withJSONObject: object))

        XCTAssertEqual(decoded.pageTint, .themeOwn)
        XCTAssertEqual(decoded.lineFocus, .off)
        XCTAssertTrue(decoded.wordHighlightEnabled)
        XCTAssertEqual(decoded, ReadingProfile.original)
    }

    /// An unknown tint or Line focus (a newer build, then a downgrade) decodes as the default,
    /// never as a failed profile; a saved Atkinson choice still decodes.
    func testUnknownTintAndLineFocusDecodeAsDefaults() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(ReadingProfile.original)) as? [String: Any])
        object["pageTint"] = "lavender"
        object["lineFocus"] = 7
        object["fontID"] = "atkinsonHyperlegible"
        let decoded = try JSONDecoder().decode(ReadingProfile.self, from: JSONSerialization.data(withJSONObject: object))

        XCTAssertEqual(decoded.pageTint, .themeOwn)
        XCTAssertEqual(decoded.lineFocus, .off)
        XCTAssertEqual(decoded.fontID, .atkinsonHyperlegible)
    }

    func testTintAndLineFocusRoundTrip() throws {
        var profile = ReadingProfile.original
        profile.pageTint = .night
        profile.lineFocus = .three
        profile.wordHighlightEnabled = false
        let decoded = try JSONDecoder().decode(ReadingProfile.self, from: JSONEncoder().encode(profile))

        XCTAssertEqual(decoded, profile)
    }

    /// Increase Contrast is display only: never written with the profile.
    func testIncreaseContrastIsNeverPersisted() throws {
        let shown = ReadingProfile.original.displayProfile(automaticDarkMode: false, systemIsDark: false, increaseContrast: true)
        XCTAssertTrue(shown.increasesContrast)
        let decoded = try JSONDecoder().decode(ReadingProfile.self, from: JSONEncoder().encode(shown))
        XCTAssertFalse(decoded.increasesContrast)
        XCTAssertTrue(IncreaseContrast.isEffective(setting: false, system: true))
        XCTAssertFalse(IncreaseContrast.isEffective(setting: false, system: false))
        XCTAssertFalse(LineformSettingKeys.Defaults.increaseContrast)
    }

    /// Choosing the theme's own page again stores nothing, so the preset still matches.
    func testClearingATintMatchesThePresetAgain() {
        var profile = ReadingPreset.paper.profile
        profile.pageTint = .paper
        XCTAssertNil(ReadingPreset.matchingPresetID(for: profile))
        profile.pageTint = .themeOwn
        XCTAssertEqual(ReadingPreset.matchingPresetID(for: profile), ReadingPreset.paper.id)
    }
}
