import SwiftUI
import LineformCore

struct ReadingExperienceInspector: View {
    @ObservedObject var store: ReadingProfileStore
    /// The Increase Contrast row is a per-device setting, not a profile value.
    @ObservedObject var settings: LineformSettingsStore = .shared
    /// The Mac's own Increase Contrast, which holds the row on.
    @ObservedObject var systemAppearance: SystemAppearanceMonitor = .shared
    var usesDarkChrome = false
    // The active theme's page color. When provided, the drawer inherits it as its background —
    // Paper's cream and Calm's tint carry into the panel (and the nav band above it matches,
    // since the window background is pinned to the same color) instead of the drawer always
    // rendering the fixed near-white/dark chrome. Nil (tests/previews) keeps the fixed colors.
    var pageBackground: NSColor?
    var onClose: () -> Void = {}
    @State private var isCloseHovered = false

    static let visibleControlLabels = [
        "Themes",
        "Accessibility",
        "Page tint",
        "Font",
        "Font Size",
        "Line Height",
        "Block Spacing",
        "(Read / Preview)",
        "Letter Spacing",
        "Column Width",
        "Line Focus",
        "Increase Contrast",
        "Darkens grey text, lines and highlights. The page color stays the same.",
        "Reading Ruler",
        "Highlights the current line while you write.",
        "Typewriter Mode",
        "Keeps the current line centered as you write.",
        "Reset to Default",
    ]
    static let resetTopSpacing: CGFloat = 20
    static let usesResetSeparator = false
    static let presetGridColumnCount = 3
    static let themeTitle = String(localized: "Themes")
    static let accessibilityTitle = String(localized: "Accessibility")
    static let pageTintTitle = String(localized: "Page tint")
    /// Under the tint row while Automatic Dark Mode draws a light theme or tint dark (iPhone's
    /// note; owner TestFlight review: a light colour seemed to do nothing in Dark Mode).
    static let darkModeTintNote = String(localized: "In Dark Mode the page stays dark.")
    /// A tint circle's drawn diameter, smaller than the mockup's, with more space between.
    static let tintCircleDiameter: CGFloat = 24
    /// The preset card's "Aa": smaller than the iPhone's 30 pt, because the Mac's cards are
    /// narrower — so it reads at the same size against its card (owner, 2026-11-28).
    static let presetSpecimenFontSize: CGFloat = 24
    static let themeTitleFontSize: CGFloat = 13
    static let controlLabelFontSize: CGFloat = 13
    static let controlQualifierFontSize: CGFloat = 11
    static let valueFontSize: CGFloat = 13
    static let unselectedPresetOpacity = 1.0
    static let unselectedPresetContentOpacity: Double = 1
    static let themeToFontSpacing: CGFloat = 10
    static let usesReadingAidsSectionLabel = false
    static let sectionLabelFontSize: CGFloat = 13
    static let readingRulerDescription = String(localized: "Highlights the current line while you write.")
    static let typewriterModeDescription = String(localized: "Keeps the current line centered as you write.")
    static let increaseContrastDescription = String(localized: "Darkens grey text, lines and highlights. The page color stays the same.")
    static let aidToggleCheckboxesAlignTrailing = true
    static let usesNativeUIFontOutsideThemePreviews = true
    static let usesMonospacedInspectorValueFont = false
    static let usesNativeControlHoverOnly = true
    static let resetButtonShowsHoverFeedback = true
    static let resetButtonHoverFillOpacity = 0.08
    static let headerCloseHoverFillOpacity = 0.08
    static let presetCardHoverFillOpacity = 0.07
    static let fontSizeRange = ReadingExperienceControls.fontSizeRange
    static let lineHeightRange = ReadingExperienceControls.lineHeightRange

    var body: some View {
        VStack(spacing: 0) {
            header
            controls
        }
        .background(Color(nsColor: pageBackground ?? Self.backgroundColor(usesDarkChrome: usesDarkChrome)))
        .font(Self.inspectorUIFont())
        .environment(\.colorScheme, Self.colorScheme(usesDarkChrome: usesDarkChrome))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Reading Experience Inspector"))
    }

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                presetGrid

                accessibilityGrid

                pageTintRow
                    .padding(.bottom, Self.themeToFontSpacing)

