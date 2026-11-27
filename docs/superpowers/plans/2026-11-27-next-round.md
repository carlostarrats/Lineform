# Next Round Build Plan (Mac + iPhone)

> **For agentic workers:** use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to work this plan build by build. Tasks use checkbox (`- [ ]`)
> syntax. Each build's spec holds the detail; this plan holds the order, the files, the checks and
> the owner points. Where a spec and the decisions record disagree, the record wins.

**Goal:** ship every item under "Building now" in
`docs/research/2026-11-27-decisions-record.md` (items 1–16) on **both iPhone and Mac** with the
same treatment, except where the record says one platform (Scan: iPhone only; Mac Read speed and
Shortcuts parity: Mac only; landscape: iPhone only).

**Specs (all 2026-11-27, in `docs/superpowers/specs/`):**

| Spec | Record items |
|---|---|
| `read-mode-drawing-design.md` | 2 checkboxes, 3 tables, 4 front matter, 5 Line focus, 6 word highlight, 7 Mac Read speed |
| `presets-and-fonts-design.md` | 8 presets, page tint, Increase Contrast; 9 Atkinson Hyperlegible Next |
| `change-marks-design.md` | 10 orange highlight, amber dot, AI ink, review underline, squiggle, the key, reload check |
| `workspace-folders-design.md` | 11 Workspace Folders, Clear Version History, Mac open folder, sidebar width, help page |
| `scan-design.md` | 12 Scan (iPhone) |
| `slides-design.md` | 13 Slides, iPhone landscape for Read and slides |
| `small-builds-design.md` | 1 announcements label, 14 rotors + AppleVis, 15 Mac Shortcuts, 16 `lineform` command + skill |

**Mockups (approximate; the record wins):**
`Lineform-mobile/docs/mockups/read-mode-marks-and-folders.html` (Line focus, Marks, Unread dots,
Checkboxes, Tables, Front matter, Folders, Key) and
`Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html` (Presets, Fonts, Scan, Slides,
Read aloud, Folders (Mac)). Open the second through a local web server or Safari so fonts load.

---

## Build order (one line each)

1. **Theme and ink groundwork:** Increase Contrast rule, page tints, the three Accessibility presets, Atkinson Hyperlegible Next, OpenDyslexic scale, the new profile fields, `ChangeMarkPalette`.
2. **Read-view drawing layer:** Mac pill windowing (the overlay window everything else uses), front matter helper and header, checkboxes, tables with sideways scroll, Line focus, read-aloud word highlight.
3. **Files row and card plumbing:** several Workspace Folders on both apps, Settings rows, Clear Version History group, Mac open-folder symbol and 480 pt sidebar.
4. **Change marks:** atomic-save reload check, orange highlight, save fingerprints + iCloud key-value store, amber dots, AI ink, review underline, iPhone squiggle in Apple's red, the key.
5. **Scan (iPhone):** the + pop-up on every Files +, VisionKit camera, on-device Vision, basic Markdown note.
6. **Slides:** the split, Mac presentation window, iPhone slides, the iPhone orientation gate.
7. **Small builds:** "Lineform announcements", VoiceOver rotors (plus the "Changed text" rotor), Mac Shortcuts parity.
8. **Release:** goldens, docs, the one full test pass, owner review, TestFlight, then the `lineform` command page, the agent skill repo, and owner-only steps.

Why this order: Build 1 gives every later drawing its inks (grey text, hairlines, the highlighter,
marks colours, tints) and gives presets the Line focus and word-highlight fields to set. Build 2
puts the windowed overlay and the `.sourceSpan` lookups in place that tables, Line focus, the word
highlight, orange-in-Read and slides all draw through. Build 3 turns the Files tree and cards into
a list of roots, which the dots (4), Scan's + pop-up (5) and Shortcuts' note library (7) all sit
on. Build 4 gives Scan and Shortcuts the `SaveFingerprint` helper their writes must call.

---

## Global constraints (every build)

- **Plain files.** Nothing Lineform-specific is written into a document or into anyone's folder.
  No `.lineform/`, no xattrs, no sidecars. The only document writes are the existing checkbox and
  Reconnect edits, Scan's new note, and Add to Note's text.
- **Both apps.** Every item lands on iPhone and Mac in the same build, same rows, spacing and
  treatment, except where the record names one platform.
- **No unapproved UI** (memory: check-build-against-mockups). Build only what the mockups and the
  record show. Existing designs (Themes sheet, Reading Experience panel, Settings rows, spacing,
  card design, reset buttons) stay; builds add only the new parts. Anything a mockup does not
  cover goes to Carlos with a picture before it is built. Agent briefs say so in those words.
- **CLAUDE.md invariants hold**, especially: every reader ink through `Theme.readableInk`; every
  offset from `markdownSourceLines(in:)` ranges, never recomputed or normalised (CRLF, BOM);
  selection-style drawing behind the text, never text-storage attributes, measured over visible
  lines; no SwiftUI accessibility modifiers on `MarkdownTextViewRepresentable`; drawn affordances
  get custom-action mirrors; `retargetWorkspaceWatcher()` on every workspace URL write; Files
  scan stays lazy, flat and lazy-rendered; `usesDarkChrome` threaded, never
  `@Environment(\.colorScheme)`; no stored property with a default on the iPhone
  `LineformTextView` (use `State`); no iCloud entitlement in Debug; nothing wired into
  `applicationDidFinishLaunching` that fires under XCTest; a new `MarkdownBlock` case is
  classified in `MarkdownStructureMap.protection(of:)` and `MarkdownStructureInventoryTests`.
- **Package purity.** Pure logic goes in `Packages/LineformCore`; AppKit/UIKit only under
  `Platform/` or `Markdown/Rendering/` behind `#if os(macOS)`. `public` only what the apps use.
- **Strings.** All chrome via `String(localized:)` (package: `bundle: .module`), English as key,
  six languages: English, Spanish, French, German, Japanese, Simplified Chinese. Never localize a
  `rawValue`. Document content is never localized. iPhone strings never name a Mac or sidebar.
