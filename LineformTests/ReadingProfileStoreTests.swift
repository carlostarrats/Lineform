import XCTest
@testable import Lineform
@testable import LineformCore

@MainActor
final class ReadingProfileStoreTests: XCTestCase {
    func testPersistsActiveProfileAcrossStoreInstances() {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreTests")

        let store = ReadingProfileStore(defaults: defaults)
        store.apply(ReadingPreset.paper.profile)

        let restored = ReadingProfileStore(defaults: defaults)

        XCTAssertEqual(restored.activeProfile, ReadingPreset.paper.profile)
    }

    func testFallsBackToOriginalWhenNoProfileIsPersisted() {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreEmptyTests")

        let store = ReadingProfileStore(defaults: defaults)

        XCTAssertEqual(store.activeProfile, .original)
    }

    func testMigratesLegacyOriginalProfileToCurrentDefaultWidth() throws {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreLegacyOriginalTests")
        var legacyOriginal = ReadingProfile.original
        legacyOriginal.columnWidth = 680
        defaults.set(try JSONEncoder().encode(legacyOriginal), forKey: "Lineform.activeReadingProfile")

        let store = ReadingProfileStore(defaults: defaults)

        XCTAssertEqual(store.activeProfile.columnWidth, ReadingProfile.original.columnWidth)
    }

    func testEditsSurviveSwitchingPresetsAndBack() {
        let store = ReadingProfileStore(defaults: TestDefaults.makeSuite("LineformPresetEditsSurvive"))
        store.applyPreset(.original)
        store.update { $0.fontSize = 22 }

        store.applyPreset(.quiet)
        store.applyPreset(.original)

        XCTAssertEqual(store.activeProfile.fontSize, 22)
        XCTAssertEqual(store.activePresetID, ReadingPreset.original.id)
    }

    func testResetRestoresOnlyTheCurrentPreset() {
        let store = ReadingProfileStore(defaults: TestDefaults.makeSuite("LineformPresetResetCurrent"))
        store.applyPreset(.original)
        store.update { $0.fontSize = 22 }
        store.applyPreset(.quiet)
        store.update { $0.fontSize = 30 }

        store.resetCurrentPreset()

        XCTAssertEqual(store.activeProfile, ReadingPreset.quiet.profile)
        store.applyPreset(.original)
        XCTAssertEqual(store.activeProfile.fontSize, 22)
        store.applyPreset(.quiet)
        XCTAssertEqual(store.activeProfile, ReadingPreset.quiet.profile)
    }

    func testOverridesPersistAcrossStores() {
        let defaults = TestDefaults.makeSuite("LineformPresetOverridesPersist")
        let store = ReadingProfileStore(defaults: defaults)
        store.applyPreset(.paper)
        store.update { $0.fontSize = 25 }
        store.applyPreset(.quiet)

        let restored = ReadingProfileStore(defaults: defaults)

        XCTAssertEqual(restored.activePresetID, ReadingPreset.quiet.id)
        restored.applyPreset(.paper)
        XCTAssertEqual(restored.activeProfile.fontSize, 25)
    }

    func testLegacyProfileMigratesIntoMatchingPresetSlot() throws {
        let defaults = TestDefaults.makeSuite("LineformPresetLegacyMigration")
        var legacy = ReadingProfile.original
        legacy.fontSize = 22
        defaults.set(try JSONEncoder().encode(legacy), forKey: "Lineform.activeReadingProfile")

        let store = ReadingProfileStore(defaults: defaults)

        XCTAssertEqual(store.activePresetID, ReadingPreset.original.id)
        XCTAssertEqual(store.activeProfile.fontSize, 22)
        store.applyPreset(.quiet)
        store.applyPreset(.original)
        XCTAssertEqual(store.activeProfile.fontSize, 22)
    }

    func testResetRestoresDefaultNormalReadingProfile() {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreResetTests")
        let store = ReadingProfileStore(defaults: defaults)
        store.apply(ReadingPreset.dyslexia.profile)

        store.resetToDefault()

        XCTAssertEqual(store.activeProfile, .original)
    }