                PickerRow(title: String(localized: "Font")) {
                    InspectorMenuPicker(
                        title: String(localized: "Font"),
                        valueTitle: FontOption.option(for: fontSelection.wrappedValue)?.name ?? "",
                        selection: fontSelection
                    ) {
                        ForEach(FontOption.availableGroupedOptions) { group in
                            Section(group.name) {
                                ForEach(group.options) { option in
                                    Text(option.name).tag(option.id)
                                }
                            }
                        }
                    }
                }

                InspectorSliderRow(
                    title: String(localized: "Font Size"),
                    valueText: Self.valueText(for: \.fontSize, in: store.activeProfile),
                    value: numericBinding(\.fontSize, range: Self.fontSizeRange),
                    range: Self.fontSizeRange
                )

                InspectorSliderRow(
                    title: String(localized: "Line Height"),
                    valueText: Self.valueText(for: \.lineHeightMultiple, in: store.activeProfile),
                    value: numericBinding(\.lineHeightMultiple, range: Self.lineHeightRange),
                    range: Self.lineHeightRange
                )

                InspectorSliderRow(
                    title: String(localized: "Block Spacing"),
                    subtitle: String(localized: "(Read / Preview)"),
                    valueText: Self.valueText(for: \.paragraphSpacing, in: store.activeProfile),
                    value: numericBinding(\.paragraphSpacing, range: ReadingExperienceControls.blockSpacingRange),
                    range: ReadingExperienceControls.blockSpacingRange
                )

                InspectorSliderRow(
                    title: String(localized: "Letter Spacing"),
                    valueText: Self.valueText(for: \.letterSpacing, in: store.activeProfile),
                    value: numericBinding(\.letterSpacing, range: ReadingExperienceControls.letterSpacingRange),
                    range: ReadingExperienceControls.letterSpacingRange
                )

                InspectorSliderRow(
                    title: String(localized: "Column Width"),
                    valueText: Self.valueText(for: \.columnWidth, in: store.activeProfile),
                    value: numericBinding(\.columnWidth, range: ReadingExperienceControls.columnWidthRange),
                    range: ReadingExperienceControls.columnWidthRange
                )

