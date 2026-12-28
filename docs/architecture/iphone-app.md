# iPhone app

The iPhone app is the `LineformiOS` target in `Lineform.xcodeproj`. It shares the App Store
listing, bundle identifier (`com.lineform.app`), version and build number with the Mac app, and
links the same `LineformCore` package. Minimum iOS: 26.0. iPhone only
(`TARGETED_DEVICE_FAMILY = 1`); Mac Catalyst, "Designed for iPhone" on the Mac and visionOS are
all off, so the iPhone build of `com.lineform.app` can never run on a Mac.

This page covers roadmap step 3 (shell and files), step 4 (Write mode), step 5 (Read and
Preview, with the Write/Read/Preview switch), step 6 (the Menu sheet, since replaced by the word menu), step 7 (the Styling
sheet), step 8 (the selection row, the comment field, AI actions with their review, and
whole-document AI), step 9 (History and History sync), step 10 (export, print, share and read
aloud), step 11 (first run) and, from step 12 (polish and release), the performance budgets,
Check for Updates, announcements, the review prompt and App Intents. The rest arrive in later
steps.

## At a glance

This summary was the "iPhone app (LineformiOS)" section of `AGENTS.md` until 2026-12-09.
It overlaps the sections below; where they differ, the section below is the detailed record.

Sources are in `LineformiOS/`, tests in `LineformiOSTests/`. Portrait only, except Read and
slides (owner, 2026-11-27; `OrientationGate`).

- **Scheme and tests.** The shared `LineformiOS` scheme runs `LineformiOS.xctestplan` by default:
  `xcodebuild test -project Lineform.xcodeproj -scheme LineformiOS -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5'`.
  That everyday plan is the unit tests in English, with no UI tests and no performance suites.
  `LineformiOSRelease.xctestplan` (`-testPlan LineformiOSRelease`) runs only the slow suites:
  the UI accessibility audits in German, plus `PhonePerformanceBudgetTests` and
  `StylingPerformanceTests`. German is used because it is the longest of the six languages: if a
  label fits in German, it fits in every other language. `PhoneCatalogCompletenessTests` checks all six
  translations in the everyday plan. Run the release plan only before a TestFlight or App Store
  build, on a simulator with no leftover test documents.
  CI only builds these tests (`build-for-testing` for `generic/platform=iOS Simulator`). The Mac
  scheme and its archive never build the iOS target. Never link `LineformCoreTestSupport` into
  `LineformiOSTests`.
- **Debug has no iCloud.** `LineformiOSDebug.entitlements` is empty, the same rule as the Mac's
  Debug. Debug builds and tests always save to the on-device folder (On My iPhone › Lineform).
  Only Release carries CloudDocuments for `iCloud.com.lineform.app`. Do not add iCloud to Debug.
  Tests inject a temporary save folder and never touch the real container.
- **Autosave.** `AutosavePlanner` decides every save. A new document saves as soon as it has
  text, named from its first line; an Untitled document with nothing typed creates no file.
  While the name follows the first line, editing that line renames the file; a user rename or an
  opened file is never renamed automatically. Saves run 1 s after the last keystroke, at once on
  `scenePhase` `.inactive` or `.background` inside a background-task assertion, and before another
  document replaces this one. There is no "Not saved" state and no Save / Don't Save prompt. If
  that save fails, the current document stays (its text is never replaced) and a small calm notice
  shows. An open file deleted elsewhere, or moved into a Trash folder, keeps its text on screen and
  is never written back; the next change saves it as a new document. A new file is created with a
  non-replacing write. Every open reads off the main thread; a file with no local copy is downloaded
  first (the current document stays until the new text is in hand; an iCloud download error or 30 s
  ends the wait with a notice, and every exit of the open clears `downloadingName`), and an outdated
  local copy opens at once while the newer version downloads. Becoming active re-reads the open file
  (`reconcileWithDisk`). A reload read that a save overtook is read again, never applied stale. After iOS ends the app, `@SceneStorage` reopens the open file from its
  bookmark.
- **TextKit 1.** The editor is `UITextView(usingTextLayoutManager: false)`, matching the Mac
  editor's TextKit 1 stack. Do not switch it to TextKit 2.
- **Spell check.** The system checker is off (`spellCheckingType = .no`); `SpellCheckPass` runs
  `UITextChecker` over `MarkdownSpellCheckRegions.checkableRanges` of the visible window plus
  2,000 characters, 0.4 s after typing and after a scroll, never during marked text. Underlines
  are drawn by a shape layer and never stored in the text. Like the Mac's path it must never call
  `MarkdownWritingToolsProtection.ignoredRanges` or `MarkdownRangeAnalyzer.ranges(in:)`;
  `SpellCheckTests.testSpellPassIsScopedRatio` guards it. Writing Tools is `.none`, as on the Mac.
- **No stored property with a default on `LineformTextView`.** UIKit builds it through the
  `textViewUsingTextLayoutManager:` factory, on which Swift's property initializers never run and
  memory is zeroed instead (a `let spellCheck = SpellCheckPass()` read as nil and crashed; an
  optional `CGPoint` read as `(0, 0)`, not nil). Put new state in `LineformTextView.State`, the
  one object made on first use, behind a computed property. `EditorConstructionTests` reads every
  value through each init path.
- **Image paste.** A pasted or dropped image is a PNG (`UIImage.pngData()`) written with a
  coordinated, never-overwriting write into `images/` beside the document, named by
  `ImageFileNaming`, with its link on its own line (`ImageInsertionText`). A string on the
  pasteboard always pastes as text in `paste(_:)`; `paste(itemProviders:)` (paste and drop)
  decides from its providers only. A document never saved is saved first (`OpenDocument.flush`);
  if that fails, nothing is inserted. Never write an image outside the document's own folder or
  the save folder: when that folder is not writable, insert nothing and show the short image
  notice (no Application Support fallback). An image lands only in the document that was open
  when its paste or drop started. Image-only lines never name a document (`DocumentNaming`).
- **Write, Read and Preview.** `ModeSwitch` (the Mac's segmented control, value for value) floats
  at the top centre with no bar; the mode lives in `@SceneStorage("displayMode")`. A switch keeps
  the top paragraph (`ModePositionKeeper`, 14 pt top probe). Read is `LineformReadView`, a
  non-editable TextKit 1 `UITextView` that always renders with real `RenderDisplayMetrics` (the
  view's `displayScale`, the window's height), never the placeholder default. Read edits the
  document only through checkboxes and Reconnect, applied by the always-mounted editor as one
  ranged edit with its own undo, then `OpenDocument.edit(_:)`: ONE undo history in every mode, and
  ⌘Z or shake undoes a Read edit in Write, Read or Preview. A checkbox toggle or a Reconnect pick is
  refused when the text changed since the render, and Copy never edits. Preview is the editor over Read; linked scrolling copies the
  inset-normalised distance from the top, clamped, with an echo guard and no block mapping.
  Images load only from the document's folder or a Reconnect pick. Details:
  "Write, Read and Preview".
- **First run.** On first launch only (`FirstRunGate`, per-device flag
  `LineformiOSFirstRunCompleted.v1`, set when the writer reaches the document), `FirstRunOverlay`
  shows the Mac's `FirstLaunchIntro/` wordmark writing itself, a little above centre
  (`FirstRunLayout.welcomeLiftFraction`, 5 %; referenced, not copied; file URLs only, no network),
  then Get Started; that shrinks the wordmark to the top and brings in the four points and Start
  Writing (`FirstRunCopy`, the one place the copy lives), which opens the blank page WITHOUT the
  keyboard. Nothing advances by itself. iPhone-only page changes go in through `FirstRunLineView.pageAdjustmentScript` and
  `window.lineformIntro*` values the intro treats as absent on the Mac, so the Mac's intro is
  unchanged. Scene-storage recovery wins over it, and the launch call site skips it under XCTest.
  WebKit stays in the iPhone target, never in the package.
- **Keyboard at launch** (owner, 2026-12-02). A launch onto the blank page in Write raises the
  keyboard with the caret in the page (`LaunchKeyboard`, decided once per launch); a reopened or
  opened document, Read or Preview, and a first-run launch never do. What's New and announcements
  show first. Details: "Launch and scene restoration".
- **Styling sheet.** The word menu's Themes opens `StylingSheet` (the "Aa" button is gone), the Mac's
  Reading Experience panel with the same controls, order, ranges and wording
  (`ReadingExperienceControls` in the package is the one definition both read). It writes only
  through `ReadingProfileStore` (per device). While a slider is held (`StylingDrag`), the editor
  skips the reading assists and the Read view skips rendering: on 1 MB they cost about 0.64 s and
  1.2 s per change. Both catch up once when the drag ends. Details: below,
  "Styling sheet".
- **History.** The word menu's History page (listed only when the document has history; tapping a
  passage opens it) and Replace With… (the selection row, its one entry point) enter History mode: read-only editor, passages on a
  wash drawn by `CAShapeLayer`s behind the text (never text attributes; the Mac's receded ink is not
  drawn — phone exception), tap selects the innermost passage, ← / → / Esc on a hardware keyboard,
  and `HistoryCard` at the bottom: the mockup's one-line bar ("Version 2/2", round ‹ ›, Done as an
  ink pill), the available levels as tabs above it only when there is more than one, and "Type a
  replacement" only in a Replace With… session (`offersReplacementField`); no version list, no
  Delete; the version line is adjustable and carries the passage actions for VoiceOver. The store is
  the Mac's router, made lazily (`LazyHistoryStore`: nothing at launch). Details:
  "History".
- **Word menu.** One ⋯ button (`MoreButton`) opens `WordMenu`, a full-screen overlay (never a
  sheet) on the Mac's modal field wash (`WordMenuPalette` from `ChromeWash`, the one definition the
  Mac's ⌘K field uses: the theme's hue and two diagonals in light, one near-black wash for every
  dark theme; never on the document screen): Files, Outline, Markdown Basics, Themes,
  Settings, Export & Print, Read Aloud, History (only with history), Connect Your AI, About
  Lineform. It is a slide-over (owner, 2026-11-26, `mockups/popover-and-split.html`,
  `MenuSlideOver`): the page card shrinks to 90 % and slides right, leaving an 84 pt strip (tap or
  drag it to close), the words behind it; a section opens INSIDE the card, which slides back over
  the words ("page becomes it"); Themes, Read Aloud and History bring the page back first, then
  act. One fast spring for every move (`MenuSlideOverMotion`, none under Reduce Motion) and a
  light haptic at an open and a section's choice. Nothing on the open path may walk the document
  text (`WordMenuTiming`, `WordMenuStatusCounts`, `MarkdownEditor.Coordinator.knownText`). The
  words have no corner button; in a section ← sits bottom left and the round page button bottom
  right goes straight back to the document (owner's option A in `mockups/back-to-document.html`).
  NEVER clip the page card (or the AI split's page): a clip on the document screen breaks the
  editor's safe-area inset (the text jumps under the mode switch and the switch's glass glitches);
  corners are COVERED instead (`CornerFillets`, the split's `OutsidePage`); the name in the status line is tappable and offers Rename… (Files' rename, so the document follows and stops naming itself from its first line); and
  every page keeps `WordMenuMetrics.bottomClearance` below its last item. A card (Recent, folder,
  search) opens its document INSTANTLY: the menu closes straight to the page, no expansion or
  fade (owner review 3, 2026-11-24). After a card or search result opens a document, a round
  ← (`ResumeMenuButton`, ⋯'s twin at the bottom left, "Back to Files") reopens the menu exactly
  where the writer was (`WordMenuSession`: page, search text and scope, scroll); it fades (0.22 s, glass and
  arrow as one view) after 4 s or at the first keystroke, and never on a timer while VoiceOver runs. Markdown Basics is the
  mockup's grouped cards (name · Markdown · copy), exactly its rows (no label rows, Spelling or
  Search on iPhone); the Themes sheet has no title, says "Reset to Theme", and closes on a tap on
  its grabber or the page above it; Settings is single-line rows with no visible notes (each note
  is the VoiceOver hint): three switches, a Files group ("Show iCloud in Files" only when the
  iCloud container resolves, Show Hidden Folders, Sort folders by, Workspace Folders with its
  rows and Add Folder… while on) and "Clear Version History" last on its own (same wording on the Mac). Export & Print is exactly the mockup: Export PDF… / HTML… /
  Markdown…, Share…, Print…, Convert — no icons, no Paper Size, Styled PDF, Rich Text or Save As.
  Menu rows carry an icon only where the mockup draws one. The small words are 40 pt rows with
  44 pt targets; an empty, file-less page's status line is just "Untitled". The caret and selection
  handles are the highlighter's blue (`HighlighterSelection.caretColor`, both apps); the AccentColor
  asset makes untinted system controls Lineform blue (Preview's link button and the sliders keep
  system blue).
  Pages reach the editor only through `EditorCommands`, each command ONE undo step. Files rename
  and moves between iCloud and On My iPhone are coordinated (`.forMoving`; Trash coordinates itself), never replacing,
  unlike the Mac (ruling in `docs/architecture/files-sidebar.md`); Trash is `trashItem` only, and
  nothing is scanned until Files or a file search is on screen. Find & Replace lives in Files'
  search (never a bar on the page), in option C's one white card (field and replace row inside, a
  fixed 40 pt field, no clear button): its scope button picks All documents (cards) or the open
  document by its file name (count, ↑/↓, matches as rows, Replace / All through `EditorCommands`,
  Replace All one undo step); replace never reaches another file. Files shows only the search, "iCloud", "On My iPhone"
  and, while Settings › Workspace Folders is on, each Workspace Folder (each with its folders, its own documents as cards and a Lineform-blue round "+" making a document there; an empty root shows no empty-state text), then Recent — no Open from Files…, no New Folder. On My
  iPhone always shows beside iCloud, and New Document in a folder saves there
  (`OpenDocument.newDocument(in:)`). Convert to
  Plain Text / Markdown is the Mac's state machine verbatim (`TextFormatConversion`), through the
  editor. Check Document Now (Spelling in the Aa Format sheet, `FormatPanel`; no longer in Settings) is the only
  whole-document spelling pass, and is never scheduled. Settings are per device under the Mac's `Lineform.settings.*` keys (`AppSettings`);
  Automatic Dark Mode applies the Mac's Quiet mapping from the trait collection's
  `userInterfaceStyle`. Every menu ink is measured (`WordMenuTests.testPaletteContrast`). Details:
  "The word menu".
- **Scan** (iPhone only). Where the document camera works, every Files + is a Document / Scan
  pop-up; Scan reads the pages on the phone (Vision `RecognizeDocumentsRequest`), never writes a
  photo, and saves one basic Markdown note in that folder through the New Note path, opened in
  Read. Details: "Scan (the + pop-up)".
- **Slides.** ⋯ ▸ Present (after Read Aloud, listed from `SlidesAvailability`'s cached background answer: nothing on the menu's open path walks the text) opens `SlidesView` full screen; it may turn sideways. `OrientationGate` is the one rule for orientation: Read and slides turn, the word menu and all its pages, first run and every other sheet stay upright.
- **Export, print, share, read aloud.** Same content as the Mac (`ExportContent`); `PhonePageLayout`
  paginates, and a line taller than the page never ends pagination or drops content (pictures are
  scaled to the page; any other tall line gets its own scaled page). UIKit calls
  `PhonePrintRenderer`'s `numberOfPages`/`drawPage` OFF main: never hop to main there; render on
  main beforehand. `OpenDocument.onDocumentSwap` is the only place read aloud stops on a swap.
- **Writing bar, the AI sheet and AI.** The selection row is the writing bar (owner, 2026-12-02;
  `SelectionRow`, `SelectionController`): a floating Liquid Glass pill, as in Notes (52 pt,
  10 pt from each side, 8 pt above the keyboard), that is the editor's `inputAccessoryView`
  (`FormatBarAccessoryView`), so it rides the keyboard. Items are spread evenly, every target at
  least 44 pt, menus are native SwiftUI `Menu`s. It holds Ask (connected only), Aa, then by state:
  typing: List, Table, paperclip (Add Photo, Take Photo, Add File, Add Scanned Text); a selection:
  B, I, Link, Replace (Replace With…, Another Word); the caret on a table row: Edit Table, Tidy
  (2026-12-27; + Row and + Column moved into the sheet). A settled selection raises it (0.35 s); while the editor has the SOFTWARE keyboard up it
  shows for a caret too (it goes with the keyboard; a hardware keyboard alone raises none; nothing
  about it changes while an input method composes). With a caret, Ask opens the AI sheet for the
  whole document (`askAIForWholeDocument`, `WholeDocumentAIPolicy`); each command is ONE undo
  step. The ⋯ button and the Read Aloud pill float just above the bar. Aa opens the Format sheet
  as Notes does (`FormatSheetController`: keyboard and bar go, Apple's sheet with the system ✕, as
  tall as its contents: Heading 1–6 and Body at their sizes, B I S Code, Quote Link Spelling). It
  never changes the system edit menu, and the app's own selections never raise it. Ask AI opens
  the AI split (`AISplit`, owner, 2026-11-26: the page becomes a rounded top card on a black seam,
  `AISheetView` is the card under it; the keyboard goes down as it grows; a grabber only, drag up
  to a sheet, down to close; while the writer types to the AI the choices go, the box grows and the
  card sits on the keyboard with 14 pt around the field; a liquid melt only during the move), the
  Mac drawer's conversation; the comment field is no longer opened. The card is never gone while
  its decisions are needed: it cannot be dragged closed while a request runs or a suggestion waits
  (`AISheetView.locksDismissal`), it is brought back if a request starts without it, and a review
  ends if it goes by any other path.
  The review is `AIReviewOverlayTextView`, a read-only overlay with an EMPTY undo manager, and the
  editor refuses every edit path while `isAIReviewActive`; the decisions are the sheet's. Each
  accept is ONE undo group through `applyRuleEdit`. The word menu's Connect Your AI ▸ Ask AI… sends
  the whole document through the shared `WholeDocumentAIPolicy` (confirm above 1,500 words, refuse past
  `AILimits` before the Keychain is read). History is the document's `PhoneHistoryController`
  (`AIHistoryRecording`), the one `SelectionController.aiHistory` assignment in `DocumentScreen`:
  AI is off in History mode, entering History ends a review, and History records once when a review
  ends (abandoning records nothing), as on the Mac. Details: "The
  selection row and comment field" and "AI actions and the review", and `editor-behavior.md` § The
  AI drawer and sheet.
- **Updates, announcements, review prompt, App Intents** (`LineformiOS/Integration/`). The word
  menu's About Lineform ▸ Check for Updates… is the Mac's command (`PhoneUpdateCommand`): only on a tap, one at a
  time, and the lookup reads the iPhone's listing (`entity=software`, `kind` "software" only — the
  store answers with the Mac entry until an iPhone build is listed, and that is "couldn't check").
  Announcements are the Mac's store rules (`PhoneAnnouncementStore`: the switch gates the request,
  once a day, checked when the scene becomes active, NEVER under XCTest at that call site), shown
  as a small one-time sheet on the plain sheet surface, with no icon, only when the page is idle
  (never over first run, the word menu, History, an AI review or the keyboard). The review prompt is the Mac's policy
  (`PhoneReviewPromptStore`, use = `OpenDocument.onConfirmedWrite`; the app's store is inert under
  XCTest). New Lineform Note and Open in Lineform route through `OpenDocument` (`PhoneIntentRouter`,
  attached after `prepare`); `AppIntents.framework` stays LINKED in the iPhone target too, and
  `PhoneAppIntentsTests` asserts `Metadata.appintents`.
- **Accessibility.** Every quiet chrome ink comes from `PhoneInk` (AA through `Theme.readableInk`,
  measured by `PhoneInkContrastTests`), or on the word menu's wash from `WordMenuPalette` (the
  same `readableInk`, measured by `WordMenuTests`), never a bare `.opacity`/`.secondary` on text. Document text
  follows the reading profile and never tracks Dynamic Type; all chrome does. Anything drawn and
  hit-tested needs a non-visual path (custom actions or a rotor), and nothing a VoiceOver user
  needs dismisses itself on a timer. `LineformiOSUITests` runs `performAccessibilityAudit()` in the
  release plan only (CI only builds it). Details: "Accessibility".
- **Strings.** iPhone strings live in `LineformiOS/Localizable.xcstrings` (six languages), reusing
  the Mac's translation for the same English text. `LocalizationSourceSweepTests` scans
  `LineformiOS/` against that catalog. No iPhone string names a Mac or a sidebar
  (`SettingsTests.testNoMacOrSidebarWordingInIPhoneStrings`); package text that differs by
  platform (`MarkdownReference`) uses `#if os(iOS)` with its own keys, and the Mac's text stays
  byte for byte.

## Each app stands alone

No iPhone copy mentions or assumes a Mac. There is no account and no sign-in. iCloud being off is
a fully working state, never an error or a prompt.

## Target, scheme and tests