    func testApplyingReadingPresetUsesPresetTheme() {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStorePresetThemeTests")
        let store = ReadingProfileStore(defaults: defaults)
        store.update { $0.applyTheme(.night) }

        store.applyPreset(ReadingPreset.calm)

        XCTAssertEqual(store.activeProfile.themeID, .calm)
        XCTAssertEqual(store.activeProfile.fontID, .atkinsonHyperlegible)
        XCTAssertFalse(store.activeProfile.readingRulerEnabled)
    }

    func testCustomizedPresetDoesNotContinueToMatchBuiltInPresetSelection() {
        var profile = ReadingPreset.paper.profile
        XCTAssertEqual(ReadingPreset.matchingPresetID(for: profile), ReadingPreset.paper.profile.id)

        profile.fontSize += 1

        XCTAssertNil(ReadingPreset.matchingPresetID(for: profile))
    }

    func testReadingExperienceInspectorKeepsOnlyDirectVisibleControls() {
        let labels = ReadingExperienceInspector.visibleControlLabels

        XCTAssertTrue(labels.contains("Themes"))
        XCTAssertTrue(labels.contains("Font"))
        XCTAssertTrue(labels.contains("Block Spacing"))
        XCTAssertFalse(labels.contains("(Read / Preview)"), "Block Spacing works in Write too (2.0.1)")
        XCTAssertTrue(labels.contains("Column Width"))
        XCTAssertTrue(labels.contains("Reading Ruler"))
        XCTAssertTrue(labels.contains(ReadingExperienceInspector.readingRulerDescription))
        XCTAssertTrue(labels.contains("Typewriter Mode"))
        XCTAssertTrue(labels.contains(ReadingExperienceInspector.typewriterModeDescription))

        XCTAssertFalse(labels.contains("Paragraph Spacing"))
        XCTAssertFalse(labels.contains("Block Spacing (Read/Preview)"))
        XCTAssertFalse(labels.contains("Reduce Markdown Noise"))
        XCTAssertFalse(labels.contains("Reading Aids"))
        XCTAssertFalse(labels.contains("Appearance"))
        XCTAssertFalse(labels.contains("Theme"))
        XCTAssertFalse(labels.contains("Focus"))
        XCTAssertFalse(labels.contains("Focus Highlight"))
        XCTAssertFalse(labels.contains("Reading Preset"))
        XCTAssertFalse(labels.contains("Margins"))
        XCTAssertFalse(labels.contains("Caret Width"))
        XCTAssertFalse(labels.contains("Reduce Motion"))
    }

    func testReadingExperiencePresetGridUsesThreeColumns() {
        XCTAssertEqual(ReadingExperienceInspector.presetGridColumnCount, 3)
    }

    func testThemeGridUsesCompactLabelAndDimmedUnselectedCards() {
        XCTAssertEqual(ReadingExperienceInspector.themeTitle, "Themes")
        XCTAssertEqual(ReadingExperienceInspector.themeTitleFontSize, 13)
        XCTAssertEqual(ReadingExperienceInspector.unselectedPresetOpacity, 1)
        XCTAssertEqual(ReadingExperienceInspector.unselectedPresetContentOpacity, 1)
        XCTAssertGreaterThanOrEqual(ReadingExperienceInspector.themeToFontSpacing, 8)
    }

    func testResetButtonIsVisuallySeparatedWithoutDivider() {
        XCTAssertGreaterThanOrEqual(ReadingExperienceInspector.resetTopSpacing, 18)
        XCTAssertFalse(ReadingExperienceInspector.usesResetSeparator)
    }

    func testReadingAidTogglesUseSubtitlesWithoutSectionHeader() {
        XCTAssertFalse(ReadingExperienceInspector.usesReadingAidsSectionLabel)
        XCTAssertTrue(ReadingExperienceInspector.aidToggleCheckboxesAlignTrailing)
        XCTAssertFalse(ReadingExperienceInspector.visibleControlLabels.contains("Reading Aids"))
        XCTAssertFalse(ReadingExperienceInspector.readingRulerDescription.isEmpty)
        XCTAssertFalse(ReadingExperienceInspector.typewriterModeDescription.isEmpty)
    }