                PickerRow(title: String(localized: "Line Focus")) {
                    InspectorMenuPicker(
                        title: String(localized: "Line Focus"),
                        valueTitle: lineFocusSelection.wrappedValue.title,
                        selection: lineFocusSelection
                    ) {
                        ForEach(ReadingExperienceControls.lineFocusOptions, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }
                }

                // The word highlight is Edit ▸ Speech ▸ Highlight Spoken Word now (owner review B,
                // 2026-11-27), beside the rest of reading aloud.

                InspectorToggleRow(
                    title: String(localized: "Increase Contrast"),
                    subtitle: Self.increaseContrastDescription,
                    isOn: increaseContrastBinding,
                    isLocked: systemAppearance.increasesContrast,
                    lockedHint: ReadingExperienceControls.increaseContrastForcedHint
                )

                InspectorToggleRow(
                    title: String(localized: "Reading Ruler"),
                    subtitle: Self.readingRulerDescription,
                    isOn: boolBinding(\.readingRulerEnabled)
                )

                InspectorToggleRow(
                    title: String(localized: "Typewriter Mode"),
                    subtitle: Self.typewriterModeDescription,
                    isOn: boolBinding(\.typewriterModeEnabled)
                )

                VStack(alignment: .leading, spacing: 12) {
                    InspectorControlRow {
                        HoverFeedbackButton(String(localized: "Reset to Default")) {
                            store.resetCurrentPreset()
                        }
                    }
                }
                .padding(.top, Self.resetTopSpacing)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // A pinned header so the panel owns its own dismissal (its close ✕ lives here,
    // mirroring the Info modal) rather than relying on the toolbar toggle. No divider
    // beneath it — the title just sits above the scrolling controls.
    private var header: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Reading"))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer(minLength: 0)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        Circle().fill(
                            Color.primary.opacity(isCloseHovered ? Self.headerCloseHoverFillOpacity : 0)
                        )
                    )
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .help(String(localized: "Close"))
            .onHover { isCloseHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isCloseHovered)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    static func inspectorUIFont(size: CGFloat = controlLabelFontSize, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight)
    }

    static func colorScheme(usesDarkChrome: Bool) -> ColorScheme {
        usesDarkChrome ? .dark : .light
    }

    static func backgroundColor(usesDarkChrome: Bool) -> NSColor {
        usesDarkChrome
            ? NSColor(calibratedWhite: 0.20, alpha: 1)
            : LineformColors.inspectorLightBackground
    }

    /// The same fixed system blue used by the app's selected-file chrome. Resolve the dynamic
    /// color inside the drawer's explicit appearance so light and dark reader themes receive the
    /// appropriate blue even when they differ from the system appearance.
    static func selectedThemeStrokeColor(usesDarkChrome: Bool) -> NSColor {
        var resolved = NSColor.systemBlue
        let appearanceName: NSAppearance.Name = usesDarkChrome ? .darkAqua : .aqua
        NSAppearance(named: appearanceName)?.performAsCurrentDrawingAppearance {
            resolved = NSColor.systemBlue.usingColorSpace(.sRGB) ?? resolved
        }
        return resolved
    }

    private var presetGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 10),
            count: Self.presetGridColumnCount
        )
        let selectedPresetID = store.activePresetID ?? ReadingPreset.matchingPresetID(for: store.activeProfile)

        return VStack(alignment: .leading, spacing: 10) {
            Text(Self.themeTitle)
                .font(Self.inspectorUIFont(size: Self.themeTitleFontSize))
                .foregroundStyle(.primary)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(ReadingPreset.themes) { preset in
                    ReadingPresetCard(
                        preset: preset,
                        isSelected: selectedPresetID == preset.id,
                        isEdited: store.isEdited(preset.id),
                        usesDarkChrome: usesDarkChrome
                    ) {
                        store.applyPreset(preset)
                    }
                }
            }
        }
    }

    /// The Accessibility group: a second label, then one full row of three cards, the same card
    /// design as the Themes cards.
    private var accessibilityGrid: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 10),
            count: Self.presetGridColumnCount
        )
        let selectedPresetID = store.activePresetID ?? ReadingPreset.matchingPresetID(for: store.activeProfile)

        return VStack(alignment: .leading, spacing: 10) {
            Text(Self.accessibilityTitle)
                .font(Self.inspectorUIFont(size: Self.themeTitleFontSize))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(ReadingPreset.accessibility) { preset in
                    ReadingPresetCard(
                        preset: preset,
                        isSelected: selectedPresetID == preset.id,
                        isEdited: store.isEdited(preset.id),
                        usesDarkChrome: usesDarkChrome
                    ) {
                        store.applyPreset(preset)
                    }
                }
            }
        }
    }

    /// Page tint: a label, then one row of the five circles (`PageTint.row`).
    private var pageTintRow: some View {
        let baseTheme = Theme.theme(for: store.activeProfile.themeID)
        return VStack(alignment: .leading, spacing: 10) {
            Text(Self.pageTintTitle)
                .font(Self.inspectorUIFont(size: Self.themeTitleFontSize))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 0) {
                ForEach(ReadingExperienceControls.pageTints, id: \.self) { tint in
                    PageTintCircle(
                        tint: tint,
                        swatch: tint.swatch(for: baseTheme),
                        isSelected: store.activeProfile.shownPageTint == tint,
                        usesDarkChrome: usesDarkChrome
                    ) {
                        store.update { $0.choosePageTint(tint) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if darkModeHidesTint {
                Text(Self.darkModeTintNote)
                    .font(Self.inspectorUIFont(size: Self.controlQualifierFontSize))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Automatic Dark Mode draws the page dark over a light theme or tint (iPhone's rule).
    private var darkModeHidesTint: Bool {
        let stored = store.activeProfile
        let shown = stored.displayProfile(
            automaticDarkMode: settings.automaticDarkMode,
            systemIsDark: systemAppearance.isDark,
            increaseContrast: false
        )
        return !Theme.theme(for: stored).usesDarkChrome && Theme.theme(for: shown).usesDarkChrome
    }

    private var lineFocusSelection: Binding<LineFocus> {
        Binding(
            get: { store.activeProfile.lineFocus },
            set: { value in store.update { $0.lineFocus = value } }
        )
    }

    /// On whenever the Mac's own Increase Contrast is on (and then not switchable); otherwise
    /// the writer's own per-device value.
    private var increaseContrastBinding: Binding<Bool> {
        let settings = settings
        let systemAppearance = systemAppearance
        return Binding(
            get: {
                IncreaseContrast.isEffective(setting: settings.increaseContrast, system: systemAppearance.increasesContrast)
            },
            set: { value in
                guard !systemAppearance.increasesContrast else { return }
                settings.increaseContrast = value
            }
        )
    }

    private var fontSelection: Binding<FontID> {
        Binding(
            get: { Self.visibleFontID(for: store.activeProfile) },
            set: { fontID in
                store.update { $0.fontID = fontID }
            }
        )
    }

    static func visibleFontID(for profile: ReadingProfile) -> FontID {
        ReadingExperienceControls.visibleFontID(for: profile)
    }

    static func valueText(for keyPath: KeyPath<ReadingProfile, Double>, in profile: ReadingProfile) -> String {
        ReadingExperienceControls.valueText(for: keyPath, in: profile)
    }

    private func numericBinding(_ keyPath: WritableKeyPath<ReadingProfile, Double>, range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { store.activeProfile[keyPath: keyPath] },
            set: { value in
                store.update { $0[keyPath: keyPath] = ReadingExperienceControls.clamped(value, to: range) }
            }
        )
    }

    private func boolBinding(_ keyPath: WritableKeyPath<ReadingProfile, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.activeProfile[keyPath: keyPath] },
            set: { value in
                store.update { $0[keyPath: keyPath] = value }
            }
        )
    }

    static func decimalText(_ value: Double, maximumFractionDigits: Int,
                             locale: Locale = .autoupdatingCurrent) -> String {
        ReadingExperienceControls.decimalText(value, maximumFractionDigits: maximumFractionDigits, locale: locale)
    }
}

private struct InspectorSectionLabel: View {
    var title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(ReadingExperienceInspector.inspectorUIFont(size: ReadingExperienceInspector.sectionLabelFontSize))
            .foregroundStyle(.primary)
    }
}

private struct PickerRow<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        InspectorControlRow {
            HStack(alignment: .center, spacing: 12) {
                Text(title)
                    .font(ReadingExperienceInspector.inspectorUIFont())
                    .foregroundStyle(.primary)

                Spacer(minLength: 12)

                content
                    .font(ReadingExperienceInspector.inspectorUIFont())
                    .frame(maxWidth: 170, alignment: .trailing)
            }
        }
    }
}

