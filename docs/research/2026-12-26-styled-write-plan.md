# Plan: Write looks like Read (draft, 2026-12-26)

Status: talked through with Carlos and mocked up. Not approved, not built.
Mockup: `docs/mockups/2026-12-26-styled-write/index.html`.

## Problem

Write shows every line at the same size and weight, with Markdown symbols as dark as the text. The
real page (font, heading sizes, callouts, tables) only shows in Read. You write in one look and
read in another, so you keep switching to see how the note looks.

## Decided with Carlos

- Write uses the chosen font, size, spacing and heading sizes, so it looks like Read.
- Markdown symbols stay visible in a light gray, in the style of iA Writer. They are never hidden
  near or away from the cursor (no Obsidian/Typora live preview).
- Read stays its own mode: no symbols, nothing editable, nothing changes on a tap. Table grids,
  diagrams, Line Focus, the read-aloud highlight and progress live there.
- Heading styles apply the instant the space after the hashes is typed, with no delay.
- Speed is the line we don't cross. Measure before and after on worst-case notes; if typing or
  opening gets slower, it doesn't ship.
- Any visible change is mocked up and approved before it's built.

## Decided 2026-12-26 (after mockup v2)

- **Tighter page settings**, for Write and Read together: about a 600 px column on the Mac (about
  68 characters), no extra letter spacing, 26 pt lines at 17 pt, half-height empty lines in Write,
  and heading steps +11, +6, +3, +1, +0, +0 pt with more space above a heading than below. One
  shared function gives the heading sizes, so Write and Read can't drift.
- **Front matter in Write folds into one line**, e.g. `Dec 20, 2026 · Sample Writer · survey,
  harbour`. A tap opens the full lines for editing.
- **A table grid** you can tap and type into is wanted, as its own project after this one (a
  separate "Edit table" sheet is the safer shape). Until then: monospaced rows with gray pipes.

## Proposed details (in the mockup, open for review)

- Heading hashes hang in the left margin so the heading text lines up with the body (smaller on
  iPhone, where the margin is narrow).
