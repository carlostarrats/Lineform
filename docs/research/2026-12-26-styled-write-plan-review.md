# Review of the styled Write plan

**Date:** 2026-12-26
**Reviews:** `2026-12-26-styled-write-plan.md` and `docs/mockups/2026-12-26-styled-write/index.html`
**Status:** Review only. Nothing built, nothing changed. Read from the code and docs; no build or
test was run for this review.

## Verdict

"Styled source with gray symbols" is the right direction. The text on screen stays exactly the
text in the file, so History, change marks, AI ranges, Find, spell check, VoiceOver, export, print
and Quick Look keep working on the same characters. Hiding symbols would have put all of those at
risk.

The plan is not ready to build, though. It has one wrong fact, the mockup shows several things the
real editor can't or won't look like, and four technical problems are missing from "Known risks".
None of them kills the idea. Each needs a decision or a small test build first.

Two facts to correct before anything else:

- **Write already uses the chosen font, size, line height and letter spacing**
  (`MarkdownTextStyle.baseAttributes`). What is new is narrower than the plan says: heading size
  and weight, bold and italic, lighter symbols, hanging hashes, and the front matter, code and table
  treatments.
- **The Mac editor is TextKit 1, not TextKit 2.** `LineformTextView` builds a
  `LineformEditorLayoutManager` (an `NSLayoutManager`), and `editor-behavior.md` says the selection
  measuring is "TextKit 1 on both platforms". This is good news: one technique serves both apps.

---

## Top problems

### 1. The mockup is tighter and tidier than the real editor will be — blocker (for approval)

Carlos would be approving a look the build can't match. Four gaps:

- **No blank lines.** The mockup's sample has no empty lines between blocks. Real Markdown has one
  between every paragraph, and in Write an empty line is a full-height line. The real page will be
  much looser than the mockup and will not match Read's spacing.
- **Line height.** The mockup uses CSS 1.5 (25.5 px lines). The usability review measured the app's
  "1.5" at about 30 pt lines. Looser again.
- **Tables.** The mockup lines up columns in a proportional font from rows that are not padded
  (`| East quay | 6 | Good |`), and draws the `|---|` row as dashes. A text view can't do that
  without changing glyph widths across several lines. It is not a "phase 1" job.
