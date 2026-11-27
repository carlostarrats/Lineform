# Read Mode Drawing — Design

Status: design, from the decisions agreed 2026-11-27. Not yet planned or built. No code has changed.

Covers items 2 to 7 of `docs/research/2026-11-27-decisions-record.md`: checkboxes, tables (with
sideways scroll), the front matter header, Line focus, the read-aloud word highlight and the Mac
Read pill speed fix. That record is the authority. Where this spec and the record disagree, the
record wins. Points the first draft left open were settled on 2026-11-27 as Claude's calls for
Carlos to review (§10); the body follows them.

Mockups (approximate; the record wins over them):
`Lineform-mobile/docs/mockups/read-mode-marks-and-folders.html` (Line focus, Checkboxes, Tables,
Front matter tabs) and `Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html` (Read aloud
tab, and the sheet rows "Line Focus" and "Word Highlight When Reading Aloud").

Code evidence with line numbers: `docs/research/2026-11-27-what-else-verification-and-triage.md`,
§1.2 and §1.3. Carlos's exact words: `docs/research/2026-11-27-carlos-messages.md`.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a technical or
detail choice made while writing this spec that the owner has not confirmed. The builder may
revisit those. Points settled after the first draft are listed at the end.

---

## 1. Problem

Read mode is where people read long notes and agent output. Six things get in the way today.

1. **Checkboxes look the same done or not.** The renderer writes `☑`/`☐` text glyphs in the
   list's body style (`MarkdownPreviewRenderer.appendList`). A done task reads as loudly as an open
   one.
2. **Tables are boxy, and wide ones break.** The Mac draws an `NSTextTable` with a full grid, a
   tinted header and wrapping cells. The iPhone draws tab-stop rows with a thin grid
   (`MarkdownTableEmitter`, `ReadTableGridView`), and a long row wraps as one paragraph, so its
   cells slide out of their columns. Numbers are never aligned. Carlos: "I don't like wrapping
   for tables. Scroll."
3. **Front matter shows as raw YAML.** A leading `---` block is not a rule
   (`MarkdownHorizontalRule.isRule`), so its `title: …` lines render as plain paragraphs. This is
   a visible defect.
4. **There is no reading focus.** `FocusMode` is in every profile, but nothing reads it. The
   ruler is Write-only.
5. **Read aloud cannot show where it is.** The spoken text is stripped Markdown with no map back
   to the page, and `willSpeakRangeOfSpeechString` is unused (`SpeechController`,
   `SpeechTextExtractor`).
6. **The Mac's Read view is slow on big files.** `MarkdownPreviewTextView.draw(_:)` calls
   `previewPills()`, which measures a `boundingRect` for every code block and Reconnect
   placeholder in the document (`Lineform/Preview/MarkdownPreviewViewRepresentable.swift`). With
   code near the end of a 1 MB file, the first draw lays out nearly the whole text: about 0.9 s,
   against the iPhone's 0.34 s (triage §1.2, measured with a harness, not the running app). The
   same call runs on every `mouseMoved` and `cursorUpdate` through `pill(at:)`.

### The constraint that shapes all six

`MarkdownPreviewRenderer.render` builds ONE attributed string for the whole document. Read,
Preview, Styled PDF, Print and RTF all come from it, and its attributes carry the source offsets
that checkbox toggles, Reconnect, Copy, position restore and the outline rely on
(`.checkboxSourceRange`, `.codeBlockSourceRange`, `.imageSourceRange`, `.sourceSpan`). So:

- Anything that only Read draws (the Line focus band, the word highlight, table rules, the
  sideways scroll) is drawn by the Read views, over or behind the text. It is never an attribute
  written into the document, and never a whole-document pass per scroll or per spoken word.
- Anything that changes the rendered string (checkboxes, table rows, the front matter header)
  goes through the renderer's existing on-screen / export switches (`highlightsCode`,
  `fitTablesToWidth`, `imagesAsText`), so export output changes only where it is meant to.
- Every source offset still comes from `markdownSourceLines(in:)` ranges, never recomputed
  (CLAUDE.md, Rendering invariants).
- Cost on 1 MB is set by what is on screen, not by the document length. The iPhone's
  `overlayWindow` (a page above to a page below the visible one) is the pattern.

## 2. Behaviour on Mac

The Mac's Read view is `MarkdownPreviewTextView` (TextKit 1 `NSTextView`, non-editable,
selectable), used by Read and by Split's preview pane. Items 2 to 4 show in Read and Split, since
the renderer is shared. Items 5 and 6 are **Read mode only** (record: reading features are
reading features).

### 2.1 Checkboxes (item 2)

- An open task draws Apple's SF Symbol `square`. A done task draws `checkmark.square.fill` in
  the theme's ink (black on light themes; the record's "black (ink) fill"). The ink goes through
  `Theme.readableInk` like every reader ink.