- Sources: `LineformiOS/` (`LineformiOSApp`, `DocumentScreen`, `OpenDocument`, `AppSettings`;
  `Menu/`: `WordMenu`, `WordMenuItem`, `WordMenuChrome`, `EditorCommands`, `FilesStore`,
  `FilesSection`, `FolderView`, `FilesSearchResults`, `OutlineSection`, `BasicsSection`,
  `SearchController`, `SettingsSection`, `ExportPrintSection`, `AboutSection`, `SaveAsPicker`;
  `Editor/`: `MarkdownEditor`, and `LineformTextView` in `LineformiOSTextView.swift`; `Read/`:
  `LineformReadView`, `ReadViewRepresentable`, `ReadOverlayButtons`, `PreviewSplit` and
  `LinkedScroll`; `Chrome/`: `ModeSwitch`, `ModePositionKeeper`, `MotionPolicy`, `PhoneInk` and
  `HeadingFlash`; `Styling/`: `StylingSheet`, `StylingPresetCard`, `StylingRows` and
  `StylingDrag`; `Integration/`: `PhoneUpdateCheck`, `PhoneAnnouncementStore`,
  `PhoneAnnouncementCard` (the announcement sheet), `PhoneReviewPrompt` and `PhoneAppIntents`. Every name
  differs from the Mac sources' file names), with its own `Info.plist`, `Localizable.xcstrings`
  (six languages) and entitlements.
- Tests: `LineformiOSTests/`, hosted in the app, run by the shared `LineformiOS` scheme through
  `LineformiOS.xctestplan`. Never link `LineformCoreTestSupport` into this target.
- UI tests: `LineformiOSUITests/` (`PhoneAccessibilityAuditUITests`), a UI testing bundle that
  launches the app; it is in the same test plan. See "Accessibility", Tests.
- Run them on a simulator:

  ```sh
  xcodebuild test -project Lineform.xcodeproj -scheme LineformiOS \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5'
  ```

- CI builds the target's tests for the generic simulator (`build-for-testing`), because the
  runner's simulator names are not fixed. Run the tests locally.
- The Mac scheme and its archive do not build the iOS target.

## Signing and iCloud

- **Debug carries no iCloud entitlement** (`LineformiOSDebug.entitlements` is empty), the same
  rule as the Mac's `LineformDebug.entitlements`. Debug builds and tests therefore always save to
  the on-device folder, sign ad hoc on the simulator, and can never touch the production
  container. Do not add iCloud to Debug.
- Release (`LineformiOS.entitlements`) carries CloudDocuments for `iCloud.com.lineform.app`.
- `DocumentFolderResolver` picks the save folder: `<container>/Documents` (the same folder the
  Mac's Files sidebar shows as iCloud) when the container resolves, otherwise the app's own
  `Documents` folder. `live()` asks for the ubiquity container, so call it off the main thread;
  `OpenDocument.prepare` does.
- The on-device folder appears in the Files app under On My iPhone › Lineform
  (`UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`).
- No test touches the real container: tests inject a temporary folder.
- **Release resources.** `LineformiOS/PrivacyInfo.xcprivacy` (no tracking, no collected data;
  required reasons for UserDefaults and file timestamps) ships in the app's Resources; the Mac
  ships none. `PhoneReleaseResourceTests` pins it with the Info.plist submission keys, the ATS
  rule, the absence of usage descriptions, the icon, and one version and build across the Mac,
  Quick Look and iPhone targets. Release steps: `docs/release/app-store-release.md` ▸ iPhone.

## Editor: TextKit 1

`MarkdownEditor` (SwiftUI) wraps `LineformTextView`, a `UITextView(usingTextLayoutManager: false)`.
TextKit 1 is deliberate: the Mac editor and its AI review overlay are TextKit 1, and the later
Write-mode features port from the Mac's `NSLayoutManager` code. Matching the Mac keeps the two editors laying out line
for line alike. Do not switch it to TextKit 2.

- **Reading profile.** `LineformTextView.profile` applies the base attributes
  (`MarkdownTextStyle.baseAttributes(for:)`) over the whole document, the typing attributes, the
  page colour, the caret and selection handles (`tintColor`: the highlighter's blue, #2F6BDE on
  light, #6F9BFF on dark, `HighlighterSelection.caretColor(for:)`; the Reading Ruler keeps the
  theme's ink), and the column
  insets from `EditorReadingLayout` (`profile.columnWidth` centred, never under
  `profile.marginWidth`; 20 pt top and bottom). The profile comes from the per-device
  `ReadingProfileStore` (`UserDefaults.standard`, never synced), which `DocumentScreen` observes,
  so a change re-applies without a relaunch.
- **Fonts.** The app copies `Lineform/Resources/Fonts` by reference (the same folder reference as
  the Mac, licence files included) and registers it at launch with `BundledFontRegistrar`. Comic
  Sans is a Mac system font and is unavailable on iPhone.
- **Highlighting** follows the Mac's rules (`docs/architecture/editor-behavior.md`): base
  attributes whole-document, token inks (`MarkdownTokenStyler`) only over the visible range plus
  3,000 characters (`MarkdownTokenScope`). The token pass runs 0.25 s after the last edit, and on
  scroll only when the window is no longer covered. **Every pass is skipped while there is marked
  text**, the typing-delay pass included; a skipped full pass runs once composition ends.
- **Styled Write (2026-12-26).** Write shows headings at Read's size and weight
  (`MarkdownTextStyle.headingFont`, one table for Write and Read on both apps: +11/+6/+3/+1/0/0 pt)
  with half a body line above them, and empty lines at half height. Every styler call passes
  `writeLayout: true`; `MarkdownWriteLayout` decides which lines are headings (≤3 spaces, 1–6 `#`,
  then a space or tab; a bare `#` or `#tag` stays body text, setext stays plain) and skips code
  blocks and front matter. Heading lines carry `.writeLine` (display only). The per-edit check is
  `MarkdownWriteLineTracker` (LineformCore), shared with the Mac so the two can't drift: after
  every edit `fixLineLayoutAfterEdit` re-checks each line the edit touched (a join or split
  included), so `## ` becomes a heading at once, not at the 0.25 s pass. It reads at most 4,096
  characters around the edit (never a 6 MB picture line) and remembers where the code blocks are,
  moving them with each edit (an unclosed last block grows with text typed at its end). A "whole
  check" compares the code blocks before and after and re-checks only where they differ (a fence
  typed mid-note: 14–74 ms on 1 MB). It runs when the edit touches a fence or `---` line before or
  after (only each line's first 64 characters are read), for a paste over 2,000 characters, undo,
  redo, History, the first edit after opening, and any edit `noteLineLayoutReplacing` did not
  announce with its exact range (a drop, an AI accept). `insertText`/`deleteBackward` announce
  too, since a hardware key skips the delegate; a missed announcement only costs a whole check.
  The AI review overlay styles with `writeLayout: true` and its own `WriteEmptyLineLayout`, so it
  lays out line for line like the editor. Empty lines are NOT an attribute: a paragraph style per
  empty line made Japanese 100× slower. `EmbeddedImageFoldLayout` calls
  `WriteEmptyLineLayout.shrink` at layout time (blank lines inside code blocks shrink too). Block
  Spacing sets that height (2026-12-27, both apps; `MarkdownWriteLayout.emptyLineHeight`): a third
  of a body line at 0, exactly the half line at the page default, a full body line at the top, so
  every notch moves Write's paragraph gap. Speed record: `docs/notes/styled-write-speed-baseline.md`.
- **Page defaults.** `PageDefaults` (both apps): line height ×1.3, no letter spacing, 8 pt paragraph
  spacing; the Mac's column is 600 pt, the iPhone's stays 820 (landscape Read and print only). `ReadingProfileStore` drops a saved theme override equal to
  the old page (`ReadingPreset.pageBeforeTightening`), so an untouched page moves to the new one
  and an edited one is kept. With no letter spacing the styler puts kern 0.5 on large embedded
  picture payloads (CoreText lays out a 6 MB base64 line ~5× slower at kern 0).
- **Editing rules** (`LineformiOSTextView+Editing.swift`) use the package's pure rules. Return is
  decided in the delegate's `shouldChangeTextIn` with `"\n"`, never from a raw key event, and
  only with no marked text: `MarkdownListContinuation` continues or ends a list, task or quote,
  and otherwise a CRLF document gets CRLF (`MarkdownLineEnding.inForce`); an LF Return is the
  system's. Tab and Shift-Tab are `UIKeyCommand`s that move between table cells
  (`MarkdownTableEditing.tabTarget`); outside a table `canPerformAction` declines them, so Tab is
  an ordinary Tab. The Mac's Format shortcuts (⌘1–⌘6, ⌘0, ⌘B, ⌘I, ⌘`, ⌘⇧X, ⌘⇧8, ⌘⇧7, ⌘L,
  ⌃⌘T, ⌃⌘R) are key commands with priority over the system's. The public commands for later
  steps are `insertTable()`, `reformatTable()`, `setHeadingLevel(_:)` and `apply(_:)`.
- **Edit Table** (owner, 2026-12-27, `docs/mockups/2026-12-27-table-grid`, v2). Write keeps a
  table as text the writer can type in; Edit Table on the writing bar is the other way. Nothing is
  drawn over the table. `SelectionController.openTableEditor` reads the caret's table with
  `MarkdownTableGrid.read` (LineformCore; the renderer's table definition via
  `MarkdownTableEditing.locate`, cells split by the renderer's own `MarkdownTableParser.split`, so
  `\|` stays in a cell everywhere) and `DocumentScreen` (`EditTablePresentation`) shows
  `EditTableSheet`: a two-way `ScrollView` over a `LazyVStack` of `LazyHStack` rows, column widths
  measured once from the cells (96–280 pt at the default size, scaled with Dynamic Type up to
  200–320 pt; they only grow while typing), every cell a `Text`. ONE text field, `CellTextField` (a
  stock `UITextField`), is laid over the cell being edited and never leaves while editing: Return
  (`textFieldShouldReturn`) swaps in the next cell's text inside the key press, so a key typed
  straight after Return lands in the next cell. The field, not SwiftUI, owns which cell it is on:
  SwiftUI moves it only when the writer picks a cell (`pickCount`), because during fast Returns
  SwiftUI can hand it an older cell; do not go back to a `TextField` per cell with `@FocusState`
  (it dropped the key after Return) or let `updateUIView` push text. The cell under the field has NO accessibility element
  (not `.accessibilityHidden`, which leaves it listed) and its row is rebuilt when the field moves
  in or out, so VoiceOver finds the cell once. No autocorrection, smart
  quotes or dashes in the field (as in Write: no silent rewrites). + Row and + Column sit under it
  (capped at the first accessibility size, with the large content viewer); row and column actions
  are a `contextMenu` on the `Text` cells and the same actions as VoiceOver custom actions on each
  cell (VoiceOver's activate edits the cell). Medium detent
  for up to 5 body rows and large above, large as soon as a cell is focused; a swipe down is held
  while there are changes. Tables over `SelectionController.tableEditorCellLimit` (2,000 cells,
  header included) are not opened: the writer is told to edit them as text in Write.
  Done → `commitTableEdit` → `MarkdownTableGrid.writeBack`: nothing when unchanged (an untidy
  table is NOT tidied by a Done with no edit); when the table's source changed under the sheet
  (literal comparison), NOTHING is written and the sheet STAYS UP with its edits and an alert:
  Copy Table (the grid as Markdown to the clipboard), Discard Edits, Keep Editing. Otherwise ONE
  `applyRuleEdit` over the table's own range, aligned as Tidy writes it. Kept: the indent, colons
  per column, the line ending in force, a leading BOM (outside the range), ragged rows' extra
  cells (the grid is as wide as the widest row), NFD text. A typed `|` is written `\|`; a line
  break in a cell becomes a space. A table with a backtick anywhere is never opened in the grid
  (GFM splits on pipes inside code spans; Tidy refuses the same tables): the writer is told to
  edit it as text. The caret returns to the row it was on; the keyboard comes back if it was up.
- **One edit path.** Every rule edit goes through `applyRuleEdit`: one localized
  `replaceCharacters` (a whole-text `MarkdownEdit` is reduced to the span between its common
  prefix and suffix), one undo step, then the delegate's `textViewDidChange` so `OpenDocument`
  autosaves. An edit that changes nothing registers no undo step and posts nothing.
- **Reading assists** (`LineformiOSTextView+ReadingAssists.swift`) follow the profile's
  `readingRulerEnabled` and `typewriterModeEnabled`, with the current line from
  `ReadingAssistRangeResolver.focusRange(…, mode: .currentLine)`. The **Reading Ruler** is a band
  of the tint colour at alpha 0.12 over the line's enclosing rects (every visual line of a wrapped
  line), widened to the column and outset 6 × 2 pt like the Mac's. It is a plain view kept as the
  text view's lowest subview, behind UIKit's text view, so it never covers a glyph and never
  touches the text storage. **Typewriter Mode** centres the caret's line fragment with
  `setContentOffset(TypewriterScroll.origin(…), animated: false)` after each selection change and
  edit, never while there is a selection (a handle being dragged holds the page still; centring
  resumes when it collapses to a caret); turning it off scrolls back to where the page was when it
  came on, and it waits while the keyboard animates. Two UIKit facts shape it: TextKit 1 layout here is non-contiguous, so the
  prefix up to the caret is laid out first (only past `firstUnlaidGlyphIndex()`), and a scroll
  past the laid-out content is put back once while UITextView grows `contentSize`, so it is set
  a second time.
- **Spell check that skips code** (`SpellCheckPass.swift`, `LineformiOSTextView+SpellCheck.swift`).
  The system checker, autocorrection and smart quotes, dashes and inserts are off, as in the
  Mac's `configureForMarkdownEditing`. `SpellCheckPass` runs `UITextChecker` on the main actor
  over `MarkdownSpellCheckRegions.checkableRanges` of the visible range plus 2,000 characters
  (snapped to lines), so fenced code, inline code, front matter, math and link or image
  destinations are never flagged. It runs 0.4 s after the last edit and after a scroll, never
  per keystroke and never while there is marked text. The language is the keyboard's primary
  language; when it has no `UITextChecker` dictionary (the emoji keyboard), the first preferred
  language that has one; with none, nothing is checked. Each misspelling gets a 1.5 pt dotted
  red line (`systemRed` resolved for the theme's own light or dark, `Theme.usesDarkChrome`, not
  the system appearance), stroked by a `CAShapeLayer`
  above the text from TextKit 1 line fragments; nothing is written to the text storage, so copy,
  paste and the saved file never see it. An edit that touches a misspelling drops its underline
  at once, and one before it shifts it. On a misspelling the edit menu
  (`textView(_:editMenuForTextIn:suggestedActions:)`) leads with up to five guesses, then Learn
  Spelling (the system dictionary) and Ignore Spelling (this document's checker). A guess goes
  through `applyRuleEdit`: one undo step, and autosave sees it. Never call a whole-document pass
  from here; `testSpellPassIsScopedRatio` gates it at 4× on the Mac's 730 KB corpus.
- **Highlighter selection** (`LineformiOSTextView+Highlighter.swift`; shape, colour and Increase
  Contrast in `editor-behavior.md`, "Highlighter selection"). UIKit draws the selection through the
  text view's `UITextSelectionDisplayInteraction`; its `highlightView` is public and settable
  (iOS 17+), so the editor installs `HiddenSelectionHighlightView` — hidden, draws nothing, and
  reports each new set of selection rects so the strokes follow UIKit's own updates. The caret
  (`cursorView`), grabber handles, loupe and edit menu stay the system's, tinted the highlighter's
  blue (`tintColor`, owner review 2, 2026-11-24; the Read view's handles too). The strokes are
  `CAShapeLayer`s (one per line; one shape under Increase Contrast) in `HighlighterSelectionView`,
  a subview BEHIND the text (above the Reading Ruler and History's wash), built from TextKit 1
  line fragments of the VISIBLE part of the selection only: Select All on 1 MB draws one screenful
  (`PhoneHighlighterSelectionTests`). Redraws come from the selection change, the hidden view's
  rects, a scroll (`layoutSubviews` when the origin moved while something is selected), a theme
  or contrast change, and the focus; a caret with nothing on screen asks for nothing. Like UIKit's
  own fill, the strokes show only while the editor is first responder. Nothing reaches the text
  storage. If a future UIKit stops exposing the interaction, the system fill stays and no stroke is
  drawn (never both). Read keeps the system selection.
- **Writing Tools** is off (`writingToolsBehavior = .none`, results limited to plain text and
  lists, as on the Mac), and the delegate's `writingToolsIgnoredRangesIn` returns
  `MarkdownWritingToolsProtection.ignoredRanges`, so the protection holds if it is turned on.
- **Image paste and drop** (`LineformiOSTextView+ImagePaste.swift`). The text view sets a
  `pasteConfiguration` for images and overrides `paste(itemProviders:)` and `paste(_:)` (the edit
  menu and ⌘V); a `UIDropInteraction` takes drag sessions that carry an image and no text, so a
  text drag keeps the system's text drop. In `paste(_:)`, while the pasteboard has a string, the
  ordinary text paste runs: a string never takes the image path (the Mac's rule).
  `paste(itemProviders:)` decides from its providers alone, never from a pasteboard, because a
  drop arrives there too and has none. Every provider starts loading at once (a drop session's
  providers are only good during `performDrop`); only the inserts run one after another. Each
  image is decoded and
  re-encoded with `UIImage.pngData()` off the main thread, then written with a coordinated
  `.withoutOverwriting` write to `<document folder>/images/<name>.png`. The name is
  `ImageFileNaming`'s (the item's suggested name, else `image`, sanitized and uniqued as
  `image-2.png` and so on); a name taken at the last moment is uniqued again, never replaced.
  The link (`ImageLinkRewrite.markdownDestination`) goes in on its own line at the start of the
  caret's line (`ImageInsertionText.insertingOnLine`, keeping CRLF) through `applyRuleEdit`, so
  it is one undo step and autosave sees it. The folder comes from `OpenDocument`, the editor's
  `ImageInsertionHost`: the open file's folder; for a document never saved, `flush` first
  creates its file through the autosave rules, and if that fails nothing is written or
  inserted and the save-failed notice shows. A blank document has nothing to be named from, so
  it gets the save folder, and the save right after the link creates its file there. Nothing is
  ever written outside the document's own folder or the save folder. When the image cannot be
  written there (the folder is not writable, as for a file opened from another provider where
  only the file is in scope), nothing is inserted and a short notice ("Can't save images beside
  this document.") shows for a few seconds; there is no fallback folder, because a link to an
  absolute path in the app's container would not travel with the document. An image lands only
  in the document that was open when its paste or drop started (`imageInsertionDocumentIdentity`,
  bumped when another document takes this one's place); otherwise its PNG is removed and nothing
  is inserted.
- **Pictures in Write** (`LineformiOSTextView+EmbeddedImages.swift`, spec
  `docs/superpowers/specs/2026-11-30-embedded-images-design.md`). Every base64 `data:image`
  destination is folded into a chip ("image1 · PNG · 84 KB"), display only: the layout manager's
  delegate (`EmbeddedImageFoldLayout`, the only `NSLayoutManagerDelegate` on the editor) makes the
  payload's first glyph a control glyph (`.whitespace`, as wide as the chip, one body line tall) and
  the rest `.null`, and `EmbeddedImageChipsView` draws the chip behind the text for the visible
  lines. Always one glyph per character (handing TextKit fewer glyphs makes it call again per
  character). A payload longer than `payloadChunk` (2048) is laid out differently, because millions
  of null glyphs on one line fragment make the typesetter quadratic (6 MB took 14 s to open and
  0.5 s a keystroke): its glyphs are `.whitespace` control glyphs with a zero-width box (`.zeroAdvancement` still
  advances ~0.5 pt a glyph) and a hidden `.lineBreak` every
  2048 characters and on its last character; `shouldSetLineFragmentRect` puts all those fragments
  on the chip's row and starts the fragment after the payload right after the chip. They sit
  between the chip and the rest of the note in glyph order, so drawing would walk them all on
  every redraw: the editor is built on its own TextKit 1 stack (`LineformTextView.makeTextKit1`,
  the same settings `init(usingTextLayoutManager: false)` makes) whose `EmbeddedFoldLayoutManager`
  draws around them. A 7.8 MB note opens in about 7 s in the simulator (CoreText shaping the
  payload's paragraph once); typing on other lines stays a few ms a keystroke. Typing on the
  definition line itself re-lays that whole line, as any edit of a 7.8 MB line does.
  `EmbeddedImageFoldIndex` follows every edit from the storage's `willProcessEditing`
  (line-local, never a rescan); when a fold appears, goes or changes outside the edited range, that
  range is marked edited (attributes) so its glyphs are made again. The caret snaps out of a fold
  in `textViewDidChangeSelection`; Backspace after it (`deleteBackward`) or Delete before it (the
  delegate's `shouldChangeTextIn`) removes its `removalRange` through `applyRuleEdit`, one undo
  step; typing inside is refused. The "Linked ▾" / "Embedded ▾" pill sits at the end of an own-line
  picture's line (`ImageEmbedding.picture(at:in:)`, cached per text generation and line) while the
  editor has focus and the caret is on that line; its one-item menu, the long-press menu's leading
  item and an accessibility custom action offer Embed in Note (≈ size of the data URI, from a
  background `encodeForEmbedding` cached by path + modification date) or Save as File and Link.
  Embed encodes off main and lands only if the line is unchanged; Save writes the embedded bytes
  through the paste path's `writeImage` (its extension from the picture's format, the same notice
  when the folder is not writable, a never-saved document saved first). Each is ONE undo group
  of `applyRuleEdit`s; the linked file is never deleted. Read and Preview draw embedded pictures
  through one `.background` `EmbeddedImageProvider` per Read view, re-rendering once when a big
  decode lands; neither has a pill.
- **Stored properties.** `LineformTextView` comes from UIKit's `textViewUsingTextLayoutManager:`
  factory, on which Swift's property initializers never run: memory is zeroed instead, so a
  class-typed default reads as nil and an optional struct (`CGPoint?`, `NSRange?`) reads as a
  zero value, not nil. All editor state with a starting value lives in `LineformTextView.State`,
  made on first use behind the only stored property (an optional class reference, nil when
  zeroed). `EditorConstructionTests` reads every value through `init(usingTextLayoutManager:)`,
  `init(frame:textContainer:)`, `init?(coder:)` and `make(profile:)`.
- Chrome floats over the text. No bar spans the top of the page; the page colour runs edge to
  edge, and only the container safe area is ignored so the editor still resizes for the keyboard.
- The page colour is drawn under the keyboard too (`.background(... .ignoresSafeArea())`). Without
  it the background stopped at the keyboard's edge and the window's black showed through the
  translucent keyboard and in screenshots. The Styling sheet closes when the keyboard comes up
  (`keyboardWillShowNotification`), and the ⋯ button puts the keyboard away before the word menu
  (and so Themes) opens, so the two never share the screen.
- Text set from code keeps the selection, clamped to the new text, so a live reload does not move
  the caret. Another document is not a reload: when `OpenDocument`'s identity moves on
  (`imageInsertionDocumentIdentity`, read by `MarkdownEditor.configure`), the editor starts at its
  top — caret at 0, nothing selected, offset at the top, reading assists placed for that caret
  (`setDocumentText(_:isNewDocument:)`).
- The page makes room only for the editor's own keyboard (`SelectionKeyboardTracker.pageOverlap`,
  `SelectionController.editorOwnsKeyboard`: the editor or the review overlay it hands the focus
  to is first responder). The AI sheet's field, Files' search and History's field never resize it.
- The keyboard is `.light` on a light theme and `.dark` on a dark one, never `.default` (which
  follows the phone): the editor, the comment field and the AI sheet's field.
- The status bar follows the display theme, not the phone: `DocumentScreen.chromeColorScheme` is
  set as the ROOT view controller's `overrideUserInterfaceStyle` by `SystemAppearanceReader`. Not
  `.preferredColorScheme` at the root: in the app that lands on the window scene's trait overrides,
  and Automatic Dark Mode could then never see the phone switch (measured). The phone's own style
  (`SystemAppearance`) is read from the screen whenever the window's style changes.

## Write, Read and Preview

Roadmap step 5 (plan `2026-11-21-iphone-read-and-preview.md` in the Lineform-mobile planning
folder). The three modes are the package's `EditorDisplayMode`, the same values and titles as the
Mac.

### The mode switch

- `ModeSwitch` (`Chrome/ModeSwitch.swift`) is the Mac's `EditorModeSegmentedControl`, value for
  value, kept as statics so tests read them: 78×30 segments, 3 pt padding, a 3 pt divider slot with
  1×18 dividers at 0.45 (only between unselected segments), 14 pt regular labels, an
  `.ultraThinMaterial` capsule with the Mac's light and dark fills, its 0.5 pt stroke and its shadow
  (black 0.035, radius 5, y 1). The selected pill moves with the liquid bridge: spring(0.24, 0.78),
  then after 0.16 s spring(0.30, 0.82). There is no hover on a phone, so the Mac's hover fill
  (0.48 of the selected fill) is the pressed state, shown while a segment is held: the pill is always
  drawn and its opacity animates with the Mac's hover, `easeInOut(LineformDesign.Motion.hover)`
  (0.12 s) through `EditorMotionPolicy`, so Reduce Motion turns it off. Its accessibility label is
  the Mac's "Editor mode".
- It floats at the top centre, 8 pt inside the safe area, over the page. There is no full-width bar.
  The editor and Read view get an extra 52 pt top `contentInset` (8 + 36 + 8,
  `ModeSwitch.pageTopClearance`) so the first line is never under the pill.
- Reduce Motion (`accessibilityReduceMotion`) skips the bridge and the animations, as
  `EditorMotionPolicy` does on the Mac. `Chrome/MotionPolicy.swift` is a copy of that type, because
  the package may not import SwiftUI.
- `DocumentScreen` keeps the mode in `@SceneStorage("displayMode")` (default Write), mirrored into
  `@State`: a screen hosted outside a scene (the tests) cannot write scene storage. Every switch
  writes both, so a Preview that iOS ends reopens in Preview. ⌘E on a hardware keyboard toggles
  Write and Read (the Mac's "Toggle Write / Read").

### Keeping your place across a switch

`ModePositionKeeper` records the source location at the top of the outgoing surface (the editor
for Write and Preview, the Read view for Read) and restores it on the incoming one a tick later,
only if no newer switch happened. Write uses `scrollCharacterRangeToTopPersistently` (8 pt margin,
re-asserted for 5 ticks, a touch stops it; it lays out the prefix through the target and one page
below it, never the rest of the document, and clamps to the end only when the document ends
inside that page); Read uses `scrollSourceLocationToTop`; Preview moves
the editor through `SplitScrollJumpPlan` and, while linked, Read follows. Several switches in one
tick keep the first target and restore only the last mode; if the editor had the focus at the
first of them and the burst ends in Write, it gets the focus back. A scene restored straight into
Read gives Read the focus, so shake-to-undo routes. Both surfaces probe the top 14 pt down
(the Mac editor's `visibleTopProbeInset`), so a line parked 8 pt below the top reads as itself and
the position never drifts a line per round trip. The source↔rendered lookups are the package's
`SourcePosition` (`sourceLocation(atRenderedIndex:in:)`, `renderedIndex(forSourceLocation:in:)`),
the same code the Mac's split scroll uses.

The editor stays mounted in every mode. In Read it sits under the opaque Read view with no hit
testing and hidden from accessibility, and it applies Read's edits (below), so the document has one
undo history in every mode. The Read
view exists only in Read and Preview, so typing in Write never renders.

### Read

`LineformReadView` (`Read/LineformReadView.swift`) is a non-editable, selectable
`UITextView(usingTextLayoutManager: false)` showing `MarkdownPreviewRenderer`'s output. TextKit 1
for the same reasons as the editor, and because `HorizontalRuleAttachment` overrides only the
TextKit 1 attachment methods. Like the editor, it comes from UIKit's factory path, so all its state
lives in a lazily made `State` object (`testFactoryPathHasEveryDefault`).

- **Layout.** `EditorReadingLayout` at the sides, 32 pt top and bottom, line-fragment padding 0.
  The render column is `min(textColumnMaxWidth, the window's longest side)`, so rasters keep room
  for landscape.
- **Real display metrics.** It renders only once it is in a window, and every render passes
  `RenderDisplayMetrics(scale: traitCollection.displayScale, visibleViewportHeight: window.bounds.height)`,
  never the iOS placeholder default. A display-scale change re-renders. `apply(text:profile:documentDirectory:)`
  renders only when the text, profile, folder or scale changed.
- **Rotation and font size.** A width change captures the Mac's `ReflowAnchor` first (a view at
  the top stays pinned to the top), applies the width, refits block images with
  `BlockAttachmentRefit` (height capped by `ImageFit.maxHeight` of the visible height), rescales the
  table tab stops, then restores the anchor, again once in the next `layoutSubviews` because
  UITextView can pull the offset back while it grows `contentSize`. A profile change keeps the top
  passage by its source position.
- **Tables** are the shared row model (`rendering.md` § The Read drawing layer): natural-width
  tab stops that never wrap, number columns right-aligned. `layoutTableGrid` draws the header rule
  and row hairlines behind the text for tables in the overlay window, and puts a
  `ReadTableScrollBox` (a `UIScrollView` with its own TextKit 1 text view and rule layers) over a
  table wider than the column; vertical pans pass to the page and the box is hidden from VoiceOver.
- **Checkboxes** are SF Symbol attachments. A tap recognizer begins only within 44 pt of a box
  (`checkboxSourceRange(at:)`, clipped at the start of the item's words; the nearest box wins).
- **Line focus** (Read only, `isReadMode`, which `ReadViewRepresentable` sets when there is no
  linked scroll): `ReadLineFocusOverlay` washes all but the band, kept at the bounds on every
  scroll; `scrollViewWillEndDragging` adjusts the target so a line top meets the band; a tap moves
  a line in (not on a box, link, pill or table box); ↑ / ↓ on a hardware keyboard step a line; the
  text container's bottom inset adds the room for the last line. Outline and Search jumps go
  through `ModePositionKeeper.jump`, which with Line focus on puts the target's line in the band
  (`intoLineFocus`), clamped against the laid-out page like the plain jump; a plain jump parks
  the heading above the band, where it stayed dimmed (2026-12-28). Mode switches still use
  `restore`. The Mac needs no flag: its jump parks the heading 8 pt down, inside the band.
- **Word highlight** (Read only): `PhoneReadSpokenWordHighlight.swift`, the Mac's behaviour
  (`editor-behavior.md` § Read-aloud word highlight); `DocumentScreen` passes
  `ExportCommands.speechForReading` only outside Preview. All of its state is in `State`
  (`ReadSpokenWordState`); a drag stops following.
- **Copy and Reconnect pills** are `UIButton` subviews in content coordinates (so a scroll carries
  them), placed with the Mac's values: Copy a 26 pt circle 8 pt inside the column's right edge;
  Reconnect 22 pt high, radius 11, an 11 pt medium label, 8 pt after its run while it fits inside
  the reading column, otherwise 4 pt under the run, never past the column's right edge. They move after a render, refit, width or profile change. Pills and the
  table grid are placed only for the characters from a page above the visible one to a page below
  it (`overlayWindow`): measuring a run lays the text out down to it, so placing every pill laid
  out a whole 1 MB document (about 330 ms). When that stretch starts inside the laid-out prefix,
  the prefix is extended through it; past it, positions are TextKit 1 estimates (far off on a long
  document), so the whole text is laid out first, as before. A scroll or a height change (SwiftUI's
  first short pass, Preview's pane growing as the keyboard goes down) that shows characters outside
  that window places them again; Copy pills keep their number counted from the document's start. Copy slices the rendered
  source into `UIPasteboard.general`, shows a checkmark for 1.0 s, and never edits the document.
  Reconnect presents `.fileImporter` with the Mac's image types.
- **Images are local only.** Remote and `data:` URLs stay placeholders. Files load only from the
  document's folder or from a URL Reconnect's picker returned.
- **Accessibility.** `accessibilityCustomActions` mirror every pill and checkbox with the Mac's
  strings: "Copy code block %lld", "Reconnect image", "Toggle task: %@" and "Toggle task".
- **Bottom clearance.** Read, and Preview's lower pane, get a bottom `contentInset` of
  `DocumentScreen.bottomChromeClearance` (chromeMargin + 48 + 8, the taller of the ⋯ and link
  buttons), applied like the top clearance, so the last line and its pill scroll clear of
  them. (The editor
  has no such inset; the buttons float over it as before.)
- **Position.** `onVisibleTopSourceLocationChanged` fires 0.08 s after scrolling stops.
  `scrollSourceLocationToTop` waits until the view is rendered, in a window and sized, parks the
  line 8 pt below the top and clamps to the laid-out end.

### Read edits go through `OpenDocument`

Read changes the document only through checkboxes and Reconnect; Copy never does.

- `OpenDocument.toggleCheckbox(at:renderedFrom:)` uses `CheckboxToggle.toggledText(in:at:)`. It
  also carries the source the view rendered, and refuses the toggle when that differs from the
  document's text: after typing in Write, the 0.12 s preview debounce can leave rendered ranges
  stale, and a stale range must never toggle another line. A nil result does nothing.
- `OpenDocument.reconnectImage(at:with:renderedFrom:)` uses `ImageLinkRewrite.linkPath(for:documentDirectory:)`
  and `rewritten(in:at:newPath:)`, relative to `documentDirectory` (the open file's folder). The
  screen captures the rendered source with the range when the picker opens, and a pick that
  returns after the text changed is refused. It keeps the picked URL's security scope until the
  document closes or detaches.
- Both hand the new text to the editor (`OpenDocument.readEditor`, `ReadEditApplying`), which
  applies it as ONE localized ranged edit through its rule-edit helper (`applyRuleEdit`, without
  scrolling), with its own undo registration; the editor's binding then calls `edit(_:)`, so they
  autosave like typing. Both keep every `\r\n`. Line offsets come from the renderer's
  attributes, never recomputed.

### Undo across modes

- A document has ONE undo history in every mode: the editor's. A Read edit is one step in it,
  with redo, in order with the typing around it; ⌘Z or shake undoes it in Write, in Read and in
  either Preview pane. `OpenDocument` has no undo manager of its own.
- The Read view's `undoManager` returns the editor's. It offers ⌘Z and ⇧⌘Z key commands itself
  (a non-editable text view has no undo of its own), and Read takes first responder when entered,
  so shake and ⌘Z reach it. In Write and in Preview's editor the editor answers them as usual.
- Only an outside replacement (a live reload, another file) clears the editor's undo:
  `MarkdownEditor` calls `setDocumentText`, so undo never puts older text over the new.

### Preview

`PreviewSplit` lays out all three modes. Preview is the editor over Read, each half of the height
above the keyboard, split by a hairline (theme ink at 0.15 through `readableInk`, ratio 1.5, at
1/displayScale). The editor keeps its caret visible when the keyboard resizes it
(`keepsCaretVisibleOnResize`). Read renders the text 0.12 s after an edit
(`LineformReadView.previewTextDelay`); any other change renders at once.

- **Linked scrolling** (`LinkedScroll`) matches the Mac: it copies the vertical distance from the
  top, clamped to the other pane's scrollable range, with no block mapping
  (`docs/architecture/editor-behavior.md` explains why), and an `isApplying` guard so a copied
  offset never echoes back. The distance is inset-normalised (`contentOffset.y +
  adjustedContentInset.top`) because the top pane sits under the status bar and the bottom one
  does not. The link is on by default; re-linking aligns Preview to Write; unlinking leaves both
  panes where they are. The Read pane reports to the link only its own scrolling (tracking,
  dragging, decelerating, a tap on the status bar) and explicit restores; an offset UIKit or a
  layout pass sets (render, refit, width change, content growing) never drives the editor. A Read
  pane entered before it had content aligns to the editor once after its first render, while
  linked.
- **The link button** (`PreviewLinkButton`) is a 48 pt circle (the ⋯ button's size, owner 2026-11-24) with the `link` symbol, 12 pt left of
  the Menu button, in Preview only, with the Menu button's floating-card chrome. Linked it is
  systemBlue on a blue wash; unlinked it is struck through in the ink at 0.62. The press animates
  like the mode control's (every layer drawn, only opacities change). Labels are the Mac's
  "Link split scrolling" and "Unlink split scrolling".

## Styling sheet

Roadmap step 7 (plan `2026-11-22-iphone-styling-sheet.md` in the Lineform-mobile planning folder).

- **Entry.** The word menu's Themes (the "Aa" button is gone): the menu closes and the sheet
  opens over the page. The Mac's presets show in the same two groups: Themes (Original, Quiet,
  Paper, Code, Calm, Focus) and Accessibility (Low vision, Dyslexia, Listening; next round, Build 1),
  and the card the profile matches is selected.
- **Sheet.** Coloured from the DISPLAY theme (Automatic Dark Mode applied) and always a step
  apart from the page (`StylingSheet.surface(for:)`, owner review 4): on a light theme the page
  colour at 0.95 of its brightness, hue and saturation kept (white → #F2F2F2, Paper stays warm,
  Calm stays mint); on a dark theme #1F1F1F, with a white 0.26 edge on every preset card, so Quiet
  never blends. On a page darker than #1F1F1F (Night) the sheet is Quiet's grey instead, so a black
  sheet never sits on a black page (owner, 2026-11-29). A preset whose own settings were changed
  (`ReadingProfileStore.isEdited`, what Reset to Theme undoes) draws its card's outline dashed
  (`ReadingExperienceControls.editedPresetDash`, short dashes, small gaps) and VoiceOver reads
  "Edited"; the Mac's `ReadingPresetCard` reads the same two, so both apps match. Every ink on it comes from `StylingSheet.Inks`, measured on that surface (labels,
  values and descriptions 4.5:1; the Font menu's name and Reset in Lineform blue as text,
  #2F6BDE / #7FA6F5 made readable; the switches `WordMenuPalette.blueFill`, as Settings'), in
  every display theme (`StylingSheetTests.testEveryInkMeetsAAOnTheSheetInEveryDisplayTheme`). The
  inks once came from the STORED profile while the surface came from the display one, so with
  Automatic Dark Mode in a dark appearance Original's near-black labels sat on the dark sheet;
  `DocumentScreen` passes the display theme to both. A font name is one line and takes the row's
  width beside "Font" (shrinking to 0.85 at most, never capped). Corner radius `LineformDesign.Radius.modal`
  (20), detents medium and large, drag indicator, colour scheme forced from
  `Theme.usesDarkChrome` (never the system appearance). The page behind the medium detent is not
  dimmed, so every change shows live; a tap on it closes the sheet (`StylingSheetTapCatcher`, the
  mockup's `.tscrim`, §17), and so does a tap on the grabber. The grabber is the sheet's own
  (`word-menu.html` `.grab`: 36 × 5 pt, 8 pt down, the system indicator hidden, since a tap on
  that only changes the detent), with a 44 pt target and the VoiceOver name "Close Themes"; its ink
  is 3:1 on the surface (`StylingSheet.Inks.grabber`). The sheet also sets `preferredColorScheme`,
  so the Font menu follows the theme too. The sliders keep the system blue (`.tint(.systemBlue)`)
  now that the app's AccentColor is Lineform blue.
- **Controls.** The Mac panel (`ReadingExperiencePopover.swift`), in its order and with its values:
  header "Reading"; "Themes" with the six theme cards in three columns; "Accessibility" with the
  three accessibility cards (one column at accessibility text sizes); "Page tint", eight circles
  (Theme's own, Cream, Blue, Peach, Mint, Grey, Quiet, Night; 26 pt in 44 pt targets, two rows of
  four when one row does not fit or at accessibility sizes); Font (the available
  grouped options, so Comic Sans, a Mac system font, never shows; a retired font shows the
  default); Font Size, Line Height, Block Spacing (Read / Preview), Letter Spacing and Column
  Width sliders (continuous, no steps); Line Focus (Off, 1, 3 or 5 lines; a menu picker), Word Highlight When Reading Aloud and
  Increase Contrast (locked on, with the hint "On because Increase Contrast is on in Settings",
  while the system's Increase Contrast is on), Reading Ruler and Typewriter Mode with their
  descriptions; Reset to Theme (the mockup's and §17's wording; the Mac's panel says Reset to
  Default; it resets only the current preset). The ranges, the value wording
  and the visible font id come from the package's `ReadingExperienceControls`, which the Mac's
  panel forwards to, so the two cannot drift.
- **Not on the sheet.** The desktop panel has no separate theme picker, margins slider or High
  Contrast toggle (each preset carries its theme; a page tint changes only page and ink), so the
  iPhone sheet has none either. Automatic
  Dark Mode is a Settings row. Column width keeps the Mac's 460–1200 range ("Full" from 1160): on
  a portrait phone the 40 pt margin governs, and the setting shows in landscape.
- **Persistence.** Every control writes through `ReadingProfileStore` (`applyPreset`, `update`,
  `resetCurrentPreset`), per device in `UserDefaults.standard`, never synced. `DocumentScreen`
  observes the store, so the editor and the Read view restyle without a relaunch.
- **Slider drags on large documents.** Measured on 1 MB (Debug, simulator), one profile change
  costs: in Write, 4 ms for the base attributes and under 1 ms for the token pass, then about
  640 ms for the reading assists, because the restyle invalidates layout and placing the ruler or
  centring the caret lays out the whole prefix up to the caret; in Read, about 450 ms to render,
  390 ms to place the pills and 430 ms to lay out. So while a slider is held (`StylingDrag.isActive`):
  - `ProfileUpdateCoalescer` writes the store at most once per run-loop turn, with the newest
    value.
  - The editor restyles live, but `refreshReadingAssists` only hides the ruler and leaves the
    caret where it is.
  - `LineformReadView.apply` keeps the newest profile without rendering it or changing its
    insets.

  When the last held slider is released (drags are counted, so two fingers work), the final
  value lands in the store, and the drag stays active for one more main-queue turn: SwiftUI hands
  that value to the views after the write, so their last update is still deferred. Then
  `StylingDrag.didEndNotification` runs the assists and the render once, on the final value.
  While a drag is active the Read view also keeps laying out for the profile it rendered, so a
  scroll or rotation never re-wraps the old render at a new column. A sheet dismissed mid-drag,
  or the app resigning active (an interrupted touch may never report its end), ends every drag. What
  remains is the one catch-up at release and the same cost for a preset tap or a toggle on a
  1 MB document in Read. `StylingPerformanceTests` prints the numbers and asserts the structure
  (one store update per turn, no prefix layout during a drag, one render at its end).

## Performance budgets

`LineformiOSTests/PhonePerformanceBudgetTests` measures the iPhone's budgets on the 1 MB corpus
and gates each as a RATIO of two costs taken in the same run, never a wall-clock ceiling (other
builds share the machine, and CI is 2–4× slower). Each gate checks first that its document-scale
side takes a measurable time (over 1 ms), takes the best per-call time over several batches, and
puts the caret, the page or the review at the worst position for what it guards.
`testMeasureBudgets` prints every number; the numbers, the machine and the rulings are in
`docs/notes/iphone-performance-baseline.md`.

| Gate | Asserts | Why |
|---|---|---|
| `testKeystrokeIsScopedRatio` | a keystroke at the end (edit, scoped tokens, visible spell pass) ≥ 4× cheaper than a whole-document token pass | typing never reaches a whole-document pass |
| `testOpenDoesNotLayOutWholeDocument` | after an open, `firstUnlaidGlyphIndex()` < half the glyphs, and the open ≥ 2× cheaper than a full layout | an open lays out the first screen only |
| `testLaunchToTypableEditor` | launch ≥ 4× cheaper than a whole-document token pass, and at most 2.5× an open of 1 MB | an empty editor does no document-scale work |
| `testReadRepeatApplyIsCheap` | a repeat apply of unchanged text ≥ 10× cheaper than the first render | SwiftUI re-applies far more often than the text changes |
| `testModeSwitchBackToWriteIsScoped` | Read → Write, page at the top, ≥ 4× cheaper than a whole-document restyle | the restore lays out through its target and a page, never the rest |
| `testAIDecisionIsScopedRatio` | one accept ≥ 4× cheaper than a whole-composition present | a decision restyles only what changed |
| `testReadingAssistsLayOutThePrefixOncePerRestyle` | after a restyle, a caret move with the ruler on ≥ 10× cheaper than the restyle | the prefix layout is paid once per restyle (ruling below) |
| `testReadOverlaysDoNotForceWholeLayout` | page at the top: placing the pills and grid from a fresh layout ≥ 4× cheaper than a full layout; no pill or table far below the page is measured | the pills are placed for the page and its neighbours only (at the end of a fresh layout the whole text is still laid out, by ruling) |

`testScopedRestoreLandsWhereTheWholeLayoutRestoreDid`, `testIncrementalPresentDrawsWhatAWholePresentDraws`
(with `testIncrementalPresentMatchesForWholeLineRewritesAndCRLF`), `testWindowedOverlaysMatchTheWholeSet`,
`testOverlaysFollowAHeightOnlyResize` and `testPillsFollowAReRenderNearTheEnd` assert that the three
scoped versions show exactly what the whole versions did.

Two costs stay, by ruling. TextKit 1's position for a line past an unlaid stretch is an estimate,
far off on a long document (the last line of 1 MB: 335,817 pt estimated, 1,786,482 pt exact), so
anything that must place the caret's line exactly lays out the prefix through it once: the
Reading Ruler and Typewriter Mode after a restyle or an open (about 600 ms on 1 MB with the caret
at the end, never during a Styling drag), and the Read → Write restore when the target is near
the end of a document whose layout was invalidated in Read (about 550 ms). Write → Read renders
the whole document (about 460 ms) and lays it out for the position restore; it is reported, not
gated.

## Files: reading, writing and live reload

`OpenDocument` owns the one open document.

- Reads and writes go through `NSFileCoordinator` and `MarkdownFileCodec`: valid UTF-8 only, a
  leading BOM survives, CRLF is never normalised. An unreadable or non-UTF-8 file is refused and
  the current document stays.
- A file from outside the app (Files, "Open in Lineform") is opened through its security scope,
  which is held while the file is open.
- Live reload uses the shared `DocumentFileWatcher` and `DocumentReloadPolicy` (0.3 s debounce).
  An external change replaces the text only while memory still equals the last synced text, so
  edits disk does not have yet are never overwritten. Our own writes are coordinated with the
  document's own presenter, so they never come back as a reload.
- An external rename (`onMove`) follows the file and stops automatic renaming.
- **An external delete** (`onDelete`, set only on iPhone) keeps the text on screen and detaches
  the document from the deleted path. It becomes a new document again: nothing is written until
  the text changes, and then it saves under a new name from its first line. The deleted file is
  never written back. The watcher checks the file is gone after the writer finishes, because the
  coordinator also announces a deletion for a `.forReplacing` write that puts the file straight
  back. Without `onDelete` (the Mac) the watcher does not answer the delete or relinquish
  callbacks at all.

## Autosave rules

`AutosavePlanner` (package) decides each save; `OpenDocument` performs it.

- A new document saves into the save folder as soon as it has text, named from its first line
  (`DocumentNaming`: Markdown markers and unsafe characters removed, 60 characters at a word
  boundary, a 200-byte cap, a unique name compared case- and normalisation-insensitively). A
  line of nothing but image references is skipped, and a link counts as its text, so a pasted
  image never names the document; a document of only images is Untitled, and a title typed
  later renames it.
- An Untitled document with nothing typed creates no file.
- While the name still follows the first line, editing the first line renames the file. Once the
  user renames the file, or the document was opened from an existing file, it is never renamed
  automatically.
- Saves run 1 s after the last keystroke, at once when the scene goes inactive or to the
  background (inside a background-task assertion), and before another file or a New Document
  replaces this one. A save that starts before the save folder is resolved waits for it;
  `prepare`, `flush` and the file sheet share one resolution (`resolveSaveFolder`).
- A new file is created with a non-replacing write (`.withoutOverwriting`, coordinated without
  `.forReplacing`). If a file appeared under the planned name at the last moment, the name is
  planned again with that name counted as taken.
- The app never shows a "Not saved" state and never asks Save / Don't Save. `flush()` reports
  whether disk has the text. A failed write keeps the text in memory, logs to os_log, shows a small
  calm notice ("Couldn’t save this document. Your text is still here.") until a save succeeds, and
  is retried on the next save. Opening another file or New Document does not go ahead while the
  current document's save fails.

## Reload and save races

`applyExternalChange` snapshots `text`, `lastSyncedText` and a sync generation (bumped whenever
`lastSyncedText` is set) before its off-main read. If any of them changed while the read was in
flight, such as our own save landing, the result is stale: deciding on it could put older disk
text back over that save. The file is read again (three tries at most) and a still-stale result
is dropped.

## Opening and iCloud downloads

Every open reads through the injected `DocumentDiskReading` off the main thread. An iCloud file
with no local copy yet (only its `.Name.md.icloud` placeholder) is handled first:
`startDownloadingUbiquitousItem` runs on the real URL, the screen shows a quiet "Downloading…" state
over the page, and the file is read once a local copy exists. The current document is NOT put away
first (since 2026-11-24): it stays open and keeps saving until the new one's text is in hand, and is
saved and swapped only then. The wait ends on iCloud's own download error
(`ubiquitousItemDownloadingErrorKey`, `UbiquitousItemAccessing.downloadFailed`) or after 30 s
(`downloadTimeout`): `downloadingName` clears, the current document is exactly as it was, and a
calm notice shows ("Couldn’t download “Name”. Check your connection and try again.",
`OpenDocument.openNotice`, gone after `noticeDuration()`; `OpenError.downloadFailed`, never the
open-failure alert). Before, offline, the screen said "Downloading…" forever and the previous
document was already gone. `downloadingName` belongs to the open that set it (`downloadOwner`):
EVERY exit of that open — opened, failed, superseded, cancelled — clears it unless a newer open's
download shows, so it can never outlive its open (a newer open that superseded it and then failed
its own save used to leave it over the page, swallowing every tap;
`testSupersedingOpenThatCannotSaveStillClearsTheDownloadingState`). A file with a full local copy that is not current (`.downloaded`, for example offline)
opens that copy at once; the download request keeps running, and the live-reload watcher plus
`DocumentReloadPolicy` apply the current version when it arrives. A later open or New Document
supersedes a pending one. A placeholder URL always maps to the real file.

A file with a local copy (the usual case, iCloud or not) is read and shown **before** iCloud is
asked about it: `downloadState` runs only after the swap and the watch, and if the copy turns out
outdated the download starts then and the reload brings the current version in. Asking first put
the status lookup in front of every switch: measured in the simulator, a session's first switch
took 296 ms, 287 of them in that lookup; with the read first it takes 8 ms
(`OpenDocumentTests.testLocalCopyOpensWithoutWaitingForTheICloudStatus`). Only a file with no
local copy still waits on iCloud.

**Back in the foreground.** `scenePhase` `.active` with a file open calls
`OpenDocument.reconcileWithDisk()`: the Mac's "a clean tab reconciles with disk on activation". It
re-reads the file through `applyExternalChange` (off the main thread, `DocumentReloadPolicy`, so
unsaved edits are never replaced), then asks iCloud; a `.localCopyNotCurrent` copy starts its
download and is reloaded once current (or after the timeout; the watcher still applies a later
arrival). Without it, an edit made on the Mac while the iPhone app was suspended showed only if the
presenter happened to hear of it (`testReturningToTheAppShowsAnExternalChange`).

**iCloud account changes.** `NSUbiquityIdentityDidChange` (sign-in, sign-out, a container that
arrives late) clears `OpenDocument`'s resolved `saveFolder` and `folderTask`, so the next save
resolves the folder again, and `FilesStore.iCloudIdentityDidChange` forgets `isICloudAvailable`
and rescans when Files is on screen. Settings' `lookUpICloudAvailability` asks again every time it
appears while the answer was no. Observing looks nothing up.

## Moves

An external rename is followed. A move into a Trash folder (a `.Trash` or `Trash` path component,
or a place the system trash directory contains) is a delete, as on the Mac. `DocumentFileWatcher`
reports no `onDelete` once it has seen `presentedItemDidMove`, so a rename is never a delete.

## Launch and scene restoration

- A normal launch opens a blank document.
- **The keyboard at launch** (owner, 2026-12-02; `LaunchKeyboard`). A launch that lands on the blank
  page in Write puts the caret in the page and raises the keyboard without a tap: opening the app
  is opening it to write. Only that launch. A document reopened after iOS ended the app, a file
  opened from Files, a widget or Shortcuts, a scene restored into Read or Preview, and every
  document opened later from the word menu come up as before, keyboard down, the whole page to
  read. Owed once per launch (`LaunchKeyboard.isOwed`: never under XCTest, never on a first-run
  launch, so Start Writing still lands without the keyboard) and decided once in
  `DocumentScreen`'s `.task(id: launchKeyboardDecision)`: it waits for the launch restore
  (`isLaunchPrepared`), an active scene and for What's New or an announcement sheet to be fully
  gone (a sheet still sliding away would take the focus back), and is dropped for the session the
  moment the page has a file or text, leaves Write, or the menu, Themes or History takes the
  screen. Measured in the simulator (three cold launches, 20 fps video): the caret shows about
  0.25 s after the page's first frame and the keyboard starts up in the same moment. What's New
  and announcements still never come up over the keyboard, so on such a launch they show first.
  The UI test targets launch the real app, so they now start with the keyboard up.
- **Whole-text compares are unit for unit** (2026-12-02; `TextIdentity.same`, in the package).
  Swift's `==` on the strings a text view hands back normalises both texts when either holds a
  character outside ASCII (a curly quote is enough): 38 ms per compare for 1 MB, 0.016 ms for
  pure ASCII (Release micro-benchmark on the Mac). `OpenDocument.edit` paid it on every keystroke,
  SwiftUI's `.onChange(of: document.text)` paid it again, and each save paid it once. `edit`,
  `applyReadEdit`, the save guards, the menu's "Saved" line, the Read view's render guards and
  search's wait for the editor now use `TextIdentity.same` (lengths, then UTF-16 units: 0.25 ms,
  1.6 ms when one side came from a file read), and views that only need to know THAT the text
  changed watch `OpenDocument.textRevision`. It is also the right question for a file:
  precomposed and decomposed accents are different bytes, so they are different text. Checked in
  the simulator on a 1.2 MB note with accents: typed text reaches the file. The keystroke gate
  (`testKeystrokeIsScopedRatio`) drives the storage directly and never ran this path.
- **Three smaller costs removed the same day** (2026-12-02). A save lists the folder only when
  the planner has to choose a name (`AutosavePlanner.textChanged(_:existingNames:)` takes a
  closure): a plain autosave of an existing file no longer lists a large iCloud or provider
  folder. The open document's search waits `fileSearchDebounce` on a note above
  `SearchController.largeDocumentLength` (200,000 UTF-16 units), the latest query winning, instead
  of walking the text on every key typed in the search field; shorter notes answer at once as
  before. Workspace Folder bookmarks are resolved on first use (`FilesStore.workspaces`), at
  launch only while the Workspace Folders switch is on: with it off (the default) nothing reads
  them at launch, and each one into another app's file provider is a round trip on the main
  thread. Left alone on purpose: History is still written at every autosave of a note that has
  kept versions. Skipping an unchanged write would stop refreshing the record's `writtenAt`,
  which is what the 30-day cleanup of shared History reads.
- After iOS ends the app, the next launch reopens the document that was open. `@SceneStorage`
  (`openDocumentBookmark`) keeps the file's bookmark data, base64-encoded, so a file from outside
  the save folder also reopens with its security scope, and a renamed file is still found. The
  system discards scene storage after a user force-quit, so that launch is blank.
- The older `openDocumentPath` key (a path relative to the save folder, or absolute) is read once
  for scenes stored before bookmarks, then cleared.
- A stored file that no longer resolves leaves the blank document.

## First run

The first launch on a device shows `FirstRunOverlay` over the already-loaded blank document; every
later launch opens straight into a fresh Untitled document, as on the Mac.

- **The gate.** `FirstRunGate.shouldShowAtLaunch` reads the per-device flag
  `LineformiOSFirstRunCompleted.v1` in `UserDefaults.standard` (never iCloud key-value storage).
  `LINEFORM_SHOW_FIRST_RUN=1` forces it for QA (`SIMCTL_CHILD_LINEFORM_SHOW_FIRST_RUN=1` with
  `simctl launch`). The flag is set only when the writer reaches the document, so quitting
  mid-intro shows it again.
- **Restoration wins.** `DocumentScreen` shows the overlay only while `openDocumentBookmark` and
  `openDocumentPath` are both empty (`FirstRunGate.shouldPresent`), so a scene iOS ended with a
  document open reopens that document.
- **Tests.** The test host is the app, so `LineformiOSApp` skips first run under XCTest at the
  launch call site (`XCTestConfigurationFilePath`); the gate itself stays pure and is tested
  directly (`FirstRunTests`).
- **Stages** (`FirstRunStage`): `.welcome` → `.points` → `.done` (redesigned 2026-11-24; the old
  timed line and "What to expect" screens are gone). **Nothing advances by itself**: each stage
  waits for its button, and `FirstRunFlow.advance(from:)` moves only from the button's own stage,
  so a double tap never skips the points.
  - `.welcome`: `FirstRunLineView`, a `WKWebView` loading the Mac's bundled `FirstLaunchIntro/`
    folder (the same folder reference in both targets' Resources phases, never a copy), writes the
    wordmark in `FirstRunTiming.writeSeconds` (3.5 s; the Mac takes 1 s), centred across at 78 %
    of the width and lifted 5 % of the screen height above the centre
    (`FirstRunLayout.welcomeLiftFraction`, owner review 2026-11-24: with Get Started below, the
    true centre read low), over the shader's colour field at `colorBoost` (1.8×). When the page marks itself
    complete it posts "written" once, and the native tagline ("Calm Markdown writing", SF Pro
    regular) and Get Started (SF Pro medium, ink capsule, `arrow.right`) fade in below it. If the
    page never says so (no WebGL, a crashed web process) they show after `getStartedCap` (7 s);
    under VoiceOver they show at once.
  - Get Started: the web view scales to half and glides so the wordmark sits at the top
    (`shrinkSeconds`, 0.9 s ease-in-out); its edges feather as it shrinks, so the colour field
    never ends in a hard line. `lineformQuiet()` eases the colour back to `quietColorBoost` over
    the same time. The four points (`FirstRunPointsView`: SF Symbol in a soft rounded square,
    title, words) arrive one after another (`pointDelay`), then the full-width Lineform-blue
    Start Writing. The points scroll at the largest Dynamic Type sizes; Start Writing stays pinned.
  - Start Writing reaches `.done`: it marks the flag once and fades the overlay out onto the blank
    document WITHOUT the keyboard (and so without the format row; owner review 2026-11-24). A tap on
    the page raises them as usual.
  - Each button answers Return on a hardware keyboard while it is on screen. Pieces not yet shown
    are absent from the hierarchy, not transparent, so VoiceOver meets only what is on screen; the
    wordmark is one header element ("Welcome to Lineform") standing in for the hidden web view.
- **The web view** uses a non-persistent data store, allows only file URLs and cancels every other
  navigation without opening it, and takes no touches. Everything iPhone-only goes in through
  `pageAdjustmentScript` (document end): a transparent page; the page's own tagline, button and
  tuning panel hidden; the wordmark 78 % wide and lifted by `welcomeLiftFraction` (`-5vh`, the
  shader follows the wordmark's box; `FirstRunLayout.topOffset` allows for the lift when the
  page shrinks to the top); the intro's `writeTime`/`finalDelay`
  controls widened and set for the slower write; `window.lineformIntroColorBoost`; and the
  "written" observer. `intro.js` reads `lineformIntroColorBoost` each frame and treats it as 1 when
  absent (the Mac), and at 1 its alpha sum is unchanged. Near the letters the boost fades back to
  1, so the wordmark keeps the Mac's look (a stronger boost there blurred the big L). The colour
  field itself comes from the shader's refraction terms, not a separate background. WebKit is
  linked only by the iPhone target; the package purity test bans it there.
- **Reduce Motion.** The page shows the finished wordmark at once (`prefers-reduced-motion`), so
  Get Started appears right away. The glide becomes a crossfade (out 0.2 s, moved, in 0.35 s), and
  the points and Start Writing fade in without rising.
- **Copy.** `FirstRunCopy` is the one place the tagline, the button titles and the four points
  (symbol, title, words) live, keyed by their English in `LineformiOS/Localizable.xcstrings` (six
  languages; the translations still need a native speaker's check). The owner edits the wording
  there. Point 2 names Lineform for Mac on purpose (`SettingsTests` exempts first run's copy from
  the no-Mac-wording rule).

## Export, print, share and read aloud

The word menu's Export & Print page (`ExportPrintSection` over `Export/ExportRows`), exactly the
approved mockup: **Export PDF… · Export HTML… · Export Markdown…**, then **Share… · Print…**, then
Convert; read aloud is its own word and pill (`ReadAloudPill`). The Mac's Styled PDF, Rich Text,
Paper Size picker and Save As are not on iPhone (owner, 2026-11-24): PDF uses the session's paper
(`ExportCommands.paper`, the region's everyday sheet).
`ExportCommands` does the work; the screen makes it once (`DocumentScreen`).

### What each format contains

The content is the Mac's, built by the same package code (`ExportContent`, with the Mac's exact
renderer arguments; see `export-and-print.md`). Only the page machinery is the iPhone's own.

- **HTML**: `ExportContent.htmlData`, one-to-one with the source; only math and Mermaid pictures
  are embedded.
- **PDF (Normal)**: the raw Markdown source in a monospaced face (`ExportContent.rawSource`).
- **Markdown**: the document's text as it is, UTF-8 (`PhoneExportWriter`, `.md`); an empty
  document exports an empty file rather than failing.
- **Print** (not an export) uses the Styled layout: the document rendered the way Read draws it
  (`ExportContent.styled`), with tables fitted to the page, monochrome code, and local images from
  the document's own folder. Two known differences from the Mac's Styled layout, both matching
  iPhone Read: code blocks have no background, and tables carry horizontal rules only (header in
  full ink, hairlines between rows, none under the last row; `PhonePageLayout.drawTableGrid`). A
  table wider than the page column wraps its cells by percentage tab stops once the type has
  shrunk to the 0.7 floor (`rendering.md` § The Read drawing layer).

The page is always white with the light ink, whatever the app's appearance: `PhonePageLayout`
draws inside a light `UITraitCollection`, so a dynamic colour such as a link's resolves light in
Dark Mode too (`testDarkModeDoesNotChangeTheExport`). The paper sizes are the Mac's six
(`ExportPaperSize`); the picker starts on the region's everyday sheet
(`ExportPaperSize.regionalDefault`) and keeps the pick for the session.

### Pagination: `PhonePageLayout`

The iPhone has no `NSPrintOperation` for a file. `PhonePageLayout` paginates with TextKit 1: one
`NSLayoutManager` and one page-sized `NSTextContainer` per page, added until every glyph is laid
out. `UIGraphicsPDFRenderer` writes the PDF pages; Print draws the same layout.

**No content is ever dropped.** A line taller than the page (a tall Mermaid chain, a tall image,
display math; a picture is one line) fits no container. TextKit then either leaves the container
and every later one empty, which would end the document at that line, or (as measured on the iOS
simulator) puts the line in clipped to the page height, which cuts the picture off. So:

1. Before pagination, every picture taller than 90% of the page (less its paragraph's spacing,
   over its line-height multiple), or wider than the page, is scaled down on a copy of the string.
   The render itself is never changed, because Print lays one render out for several sheets.
2. A page that still takes no glyphs, or whose first line fills it (for example a huge font), never
   ends pagination: that line gets a page of its own, laid out without a height limit and drawn
   scaled down to fit, and the rest of the document continues in a new layout on the next page.
3. A document that would need more than 2,000 pages fails (`init` returns nil, so the export shows
   its failure notice and Print shows no pages). A short PDF is never handed out as complete.

`pageCharacterRanges` lets tests assert the pages cover the document once, with no gap and no
overlap.

### Print

Print opens `UIPrintInteractionController` with `PhonePrintRenderer`: the Styled layout, like the
Mac's ⌘P, at the preset's 72 pt margins measured from the paper (inside the printer's printable
area).

**Threading.** UIKit calls `numberOfPages` and `drawPage(at:in:)` off the main thread. Logged under
the real print panel in the simulator: `numberOfPages` on
`com.apple.UIKit.UIPrintPreviewViewController.updatePageCountThread`, `prepare(forDrawingPages:)`
and `drawPage` on an unnamed secondary thread, never on main. So the overrides are `nonisolated`
and never hop to main (main can be waiting on the print system: a `DispatchQueue.main.sync` there
can deadlock). All main-actor work (the Markdown render) happens on main before UIKit asks: `init`
renders for the region's everyday sheet, which the panel starts on, and `renderRemainingSheets()`,
started by the row once the panel is up, renders each other offered column width, one per
main-loop turn. The overrides only lay out and draw those finished strings on the calling thread,
under one lock (a layout manager with no view is confined to one thread at a time, not to main).
They read the sheet through key-value coding, because the typed `paperRect` is main-actor
isolated in Swift. `testCountsAndDrawsOffMainWhileMainWaits` counts and draws on a background
thread while main is blocked.

**Sheets.** For a content rect, the best render is the offered sheet whose content width is the
widest that still fits the rect (so fitted tables and pictures never pass the margin), otherwise
the narrowest. Until that render is ready, the starting sheet's render is used. A render narrower
than the rect reflows its text to the full width (a landscape page). A render wider than the rect
(paper smaller than every offered sheet, such as a 4×6 photo) is laid out at its own width and
drawn scaled down. The layout is made again only when the rect or the render changes, and
`drawPage` always draws the layout `numberOfPages` counted.

### Share and the export folder

An export is written to its own new folder, `tmp/Exports/<UUID>/<name>.<ext>` (`PhoneExportWriter`),
so two quick exports never share a path. The name is the document's base name, sanitized: no `/`,
`:` or control characters and no leading dots, "Untitled" when nothing is left. The write is
atomic. The system share sheet opens for the copy (its Save to Files is how an export is saved),
and the whole `Exports` folder is deleted when that sheet closes and at launch, for a copy a share
sheet still held when iOS ended the app. A share sheet that UIKit would refuse to present (the top
controller is already presenting or is being dismissed) is not presented, and its cleanup runs at
once.

`ActivityShareSheet` is presented with UIKit over the top-most presented controller, not as a
SwiftUI `.sheet`: hosted that way, the activity controller's own dismissal took the old Menu sheet down
with it and the share sheet vanished.

**Share…** hands on the document's own file, saved first (`OpenDocument.flush`). It is disabled
while an Untitled document has no file to come: nothing typed, or only spaces and Returns
(`DocumentNaming.baseName` is nil, so the autosave makes no file). A failed save closes the menu so
the screen's save notice shows; a failed export does the same for the export's calm notice.

### Read aloud

`ExportCommands` drives the package's `SpeechController` and follows the Mac's start rule
(`speechSource`): in Write and Preview a selection reads the selection and a caret reads from the
caret to the end; in Read (whose selection is in rendered coordinates) and with no selection it
reads the whole document. A caret with nothing to read after it (at the end, or only blank lines
after it) reads the whole document from its start. An audio interruption (a call, an alarm)
pauses reading and the pill shows Paused; its end leaves it paused, `.shouldResume` or not, and
the pill's play sets the session up again. The rows are Start Speaking, then Pause Speaking or Resume Speaking, and
Stop Speaking. The start keeps a `SpokenTextMap` (`lastReading`) for Read's word highlight; a tap
on the pill's status area resumes following the voice (`resumeFollowingReading`, VoiceOver action
"Follow reading"). Speech plays through a `.playback` / `.spokenAudio` audio session, released when
speech goes idle.

Speech stops whenever the document swaps. `OpenDocument.onDocumentSwap` is a single-subscriber
closure called from `closeCurrentDocument()`, the one place every swap goes through (New Document,
an open from the list or Files, the download path, the launch restore); it does not fire on a first
save or a first-line rename. The screen sets it to `ExportCommands.documentWillChange`. It is the
only place read aloud is stopped on a swap, the iPhone's twin of the Mac's
`resetTransientDocumentState` rule.

### Parity with the Mac

`ExportParityTests` exports `LineformiOSTests/Fixtures/export-parity/corpus.md` and compares it
with `mac-expected.json`, recorded from the Mac's own exports: the same words in the Normal PDF,
Styled PDF and RTF, page counts within one of the Mac's on US Letter and A4, the same HTML apart
from the picture bytes, and upright math and diagrams. Words are compared as multisets. Two Mac
text-extraction artifacts are normalised: a table that `NSTextTable` splits over a page break is
read twice (deduplicated on the Mac side only; the iPhone's words must contain no repeated run),
and PDFKit reads "ll" as "l" (on both sides).

To re-record (after a deliberate Mac export change, or on a new macOS: the Mac test skips when the
JSON's macOS differs), run the Mac's hosted
`TEST_RUNNER_RECORD_EXPORT_PARITY=1 xcodebuild test -project Lineform.xcodeproj -scheme Lineform -destination 'platform=macOS' -testPlan LineformHosted -only-testing:LineformTests/ExportParityRecordHostedTests`.
The sandboxed test host writes
`~/Library/Containers/com.lineform.app.debug/Data/tmp/mac-expected.json` and fails with that
path; copy it into `LineformiOSTests/Fixtures/export-parity/` in its own commit.

## The word menu

> **2026-11-26 — the slide-over** (owner; mockup `Lineform-mobile/docs/mockups/popover-and-split.html`).
> The "instant, no motion" rules below are superseded for the open and for navigation; opening a
> document from a card stays instant. ⋯ shrinks the page to a card (90 %, 40 pt corners) and slides
> it right to an 84 pt strip; the word list (`WordMenu(layer: .words)`) lies behind it on the
> usual wash. The strip is the "Close menu" button (tap; or drag it, closing past halfway). A word's
> page opens INSIDE the card (`WordMenu(layer: .pages)`, the same `WordMenuSession`), which slides
> back over the words; ← at the bottom left goes back a page and, at the first page, slides the card
> out to the words again (`onBackToWords`); the round page button bottom right still goes straight
> to the document, and `ResumeMenuButton` ("Back to Files") is unchanged. Themes, Read Aloud and
> History close first, then act (`DocumentScreen.closeWordMenu(then:)`). Motion: one spring for
> every move, ≈0.2 s to open and ≈0.15 s for the rest (`MenuSlideOverMotion`, the mockup ×3),
> none under Reduce Motion; a light `UIImpactFeedbackGenerator` bump at an open and at a choice.
> The words have no ✕; Esc closes from the words.
>
> **2026-11-29 — the section stays in the card** (owner: "I never click to go to writing. So why
> is the writing showing on the right-hand side?"). ← on a section's first page slides the card out
> with that section STILL in it (`WordMenuNavigation.park()`), never the document. A tap or drag on
> the card (or Esc on the words) slides it back over the words showing that section
> (`returnToParkedMenuPage`); choosing a word shows that word's page (the same word keeps its
> scroll). The strip reads "Back to Files" (or the section's name) while a section is parked.
> Themes, Read Aloud and the other words that close the menu first fade the parked section out of
> the card as it slides home (`leaveParked`), so the document is what lands.
>
> **The section's corners settle like the document's** (owner, 2026-11-29: "it should be
> consistent"). A section page shows ← and the page button for `WordMenu.cornerSettleDelay` (4 s,
> the document's `resumeButtonDuration`); then the ← fades (0.22 s) and the page button becomes ⋯,
> which slides the words out with that page parked in the card. Every navigation change (a folder,
> ←, the card tapped back in) brings the ← back. Never on a timer while VoiceOver runs; Esc still
> goes back.
>
> **Menu icons match their text** (owner, 2026-11-29): every menu item's icon carries
> `menuIconMatchesText(isDestructive:)` — the label's ink, or red beside a destructive item's red
> text — instead of the AccentColor's blue. Rename and Move to Trash use the destructive role in
> both the long-press menu and a card's ⋯.
>
> **Never clip the page card.** A `clipShape`/`mask` on the document screen breaks the
> `UITextView`'s safe-area / `adjustedContentInset`: the text moved up under the mode switch and the
> switch's Liquid Glass glitched (Preview's label vanished). The card's corners are COVERED with the
> words' wash plus the card's own shadow (`CornerFillets`, even-odd), and the AI split covers what
> lies outside its page with the seam (`OutsidePage`). The card's geometry is full-screen
> (`onGeometryChange` with the safe-area insets), because the content's layout frame is the
> safe-area frame.

One quiet ⋯ button (`MoreButton`, bottom right, 48 pt, the floating-card chrome, accessibility
label "Menu") replaced the Menu and Aa buttons. It opens `WordMenu` over the whole screen, AT ONCE:
an overlay on `DocumentScreen` (not a sheet), above every other chrome but first run. Opening it
puts the keyboard away first.

- **Opening is instant** (owner review 2026-11-24). `WordMenuTiming` measures it: a signpost
  interval "Open word menu" (Points of Interest) and one `WordMenuTiming` log line from the ⋯ tap
  to the word list's first committed frame. Two whole-text walks ran on every open and are gone:
  the status line's counts (`DocumentStatistics`, now counted off the main thread and kept for the
  same text, `WordMenuStatusCounts`; the line shows name and save state at once and the count a
  moment later on a first open), and `MarkdownEditor.configure`'s `textView.text != text`, a
  bridged, Unicode-normalising compare that ran on EVERY screen update (now skipped when the
  binding still holds the string the editor last reported, `Coordinator.knownText`, and the
  lengths agree). Simulator, 1 MB document: about 75 ms before, 7–9 ms after (keyboard down) and
  about 18 ms with the keyboard up; the first open after launch is about 55 ms (SwiftUI building
  the menu once).
- **Opening a document from a card** (Recent, a folder or search results) is instant (owner
  review 3, 2026-11-24): the menu closes straight to the page with no motion. The card expansion
  of review 2 (`CardOpenTransition`, `CardZoomView`, a page picture growing from the card in
  0.3 s) was removed as too slow; do not bring it back. The ← (below) still shows.
  The menu closes when the new text is IN HAND, not at the tap (`WordMenuOpenHold`, owner,
  2026-11-29: "so fast… almost glitchy"): closed at the tap, the outgoing page showed for about
  0.2 s before the new text replaced it. A slow open (a download, a very long file) closes the
  menu after `WordMenuOpenHold.limit` (0.45 s) anyway, onto that open's own state. New Document
  (Files' + and a folder's) closes the same way, onto the blank page; from the Document / Scan
  pop-up it starts once the pop-up has faded (`NewDocumentChoices.popUpFade`), or the pop-up's
  words faded out over the new page. Read Aloud starts as the card comes home
  (`closeWordMenu(overlapping:)`), so its pill and 👁 arrive with the card; started after, ⋯ came
  back and was then swapped for 👁. The bottom buttons ride the keyboard on its own measured motion
  (`SelectionController.keyboardMotion`); on an ease-out they trailed it and the rising keyboard
  covered ⋯ before it came out above the format row.
- **Back to where I was** (owner review 2, 2026-11-24). After a card or search result (Recent, a
  folder's card, a search card or an in-document match) opens a document, a round ← shows at the
  bottom LEFT of the document, the ⋯ button's twin mirrored (`ResumeMenuButton`: same 48 pt,
  look and margins; SF Symbol `arrow.left`; VoiceOver "Back to Files", or "Back to <folder>").
  It appears with NO animation, exactly where the menu's own ← stood, so the arrow simply stays
  as the menu closes; a fade-in read as a new button being built (owner, 2026-11-29). It still
  fades out.
  Tapping it reopens the menu exactly where the writer was: the same page, Files' search text,
  scope and replace row, and each page's scroll position. That state lives in `WordMenuSession`
  (the page stack, Files' search and its running `SearchController`, the scroll offsets by
  depth), which the screen owns: ⋯ always starts a fresh session at the word list; a card marks
  the session (`noteOpenedDocument`) and the screen keeps it for the ←. The ← fades after
  `DocumentScreen.resumeButtonDuration` (4 s) and at once when the writer types
  (`OpenDocument.onWriterEdit`) or opens the menu; while VoiceOver runs it never times out and
  stays until the next action (CLAUDE.md: nothing a VoiceOver user needs dismisses itself). While
  it shows, the session's search keeps running; when it goes, the session ends (`end()` stops the
  search and its scan).
- **Measured** (`WordMenuTiming`, signposts and one log line each, `category == "WordMenuTiming"`):
  the open, a page opening, the Files search results after a keystroke, a scope switch, a document
  opened from a card and the Themes sheet. Each ends on the main queue's next turn after its frame
  is committed (a sheet's slide animation is not counted). Simulator, Debug, after warm-up: open
  7–21 ms, a page 20–40 ms, search results 8–37 ms per keystroke, scope 35 ms, a card 35–51 ms,
  Themes 40–60 ms (the first open after launch is slower: 60–120 ms). The file-content search waits
  `SearchController.fileSearchDebounce` (0.1 s; the Mac's 0.3 s made results lag the typing), the
  card open polls the editor every 2 ms, and the menu loads the Themes sheet's fonts off the main
  thread while it is open (`WordMenuWarmUp`). Design source: the owner's TestFlight review, §14–§20 of
`Lineform-mobile/docs/2026-11-23-iphone-testflight-feedback.md`, and `mockups/word-menu.html`.

- **Surface.** The Mac's modal field wash (⌘K's, `MuseModalScrim`), from the one shared definition
  `ChromeWash` (LineformCore): a vertical base whose light hue follows the theme's
  `chromeTintID` (#FFFFFF → #F1F7FF cool blue for System, Quiet and Night; Paper warm; Calm mint;
  high contrast stays cool), crossed by the Mac's two diagonal washes at 20 %; every dark theme
  has the one #313030 → #121212 wash (`WordMenuPalette`). Owner, 2026-11-24: the iPhone follows
  the Mac's tint and theme rules. (It was the Settings window's neutral grey before.) The
  wash is on the word list and on every page of the menu, never on the document screen, and the
  Themes sheet stays a plain sheet. Every ink goes through `Theme.readableInk` on every surface it
  is drawn on (`WordMenuPalette.entries`, measured by `WordMenuTests.testPaletteContrast`): text
  4.5:1, the large grey words 3:1 (large text), marks 3:1.
- **Words** (`WordMenuItem`; raw values are identity, never localized), low on the screen, where
  the thumb is: **Files · Outline · Markdown Basics** large (34 pt), **Themes · Settings** large
  and grey, then the small words (19 pt, drawn as 40 pt rows as §19 asked, each with a 44 pt
  target reaching 2 pt past the row: `WordMenuMetrics.smallWordRowHeight`) **Export & Print · Read Aloud · History**
  (only while the document has history) **· Connect Your AI · About Lineform**. Dynamic Type scales
  them (`@ScaledMetric`); the list scrolls when it no longer fits.
- **Status line**, at the section title's height: "<document name> · Saved · 1,240 words". The
  name is the file's without its extension, or Untitled. The save state is "Saved" (in the Mac's
  green, #147A3D / #66D18C, `EditorStatusGreen`) only while a file holds the text (`url != nil` and
  `text == lastSyncedText`), "Unsaved changes" in the autosave delay (or after a failed save), and
  the Mac's "Not saved yet" for text no file holds (a new document, or one detached after its file
  was deleted elsewhere). The Mac's "Autosaved" is not used: every iPhone write is an autosave.
  The count is words ("%lld words", plural forms), or characters for predominantly CJK text. An
  empty page with no file shows only "Untitled" (`WordMenu.showsTitleOnly`), never "Not saved yet ·
  0 words".
  VoiceOver reads it as one element through the localized "%@, %@, %@".
- **Navigation is instant**: no flying words, fades or staggers, either way. A tapped word shows
  its page at once (`WordMenuNavigation`, a stack). The corner button bottom right, where ⋯ was,
  is ✕ on the word list and ← inside a page (folder → Files → words); pages have no back button
  of their own. Esc on a hardware keyboard and VoiceOver's escape go back one page, then close.
  The menu is `.isModal` for VoiceOver. Every arrow and icon is an SF Symbol, never a text glyph.
- **Leaving words.** Themes closes the menu and opens the Styling sheet. Read Aloud closes the menu
  and starts reading (the selection in Write and Preview, the whole document in Read, the Mac's
  rule), and the Read Aloud pill shows. History and Outline jumps close it too.
- **Pages** share `WordMenuPageScaffold` (title 30 pt, rows in a scroll view, 110 pt of room for
  the corner button), `WordMenuRow` (soft fill, radius 14, at least 44 pt), `WordMenuToggleRow`
  (switches in Lineform blue; the whole row is one switch for VoiceOver, so its target is the row),
  `WordMenuGroupLabel`, `WordMenuNote` and `WordMenuPrimaryButton`, the one primary style: a
  full-width Lineform-blue pill (#2F6BDE, white text 4.5:1). Pages reach the editor only through
  `EditorCommands`.

### Files

`FilesSection`, `FolderView` (a folder's page) and `FilesStore`. It keeps the Mac's rules
(files-sidebar.md) and adds iPhone ones:

- **Tags** (2026-12-27): with nothing typed, the most used tags show as chips under the field
  (`FilesTagChips`, at most 12, each with its note count); a tap makes the tag a token in the
  field (`FilesTokenField`, a stock `UISearchTextField` in a representable so its tokens and
  Backspace are the system's). Tokens and words combine (search.md § Tags in search). The counts
  come from `FilesStore.tagIndex` (one for the app's life, so the chips are already there when
  Files opens), refreshed (latest wins, off the main thread) when Files appears and when its
  roots change; it is not stopped when Files goes, so a page opening as another fades keeps its
  scan. While a section slides in, the card's strip takes no taps, so a tap on a
  chip as Files arrives lands on the chip instead of closing the menu.
- **Search** sits at the top. It is `SearchController`, made on the first query (never in
  `init`). Search stays here, in ⋯ ▸ Files: there is never a find bar on the document page
  (owner's option C, §24 of the TestFlight feedback, `mockups/find-replace.html`). Under the field,
  the **scope button** (`FilesSearchScope`: a pill with a chevron, a native menu with checkmarks)
  picks one of two scopes, and only that scope's results show. The field sits in **one white card
  with the field and the replace row inside** (option C's `.cbox`: the card colour, radius 16,
  6 pt padding, a soft two-layer shadow; the field and the replace field on the field colour,
  radius 10, a FIXED 40 pt tall, so the row never moves when typing starts — there is no clear
  button), the replace button (drawn 36 pt, radius 10) on its left, the count inside and the
  arrows (36 pt) on its right; the scope pill under the card; results under the pill, 10 pt
  apart. With the open document as the scope and nothing typed, nothing shows under the pill
  (no folders, no Recent):
  - **All documents** (the default; prompt "Search all documents"; `SearchFilter.all`): this
    document's matches, file-name matches (`QuickOpenIndex`) and matches inside other files
    (`CrossFileSearchModel`), grouped into ONE card per document (`SearchResultCard.cards`) with
    its first matching line, the match in bold. A tap activates that row: an in-document match is
    selected and scrolled to, another file opens with its match selected (the open's task holds
    the editor, not the controller). The quiet status says "Searching…" or "No matches". The
    search's file scan starts on the first query that needs it and ends with the page
    (`setVisible(false, for: .search)`). No replace button and no arrows here: replace only ever
    touches the open document.
  - **The open document, named by its FILE name** with the extension ("Export update.md";
    "Untitled" for a document never saved; prompt "Find in document"; `SearchFilter.document`, so
    nothing is scanned). The field shows a compact count, "2/5" (VoiceOver: "2 of 5"; the count
    alone while no match is current after a replacement, "0" for none), with ↑ / ↓
    (`chevron.up`/`chevron.down`, wrapping; Return in the field is ↓) that move the CURRENT
    match in the list only. The matches are rows (up to `SearchController.maximumDocumentRows`,
    500; the count and arrows reach every match), each its own white card with a soft shadow
    (radius 12), the match on a blue wash (Lineform blue at 0.42, `mark.hit.now`), the current
    one outlined in Lineform blue (1.5 pt). The **replace button** on the field's left
    (`arrow.left.arrow.right`, tinted blue while open) toggles a second row: "Replace with",
    **Replace** (the current match, then on to the next: `SearchController.replace`, which
    re-resolves against the live text) and **All** (blue pill, VoiceOver "Replace All";
    `replaceAll`, ONE undo step). Both go through `EditorCommands` → `applyRuleEdit`, which
    refuses while text is marked (IME) or an AI review is up. Leaving the scope closes the row.
  - A tap on a match (either scope) closes the menu, selects the match and scrolls to it in the
    mode on screen, then flashes it (`EditorCommands.flashMatch`: the match itself in Write and
    Preview, its rendered line in Read), because the selection is not drawn while the keyboard
    is away.
  - The magnifying glass shows only while the field is empty; typed text takes its place. A long
    file name never widens the scope pill: one line, cut in the MIDDLE so the extension stays
    (`.truncationMode(.middle)`), the pill capped to the page width; VoiceOver reads the full
    name. The native menu cannot cut in the middle, so its item is pre-cut to 24 characters
    (`FilesSearchScope.middleElided`, by composed characters).
  - Every control has a label ("Search in" + the scope, Show/Hide Replace, Previous/Next Match,
    Replace, Replace All), every target is 44 pt, the text follows Dynamic Type (the replace row
    stacks under the field when it no longer fits), and each change of the current match is
    announced (`EditorSearchResolver.accessibilitySummary`, only when it changes).
- **Roots.** "iCloud" (cloud icon; `<container>/Documents`, the folder named Lineform) when the
  container resolves and `Lineform.settings.showICloudInSidebar` is on (followed live), and **On My
  iPhone** (iphone icon), the on-device save folder, ALWAYS, beside iCloud too and even when
  empty, so a writer can keep documents on the device (it is one root only if iCloud resolves to
  the same folder). Debug never resolves iCloud. Then, while Settings › Workspace Folders is on,
  each Workspace Folder in the order added (2026-11-27, below). Nothing else: no Open from Files…,
  no New Document row and no New Folder (the Mac has none) — owner review 2026-11-24, matching
  `mockups/word-menu.html`.
- **Each root**: its heading (cloud or phone icon; On My iPhone's heading has the mockup's iCloud
  styling: 12 pt uppercase, tertiary ink, the icon beside it) with a **+** in Lineform blue — a
  blue round button with a white +, the New Document pill's blue (`WordMenuRoundButton`, 30 pt
  drawn, a 44 pt target, "New Document in iCloud"; owner review 2, 2026-11-24) — that
  makes a new document in that root (`OpenDocument.newDocument(in:)`), then its folders as plain
  rows (folder icon close to the name, the count of its documents on the right, a chevron), then
  its own documents as cards, iCloud placeholders included (opening one downloads it). An empty
  root is its heading and "+" alone: no "No Markdown files" (owner review 4, 2026-11-24; before
  it a root listed only its folders, so an iCloud folder of documents and no folders showed
  nothing under its heading while Recent listed them). An empty folder's page is the same: no
  empty-state text, only New Document. After both roots, **Recent**: both roots' own documents as cards, newest first
  (`recentDocuments(acrossRoots:)`). A folder's page shows its subfolders as rows, its documents
  as cards, and **New Document** as the blue pill, which saves in that folder.
- **Room for the corner button.** Every page and list keeps `WordMenuMetrics.bottomClearance`
  (110 pt) below its last item inside the safe area (which holds the home indicator), more than the
  button's 48 pt plus its 20 pt margin, so the last card or row always scrolls fully clear of ✕/←,
  Files' search results and folder pages included. Known: with a text field's keyboard up, iOS 26
  draws its predictions bar above the frame SwiftUI's keyboard safe area reports, so the ← button
  sits partly under that bar (content still clears it).
- **Cards** (`DocumentCard`): two across, all 150 pt tall, text clipped; a lone card spans the
  width, two or more are always half width (`WordMenuCardGrid`). White with a soft shadow on light,
  a lighter grey (#3E3E3E) with no shadow on dark, clearly apart from the darker search field. The
  name, where it is (the root's name at its top) and when it changed, then the start of the text
  (`DocumentCardPreview`: the first 2 KB, read off the main thread, the title line and Markdown
  marks dropped; nothing for an iCloud placeholder). No ring on the open document. Its ⋯ offers
  Rename… and Move to Trash (the confirmation, Cancel the default).
- **Swipe actions**, like Mail's (`FilesSwipeAction`): swiping a card left reveals **Move to
  Trash** (red; a downloaded file only, never a folder) and the move to the other root: **Move to
  iCloud** for an item On My iPhone (only while iCloud resolves and is shown) or **Move to On My
  iPhone** for one in iCloud. A folder row swipes to the move only. Both act at once (the Trash and
  moving back undo them) and are VoiceOver custom actions on the item. The swipe is a UIKit pan
  that begins only for a sideways movement, so a vertical drag still scrolls the page.
- **Moving between roots** (`FilesStore.move(_:to:)`): never replacing (a taken name gets a
  number, "Notes 2.md", `freeName`, case- and normalisation-blind). Into or out of the iCloud
  container it is `FileManager.setUbiquitous(true/false, itemAt:destinationURL:)`, off the main
  thread (it coordinates itself); otherwise the coordinated `.forMoving` move. The open document is
  saved first and follows the move (`userRenamed(to:)`), so typing continues into the moved file.
  Workspace items and placeholders do not move, and nothing not downloaded does: a folder holding a
  stub or a file that is not current, or an iCloud file that is not `.current` (its download
  starts), is refused with a notice (files-sidebar.md ▸ iPhone ruling, 2026-11-24).
- **New Folder** (dormant: no iPhone UI since 2026-11-24; `FilesStore.createFolder(named:in:)`):
  the shared `FileRenaming` name rule, then a coordinated create that never replaces (`createDirectory(withIntermediateDirectories: false)`), then
  a scan. The iPhone's scan lists a folder with nothing in it (`OutlineFileScanner.items(…,
  keepsEmptyFolders: true)`; a folder of other files such as `images/` stays out; the Mac's scan is
  unchanged).
- **Lazy:** the menu makes the store visible only while Files or a folder is on screen
  (`setVisible(_:for: .files)`, counted per client), and nothing is looked up, scanned or watched
  before. Scans run off the main thread with `OutlineFileScanner` (placeholders under their real
  names, one row when the real file is there too; `.Trash` never), latest wins. A sort or Show
  Hidden Folders change (both in Settings) re-scans.
- **Coordinated:** rename and moves go through `NSFileCoordinator` with `.forMoving`, on the
  main actor like OpenDocument's own writes. Trash is NOT wrapped (2026-12-28): on iOS
  `trashItem` coordinates the move itself through the File Provider, and inside our claim it
  waited forever, freezing the app on Move to Trash. It runs off the main thread after the open
  document flushes, and its own coordination still reaches the presenter. Don't re-wrap it; a
  test double that skips coordination can't catch this, so `FilesStoreTests` uses `CoordinatingTrashOperations`, which coordinates like the File Provider (a re-wrap hangs it).
  The open document follows a rename or move and lets go
  of a trashed file (`fileWasTrashed(at:)`). Trash is `FileManager.trashItem` only: a refusal shows
  "Couldn’t move “%@” to the Trash." and the file stays. There is no `removeItem` path.
- **Workspace Folders** (2026-11-27, `docs/superpowers/specs/2026-11-27-workspace-folders-design.md`
  §3). Settings › Files › **Workspace Folders**, after Sort folders by (`WorkspaceFoldersRows`): a
  switch, off by default, whose explanation is its VoiceOver hint only (no visible caption; it
  names Dropbox, Working Copy, Nextcloud and servers connected in Files, and says Google Drive and
  OneDrive give single files only). While on: one row per folder (name, where it lives in the
  secondary ink — `WorkspaceLocationLabel`, nil on iPhone unless the folder reports a container
  name — and a round ×; one VoiceOver element "Notes, Dropbox" with Remove as its own button and
  a custom action), then **Add Folder…** in Lineform blue, which opens
  `.fileImporter(allowedContentTypes: [.folder])` (New Folder is built in). Clear Version History
  stays last, on its own, with space above. The list is the package's `WorkspaceFolderList` (one
  key, `Lineform.outline.workspaceFolders`, per device); an old build's
  `Lineform.outline.workspaceBookmark` is moved in once (`migrateIfNeeded`, switch stored on).
  `FilesRootID.workspace(UUID)`: each workspace's root id is its stable id (raw value
  `workspace-<uuid>`, used by the collapsed-roots key and App Intents ids), never its path. Each
  has its own plain bookmark (made while the scope is held, which on iOS carries the grant),
  scope held for the store's lifetime, state (`.available` / `.unavailable`), monitor while Files
  is on screen and latest-wins scan. Adding refuses (alert, nothing kept) the same folder twice, a
  folder inside or holding another workspace, and Lineform's own folders (its iCloud folder, On My
  iPhone), all on a component boundary through `FileIdentity`. × removes at once and touches
  nothing on disk; when the open document lives inside, its scope is kept until that document is
  replaced (`releaseUnusedWorkspaceScopes(keeping:)`, from `DocumentScreen`'s `document.url`
  change). An unavailable workspace keeps its heading and says "Workspace folder unavailable".
  Workspaces join Recent, Files' search (headings by name), Export & Print's chooser, Spotlight and
  the App Intents entity list (`PhoneNoteLibrary.live()` reads `FilesStore.shared.libraryWorkspaces`
  on the main actor). Moves between a workspace and iCloud / On My iPhone stay refused. While the
  switch is off the list and its held scopes stay; nothing is listed, scanned or watched.
- **Watching:** one `DocumentFolderMonitor` per visible root while Files is on screen.
- **iCloud placeholders:** listed under their real names; opening one downloads it first. No
  Rename, Trash or move until downloaded (`.notDownloaded`, always with the store's notice, and the
  download started). Search cards carry the scan's real flag (`FilesStore.listedItem`), so a card
  for a placeholder offers no Move to Trash. The tree is not kept downloaded.
- **Search and files not downloaded:** content search reads a `.downloaded` file (a local copy,
  not the latest) and skips a stub or dataless one; when any was skipped, the results end with
  "Some iCloud documents aren’t downloaded, so their text wasn’t searched."
  (`SearchController.notDownloadedNote`).

### Outline

`OutlineSection` and `OutlineModel`: the heading tree of the current text (`MarkdownOutlineParser`,
`MarkdownOutlineTree`), like the Mac sidebar's outline: each heading with its level's icon (the
Mac's `iconName(forHeadingLevel:)`: `textformat.size`, `list.bullet.indent`, `text.alignleft`), the
top level heavier, nested rows indented 17 pt with a thin guide line down them (an iPhone
addition). It is built when the page opens and rebuilt 0.3 s after the text changes. Tapping a
heading closes the menu, scrolls it to the top of the surface on screen through `ModePositionKeeper`
(it does not move the selection) and flashes it (`HeadingFlash`: a Lineform-blue `CALayer` behind
the heading's line that fades out over 1.1 s; never a text attribute, so nothing reaches the text
or the undo history; in Read it lands on the rendered line through `SourcePosition`). With no
headings: the Mac's "Add a heading (# or ##) to build an outline."

### Markdown Basics

`BasicsSection`, as `mockups/word-menu.html` (`.mdgroup`, owner review 2, 2026-11-24): each group
is its own grey card (the soft fill, radius 14) under its small label (8 pt between them), 14 pt
between one card and the next label. Exactly the mockup's groups and rows, by row identity
(`BasicsSection.basicsGroupRowIDs`): **Headings** (Heading 1, Heading 2), **Emphasis** (Bold, Italic,
Strikethrough, Code), **Lists** (Bullets, Numbers, Checkbox), **Links & images** (Link, Image) and
**Blocks** (Quote, Table, Math, Diagram), then the marks key, **What the marks mean** (see
"Change marks"); the reference's other rows are not shown
(`OutlineBasicsTests.testBasicsGroupsAreTheMockups`). A row is the mockup's three columns
(1 : 1.2, then 36 pt): its short name ("Title", "Bold", "Bullets": `BasicsSection.name(for:)`),
the Markdown in grey monospace, and the copy button (drawn 36 pt, a 44 pt target) that copies its
`copyAffordance` text and turns into a blue check for 1 s (`BasicsCopyState`, which also announces
"Copied"). Full-width hairlines (the hair colour at 70 %) between rows.
VoiceOver reads one element per row, the explanation then the syntax (`Row.accessibilityLabel()`).

`MarkdownReference` has an iPhone branch behind `#if os(iOS)`, in all six languages: Markdown only
(no label rows — Tab, Block Spacing — and no Spelling or Search sections), "Tap it in Read to
toggle" for a done task, the heading shortcuts marked "with a keyboard", and the table row's
"Insert from the format row." (it named the old Menu's Document section). The Mac's text is
unchanged, byte for byte (`MarkdownReferenceSectionsTests.testIPhoneWordingSpeaksToTouch`).

### Themes

The word closes the menu and opens the Styling sheet (see "Styling sheet"): the Mac's Reading
Experience panel, the Mac's presets (Themes: Original, Quiet, Paper, Code, Calm, Focus;
Accessibility: Low vision, Dyslexia, Listening), selecting the preset the profile matches. The sheet has no title (owner review 2): it starts with the small
"Themes" label (13 pt semibold, secondary ink, 27 pt below the top: the mockup's padding, grabber and
gap) and the preset cards, then the controls (`word-menu.html` `openThemes()`). On a dark theme the sheet is a step darker than the page (#1F1F1F,
`StylingSheet.surface(for:)`) and every preset card has a visible light edge (white at 0.26), so the
Quiet card never blends into the sheet.

### Settings

`SettingsSection` over `AppSettings` (an `ObservableObject`, `AppSettings.shared` on
`UserDefaults.standard`), as the approved mockup: single-line rows, no visible description and
no icons ("we don't need all this text everywhere", owner 2026-11-24). Each row's explanation is
its VoiceOver hint only (`WordMenuToggleRow.hint`). Order: the three switches, then **Files**
(Show iCloud in Files when it resolves, Show Hidden Folders, Sort folders by), then **History**
(Clear Version History). Each value is per device, under the Mac's `Lineform.settings.*` key
(`LineformSettingKeys`), on by default. The hints are worded for iPhone: no iPhone string names a
Mac or a sidebar (`SettingsTests.testNoMacOrSidebarWordingInIPhoneStrings`).

- **Automatic Dark Mode** (`automaticDarkMode`). `DocumentScreen` draws with
  `AppSettings.displayProfile`: the Mac's `ReadingProfile.displayProfile(automaticDarkMode:systemIsDark:)`,
  with "dark" read from the trait collection's `userInterfaceStyle`. In Dark appearance a light
  theme draws as Quiet. The stored profile keeps the writer's theme.
- **Show iCloud in Files** (`showICloudInSidebar`, the Mac's key). New documents still save there.
  Shown only when this device's iCloud container resolves (`FilesStore.isICloudAvailable`, looked
  up off the main thread, `lookUpICloudAvailability`, again each time Settings appears while it did
  not resolve, and after `NSUbiquityIdentityDidChange`; `SettingsSection.shownFilesRows`), so never
  in Debug, which has no iCloud entitlement. It is the first row of the Files group.
- **Check spelling while typing** (`checksSpellingWhileTyping`).
- **Lineform announcements** (`checksForAnnouncements`): it gates the announcement request itself.
- **Check Document Now** left Settings (owner review 2026-11-24): it is **Spelling** in the Aa
  Format sheet (`FormatPanel`; see "The selection row and comment field").
- **Files:** Show Hidden Folders (`FilesStore.setShowsHidden`, `Lineform.outline.showsHiddenFolders`)
  and Sort folders by (Name, Date Created, Date Modified, the value on the right, no icon; one sort
  for every root, under both Mac keys). The owner keeps both.
- **History: Clear Version History** (owner review 2, 2026-11-24, the same wording on the Mac so it
  never sounds like it deletes documents), destructive, with no visible description or value (its
  VoiceOver hint: "Deletes the earlier versions Lineform kept of passages you changed. Your
  documents stay exactly as they are."), and the destructive
  confirmation "Clear version history?" / "Earlier versions of passages in every document will be
  removed. This can't be undone. Your documents aren't changed.":
  `SettingsSection.clearHistory(store:)` → `PhoneHistoryController.clearAllHistory(in:)`.

### Export & Print

`ExportPrintSection`, exactly the approved mockup (`word-menu.html`, `export`; owner 2026-11-24:
"I don't want icons everywhere"): plain rows, no icons or chevrons, in three runs, through
`ExportRows` (the commands) and `ExportCommands`:

- **Export PDF… · Export HTML… · Export Markdown…** (`PhoneExportFormat`). Each opens the share
  sheet for its copy (see "Export, print, share and read aloud").
- **Share…** (the document's own file, saved first; off while an Untitled document has nothing
  typed) and **Print…** (the Styled layout).
- **Convert to Plain Text / Convert to Markdown**: the title
  follows `OpenDocument.textFormat` (the Mac's strings); the state machine is the Mac's, verbatim
  (`TextFormatConversion` over `MarkdownPlainTextConverter`), through the editor, ONE undo step.
  Convert to Markdown restores only while the converted text is unchanged. A `.txt` opened from
  disk has nothing to restore, so the row is off. The page stays open so the new title shows, and
  VoiceOver hears "Converted to …".

Insert Table and Reformat Table left the menu (they belong with the selection row).

### Read Aloud

`ReadAloudPill`, while `ExportCommands.readAloudPill` is not `.hidden`: on the ⋯ button's line,
from the left margin up to it. "Reading aloud" (or "Paused", or "Finished reading"), pause/play
(read again, ↺, once finished) and ✕ (ends reading and closes the pill), each on a round
background inside a 44 pt target: the page colour on a light page, and on a dark page ink at 0.18
over the pill's wash (`PhoneInk.readAloudButton`; the page colour was invisible there), the glyph
measured at 3:1 on it (`PhoneInk.Role.onReadAloudButton`). Every glyph is an SF Symbol at one
weight. Reaching the end does not hide the pill (owner review 4): it turns `.finished`, and its
button reads the same text again from its beginning (`replayReading`, the text kept from the
start). Only ✕ (`stopReading`) or a document swap (`documentWillChange`) hides it; the audio
session is still handed back at the end. The pill ALWAYS shows the words, pause/play and ✕: the two buttons keep their size
(`fixedSize`, layout priority) and only the words shrink in a narrow pill (owner review 2: a pill
with only the ✕ was seen; verified in the simulator: reading, paused, both buttons). Nothing about
it times out. `OpenDocument.onDocumentSwap` still stops reading on a swap.

### History

`HistorySection`, like the Mac's History sidebar tab: one line ("Earlier versions of passages you
changed in this document. Your file only ever holds the current text."), then the passages that
locate in the text and have earlier versions, as grey cards in text order
(`PhoneHistoryController.passageSummaries(text:)`: the passage's current text, its version count,
when it last changed; reading only). Tapping one closes the menu and enters History mode on that
passage (`HistoryEntry.enterFromMenu(…, passage:)` → `showPassage`). The ⋯ button is hidden while
History mode is up, so nothing sits behind Done.

### Connect Your AI

`ConnectAISection` over the Mac's `ConnectAIPresentation` and `AIConnectionStore`, with a
`ConnectAIFormModel` made fresh each time the page appears (a typed key never outlives it). One
short sentence ("Use your own AI account to rewrite and proofread. Nothing is sent until you
choose an action."; owner review 4 shortened it), the providers as rows (the picked one ticked), the
billing note, then the key field (Other: address, optional key, model), the Model row and the
blue pill, which says just **Connect** (owner review 2, 2026-11-24). Under it, in small secondary
text, the consent: what is sent and to whom ("Lineform will send the passage you select, or the
whole document when you choose Ask AI for it, to Anthropic.", or the typed host, or "that
address"), then the privacy note
(`ConnectAIPresentation.consentNote`; VoiceOver reads it as the button's hint). The **Model** row
lists the provider's models by name, cheapest first (`AIProvider.models`, the Mac's table; default
the cheapest, e.g. "Claude Haiku 5.5"); the stored choice is the model ID (`app-integration.md` §
Models). Connecting makes no request; the key is kept in the Keychain only, and connecting
deletes the other providers' keys. Connected: "Connected", the model, **Ask AI…** for the whole
document (while Write or Preview is on screen and the document has text; no icon, its note "Sends
the whole document to your AI."; it closes the menu, then runs the shared length policy, see "Ask
AI for the whole document") and Disconnect.

### About Lineform

`AboutSection`: Check for Updates… (see "Check for Updates"), Lineform Guide ↗, Privacy Policy ↗,
Terms of Use ↗ (Safari, the package's `LineformLinks`), and "Version x.y.z" centred about 40 pt below.
No repeated "Lineform" heading.

### Save As

Not in the iPhone menu since 2026-11-24 (the approved Export & Print has no Save As); the export
picker (`SaveAsPicker`) is gone. `OpenDocument`'s two calls stay, tested (`PhoneSaveAsTests`), and
`SaveAsStaging` still clears `tmp/SaveAs` at launch. What they do:

- `prepareSaveAs` saves the pending text first (`flush`, so an Untitled document gets its file in
  the save folder by the ordinary autosave rules), then writes the text's exact bytes
  (`MarkdownFileCodec`: a BOM and CRLF survive) under the file's name into a fresh
  `tmp/SaveAs/<UUID>/` folder. The row is off while an Untitled document has nothing to name it
  (`canSaveAs`, the same rule as Share). A failed save closes the menu so the save notice shows.
- The system export picker, `UIDocumentPickerViewController(forExporting: [copy], asCopy: true)`,
  places that copy, presented with UIKit like `ActivityShareSheet`. Its "Save as" name is editable,
  and its own "Replace?" covers a file already there.
- `adoptSaveAs` moves the document to the picked URL: it stops watching the old file, releases the
  old file's security scope, holds the new file's scope, watches the new file, and plans autosave
  as an opened file. Text that changed while the picker was up is saved to the new file at once. A
  copy made for a document that another one has since replaced is refused.
- Cancel changes nothing. `tmp/SaveAs` is deleted when the picker closes, either way, and at
  launch.

### New Document in a folder

`OpenDocument.newDocument(in:)` is `newDocument()` plus `newDocumentFolder`: until the document has
a file, its first save creates it in that folder (named from its first line, never replacing),
instead of the save folder; a pasted image goes there too. The next New Document or open clears it.
Scene restoration keeps working: a path outside the save folder is stored absolute.

### Scan (the + pop-up)

Where Apple's document camera works (`VNDocumentCameraViewController.isSupported`), every Files +
(a root's round +, workspace roots included, and a folder's New Document pill) is a SwiftUI `Menu`
(`NewDocumentChoices`, system glass, `.menuOrder(.fixed)`): Document (what + did before) and Scan.
Elsewhere (the Simulator) the + makes a document at once. `ScanFlow` (`LineformiOS/Scan/`, owned by
`DocumentScreen`, handed to Files through the `scanFlow` environment value) checks camera access
(denied or restricted: an alert with the approved line and Settings), shows `DocumentCamera`
(VisionKit) full screen over the menu, and on Save closes the menu to the page, where "Reading N
pages…" shows with Cancel (`QuietNotice` with an action). Pages are read one at a time off main
(`VisionScanTextRecognizer`: `RecognizeDocumentsRequest`, language detection plus the preferred
languages as hints) inside a background-task assertion; each photo exists only inside its page's
task and nothing is written but the note. The package's `ScanLayout` (title, headings by letter
size, list items, paragraphs) and `ScanMarkdownBuilder` (joins, page continuation, escapes, never
`---` first) make the note; it is saved like New Lineform Note (`newDocument(in:)`, `edit`,
`flush`; the create records its fingerprint in `coordinatedWrite`), the screen switches to Read,
and "Scanned N pages into “Title”" shows (`OpenDocument.showNotice`). If the open document cannot
be put away, `saveNewNoteBeside(_:in:)` writes the note into the chosen folder; if that fails too
the text is held in `ScanFlow.heldNote` and written once a save succeeds or the app becomes active.
Cancel, a system end and an empty scan create nothing. Debug only: `-LineformScanPreview` shows the
pop-up in the Simulator and feeds the mockup's two pages through everything after the camera.

### Editor commands

Pages act on the editor only through `EditorCommands`, implemented over the live editor
(`LiveEditorCommands`): top-aligned scrolling through `ModePositionKeeper` in the current mode, the
heading flash, a search match's flash (`flashMatch`), selection, Insert and Reformat Table, Check Document Now, and `replace` /
`replaceAll`, each ONE undo step through `applyRuleEdit`. `replaceAll` rewrites one span from the
first range to the last and copies the text between the ranges through unchanged, so line endings
survive. `DocumentScreen.bottomChromeClearance` uses the tallest bottom-right button: ⋯ is 48 pt
(the link button is 38), and they share one row (`bottomChromeSpacing`, 12 pt).

## History

Per-passage History on iPhone (roadmap step 9) is the Mac's feature on the Mac's engine and store:
`PhoneHistoryController` (`LineformiOS/History/`) is the Mac's `DocumentHistoryController` without
AppKit, over the package's `DocumentHistoryEngine`, and the store is the Mac's
`RoutingPassageHistoryStore` (platform `iphone`): a document in the Lineform iCloud folder keeps its
History in the container's `History/v1/` and so shares it with the Mac (the merge, tombstones,
moves and Clear History are in `editor-behavior.md` § History, Sync); every other document's
History is local to this iPhone. History never writes into the document file.

- **Nothing at launch.** `PhoneHistoryController.sharedStore` is the package's `LazyHistoryStore`
  (the Mac's is too): the app's `OpenDocument.live()` is built at launch, but the router is made at
  the store's first use — the first document opened with a file, or Clear History — and the device
  name (`iphone-<UUID>`, in the Keychain for this device only, never restored onto another iPhone)
  is read only when a document in the Lineform iCloud folder first uses History. The session's one
  prune runs at that first open, on a background queue
  (`HistoryModeTests.testTheLiveDocumentMakesNoHistoryStoreAtLaunch`).
- **Shared writes never block the editor.** Saves, moves and Clear History of shared History run on
  the shared store's queue, coalesced; a load never waits for a record iCloud has not downloaded
  (it merges at a later load). When iOS has evicted this iPhone's own record
  (`.iphone-<UUID>.json.icloud`), the save is held (load still shows it) until the record is back,
  never written over it unread (`editor-behavior.md` § History, Sync).
- **Moving a document to On My iPhone** reads every shared record first, downloading the Mac's
  `.mac-….json.icloud` stubs (off the main thread, 30 s each), and deletes the shared History
  folder only when all were read; otherwise the folder stays and the session's next prune retries.
  The downloaded passages join the open document's engine (`adoptMovedHistory`)
  (`editor-behavior.md` § History, Moves).
- **Lifecycle.** `OpenDocument` drives the controller: open, close before a swap, persist after a
  save, `documentGotFile` when an Untitled document is first saved, `fileMoved` for the first-line
  rename, a user rename, a presenter move and Save As, `documentReloaded` for live reload (History
  mode ends without the collapse), and close when the file is deleted or trashed elsewhere.
- **Edits.** Every character change reaches History from ONE text-storage hook
  (`didProcessEditing`, `.editedCharacters`), in pre-change coordinates, TRIMMED to the minimal
  changed span (`HistoryUndoCollapse.unambiguousEdit`, the Mac's per-edit trim — a change in
  repeated text reports the union of its placements, so a passage there is dropped, never left on
  the wrong copy): an undo, redo or grouped
  edit reports its whole range even where nothing changed, and the engine drops every passage an
  edit straddles. The storage has already changed when it reports, so the hook keeps a copy of the
  text while History is attached (`State.historyShadowText`, kept in step by each report; out of
  step it is remade and the edit is a whole-text replacement). History's own edits run in
  `performHistoryEdit` and are not reported; `setDocumentText` and edits over 1 000 UTF-16 units are
  whole-text replacements (`LineformiOSTextView+History.swift`,
  `HistoryEditReportingTests.testAWideEditIsTrimmedToWhatChanged`).
- **Entry points (D10, D11).** The word menu's **History** page lists the passages; tapping one
  closes the menu, ends any AI work
  (`SelectionController.endAIForHistory`: a review ends keeping what was accepted, then a request,
  marks or a message go — the Mac's History tab), switches to Write and enters History mode on that passage
  (`HistoryEntry.enterFromMenu(…, passage:)` → `showPassage`). **Replace With…** is the
  selection row's button, its ONE entry point (the system edit menu carries only spelling),
  offered only outside History mode and where the Mac offers it
  (`LineformTextView.offersReplaceWith` → `PhoneHistoryController.canAdd`: one line, no front
  matter, fenced code or math). It ends a request or review and dismisses Find's wash first
  (`AIActionController.yieldToHistory`, the Mac's show-History path), keeps the selection as the
  passage's original, enters History mode on it, and the bar opens "Type a replacement" with
  focus (only a Replace With… session shows that field: `PhoneHistoryController.offersReplacementField`); leaving without a replacement discards the passage (Mac parity). History mode is Write's:
  entering it from Preview switches to Write, and switching to Read or Preview leaves it (with the
  collapse).
- **AI and History** (the Mac's semantics, `AIHistoryRecording`): `PhoneHistoryController` is the
  AI controller's History, assigned once by `DocumentScreen` (`selection.aiHistory =
  document.history`). AI is unavailable in History mode (`allowsAIAction`; the editor is read-only,
  so neither the row nor the word menu's Connect Your AI ▸ Ask AI… shows). History records ONCE, when a review ends:
  one passage per changed paragraph, the original and the AI's text. Abandoning (a live reload,
  another document, the controller's `abandon`) records nothing (`PhoneAIHistoryTests`).
- **The editor in History mode.** Read-only (`isEditable` false, so the keyboard goes); a tap
  selects the innermost passage under it (shortest range, then the finer level) and a tap on
  ordinary text returns to the overview; the page keeps `historyCardClearance` (300 pt) below its
  last line for the card. Hardware keyboard: ← / → step the selected passage, Esc deselects, then
  leaves; a printable key leaves History mode (with the collapse) and types. ⌘Z and shake find an
  empty stand-in undo manager while History mode is up; leaving collapses the session into ONE
  undoable edit plus a version-restore undo action, as on the Mac.
- **The wash (phone exception).** Every located passage is drawn as a rounded box with the Mac's
  `HistoryPalette` fills and depth layering (`HistoryWashDisplay`, the Mac's `layerFills` without
  hover): the overview wash stacked per depth; with a passage selected, it is blue, passages inside
  it add ink layers, and every other passage takes the focus-other fill. The boxes are
  `CAShapeLayer`s in `HistoryWashView`, a subview BEHIND the text container's view (above the
  Reading Ruler), built from TextKit 1 line fragments like the spelling underlines — never text
  attributes (`HistoryModeTests.testWashIsNeverInTextStorage`). **Exception:** the Mac also recedes
  the ink outside the selected passage with layout-manager temporary attributes; iOS TextKit 1 has
  no temporary attributes, and a storage colour change would churn highlighting and undo, so the
  phone draws the wash only. Full ink on every fill is AA in every theme (`HistoryPaletteTests`).
- **The bar** (`HistoryCard`), the approved mockup's one line (`word-menu.html` `.hist`; owner,
  2026-11-24): at the bottom, 14 pt inside the screen's sides, on the soft surface
  (`PhoneInk.searchFieldWash`, the Read Aloud pill's) with 16 pt corners and the mockup's shadow
  (0, 6, 20 at 0.15). "Version 2/2" (the owner's compact form), then ‹ › as 36 pt round buttons
  (`PhoneInk.readAloudButton`: the page colour, a lighter circle on a dark page; glyphs 3:1,
  `onReadAloudButton`) in 44 pt targets, off at the first / last version, then Done as a pill in the
  ink with page-colour text. With nothing selected the line reads "Tap a highlighted passage to
  see its versions." (`PhoneInk.Role.secondaryOnSoftBar`, AA on the bar). ABOVE the bar, only when
  the selected passage has more than one level available, those levels as tabs (Paragraph ·
  Sentence · Word, never a greyed one). The "Type a replacement" field (its return button "Add")
  shows inside the bar only in a Replace With… session, never from ⋯ ▸ History. There is no version
  list and no Delete from History on iPhone any more (not in the mockup; the controller's
  `deleteVersion` stays). The ⋯ button is hidden while it is up, so nothing sits behind Done. For
  VoiceOver the version line is adjustable (swipe up / down steps the versions) and carries Select
  Next / Previous Passage and Exit History; its label is the Mac's "Sentence, version 2 of 3", and
  every step, level change or new selection is announced with it
  (`UIAccessibility.post(.announcement)`); ‹ › are "Earlier version" / "Later version"; Escape
  leaves.
- **Clear History** (Settings): the store's `clearAll()`, then `didClearAllNotification`; every
  controller on the store re-reads it, replacing its engine BEFORE leaving History mode (leaving
  saves).
## The selection row and comment field

> **2026-11-24:** Ask AI on the row, and the word menu's Connect Your AI ▸ Ask AI…, open the AI sheet (`AISheetView`; see
> `editor-behavior.md` § The AI drawer and sheet). The comment field is no longer opened; its code
> remains until the selection row's redesign removes it.

`LineformiOS/Selection/` (`SelectionController`, `SelectionRow`, `CommentField`).

**The writing bar (owner, 2026-12-02; mockup `Lineform-mobile/docs/mockups/writing-bar-aa-paperclip.html`;
decisions record § "Decided 2026-12-02: the iPhone writing bar").** It replaced the scrolling
format row of 2026-11-24.

- **A floating pill, as in Notes.** Still the editor's `inputAccessoryView`
  (`FormatBarAccessoryView`), so it rides the keyboard through every motion. The accessory is
  `SelectionRow.accessoryHeight` (60 pt) while `phase == .row`, 0 otherwise: a 52 pt Liquid Glass
  capsule (`.glassEffect(.regular, in: Capsule())`), 10 pt in from each side, with an 8 pt
  see-through gap above the keyboard. Touches in that gap fall through (`point(inside:)`). With a
  hardware keyboard the accessory adds the home indicator's band, as before.
- **Items spread evenly** across the pill (a `Spacer` between each), 40 pt drawn, every target at
  least 44 × 44 pt (`ChipTargetLayout`). No fills; a pressed item only dims (`FormatChipStyle`),
  never a tint. Menus are native SwiftUI `Menu`s with `.menuOrder(.fixed)`, so they read top to
  bottom in the mockup's order even though they open upward.
- **What it holds** (`SelectionController.rowItems`): Ask (while connected), Aa, then by state —
  typing: List (Bulleted List, Numbered List), Table, the paperclip; a selection: B, I, Link, Replace
  (a menu of `replaceChoices`: Replace With… where History can keep the selection, Another Word for
  one word while connected; absent when it would be empty); the caret on a table row (`|`):
  Edit Table, Tidy (2026-12-27; + Row and + Column moved into the Edit Table sheet, the
  **Edit Table** bullet earlier in this file). A selection wins over the table state.
- **Aa and the Format sheet.** Notes' treatment, matched against the owner's Notes screenshots
  (2026-12-02). Aa swaps the editor's keyboard for an empty input view and drops the bar (the
  caret stays in the page) and presents `FormatSheetController`, Apple's standard page sheet: the
  title "Format" at the leading edge (title-3 bold, no glass) and the system close button
  (`UIBarButtonItem(systemItem: .close)`), with the system undo arrow
  (`arrow.uturn.backward`) beside it: dimmed until something changes in the sheet, then one tap
  undoes one change, dimming again once the sheet's changes are undone. The page behind is never dimmed
  (`largestUndimmedDetentIdentifier`): the writer sees and taps the text; the sheet's current
  style follows the caret. One custom detent, as tall as its contents. ✕ or a swipe down closes
  it and the keyboard and bar come back (`formatSheetDidClose`); the page losing focus (Read)
  closes it. Inside: the heading styles in one sideways capsule, each at its size (26/21/18/16/
  14/13 bold, Body 16), the current one a solid Lineform-blue pill with white text; then pill
  groups of icon buttons with thin separators, every button the same width (`WeightedRow`):
  B I S | Code, then Quote Link | Spelling, all SF Symbols (`bold`, `italic`, `strikethrough`,
  …; never hand-drawn letters — the bar's B and I use the same symbols). A level applies as one undo step and the sheet stays.
- **The paperclip** (`LineformiOSTextView+ImagePicker.swift`): Add Photo (`PHPickerViewController`,
  several at once, in order, no library permission), Take Photo (`UIImagePickerController`'s
  camera; hidden without one), Add File (`UIDocumentPickerViewController`, several at once), all
  through the paste path (`insertImages(from:at:)`: PNG into `images/`, one undo step); and Add
  Scanned Text, the system's Live Text camera (`captureTextFromCamera`), which types what it reads
  at the caret; hidden where the editor can't perform it. Pickers come 0.4 s after the menu closes.
- **Table commands** (`MarkdownTableEditing.addRow` / `addColumn` in LineformCore, also the Mac's
  Format ▸ Add Row / Add Column; on iPhone no longer on the bar since 2026-12-27): + Row inserts an empty row below the caret's (below the delimiter
  from the header); + Column inserts an empty column right of the caret's and rewrites the table
  aligned, declining where Tidy declines (`\|`, backticks). Tidy is the old Reformat Table renamed.
  In Write a table's pipes and its delimiter row are drawn in the marker ink
  (`MarkdownTokenKind.tableSyntax`, line-local: only lines that start with `|`).
- **Accessibility.** VoiceOver hears each command ("Format", "Attach", "Edit Table", "Tidy Table");
  Voice Control also takes the word on the key. Text stops at xxxLarge with the Large Content
  Viewer beyond. Aa carries the selected trait while its panel is up.

- **When it shows.** `SelectionController.settleDelay` (0.35 s) after a non-empty selection stops
  changing. It needs an editable editor in a window, no marked text, and no AI request or review
  in progress. The app's own selections (`selectProgrammatically`: Search, Check Document Now, a
  position restore, the AI's collapse) never raise a selection's row. It hides on a switch to Read.
- **The caret's row** (2026-11-24, owner decision). While the editor is first responder and the
  SOFTWARE keyboard is up (`keyboard.overlap ≥ minimumSoftwareKeyboardOverlap`, 150 pt; a hardware
  keyboard leaves at most the shortcuts bar), the row also shows for a caret, with no settle wait,
  and goes with the keyboard (keyboard frame notifications, and `textViewDidBeginEditing` /
  `textViewDidEndEditing`). A collapsing selection turns into the caret's row at once (without the
  software keyboard it hides at once, as before); a new selection keeps the caret's row up until it
  settles, then its own buttons replace it. Its published values change on the next main-actor turn
  (`scheduleCaretRefresh`), never inside an edit, an undo or a resign. While an input method
  composes, the caret's row is left exactly as it is (no item, phase or anchor change, even when the
  candidate bar changes the keyboard's height), and its buttons do nothing until the composition
  ends. Not in Read, and not under the AI sheet (no row of either kind while the sheet is up). A
  selection's row goes when the keyboard goes down or the editor stops being first responder, and
  the ⋯ button's lift above the row (`selectionRowClearance`) applies only while the keyboard is
  up. The bar adds the home indicator's band only with a hardware keyboard, never under the
  software one (it jumped 34 pt mid swipe-down). The bar doesn't scroll: its items are spaced
  evenly across the capsule. (`rowGeneration` is still counted, but only a test reads it.)
- **A caret's commands** (one undo step each, through `applyMarkdownEdit`): B, I, S and Code act
  on the word at the caret (`wordRange(at:in:)`) and keep the caret in it, so a second tap removes
  the markers; outside a word they are the Mac's paired markers, caret between. List and Quote
  prefix or un-prefix the caret's whole line; a heading level applies to it; Link is the Mac's
  `[](https://example.com)` with the address selected; Table and the paperclip insert at the caret.
  Ask opens the AI sheet for the whole document (`askAIForWholeDocument`, `WholeDocumentAIPolicy`)
  and shows only when the document has text. Spelling (in the panel) is Check Document Now: the
  first misspelling after the selection is selected; with none, "No spelling mistakes found."
- **One button, one undo step.** Each formatting button calls the editor's own command, which goes
  through `applyRuleEdit`. The row then adopts the resulting selection instead of hiding.
- **Placement.** The row is on the keyboard (above). The comment field is placed above the
  keyboard, or above the home indicator when it is down: bottom padding
  = `max(0, keyboard overlap − safe-area bottom) + 12` (`SelectionRowPlacement`), from the keyboard
  frame notifications (which include the bar while it shows). The overlap lives in its own `SelectionKeyboardTracker`, observed only by
  the bottom chrome: publishing it from the controller re-rendered the screen in the middle of an
  undo and broke the editor's undo grouping. The notifications come from the default center;
  hosted tests pass their own (`SelectionController(keyboardNotifications:)`) and post frames
  there, so the simulator's real keyboard (it goes down when the review overlay takes the focus)
  cannot race a frame the test posted (the caret's row depends on the keyboard, so
  `SelectionRowTests` and `AIReviewTests` always pass their own center). The editor's insets are
  never touched. While the row shows, the ⋯ and link buttons (and the Read Aloud pill) float just
  above it: the keyboard's safe area already holds the bar, and
  `DocumentScreen.selectionRowClearance` brings them to 12 pt above it instead of the usual 20 pt
  margin. Only the comment field and a running request or review take their place. The system edit
  menu is not changed: it floats at the selection, and the row sits on the keyboard.
- **The comment field.** Ask AI swaps the row for a full-width card with no drag handle: the
  title and Cancel, the note (a plain `UITextView`, where Return inserts a newline; it grows to
  120 pt, then scrolls), the Action menu (`SelectionToolbarPresentation.actionGroups`, Custom
  first and the default) and Send. Send needs a note for Custom (`canSend`) and is off while an
  input method is composing, so Return during Japanese input only confirms the candidate. Cancel
  with the button or a swipe down of 60 pt or more; the selection comes back. Send runs the shared
  `AIActionController` on the range the row was shown for (`anchorRange`).
- **Any change closes the field** (the Mac's card closes on any click): an editor text change
  (`editorTextDidChange`, from `textViewDidChange`), a selection change, or an outside replacement
  (`editorTextWillBeReplaced`: a live reload, Open, Save As, Convert). It hides with nothing sent
  and no selection put back. Backstops: the field snapshots the text when it opens, and a
  selection's Send is refused (the field closed) if the text differs; a whole-document Send runs
  `WholeDocumentAIPolicy` again (above the confirmed count it asks again, the field kept; past the
  limit it refuses on the message card).

## AI actions and the review

> **2026-11-26 — the AI split** (owner; mockup `popover-and-split.html`). The system sheet is gone:
> `AISplit` (in `AI/AISheet.swift`) draws the page as a rounded top card (scaled 8 % down and
> moved 14 pt towards the sheet state, never resized or clipped) over a black seam (fallback
> saved: #D9DADD light, #141414 dark, `AISplitMetrics.fallbackSeam*`), and `AISheetView` in a card
> under it. Rests: closed, split (the page keeps 52 %) and sheet (58 pt from the top); the grabber
> drags between them with rubber-banding, and a drag to close while `locksDismissal` holds goes back
> to the split. Opening puts the editor's keyboard away and closing gives it back if it had it.
> While the writer types to the AI (keyboard up, editor not first responder) the quick actions go,
> the field grows to 64 pt and the card sits on the keyboard (`AISplitMetrics.typing`), 14 pt on
> each side of the field. The liquid melt (`SplitMelt`, a blurred, alpha-thresholded Canvas) draws
> only during the move. `selection.aiCardTopInWindow` follows the card, so the review overlay keeps
> the current change above it. Every rule below about the sheet holds for the card.

> **2026-11-24:** `AIReviewCardsView` is gone. Progress, messages, Find's count and the decisions
> (Accept / Reject / Try Again, versions, blanks) live in the AI sheet; the review overlay below is
> unchanged and keeps the current change above the sheet (`aiCardTopInWindow`).
>
> **Review 4:** the decisions are never out of reach. Another Word opens the sheet before it runs;
> the sheet cannot be swiped away while a request runs or a suggestion waits
> (`AISheetView.locksDismissal`, `interactiveDismissDisabled`); a request or review that starts
> without it brings it back; and if it goes by any other path while a review is up, the review
> ends as the sheet's End does (`SelectionController.sheetDidClose`). The sheet draws on its own
> surface, #FDFDFD on a light theme and #262626 on a dark one (the prompt-words mockup's
> `--chrome`), with the page colour kept for the AI's bubble; every ink is AA on both
> (`AISheetView.Inks`).

`LineformiOS/AI/` (`LineformiOSTextView+AI.swift`, `AIReviewOverlay.swift`, `AIReviewCardsView.swift`),
wired by `SelectionController`. The controller is the shared `AIActionController`, made on first
use (nothing at launch); `SelectionController.wireAI` gives it the editor and History, and History
is ONE assignment, `aiHistory`: the document's `PhoneHistoryController`, set by `DocumentScreen`.

- **The surface.** `applyAIEdits` is ONE undo group on the editor's undo manager, each edit through
  `applyRuleEdit` (a localized `textStorage.replaceCharacters` with its registration, then the
  delegate's `textViewDidChange`, so the binding and autosave hear it), named
  `AIActionController.acceptOneActionName`. Never a whole-text replacement; an edit that splits a
  composed character or touches a line ending / BOM is skipped. `collapseSelectionForAI` sets the
  caret as the app's own selection.
- **Read-only review.** `refusesEditForAI` blocks every path while `isAIReviewActive`: the
  delegate's `shouldChangeTextIn` (typing, Return, dictation), `insertText` / `deleteBackward` /
  `setMarkedText` / `replace(_:withText:)` / `cut` / `paste` overrides, image paste and drop,
  `applyRuleEdit` (formatting, Read's checkbox and Reconnect via `applyReadEdit`, Search's Replace
  and Replace All). A refusal says the review's status again ("1 change suggested") through
  `SelectionController.editRefusedDuringReview`. `isAIReviewActive` and Mark's ranges follow the
  controller's state in `SelectionController.aiStateChanged`, which runs in `willSet`, before the
  controller's `didSet` collapse.
- **Leaving a review.** Every path collapses to `caretEnd` (the controller's `didSet`). A switch to
  Read ends a review (keeping what was accepted) and drops a request or marks
  (`displayModeDidChange`); an outside text replacement abandons (`editorTextWillBeReplaced`),
  applying and recording nothing. Read allows no AI: the row's Ask AI and Another Word are absent.
- **The overlay.** `AIReviewOverlayTextView`, a TextKit 1 `UITextView`, not editable or selectable,
  with its own EMPTY undo manager, laid over the editor (an overlay on `MarkdownEditor`: Write, or
  Preview's top pane; below the chrome) with the editor's text container inset, content inset,
  padding and page colour. Its storage is its own, so the strike, receded ink and the insertions'
  thin purple underline (`ChangeMarkPalette.aiUnderline`, change marks: no tint any more, so no
  re-inking) are ordinary attributes there (the document's storage never sees them). It takes
  the editor's scroll position BY CHARACTER on make and hands it back on dismantle (the Mac's
  `topAnchor`); it scrolls on its own meanwhile. It takes the keyboard focus (the software keyboard
  goes down) and gives it back if the editor had it. Hardware `UIKeyCommand`s: Return accepts, Esc
  rejects, ← / → move. A typed hardware key is refused. A tap on a pending change selects it.
  VoiceOver: "Suggested changes", value = the composition, custom actions Accept / Reject Change,
  Accept All, Next / Previous Change (2+ pending), End Review.
- **A decision restyles only what changed.** With the same profile, `present` replaces the one
  span where the new composition's string differs from the one on screen and restyles (base,
  tokens, strike and tint) only the whole lines touched by that span and by every change whose
  look changed (accepted, rejected, made current or no longer current). Everything else keeps its
  attributes, moved with its text, so the layout before the span stays valid. A whole present
  (first show, a new profile) is unchanged. Restyling the whole composition cost about 680 ms per
  accept on 1 MB, most of it `revealCurrentChange` laying the restyled overlay out again;
  incrementally it is about 3 ms, attribute for attribute the same drawing.
- **Cards** (`AIReviewCardsView`), at the bottom above the keyboard or home indicator, placed by
  `SelectionBottomChrome` from the keyboard tracker; the ⋯ button steps aside only while
  a request is running or a review is up (`SelectionController.showsBottomButtons`). A message or
  Mark's card sits above them (`DocumentScreen.bottomChromeClearance`), so both stay reachable. Running (spinner, progress text, Stop), message (✕, gone after 8 s), Mark (count, Done),
  review (`AIReviewCardPresentation.title`, Try Again, Reject, Accept, Next and Accept All for 2+
  pending, Done = end). No Esc / Return hints. The card's top is measured
  (`AIReviewCardTopKey`) so the overlay reveals the current change above it.
- **Mark's wash.** TextKit 1 on UIKit has no temporary attributes, so the wash is a `CAShapeLayer`
  filled with `HistoryPalette.markWash` (resolved for the view's traits), the editor's LOWEST
  sublayer (behind the text), from the layout manager's enclosing rects, redrawn in
  `layoutSubviews` like the spelling underlines. A real edit dismisses the marks.
- **The app's own selections.** `selectProgrammatically` (Search and Check Document Now — the row's Check Spelling, which keeps the row because it runs as the row's own command — via
  `LiveEditorCommands.selectRange`, `setDocumentText`'s restore, the AI collapse) marks the
  selection as the app's; `SelectionController.editorSelectionDidChange` never raises the row for
  it (`isSelectionProgrammatic`), and forgets it at the writer's next selection. The writer's own
  next touch on that selection (`hitTest` → `writerTouched(at:)`, within 22 pt of its rects) or a
  key (`pressesBegan`) also makes it theirs, and the row can rise for it.
- **Focus back after a review.** On dismantle the editor takes the focus again, which would scroll
  it to the caret (at the change's end); the handed-back position is held instead
  (`AIReviewOverlay.offsetHoldDelays`), unless the writer scrolls.

### Ask AI for the whole document

The word menu's Connect Your AI ▸ Ask AI… (the Mac's Edit ▸ Ask AI… with nothing selected), shown
while connected. The row closes the menu, then (on the next turn of the main actor) runs
`SelectionController.askAIForWholeDocument`, so a confirmation never comes up over the menu. The shared `WholeDocumentAIPolicy` decides
first, on the prose that would be sent:

- up to 1,500 words, the comment field opens for the whole document;
- above that, a `UIAlertController` (`WholeDocumentConfirmationAlert`) asks "Send the whole
  document (N words) to …?", with Send and Cancel; Cancel is the `preferredAction`, as on the Mac.
  The pending count clears however the alert goes away (its `viewDidDisappear`);
- past `AILimits`, the refusal ("Select a part of the document — about 4,000 words at most.")
  shows on the message card. Nothing opens or is sent, and the Keychain is not read.

The row shows only for a document with text (`DocumentSection.hasText`). The field's range is the
whole text (`anchorRange`, `isWholeDocument`), nothing is highlighted, the card's quiet subtitle
says "Whole document" (`SelectionToolbarPresentation.wholeDocumentSubtitle`, as on the Mac), and
Cancel puts the caret back. Send runs `AIActionController.runWholeDocument`, which checks the
policy again before `resolvedConnection()`. The review is the same overlay and cards. Tests:
`WholeDocumentAITests`. Details for both apps: `editor-behavior.md`, "Whole-document AI".

## Change marks

The marks that say what changed (change-marks spec, `docs/superpowers/specs/2026-11-27-change-marks-design.md`):
orange for text a reload changed while the file was open, the lighter ink for text accepted from
an AI suggestion, the amber dot on a card for a file changed since it was last opened here, and
the key in Markdown Basics. None of it is ever in the text, the file or undo.

**The model.** `DocumentChangeMarks` (`LineformiOS/PhoneChangeMarks.swift`), owned by
`OpenDocument.changeMarks`: `changed` (orange) and `ai` (`AIAuthorshipMarks`), as ranges in the
text of UTF-16 length `textLength`. Drawing asks `marks(forTextLength:)`, which answers nothing for
any other length. The app's records (`ChangeMarkRecords`: last-seen, synced fingerprints, the dot
scanner) are `PhoneChangeMarks.shared`, a `LazyChangeMarkRecords` made on FIRST USE (an open, a
write, Files on screen), never at launch, under History's home (`NSHomeDirectory()` Application
Support). The iCloud key-value store only in Release and never under XCTest; Debug and tests keep
the fingerprints in memory. Tests inject `LazyChangeMarkRecords(records)` built on
`InMemoryKeyValueSync` and `LastSeenStore(fileURL: nil)`; nil records nothing.

**Reload.** `applyExternalChange` applies the text first (never held), then `markChanges(from:to:)`
clears the marks and diffs old against new OFF the main thread (`ChangedRanges.marks`, earlier
orange carried, AI ink carried with `ChangedRanges.carry`). The result lands only if
`syncGeneration`, `documentGeneration` and the text (exact UTF-16) are still the ones it was
started for; a newer reload cancels it (`changeMarksTask`). A change of only line endings or a BOM
draws nothing. A read our own save overtook is dropped before it decides, so it marks nothing.
`reconcileWithDisk` goes through the same path. One VoiceOver announcement after marks land,
"Updated, N changes" (plural catalog entry, `OpenDocument.updatedAnnouncement`), never the editor's
value.

**Records.** `noteSeen` on open, after each applied reload, and in `closeCurrentDocument` (the
outgoing text, before it goes; `flushNow` follows). `coordinatedWrite` encodes once and calls
`noteWrite` with exactly those bytes after `.written` (every save branch and `saveNewNoteBeside`);
a failed write records nothing. `adoptSaveAs` records the staged bytes at the destination. Add to
Lineform Note's file path (`PhoneNoteText.append(records:)`) records the bytes it wrote; New
Lineform Note, Read checkboxes, Reconnect and Convert all reach disk through the editor and save.
`flushForBackground` flushes the records (only if something made them). In-app renames and moves
carry the last-seen record (`FilesStore.lastSeenFollows`, `OpenDocument.userRenamed` / `followMove`
/ the first-line rename).

**Swap.** `closeCurrentDocument` (another file, New Document) cancels the diff and clears both
marks. Going to the background is not a swap. A file deleted while open keeps its marks until the
next swap.

**Write** (`LineformiOSTextView+ChangeMarks.swift`). `MarkdownEditor` hands the editor the
document's marks (`changeMarks`, weak, in `State`); the marks call back `changeMarksDidChange`.
- Typing: a `didProcessEditing` observer (the hook History uses) passes each `.editedCharacters`
  edit (pre-edit range, replacement length) to `DocumentChangeMarks.applyEdit`: typed text is never
  orange, typing inside a run splits it, an edit in an AI word drops that word, so undoing an accept
  removes its ink. `setDocumentText` (`isReplacingWholeText`) is never an edit. An edit no editor
  reported (`OpenDocument.edit` with a length the marks do not know) clears them.
- Orange: its own `HighlighterSelectionView` (`changeMarksView`), the highlighter's stroke shape
  (`HighlighterSelection.path`) in `ChangeMarkPalette.orangeFill` (Increase Contrast as the blue),
  from TextKit 1 line fragments over the visible lines only (`TextMarks.ranges(intersecting:)` on
  the visible character range), redrawn in `layoutSubviews` when asked or when the visible origin
  moved. Under the text, above the Reading Ruler and History's wash, and under the blue selection
  (the selection's placement counts the orange view as below it). Hidden while History mode or an
  AI review is up (`isShowingHistoryMode`, `isAIReviewActive` ask for a redraw as they change).
- AI ink: `noteAIAuthored` (the `AIEditorSurface` call after an accept's edits all landed) adds the
  ranges; `applyAIInk(in:)` lays `.foregroundColor` = `ChangeMarkPalette.aiText` over the AI marks
  inside the scope, right after every token-styling pass (`refreshHighlighting`, the typing-delay
  and scroll passes), so the next pass over a dropped word puts its token ink back.

**Read and Preview** (`LineformiOS/Read/ReadChangeMarksView.swift`). `DocumentScreen` hands
`ReadViewRepresentable` a `ReadChangeMarks` with the text (`showsChanged` false during History mode
or an AI review). `LineformReadView` maps them only for the render of that same text
(`renderedText == desiredText`, length checked): `ReadSourceMarkMapper` walks `.sourceSpan` once per
render, maps each piece exactly when the rendered run reads the same, otherwise finds the marked
text in the run near its offset, otherwise scales the offsets into the run (approximate inside
stripped markup or redrawn blocks, as the scroll restore is). Orange is a `HighlighterSelectionView`
just above the table rules (the lowest views), redrawn over the visible lines in `layoutSubviews`;
AI ink is a `.foregroundColor` on the mapped runs of the Read view's own storage. Ink to take away
re-renders the same text. A render still to come (Preview's text delay) keeps what is on screen
until it replaces it.

**Dots** (`FilesStore.unreadStates`, `DocumentCardTitle` in `FolderView.swift`). Worked out OFF the
main thread with `UnreadScanner.state(for:isOpen:)` (stat first; hash only when size or date
moved; cached) after each scan and for search results (`refreshUnread(for:)` from the search's card
list), only while Files or a search is visible; merged into the cache; re-checked on
`SaveFingerprintStore.didChangeNotification`. Nothing at launch. Every `DocumentCard` (folder pages,
Recent) and `SearchResultCardView` shows the 8 pt amber dot (`ChangeMarkPalette.dot(on: palette.card)`,
`@ScaledMetric` so it grows with the title) before the title, "Edited by Sam" after the meta line
when the sync service names who, and VoiceOver hears "Changed since you last opened it" (and the
name) in the card's value. The open document never gets one.

**Review overlay.** Insertions: `.underlineStyle` single + `.underlineColor` =
`ChangeMarkPalette.aiUnderline`, the same on every pending change; removals stay struck in the
receded ink. Accepts are unchanged (one `applyAIEdits` group through `applyRuleEdit`).

**Squiggle.** `spellingUnderlineColor` is `UIColor.systemRed` for the page's light or dark.

**Key.** `BasicsSection`'s last group, `marksGroupID` ("marks"), titled with the package section's
title ("What the marks mean"), six rows in `ChangeMarkSample` order. Each row
(`BasicsMarkRow`) is its own soft card (the mockup's `.mrow`): the sample drawn with the real mark
(orange fill, the dot, AI ink, struck + purple underline, the blue highlighter fill, a dotted
`systemRed` underline) over the explanation; both wrap. One VoiceOver element reading
`Row.accessibilityLabel()`; no copy button. Tests: `PhoneChangeMarksTests`,
`OutlineBasicsTests.testBasicsMarksGroupIsLastWithSixRows`.

## Check for Updates

The word menu's About Lineform ▸ **Check for Updates…** is the Mac's Lineform ▸ Check for Updates… on iPhone
(`PhoneUpdateCommand`, `LineformiOS/Integration/PhoneUpdateCheck.swift`). An App Store app cannot
update itself, so it only says whether a newer version is on the App Store and offers its page.

- **Only on a tap.** Nothing calls it at launch or on a timer. A tap while a check runs, or while its
  alert is up, is ignored (`isChecking`, reset on every path); the row shows a spinner meanwhile.
- **The iPhone's listing.** The package's `AppStoreUpdateChecker` asks the catalog of the platform it
  runs on (`AppStorePlatform.current`): the Mac `entity=macSoftware` (unchanged), the iPhone
  `entity=software`. The one listing serves both, but the lookup answers per platform, and the
  iPhone reads only an entry whose `kind` is "software". Checked by hand on 2026-11-23, before any
  iPhone build was on the store: every lookup form, `entity=software` included, answered with the
  Mac's `mac-software` entry. Read as the iPhone's, that would offer a Mac-only version and open the
  Mac page, so it is "couldn't check" instead. Every other rule is the Mac's (`app-integration.md`
  ▸ Check for Updates): the fixed bundle id, the privacy shape, hostile-input validation, only a
  strictly newer version offered, a failure never "up to date". Tests run over `StubURLProtocol`.
- **The alert** (`UIAlertController`, presented over the top controller): the
  package's `AppUpdatePresentation`, so the Mac's text and translations. For an update, Open App
  Store (the preferred action) and Not Now in Cancel's role; otherwise one OK. The App Store page
  opens (`UIApplication.open`) only on Open App Store. No iPhone wording names a Mac.
- **Always answers, never sticks.** `presentAlert` always returns (`PhoneUpdateAlertOutcome`). With
  no presenter, or one busy presenting or dismissing (a sheet mid-animation), it asks again
  a few times, 150 ms apart. When the alert still cannot come up — or UIKit refuses it, which a
  watchdog notices — `run()` shows the result's title as the screen's quiet notice instead
  (`PhoneUpdateCommand.notice`, cleared after the notice duration). An alert taken down without a
  button (its presenter dismissed) ends the wait as Not Now, through
  `PhoneUpdateAlertController`'s `viewDidDisappear` or the watchdog; both wait a short grace first
  so a button chosen as the alert left still wins. So `isChecking` can never stay true.

## Announcements

The Mac's in-app announcements (`app-integration.md` ▸ In-app announcements) on iPhone:
`PhoneAnnouncementStore` is the Mac's `AnnouncementStore` without AppKit, on the package's
`AnnouncementFeed` and `AnnouncementFetcher`, under the Mac's keys (per device).

- **The rules are the Mac's.** The Lineform announcements switch gates the REQUEST
  (`checkIfNeeded(isEnabled:)` returns before the fetcher is touched); one check a day, stamped
  before fetching; the last good feed cached and restored in `init` (not while the switch is off);
  nil (learned nothing) leaves the card and the cache, [] retracts both; dismissed ids kept forever;
  a link opens and dismisses. Turning the switch off takes the card away at once
  (`follow(_:)`, a subscription to `AppSettings`, made when the screen appears; it applies the
  switch's current value too).
- **When it checks.** `LineformiOSApp` starts a check when the scene becomes active (launch
  included), throttled to once a day by the store. Never in the test host:
  `PhoneAnnouncementStore.checksOnSceneChange(to:isRunningUnderTests:)` is consulted at that call
  site, never inside `checkIfNeeded`, whose tests drive it with a spy fetcher.
- **The sheet** (`PhoneAnnouncementSheet`, in `PhoneAnnouncementCard.swift`): a small one-time
  sheet as tall as its content, on the plain sheet surface (`StylingSheet.surface(for:)`, never the
  word menu's wash; §20, §23) with no icon: the title, the body, the action as the full-width blue pill, and a quiet "Not now" under it. When the
  action opens the Lineform Guide, a footnote says "You can find the guide anytime in About
  Lineform." Not now, a swipe down and the action all dismiss that announcement for good (the
  sheet's `onDisappear` calls the store's idempotent `dismiss`). Title, body and action label are
  remote input and render as verbatim `Text`, never Markdown; the store lets only an https link
  through. It comes up only when the page is idle (`DocumentScreen.canPresentAnnouncement`): never
  over first run, the word menu, the Styling sheet, History mode, the selection row or comment
  field, an AI request or review, a notice, a download, or the keyboard; until then it waits, and
  shows at the next idle moment. VoiceOver: "Announcement: %@" for the content, the title a
  header. The floating card it replaced did not fit the iPhone's look.
- **Platform targeting.** A feed entry may carry `platforms` (`["mac"]`, `["ios"]`, both). The
  iPhone shows only entries without the field or naming "ios"; the Mac only those without it or
  naming "mac" (`Announcement.appliesTo(appVersion:platform:)`, `.current` by default). An entry
  WITHOUT `platforms` reaches both apps, so its text must be platform-neutral (never "your Mac",
  never "iPhone"). Older Mac builds ignore the key and show every entry, as before (so an "ios"-only entry still
  reaches them).

## Review prompt

The Mac's App Store review policy (`app-integration.md` ▸ App Store review prompt) on iPhone:
`PhoneReviewPromptStore` (`LineformiOS/Integration/PhoneReviewPrompt.swift`), under the Mac's keys.

- **Use is a write that reached disk.** `OpenDocument.onConfirmedWrite` fires after each coordinated
  write that succeeded (a new file, a save, a first-line rename's write); a save with nothing to
  write or a failed one does not count. Launches, reading and browsing never count.
- **Eligible** after four sessions with such a write, spanning at least seven days, plus a write in
  this session; asked at most once per marketing version, claimed just before
  `AppStore.requestReview(in:)` (the foreground `UIWindowScene`). StoreKit decides whether the
  sheet shows. No custom pre-prompt.
- **When.** Each write restarts a 4 s quiet period (`.task(id: activityRevision)`); returning to
  the foreground schedules again for an eligible store (never counted as use). The request goes
  only while the scene is active, nothing is presented over the page, and nothing of Lineform's is
  in the way: the Menu or Styling sheet, a picker, first run, History, the selection row or comment
  field, an AI card, an announcement, a notice or the open-failure alert, a download, an update
  check.
- **The test host.** The app's store is inert under XCTest (`recordsEngagement` false), so test runs
  that write documents never add up to a request. `LINEFORM_FORCE_REVIEW_PROMPT=1` is the Mac's
  Debug-only seam.

## App Intents

Shortcuts, Spotlight and Siri: the Mac's **New Lineform Note** (a `text` parameter) and **Open in
Lineform** (an `IntentFile`), with the same type names, titles, parameters and phrases
(`LineformiOS/Integration/PhoneAppIntents.swift`). The phrases come from the Mac's
`Lineform/AppShortcuts.xcstrings`, in the iPhone's Resources by reference; the intent strings are
in the iPhone catalog with the Mac's translations.

- **Through `OpenDocument`.** `PhoneIntentRouter` hands each intent to the screen's document. New
  Note is New Document (the current document is saved first; a failed save keeps it and shows its
  notice), then the text goes in with `edit`, so it autosaves like typing, named from its first
  line. Nothing is staged, unlike the Mac. Open is `OpenDocument.open`: an unreadable file shows
  the screen's "That file couldn't be opened in Lineform." alert, and the intent throws it too.
- **`perform()` reports what happened.** It returns only once the request has actually run — on
  a cold launch it waits (a continuation) until the screen attaches its document and the request
  runs — and throws `LineformShortcutError` on failure, so Shortcuts never shows a success that
  did not happen.
- **Ruling: Open in Lineform never edits a temporary copy** (2026-11-23). A file Shortcuts hands
  over is often a copy in a temporary or system-managed place; editing it would look like saving
  while the writer's real file never changed. `PhoneIntentFile` opens a file IN PLACE only from a
  save folder (iCloud Drive's Lineform folder, On My iPhone ▸ Lineform) or under a security-scoped
  grant (a file picked in Files), and never from the app's temporary folder or `Documents/Inbox`,
  grant or not. Anything else, and a file with no URL, is read at once, while the intent still
  runs, and opens through the New Note path as a new untitled document holding its text; the
  original is never written. A copy that is not UTF-8 text throws. **Still needs a hand check in
  Shortcuts on a device** (which `IntentFile` URLs real Shortcuts runs hand over, from Files and
  from a share sheet); the simulator tests cover the policy, not Shortcuts itself.
- **Ruling: New Lineform Note never drops its text** (2026-11-23). When New Document cannot put
  the current document away (its save failed, or a later open took over), the note is written
  straight into the save folder as a new file named from its first line
  (`OpenDocument.saveNewNoteBeside`, never overwriting), and the current document stays on screen.
  Only when that write fails too does the intent throw ("Lineform couldn't save the new note."), so
  Shortcuts shows the failure and its input still holds the text. Chosen over throwing at once
  because the text then reaches disk in the common case (a current document that can't be saved
  says nothing about the save folder). A queued cold-launch request follows the same path.
- **Cold launch.** The screen attaches its document after `prepare` (and the launch restore); an
  intent that arrives earlier waits and runs then, so a restore never lands over it.
- **Registration.** `AppIntents.framework` is LINKED in the iPhone target's Frameworks phase, the
  Mac's rule: without it no `Metadata.appintents` is emitted and the actions silently never
  register. `PhoneAppIntentsTests.testAppIntentsMetadataIsEmittedIntoTheApp` asserts the file is
  in the built app.
- **Notes as entities (iPhone only, 2026-11-25).** `LineformNoteEntity` is a note in iCloud's
  Lineform folder, On My iPhone or a Workspace Folder (never `Documents/Inbox`): id = root + path
  inside it (`device:Folder/Note.md`, `workspace-<uuid>:Note.md`), title = file name without
  extension, subtitle = "iCloud" / "On My iPhone" / the workspace's own name. `LineformNoteQuery` (suggestions, ids, name search) and `PhoneNoteLibrary` scan
  with Files' own `FilesStore.liveScanner`; an id that leaves its root resolves to nothing.
  **Add to Lineform Note** appends on a line of its own in the file's own line ending
  (`PhoneNoteText.appending`). It never writes behind the open document's back: the note on screen
  takes it through the editor (`applyIntentEdit`, one undo step, refused during an AI review or
  marked text) and is flushed; any other note is one coordinated read-and-write
  (`.forMerging`, `MarkdownFileCodec` both ways). While a scene is connected but its document has
  not attached, Add and Get wait for it (10 s at most). **Get Note Text** returns the on-screen
  text for the open note, else the coordinated read. **Find Notes** matches names as Search does
  and, only when asked, contents through `CrossFileSearchFileReader` (no iCloud download, 1 MB
  cap). **Open Lineform Note** is an `OpenIntent` through `PhoneIntentRouter.handle(.open)`.
  The four are iPhone-only; their phrases sit in the Mac's `AppShortcuts.xcstrings` beside the
  shared ones.
- **Spotlight.** `PhoneSpotlightIndex` indexes the entities (`IndexedEntity`): title and location
  only, never text. Debounced refresh on scene active, on `document.url` changes and on a Files
  rescan of a note root; the first refresh in a process replaces everything, later ones send only
  the diff. Inert under XCTest. A tap runs Open Lineform Note.

## Home Screen widget

`LineformWidgets` (iPhone only, `SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"`; the Mac has no widget) holds the
Recent Documents widget and Control Center's New Lineform Note. The app writes the newest documents
to `RecentDocuments.json` in the App Group (`WidgetRecents`, titles, locations and folder names
only, never contents); the widget only reads it and never links `LineformCore`.

- **Look** (owner, 2026-12-27; mockup `docs/mockups/2026-12-27-widgets/`, large option A). Every
  size: the app icon's L mark, then "Recent" in secondary gray. Small: two notes, time under the
  title. Medium: three rows, title left and time right, one line. Large: six rows, title and time,
  the note's folder below. Neutral `.separator` hairlines (the green separators were dropped), the
  system content margins, `.background` container. Text size is capped at xLarge. If the rows
  don't fit (iPhone SE, large text), `ViewThatFits` tightens the row spacing first, then shows
  one row fewer, rather than clip the last row.
- **The mark** is `LineformWidgets/Assets.xcassets/LineformMark`, a copy of the icon's
  `lineform 2.svg` kept as a vector template image. The path has both a black fill and a 10-unit
  black outline; as a template both take the foreground colour, so the mark is one solid shape in
  light, dark, tinted and clear. (Recolouring only the fill left a black edge on dark in the
  mockup.) If the icon artwork changes, copy the new SVG here too.
- **Folder name** (`WidgetRecentDocument.folder`): the parent folder's own name, or the root's
  location ("On My iPhone", "iCloud") for a note at the top, as Files names it. It is optional so
  a list written by an older build still decodes; the widget shows the location until the app
  rewrites the list (`WidgetRecentsTests`).
- **Taps**: small opens the newest note (`widgetURL`, one link only); medium and large rows are
  each a `Link` to `lineform://open?path=…`. An empty list opens a new note.
- The list is rewritten when the app becomes active or goes to the background; a widget showing paths from before a
  simulator reinstall fails to open until the app has run once (the app container moved).

## Share extension

`LineformShareiOS` puts Lineform in every app's share sheet (spec
`docs/superpowers/specs/2026-12-01-send-to-lineform-design.md` §1; the Mac twin and the shared rules
are in `app-integration.md` ▸ Share extensions).

- **Write first, then say so.** No compose sheet. `ShareNoteSaving` loads the shared text, file or
  link and `SharedNoteWriter` writes it off the main thread; only then does the "Saved to Lineform"
  box show (SF Symbol `checkmark`, `.systemMaterial`, `.headline` with Dynamic Type, centred over
  the sharing app, `modalPresentationStyle = .overFullScreen` on a clear view) for about 1 s, and the
  extension completes. The writer stays in the app they shared from; iOS does not let a share
  extension open Lineform. "Couldn't save" + reason + OK stays until OK, and takes VoiceOver focus;
  "Saved" is announced and, with VoiceOver on, waits for the announcement (5 s at most).
- **Where the note goes.** Release: iCloud's Lineform folder when the container resolves. Debug
  (no iCloud entitlement, the app's rule) and iCloud off: the app group `group.com.lineform.app`,
  `Shared Notes/`.
- **Pickup** (`PhoneSharedNotePickup`, from `LineformiOSApp`'s scene-phase hook on `.active`, never
  under XCTest): off main, notes in `Shared Notes/` move into On My iPhone › Lineform
  (`DocumentFolderResolver.deviceFolder`) under their own name or the next free one (`Notes 2.md`),
  coordinated and never overwriting; each is recorded with `ChangeMarkRecords.noteWrite`, and its
  source is deleted only after the copy is written. It only creates new files, so the open document
  is never touched, whatever it is doing. The same step drains the change-mark ledger for notes the
  extension wrote straight into iCloud (`SharedNoteMarkLedger`).
- **Ruling: a shared note never drops its text.** Nothing is shown as saved until the file is on
  disk; a note waiting in the app group is on disk too, so "Saved" is true there as well. A failed
  move leaves the note where it is for the next activation.

## Accessibility

Every iPhone screen supports Dynamic Type up to the largest accessibility size (AX5), VoiceOver,
AA contrast, Reduce Motion and Reduce Transparency.

### Contrast: `PhoneInk`

Every chrome ink that is not the theme's own body ink comes from `PhoneInk`
(`LineformiOS/Chrome/PhoneInk.swift`). It is made for one appearance, always given: a view passes
its colour scheme, a sheet the scheme it forces from `theme.usesDarkChrome`. There is no default,
because the high-contrast theme's colours are dynamic and would otherwise resolve for the wrong
appearance. Each role goes through `Theme.readableInk`: text reaches
4.5:1 and non-text marks (icons, chevrons, a control's edge) reach 3:1. A bare `.opacity(x)` or
`.secondary` on text fails AA on most themes: theme ink at 0.6 is 4.23:1 on Paper and Calm. A wash
(the search field, the comment field, the History Add circle, the Read pills) is flattened over
the page before it is measured. The chevrons, the Preview link blue, the History Add glyph and the
Read pills are measured roles too.

`PhoneInkContrastTests` measures every role on its surface with `Theme.contrastRatio`, the app's one
definition, for every built-in theme, the high-contrast theme and the Automatic Dark Mode display
themes. `testEveryRoleIsDrawn` fails when a role is no longer used in `LineformiOS/`. A new quiet
ink needs a new role, not a local opacity.

**Accent colour.** `LineformiOS/Assets.xcassets/AccentColor` (#2F6BDE light, #5B8DEF dark;
`ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor` in both iPhone configurations) gives
untinted system controls Lineform blue: alert buttons, menu checkmarks, the Font picker. Two keep
system blue on purpose: Preview's link button (`PhoneInk.Role.linkGlyph`, to match the Mac) and
the Styling sheet's sliders (`.tint(.systemBlue)` in `StylingSliderRow`).

Increase Contrast (next round, Build 1) is the Styling sheet's toggle, stored under the Mac's
`Lineform.settings.increaseContrast` key, and is forced on while the system's Increase Contrast
(`UIAccessibility.isDarkerSystemColorsEnabled`, observed by `SystemContrast`) is on. It sets the
display profile's `increasesContrast`: secondary inks and hairlines move halfway to the ink
(`Theme.increasedContrastAlpha`) and the highlighter takes its increased opacity. It is still not
mapped onto the High Contrast theme.

### Document text does not track Dynamic Type

The editor and the Read view draw the document at the reading profile's type size. They do not
follow the system text size. The reason:

- The size is the writer's explicit choice, made in the Styling sheet. Its Font Size slider
  already reaches large sizes.
- Both apps keep it the same: a document looks the same on the Mac and on the iPhone with the same
  profile.
- A profile that changed with a system setting would also re-paginate exports.

Dynamic Type scales all chrome: the Menu and Styling sheets, the cards, the notices and first run.
The Styling preset cards scale their "Aa" and title with `@ScaledMetric`, because they draw in the
preset's own face.

### Fixed-size floating chrome and touch targets

The floating controls keep their drawn size at every text size: the mode switch, ⋯, the
Preview link button, the Read view's Copy and Reconnect pills, the selection row and the comment
field's buttons. At the accessibility sizes a long press shows their label in the Large Content
Viewer (`accessibilityShowsLargeContentViewer`, or `showsLargeContentViewer` in UIKit).

Every target is at least 44 × 44 pt. Where the drawn control is smaller, padding inside the
target makes up the difference and a negative padding outside gives the room back, so nothing
moves on screen. Examples: the mode switch's 36 pt capsule sits in a 44 pt band
(`ModeSwitch.touchHeight`), the word menu's words and rows (44 pt) and its corner button (48 pt).

At the accessibility sizes, rows that would squeeze their text go vertical (a Settings switch
under its text, the Styling rows), the word list scrolls, and the preset grid drops to two
columns, then one.

### VoiceOver

- **The accessibility mirror rule.** Anything drawn as geometry and found by hit-testing also has
  a non-visual path. The editor has custom rotors: Misspelled Words over `SpellCheckPass`'s
  results (the system checker is off, so VoiceOver's own rotor would find nothing), Marked
  sentences while Mark's wash shows, and Passages in History mode. Landing on a passage selects it
  on the next turn of the run loop, quietly: VoiceOver is already reading it. History mode's
  commands are custom actions on the text view. The Read view offers its checkboxes, Copy and
  Reconnect as custom actions, named as on the Mac. The AI review cards carry their decisions as
  named actions; the History card carries its actions (next and previous passage, Done) on its
  title.
- **Limit: the Misspelled Words rotor.** It moves over the misspellings the typing pass found,
  and that pass only checks the spell-check window: the visible text plus 2,000 characters
  (`SpellCheckPass.margin`). Words further away are not in the rotor until Settings ▸ Check
  Document Now has run its whole-document pass.
- **The text view's value is its text.** It is never overridden with a summary.
- **Mode switches.** A switch speaks only the new mode's name (`ChromeAnnouncer.modeDidChange`).
  When Read replaces the editor, or the editor replaces Read, it posts `.layoutChanged`, because
  the element under the cursor may be gone; Write ↔ Preview keeps the editor, so it is an
  announcement and the cursor stays. `.screenChanged` is never used: it would send the cursor to
  the top of the screen, away from the control just used. A switch that is a side effect
  (entering History, the end of first run) posts nothing.
- **Announcements.** Transient states are spoken with an announcement, through
  `ChromeAnnouncer` for the chrome: notices, search results, a conversion in the Document section,
  a copy in Markdown Basics or Read, History closing (not when typing left History), the AI states
  and Connect Your AI's result. The selection row says once per app session that formatting is at
  the bottom of the screen.
- **Focus.** When History mode opens, VoiceOver focus moves to the History card's title once the
  card has laid out (not after a fixed delay).
- **Nothing a listener needs goes away on a timer.** While VoiceOver runs, the AI message card
  does not dismiss itself (`messageDismissDelay` is nil), a notice that goes by itself stays 15 s
  instead of 4 s (`OpenDocument.noticeDuration`), and first run's "What to expect" does not
  advance by itself; it waits for the writer, as the points do.
- **Modality.** The word menu is `.isModal`; the page under it is not reachable.

### Reduce Motion and Reduce Transparency

`EditorMotionPolicy` (`LineformiOS/Chrome/MotionPolicy.swift`) is the iPhone copy of the Mac's
policy, with the same API: under Reduce Motion every animation is off and every transition is a
plain fade. The mode switch's liquid bridge, first run and the selection row go through it. The word menu
has no motion to reduce: every move in it is instant.
Under Reduce Transparency the mode switch's fill becomes opaque, so nothing shows through its
material.

### Tests

- **`PhoneAccessibilityHost`** (`LineformiOSTests/PhoneAccessibilityHosting.swift`) hosts a view
  in a real window at a chosen content size category. It walks the accessibility elements as
  VoiceOver orders them and asserts that they sit inside the window, that every interactive
  element has a label and a 44 × 44 pt target (an allowlist names exceptions, each with a reason),
  and that no reachable label is truncated. There is no snapshot library: these are layout
  assertions on the live hierarchy. SwiftUI only builds that tree while accessibility is on, and
  it is off on a fresh simulator. So the test bundle's principal class
  (`LineformiOSTestsPrincipal`, `INFOPLIST_KEY_NSPrincipalClass`) turns application
  accessibility and automation on for the test process before the first test
  (`TestProcessAccessibility`, through `libAccessibility`'s `_AXS…` functions) and restores both
  after the last. Test code only; the app never calls it. Every test that finds a SwiftUI control
  by its label depends on it, not only the accessibility suites.
- **German (2026-11-26).** The everyday `LineformiOS.xctestplan` runs in English only. The
  release-only `LineformiOSRelease.xctestplan` runs the UI audit (and the two performance suites)
  in German, the longest of the six languages. That is where clipped text shows up, and if German fits,
  the others fit. Before this change, the whole unit suite ran a second time in German, which doubled
  the run for language-independent tests. `skipUnlessEnglishInterface()` stays for a test that
  pins English copy.
- **`PhoneCatalogCompletenessTests`** reads the committed iPhone and package catalogs. Every
  translatable key has all six languages, every unit is `translated` (never `new`, `needs_review`
  or `stale`), no value is empty, and every value's format specifiers match the English.
- **The UI audit, `LineformiOSUITests`.** `PhoneAccessibilityAuditUITests` launches the app and
  runs `performAccessibilityAudit()` on Write, Read, each Menu section, the Styling sheet and
  first run, at the default text size and at AX5, in both test plan configurations. It is a local
  gate: CI builds it (`build-for-testing`) but never runs it. It launches the app with In-app
  notifications off, so a test run never requests the live announcement feed. Every ignored issue matches one rule
  in `AuditExceptions`, with its reason:
  - the document text views' Dynamic Type (above) and the preset cards' `@ScaledMetric` text;
  - the section bar's one-line titles, and a title scrolled partly off the sheet;
  - a file row's name, which keeps its extension;
  - issues the audit cannot name while a sheet is up (the page under it, out of VoiceOver's
    reach);
  - a contrast failure that the screenshot's own pixels measure at 4.5:1 or more, or an element
    mostly off screen;
  - "may clip at larger sizes" on rows the AX5 screenshots show wrapping in full (a short list,
    English and German), on Outline rows (their line limit is deliberate) and on first run's
    points (they grow in a ScrollView).

  The audit is not fully repeatable: the same row can be flagged in one run and not the next. Do
  not add a rule without a reason a reviewer can check, and never add "Sort folders by", which
  really truncates at AX5.

  ```sh
  xcodebuild test -project Lineform.xcodeproj -scheme LineformiOS \
    -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5' \
    -only-testing:LineformiOSUITests
  ```

## Strings

iPhone strings live in `LineformiOS/Localizable.xcstrings`, in all six languages. Where the Mac
catalog already translates the same English text, the iPhone entry reuses that translation.
`LocalizationSourceSweepTests` scans `LineformiOS/` against this catalog, the same way it scans
`Lineform/` against the Mac catalog.

`PhoneCatalogCompletenessTests` gates both catalogs the iPhone uses (its own and the package's): six
languages, every unit `translated`. Accessibility strings (labels, hints, actions, rotor names,
announcements) are app chrome and are localized like any other. A translation written for the
iPhone rather than reused from the Mac is listed for the owner in
`docs/notes/translations-to-review.md`.

## Testing on the owner's iPhone

When a problem only shows while something moves (a jump, a flash, a position that drifts),
check it on the owner's own iPhone, not just in the simulator. The phone is paired with the Mac
over Wi‑Fi; no cable is needed. `LineformiOSUITests/PhoneTransitionCaptureUITests` drives the app
on the phone and takes screenshots back to back (about 12 a second) through the transitions the
owner checks by eye: the word menu opening with the keyboard up, Files, ← back to the words, and
Write ↔ Read in the middle of a long note, three rounds each. It asserts nothing; the screenshots
come back in the result bundle and are measured frame by frame on the Mac. It runs only on a
device, and only when asked:

```sh
xcodebuild build-for-testing -project Lineform.xcodeproj -scheme LineformiOS \
  -testPlan LineformiOSRelease -destination 'id=<device id>' -derivedDataPath /tmp/lfdev \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=TV4QZT7A7X CODE_SIGN_STYLE=Automatic
TEST_RUNNER_LINEFORM_DEVICE_CAPTURE=1 xcodebuild test-without-building \
  -project Lineform.xcodeproj -scheme LineformiOS -testPlan LineformiOSRelease \
  -destination 'id=<device id>' -derivedDataPath /tmp/lfdev \
  -only-testing:LineformiOSUITests/PhoneTransitionCaptureUITests \
  -resultBundlePath /tmp/capture.xcresult \
  -default-test-execution-time-allowance 900 -maximum-test-execution-time-allowance 900
xcrun xcresulttool export attachments --path /tmp/capture.xcresult --output-path /tmp/capture
```

`xcrun devicectl list devices` gives the device id. Ask the owner before each run (about two
minutes; the phone must stay unlocked). The run installs a Debug copy over the TestFlight app
(same bundle id, no iCloud): the owner reinstalls from TestFlight afterwards. The test makes one
note, "Device check", in On My iPhone and reuses it on later runs. The ← and the page strip are
tapped by their place on screen: hidden Esc buttons share the labels "Back" and "Close menu".
