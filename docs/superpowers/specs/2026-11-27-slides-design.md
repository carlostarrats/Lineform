# Slides — Design

Status: design, approved in conversation 2026-11-27, not yet planned or built.
Source of truth: `docs/research/2026-11-27-decisions-record.md`, item 13 (triage item 55).
Approved mockup: `Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html`, the Slides tab
(Mac full screen, iPhone sideways, Mac overview). Carlos's exact words:
`docs/research/2026-11-27-carlos-messages.md`.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a choice made
while writing this spec that the owner has not confirmed; the builder may revisit those. The
answers to the earlier open questions are under "Decided".

---

## 1. Problem

A note is often a talk: a few sections separated by dividers. Today the writer has to copy it into
Keynote to show it. Lineform already draws the note well in Read. It has no way to show one
section at a time, big, with nothing else on screen.

Goals:
- Each `---` line starts a slide. Present them full screen on the Mac and on the iPhone.
- Slides look like Read: the writer's theme and font, bigger, drawn by the Read renderer.
- Nothing is added to the file. A deck is just a note.

Non-goals:
- No slide layouts, themes of their own, transitions, builds, speaker notes or timers.
- No export to Keynote, PowerPoint or PDF slides.
- No editing while presenting.

## 2. Where slides start: the split

One pure function in the package, `MarkdownSlides.split(_:)`, is the only definition of a slide.
Both apps call it.

- It reads the text through `markdownSourceLines(in:)` (CRLF and BOM safe, ranges in the
  original text) and groups it with `markdownBlocks(in:lineRanges:)`, the blocks Read draws.
- **A slide break is a `.horizontalRule` block whose line is made of `-`** (`---`, `----`,
  `- - -`). So a break is exactly a line Read draws as a divider:
  - `---` inside a ``` or ~~~ fence is not a break. The block grouping consumes fences whole with
    `MermaidFence.openingMarker` / `isClosingFence` (same character, closing run at least as
    long), never a toggle on "starts with ```". An unclosed fence runs to the end, with no
    breaks after it.
  - `---` inside a `$$` or `\[` math block or a mermaid block is not a break, for the same reason.
  - `---` directly under a paragraph line is a setext underline (`MarkdownHorizontalRule.isRule`),
    not a rule, so not a break. Read draws no divider there either.
  - **Only `---` starts a slide.** `***` and `___` stay dividers inside a slide.
- **Front matter is not a slide.** The leading `---` … `---` block is skipped using the one
  front-matter definition Read uses. Today that lives in
  `MarkdownWritingToolsProtection.frontMatterRange` (private; BOM and CRLF aware). Item 4 (front
  matter as a header) makes Read recognise it; the split must use that same definition, made
  public once, never a second copy.
- The front-matter header (item 4: "Nov 20, 2026 · Carlos") shows at the top of slide 1, as Read
  draws it. The mockup's first slide shows exactly this.
- Each slide is the source between two breaks. It keeps its range in the original text, both
  ends taken from `lineRanges` (the CRLF rule for recorded source ranges).