struct ReadingPresetCard: View {
    var preset: ReadingPreset
    var isSelected: Bool
    /// The preset holds edits (Reset to Default would undo them): its outline is dashed, as on
    /// iPhone (owner, 2026-11-29).
    var isEdited: Bool = false
    var usesDarkChrome: Bool
    var apply: () -> Void
    @State private var isHovered = false

    private var theme: Theme {
        Theme.theme(for: preset.profile)
    }

    /// OpenDyslexic draws big and wide: its "Aa" and title are scaled to match the other cards
    /// optically (measured on screen against Low Vision and Listening; the body text's 0.86 left
    /// them visibly bigger). The iPhone card uses the same scales (`StylingPresetCard`).
    private var isDyslexic: Bool { preset.profile.fontID == .openDyslexic }
    private var specimenScale: CGFloat { isDyslexic ? 0.8 : 1 }
    private var titleScale: CGFloat { isDyslexic ? 0.8 : 1 }
    /// OpenDyslexic's own wide spacing reads looser at the title's small size than at the "Aa"'s,
    /// so the title is tightened more (owner, 2026-11-29: spacing relative to the smaller text).
    /// Fractions of the drawn size; the other faces are untouched. Same values on the Mac and iPhone.
    private var specimenTracking: CGFloat { isDyslexic ? -0.08 : 0 }
    private var titleTracking: CGFloat { isDyslexic ? -0.12 : 0 }
    /// A drawn line sits on its clear system-font line's baseline.
    private static let baseline = Alignment(horizontal: .center, vertical: .lastTextBaseline)

