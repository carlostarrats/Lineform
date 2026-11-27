# Presets, Page Tint, Increase Contrast and Atkinson Hyperlegible Next — Design

Status: design, approved in conversation 2026-11-27, not yet planned or built.
Covers items 8 and 9 of `docs/research/2026-11-27-decisions-record.md` (triage items 14, 15 in
part, 18, 21, 8 in part). That record wins over this file, and over the mockup.

Mockup (approximate): `Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html`, tabs
**Presets** and **Fonts**. Open it through a local web server or Safari so the fonts load.
Carlos's words are in `docs/research/2026-11-27-carlos-messages.md`, messages 24 and 25. Code
evidence is in `docs/research/2026-11-27-what-else-verification-and-triage.md` § 1.3.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a choice made
while writing this spec that the owner has not confirmed. The builder may revisit those. The
points that were open when this spec was first written are settled in section 10, for Carlos to
review.

Line focus and the read-aloud word highlight are specced in
`docs/superpowers/specs/2026-11-27-read-mode-drawing-design.md`. This spec only says which
presets turn them on.

---

## 1. Problem

- Ten reading presets exist in code, but only six show. Accessible, Dyslexia, Low Light and High
  Contrast are hidden (`ReadingPreset.swift`, `builtIn`). The hidden Dyslexia preset uses SF Pro.
- People who need an accessibility setup have no shortcut to one. They must build it from
  sliders.
- The Night theme exists (`Theme.night`) but nobody can choose it. Only the hidden Low Light
  preset used it.
- There is no way to change the page colour without changing the whole preset.
- Increase Contrast (the system setting) reaches only the highlighter's selection fill
  (`HighlighterSelectionDrawing.swift`, `LineformiOSTextView+Highlighter.swift`). Grey text and
  hairlines ignore it. The profile's `highContrastEnabled` field has no control.
- The bundled Atkinson Hyperlegible is the 2020 release (1.006, Regular, Bold and italics). The
  newer Atkinson Hyperlegible Next has real weights from 200 to 800 and more letters and accents.
  Carlos finds today's weights a bit thick.

## 2. Behaviour on Mac

The Reading Experience panel (`ReadingExperienceInspector` in
`Lineform/ReadingExperience/ReadingExperiencePopover.swift`) gets the same groups and rows as the
iPhone sheet. Its look, spacing, hover feedback and "Reset to Default" label stay as they are.
Only the new parts are added.

### 2.1 Order of the panel

From the mockup, top to bottom. New parts in bold.

1. **Themes**: today's label and today's six cards (Original, Quiet, Paper, Code, Calm, Focus),
   three columns. The label "Themes" is today's.
2. **Accessibility**: a second label, then one full row of three cards: **Low vision**,
   **Dyslexia**, **Listening**. Same card design as the Themes cards.