    func testReadingExperienceInspectorUsesNativeUIFontOutsideThemePreviews() throws {
        XCTAssertTrue(ReadingExperienceInspector.usesNativeUIFontOutsideThemePreviews)
        XCTAssertFalse(ReadingExperienceInspector.usesMonospacedInspectorValueFont)
        XCTAssertEqual(ReadingExperienceInspector.controlLabelFontSize, ReadingExperienceInspector.sectionLabelFontSize)
        XCTAssertLessThan(ReadingExperienceInspector.controlQualifierFontSize, ReadingExperienceInspector.controlLabelFontSize)
        XCTAssertEqual(ReadingExperienceInspector.valueFontSize, ReadingExperienceInspector.controlLabelFontSize)
    }

    func testReadingExperienceInspectorKeepsNativeControlHoverOnly() {
        XCTAssertTrue(ReadingExperienceInspector.usesNativeControlHoverOnly)
        XCTAssertGreaterThan(ReadingExperienceInspector.presetCardHoverFillOpacity, 0)
        XCTAssertLessThan(ReadingExperienceInspector.presetCardHoverFillOpacity, 0.2)
    }

    func testResetButtonKeepsVisibleButtonHoverFeedback() {
        XCTAssertTrue(ReadingExperienceInspector.resetButtonShowsHoverFeedback)
        XCTAssertGreaterThan(ReadingExperienceInspector.resetButtonHoverFillOpacity, 0)
        XCTAssertLessThan(ReadingExperienceInspector.resetButtonHoverFillOpacity, 0.2)
    }

    func testReadingExperienceInspectorShowsValuesForEverySliderControl() {
        var profile = ReadingProfile.original
        profile.fontSize = 18
        profile.lineHeightMultiple = 1.45
        profile.paragraphSpacing = 12
        profile.letterSpacing = 0.4
        profile.columnWidth = 760

        XCTAssertEqual(ReadingExperienceInspector.valueText(for: \.fontSize, in: profile), "18 pt")
        XCTAssertEqual(ReadingExperienceInspector.valueText(for: \.lineHeightMultiple, in: profile), "1.45")
        XCTAssertEqual(ReadingExperienceInspector.valueText(for: \.paragraphSpacing, in: profile), "12 px")
        XCTAssertEqual(ReadingExperienceInspector.valueText(for: \.letterSpacing, in: profile), "0.4")
        XCTAssertEqual(ReadingExperienceInspector.valueText(for: \.columnWidth, in: profile), "760 px")
    }

    func testReadingExperienceInspectorAllowsExpandedTypeAndLineHeightRanges() {
        XCTAssertEqual(ReadingExperienceInspector.fontSizeRange.lowerBound, 12)
        XCTAssertEqual(ReadingExperienceInspector.fontSizeRange.upperBound, 48)
        XCTAssertEqual(ReadingExperienceInspector.lineHeightRange.lowerBound, 0.5)
        XCTAssertEqual(ReadingExperienceInspector.lineHeightRange.upperBound, 1.8)
    }

    func testReadingExperienceInspectorUsesExplicitThemeSchemeAndBackground() throws {
        XCTAssertEqual(ReadingExperienceInspector.colorScheme(usesDarkChrome: false), .light)
        XCTAssertEqual(ReadingExperienceInspector.colorScheme(usesDarkChrome: true), .dark)

        let lightBackground = try XCTUnwrap(ReadingExperienceInspector.backgroundColor(usesDarkChrome: false).usingColorSpace(.sRGB))
        let darkBackground = try XCTUnwrap(ReadingExperienceInspector.backgroundColor(usesDarkChrome: true).usingColorSpace(.sRGB))

        let expectedLightBackground = try XCTUnwrap(LineformColors.inspectorLightBackground.usingColorSpace(.sRGB))
        XCTAssertEqual(lightBackground.redComponent, expectedLightBackground.redComponent, accuracy: 0.005)
        XCTAssertEqual(lightBackground.greenComponent, expectedLightBackground.greenComponent, accuracy: 0.005)
        XCTAssertEqual(lightBackground.blueComponent, expectedLightBackground.blueComponent, accuracy: 0.005)
        XCTAssertLessThan(darkBackground.redComponent, 0.3)
    }