- **Things nobody decided:** done tasks struck through and grayed in Write; front matter in a
  smaller font; the hashes at 12 px on iPhone; the mode switch as a cross-fade where the lines stay
  put (heights differ, so they won't); Preview shown as a third button that just shows Read.

**Fix:** redo the mockup with a real note (blank lines, the app's real line height, a wrapped
heading, H4 to H6, a nested list, a `#` comment inside a code block, a CJK paragraph). Show tables
as plain rows in a monospaced font with gray pipes. Then approve.

### 2. Comment lines inside code blocks and front matter would become giant headings — blocker

`MarkdownRangeAnalyzer` doesn't know about fences. Today `# install deps` inside a shell block only
gets a gray `#`, which is harmless. With heading sizes it becomes a 28 pt bold line. The same goes
for `# comment` in YAML front matter. Agents write both all the time.

Knowing "am I inside a fence" needs state from earlier lines, which is exactly what the rule
"`MarkdownRangeAnalyzer` stays line-local" forbids, because scoped highlighting depends on it.

**Fix:** keep the analyzer line-local. Add a separate, small index of fence and front-matter line
ranges, kept up to date edit by edit the way `EmbeddedImageFoldIndex` is (in `processEditing`,
re-reading only edited lines). Use `MermaidFence.openingMarker`/`isClosingFence`, never a toggle.
The block styler asks the index; the analyzer never does.

One more decision inside this: **an unclosed fence.** By the Markdown rules, typing ` ``` ` turns
everything below into code until you type the closing fence. Every heading below would shrink, then
grow back, each time you start a code block. Recommend that Write only un-styles headings inside a
*closed* fence.

### 3. Heading sizes can't be "visible window only", and "instant" breaks a written rule — blocker (design)

Today the base look covers the whole note and colours are added only near the screen. Two things
follow:

- **Heading sizes must cover the whole note.** If they were applied only near the screen, each
  heading would grow as it scrolled into view: the page would shift under the reader, the scroll bar
  would wobble, and outline jumps and the Write ⇄ Read place-keeping would land in the wrong spot.
  So block styles (heading, code block, front matter, list indent) are whole-note; inline styles
  (bold, italic, link, code span) can stay near-screen as they are now.
- **"Applies the instant the space is typed" conflicts with** the rule "per-keystroke edits …
  never … a synchronous re-highlight". The Mac's colour pass waits 0.25 s on purpose (measured
  caret trail, 2026-07-05); the iPhone has the same delay. Instant styling needs a new, narrow
  pass: restyle the caret's line only, only when its kind changed (body → H2, H2 → body), skipped
  while an input method is composing or a Writing Tools session is running. Write this down as a
  deliberate exception in `editor-behavior.md`.

Related traps in the same code:

- **Every whole-text path resets the note to the base look.** `applyWholeTextReplacement` (every
  formatting command, Replace All), reload, `setDocumentText`, History steps and the AI overlays all
  write `baseAttributes` over everything, then restyle. Each one must put heading sizes back in the
  same step, or ⌘B makes every heading collapse and re-grow. Route them all through one function.
- **The styling hook must sit at the text storage**, so paste, undo, dictation, autocorrect, AI
  accept and History all pass through it. A hook on typing alone will miss some.
- **Typing attributes.** Both apps set `typingAttributes` to the base look. New letters typed in a
  heading must take the heading's look, or each one flashes small first.
- **iPhone:** any attribute write makes `UITextView` re-measure to the end of the text
  (`editor-behavior.md`, embedded pictures). Write only what changed, through the existing
  `AttributeSink`, and add headings to the "style before handing to the view" step at open.
- **The worst case moves.** Today's fixtures put the caret at the *end* (worst for laying out
  everything above). A height change is worst at the *top*, with a thousand headings below.

### 4. Three definitions of "a heading" disagree — important

- Analyzer: `^#{1,6}(?=\s)`. No leading spaces allowed; `\s` matches a full-width space.
- `MarkdownHeadingParser` and `MarkdownHeadingEditing.classify`: up to three leading spaces; space,
  tab or end of line after the hashes.
- Read also draws setext headings (`Title` over `===`); the analyzer never will.

Today the difference only changes a colour. With sizes, Write would show a heading where Read shows
a paragraph, and the reverse. `#　見出し` (full-width space, common with a Japanese keyboard) is the
case most likely to be seen.

**Fix:** Write's heading test is `MarkdownHeadingEditing.classify`'s shape (not `heading(in:)`,
which returns nil for `"## "` and would break instant styling). Decide and write down that setext
headings stay plain in Write. Bold and italic must come from `MarkdownInlineSyntax`, the one
emphasis definition, not a new regex.

### 5. "Light gray" breaks the contrast rule — important

The rule: every reader ink goes through `Theme.readableInk` and meets AA on the page. The mockup's
gray is about 2.4:1 on white and about 3.4:1 on its dark page. AA is 4.5:1. Today's marker ink is
dark, near 9:1.

The gray also covers real content, not just symbols: the URL inside `](…)`, front matter keys and
values, `[^1]`, the language after a fence, table pipes. And the mockup's two fixed grays ignore
the real themes and the five page tints.

**Fix:** pick a gray that passes AA (the mockup's "soft" gray, about 4.7:1, is close to the floor),
derived per theme through `readableInk`. Or record a deliberate exception for pure symbols only
(`#`, `*`, `` ` ``, `>`, `|`) and keep everything that carries meaning at AA. Low vision, High
Contrast and Increase Contrast should put symbols back to full ink.

### 6. Hanging hashes: buildable, but not as mocked, and not on iPhone — important

- **How it has to work.** TextKit 1 has no negative indent. The way to hang is: give every
  paragraph a left indent the width of a gutter, widen the text column by the same amount so body
  text stays where it is, and give each heading line a smaller first-line indent
  (gutter − width of its hashes and space). The hashes stay real characters, so the caret, selection
  and deletion just work. Wrapped heading lines line up with the text.
- **What it touches.** The base paragraph style for the whole note; the Mac's quote indent
  (`quoteParagraphStyle`), quote bars, the column-width animation, the embedded-picture chip and
  pill, the AI review overlays (they copy the editor's insets). Don't put the gutter inside
  `MarkdownTextStyle.baseAttributes` or `paragraphStyle`: `MarkdownPreviewRenderer` uses both, so
  Read, PDF, print and slides would shift.
- **iPhone doesn't have the room.** The side margin is 20 pt (`onPhone` halves 40). `## ` at 12 pt
  is about 20 pt wide; `###` and deeper run off the screen. The mockup only shows H1 to H3. The
  left edge is also where the system back-swipe and selection handles live, and where the usability
  review wants a swipe to open Files. Tiny hashes at the screen edge are hard to tap.
- **Mac narrow cases.** Split, a narrow window, or a 40 pt margin: `######` at 17 pt is about
  60 pt.

**Fix:** iPhone keeps hashes inline in gray (the heading text shifts right; simplest, same code
path, nothing clipped). Mac hangs when the margin has room and falls back to inline when it
doesn't. Show both in the mockup.

### 7. The speed gate has no numbers and the Mac has no test for it — important

"If typing or opening gets slower, it doesn't ship" can't be passed as written: any added work is
slower by some amount. And the Mac has nothing like the iPhone's budgets:
`LargeDocumentPerformanceTests` uses small fixtures, measures a whole-note highlight, and (per
`editor-behavior.md`) never measured the real typing path. There is no CJK speed fixture on either
app.

**Fix:** see "How to measure the speed gate" below. Record "before" numbers on main first.

### 8. Phase 2 table grid doesn't belong in this plan — important

An editable grid inside the editor is a second project as large as this one. It needs views
embedded in a text view, with caret, selection, undo, Find, input methods, History ranges, change
marks, the AI structure guard and VoiceOver all crossing the boundary. Table Reformat already
refuses tables with `\|` or backticks, which shows how fragile writing tables back is.

**Fix:** take it out. Phase 1 becomes monospaced rows with gray pipes, lined up when the writer
has run Reformat. If a grid is wanted later, a separate "Edit table" sheet that writes back on Done
is far safer than a grid inside the text.

### 9. The selection and change-mark strokes will be the wrong height on headings — important

`HighlighterSelectionLayout` sizes each stroke from the font at the first selected character of the
line. On a heading that is the small gray hash, so a 28 pt line gets a 17 pt stroke (the cap is
1.45 × that text height). Orange change marks, the held AI passage and the read-aloud word use the
same code.

**Fix:** size the stroke from the tallest font in the selected run. Check
`HighlighterSelectionDrawingTests`.

### 10. Order: this is the costliest fix for one of four problems — important

The usability review named four things. Styled Write answers one (Write and Read are two worlds)
and is the riskiest. The other three are cheaper and closer to "make reading better": launch into
the last note, Read hiding its own controls and remembering the place, and the page defaults.

Page settings are not really separate: styled Write inherits them. Heading steps (+11, +3, +2,
+1), the loose line height and the paragraph gap all show in Write the moment this ships. If they
change afterwards, Carlos reviews the look twice.

**Fix:** decide page settings first, or in the same round. Share one function for heading steps so
Write and Read can never drift.

---

## The rest

**Technical, smaller**

- **New token kinds.** Bold, italic, footnote or front-matter tokens are new `MarkdownTokenKind`
  cases. `MarkdownStructureInventoryTests` requires a protection rule for each, and
  `MarkdownSpellCheckRegions` suppresses spelling by token kind, so a careless new kind turns spell
  check off over prose.
- **Bold near the screen only.** Bold is wider, so a paragraph can re-wrap when it scrolls into the
  styled window. Code spans already do this today, so there is precedent; watch for scroll jitter in
  bold-heavy notes.
- **List wrap.** Read hangs wrapped list lines under the text; Write wraps to the left edge. The
  plan doesn't say which. Hanging needs a per-line indent measured from the marker, which is another
  whole-note style. Two-space nesting is about 9 pt in a proportional font, so nested lists barely
  step in. Decide; leaving lists as they are is a fair phase 1.
- **AI review overlays** (`AIReviewTextView`, iPhone `AIReviewOverlay`) restyle through the shared
  styler, including a line-snapped incremental path. They must get the same block styles or
  headings shrink when a review opens. `testIncrementalPresentDrawsWhatAWholePresentDraws` guards
  this.
- **Front matter as a block** needs `frontMatterRange` (it sits at the top, so it is cheap) and BOM
  handling. The usability review recommended the fold instead, and the fold mechanism already
  exists for pictures. Open decision, as the plan says.
- **Code block box.** A drawn background per visible fence, from the fence index in problem 2.
- **Typewriter mode and keyboard.** A line that grows re-centres the page; on iPhone it can grow
  under the keyboard. Test the transition, three times in a row, keyboard up.
- **Mac layout.** The Mac editor doesn't use non-contiguous layout and calls whole-container
  `ensureLayout` in several places. More styled runs make those a little dearer. Measure.

**Checked and fine**

- **Export, print, PDF, Quick Look:** unchanged. Print and PDF render like Read whatever the mode,
  HTML export is built from the source, Quick Look has its own styling. The only way to break them
  is editing `baseAttributes`/`paragraphStyle` (see problem 6). The render golden would catch it.
- **VoiceOver:** the text is unchanged, so the editor's value and the heading rotor are unchanged.
  Keep the "no SwiftUI accessibility modifiers on the editor" rule.
- **Dynamic Type:** document text follows the reading profile, not Dynamic Type, by design. No
  change.
- **Find & Replace highlights, read-aloud word, Reading Ruler:** measured from the laid-out line,
  so they follow taller lines. (Replace All is covered in problem 3.)
- **Cross-mode place-keeping:** anchored on characters, not heights. Fine.
- **History and change marks data:** keyed on text edits, not looks. Only the drawing height needs
  care (problem 9). History's receded ink is colour only.
- **Line Focus:** Read only today. Not affected.
- **CJK fonts:** Read already draws bold and large headings with CoreText's own fallback. Keep the
  "no static cascade list" rule; `CJKFontFallbackTests` covers it. CJK has no italic face, so
  italic will look synthetic or unchanged; that matches Read.
- **Line endings and BOM:** no text is written, so nothing new, provided line splitting uses
  `markdownSourceLines` and never `CharacterSet.newlines`.

**UX decisions still open**

- **Caret and hashes.** With real characters: Home goes before the hashes, deleting the space
  after them turns the line back into body text, triple-click takes the hashes too. This matches iA
  Writer. Say so in the spec so nobody "fixes" it.
- **The jump.** Typing `## ` moves the hashes into the margin and the caret left. Turning an
  existing long paragraph into a heading reflows all of it at once. Expected, but show it in the
  mockup.
- **Preview.** On iPhone it becomes the styled editor stacked on Read: two near-copies. Recommend
  dropping it there (the usability review said the same). Keep Split on the Mac, where it still
  shows what Write can't: diagrams, math, pictures, table grids.
- **What Read is for now.** Symbols gone, tables, diagrams, math, pictures, working checkboxes,
  read-aloud, Line Focus. Still clearly worth a mode. Say this in the plan.
- **Presets.** Dyslexia (wide letters; a +11 heading wraps early on iPhone), Low vision (large
  sizes; symbols need full contrast), JetBrains Mono. Add them to the mockup's checks.

---

## How to measure the speed gate

**Where.** iPhone: extend `PhonePerformanceBudgetTests` and `StylingPerformanceTests`, record in
`docs/notes/iphone-performance-baseline.md` (release plan, quiet simulator). Mac: add the same
budgets to the hosted plan, since they need a real window. Keep
`MarkdownSpellCheckPerformanceTests` and `ScopedSyntaxHighlightingTests` green.

**Fixtures, at the worst case.**

- The existing 1 MB corpus (about a thousand headings).
- Heading-dense: every other line a heading, 1 MB.
- 1 MB Chinese and 1 MB Japanese, including an input-method composition on a heading line.
- CRLF with a BOM.
- A note with a 6 MB embedded picture.
- A ` ``` ` typed at the very top of the heading-dense note.

**Rows.** Caret at the end and at the top for each:

| Row | Budget |
|---|---|
| One keystroke in body text | within 10 % or 0.5 ms of before, whichever is larger |
| One keystroke inside a heading | same as body |
| Typing `## ` on a line (the instant restyle) | under one frame: 8 ms Mac, 16 ms iPhone |
| Open 1 MB to first screen | within 10 % of before; still lays out the first screen only |
| ⌘B and Replace All | within 15 % of before |
| Theme or font-size change | within 15 % of before |
| Read → Write | within 10 % of before |

Keep the existing ratio gates (a keystroke at least 4× cheaper than a whole-note pass). Finish with
a typing video on Carlos's iPhone and a frame check, because the simulator hides hitches.

---

## Recommended order

1. **Fix the plan's facts and redo the mockup honestly** (problem 1), with the AA gray (5), inline
   hashes on iPhone (6), monospaced tables (8), and no phase 2 grid.
2. **Decide page settings in the same round** (10): heading steps, line height, paragraph gap.
3. **Record "before" speed numbers** on main, adding the Mac budgets and the new fixtures (7).
4. **Small test build on iPhone first, headings only**: the fence index, whole-note heading sizes,
   the instant one-line restyle. Measure against step 3. This is the go / no-go for the whole idea,
   and it is the cheapest way to feel the jump for real.
5. **If it passes:** one heading definition (4), the selection stroke (9), all whole-text paths
   (3), the AI overlays, then the Mac with the hanging gutter.
6. **Then inline styles** (bold, italic, lighter symbols), then front matter and the code block
   box, then monospaced tables.
7. **Alongside, independent and low risk:** launch into the last note, Read hiding its controls,
   remembering the place. They don't wait on any of this.