- A done task's text turns light grey and is struck through. The grey is the theme's secondary
  ink, through `Theme.readableInk`, so it still meets AA (CLAUDE.md, Accessibility). The whole
  item line takes it, including links and inline code in it **[Claude's call]**. Nested items
  under a done item keep their own state.
- The Markdown never changes. `- [ ]` and `- [x]` stay exactly as written.
- The symbol is a text attachment in the same position as today's glyph, and that attachment
  character carries `.checkboxSourceRange`. So the click hit test
  (`checkboxSourceRange(at:)`), `CheckboxToggle.toggledText`, the stale-range refusal and the
  single ⌘Z undo all keep working unchanged.
- The hit area is the box's rect, as today (the click must land on the box, never on empty
  space or the item's text).
- The symbol is sized from the item's font, so it follows the reading font size.
- Done styling is applied by the renderer to the rendered run only. It is never a text-storage
  change to the document.

### 2.2 Tables (item 3)

- **Quieter look.** Horizontal rules only: a slightly heavier rule under the header, a hairline
  between rows, no vertical lines and no outer frame. More cell padding than today. No header
  fill.
- **Numbers.** A column is right-aligned, with even-width (tabular) digits, only when every
  non-empty body cell in it is a number AND its delimiter cell has no colon. A colon alignment
  always wins. A number is: an optional sign, digits with the locale's grouping and decimal marks,
  an optional `%`, or a leading or trailing currency symbol. Empty cells are skipped. The header
  row is not checked.
- **Wide tables scroll sideways inside their own box. They never wrap.** A table that fits the
  reading column draws like any other text. A table wider than the column shows inside a
  horizontal scroll box the width of the column, and the rest of the page stays still.
- **Selection, copy and VoiceOver keep working.**

How it is built **[Claude's call on the mechanism]**:

- On screen, the Mac stops using `NSTextTable` for Read and uses the same row model as the
  iPhone: one paragraph per row, cells separated by tabs, `NSTextTab` stops per column. Column
  positions come from each column's measured natural width (its widest cell plus padding), not a
  share of the column. Each row paragraph never wraps (`lineBreakMode` clipping), so every row is
  exactly one line.
- The renderer records each table's natural width and column positions on its rows (an
  extension of today's iOS-only `.markdownTableRow` / `.markdownTableColumnFractions` keys), so
  the drawing and the stops always use the same numbers.
- **A table that fits:** its rows are ordinary visible text. The rules are drawn behind the
  text in `drawBackground`, only for tables inside the visible window (§2.6), never as
  attributes.
- **A table that does not fit:** the rows stay in the main text, with the same fonts and line
  heights, so the document's offsets, Select All, Copy, Find, the outline, position restore,
  speech mapping and VoiceOver all see the table's words exactly where they are. Their ink is
  not drawn in the main view. Over that exact rect sits a horizontal `NSScrollView` holding a
  small non-editable, selectable text view with the same rows at their natural width, plus the
  rules. It is the part people see, scroll and select. Because both have identical one-line
  rows, they line up row for row.
- The scroll box is created only for wide tables inside the visible window (§2.6) and reused
  as the reader scrolls. Vertical scroll gestures inside it pass through to the page. Horizontal
  trackpad scrolling and a horizontal scroller (system style, shown on scroll) move it.
- Assistive tech reads the table once, from the main text (a text area's value is its text, and
  it already holds the cells). The scroll box is hidden from accessibility so nothing is read
  twice.
- Each box remembers its horizontal offset across a re-render with unchanged text, and starts
  at the leading edge otherwise **[Claude's call]**.
- **PDF and print use the new look:** the same quieter rules and number alignment. Paper cannot
  scroll, so a table wider than the page column is scaled down to fit the page width, down to a
  floor. Only below that floor do its cells wrap. This replaces today's `fitTablesToWidth`
  wrapping as the first resort (`DocumentExportRenderer`, `ExportContent`). The floor's value is
  a builder's choice, checked on paper **[Claude's call]**.
- HTML export stays one-to-one with the source: no change.

### 2.3 Front matter as a header (item 4)

- A leading front matter block is the exact shape `MarkdownWritingToolsProtection.frontMatterRange`
  already accepts: `---` on line 1 (after an optional BOM), LF or CRLF, closed by a later `---`
  line. One definition, shared by the protection pass and the renderer **[Claude's call: move the
  range rule to one package helper both call]**.
- In Read, the block's raw lines are not shown. Instead:
  - when `date` or `author` is present, a small line above the title: date first, then author,
    joined by " · " ("Nov 20, 2026 · Carlos"), in the theme's secondary ink;
  - when `title` is present, the title renders as the document's heading, at the Title level.
  - Every other key is hidden in Read.
- If there is no `title`, no heading is added, and the document's own first heading stays as
  it is (mockup).
- **Title and a first heading.** If the document's first heading has the same text as `title`,
  it shows once: as the header's title. Otherwise the header shows, then the heading. The
  comparison ignores surrounding whitespace and inline markers **[Claude's call on the detail]**.
- **Outline.** The outline lists the front matter title as its first entry when there is no
  matching heading. Choosing it scrolls to the top.
- **Read aloud** speaks the header as shown: the title, then the date and the author. It never
  speaks the raw YAML or the hidden keys.
- **PDF and print** show the header as Read does. HTML export stays one-to-one (no change).
- **Quick Look** (Finder preview) mirrors the header by hand, as the appex mirrors every other
  rule, including the title-equals-heading rule.
- Values are read as single-line scalars: `key: value`, with matching outer quotes removed.
  Anything else (lists, nested maps, multi-line values) is treated as absent **[Claude's call]**.
- A `date` that parses (`2026-11-20`, or with a time) is shown as the system's medium date in
  the app's language ("Nov 20, 2026"). A date that does not parse shows exactly as written.
- Write mode shows the front matter exactly as typed. Nothing is ever written to the file.
- The header runs carry `.sourceSpan` for the whole front matter range, so position restore and
  the visible-top report still map.
- It becomes a new `MarkdownBlock` case. `MarkdownStructureMap.protection(of:)` switches over
  blocks exhaustively, so it must be classified deliberately as protected structure, as front
  matter already is for AI and Writing Tools (CLAUDE.md, AI actions).

### 2.4 Line focus (item 5)

**Read mode only.** It follows Microsoft Immersive Reader's Line focus.

- **Control.** A "Line Focus" row in the Reading Experience panel, with Off, 1, 3 or 5 lines.
  When turned on it starts at **1 line**. Its place in the panel follows the presets spec (record
  item 8). It is a reading-profile setting, so each preset keeps its own value.
- **Look.** The lines in the band show at full ink. Everything else goes clearly grey: a big,
  obvious difference.
- **Where the band sits.** It starts on the document's first line, high on the screen: the
  first line's position when Read is scrolled to the top. It stays at that height in the
  window. Scrolling moves the text through it.
- **Whole lines.** The band always covers whole line fragments, never part of one, so a long
  paragraph never lights up at once. When a scroll ends, the page settles so a line's top meets
  the band's top. Lines of different heights (a heading, a table row) are fine: the band is the
  union of the N line fragments starting at the band's top.
- **Click.** A click moves that line into the band, like the iPhone tap. A click-and-drag still
  selects, and a click on a checkbox, link, pill or table scroll box still does its own job.
- **Keys.** ↑ and ↓ move the band one line (the page scrolls by that line).
- **During read aloud** the band follows the spoken line (§2.5).
- **Reduce Motion:** every move of the page into place jumps instead of sliding.
- **The end of the document.** Extra bottom room is added while Line focus is on, so the last
  line can reach the band.
- **VoiceOver** reads everything as normal. The grey is visual only.

How it is built **[Claude's call]**:

- The grey is a wash of the page colour drawn over the text above and below the band, in a
  layer that does not scroll with the text (it stays fixed to the window). Two rects per frame,
  whatever the document size. No glyph attributes, no temporary attributes, nothing in the
  text storage.
- Finding the band's lines asks the layout manager for the line fragment at the band's top
  point. That is the visible, already laid-out region, so it costs one screen.
- The setting is a new reading-profile field (off, 1, 3, 5). Saved profiles without it decode
  as off. `FocusMode` is left untouched: its raw values are persisted identity (CLAUDE.md,
  Localization: never change a `rawValue`).

### 2.5 Read-aloud word highlight (item 6)

**Read mode only.** Started from Edit ▸ Speech, as today.

- The word being spoken sits on the **blue highlighter**, the same stroke as a selection
  (`HighlighterSelection`: drawn behind the text, measured over visible lines only). One word at a
  time.
- **Setting.** A "Word Highlight When Reading Aloud" switch in the Reading Experience panel, per
  profile. Off in the six themes; on in Listening (mockup, record item 8).
- **Following.** The page follows the spoken line: when the spoken line would leave the view,
  the page moves it back into view near the top **[Claude's call on where it lands]**. With Line
  focus on, the band follows the voice instead: each new spoken line moves into the band.
- **Scrolling away** (a scroll the reader made, not one the app made) stops following. The
  highlight keeps moving; the page stays where the reader put it. On the Mac, any read-aloud
  control (Start, Pause/Resume) brings the page back (no separate Follow item; dropped
  2026-11-27) to the voice and resumes following. The iPhone's is the pill
  (§3.5).
- **Listening** turns this on with Line focus on, and the band follows the voice.
- **Skipped parts** (code, math, diagrams, rules) are not highlighted, because they are not
  spoken (`SpeechTextExtractor`).
- **Reduce Motion:** the highlight jumps from word to word and the page jumps instead of
  scrolling.
- Pause leaves the highlight on the current word. Stop and the end of reading clear it.

How it is built **[Claude's call]**:

- **One extractor, with a map.** `SpeechTextExtractor` gains a mapped result: the same spoken
  string as today, plus segments that say which source line or block each spoken run came from.
  The spoken words do not change, so Write and Read keep speaking identically. Built in the same
  single pass as today.
- **A base offset.** The map records where in the document the spoken text starts (0 for a
  whole-document read, the selection or caret offset for a Write-mode start). So reading started
  in Write can still be highlighted after a switch to Read.
- **Spoken word → page.** `SpeechSynthesizing` gains a will-speak callback (range in the spoken
  string), delivered on the main thread, guarded by the same utterance identity check as
  `didFinish`. On each word: find the segment (binary search), find that source span's rendered
  range (an index of `.sourceSpan` runs built once per render), then find the word's text inside
  that rendered range with a forward cursor, so repeated words resolve in order. A word not found
  is simply not highlighted. A wrong word is never highlighted on purpose: the cursor never moves
  backwards within a segment.
- **Stale text.** If the document text changes after reading started (an edit, a live reload),
  highlighting stops for that reading, and speech continues.
- A voice that does not report word ranges shows no highlight and nothing else changes.

### 2.6 Mac Read pill speed (item 7)

Fix the Mac the way the iPhone was fixed.

- `previewPills()` measures only the pills whose runs fall in the **overlay window**: from a
  page above the visible rect to a page below it. Code blocks and Reconnect placeholders outside
  it are not measured, so no layout runs past the window.
- The list is cached per render, layout width and window, and reused by `draw(_:)`,
  `mouseMoved`, `cursorUpdate` and `mouseDown`. A scroll that shows characters outside the
  window recomputes it (the iPhone's `placeOverlaysIfUncovered` rule).
- If the window starts past the laid-out prefix, the prefix is extended through it; it never
  falls back to estimated positions for a pill (the iPhone's `overlayWindow` rule, same reason:
  a pill placed from an estimate sits on the wrong line).
- Accessibility custom actions keep enumerating every code block, Reconnect and checkbox,
  because that reads attributes only and measures nothing. Code block numbers still count from
  the document's start.
- The same window bounds the new Read drawings: table rules and scroll boxes (§2.2), the band
  (§2.4) and the word highlight (§2.5).
- Not in this round: drawing only the blocks on screen (record "Later" 17), and publishing speed
  numbers (record "Later" 71, after this fix).

## 3. Behaviour on iPhone

The iPhone's Read view is `LineformReadView` (TextKit 1 `UITextView`, non-editable, selectable),
used by Read and Preview's lower pane. Same scope rule as the Mac: items 2 to 4 in Read and
Preview, items 5 and 6 in Read only. Everything below matches the Mac unless it says otherwise.

### 3.1 Checkboxes

- Same symbols, ink, grey and strike as §2.1, from the same renderer code.
- The tap recognizer still begins only on a checkbox rect (`checkboxSourceRange(at:)`). The
  touch target grows to at least 44 × 44 pt around the box, without covering the item's text or
  a neighbouring box **[Claude's call, from the iPhone 44 pt rule]**.
- The edit still goes through `OpenDocument.toggleCheckbox(at:renderedFrom:)`, refused when the
  text changed since the render, applied by the editor as one ranged edit with its own undo.

### 3.2 Tables

- Same look and number rule as §2.2. The iPhone already uses tab-stop rows, so the change is:
  rows never wrap, columns take their natural width, and `ReadTableGridView` draws horizontal
  rules only (the heavier header rule, no column edges).
- A table wider than the column shows in a horizontal `UIScrollView` over the rows' rect, with
  its own non-editable selectable text view, exactly as §2.2 describes. A horizontal swipe in it
  scrolls the table; a vertical one scrolls the page (the box has no vertical scrolling).
- Scroll boxes are placed with the pills, inside `overlayWindow`, and reused as the reader
  scrolls. They move with every render, refit, width change and profile change, like the pills.
- A rotation or font size change re-measures. A table that now fits drops its box.
- PDF, print and share use the new look, with the same scale-to-fit-then-wrap rule as §2.2
  (`PhonePageLayout`, `ExportContent`). HTML export is unchanged.

### 3.3 Front matter

Same as §2.3, same renderer code.

### 3.4 Line focus

- **Control.** A "Line Focus" row in the Themes sheet (`StylingSheet`): Off, 1, 3 or 5 lines,
  starting at 1 when turned on. It writes through `ReadingProfileStore` only, like every row
  there. Its place in the sheet follows the presets spec.
- **Band.** Same look and rules as §2.4. Its top is the first line's position below the mode
  switch's clearance (`ModeSwitch.pageTopClearance`) when Read is at the top.
- **Snapping.** When a drag ends, the page's target offset is adjusted so a line's top meets
  the band (`scrollViewWillEndDragging`), so it settles smoothly instead of jumping after.
- **Tap.** A tap that is not on a checkbox, pill, link or table box moves the tapped line into
  the band. A long press still selects text.
- **Hardware keyboard.** ↑ and ↓ key commands move the band one line.
- **Bottom room.** While it is on, the bottom inset grows so the last line reaches the band, on
  top of `DocumentScreen.bottomChromeClearance`.
- **Styling drags.** While a Styling slider is held, Read does not render (`StylingDrag`). The
  band keeps tracking the old layout and catches up once with the render at release.
- Built like the Mac: a page-colour wash in a layer fixed to the view's bounds, two rects, no
  text attributes. (UIKit's `NSLayoutManager` has no temporary attributes, which is one more reason
  for a drawn wash on both apps.)

### 3.5 Read-aloud word highlight

- Started from the word menu's Read Aloud, as today. `ExportCommands.speechSource` already reads
  the whole document in Read.
- Same highlight, following, skipping and Reduce Motion rules as §2.5. The highlight is the
  iPhone highlighter's layer under the text, the same drawing as a selection.
- **Resuming.** After the reader scrolls away, tapping the Read Aloud pill's status area
  ("Reading aloud") brings the page back to the spoken line and following resumes. Pause/Play and
  ✕ keep their jobs. VoiceOver gets a named action for it **[Claude's call on which part of the
  pill and the action's wording]**.
- Speech still stops on every document swap (`OpenDocument.onDocumentSwap`), which clears the
  highlight.
- An audio interruption pauses, as today; the highlight stays on its word.

### 3.6 Speed

No change needed: the iPhone already places overlays in `overlayWindow`. The new drawings
(table boxes, band, word highlight) follow the same window.

## 4. iPad and Duo (later work: only what would change)

- **Wider columns.** More tables fit, so fewer scroll boxes. Nothing in the design changes.
- **Window resizing** (Stage Manager, split view, Duo inner and outer displays): every width
  change re-measures tables and re-places the band, the same path as a rotation.
- **Pointer.** On iPad with a trackpad, horizontal scroll in a table box and a pointer hover on
  the pills behave like the Mac.
- **Keyboard.** ↑ / ↓ for Line focus already uses key commands, so it carries over with the
  iPad keyboard shortcuts work (record "Later" 60).
- **Two-page spreads** on the open Duo (record row 58, undecided) would need one band per page
  or a band on the page being read. Decide with that layout.

## 5. Accessibility

**VoiceOver**

- Checkboxes keep their custom actions with today's names: Mac "Toggle task: …", iPhone "Mark
  task done / not done: …". The line text used in those names must skip the attachment
  character (U+FFFC) the symbol now occupies, or VoiceOver would read it.
- A done task should be heard as done, not only seen as grey. The custom action names already
  say the state on iPhone. On the Mac the item's accessibility text should say "done" too
  **[Claude's call]**.
- Tables are read once, from the main text. The sideways scroll box is hidden from
  accessibility. Rotors for headings, links and lists are record item 14, not this spec.
- Front matter: VoiceOver reads the header line and the title as shown. Hidden keys are not
  read.
- Line focus is visual only. It never changes what VoiceOver reads or where its cursor goes.
- The word highlight is visual. VoiceOver users hear the speech. Following never moves
  VoiceOver focus.
- Nothing here dismisses itself on a timer.

**Dynamic Type**

- Document text follows the reading profile, not Dynamic Type (iphone-app.md, "Document text
  does not track Dynamic Type"). Checkbox symbols, the header line and table text scale with the
  reading font size.
- The new sheet and panel rows (Line Focus, Word Highlight) are chrome, so they scale with
  Dynamic Type up to AX5 and go vertical where they would squeeze, like the other Styling rows.

**Reduce Motion**

- The band jumps; the page jumps into place on a tap, an arrow key or a spoken line; the word
  highlight jumps from word to word. On the Mac through `EditorMotionPolicy`, on the iPhone
  through its copy in `Chrome/MotionPolicy.swift`.

**Increase Contrast**

- The word highlight already darkens under Increase Contrast (`HighlighterSelection.opacity`,
  `fillColor`).
- Record item 8 makes Increase Contrast darken grey text, hairlines and the highlighter. That
  covers done-task grey, the header's grey line and the table rules. The item 8 spec owns the
  switch; these drawings read it.
- Under Increase Contrast the grey outside the Line focus band is lighter (less dimmed), so the
  surrounding text stays legible. The band is unchanged.

**Contrast in general**

- Checkbox ink, done-task grey and the header line go through `Theme.readableInk` (AA). The
  table rules are non-text marks: at least 3:1 under Increase Contrast, as other hairlines.
- The Line focus grey is deliberately below AA: it is the "not now" text. History's faded text
  sets the same precedent. The band's text is full ink.

## 6. Files

### Existing (verified)

Shared package, `Packages/LineformCore/Sources/LineformCore/`:

- `Markdown/Rendering/MarkdownPreviewRenderer.swift`: checkbox attachment and done styling in
  `appendList`; table natural-width measurement in `appendTable`; the front matter header; the
  new on-screen table mode behind the existing export switches.
- `Markdown/Rendering/MarkdownTableEmitter.swift`: one row model on screen for both apps,
  non-wrapping rows, natural-width stops, row attributes for both platforms. The macOS
  `NSTextTable` branch stays for export.
- `Markdown/MarkdownBlockGrouping.swift`: the new front matter block case; the table parser
  keeps whether a column's delimiter had a colon (today `alignment(of:)` folds "no colon" into
  `.left`); number-column detection; `MarkdownHorizontalRule.isRule` unchanged.
- `Markdown/SourcePosition.swift`: the `.sourceSpan` lookups the word locator builds on.
- `Markdown/Rendering/ExportContent.swift` and `Lineform/Preview/DocumentExportRenderer.swift`:
  pass the export switches so export stays as it is.
- `Editor/MarkdownStructureMap.swift`: classify the new block case.
- `Editor/MarkdownWritingToolsProtection.swift`: its private `frontMatterRange` becomes (or
  calls) the shared helper.
- `ReadingExperience/ReadingProfile.swift`: the Line focus and word highlight fields, decoding
  old profiles without them.
- `ReadingExperience/ReadingExperienceControls.swift`: the two rows' definitions, read by both
  panels.
- `ReadingExperience/ReadingPreset.swift`: preset values (with the item 8 spec).
- `ReadingExperience/SpeechTextExtractor.swift`: the mapped result.
- `ReadingExperience/SpeechController.swift`: the will-speak callback on `SpeechSynthesizing`.
- `Editor/HighlighterSelection.swift`, `Markdown/Rendering/HighlighterSelectionLayout.swift`:
  reused for the word highlight.

Mac app:

- `Lineform/Preview/MarkdownPreviewViewRepresentable.swift` (`MarkdownPreviewTextView`): windowed
  pills, table rules and scroll boxes, the band, the word highlight, the checkbox action name.
- `Lineform/Editor/HighlighterSelectionDrawing.swift`: drawing reused by the Read view.
- `Lineform/Editor/EditorContainerView.swift`: starts speech with the mapped text and hands the
  map to the Read view.
- `Lineform/ReadingExperience/ReadingExperiencePopover.swift`: the two new rows.

iPhone app:

- `LineformiOS/Read/LineformReadView.swift`: table boxes and rules (`ReadTableGridView`), checkbox
  target, the band, the word highlight, key commands.
- `LineformiOS/Read/ReadViewRepresentable.swift`: passes speech state into the view.
- `LineformiOS/Export/ExportCommands.swift`, `LineformiOS/Export/ReadAloudPill.swift`: the map,
  following state, resume from the pill.
- `LineformiOS/Styling/StylingSheet.swift`: the two new rows.

- `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownOutlineParser.swift`: the front
  matter title as the first entry when no heading matches it.
- `LineformQuickLook/QuickLookMarkdownRenderer.swift`: the hand mirror of the front matter
  header and the title-equals-heading rule.
- `LineformiOS/Export/` pagination (`PhonePageLayout`) and the Mac's `DocumentExportRenderer`:
  the scale-to-fit-then-wrap table rule on paper.

Unchanged on purpose: `Markdown/MarkdownHTMLRenderer.swift` (HTML export stays one-to-one).

### New

**[Claude's call on names and split]**

- `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownFrontMatter.swift`: the one range
  rule and the `title` / `date` / `author` reader. Pure.
- `Packages/LineformCore/Sources/LineformCore/ReadingExperience/SpokenTextMap.swift`: spoken
  range → source segment, with the base offset. Pure.
- `Packages/LineformCore/Sources/LineformCore/Markdown/Rendering/ReadWordLocator.swift`: the
  `.sourceSpan` index and the forward-cursor word match. Pure apart from reading the attributed
  string.
- `Packages/LineformCore/Sources/LineformCore/ReadingExperience/LineFocusBand.swift`: band
  geometry from line fragments (which lines, the snap target, the bottom room). Pure, like
  `HighlighterSelection`.
- `Lineform/Preview/ReadTableScrollBox.swift` and `LineformiOS/Read/ReadTableScrollBox.swift`:
  the sideways scroll box on each platform.
- `Lineform/Preview/ReadLineFocusOverlay.swift` and `LineformiOS/Read/ReadLineFocusOverlay.swift`:
  the wash.
- Tests: `MarkdownFrontMatterTests`, `SpokenTextMapTests`, `ReadWordLocatorTests` and
  `LineFocusBandTests` in `Packages/LineformCore/Tests/LineformCoreTests/`.

## 7. Edge cases

**CRLF**

- Every offset comes from `markdownSourceLines(in:)`. Checkbox ranges, the front matter span,
  table rows and the speech segments all keep the `\r` counted. Never normalise the text.
- Front matter opened and closed with `\r\n` is recognised (today's `frontMatterRange` already
  accepts it).
- A checkbox toggle on a CRLF file keeps every `\r\n` (it is a 3-character replace).

**BOM**

- A BOM before the front matter's `---` still opens it; its range starts at 0
  (`frontMatterRange` today). The rendered header's span starts past the BOM, as
  `markdownSourceLines` reports line 1.
- A BOM'd file whose first line is a table header is still a table (the parser trims with
  `markdownLineTrimCharacters`).

**CJK**

- No static CJK cascade list for checkbox, header or table fonts (CLAUDE.md). CoreText's
  substitution decides, as everywhere.
- Table natural widths are measured from laid-out glyph widths, never character counts, so
  full-width CJK cells get room.
- Word highlight: Japanese and Chinese voices report ranges that may be one character or a
  short run. The locator matches whatever substring the voice reports, so it highlights that
  run. Japanese and Chinese lines that the line breaker wraps mid-run still snap the band to whole
  line fragments.
- Even-width digits apply only to number columns. A CJK numeral is not a number for this rule
  **[Claude's call]**.

**1 MB documents**

- Render cost stays the renderer's (about 320 ms). The additions are per table (width
  measurement, small) and per task item (one attachment), not per character.
- Pills, table boxes and rules, the band and the highlight are all bounded by the overlay
  window. Nothing measures or lays out past it.
- The `.sourceSpan` index for the word locator is built once per render (one attribute walk),
  not per word. Each word is a binary search plus a short forward search in one block.
- The spoken map is built in the same pass as the spoken text.
- A deep scroll position after a re-render must not place a box or the band from TextKit 1's
  estimated positions (§2.6).

**Other**

- An empty front matter block (`---` then `---`) shows nothing and adds no heading.
- A front matter block that never closes is not front matter; the lines show as today.
- A one-column table, a table of only a header, and empty cells all render. Empty body cells
  are skipped by the number rule; a column of only empty cells is not a number column.
- A table with more cells in a row than the delimiter row: the parser already pads or truncates.
- Escaped `\|` in a cell: the renderer still splits on it (known limit). Reformat still refuses.
- Line focus with a document shorter than the band: the band covers what there is.
- Line focus on an empty document: no band.
- A rotation or font change keeps the band's line (captured by source position, restored like
  `ReflowAnchor`).
- Read-aloud started in Write with a selection, then a switch to Read: highlighting continues,
  through the base offset.
- Speech still running when a Styling drag starts: the highlight keeps tracking the rendered
  layout it has; it catches up at release with the render.

## 8. What stays unchanged

- The Markdown file. Nothing in this spec ever writes to it, apart from the existing checkbox
  toggle and Reconnect edits.
- Write mode: no band, no word highlight, no table or checkbox drawing changes (Write shows
  source). The Reading Ruler and Typewriter Mode stay Write-only.
- HTML export (one-to-one with the source).
- What read aloud says, apart from front matter (now the header as shown, not the YAML), and
  its voice rules (`SpeechVoiceResolver`).
- Checkbox toggling, its stale-range refusal, its undo, and its accessibility actions.
- The selection highlighter and its rules.
- `FocusMode`, its raw values and `ReadingAssistRangeResolver`.
- The iPhone's `overlayWindow` rules and its performance gates.

## 9. Tests

Per CLAUDE.md "What to test": behaviour and text safety. No test pins a design value (symbol
name, rule width, padding, colour, animation) or greps source. AA contrast, 44 pt targets and
Reduce Motion behaviour are fine to assert. The owner's simulator review checks the look.

**Text safety (the most important)**

- Toggling a drawn checkbox changes exactly the 3 marker characters, on LF, CRLF and BOM files,
  and a stale render is refused (extend the existing toggle tests to the attachment form).
- Rendering a document with front matter, tables and checkboxes leaves the document text
  byte-identical.
- The front matter header's `.sourceSpan`, the table rows' spans and every checkbox range map
  back to the right source on LF, CRLF, BOM and CJK fixtures.
- Copy from a table scroll box, and Select All + Copy across a wide table, give the table's
  cell text (no hidden or doubled rows).

**Front matter**

- `title` / `date` / `author` read from LF, CRLF and BOM files; quoted values; missing keys; an
  empty block; an unclosed block (not front matter); a `---` later in the file stays a rule.
- The renderer and Writing Tools protection agree on the range (one helper, one test over both).
- The new block case is classified in `MarkdownStructureInventoryTests`.

**Tables**

- The number rule: a column of numbers right-aligns; one non-number cell, or any colon in its
  delimiter cell, keeps it as written.
- Rows never wrap: a long-cell row lays out as one line fragment at 320 pt (extends
  `testLongTableCellLaysOutAtNarrowWidth`).
- A table wider than the column gets a scroll box; one that fits does not; a width change moves
  a table between the two.
- On paper, a wide table scales down to fit the page width, and wraps cells only below the
  floor; no cell text is lost or repeated in either case (word multiset check, as
  `ExportParityTests` does).

**Line focus**

- Band geometry (pure): N lines from the top line, whole fragments only, the snap target on a
  line top, mixed line heights, the last line reachable, an empty document.
- Old saved profiles decode with Line focus off.
- Only Read draws it: entering Write or Preview removes it.
- Placing the band costs one screen on 1 MB (a ratio gate beside
  `testReadOverlaysDoNotForceWholeLayout`).

**Word highlight**

- The spoken text with the map equals today's spoken text for the whole extractor corpus,
  except front matter: it speaks the title, then date and author, and never a hidden key.
- Each spoken word maps to the right rendered range in prose, links, emphasis, lists,
  blockquotes, callouts, tables, CRLF, BOM and CJK; repeated words resolve in order; skipped
  blocks map to nothing.
- A Write-mode start (selection, caret) maps through its base offset.
- After a text change mid-reading, nothing is highlighted.
- `FakeSynthesizer` models the shipping callbacks: will-speak per word, pause at a word
  boundary, stop delivering finish (CLAUDE.md, read-aloud invariant). A stopped utterance's late
  will-speak callbacks are ignored.
- Scrolling by the reader stops following; resuming brings the spoken line back.

**Mac speed**

- After `apply` on 1 MB with code near the end and the page at the top, a draw and a hit test
  do not lay out the whole text (`firstUnlaidCharacterIndex` well short of the end), and cost a
  ratio below a full layout. Same shape as the iPhone gate. Debug runs slower than shipping, so
  it is a ratio, never a wall-clock ceiling.
- Windowed pills equal the whole set for the characters in the window (the iPhone's
  `testWindowedOverlaysMatchTheWholeSet`, for the Mac).

**Render golden and parity**

- `RenderGoldenTests` changes (checkboxes, tables, front matter). Re-record it in its own
  commit, with before and after screenshots, per CLAUDE.md.
- `ExportParityTests` (`mac-expected.json`) is re-recorded in its own commit: PDF and print now
  carry the new checkboxes, header and tables.

**Front matter consumers**

- Title equal to the first heading shows once; different, both show.
- The outline lists the title first only when no heading matches it.
- Quick Look's hand mirror agrees with the renderer on the header (same corpus, as
  `BackslashMathDelimiterTests` does for math).
- A date that parses is shown as a medium date; one that does not is shown exactly as written.

## 10. Decided (Claude's calls, for Carlos to review)

Settled 2026-11-27. The body above already follows each one.

1. **Export and print.** PDF and print use the new checkbox, header and table look. HTML export
   stays one-to-one with the source (no change). On paper a wide table cannot scroll, so it
   scales down to fit the page width, down to a floor; only below that floor do cells wrap.
2. **Read aloud and front matter.** It speaks the header as shown (title, then date and author),
   not the raw YAML.
3. **Title and first heading.** If the first heading's text equals the title, it shows once (the
   header). Otherwise the header shows, then the heading.
4. **Outline and Quick Look.** The outline lists the front matter title as its first entry when
   no heading matches it. Quick Look mirrors the header by hand, as for its other rules.
5. **Date format.** The system's medium date in the app's language ("Nov 20, 2026"). A date that
   does not parse shows exactly as written.
6. **Listening.** Line focus is on and follows the voice.
7. **Mac resume following.** Any read-aloud control, or a Follow action among the read-aloud
   controls, brings the page back to the voice.
8. **Increase Contrast and Line focus.** The grey outside the band is lighter (less dimmed), so
   the surrounding text stays legible. The band is unchanged.
9. **Number columns.** Every non-empty cell is a number: an optional sign, digits with the
   locale's grouping and decimal marks, an optional `%`, or a leading or trailing currency symbol.
10. **Mac click in Line focus.** A click moves that line into the band, like the iPhone tap.