- Bold, italic, code and link text are styled. Their symbols (`**`, `*`, `` ` ``, `[](url)`, `[^1]`)
  are gray.
- Front matter in Write is a quiet gray block (the alternative is folding it into one line).
- Callouts keep today's quote bar, with `> [!NOTE]` in gray. Code blocks keep a gray box, with the
  fences in gray.
- Tables, phase 1: columns lined up, pipes gray. Phase 2: an editable grid inside Write, with
  "Edit as text" for odd tables.
- Page settings (line length, letter spacing, heading steps) are a separate decision, kept apart
  from this change.

## Known risks

- Mixed font sizes change line heights. Base attributes are applied to the whole document to keep
  layout stable, so opening and restyling large notes may cost more.
- Multi-line constructs (code blocks, callouts, tables) don't fit the line-local analyzer that
  scoped highlighting depends on.
- Change marks, History marks, the highlighter selection, Line Focus and the typewriter/ruler aids
  are drawn per line, and need checking with taller lines.
- Both editors are TextKit 1 (Mac: `LineformEditorLayoutManager`), so one technique serves both.

## Corrections after Fable's review (`2026-12-26-styled-write-plan-review.md`)

- Write already uses the chosen font, size, line height and letter spacing. What's new is
  heading sizes, real bold and italic, the gray symbols, and the front matter, code and table looks.
- The mockup was redone (v2): real blank lines and 30 pt lines, an AA gray, inline hashes on
  iPhone, monospaced tables, the hard cases added, undecided extras removed. The phase 2 table grid
  is dropped from this plan.
- Page settings are decided in the same round, because Write inherits them.
- Order: honest mockup and page settings → "before" speed numbers → iPhone headings-only go/no-go
  build → the rest, one piece at a time.

## Built on iPhone (2026-12-26, branch `styled-write-headings`)

Headings, half-height empty lines and the tighter page, as decided. Choices made while building:
setext headings (`===`/`---` underlines) stay plain text in Write; a bare `#` or `#tag` is never a
heading, so a hashtag doesn't flash large while typed. Empty lines are shrunk at layout time, not
by attribute (speed). Numbers: `docs/notes/styled-write-speed-baseline.md`.

## Built on the Mac (2026-12-27, branch `mac-styled-write`)

The same headings, half-height empty lines and tighter page (600 pt column, ~68 characters). The
per-edit check moved into LineformCore (`MarkdownWriteLineTracker`) and both editors use it. One
heading table for both apps now (+11/+6/+3/+1/0/0), Read included.

## Table grid (approved 2026-12-27, mockup v2, built on iPhone on branch `table-grid`)

Approved: Write keeps the table as text, editable in place. With the caret in a table the writing
bar (above the keyboard, or at the bottom with it down) shows Aa · Edit Table · Tidy; nothing is
drawn over the text. Edit Table opens a native sheet: Cancel / Edit Table / Done, cells to type in,
sideways scrolling for wide tables, + Row and + Column, a long press for insert/delete row and
column. Half height for a short table, full for a long one, always draggable; typing goes full
height so the keyboard doesn't cover rows.

Choices made while building (recorded so they can be revisited):
- Done rewrites the table aligned, as Tidy does; an unchanged Done writes nothing.
- A table with a backtick is not opened in the grid (an alert says to edit it as text); escaped
  pipes are supported, and a typed `|` is escaped.
- A ragged row's extra cells become a real column rather than being dropped.
- Up to 5 body rows open at half height.
- The fade at the right edge in the mockup is the system scroll indicator instead (stock only).
- The sheet is iPhone only for now; the Mac has no Edit Table yet.

Fable round 1 fixes (2026-12-27):
- A `|` in a header broke the table (the shared splitter split on every pipe). Every table reader
  now splits through `MarkdownTableParser.split`, GFM-style: a pipe after an odd run of
  backslashes stays in the cell; the reader sees `|` (backslash dropped, as GFM does, code spans
  too). Tidy and + Column still refuse `\|` and backtick tables (they rebuild rows from the
  reader's text).
- Big tables froze the app (a non-lazy `Grid` of `TextField`s: 200×8 took ~40 s to open, reopen
  hung). Now lazy rows and columns, widths measured once, one live `TextField`. Measured on the
  iPhone 17 Pro simulator (Debug build), main-thread busy time from tapping Edit Table until the
  sheet settles, sheet animation included (`sample`): 40×5 ≈ 440 ms; 200×8 ≈ 510 ms open,
  ≈ 510 ms reopen after Cancel; 249×8 (2,000 cells) ≈ 490 ms; 99×20 before columns were lazy
  ≈ 760 ms. Cost barely grows with rows, so the cap is about typing and Done (both O(cells)), not
  opening: **2,000 cells** (`SelectionController.tableEditorCellLimit`). Bigger tables get "This
  table is too big to edit here / Edit it as text in Write."
- Long-pressing the cell being typed in showed the text menu and the row/column menu together.
  The row/column menu is now only on cells not being edited.
- Done when the table changed under the sheet (a reload from another device) used to close the
  sheet and lose the edits. Now it writes nothing and keeps the sheet up with an alert: Copy Table,
  Discard Edits, Keep Editing.

Fable round 2 fixes (2026-12-27):
- A letter typed straight after Return was lost: Return swapped which cell was a `TextField`, and
  the new one took focus a moment later. Now one `UITextField` (`CellTextField`) lies over the
  edited cell and Return moves it inside the key press. Second bug found while proving it: on the
  20-column table, during a fast run of Returns SwiftUI called `updateUIView` with a cell from a
  few keys back as the grid scrolled to column 1, and the field jumped back; the field now owns
  its cell and SwiftUI moves it only on a tap. Autocorrect was off in Write but on in the field
  and swapped a cell's word on Return; off now, with smart quotes and dashes.
- Proof, simulator, Return + letter with no delay (simctl typing, one burst each): 3×4 table
  12 cells and 13 cells from the header; 20-column table 45, 60 and 42 cells, wrapping rows
  2–3 times. Every typed letter was in the right cell in the file after Done (all 1,980 cells
  checked). Unit test: `testEditTableReturnMovesTheFieldBeforeTheNextKey`.
- VoiceOver: every cell has the row and column actions as custom actions (no long press needed);
  activate edits the cell; the field is labelled "Column, row n".
- Largest Dynamic Type (AX5) and dark mode checked on the simulator: cells scale, columns cap at
  320 pt, + Row / + Column no longer wrap to four lines (capped at the first accessibility size).
- Undo after Done: one undo puts the whole table back byte for byte; redo puts the edit back.
- Fable round 2 review (5293d56..4cacd4c), fixed: the splitter's comment now says why it is
  scalar-based (a `|` followed by U+0301 / U+200D / U+FE0F stays a boundary, as GFM, the analyzer
  and Tab treat it), and `MarkdownTableEditing.row` puts no space before a cell that begins with a
  joining mark (one extra trailing space instead, so caret arithmetic holds). + Row and Tab off
  the end measured `\|` cells as read and padded one short per pipe; widths are now as written.
  Autocorrection and smart quotes/dashes are off in cells (owner's coordinator call: a cell keeps
  exactly what was typed; checked `Anaq` and `"x" -- it's` land unchanged). The cell being edited
  is in the accessibility tree once (the field; its `Text` is hidden), checked in the dump.

Fable round 3 fixes (2026-12-27):
- Text loss: the Edit Table writer escaped pipes Character by Character, so `|` + U+0301 (or
  U+200D, U+FE0F) got no backslash while the splitter (scalars) still cut there: Done made a
  2-cell row 3 cells and Tidy then dropped one. `escape`, `unescapePipes`, Tidy's refusal check
  and the written-width count now all walk unicode scalars, as `split` does. Tests: the exact
  case, and a seeded run of 400 random tables (cells from pipes, backslashes, U+0301, ZWJ, VS16,
  CJK, emoji) where write → read gives the same cells and Tidy changes nothing.
- VoiceOver listing the edited cell twice (correcting the round 2 note above: the simulator tool
  I checked with drops hidden elements; XCUITest and AXe still listed the cell button).
  `.accessibilityHidden` only flags the element, and the lazy row kept the element it first built
  even when the cell switched to none. The cell under the field now has no element
  (`accessibilityRepresentation { EmptyView() }`) and its row is rebuilt when the field enters,
  leaves or moves within it. UI test `testEditTableListsTheEditedCellOnce` (fails before, passes
  after) also audits the sheet; the nav bar's own Cancel/Done are excepted from the Dynamic Type
  check (UIKit caps them and shows the large content viewer).
- Proof: fast typing with Return still lands every letter (3×3 table 9 cells; 20-column table
  40 cells over two rows, all 1,980 cells checked).

Fable round 4 fixes (2026-12-27): no text loss found (37,061 random round trips). The audit's
Dynamic Type exception now covers only the Edit Table sheet's Cancel and Done, not every nav-bar
button. `looksLikeRow` and `isDelimiterRow` look for the pipe scalar by scalar, like `split`
(test: a row whose only pipe carries a combining mark).