- **Project file.** `Lineform.xcodeproj` is objectVersion 56 with no synced groups: every new
  `.swift` file is added to `project.pbxproj` by hand (PBXBuildFile, PBXFileReference, group child,
  Sources phase) for the right target. Package files need no project change.
- **What to test** (CLAUDE.md, owner 2026-11-26): text loss or corruption, files and folders,
  reload, the right text getting the mark or edit, odd input (CRLF, BOM, CJK, NFD), export, and
  privacy promises. Never a test that pins a design value (hex, size, spacing, icon name, preset
  number, fade time) or greps source. AA, 3:1 for graphics, 44 pt and Reduce Motion thresholds
  are fine.
- **Branch and commits.** Work on one branch cut from `main` (`next-round`). Local commits per
  task are fine. **No push, PR, merge or TestFlight until Carlos has reviewed in the Simulator and
  said go** (memory: simulator-review-before-push). Never run a Release build of
  `com.lineform.app` on this Mac (iCloud risk).

## How tests run in this round (memories: test-once-at-the-end, simulator-review-before-push)

- **While building:** a quick build plus only the test classes the task touched, with
  `-only-testing:` (package tests through `xcodebuild test -scheme LineformCore` from
  `Packages/LineformCore`, `-only-testing:LineformCoreTests/<Class>`). When a task adds or changes
  strings, add `LocalizationSourceSweepTests` and `LocalizationCatalogTests` (and
  `PhoneCatalogCompletenessTests` for iPhone strings) to that scoped run. No full plans, no hosted
  plan, no UI audits, no performance suites.
- **Before Carlos's Simulator review:** zero suites. Build, install, walk the mockups, hand over.
- **After Carlos says the build is good (Build 8):** the full gates once, in the background where
  possible: package on macOS and iOS, the Mac default plan (shared Mac code changed in this
  round), the iPhone everyday plan, then `LineformHosted` (theme/appearance, presentation window,
  PDF/print changed; quit Xcode first). The iPhone release plan (German UI audits + performance)
  runs once, only before the TestFlight build, on a simulator with no leftover documents. Never
  re-run anything on `main` to compare. CI covers the rest.
- Warn Carlos before any CLI run that can raise the Documents TCC prompt; never leave one
  unattended.

## Owner review points

- **My own mockup walk, every build:** before saying a build is ready, launch it (iPhone Simulator
  with the live panel; Mac Debug via `open -a "$BUILT_PRODUCTS_DIR/Lineform.app" file.md`), open
  every changed screen, and compare it side by side with the mockup tab and the record. Fix every
  mismatch first. Screenshot each screen.
- **Carlos's Simulator review:** two hand-overs, neither stops the work (memory:
  continuous-execution). Hand over and keep building the next build on the same branch; fold his
  notes in as they come.
  - **Review A, after Build 2:** reading look — presets, tints, Increase Contrast, Next weights,
    the Dyslexia card and body scale, checkboxes, tables, front matter, Line focus, word
    highlight. These are the most design-heavy items and the preset starting values are his to
    tune.
  - **Review B, after Build 7:** everything, both apps, including landscape Read and slides on
    iPhone, the Mac presentation window, Workspace Folders rows, marks and the key.
- Simulator limits Carlos should know before Review B: no iCloud (dots use the local fallback,
  the iCloud root is absent), no document camera (`VNDocumentCameraViewController.isSupported` is
  false, so the + pop-up does not show; Scan is reviewed on his iPhone through TestFlight), no
  Dropbox or shared-folder signals.

---

## Build 1 — Theme and ink groundwork

**Goal:** one shared ink story both apps and every later drawing read: Increase Contrast (row +
system), page tints, the Themes / Accessibility groups with three presets, Atkinson Hyperlegible
Next, and the profile fields Builds 2 and 4 draw from.

**Spec sections:** presets-and-fonts §2.1–2.7, §3, §5, §7, §10; read-mode-drawing §2.4 and §2.5
storage bullets only (profile fields); change-marks §2.1 (`ChangeMarkPalette`), §8 Increase
Contrast.

**Files:**
- Package `ReadingExperience/`: `ReadingPreset.swift`, `ReadingProfile.swift`, `Theme.swift`,
  `LineformColors.swift`, `FontOption.swift`, `BundledFontRegistrar.swift`,
  `ReadingExperienceControls.swift`, `ExportTypographyPreset.swift`; new `PageTint.swift`, new
  `ChangeMarkPalette.swift`. `App/LineformSettingKeys.swift`.
- Mac: `Lineform/ReadingExperience/ReadingExperiencePopover.swift`,
  `Lineform/Editor/HighlighterSelectionDrawing.swift`, `Lineform/Editor/EditorContainerView.swift`.
- iPhone: `LineformiOS/Styling/StylingSheet.swift`, `StylingPresetCard.swift`, `StylingRows.swift`,
  `LineformiOS/Editor/LineformiOSTextView+Highlighter.swift`, `LineformiOS/Menu/WordMenu.swift`
  (`WordMenuWarmUp`), `LineformiOS/DocumentScreen.swift`.
- Fonts: `Lineform/Resources/Fonts/` (remove the four 2020 `AtkinsonHyperlegible-*.ttf` and
  `OFL-AtkinsonHyperlegible.txt`; add Next roman + italic variable files and
  `OFL-AtkinsonHyperlegibleNext.txt` from the upstream release), `FontLicenseReview.md`,
  `README.md`, `NOTICE`, `Help.md`, `AppStoreMetadata.md`, `CLAUDE.md` + `AGENTS.md` credits lines.
- Catalogs: package, `Lineform/Localizable.xcstrings`, `LineformiOS/Localizable.xcstrings`.

**Tasks:**
- [x] 1.1 **Spike first: Next's bold and weight axis.** Register the variable Next files; confirm
  `NSFontManager` bold conversion and the iPhone `lineformFont(_:adding:)` give a true bold, italic
  follows its roman, and a weight-axis variation (400 → ~360, 700 → ~640) resolves on both
  platforms. If it fails, stop and tell Carlos before anything depends on it.
- [x] 1.2 Swap the font files; `FontID.atkinsonHyperlegible` keeps its raw value and resolves to
  Next; menu entry "Atkinson Hyperlegible Next"; PostScript names updated in the card previews and
  `WordMenuWarmUp`.