    func testSelectedThemeStrokeUsesAppearanceSpecificSystemBlue() throws {
        for usesDarkChrome in [false, true] {
            let stroke = try XCTUnwrap(
                ReadingExperienceInspector.selectedThemeStrokeColor(usesDarkChrome: usesDarkChrome)
                    .usingColorSpace(.sRGB)
            )

            var expected = NSColor.systemBlue
            let appearanceName: NSAppearance.Name = usesDarkChrome ? .darkAqua : .aqua
            NSAppearance(named: appearanceName)?.performAsCurrentDrawingAppearance {
                expected = NSColor.systemBlue.usingColorSpace(.sRGB) ?? expected
            }
            let expectedRGB = try XCTUnwrap(expected.usingColorSpace(.sRGB))

            XCTAssertEqual(stroke.redComponent, expectedRGB.redComponent, accuracy: 0.005)
            XCTAssertEqual(stroke.greenComponent, expectedRGB.greenComponent, accuracy: 0.005)
            XCTAssertEqual(stroke.blueComponent, expectedRGB.blueComponent, accuracy: 0.005)
            XCTAssertGreaterThan(stroke.blueComponent, stroke.redComponent)
            XCTAssertGreaterThan(stroke.blueComponent, stroke.greenComponent)
        }
    }

    func testDecimalTextFollowsLocale() {
        XCTAssertEqual(ReadingExperienceInspector.decimalText(1.5, maximumFractionDigits: 1,
                                                              locale: Locale(identifier: "de_DE")), "1,5")
        XCTAssertEqual(ReadingExperienceInspector.decimalText(1.5, maximumFractionDigits: 1,
                                                              locale: Locale(identifier: "en_US")), "1.5")
    }

    /// An Accessibility preset keeps its own edits, like the six; Reset clears only its slot.
    func testAccessibilityPresetEditsOnlyItsOwnSlot() {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreAccessibilityTests")
        let store = ReadingProfileStore(defaults: defaults)
        store.applyPreset(.paper)
        store.update { $0.fontSize = 30 }
        store.applyPreset(.lowVision)
        store.update { $0.pageTint = .paper }

        store.applyPreset(.paper)
        XCTAssertEqual(store.activeProfile.fontSize, 30)
        store.applyPreset(.lowVision)
        XCTAssertEqual(store.activeProfile.pageTint, .paper)
        store.resetCurrentPreset()
        XCTAssertEqual(store.activeProfile, ReadingPreset.lowVision.profile)
        store.applyPreset(.paper)
        XCTAssertEqual(store.activeProfile.fontSize, 30)
    }

    /// A device still holding a retired hidden preset (High Contrast) as its active profile keeps
    /// drawing it as saved, with no card selected.
    func testRetiredHiddenPresetRestoresUnchanged() throws {
        let defaults = TestDefaults.makeSuite("LineformReadingProfileStoreRetiredTests")
        var retired = ReadingProfile.original
        retired.id = try XCTUnwrap(UUID(uuidString: "8C4AEBB6-80E3-40B1-8F86-AFB9F8BC8137"))
        retired.highContrastEnabled = true
        retired.columnWidth = 700
        defaults.set(try JSONEncoder().encode(retired), forKey: "Lineform.activeReadingProfile")
        defaults.set(retired.id.uuidString, forKey: "Lineform.activeReadingPresetID")

        let store = ReadingProfileStore(defaults: defaults)
        XCTAssertEqual(store.activeProfile, retired)
        XCTAssertNil(ReadingPreset.matchingPresetID(for: store.activeProfile))
        XCTAssertFalse(ReadingPreset.builtIn.contains { $0.id == retired.id })
    }
}