3. **Page tint**: a label, then one row of eight circles.
4. Font, Font Size, Line Height, Block Spacing, Letter Spacing, Column Width (today's rows).
5. Line Focus and Word Highlight rows (from the read-mode drawing spec).
6. **Increase Contrast**: a switch row.
7. Reading Ruler, Typewriter Mode (today's rows).
8. Reset to Default (today's button).

No description line under either grid. No dividers that are not there today.

### 2.2 Presets are shortcuts

- Tapping a card sets the controls. Every control from today stays below the grids. Anyone can
  start from Original and change anything.
- Each preset keeps its own edits, as today (`ReadingProfileStore` overrides, keyed by preset
  id). Reset resets only the current preset.
- The three Accessibility presets join `ReadingPreset.builtIn` (or a second list beside it) so the
  store, the matching rule and the selected-card rule treat them like the six. **[Claude's call]**
  one list with a group tag, so `applyPreset`, `resetCurrentPreset` and `matchingPresetID` need no
  second path.

### 2.3 The three Accessibility presets

| Preset | What it sets (record) | Starting values |
|---|---|---|
| Low vision | Bigger Atkinson Hyperlegible Next, more line height, full-contrast text | Atkinson Hyperlegible Next at 21 pt (mockup). Line height and column from the hidden Accessible preset (1.55, 720) **[Claude's call]**. Original's page |
| Dyslexia | OpenDyslexic, more letter and line spacing, a narrower column, Line focus at 1 line | OpenDyslexic at 19 pt (mockup). Line height 1.6, block spacing 14, letter spacing 0.25, column 740 from the hidden Dyslexia preset **[Claude's call]**. Calm's page (mockup) |
| Listening | Read-aloud word highlight on, Line focus on and following the voice (10.5) | SF Pro at 19 pt, Original's page (mockup). Every other value Original's **[Claude's call]** |

- These are starting values for the plan. Carlos tunes them in the simulator review. Tests never
  pin them.
- Each preset gets a NEW stable UUID. The hidden presets' UUIDs are not reused, so no old saved
  override can surface under a new card (see Edge cases).
- `profile.name` stays English forever ("Low vision", "Dyslexia", "Listening"). A localized
  `title` is added in `ReadingPreset.title`, keyed by UUID, as for the six.
- "Full-contrast text" for Low vision: the body ink is black on a light page and white on a dark
  page, and the page keeps its colour. It goes through the profile's existing
  `highContrastEnabled` path (pure ink on its own page), not a new palette (10.2). It has no row
  of its own, as today. It is separate from the Increase Contrast row.
- Dyslexia and Listening set Line focus and the word highlight. Those must therefore be profile
  values that a preset can set. That spec owns their storage and their drawing.

### 2.4 Page tint

- Eight circles on one row, sized to the panel's width: **the theme's own**, **Cream**, **Blue**,
  **Peach**, **Mint**, **Grey**, **Quiet**, **Night**.
- Mockup colours, as starting points (light inks are Lineform's `primaryText`):
  Cream `#F7F1E1`, Blue `#E6EEF6`, Peach `#F8E8DE`, Mint `#E5F1EA`, Grey `#ECECEC`. Quiet and
  Night are exactly `Theme.quiet` and `Theme.night`, page and ink.
- Each tint brings its own ink. A light tint uses the light ink. Quiet and Night use their themes'
  inks. So a tint is a curated page-and-ink pair, never a free colour. Every pair is
  contrast-checked, so no unreadable pair is possible.
- This is how Night becomes choosable.
- A tint changes only the page and ink. Font, size, spacing and the rest stay the preset's.
- The tint is part of the profile, so each preset keeps its own tint, and Reset clears it.
  "The theme's own" means no tint.
- Circles are smaller than the mockup's, with more space between them.
- The selected circle shows the selection ring. **[Claude's call]** the same blue ring the cards
  use, so selection looks the same everywhere in the panel.
- Preset cards keep showing each preset's own page, never the chosen tint, so they stay
  recognisable. **[Claude's call]**; that is what they do today (`Theme.theme(for: preset.profile)`).
- Everything that reads the theme's light or dark follows the drawn page. `Theme.usesDarkChrome`
  is computed from the page, so a Night tint on Original gives dark window chrome, a dark
  sidebar and a dark panel. Light tints keep the theme's hue in `ChromeWash`.
  **[Claude's call]**; no new chrome rule is needed.

### 2.5 Increase Contrast

- A switch row, **off by default**.
- It is also on whenever the Mac's own Increase Contrast is on
  (`NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast`, observed through
  `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`).
- When on, it darkens grey text, hairlines and the highlighter. The page colour stays. Body ink
  stays. (Low vision's full-contrast body ink is a separate preset value, 2.3.)
- Grey text means every secondary reader ink that goes through `Theme.readableInk`: captions,
  the front-matter line, done checklist items, AI-written text, and the dimmed lines of Line
  focus. Hairlines means table rules, horizontal rules and code-block edges. The highlighter is the
  selection stroke, which already follows the system setting.
- It is one shared rule in the package. Every grey ink asks it, so no ink can forget.
- The row is a per-device setting (`LineformSettingKeys`), like Automatic Dark Mode, not a
  per-preset value (10.1). It is an accessibility need, like the system setting it mirrors, so it
  does not turn off when you change preset, and Reset does not touch it.
- When the system setting forces it on, the row shows On and cannot be switched off (10.6). Its
  VoiceOver hint says "On because Increase Contrast is on in Settings". When the system setting
  goes off, the row shows the user's own value again.
- Today's meaning of `highContrastEnabled` (swap to the system text and background colours, which
  replaces the page) goes away. The field is kept and now means full-contrast ink on the page as
  it is: pure ink on its own page (2.3, 10.2). Only the hidden High Contrast preset ever set it.

### 2.6 Atkinson Hyperlegible Next

- Next replaces the 2020 Atkinson Hyperlegible wherever it is used: Calm, Focus, Low vision, the
  font menu, Styled PDF and print.
- The font menu keeps today's groups. Its entry reads "Atkinson Hyperlegible Next".
- `FontID.atkinsonHyperlegible` keeps its raw value (persisted identity). It now resolves to the
  Next family. Saved settings move across without the user doing anything.
- `ExportFontFace.atkinson` keeps pointing at that id.
- Weight: **Regular 400 at body size.** Large sizes step a little lighter, to about **360** at the
  largest sizes. Next is variable, so the step is smooth. SF Pro and New York already do this
  through Apple's optical sizes. OpenDyslexic has only regular and bold, so it stays as is.
- The weight follows the drawn point size of each run, the way optical sizes do. So a large body
  size and a large heading both step down. **[Claude's call]**.
- The step starts above 24 pt and reaches about 360 at the largest size (10.4). Up to 24 pt,
  regular is 400.
- Bold steps down in proportion: 700 becomes about 640 at the largest size. Italic follows its
  roman weight.
- The full weight pass (lighter weights per theme and size, 350 and so on) is later, item 15 in
  the record's Later table.

### 2.7 OpenDyslexic draws big

- OpenDyslexic draws much bigger than other fonts at the same point size.
- Preset cards must match optically: the Dyslexia card's "Aa" and title are scaled down so they
  look the same size as the other cards (mockup: about 86 %).
- Body text is scaled the same way, about 86 % (10.3). Carlos wants every font to start at a
  similar visual size. The scale is applied where the font is resolved, so Write, Read, Preview,
  Styled PDF and print all agree.
- The Font Size slider keeps showing the nominal value. "19 pt" stays "19 pt" with OpenDyslexic;
  only the drawn size is smaller.

## 3. Behaviour on iPhone

The Styling sheet (`LineformiOS/Styling/StylingSheet.swift`) gets the same groups, rows and rules
as the Mac panel (section 2). Today's sheet design stays: its surface, rows, spacing, grabber,
no title, no harsh dividers, and "Reset to Theme" in blue, centred. Only the new parts are added,
in the order of 2.1.

- **Accessibility** cards use `StylingPresetCard`, with the Dyslexia card scaled as in 2.7.
- **Page tint** circles each have a 44 pt target, even though they draw smaller. Eight fit one
  row at iPhone widths with space between them.
- **Increase Contrast** follows the phone's setting too: `traitCollection.accessibilityContrast
  == .high` or `UIAccessibility.isDarkerSystemColorsEnabled`, the same test the highlighter
  already uses. Changes are observed (trait change and
  `UIAccessibility.darkerSystemColorsStatusDidChangeNotification`).
- Every new ink on the sheet goes through `StylingSheet.Inks` and is measured on the sheet's
  surface, as today.
- `StylingSheet.surface(for:)` reads the display theme. With a tint, that theme carries the tinted
  page, so the sheet stays one step apart from the page. A Night tint takes the dark branch, and a
  page darker than #1F1F1F keeps its own colour, as the code already does for Low Light.
- The font warm-up (`WordMenuWarmUp`) loads the Next face by its new PostScript name.
- Comic Sans MS is a Mac system font and is missing on iPhone. The font menu already hides it
  (`FontOption.availableGroupedOptions`). No preset uses it.
- `docs/architecture/iphone-app.md` § Styling sheet says the sheet shows "only the Mac's six
  presets" and has "no High Contrast toggle". Both lines change with this build.

## 4. iPad and Duo (later)

Only what would change. Nothing here is built this round.

- A wider sheet or panel: the tint row would cap its circle size and spacing instead of stretching.
- The Accessibility row stays one row of three. The Themes grid may go to more columns, but the
  Accessibility group must never leave one card alone in a row.
- On the open Duo or an iPad, Reading settings may live in a side panel like the Mac's. The
  controls and rules stay the same, since `ReadingExperienceControls` is the one definition.

## 5. Accessibility

### VoiceOver

- Group labels "Themes" and "Accessibility" are headers, as "Themes" is today.
- Cards keep today's label pattern: "Low vision reading theme", with the selected trait.
- Each tint circle is a button named by its tint ("Cream page", "Night page", "Theme's own
  page"), with the selected trait. **[Claude's call]** on the wording.
- The Increase Contrast switch says On or Off. When the system setting holds it on, it is not
  adjustable and its hint is "On because Increase Contrast is on in Settings". Nothing on the
  sheet is spoken only by colour.

### Dynamic Type

- Document text follows the reading profile and never tracks Dynamic Type, as today. All chrome
  does.
- The Themes grid keeps today's rule: three columns, two at the accessibility sizes, one from
  accessibility 3 up.
- The Accessibility group uses three columns or one, never two, so no card is left alone in a row.
  **[Claude's call]**, from Carlos's "I don't like one hanging".
- The tint row may wrap to two rows of four at the accessibility sizes, keeping 44 pt targets.
  **[Claude's call]**.

### Reduce Motion

- Choosing a preset or a tint restyles at once, as a preset does today. Nothing new animates.
- Dyslexia turns Line focus on. Its Reduce Motion behaviour (the band jumps) is in the read-mode
  drawing spec.

### Increase Contrast

- This spec is the Increase Contrast behaviour (2.5). Every ink it changes still goes through
  `Theme.readableInk`. Every ink stays AA against the page under it, with or without it.

## 6. Files

### Verified today

| Path | Change |
|---|---|
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ReadingPreset.swift` | Three new presets with new UUIDs and titles; group tag; the four hidden presets retired |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ReadingProfile.swift` | Optional page-tint field; new meaning of `highContrastEnabled`; `displayProfile` decides dark by the drawn page |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/Theme.swift` | `theme(for:)` applies the tint and full-contrast ink; the Increase Contrast rule for grey inks and hairlines |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ThemeID.swift` | Unchanged; Night stays a theme and becomes a tint |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/LineformColors.swift` | The five light tint pages |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/FontOption.swift` | Next's name and family; the size-to-weight step in `availableFont` |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/BundledFontRegistrar.swift` | Register the Next files instead of the four 2020 files |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ReadingExperienceControls.swift` | The tint list and the Increase Contrast default, shared by both apps |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ReadingProfileStore.swift` | No change expected; new presets go through the same override map |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ExportTypographyPreset.swift` | No change expected; `exportReadingProfile` also clears the tint |
| `Packages/LineformCore/Sources/LineformCore/App/LineformSettingKeys.swift` | The Increase Contrast key and default (off) |
| `Lineform/ReadingExperience/ReadingExperiencePopover.swift` | Accessibility group, tint row, Increase Contrast row; Next's PostScript name in `ReadingPresetCard.previewFont`; the Dyslexia card scale |
| `Lineform/Editor/HighlighterSelectionDrawing.swift` | Reads the shared Increase Contrast rule (the row or the system) |
| `Lineform/Editor/EditorContainerView.swift` | Passes the Increase Contrast state with `displayProfile` |
| `LineformiOS/Styling/StylingSheet.swift` | Accessibility group, tint row, Increase Contrast row |
| `LineformiOS/Styling/StylingPresetCard.swift` | Next's PostScript name; the Dyslexia card scale |
| `LineformiOS/Styling/StylingRows.swift` | A tint row, if the existing rows do not fit it |
| `LineformiOS/Editor/LineformiOSTextView+Highlighter.swift` | Reads the shared Increase Contrast rule |
| `LineformiOS/Menu/WordMenu.swift` | `WordMenuWarmUp` loads Next by name |
| `LineformiOS/DocumentScreen.swift` | Passes the Increase Contrast state with the display profile |
| `Lineform/Resources/Fonts/` | Remove the four `AtkinsonHyperlegible-*.ttf` files and `OFL-AtkinsonHyperlegible.txt`; add Next and its licence. The folder is a folder reference in both targets, so no project change |
| `Lineform/Resources/FontLicenseReview.md` | Bundled set and licence file names |
| `README.md` | Feature line and credits |
| `NOTICE`, `Lineform/Resources/Help.md`, `Lineform/Resources/AppStoreMetadata.md` | Font name in the credits line |
| `.asc/metadata/version/<next>/*.json`, the website | Font name, when the build ships, with the rest of the copy update (10.7) |
| `CLAUDE.md`, `AGENTS.md` | The Credits rule and the "only these bundled fonts" line |
| `Lineform/Localizable.xcstrings`, `LineformiOS/Localizable.xcstrings`, the package catalog | New strings in six languages |
| `LineformTests/LocalizationSourceSweepTests.swift` | Allowlist entry for the font name becomes "Atkinson Hyperlegible Next" |
| `LineformTests/Fixtures/render-golden/golden.txt` | Re-recorded (Tests) |
| `docs/architecture/app-integration.md` | Automatic Dark Mode with tints; reading presets; Increase Contrast |
| `docs/architecture/iphone-app.md` | Styling sheet: the new groups and rows |
| `docs/architecture/export-and-print.md` | Export ignores tint and Increase Contrast; Next in Styled PDF |
| `docs/architecture/rendering.md` | The size-to-weight step for Next |

### New

- `Packages/LineformCore/Sources/LineformCore/ReadingExperience/PageTint.swift`: the eight tints,
  their page-and-ink pairs, localized names, and a decoder that reads an unknown value as "the
  theme's own". **[Claude's call]** on the file.
- `Lineform/Resources/Fonts/`: Next's variable roman and italic files, named as the upstream
  release names them, and `OFL-AtkinsonHyperlegibleNext.txt` copied from that release, with its
  copyright line exactly as written there.

### Credits

- Credit Atkinson Hyperlegible Next to Braille Institute of America, Inc., under the SIL Open Font
  License 1.1, with the copyright line from the release's own licence file. Same licence type as
  today, so no new licence type.
- OpenDyslexic's credit and Reserved Font Name stay as they are.
- `ReleaseResourceTests` checks that each bundled font licence is in the app. Its list follows the
  new file name.

## 7. Edge cases

### Saved profiles: old Atkinson

- `FontID.atkinsonHyperlegible` is unchanged, so every saved profile and override still decodes.
- After the build it draws with Next. Nothing is rewritten.
- A Styled PDF or print made after the update uses Next, so page breaks can shift.

### Saved profiles: hidden presets

- Accessible, Dyslexia, Low Light and High Contrast have been hidden since May 2026, but a device
  could still hold one as its active profile or active preset id.
- That profile keeps drawing exactly as saved. No card is selected, as today for an unmatched
  profile. Tapping any card moves the user to it.
- The new presets have new UUIDs. An old override saved under a hidden preset's id can never load
  under a new card.
- The four hidden presets stop being declared in `ReadingPreset`. The legacy store path that
  files an old profile into "its" preset only looks at `builtIn`, so nothing points at them.
  **[Claude's call]**.
- A saved profile from the hidden High Contrast preset (`highContrastEnabled` true) now draws its
  own page with full-contrast ink, instead of the system colours. The ink stays full contrast.

### Saved profiles: the new field

- The tint is optional. Synthesized `Codable` reads a missing optional as nil, so every profile
  saved before this build decodes as "the theme's own".
- An unknown tint value (a newer build, then a downgrade) decodes as "the theme's own", never as a
  failed profile. A failed decode resets the whole profile to Original, which would lose the
  user's settings. `ThemeID` already guards itself this way.

### Automatic Dark Mode with tints

- Today: with the setting on and the system dark, a light theme draws with Quiet's page and ink.
  Quiet and Night are exempt.
- With tints the rule follows the drawn page **[Claude's call]**:
  - A light tint (Cream, Blue, Peach, Mint, Grey), or the theme's own light page, draws as Quiet.
  - A Quiet or Night tint is already dark and is left alone.
- The stored profile keeps the user's tint. Light Mode brings it back with nothing to undo, as
  today.
- Increase Contrast applies to whatever page is drawn, Quiet included.

### Export and print keep their own rules

- Export and print never use the display profile. Automatic Dark Mode never reaches a PDF.
- Styled PDF and print already pin the light Original page and clear `highContrastEnabled`
  (`exportReadingProfile`). They also clear the tint. A PDF never comes out tinted or dark.
- Increase Contrast is display only. It never reaches a PDF, print, HTML or RTF.
- The font does carry through: a Styled PDF with Atkinson uses Next.

### Comic Sans absence

- Comic Sans MS is a system font on the Mac and missing on iPhone. The menu already hides it where
  missing. A profile that names it on a device without it shows the default in the menu
  (`ReadingExperienceControls.visibleFontID`) and draws SF Pro.
- No preset uses it. `FontLicenseReview.md` keeps listing it as a system font, not bundled.

### Contrast and tints

- A tint brings its own ink, so the Quiet theme with a Cream tint gets the light ink, not Quiet's
  light grey.
- Every secondary ink, link and caption is still made readable against the tinted page through
  `Theme.readableInk`. A tint never needs its own copies of those rules.

### Variable font and bold

- Next is variable. Bold, italic and bold italic come from its axes or its italic file.
- `NSFontManager` bold conversion must still give a true bold on the Mac, and the iPhone's
  `lineformFont(_:adding:)` the same. The plan checks this first, before anything else depends on
  it.
- Bold steps down in proportion with regular (700 to about 640 at the largest size). It must stay
  clearly bolder than the regular run beside it at every size.

### OpenDyslexic scaling

- The drawn size is about 86 % of the nominal size. The profile stores the nominal size, so
  switching font back and forth never changes the saved value.
- Line height and block spacing apply to the drawn size, as for any other font.
- Pagination of a Styled PDF or print uses the drawn size, so an OpenDyslexic export shifts its
  page breaks after this build.

## 8. What stays unchanged

- Today's sheet and panel design: surfaces, spacing, rows, grabber, card design, selected-card
  check, hover feedback, and the reset buttons' labels ("Reset to Theme" on iPhone, "Reset to
  Default" on the Mac). Builds only add what is new.
- Today's six presets and their values. Calm and Focus change only their font file, to Next.
- Every slider, its range and its value wording (`ReadingExperienceControls`).
- Reading Ruler and Typewriter Mode.
- Automatic Dark Mode as a Settings row, default on.
- Per-preset edits and Reset resetting only the current preset.
- OpenDyslexic and its two weights.
- Code keeps the system monospaced font. Atkinson Hyperlegible Mono is not part of this round.
- No free colour pickers. No Light sensitivity preset. No pure-black theme. No new font licence
  type. No other fonts.

## 9. Tests

Run only the suites that cover the change while building. No test pins a design value (a colour,
a size, a spacing, a preset's numbers, a weight) or greps the source.

- **Tint contrast.** Every tint's page-and-ink pair is at least 4.5:1, measured with
  `Theme.contrastRatio`. Every reader ink made by `Theme.readableInk` on every preset × tint is at
  least 4.5:1. (`ThemeTests`.)
- **Increase Contrast.** For every display theme and tint, each ink it changes is at least as
  contrasty as without it, and text stays at least 4.5:1. The page colour is the same with and
  without it. (`ThemeTests`.)
- **Sheet inks.** `StylingSheetTests.testEveryInkMeetsAAOnTheSheetInEveryDisplayTheme` also runs
  over the tinted display themes, Night included.
- **Targets.** Each tint circle has at least a 44 pt target on iPhone.
- **Decoding.** A profile saved before this build (no tint field) decodes, with the theme's own
  page. An unknown tint value decodes as the theme's own. `.atkinsonHyperlegible` still decodes.
  (`ReadingProfileTests`.)
- **Store.** Applying an Accessibility preset edits only its own slot. Reset clears only that
  slot. A saved profile with a hidden preset's id restores unchanged. (`ReadingProfileStoreTests`.)
- **Automatic Dark Mode.** A light tint displays as Quiet when the system is dark. A Quiet or
  Night tint is left alone. The stored profile is never changed. (`ReadingProfileTests`.)
- **Export.** `exportReadingProfile` clears the tint and full-contrast ink and keeps the font.
  (`ExportTypographyPresetTests`.)
- **Fonts.** After registration, `.atkinsonHyperlegible` resolves to the Next family. Its regular
  weight never goes above 400 and never gets heavier as size grows. Bold still resolves as bold
  and stays heavier than regular at every size. (`BundledFontRegistrationTests`,
  `FontOptionTests`.)
- **OpenDyslexic size.** The slider's value text shows the nominal size whatever the font. The
  saved size does not change when the font changes. (`ReadingExperienceControlsTests`.)
- **Increase Contrast setting.** Off by default. Changing preset or Reset does not change it. The
  effective state is on whenever the system setting is on. (Package tests on the shared rule.)
- **Licences.** The Next licence file is in both apps. The 2020 files are gone.
  (`ReleaseResourceTests`.)
- **Strings.** The new strings are in all six languages (`LocalizationCatalogTests`,
  `PhoneCatalogCompletenessTests`, `LocalizationSourceSweepTests`).
- **Render golden.** Add a case for `.atkinsonHyperlegible` (today the golden covers New York and
  OpenDyslexic but not Atkinson). The High Contrast case changes meaning, and the OpenDyslexic case
  changes because its body text is now scaled. Re-record once, in its own commit, with before and after
  screenshots, as `CLAUDE.md` § Render golden says.
- **Release plan.** The existing accessibility audit already opens the Styling sheet. It runs only
  before a TestFlight or App Store build.

## 10. Decided (Claude's calls, for Carlos to review)

These were open when the spec was first written. The body above follows them.

1. **Increase Contrast is per device**, like Automatic Dark Mode, not per preset. Changing preset
   or Reset never changes it (2.5).
2. **Low vision's full-contrast text** goes through the existing `highContrastEnabled` path: pure
   ink on its own page. No new palette (2.3, 2.5).
3. **OpenDyslexic body text is scaled too**, about 86 %, not just the cards, so every font starts
   at a similar visual size. The Font Size slider keeps showing the nominal value (2.7, 7).
4. **The weight step starts above 24 pt** and reaches about 360 at the largest size. Bold steps
   down in proportion, 700 to about 640 (2.6, 7).
5. **Listening turns Line focus on**, following the voice. The band's drawing and its number of
   lines are in the read-mode drawing spec (2.3).
6. **When the system setting forces Increase Contrast on**, the row shows On and cannot be switched
   off. Its VoiceOver hint is "On because Increase Contrast is on in Settings" (2.5, 5).
7. **App Store and website copy** change the font name to "Atkinson Hyperlegible Next" when the
   build ships, with the rest of that copy update. The in-app credits (README, NOTICE, Help,
   `AppStoreMetadata.md`, `FontLicenseReview.md`) change in the build itself (6).