    var body: some View {
        let ink = Color(nsColor: theme.textColor)
        let specimenSize = ReadingExperienceInspector.presetSpecimenFontSize
        Button(action: apply) {
            // Every card's "Aa" and title sit on the same lines: each line is laid out in the
            // system font, drawn clear, and the preset's own face is drawn over it on the same
            // baseline, so a face with tall line metrics (OpenDyslexic) can't move anything
            // (owner, 2026-11-29: Dyslexia sat lower and drew bigger than the others).
            VStack(spacing: 2) {
                Text(verbatim: "Aa")
                    .font(.system(size: specimenSize))
                    .lineLimit(1)
                    .foregroundStyle(.clear)
                    .overlay(alignment: Self.baseline) {
                        Text(verbatim: "Aa")
                            .font(previewFont(size: specimenSize * specimenScale))
                            .tracking(specimenSize * specimenScale * specimenTracking)
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .fixedSize()
                    }

                Text(preset.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.clear)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: Self.baseline) {
                        Text(preset.title)
                            .font(previewFont(size: 12 * titleScale))
                            .tracking(12 * titleScale * titleTracking)
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            // Its own line height, as on iPhone: squeezed into the clear line's
                            // height, OpenDyslexic's tall line shrank the title.
                            .fixedSize(horizontal: false, vertical: true)
                    }
            }
            .opacity(ReadingExperienceInspector.unselectedPresetContentOpacity)
            .frame(maxWidth: .infinity, minHeight: 82)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: theme.backgroundColor).opacity(isSelected ? 1 : ReadingExperienceInspector.unselectedPresetOpacity))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? ReadingExperienceInspector.presetCardHoverFillOpacity : 0))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isSelected ? selectedStrokeColor : Color(nsColor: Self.unselectedStrokeColor(usesDarkChrome: usesDarkChrome)),
                        style: StrokeStyle(
                            lineWidth: isSelected ? 2 : 1,
                            dash: isEdited ? ReadingExperienceControls.editedPresetDash.map { CGFloat($0) } : []
                        )
                    )
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .accessibilityLabel(String(localized: "\(preset.title) reading theme"))
        .accessibilityValue(isEdited ? ReadingExperienceControls.editedPresetValue : "")
    }

    /// Edge for an unselected card. The popover's page is the active theme's colour, so under
    /// Automatic Dark Mode a Quiet card (the same 0.19 grey) vanishes against a black stroke.
    /// `usesDarkChrome` is threaded in, never read from the environment.
    static func unselectedStrokeColor(usesDarkChrome: Bool) -> NSColor {
        usesDarkChrome
            ? NSColor.white.withAlphaComponent(0.18)
            : NSColor.black.withAlphaComponent(0.08)
    }

    private var selectedStrokeColor: Color {
        Color(nsColor: ReadingExperienceInspector.selectedThemeStrokeColor(
            usesDarkChrome: usesDarkChrome
        ))
    }

    private func previewFont(size: CGFloat) -> Font {
        switch preset.profile.fontID {
        case .sfPro:
            return .system(size: size, weight: .regular)
        case .newYork:
            return .system(size: size, weight: .regular, design: .serif)
        case .jetBrainsMono:
            return .system(size: size, weight: .regular, design: .monospaced)
        case .atkinsonHyperlegible:
            return .custom(AtkinsonNextFace.romanPostScriptName, size: size)
        case .openDyslexic:
            return .custom("OpenDyslexic-Regular", size: size)
        case .lexend, .comicSans:
            return .system(size: size, weight: .regular)
        }
    }
}

/// One Page tint circle: the tint's page, drawn smaller than its row slot, with the cards' blue
/// selection ring when chosen. A button named by its tint ("Cream page").
private struct PageTintCircle: View {
    var tint: PageTint
    var swatch: NSColor
    var isSelected: Bool
    var usesDarkChrome: Bool
    var apply: () -> Void
    @State private var isHovered = false