- [x] 1.3 Size-to-weight step in `availableFont`: 400 up to 24 pt, easing to ~360 at the largest
  size; bold in proportion. Applied by drawn point size per run.
- [x] 1.4 OpenDyslexic drawn at ~86 % of nominal where the font resolves (Write, Read, Preview,
  Styled PDF, print); slider shows nominal; Dyslexia card "Aa" and title scaled to match.
- [x] 1.5 New profile fields, all optional and decoding old profiles: page tint (unknown value →
  theme's own), Line focus (off / 1 / 3 / 5), word highlight (bool). `highContrastEnabled` now
  means pure ink on its own page. `FocusMode` untouched.
- [x] 1.6 `PageTint`: the eight page-and-ink pairs (theme's own, Cream, Blue, Peach, Mint, Grey,
  Quiet, Night); `theme(for:)` applies the tint; `usesDarkChrome` follows the drawn page;
  Automatic Dark Mode maps light tints to Quiet and leaves Quiet/Night; export clears the tint.
- [x] 1.7 Increase Contrast: one package rule every grey ink and hairline asks; per-device key,
  default off; effective-on when the system setting is on (Mac `NSWorkspace` notification; iPhone
  trait + `darkerSystemColorsStatusDidChangeNotification`); the highlighter reads the same rule.
- [x] 1.8 `ChangeMarkPalette` (orange, dot, AI underline, AI ink = secondary ink) with Increase
  Contrast strengths. The light dot is darkened to reach 3:1 (decided, record § Calls made from
  the build plan's cross-check).
- [x] 1.9 Presets: three new UUIDs (Low vision, Dyslexia, Listening) in `builtIn` with a group
  tag; English `profile.name`, localized `title`; the four hidden presets retired; starting values
  from the spec table (Carlos tunes them in Review A).
- [x] 1.10 Mac panel and iPhone sheet: Accessibility label + one row of three cards; tint row
  (44 pt targets on iPhone, smaller circles, more space); Line Focus and Word Highlight rows
  (controls only; drawing comes in Build 2); Increase Contrast switch (locked on with hint when the
  system forces it). Order per presets §2.1. No description line, no new dividers.
- [x] 1.11 Credits and licence docs; `LocalizationSourceSweepTests` allowlist entry for the font
  name; `ReleaseResourceTests` licence list.
- [x] 1.12 Add the `.atkinsonHyperlegible` case to `RenderGoldenTests`. **Do not re-record yet**;
  the golden is re-recorded once at the end of Build 2 (it is expected red in between).

**Tests while building:** `ThemeTests`, `ReadingProfileTests`, `ReadingProfileStoreTests`,
`ExportTypographyPresetTests`, `BundledFontRegistrationTests`, `FontOptionTests`,
`ReadingExperienceControlsTests`, `StylingSheetTests` (ink AA over tinted themes, Night included),
plus the localization gates.

**Risks:** variable-font bold on AppKit (1.1); hidden-preset users seeing no selected card
(intended); Styled PDF page breaks shift with Next and the OpenDyslexic scale; Night tint turning
the whole Mac chrome dark (intended, check the sidebar toggle glyph and the window appearance
invariants); sheet surface for very dark tints.

## Build 2 — Read-view drawing layer

**Goal:** the shared drawing layer over and behind the Read views, bounded by the overlay window,
and the six Read items on top of it.

**Spec sections:** read-mode-drawing §1–§9, all of it.

**Files:** read-mode-drawing §6. Main ones:
- Package: `Markdown/Rendering/MarkdownPreviewRenderer.swift`, `MarkdownTableEmitter.swift`,
  `Markdown/MarkdownBlockGrouping.swift`, `Markdown/MarkdownOutlineParser.swift`,
  `Editor/MarkdownStructureMap.swift`, `Editor/MarkdownWritingToolsProtection.swift`,
  `ReadingExperience/SpeechTextExtractor.swift`, `SpeechController.swift`; new
  `Markdown/MarkdownFrontMatter.swift`, `ReadingExperience/SpokenTextMap.swift`,
  `Markdown/Rendering/ReadWordLocator.swift`, `ReadingExperience/LineFocusBand.swift`.
- Mac: `Lineform/Preview/MarkdownPreviewViewRepresentable.swift`, new
  `ReadTableScrollBox.swift`, `ReadLineFocusOverlay.swift`; `EditorContainerView.swift`;
  `Lineform/Preview/DocumentExportRenderer.swift`. (No Follow menu item: dropped 2026-11-27.)
- iPhone: `LineformiOS/Read/LineformReadView.swift`, `ReadViewRepresentable.swift`, new
  `ReadTableScrollBox.swift`, `ReadLineFocusOverlay.swift`; `Export/ExportCommands.swift`,
  `ReadAloudPill.swift`; `PhonePageLayout`.
- Quick Look: `LineformQuickLook/QuickLookMarkdownRenderer.swift` (front matter mirror).

**Tasks:**
- [ ] 2.1 **Mac pill windowing (item 7) first.** `previewPills()` measures only the overlay window
  (a page above to a page below), cached per render, width and window; extend the laid-out prefix
  through the window, never estimate. Ratio gate + windowed-equals-whole test, the iPhone's shape.
  This window bounds every later drawing in this build and in Build 4.
- [ ] 2.2 `MarkdownFrontMatter`: one range rule (moved from `frontMatterRange`, BOM/CRLF), the
  `title` / `date` / `author` reader. Writing Tools protection calls it. Slides (Build 6) and the
  Quick Look mirror use it too.
- [ ] 2.3 Front matter header: new `MarkdownBlock` case, classified as protected structure;
  date · author line in secondary ink; title as heading; title-equals-first-heading shows once;
  outline entry; header `.sourceSpan`; Quick Look hand mirror + agreement test.
- [ ] 2.4 Checkboxes: SF Symbol attachments carrying `.checkboxSourceRange`; done = ink-filled
  box, secondary ink, struck; action names skip U+FFFC; Mac "done" in the accessibility text;
  iPhone 44 pt target.
- [ ] 2.5 Tables: one row model on both apps (tab stops, natural widths, never wrap); colon flag
  kept by the parser; number columns right-aligned with tabular digits; quieter rules drawn behind
  text in the window; wide tables get a sideways scroll box over the rows' rect (main text keeps
  the cells for copy, Find, VoiceOver; the box is hidden from accessibility); vertical gestures
  pass through. Paper: scale to fit, wrap only below a floor (chosen on paper).
- [ ] 2.6 Line focus (Read only): `LineFocusBand` geometry, a page-colour wash fixed to the view,
  snap to line tops on scroll end, click/tap moves a line in, ↑/↓, extra bottom room, Reduce
  Motion jumps, lighter wash under Increase Contrast.
- [ ] 2.7 Word highlight (Read only): mapped `SpeechTextExtractor` result with a base offset;
  will-speak callback on `SpeechSynthesizing` with utterance identity; `FakeSynthesizer` models
  shipping callbacks; `ReadWordLocator` (`.sourceSpan` index once per render, forward cursor);
  drawn with the highlighter; page follows the spoken line; reader scroll stops following; iPhone
  pill status area resumes, Mac Follow item / any speech control resumes; stale text stops
  highlighting.
- [ ] 2.8 Presets now draw: Dyslexia's Line focus at 1, Listening's word highlight + Line focus
  following the voice.
- [ ] 2.9 **Golden re-record, own commit:** `RenderGoldenTests` (checkboxes, tables, front matter,
  plus Build 1's Atkinson, OpenDyslexic scale and High Contrast changes) with before/after
  screenshots, recorded with `TEST_RUNNER_RECORD_RENDER_GOLDEN=1` and copied from the container's
  `tmp` by hand. Then `ExportParityTests` (`mac-expected.json`) in its own commit.

**Tests while building:** `MarkdownFrontMatterTests`, `SpokenTextMapTests`,
`ReadWordLocatorTests`, `LineFocusBandTests`, `MarkdownStructureInventoryTests`, the existing
checkbox toggle tests (attachment form, LF/CRLF/BOM, stale refusal), the table layout tests
(`testLongTableCellLaysOutAtNarrowWidth` extended), `BackslashMathDelimiterTests`-style Quick Look
agreement, the new Mac pill ratio gate, `ExportParityTests` for the paper table rule.

**Owner points:** my mockup walk (Line focus, Checkboxes, Tables, Front matter, Read aloud tabs);
then **Review A** (Builds 1 + 2).

**Risks:** the table scroll box lining up row for row with hidden main-text rows on both
platforms; TextKit 1 estimated positions deep in 1 MB files (never place from estimates); the Mac
drawing hook order (block backgrounds before glyphs, needed again for orange in Build 4);
Japanese/Chinese voices reporting odd ranges; render cost on 1 MB must stay the renderer's.

## Build 3 — Files row and card plumbing (Workspace Folders)

**Goal:** both Files UIs become a list of roots with several workspaces, the Settings rows that
manage them, and the Mac sidebar polish.

**Spec sections:** workspace-folders §2–§10 (help page text waits for the device tests, Build 8).

**Files:** workspace-folders §6. Main ones: `Lineform/Outline/OutlineSidebarView.swift`
(`OutlineFileBrowserStore`), `DirectoryEventMonitor.swift`, `EditorContainerView.swift`,
`SaveAsExport.swift`, `Lineform/App/SettingsView.swift`, new
`Lineform/App/WorkspaceFoldersSettingsRows.swift`, `Lineform/Resources/Assets.xcassets/folder.open.symbolset/`;
`LineformiOS/Menu/FilesStore.swift`, `FilesSection.swift`, `SettingsSection.swift`,
`SearchController.swift`, `ExportPrintSection.swift`, `Integration/PhoneAppIntents.swift`, new
`LineformiOS/Menu/WorkspaceFoldersRows.swift`; package new `Documents/WorkspaceFolderList.swift`,
`Documents/WorkspaceLocationLabel.swift`, `LineformSettingKeys.swift`.

**Tasks:**
- [ ] 3.1 `WorkspaceFolderList` (pure): UUID ids, order, add with duplicate/overlap/own-container
  refusal on component boundaries via `FileIdentity`, remove, persistence under one new key,
  one-time migration from `Lineform.outline.workspaceBookmark` (switch on only if a bookmark
  existed; old keys left readable).
- [ ] 3.2 Mac store: per-workspace bookmark, held scope, monitor, debounced rescan, generation,
  snapshot, root; `retargetWorkspaceWatcher()` per workspace on every URL write;
  `Published(initialValue:)` loads; nothing at launch; per-window broadcast like Show Hidden
  Folders; scope release only when no tab in the window holds a file under it.
- [ ] 3.3 Mac consumers: flattener over all roots, ⌘K and All Files search over every root,
  `refreshRoots(affecting:)` per workspace, `NewDocumentSaveLocation` proposes the first
  workspace, adaptive collapse default "more than one root visible".
- [ ] 3.4 Mac Settings rows: switch, rows ("Notes · Dropbox", ×), Add Folder… (`NSOpenPanel`
  sheet on the key window, async, `canCreateDirectories = true`, prompt "Add"); Choose/Change pill
  opens Add Folder…; Clear Version History in its own last group, red.
- [ ] 3.5 `WorkspaceLocationLabel`: confirm the resource keys on a real Mac (CloudStorage provider
  name, `/Volumes`, iCloud Drive); nil, never a path.
- [ ] 3.6 Mac sidebar: custom open-folder symbol (SF Symbols template, all weights), max width
  480 pt in both places, remembered app-wide; toggle invariants untouched.
- [ ] 3.7 iPhone store: `FilesRootID.workspace(UUID)`, per-workspace bookmark/scope/monitor/scan;
  `phoneRoots` includes workspaces (Recent, search, Export & Print chooser, App Intents ids by
  root id + path); remove keeps the scope while the open document lives there.
- [ ] 3.8 iPhone Settings rows after "Sort folders by": switch (hint only, no visible caption),
  rows, round ×, Add Folder… via `.fileImporter([.folder])`; Clear Version History stays last.
  Workspace headings in Files with their own blue + (the + pop-up comes in Build 5).
- [ ] 3.9 Docs: `files-sidebar.md`, `iphone-app.md`, CLAUDE.md Files invariant becomes per
  workspace.

**Tests while building:** `WorkspaceFolderListTests`, `WorkspaceLocationLabelTests`,
`OutlineSidebarViewTests` (scope begin/end per workspace, rename retarget per workspace, scan
guards, migration, init-without-scan, the debounce assertion), `SettingsClearHistoryTests`,
`LineformSettingsTests`, iPhone `FilesStoreTests`, `FilesSectionTests`, `SettingsTests`
(no Mac/sidebar wording), `SearchTests`, plus the localization gates.

**Risks:** this is the 1.1.1 file-access area — bookmarks must be tested **after a relaunch**,
never in the same session; per-window scope counting; a slow server blocking another root;
⌘K / search cost with three big workspaces (measure); App Intents ids surviving relaunch.

## Build 4 — Change marks

**Goal:** orange for outside changes while open, amber dots for changes while away, never a mark
for your own edits, AI ink, the review underline, the iPhone squiggle colour, and the key.

**Spec sections:** change-marks §2–§13; §14 item 4 is decided (Apple's own squiggle look on both
apps).

**Files:** change-marks §10. Main ones: `Lineform/Documents/DocumentReloadController.swift`,
`LineformDocument.swift`, `EditorContainerView.swift`, `LineformTextView.swift`,
`HighlighterSelectionDrawing.swift`, `MarkdownPreviewViewRepresentable.swift`,
`AI/AIReviewTextView.swift`, `OutlineSidebarView.swift`, `OutlineMarkdownBasicsTabView.swift`;
`LineformiOS/OpenDocument.swift`, `Editor/LineformiOSTextView+Highlighter.swift`,
`+SpellCheck.swift`, `+Editing.swift`, `Read/LineformReadView.swift`, `AI/AIReviewOverlay.swift`,
`Menu/FolderView.swift`, `FilesStore.swift`, `BasicsSection.swift`,
`Integration/PhoneAppIntents.swift`; package `DocumentFileWatching.swift`, `AIChangeBuilder.swift`,
`AIActionController.swift`, `MarkdownReference.swift`; new package `ChangedRanges`, `TextMarks`,
`SaveFingerprint`, `SaveFingerprintStore`, `LastSeenStore`, `UnreadDecision`, `SharedItemEditor`,
`AIAuthorshipMarks`; new `Lineform/Editor/ChangeMarksDrawing.swift`,
`LineformiOS/Editor/LineformiOSTextView+ChangeMarks.swift`,
`LineformiOS/Read/ReadChangeMarksView.swift`; Release entitlements on both apps.

**Tasks:**
- [ ] 4.1 **Reload check first [28]:** package test with three uncoordinated temp-write +
  `rename(2)` saves in a real temp folder (change, never delete/move; fresh stat dates). If it
  fails, fix live reload before anything else here. Note whether "Edited stays in the title bar"
  shows.
- [ ] 4.2 `ChangedRanges` on `AIWordDiff` (prefix/suffix trim, `maximumCells` fallback, carries
  earlier marks), `TextMarks` shifting with edits; diff off main, dropped if text moved on.
- [ ] 4.3 Reload plumbing: `ReloadResult` / `applyExternalChange` hand the old text to the diff;
  per-tab marks on Mac (cleared on close, kept across tab switches, not cleared by
  `resetTransientDocumentState`); iPhone clears on `onDocumentSwap`.
- [ ] 4.4 Orange drawing: Mac Write in `drawBackground` with the selection strokes; Mac Read
  through the hook after block backgrounds (from Build 2); iPhone shape layers in Write and Read;
  under the blue; History mode and the AI overlay suppress it until they end.
- [ ] 4.5 AI authorship ink: accepted ranges from `AIActionController` / `applyRuleEdit` into
  `AIAuthorshipMarks`; Mac temporary `.foregroundColor`; iPhone display attribute in the styling
  pass; an edit inside a word drops it; close clears.
- [ ] 4.6 Review overlay: thin purple underline on insertions instead of today's tint, removals
  struck, both apps.
- [ ] 4.7 **Squiggle:** Mac unchanged (AppKit's own, no custom drawing). iPhone keeps
  `SpellCheckPass` and draws its shape layer in Apple's standard red (`UIColor.systemRed`). No
  scoping change.
- [ ] 4.8 `SaveFingerprint` (SHA-256, 12 bytes, of the exact written bytes) wired into **every**
  write path: Mac `data(for:)` confirm, Save As, Convert, Read checkbox/Reconnect saves; iPhone
  `OpenDocument.save` after `.written`, `PhoneAppIntents` Add to Note / New Note. (Scan and Mac
  Shortcuts call it in Builds 5 and 7.)
- [ ] 4.9 `SaveFingerprintStore` over `NSUbiquitousKeyValueStore` behind a protocol: day keys,
  local mirror, latest-per-document flush, merge on server change, 30-day and 256 KB budget
  pruning, quota handling; in-memory store in Debug and tests. Seen set and size/date fields only
  as far as Carlos approves them (Open item 2).
- [ ] 4.10 `LastSeenStore` in the app container keyed by `FileIdentity.key`, following renames,
  pruned on positive evidence; `SharedItemEditor` from a fresh URL off main; `UnreadDecision`.
- [ ] 4.11 Dots: Mac sidebar rows (`usesDarkChrome` threaded) and every iPhone `DocumentCard`
  (folders, Recent, search), computed off main only while Files is on screen, cached by
  path/date/size; "Edited by Sam" where the modified date shows; VoiceOver label phrase;
  server-change re-check.
- [ ] 4.12 VoiceOver: one "Updated, N changes" announcement; the "Changed text" rotor lands in
  Build 7 with the other rotors.
- [ ] 4.13 The key: `MarkdownReference` `marks` section last, new `mark` row kind that survives
  the iPhone filter, stable identifiers, six rows drawn with the real marks; 90-character ceiling
  in every language (shorten the English if German passes it).
- [ ] 4.14 Entitlement `com.apple.developer.ubiquity-kvstore-identifier` =
  `$(TeamIdentifierPrefix)com.lineform.app` in `Lineform/Lineform.entitlements` and
  `LineformiOS/LineformiOS.entitlements` only; `ReleaseResourceTests` / `PhoneReleaseResourceTests`
  assert Release has it and Debug does not.
- [ ] 4.15 Privacy text: `Privacy.md` paragraph, `docs/release/app-store-release.md` § 5 reasoning,
  re-check the required-reason API list for `PrivacyInfo.xcprivacy`; docs `editor-behavior.md`,
  `files-sidebar.md`, `iphone-app.md`, CLAUDE.md invariant lines.

**Tests while building:** `DocumentFileWatchingTests` (atomic saves), `ChangedRangesTests`,
`TextMarksTests`, `AIAuthorshipMarksTests`, `SaveFingerprintTests`, `SaveFingerprintStoreTests`,
`LastSeenStoreTests`, `UnreadDecisionTests`, `MarkdownReferenceSectionsTests`, contrast tests for
the palette, Mac `DocumentReloadControllerTests`, iPhone `OpenDocumentTests`, `AutosaveTests`,
`OutlineBasicsTests`, plus the localization gates.

**Risks:** a write path that forgets its fingerprint (gives a dot after your own save); KV store
limits and last-writer-wins merges; 1 MB diff cost (Release-measured); the dot showing on a
placeholder whose date the provider rewrote; the iCloud-only paths can't be seen in the Simulator
(audit + injected-fake tests before any device build).

## Build 5 — Scan (iPhone only)

**Goal:** Files + → Document / Scan → Apple's document camera → on-device Vision → one basic
Markdown note in that folder, opened in Read.

**Spec sections:** scan §3–§9.

**Files:** `LineformiOS/Menu/FilesSection.swift`, `FolderView.swift` (every +, workspace roots
included), `OpenDocument.swift` (`saveNewNoteBeside` gains a folder), `DocumentScreen.swift`,
`LineformiOS/Info.plist`; new package `Markdown/ScanLayout.swift`, `ScanMarkdownBuilder.swift`;
new `LineformiOS/Scan/DocumentCamera.swift`, `ScanTextRecognizer.swift`, `ScanFlow.swift`,
`LineformiOS/InfoPlist.xcstrings`; `docs/release/app-store-release.md`, `Privacy.md`.

**Tasks:**
- [ ] 5.1 **API check first:** confirm `RecognizeDocumentsRequest` on the iOS 26 SDK gives titles,
  paragraphs and lists; otherwise `RecognizeTextRequest` + `ScanLayout` does the grouping.
- [ ] 5.2 `ScanLayout` and `ScanMarkdownBuilder` (pure): title, `##` headings, lists, joined
  paragraphs (CJK no-space rule, hyphen kept), page continuation rule, escaping, never starts with
  `---`, no metadata.
- [ ] 5.3 + pop-up: SwiftUI `Menu` with Document (`doc`) and Scan (`doc.viewfinder`) on every
  root and folder +; plain + when the camera is unsupported.
- [ ] 5.4 `ScanFlow`: camera authorization check, VisionKit camera, pages read one at a time off
  main inside a background-task assertion, photos released and never written, "Reading N pages…"
  with Cancel, save through `newDocument(in:)` + `edit` + `flush`, `SaveFingerprint` on the
  write, switch to Read, "Scanned N pages into “Title”" notice; no-text and camera-off notices.
- [ ] 5.5 `NSCameraUsageDescription` in `Info.plist` with `LineformiOS/InfoPlist.xcstrings` (new,
  six languages; check the target's build settings pick it up); review note and privacy line.

**Tests while building:** `ScanLayoutTests`, `ScanMarkdownBuilderTests` (escapes round-trip
through `MarkdownPreviewRenderer`), `ScanFlowTests` (fake recognizer, temp folder),
`PhoneReleaseResourceTests` (camera key on iPhone, absent on Mac), `PhoneCatalogCompletenessTests`.

**Risks:** the Simulator can't show the pop-up or camera (owner reviews Scan on device after
TestFlight); a new `InfoPlist.xcstrings` must be wired into the target; heading thresholds tuned
on real pages only.

## Build 6 — Slides

**Goal:** each `---` starts a slide; full-screen presentation on both apps; Read and slides turn
sideways on iPhone.

**Spec sections:** slides §2–§11 (§5.2 and Decided 1 corrected 2026-11-27: the word menu stays
upright).

**Files:** new package `Markdown/MarkdownSlides.swift`; Mac `Lineform/App/AppCommands.swift`,
`LineformAppNotification.swift`, `MainMenuIconDecorator.swift`, new
`Lineform/Presentation/PresentationWindowController.swift`, `PresentationView.swift`,
`SlideOverviewView.swift`; iPhone `LineformiOS/Info.plist`, `LineformiOSApp.swift` (app delegate
adaptor), `DocumentScreen.swift`, `Menu/WordMenuItem.swift`, `WordMenu.swift`, new
`LineformiOS/Slides/SlidesView.swift`, `LineformiOS/Chrome/OrientationGate.swift`; `Help.md`,
`MarkdownGuide.md`.

**Tasks:**
- [ ] 6.1 `MarkdownSlides.split`: `markdownSourceLines` + `markdownBlocks`, only `-` rules, fences
  and math/mermaid skipped, setext not a break, front matter via Build 2's helper, empty slides
  dropped, ranges from `lineRanges`, offered only with two or more slides, start-slide lookup.
- [ ] 6.2 Per-slide rendering with neighbours, through `MarkdownPreviewRenderer`, read-only (no
  pills, no Reconnect, checkboxes inert), vertically centred, long slides scroll.
- [ ] 6.3 Mac: View ▸ Present (⌥⌘P, re-check with `LINEFORM_DUMP_MAIN_MENU=1`), disabled under
  two slides; presentation window, key-capable, theme appearance forced (never
  `NSApp.appearance`), full screen on the document window's screen; keys, click zones, fading
  controls (not while VoiceOver runs), overview grid, display-sleep activity, re-split on change.
- [ ] 6.4 iPhone: ⋯ ▸ Present after Read Aloud, listed from a cached background answer (nothing
  on the menu's open path walks text); full-screen cover; swipe/side taps/middle tap Done; dots;
  hardware keys; idle timer off; VoiceOver actions and "Slide 3 of 8".
- [ ] 6.5 `OrientationGate`: Info.plist lists Portrait + both Landscapes (comment kept and
  updated); app delegate returns the gate's mask; pure `mask(for:)` — Read and slides turn, the
  Themes sheet over Read turns, everything else upright, **the word menu and all its pages
  upright**; `requestGeometryUpdate(.portrait)` when the mask drops landscape while sideways.
- [ ] 6.6 Landscape Read chrome positions checked; CLAUDE.md's "portrait only" line becomes
  "portrait, except Read and slides".

**Tests while building:** `MarkdownSlidesTests`, `OrientationGateTests`, `SlidesTests`,
`PhoneReleaseResourceTests` (orientations); Mac `PresentationTests` go in `LineformHosted` (they
host a window) and run only in Build 8.

**Risks:** rotation churn when ⋯ opens from sideways Read and when Themes brings the page back
(Open item 6); safe-area chrome in landscape; the presentation window and the window-appearance
invariants; first run and announcement sheets must hold portrait.

## Build 7 — Small builds

**Goal:** the label rename, rotors on both apps, and the Mac Shortcuts actions.

**Spec sections:** small-builds §2.1–2.3, §3.1–3.3, §5–§9; change-marks §8 "Changed text" rotor.

**Files:** small-builds §6. Main ones: `Lineform/App/SettingsView.swift`,
`LineformiOS/Menu/SettingsSection.swift`, both catalogs, `Privacy.md`; `Lineform/Editor/LineformTextView.swift`,
`MarkdownPreviewViewRepresentable.swift`, `LineformiOS/Editor/LineformiOSTextView.swift`,
`LineformiOS/Read/LineformReadView.swift`, new package `Markdown/MarkdownNavigationItems.swift`;
`Lineform/App/LineformAppIntents.swift`, new `LineformNoteIntents.swift`, `MacNoteLibrary.swift`,
`MacSpotlightIndex.swift` (decided: yes), the cold-launch path in
`FirstLaunchIntroPresenter` / `LineformAppDelegate`, `LineformiOS/Integration/PhoneAppIntents.swift`,
`AccessibilityNutritionLabel.md`, `app-integration.md`.

**Tasks:**
- [ ] 7.1 "Lineform announcements" on both apps; each language's own word for announcements;
  website and doc mentions; `SettingsTests` pinned titles.
- [ ] 7.2 `MarkdownNavigationItems` (pure): heading, link and whole-list ranges in source, fence
  aware, CRLF/BOM safe.
- [ ] 7.3 Rotors: Headings, Links, Lists (system types) on Mac Write and Read and iPhone Write and
  Read, plus "Changed text" over orange runs; computed lazily when VoiceOver asks; caret
  untouched; no modifiers on the representable.
- [ ] 7.4 Mac `LineformNoteEntity` / `LineformNoteQuery` / `MacNoteLibrary` over iCloud + every
  workspace (Build 3 ids), scopes held only while an action runs.
- [ ] 7.5 Add to Lineform Note, Get Note Text, Find Notes, Open Lineform Note; Add goes through an
  open tab's document as one undo step or one coordinated write (endings and BOM kept), refused
  during AI review / History, calls `SaveFingerprint`; background actions skip the cold-launch
  Untitled window.
- [ ] 7.6 iPhone `PhoneNoteLibrary` gains workspace roots; remove the "iPhone only" comment.
- [ ] 7.7 Verify `Contents/Resources/Metadata.appintents` in the built Mac app and that
  `AppIntents.framework` stays linked in both targets.

**Tests while building:** `MarkdownNavigationItemsTests`, rotor stepping tests (`rotorTarget`),
`MacNoteIntentsTests`, `PhoneAppIntentsTests`, `ReleaseResourceTests`, `SettingsTests`, plus the
localization gates.

**Owner points:** my mockup walk of every build; **Review B** (everything, both apps). After his
go, Build 8.

**Risks:** Add to Note writing behind an open tab; the cold-launch guard; German length of the
renamed row; rotor ranges after edits.

## Build 8 — Release

- [ ] 8.1 Fold in Review B notes; launch the new build for Carlos again if anything changed.
- [ ] 8.2 The full gates once (see "How tests run"), then fix and re-run only what failed.
- [ ] 8.3 Docs: CLAUDE.md feature lines and invariant lines (one each, where a rule must never
  break), `docs/architecture/*` sections named in each spec, `Help.md` (slides, Workspace
  Folders), `AccessibilityNutritionLabel.md`, `ReleaseReadiness.md`.
- [ ] 8.4 Push, one PR (attribution per the session reminder), merge on green CI.
- [ ] 8.5 Apple steps myself (memory: do-apple-steps-myself): regenerate both provisioning
  profiles for the KV store capability, dump each profile's whole `Entitlements` dict and read it,
  archive, Organizer Validate App (Quick Look appex changed), upload, TestFlight. iPhone release
  plan runs just before the iPhone archive.
- [ ] 8.6 After TestFlight installs: open a workspace file after a relaunch on both apps (release
  gate); Scan on Carlos's iPhone; atomic-save checks with Claude Code against an open file on
  Mac and an iCloud file on iPhone.
- [ ] 8.7 Help page "Dropbox, Git, or any folder" written from the device results only, in
  `Help.md` and on lineform.app.
- [ ] 8.8 After the build ships: the "Use with agents" page (the `lineform` shell function and
  the skill install line) on `../Lineform-marketing/`, and the agent skill's own public GitHub
  repo with `SKILL.md` describing only shipped behaviour. Both are public content: ask Carlos once
  before publishing.
- [ ] 8.9 Website and App Store copy (font name, new features) once everything is final, per the
  record.
- [ ] 8.10 **Ask Carlos before submitting for App Review or releasing.**

---

## App Store and App Review

- **Info.plist (iPhone):** `NSCameraUsageDescription` (approved wording, six languages through a
  new `LineformiOS/InfoPlist.xcstrings`); `UISupportedInterfaceOrientations` adds
  `UIInterfaceOrientationLandscapeLeft` and `…LandscapeRight` (gate keeps Write/Preview/menu
  upright). `UIRequiresFullScreen` is not added. No folder-picker key needed.
- **Info.plist (Mac):** no change. No camera key on the Mac.
- **Entitlements:** `com.apple.developer.ubiquity-kvstore-identifier` in the two Release
  entitlements files only; Debug files stay empty of iCloud. Nothing for Workspace Folders
  (existing sandbox + user-selected read-write + bookmarks). Never a `temporary-exception`.
  Widgets and Quick Look entitlements unchanged.
- **New targets: none.** Scan lives in the iPhone target, the presentation window in the Mac
  target, Spotlight in the Mac app, the skill in its own repo. Confirmed against the
  project: existing targets are Lineform, LineformiOS, LineformQuickLook, LineformWidgets and the
  test targets. The Quick Look appex changes code (front matter mirror), so Validate App again.
- **Frameworks:** VisionKit and Vision in the iPhone target; CoreSpotlight in the Mac target (decided) if
  approved; `AppIntents.framework` stays linked in both.
- **App Privacy:** stays "Data Not Collected" (fingerprints live in the user's own iCloud; the
  developer can't read them; camera photos never leave or persist). Reasoning recorded in
  `app-store-release.md` § 5; Carlos confirms, as for BYO AI.
- **Privacy manifest:** re-check `NSUbiquitousKeyValueStore` against Apple's current
  required-reason list; file timestamp reasons already declared on iPhone. The Mac ships none.
- **Export compliance:** hashing is not encryption; `ITSAppUsesNonExemptEncryption` unchanged.
- **Review notes:** add the Scan sentence (scan §3.7) and one line on the KV store fingerprints;
  never name Dropbox, Google or Microsoft as integrations in metadata.
- **Accessibility Nutrition Labels** in App Store Connect: review VoiceOver (rotors), Larger Text,
  Increase/Differentiate contrast answers once the build is final.
- **Screenshots:** iPhone only, portrait set still valid; new screenshots are optional.

## Golden re-records

- `RenderGoldenTests` / `golden.txt`: **once**, end of Build 2, own commit, before/after
  screenshots, covering Builds 1 and 2. Never to make a refactor pass. If the local macOS version
  changes mid-round, the golden skips; re-record on the new OS from a known-good commit.
- `ExportParityTests` (`mac-expected.json`): own commit after the golden (PDF and print carry the
  new checkboxes, header, tables and Next).
- Nothing else is a golden. Slides must leave the Read golden unchanged.

## Localization (six languages)

- Catalogs touched: package `Localizable.xcstrings` (key rows, preset titles, tint names, controls),
  `Lineform/Localizable.xcstrings`, `LineformiOS/Localizable.xcstrings`, `Lineform/InfoPlist.xcstrings`
  (unchanged), new `LineformiOS/InfoPlist.xcstrings` (camera), `Lineform/AppShortcuts.xcstrings`
  (Mac picks up the four phrases).
- Shared English text reuses the same key; package keys moved with `scripts/move-strings.py`;
  `xcodebuild clean` after changing the package catalog.
- Hot spots: "Lineform announcements" (natural word per language, German length), the key's
  90-character ceiling, preset names, Workspace Folders hint, Scan plurals, "Slide %lld of %lld".
- German is the fit check (release plan UI audits).

## Owner-only steps (Carlos)

- Simulator Reviews A and B, and the go-ahead to push.
- Scan on his iPhone (TestFlight); the Simulator has no document camera.
- Second Apple account test: a friend edits a file in a shared iCloud folder → a dot and the name.
- Dropbox: whether it fills "last edited by", and Dropbox / Working Copy workspaces, including
  leaving mid-edit (he has no Dropbox today; the design doesn't depend on it).
- AppleVis directory listing (Mac and iPhone), after the rotors ship.
- Yes to publishing the "Use with agents" page and the public skill repo.
- Yes before App Review submission and public release.
- Optional: delete or keep "Lineform share test" in iCloud Drive (keep it for the second-account
  test).

## Open items for Carlos (from the spec cross-check) — all decided 2026-11-27, see the record's
## "Calls made from the build plan's cross-check": 1 darken, 2 keep, 3 keep, 4 keep (parity), 5 drop, 6 keep, 7 fixed

1. **Dot colour.** The change-marks spec darkens the approved light dot `#E0A100` (2.27:1 on white)
  to reach 3:1. That changes an approved colour.
2. **What the iCloud key-value store holds.** The record says hashes only, of what Lineform saved.
  The spec also stores each file's size and modification date (so undownloaded files can be
  checked without downloading) and a synced "seen" set (hashes of files you opened, so reading on
  the Mac clears the iPhone dot).
3. **Workspace copy and defaults.** The Mac note names Google Drive and OneDrive as working
  (their Mac apps give real folders), unlike the record's "single files only"; existing Mac
  workspace users start with the switch on; on iPhone the "what works" copy is a VoiceOver hint
  only (matching Settings rows), so sighted users see it only in the help page.
4. **Mac Spotlight indexing** of notes is in the small-builds spec but not in record item 15.
5. **Mac Read aloud "Follow"** is a new Edit ▸ Speech item (the Mac has no pill to tap).
6. **Themes sheet sideways.** Landscape Read keeps landscape under the Themes sheet; the word menu
  turns upright. Check the rotation feel in Review B.
7. **Record leftover.** The record's "Colours approved" line still lists the squiggle
  `#EC4A73` / `#FF6F94`, which the squiggle decision above it dropped.

## Spec fixes made while writing this plan (2026-11-27)

- `change-marks-design.md`: squiggle decided (Apple's own look on both apps; Mac unchanged; iPhone
  in Apple's standard red); pinker colour removed; "Still open" now empty.
- `slides-design.md`: §5.2, Decided 1 and the gate test now keep the word menu and its pages
  (Files, Settings) upright, matching Carlos's words, the spec's own §10 and the scan spec. The
  Themes sheet over Read still turns.