- The break line itself is not drawn.
- A slide with nothing but whitespace (two `---` in a row, a `---` at the end) is dropped
  **[Claude's call]**.
- **Present is offered only when the note has at least one `---` break**, so there are always
  two or more slides. A note with no `---` is not offered. If a break leaves only one non-empty
  slide (a `---` at the very end), it is not offered either.

## 3. How a slide looks (both apps)

- The theme and font from the current reading profile, bigger. The size step is a design value
  set in the build and checked in the owner's review, not pinned in tests.
- Drawn by `MarkdownPreviewRenderer`, the Read renderer, with the same providers and the same
  document folder Read passes. So tables, code, images, math and diagrams look as they do in
  Read. Remote images stay placeholders.
- Nothing else on screen: no toolbar, sidebar, mode switch or status line.
- **Content is vertically centred.** Carlos considered raising it and chose centred as the
  simplest.
- **A long slide scrolls** rather than shrinks. When a slide is taller than the screen it starts
  at its top and scrolls; it is centred only when it fits.
- Slides are read-only. No copy pills, no Reconnect, and checkbox taps do nothing
  **[Claude's call]**. Presenting never edits or saves the document.
- Each slide is rendered on its own when it is shown, plus its neighbours, so a long deck costs
  one slide at a time, not the whole note (the Mac Read speed lesson, item 7) **[Claude's call]**.

## 4. Behaviour on Mac

- **View ▸ Present (⌥⌘P).** A new item in the View menu (`AppCommands`, `CommandGroup(after:
  .toolbar)`), with an SF Symbol like every main-menu row (`MainMenuIconDecorator`). It is
  disabled when the key window's note has fewer than two slides, like View ▸ History
  (`.disabled(!historyMenuState.hasHistory)`) **[Claude's call: disabled, not hidden, the Mac
  menu convention]**. ⌥⌘P is free in the app's menus today; the builder re-checks with
  `LINEFORM_DUMP_MAIN_MENU=1`.
- It works from Write, Read or Split. **It starts from the slide you are reading**: the slide
  holding the top visible line of Read (or of the Split preview, or the caret's line in Write).
  The overview can jump anywhere.
- It opens a presentation window that goes full screen on the screen the document window is on.
  The document window is left exactly as it was **[Claude's call]**. The presentation window can
  become key and takes every key without a mouse (the invariant for windows that block the app).
  Its appearance is forced to the theme, as document windows are; `NSApp.appearance` is never
  set.
- **Keys:** → or Space next, ← back, **Page Down** next and **Page Up** back (presentation
  clickers), **Esc ends**, **G** shows every slide. Clicking the slide
  moves too: the left third goes back, the rest goes forward (the mockup).
- **Controls and count.** A small floating control (← · All slides · → · End) at the bottom
  centre and the count ("3 / 8") at the bottom right. Both fade after 2 s and come back when the
  mouse moves.
- **All slides** (G, or the button): a grid of every slide, the current one marked. Click one to
  go there. Esc or G closes the grid without ending.
- Ending (Esc, End, or leaving full screen) closes the window and returns to the document window
  as it was.
- If the note changes while presenting (live reload, an agent's save), the slides are split again
  and the same slide number stays, clamped to the new count **[Claude's call]**.
- **The display stays awake while presenting** (a `ProcessInfo` activity that keeps the
  display from sleeping, ended when the presentation ends).
- **External display:** the presentation goes full screen on the document window's screen. To
  present on a projector, the writer moves the window there first.

## 5. Behaviour on iPhone

### 5.1 Present

- **⋯ menu ▸ Present.** A new small word in `WordMenu` (`WordMenuItem.present`), listed only when
  the note has two or more slides, like History is listed only with history. Placed after Read
  Aloud **[Claude's call]**. Like Read Aloud, the menu brings the page back first, then acts
  (`DocumentScreen.closeWordMenu(then:)`).
- Whether the note has slides is known **before** the menu opens. Nothing on the menu's open path
  may walk the document text (`WordMenuTiming`). The answer is computed in the background after
  the text settles and cached per text, the way `WordMenuStatusCounts` caches the counts
  **[Claude's call]**.
- Slides cover the whole screen (a full-screen cover over `DocumentScreen`), status bar and home
  indicator hidden. It works from Write, Read or Preview and **starts from the slide you are
  reading** (the one at the top of Read; in Write and Preview, the top visible line of the
  editor).
- **Move:** swipe left or right, or tap the right or left side. A hardware keyboard or clicker
  moves with → / ← and Page Down / Page Up. **Tap the middle for Done** (the
  mockup). Dots at the bottom show the position.
- **Turn the phone sideways for full slides.** Portrait works too, smaller.
- Ending returns to the mode the writer was in, and the orientation rule below applies again.
- If the note changes while presenting (`reconcileWithDisk` on becoming active), the same rule as
  the Mac: split again, keep the slide number, clamp.
- **The screen stays awake while presenting** (`isIdleTimerDisabled`, restored when it ends).
- **External display:** normal screen mirroring (AirPlay or a cable). Lineform adds no second-screen
  layout.

### 5.2 Orientation: Read and slides may turn; Write and Preview stay upright

Carlos: "We should enable read mode in landscape ... write mode is still vertical portrait ... But
then preview mode is still portrait as well."

How it is gated:

- **Info.plist** lists Portrait, Landscape Left and Landscape Right in
  `UISupportedInterfaceOrientations`. This is the largest set the app may ever use. Today it lists
  Portrait only, with the comment about the keyboard and format row; the comment is updated, not
  lost.
- **One gate decides the live set.** `OrientationGate` (new, `@MainActor`, iPhone target) holds
  the current mask. The app gains a `UIApplicationDelegateAdaptor` whose
  `application(_:supportedInterfaceOrientationsFor:)` returns the gate's mask. That is the only
  place iOS asks.
- **The rule is a pure function**, `OrientationGate.mask(for:)`, of the screen's state:
  - Slides showing → portrait and landscape.
  - Display mode Read → portrait and landscape, with or without the Themes sheet over it.
  - Anything else → portrait only: Write, Preview, **the word menu and every page in it (Files,
    Settings…), whichever mode it was opened from**, first run, an announcement sheet, the scan
    camera, a share or export sheet, a picker.
  - **The word menu stays upright** (Carlos: Read turns, "and we don't have to redo all our
    folders"; §10 below and the scan spec keep Files upright). Opening ⋯ from a sideways Read
    turns the screen upright; closing it back to Read lets it turn again.
  - **The Themes sheet over Read keeps landscape** **[Claude's call, for Carlos to confirm in the
    Simulator review]**: it is a scrolling layout, and the reader sees the change on the sideways
    page. Themes is reached through the word menu, which brings the page back first, so the
    turn back to landscape happens with the sheet; the review checks that this is calm.
- **When the mask changes**, the gate calls `setNeedsUpdateOfSupportedInterfaceOrientations()` on
  the root view controller, and, when the screen is sideways and the new mask is portrait only,
  `UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))`. So switching
  from Read to Write while the phone is sideways turns the screen upright at once.
- `DocumentScreen` feeds the gate from the state it already owns (`displayMode`, the word menu,
  sheets, first run). No view reads the device orientation itself.
- Read already handles a width change (`LineformReadView`: `ReflowAnchor`, image refit, table
  rescale; the render column is sized to the window's longest side "so rasters keep room for
  landscape"). The top passage stays in place across a turn.
- In landscape the Read page's floating chrome (mode switch, ⋯, Read Aloud pill, the resume ←)
  keeps its portrait positions relative to the safe area. It, the Themes sheet sideways and the
  turn upright when ⋯ opens are checked in the owner's Simulator review before anything ships.
- The keyboard never shows in Read, so the reason for portrait-only (keyboard and format row
  leaving no room) does not apply there.

## 6. iPad and Duo (later)

Only what would change:
- **iPad:** iPad apps rotate everywhere, so the gate would allow every orientation in every mode;
  only the rule function changes. The Mac's overview grid fits the iPad's size and may come
  across.
- **iPhone Duo:** the inner screen is wide in any posture. The gate's portrait-only rule likely
  does not apply there, and slides would use the whole inner screen. Part of the Duo layout
  questions (decisions record, row 58). Note `UIRequiresFullScreen` is not used and should not be.
- The split and the slide renderer carry over unchanged.

## 7. Accessibility

- **VoiceOver, iPhone.** Each slide is read like Read mode. The slide announces "Slide 3 of 8".
  Next slide, Previous slide and End are custom actions on the slide (VoiceOver users pick them
  with a swipe up or down); a three-finger swipe left or right also moves
  (`accessibilityScroll`), and the two-finger scrub ends (`accessibilityPerformEscape`). The dots
  are hidden from VoiceOver; the count carries the position. The slide view's value is its text,
  never a summary.
- **VoiceOver, Mac.** The slide text is readable by VoiceOver; a move announces "Slide 3 of 8".
  The controls are real buttons with labels. While VoiceOver runs, the controls and count do not
  fade (nothing a listener needs goes away on a timer).
- **Keyboard.** The Mac presentation is fully keyboard-driven, Page Up / Page Down included. On
  iPhone with a hardware keyboard, → / ← and Page Down / Page Up move and Esc ends, as in History
  mode.
- **Dynamic Type.** Slide text follows the reading profile, like all document text, and never
  tracks Dynamic Type. The iPhone count and any chrome follow Dynamic Type.
- **Reduce Motion.** Slides switch with no slide animation; the change is instant or a plain fade
  (`EditorMotionPolicy`). The Mac's full-screen move is macOS's own and follows the system
  setting.
- **Increase Contrast.** Slides follow item 8's Increase Contrast exactly as Read does. Every ink
  still goes through `Theme.readableInk`. Chrome inks come from `PhoneInk` on iPhone.
- Targets stay at least 44 × 44 pt; the iPhone's side tap zones are large.

## 8. Files

Verified today:
- `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownBlockGrouping.swift`:
  `markdownSourceLines(in:)`, `markdownBlocks(in:lineRanges:)`, `MarkdownBlock.horizontalRule`,
  `MarkdownHorizontalRule.isRule`.
- `Packages/LineformCore/Sources/LineformCore/Markdown/MermaidSource.swift`: `MermaidFence`.
- `Packages/LineformCore/Sources/LineformCore/Editor/MarkdownWritingToolsProtection.swift`:
  `frontMatterRange` (private today).
- `Packages/LineformCore/Sources/LineformCore/Markdown/Rendering/MarkdownPreviewRenderer.swift`.
- `Lineform/App/AppCommands.swift` (View menu, `CommandGroup(after: .toolbar)`),
  `Lineform/App/LineformAppNotification.swift`, `Lineform/App/MainMenuIconDecorator.swift`.
- `Lineform/Preview/MarkdownPreviewViewRepresentable.swift` (`MarkdownPreviewTextView`).
- `LineformiOS/Info.plist` (`UISupportedInterfaceOrientations`: Portrait only).
- `LineformiOS/LineformiOSApp.swift` (no app delegate today).
- `LineformiOS/DocumentScreen.swift` (`displayMode`, `switchMode(to:)`, `closeWordMenu(then:)`).
- `LineformiOS/Menu/WordMenuItem.swift`, `LineformiOS/Menu/WordMenu.swift`
  (`WordMenuStatusCounts`).
- `LineformiOS/Read/LineformReadView.swift`.

New:
- `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownSlides.swift`: the split.
- `Packages/LineformCore/Tests/LineformCoreTests/MarkdownSlidesTests.swift`.
- `Lineform/Presentation/PresentationWindowController.swift`, `PresentationView.swift`,
  `SlideOverviewView.swift`: the Mac presentation.
- `LineformiOS/Slides/SlidesView.swift`: the iPhone presentation.
- `LineformiOS/Chrome/OrientationGate.swift` and an app delegate in `LineformiOSApp.swift`.
- `LineformiOSTests/OrientationGateTests.swift`, `LineformiOSTests/SlidesTests.swift`,
  `LineformTests/PresentationTests.swift`.

Changed: `MarkdownWritingToolsProtection.swift` (or item 4's file) to share one front-matter
definition, `AppCommands.swift`, `LineformAppNotification.swift`, `MainMenuIconDecorator.swift`,
`Info.plist`, `LineformiOSApp.swift`, `DocumentScreen.swift`, `WordMenuItem.swift`,
`WordMenu.swift`, both `Localizable.xcstrings` catalogs (six languages),
`LineformiOSTests/PhoneReleaseResourceTests.swift`, `CLAUDE.md` (the iPhone section's "portrait
only" line becomes "portrait, except Read and slides"; one feature line each app),
`docs/architecture/iphone-app.md`, `docs/architecture/rendering.md` (the split),
`docs/architecture/editor-behavior.md` (view modes), `Lineform/Resources/Help.md` and
`MarkdownGuide.md` (how to make slides).

## 9. Edge cases

- **CRLF and BOM files.** The split uses `markdownSourceLines`, so a CRLF `---` is a break and a
  BOM'd front matter is still skipped. Slide ranges stay exact in the original text.
- **Unclosed fence.** Everything after it is code; no later breaks.
- **A note that is only front matter and one section.** One slide, so not offered.
- **Setext underline.** `Intro\n---` is a heading in Markdown, not a break. Read agrees, so what
  the writer sees in Read predicts the slides.
- **An empty slide** between two breaks is dropped.
- **A very tall slide** (a long table, a big diagram) scrolls; a wide table scrolls sideways in
  its own box, as in Read (item 3).
- **Images** resolve from the document's folder only. A missing image shows Read's placeholder,
  without Reconnect.
- **The note changes while presenting:** split again, keep the slide number, clamp. If the note
  drops below two slides, the presentation stays on what is left **[Claude's call]**.
- **The note closes while presenting** (Mac: the tab or window closes; iPhone: an open from a
  Shortcut). The presentation ends.
- **Read aloud running** when Present starts keeps running **[Claude's call]**.
- **Mac: several screens.** Full screen on the document window's screen, never another one. **Leaving full screen**
  by the system's own means ends the presentation.
- **iPhone: turning while a sheet is up from Read** (a share sheet): the gate holds portrait
  until it closes.
- **iPhone: launch restored into Read while sideways.** The gate allows landscape, so the app can
  open sideways in Read. First run, if shown, holds portrait.

## 10. What stays unchanged

- The file. Nothing is written, no front-matter key, no marker. Presenting never saves.
- Read, Write and Preview themselves. `---` still draws as a divider in Read.
- Write and Preview stay portrait on iPhone. The keyboard, the format row, the word menu and
  Files are unchanged and stay upright.
- ⌘E, ⌘Y and every existing shortcut. The Mac document window, its tabs and sidebar.
- The renderer's output for Read (`RenderGoldenTests` unchanged).

## 11. Tests

Per CLAUDE.md "What to test": behaviour and text safety, never design values (no sizes, fade
times, colours, symbol names or animation values).

Package (`MarkdownSlidesTests`):
- `---` splits; `----` and `- - -` split; `***` and `___` do not.
- `---` inside ``` and ~~~ fences does not split, including a ```` fence holding an inner ```
  line, and an unclosed fence.
- `---` inside `$$`, `\[` and mermaid blocks does not split (including a mermaid block's own
  front matter).
- Front matter's two lines never split, with and without a BOM, with LF and CRLF, and empty front
  matter (`---\n---`).
- A setext underline does not split.
- Whitespace-only slides are dropped; a note with no `---`, or whose only break leaves one
  non-empty slide, is not offered.
- The starting slide: a source location maps to the slide that contains it (a location on a
  break line or in front matter maps to the next slide; past the end, to the last).
- Each slide's range, read back from the original text, is exactly that slide's source, on a
  CRLF file and a BOM'd file (no drift).
- The split never changes the text it is given.
- Agreement: for a corpus of notes, every break is a line `markdownBlocks` reports as a
  `.horizontalRule`, and every front-matter range equals Read's.

iPhone:
- `OrientationGate.mask(for:)`: Write and Preview give portrait; Read gives portrait and
  landscape, also with the Themes sheet over it; the word menu (any page, from any mode) gives
  portrait; Read with first run, a share sheet or a picker gives portrait; slides give portrait
  and landscape.
- Leaving Read for Write while sideways asks for portrait.
- Presenting and ending leave `OpenDocument.text` unchanged and write nothing to disk.
- Present is listed only for a note with two or more slides, and the menu's open path does not
  compute it (uses the cached answer).
- A change while presenting keeps the slide number, clamped.
- Presenting from Read starts at the slide holding the top visible line.
- The idle timer is off while presenting and restored after, including when the note closes
  mid-presentation.
- VoiceOver: the slide's label includes its position, and the next, previous and end actions
  move and end.
- `PhoneReleaseResourceTests`: the Info.plist lists Portrait and both Landscape orientations.

Mac (`PresentationTests`; window-hosting tests go in `LineformHosted`, never the default plan):
- View ▸ Present is disabled for a note with fewer than two slides.
- → / Space / Page Down move forward, ← / Page Up back; Esc ends; G opens and closes the
  overview without ending.
- Presenting starts at the slide the writer is reading; the display-sleep activity ends with the
  presentation.
- Presenting never marks the document dirty and never writes.
- A change while presenting keeps the slide number, clamped.

Repo gates: `LocalizationSourceSweepTests` and `LocalizationCatalogTests` in every scoped run.

## 12. Decided (Claude's calls, for Carlos to review)

1. In landscape Read, the Themes sheet works sideways (a scrolling layout). The ⋯ menu and its
   pages (Files, Settings…) stay upright, per Carlos's "we don't have to redo all our folders"
   and §10 (fixed 2026-11-27: an earlier draft let the menu turn too). Checked in the Simulator
   review, with the landscape Read chrome.
2. Only `---` starts a slide, not `***` or `___`.
3. A note needs at least one `---` to offer Present, so there are always two or more slides.
4. Presenting starts from the slide you are reading (the one at the top of Read); the overview
   can jump anywhere.
5. Page Up and Page Down (clickers) move slides too, on both apps.
6. The screen stays awake while presenting, on both apps.
7. External display: the Mac presents on the document window's screen; the iPhone uses normal
   screen mirroring.
8. (Build 6) A front-matter header with nothing under it before the first `---` is a title slide
   of its own (the header alone); with no shown keys, an empty first slide is dropped as usual.
9. (Build 6) A slide's range trims blank lines at both ends, so centring is on the content.
10. (Build 6) Wide tables fit the slide's column (the export path's fitted columns) instead of
    Read's sideways-scroll box: a slide is a display surface, and the box's machinery is Read's.
11. (Build 6) Size: body and heading boosts scale together with the slide area's width
    (`SlideRendering.scale`, width ÷ 620, held between 1.25 and 2.6); side margins 12 % on the
    Mac and 9 % on the iPhone (the mockup's), never less than the safe area plus 16 pt.
12. (Build 6) iPhone taps: left third back, middle third Done, right third forward (the mockup
    moves on the left third / the rest; the spec adds "tap the middle for Done").
13. (Build 6) A move is a 0.2 s cross-fade on iPhone (none under Reduce Motion); the Mac switches
    at once.
14. (Build 6) The starting slide is the slide holding the TOP VISIBLE line in every mode on both
    apps (Write included), not the caret's line: the same position the mode switch keeps.
15. (Build 6) iPhone VoiceOver hint for Present: "Closes the menu and shows the note as slides."
    Mac menu symbol `play.rectangle`; the item sits after View ▸ History.
16. (Build 6) The Mac presentation ends when its document window closes OR its tab switches to
    another document (the note it shows is gone either way).
17. (Build 6) The overview draws each card at 1280 × 800 and scales it into the card, only while
    the grid is up; arrows do nothing while it is up (Esc or G closes it, a click picks).
18. (Build 6) iPhone dots: the current dot in the theme's ink, the others in the 3:1 control-edge
    ink (`PhoneInk.controlEdge`). The Mac count is plain numerals ("3 / 8"), not a localized format.
19. (Build 6) The orientation gate's "other sheet" is the announcement sheet, the Reconnect picker,
    the scan camera and the open-failure alert. Share and export sheets open from the word menu,
    which already holds portrait.
20. (Build 6 review) Opening Read while the phone is already held sideways turns the screen to
    match at once (the gate asks for the held landscape side when the new mask allows it).
21. (Build 6 review) Landscape Read keeps its text clear of the Dynamic Island and home bar: each
    side inset is the larger of the normal margin and the safe area plus 16 pt.
22. (Build 6 review) On slides the empty line between blocks is half a body line tall, which matches
    the mockup's heading-to-text gap. Read itself keeps its full blank lines.
23. (Review B) A wide table on an iPhone slide (and iPhone paper) shrinks until each row fits on
    one line, down to half size, before its cells wrap. iPhone rows place cells with tab stops,
    and a cell that overflowed its stop pushed the rest of the row out of line under the header.
    The shrink also leaves the gaps between columns at full width, so a fitted row is never a few
    points too wide. The Mac keeps its 70 % floor (its paper table wraps cells properly).