    var body: some View {
        let diameter = ReadingExperienceInspector.tintCircleDiameter
        Button(action: apply) {
            Circle()
                .fill(Color(nsColor: swatch))
                .overlay {
                    Circle().fill(Color.primary.opacity(isHovered ? ReadingExperienceInspector.presetCardHoverFillOpacity : 0))
                }
                .overlay {
                    Circle().stroke(Color(nsColor: ReadingPresetCard.unselectedStrokeColor(usesDarkChrome: usesDarkChrome)), lineWidth: 1)
                }
                .frame(width: diameter, height: diameter)
                .padding(3)
                .overlay {
                    if isSelected {
                        Circle().stroke(
                            Color(nsColor: ReadingExperienceInspector.selectedThemeStrokeColor(usesDarkChrome: usesDarkChrome)),
                            lineWidth: 2
                        )
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tint.title)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
        .accessibilityLabel(tint.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct InspectorSliderRow: View {
    var title: String
    var subtitle: String?
    var valueText: String
    @Binding var value: Double
    var range: ClosedRange<Double>

    init(
        title: String,
        subtitle: String? = nil,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) {
        self.title = title
        self.subtitle = subtitle
        self.valueText = valueText
        self._value = value
        self.range = range
    }

    var body: some View {
        InspectorControlRow {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(ReadingExperienceInspector.inspectorUIFont())
                            .foregroundStyle(.primary)

                        if let subtitle {
                            Text(subtitle)
                                .font(ReadingExperienceInspector.inspectorUIFont(
                                    size: ReadingExperienceInspector.controlQualifierFontSize,
                                    weight: .regular
                                ))
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 12)

                    Text(valueText)
                        .font(ReadingExperienceInspector.inspectorUIFont(
                            size: ReadingExperienceInspector.valueFontSize,
                            weight: .semibold
                        ))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 54, alignment: .trailing)
                        .accessibilityLabel(String(localized: "\(accessibilityTitle) value \(valueText)"))
                }

                Slider(value: $value, in: range)
            }
        }
    }

    private var accessibilityTitle: String {
        if let subtitle {
            return "\(title) \(subtitle)"
        }
        return title
    }
}

private struct InspectorToggleRow: View {
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool
    /// Held on by something outside the panel (the Mac's own Increase Contrast): the switch shows
    /// On, cannot be switched off, and says why in its help and VoiceOver hint.
    var isLocked = false
    var lockedHint: String?

    init(title: String, subtitle: String? = nil, isOn: Binding<Bool>, isLocked: Bool = false, lockedHint: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.isLocked = isLocked
        self.lockedHint = lockedHint
    }

    var body: some View {
        InspectorControlRow {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ReadingExperienceInspector.inspectorUIFont())
                        .foregroundStyle(.primary)

                    if let subtitle {
                        Text(subtitle)
                            .font(ReadingExperienceInspector.inspectorUIFont(
                                size: ReadingExperienceInspector.controlQualifierFontSize,
                                weight: .regular
                            ))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 12)

                // A switch, as on iPhone and in Settings (owner, 2026-11-28: was a checkbox).
                Toggle(title, isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(isLocked)
                    .help(isLocked ? (lockedHint ?? "") : "")
                    .accessibilityLabel(title)
                    .accessibilityValue(isOn ? String(localized: "On") : String(localized: "Off"))
                    .accessibilityHint(isLocked ? (lockedHint ?? String()) : String())
            }
        }
    }
}

/// The panel's pop-up menus (Font, Line Focus). On macOS 26 a Liquid Glass button opening the
/// choices (iPhone's menus are glass; a Picker ignores `.glass`); before that, the pop-up.
private struct InspectorMenuPicker<Value: Hashable, Options: View>: View {
    var title: String
    var valueTitle: String
    @Binding var selection: Value
    @ViewBuilder var options: Options

    var body: some View {
        if #available(macOS 26.0, *) {
            Menu {
                Picker(title, selection: $selection) { options }
                    .pickerStyle(.inline)
                    .labelsHidden()
            } label: {
                HStack(spacing: 6) {
                    Text(valueTitle).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .menuStyle(.button)
            .buttonStyle(.glass)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(title)
            .accessibilityValue(valueTitle)
        } else {
            Picker(title, selection: $selection) { options }
                .labelsHidden()
                .pickerStyle(.menu)
        }
    }
}

private struct HoverFeedbackButton: View {
    var title: String
    var action: () -> Void
    @State private var isHovered = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        // iPhone's Reset: bordered, with Lineform blue text.
        Button(title, action: action)
            .font(ReadingExperienceInspector.inspectorUIFont())
            .foregroundStyle(Color(nsColor: .systemBlue))
            .buttonStyle(.bordered)
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? ReadingExperienceInspector.resetButtonHoverFillOpacity : 0))
                    .allowsHitTesting(false)
            }
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovered = hovering
                }
            }
    }
}

private struct InspectorControlRow<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content()
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
