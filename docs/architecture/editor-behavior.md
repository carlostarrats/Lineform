# Editor behavior

Live reload, scoped syntax highlighting, save-state reporting, view modes, speech, and reading-position restore.

Extracted from `CLAUDE.md` so the always-loaded file stays scannable. Content is verbatim —
these are the same load-bearing notes, not a summary. Read this file before changing anything
in this area.

- Live reload: an open document refreshes from disk when its file changes externally (e.g. an agent rewrites the `.md`), on clean documents only, debounced, preserving scroll and mode, with a quiet "Updated" status. Implemented as a dedicated `NSFilePresenter` (`Lineform/Documents/DocumentReloadController`), not on the value-type `FileDocument`. Documents with unsaved edits defer to standard behavior — never clobbered. **Background-tab reconcile (load-bearing, do not remove):** there is ONE `DocumentReloadController` per window and it watches only the ACTIVE tab's file — background tabs are unwatched. So `activateSelectedTab` reconciles a **clean** incoming tab with disk (`reloadController.fileDidChange()`, guarded on `!isEdited`) right after re-registering the watcher: without it, switching to a clean background tab whose file was rewritten externally would show the stale in-memory snapshot and the next keystroke would autosave over the external rewrite (silent data loss). A **dirty** incoming tab is deliberately left untouched (its unsaved edits win, mirroring the `.ignoreDirty` policy). `register`'s new-URL branch does NOT reconcile on its own (it blesses the passed `syncedText` as the baseline), which is why the reconcile is triggered explicitly at the call site where clean-vs-dirty is known.

- Markdown syntax highlighting and range analysis. Write-mode highlighting is **visible-window-scoped** for large-doc typing performance (`Lineform/Editor/MarkdownSyntaxHighlighter.swift`, Task 2 / `docs/superpowers/specs/2026-07-05-scoped-syntax-highlighting-design.md`): `highlight(...tokenScope:)` applies base attributes (font/paragraph-style/kern/color) to the **whole document** — this is what keeps off-screen layout/line-height stable and MUST stay whole-doc — but colorizes tokens only within a scope, and `refreshTokens(scope:)` re-tokenizes just the visible window (+`highlightMargin`, line-snapped) on each typing pause and on a coalesced scroll-settle (`LineformTextView.refreshVisibleTokensAfterScroll`, skipped during IME marked text). This is only safe because `MarkdownRangeAnalyzer` is **strictly line-local** (no cross-line token state — every regex, incl. the newline-excluded link regex, matches within one line); a line-snapped window is therefore byte-identical to a whole-doc pass and needs no fenced-block state scan. **If you add a cross-line construct to the analyzer, scoped highlighting breaks — keep it line-local or rework the scoping.** No enclosing scroll view (tests) → whole-document fallback, so existing highlighter tests stay byte-identical. **Image links** `![alt](path)` are colored in Write mode too (`MarkdownRangeAnalyzer` `imageRegex` → `.imageText`/`.imageDestination` tokens → `NSColor.linkColor`): the alt **and** the path go link-blue (unlike ordinary links, whose path stays the muted marker gray) because image links commonly have an empty alt (`![](path)`) where the path is the only visible content. `linkRegex` carries a `(?<!!)` lookbehind so an image and a plain link never double-match the same span; both regexes stay newline-excluded (line-local).

- Save-state status bar: the bottom editor status bar (hidden in Read mode) communicates save state so users never have to assume autosave happened. The metadata — word count, character count, and `Last save: …` time — is **always grey**; only *added* status words carry color. Two parts of it are locale-dependent (detail in `app-integration.md`'s Localization section): the word count is **suppressed** for predominantly-CJK text, leaving characters only, because the alphanumeric-run count degrades to a sentence count where there are no interword spaces; and the timestamp is rendered with `Date.FormatStyle` rather than a fixed pattern, so it follows the reader's clock and month conventions. An untitled/never-saved doc shows red **"Not saved yet"** in the main text (the counts stay grey); an established doc with pending edits shows amber **"Unsaved changes"** in the left indicator slot; a real write flashes green **"Saved"** (manual ⌘S / Save As) or **"Autosaved"** (autosave), fading after ~4s; an external disk reload keeps its pre-existing green **"Updated"** + `arrow.clockwise` flash. Logic lives in `Lineform/Editor/EditorStatusPresentation.swift` (`EditorStatusFormatter.indicator(...)`, `MetadataSegments`, `EditorStatusIndicator`/`Flash`, and `EditorStatusColors`). Dirty state = live `document.text` ≠ the last-written text tracked in `DocumentSaveStatus` (untitled docs are never "dirty" — they're "Not saved yet"). Only real writes (`fileWrapper` → `DocumentSaveStatus.recordWrite`) flash green; **load and external reload deliberately call `markSaved`, not `recordWrite`, so opening/reloading never flashes "Saved".** Manual vs. autosave is classified by a short-lived intent flag set by a ⌘S/⌘⇧S `NSEvent` local monitor (`ManualSaveIntentMonitor`) and the Save As menu button — pure observation that never touches the save machinery; a rare mouse-clicked menu **Save** may fall through as "Autosaved". The red/amber/green colors are appearance-specific (`dark:` selects the variant) and must clear WCAG AA against **every** `Theme.builtIn` background — enforced by `testStatusStateColorsMeetAAAgainstEveryThemeBackground`; if you retune a color, keep that test green.

- **⌘E** toggles Write↔Read (2026-07-18, matching Obsidian's edit/reading toggle): from Write it goes to Read, and from **either** Read or Split it goes to Write (`EditorDisplayMode.toggledWriteRead`, `Packages/LineformCore/Sources/LineformCore/Editor/EditorDisplayMode.swift`) — a stateable two-way flip, not a 3-way cycle. It drives the **existing** mode-switch seam (the same `LineformDisplayModeMenuState`/`setDisplayMode` notification path the toolbar segmented control and the View-menu Mode picker already use), so all three stay in sync automatically. Split has no keyboard shortcut and stays toolbar/menu-only by design. See `docs/superpowers/specs/2026-07-18-view-mode-keyboard-shortcut-design.md`.

- Cross-mode reading-position restore (2026-07-18): switching Write ↔ Read ↔ Split keeps the reader's place instead of jumping to the top, so toggling to compare source vs. rendered is useful. Mechanism: the renderer tags **every** rendered run with a `.sourceSpan` (the SOURCE `NSRange` it maps back to — a single source line for prose/heading runs from `appendLines`, or the WHOLE source span of a multi-line block for non-`.lines` blocks in `render`; a full rendered→source map, finer than `.headingSourceRange`). Both surfaces already report their top-of-viewport position via `onVisibleTopRangeChanged`; the preview now reports the **exact** source offset (from `.sourceSpan`, sub-line precise — it adds the rendered offset within the run, **clamped to the span length** so a position inside a multi-line block can't overshoot past the block, which would mis-restore and bold the wrong outline heading) rather than the nearest heading. Non-`.lines` blocks get their FULL source span (first line start … last line end) via a running `sourceLineCursor` over the block partition (`blockLastLine`), never just the last line. `EditorContainerView.onChange(of: displayMode)` captures that tracked offset (`activeOutlineSourceRange`) and, deferred one runloop tick (the incoming view is created fresh and unsized this cycle), sets the shared `requestedScrollToTopRange`; the incoming Write editor scrolls via `scrollCharacterRangeToTopPersistently` and the Read/Preview view via `MarkdownPreviewTextView.scrollSourceRangeToTop` (maps the source offset back to a rendered position, sub-line precise). **Two load-bearing gotchas, both diagnosed from a scroll trace:** (1) a freshly created Write editor runs its layout-preservation machinery, which schedules a DEFERRED restore pinning the new view to the TOP — it fires a tick or two after the scroll lands and silently clobbers it; cancelling isn't enough (its second pass captured the top anchor locally), so `scrollCharacterRangeToTopPersistently` **re-asserts the target and cancels the competing restores across ~5 ticks**. (2) The explicit jump must bypass `LineformEditorClipView`'s transition lock (`setBoundsOriginBypassingVerticalLock`) or the fresh view's creation lock clamps it to 0. `resetTransientDocumentState` clears `activeOutlineSourceRange`/`requestedScrollToTopRange` **before** a tab switch sets the incoming tab's `displayMode`, so a stale position is never restored into a different document. Restore is exact for plain prose and a close approximation within paragraphs carrying stripped inline markup (source↔rendered sub-line drift; a full char map is the deferred follow-up). **Outline click in Read** no longer force-switches to Write (`jumpToHeading` dropped the `.read → .write` flip): the preview honors the scroll request in place via the same `.sourceSpan` seam.

- **Linked Split scrolling (2026-08-21):** Split starts with Write and Preview physically linked.
  Scrolling either pane moves the other directly from the AppKit bounds notification, in the SAME
  event turn — never through the debounced outline callback or a SwiftUI state round-trip. The
  synchronizer assigns only the source clip view's CURRENT Y directly to the paired clip view. It
  keeps no scroll history and performs no delta derivation, source mapping, proportional conversion,
  glyph query, text layout, animation, or deferred correction.
  Those calculations made rendered blocks appear to reorganize and trail the gesture. A wheel or
  momentum event remains owned only by the pane under the pointer; sending the event to both native
  scroll views creates competing momentum/elasticity states and visible bounce. A lower-right link
  button toggles the link. Unlinking leaves both positions alone; re-linking copies Write's current
  physical Y to Preview once (clamped only to Preview's scrollable bounds), then resumes direct Y
  assignment. `SplitScrollSynchronizer` holds weak
  references to both AppKit text views and uses an application guard while moving the destination,
  so its bounds notification cannot echo back. Split still uses a distinct one-shot request
  binding for EACH pane. While UNLINKED, an outline/mode-restore jump is sent independently to both
  panes; while LINKED, it is sent only to Write and Preview follows Write's physical Y. Sending two
  source-mapped jumps while the physical link is live makes each pane move the other back in turn,
  so the result depends on SwiftUI update order and the editor's deferred restore. Document swaps
  clear both request channels alongside the cross-mode anchor. A mode-switch restore verifies that
  its deferred target mode is still current before publishing, and every request clears the inactive
  mode's channel, so rapid mode changes cannot leave a stale jump waiting for a later view creation.
  SwiftUI can briefly overlap a departing representable with its replacement during a mode switch.
  Each bounds callback therefore carries the concrete source view and is accepted only when it is
  still the synchronizer's connected editor/preview. Both representables also disconnect by identity
  when their synchronizer changes or the view dismantles; a late teardown notification from an old
  pane can never scroll a surviving or newly connected pane.

- Read-aloud / text-to-speech (2026-07-18): **Edit ▸ Speech** submenu (Start Speaking / Pause·Resume / Stop, no default keyboard shortcut in v1) drives a native, offline `AVSpeechSynthesizer` — **no network, no new entitlement**, isolated behind `SpeechController` (`Packages/LineformCore/Sources/LineformCore/ReadingExperience/SpeechController.swift`, an `ObservableObject` state machine — `.idle`/`.speaking`/`.paused` — wrapping a testable `SpeechSynthesizing` protocol) using the **system default voice and rate** (a Reading-Experience voice/rate picker is a deferred follow-up). Speech is never raw markdown: a pure `SpeechTextExtractor.spokenText` (`Packages/LineformCore/Sources/LineformCore/ReadingExperience/SpeechTextExtractor.swift`) walks the same `MarkdownBlockGrouping.markdownBlocks(in:)` used by Read/Preview, strips inline markers (bold/italic/code/link syntax), reads headings/paragraphs/lists/blockquotes/callouts/table cells as plain text and images by their alt text, and **skips fenced code, math, and mermaid blocks** entirely (not readable prose). Since 2026-11-12 it also skips **inline** math (`$…$`, `\(…\)`, and their display forms) via the renderer's own `MathDelimiters.inlineSpans`, so escaped prose such as `see \(note\)` is read as "see (note)" exactly as drawn, and a **code span's contents are spoken verbatim** (never stripped, unescaped, or math-detected) — it had been unescaping them, so `` `\(x\)` `` was read as "(x)". Convert to Plain Text likewise leaves every math span and display block verbatim, delimiters included. See `rendering.md` ("Backslash math delimiters"). Start point: a selection speaks the selection; otherwise it speaks from the caret to the end in Write/Split, or the whole document in Read (no caret there). No spoken-word highlight-follow and no persisted playback position in v1. See `docs/superpowers/specs/2026-07-18-read-aloud-tts-design.md`.

- **Horizontal-inset animation teardown (2026-07-25).** `LineformTextView` animates column-width
  changes on a REPEATING `Timer(target: self)` (`horizontalInsetAnimationTimer`), which retains the
  text view — `deinit` cannot run while one is scheduled, so nothing in `deinit` can be the teardown
  point. Before this fix the timer was invalidated only when the animation converged, so a view torn
  down mid-animation (closing a tab or window, or switching Write → Read, which discards the editor)
  leaked the text view, its layout manager, and the document's text storage, while still running
  layout at 120 Hz on a detached view. **`viewDidMoveToWindow` now ends the animation at its target
  whenever the view leaves its window** — off-screen there is nothing to animate. A watchdog also
  force-ends any run that exceeds its own duration by `horizontalInsetAnimationGracePeriod`: the
  convergence check reads `textContainer?.containerSize` defaulted to `0` while the write it is
  checking is `textContainer?.containerSize = …`, so a missing text container makes the target
  unreachable and the timer would otherwise spin forever. Guarded by
  `LineformTextViewInsetAnimationTests` (verified failing with the teardown removed).
- **`MarkdownPreviewRenderer` is `@MainActor` (2026-07-25).** It builds `NSFont`/`NSColor`/`NSImage`
  and installs an `NSCell`-backed attachment cell (`HorizontalRuleAttachment`), which is main-actor
  isolated — constructing it from a nonisolated context was a Swift 6 warning today and a real data
  race if rendering ever moved off the main thread. Every call site was already on the main actor
  (view code and export), so the annotation changed no behavior; renderer test classes carry
  `@MainActor` to match. Do not "fix" a future isolation warning here by dropping back to
  `nonisolated` + `assumeIsolated` — that would silently permit off-main rendering.

- **List continuation on Return (2026-07-26).** Return after a bullet (`-`/`*`/`+`), ordered item
  (`1.`/`1)`), task checkbox, or blockquote continues the marker; Return on a marker the writer
  left empty clears it and ends the construct. The decision is a pure value type,
  `MarkdownListContinuation.outcome(for:selectedRange:)` (`Packages/LineformCore/Sources/LineformCore/Editor/MarkdownListContinuation.swift`),
  returning `.continue(insertion:)`, `.terminate(clearing:)`, or `nil` for "behave normally" —
  no AppKit, so the whole decision surface is testable without a window. The marker character,
  ordered separator, and leading indentation are preserved verbatim; a continued checkbox is
  **always** `- [ ]` (inheriting `[x]` would silently mark new work done). Ordered items
  **increment only** and never renumber the items below — GFM renders `1. 2. 2.` as 1, 2, 3, so
  the cost is confined to the source text, whereas renumbering would be a multi-line edit that
  has to stay one undo step and hold the caret still. Tab/Shift-Tab indent was deliberately left
  out: it is the only part of the original scope that would REMOVE existing behavior (Tab inserts
  a literal tab) and Tab is a standard accessibility focus key. See
  `docs/superpowers/specs/2026-07-26-list-continuation-design.md`.

  **Four things that are load-bearing, each a real trap:**
  (1) It overrides **`insertNewline(_:)`, never `keyDown`.** `keyDown` fires BEFORE input-method
  handling, so it would swallow Return while a Japanese/Chinese IME commits a composition, and
  would fight the spelling-correction popup. `insertNewline` is only reached once the input
  context has decided the keypress really is a newline.
  (2) The edit goes through the **localized** `shouldChangeText → replaceCharacters → didChangeText`
  path (`applyListContinuationEdit`), **NOT** `applyWholeTextReplacement`, which every formatting
  command uses and which does `setAttributedString` over the ENTIRE document — a full-document
  rewrite on every Return. Copying the nearest formatting command is the obvious wrong move.
  One `replaceCharacters` is also what makes a single ⌘Z reverse the newline and its marker
  together, with no explicit undo grouping.
  (3) It deliberately does **not** re-highlight. `didChangeText` already reaches the delegate's
  `textDidChange`, which schedules the debounced visible-window pass; forcing a synchronous
  `refreshMarkdownHighlighting()` here re-attributes on every Return — the per-keystroke repaint
  measured as the large-doc caret trail on 2026-07-05. The explicit `scrollRangeToVisible` stays,
  because bypassing `super.insertNewline` also bypasses AppKit's own scroll-to-caret.
  (4) Fence/front-matter suppression uses
  **`MarkdownWritingToolsProtection.isInsideCodeOrFrontMatter(location:in:)`**, added for this and
  kept in that file so the fence rules stay in one place. It is NOT `ignoredRanges`: that computes
  every protected region whole-document including a per-line inline-math regex, and measured
  **18.37 ms** on a 730 KB file versus **1.05 ms** for the narrow check — fine for a Writing Tools
  session, far too slow per Return. `MarkdownRangeAnalyzer` cannot answer this at all; it is
  strictly line-local by invariant and cannot see a fence opened on an earlier line. The
  whole-document walk is additionally gated behind a cheap line-local prefix match, so Returns on
  ordinary prose (0.001 ms) never pay for it.

## Front matter on one line in Write (both apps, 2026-12-27)

Write shows the YAML front matter folded to one gray line, "Dec 20, 2026 · Sample Writer ·
harbour, survey" (date, author, tags; else the title; else "Front matter"), mockup
`docs/mockups/2026-12-27-tags-and-front-matter` screen 3. Read is unchanged.

- Layout only, like the picture chip: `WriteFrontMatterFold` (LineformCore) gives the block's
  characters null glyphs (line endings kept), keeps the first line at body height for the drawn
  summary, and lays every later line out 0.01 pt tall (TextKit re-lays a 0-height fragment at its
  natural height). Text storage, the file, undo, copy, Find and spell check keep every character.
- Open or folded: a note opens folded; the app's caret (opening, position restore, a jump) is
  moved past a folded block. The writer's caret (tap, click, arrow keys, VoiceOver) opens it and
  lands at the end of the last key line; leaving the block folds it again. Any edit inside the
  block (including typing its closing `---`) shows it open, so nothing is typed out of sight. A
  whole-text replacement (live reload, a whole-document command) keeps it as it was.
- Only a block that ends in a line break and is at most `maximumFoldedLength` (4,096) characters
  folds: text after the closing `---` on its line, or a `---` rule far down a note that opens
  with one, stays visible, and the per-edit summary work stays bounded.
- Per edit, the block is read again only for an edit at or before its end (or, with none, one that
  could close one), so typing in the body costs nothing.
- Mac: the app marks its own selections with `LineformTextView.performAsAppSelection {}` (never
  guessed from `NSApp.currentEvent`, which stays the last key press during a ⌘] tab switch); a
  click's mouse-up keeps the caret its mouse-down placed. iPhone: the app's selections are
  `selectProgrammatically`; an opened or folded block redraws every overlay drawn by position.

## Styled Write (Mac, 2026-12-27)

Write shows headings at Read's size and weight (one table for both apps and both modes:
+11/+6/+3/+1/0/0 pt, `MarkdownTextStyle.headingSizeBoost`) and empty lines at half height, as on
the iPhone (`docs/architecture/iphone-app.md` § Styled Write has the full rules).

- `MarkdownSyntaxHighlighter.highlight` / `refreshTokens` pass `writeLayout: true`, so the editor
  and the AI review overlay (`AIReviewTextView`) style the same way.
- The per-edit check is LineformCore's `MarkdownWriteLineTracker`, shared with the iPhone.
  `shouldChangeText(in:replacementString:)` announces each edit (`noteReplacing`), a
  `didProcessEditing` observer records it (undo, redo and History edits are "untracked": whole
  check), and `didChangeText` calls `fixWriteLinesAfterEdit` (skipped while text is marked), which
  sets `typingAttributes` only after the storage's `endEditing`. `refreshMarkdownHighlighting`
  resets the tracker: a full pass leaves every line right.
- Empty lines shrink at layout time in `EmbeddedImageFoldLayout`'s `shouldSetLineFragmentRect`
  (`WriteEmptyLineLayout.shrink`); `applyTypography` sets the height. Block Spacing moves it
  (`MarkdownWriteLayout.emptyLineHeight`: a third of a body line at 0, half at the default, a full
  line at the top), as on the iPhone. The AI review overlay's
  plain layout manager uses a `WriteEmptyLineLayout` delegate. Never a paragraph-style attribute
  (Japanese 100× slower).
- Page: `PageDefaults` 1.3 / 0 / 8 and a 600 pt column on the Mac (was 1.5 / 0.5 / 12, 820).
  `ReadingProfileStore` drops a saved theme override equal to the old page
  (`ReadingPreset.pageBeforeTightening`), so an untouched page moves and an edited one stays.
- With no letter spacing the full highlight's kern on large picture payloads is what keeps typing
  beside a 6 MB picture fast (`MarkdownTokenStyler.hiddenPayloadAttributes`): `applyTypography`'s
  base reset removes it, and the full highlight right after puts it back.
- The typing-pause and full passes get the tracker's remembered code blocks
  (`MarkdownWriteLineTracker.protectedRanges(in:)`, passed as `protected:`). Finding them afresh
  costs ~8 ms per MB, which made every Mac keystroke 9 ms on 1 MB (was 0.8).
- An edit counts as announced when the storage's edited range holds the announced edit with the
  same change in length and stays inside the lines the hook checked (newline included). The Mac restyles the rest of a line in the same transaction when it
  becomes a heading, which widens the range; an exact match sent every `## ` to the whole-note
  check (11 ms on 1 MB).
  Unbounded, an announced edit that never happened (a refused keystroke) could vouch for a later
  programmatic edit that removed a fence elsewhere, and the remembered code blocks went wrong
  (`MarkdownWriteLayoutTests.testAnnouncedEditVouchesOnlyForItsOwnLines`).
- The AI review overlays (Mac `AIReviewTextView`, iPhone `AIReviewOverlay`) restyle only the
  decided lines, except when a line the decision touches starts like a fence or `---` (old lines
  in the old text, new in the new, a joined line included;
  `MarkdownWriteLineTracker.touchedLinesChangeBlocks`): then the whole overlay, since headings
  below it change. Only line starts count, so a table's `|---|` row stays incremental (the whole
  restyle is ~680 ms on 1 MB).
- `applyTypography`'s base reset also sets the heading lines (`MarkdownTokenStyler.applyWriteLines`),
  so the full highlight after it changes no line's layout. Without it a font-size change laid
  1 MB out an extra time (Japanese 7.2 s, now 4.7 s, as before styled Write).
- `EmbeddedImageFoldTypesetter` keeps a plain `init()`: a frame change during layout re-enters
  layout, and AppKit makes a second typesetter of the same class with `init()`. Without it a
  font-size change on a 1 MB note crashed. That one has no fold layout and falls back to the
  system rules, which ask the layout manager's delegate.
- `LineformTextView.setFrameSize` returns at once when the request is a fraction of a point under
  the current height (width unchanged): `sizePreservingScrollableDocumentHeight` rounds the height
  up, so it would end where it started. A 23 pt heading at the 1.3 line height leaves the layout
  height at x.5 pt and AppKit sends that request on every key; the scroll-preservation pass it ran
  made typing in a Chinese heading 4.5 ms (now 2.8, was 2.7 before styled Write).
- The remembered code blocks are shifted in place from the first block an edit reaches
  (`MarkdownWriteLayout.shift`); rebuilding the list (a thousand blocks in 1 MB) cost 0.07 ms a key.
- `MarkdownWriteLayout.attributes(for:profile:)` caches its fonts and paragraph styles for the
  profile in use (rebuilt when the profile changes). Building them cost 0.13 ms every pause.
- What styled Write still costs (measured 2026-12-27, `docs/notes/styled-write-speed-baseline.md`):
  0.02–0.05 ms a key while typing, 0.04–0.14 ms on the pause pass (it runs 0.25 s after typing
  stops) for the headings' own fonts, and `## ` re-fonts the one line that becomes a heading.

## Selections that split a character (2026-07-27)

`MarkdownFormattingCommand.apply` aligns its incoming `selectedRange` to composed-character
boundaries (`composedCharacterAligned`) before any command runs, and every command's arithmetic
depends on that having happened.

The reason is a mismatch between two ways of measuring the same text. Every command computes
offsets in UTF-16, but the edit itself goes through `Range(_:in:)`, which returns `nil` for a range
that splits a surrogate pair or separates a base character from its combining mark. The private
`replace(range:in:with:)` helper treats that `nil` as "do nothing" — so the document came back
**unchanged while the command still returned the selection the edit would have produced**. That
selection points past the end of the shorter, unedited text, and `setSelectedRange` raises on an
out-of-bounds range rather than merely putting the caret somewhere odd. Selecting a run that
clipped half an emoji and pressing ⌘B was enough.

Aligning once at the entry point fixes all eight commands rather than each edit site, which is the
point: the `nil` branch is easy to reintroduce one helper at a time. It is also the behaviour a
person expects — a selection that covers half an emoji grows to cover the whole one. A **caret**
(zero length) is only nudged to the start of its sequence, never widened, or a formatting command
would silently turn a caret into a selection.

Found by fuzzing the commands with emoji, non-BMP scalars, and combining marks
(`RobustnessProbeTests`); the per-feature suites had only ever fed them ASCII. Note that the
neighbouring `MarkdownHeadingEditing` and `MarkdownTableEditing` do not need this — they convert
*computed line and block ranges*, which are aligned by construction, never the user's selection.

## Line endings on insert

Lineform never normalises a document's line endings — rewriting them would change lines the writer
never touched and produce a whole-file Git diff. But every insertion used to emit a bare `\n`, so a
Windows-authored file gained LF lines wherever it was edited and ended up MIXED.
`MarkdownLineEnding.inForce(at:in:)` (`Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownLineEnding.swift`) now decides what
to insert, and the four insertion sites use it: plain Return, list continuation, Insert Table /
Tab's appended row, and Reformat Table (which rewrites the table's INTERIOR terminators, so joining
with `"\n"` converted a CRLF table to LF on every ⌃⌘R).

**It reads the LOCAL convention, not a whole-document tally.** This runs on every Return, and a
per-keystroke whole-document scan is the mistake `MarkdownSpellCheckRegions` and
`MarkdownListContinuation` were both built to avoid. Reading the terminator of the caret's own line
costs one line's length — and in a file with mixed endings it also gives the better answer.

**A `hasMarkedText()` guard sends Return straight to `super` while an IME composition is live**, and
it is not theoretical. `insertNewline` is normally unreachable mid-composition — the input context
consumes Return to COMMIT, which is the whole reason this and never `keyDown` is the hook — but that
is a property of the input sources tried, not a guarantee. Driven into a composing state with
`setMarkedText`, the localized edit paths rewrote the marked range out from under the input context:
list continuation produced `- oneか\n- ` and the CRLF path produced `alpha\r\nか\r\n`, writing a line
ending INTO the composition. List continuation has carried that exposure since it shipped; the guard
closes both.

This **is** covered automatically — the earlier claim that it could not be was wrong. The marked-text
API reaches the same state without an input source, so
`testReturnDuringCompositionDefersToAppKitAndLeavesTheCompositionIntact` and
`testListContinuationDoesNotFireDuringComposition` (both verified failing with the guard removed) run
in the default plan. They assert only that OUR paths left no artifact — what AppKit does to a live
composition is AppKit's business and is by definition what every other Mac text view does, so
asserting the resulting string exactly is wrong and was tried and rejected.

`MarkdownTableEditing.locate` also stepped to the next line with `NSMaxRange(line) + 1`, which in a
CRLF file lands on the `\n` still inside THIS line's `\r\n`: `lineRange` returned the same line, the
walk broke immediately, and no table was ever found below the caret — Tab between cells and Reformat
did not work at all in a Windows-authored document. It now steps through the paragraph range, which
includes the whole terminator.

## Line endings in the protection layer

`MarkdownWritingToolsProtection` has its own CRLF handling, separate from the renderer's
`markdownSourceLines(in:)`, because it works on the REAL document text at real offsets and cannot
strip anything. It trims lines with `lineTrimCharacters` (`CharacterSet.whitespaces` **plus `\r`**)
instead: lines are split on `\n`, so the only newline a line can carry is a CRLF's `\r`, and
`.whitespaces` does not contain it. Without that, a Windows-authored file's `$$` never read as a
block delimiter and `---` never opened front matter, so YAML and math were left unprotected —
Writing Tools could rewrite them, the spell checker flagged them, and ⌘1 inside front matter
prepended a heading marker to a YAML key.

**Two implementations must agree.** The whole-document passes trim with `lineTrimCharacters`; the
scoped `CFStringInlineBuffer` walk classifies the same lines through `isWhitespace(_:)`. They are
the same rule written twice for performance, so they move together or not at all —
`testScopedAndWholeDocumentPassesAgreeOnCRLF` is what holds them to it. `\n` is deliberately absent
from the set: a line cannot contain one, and adding it would only make that guarantee less obvious.
`frontMatterRange` accepts `\r\n` on both delimiters while still keying its search off the `\n`
that is present either way.

## Live spell check

Shipped 2026-07-26 (backlog item 2). Design:
`docs/superpowers/specs/2026-07-26-live-spell-check-design.md`. Measurements and the AppKit
probe that decided the shape: `docs/notes/2026-07-26-spell-check-probe-findings.md`.

`configureForMarkdownEditing` turns continuous checking on (from the persisted preference),
autocorrect **off**, and grammar checking **off** — the last two set explicitly, not omitted, so
the omission reads as a decision. The old state was the worst of the four combinations:
autocorrect silently rewrote words while nothing indicated what the checker objected to.

**Suppression.** `checkText(in:types:options:)` splits the incoming range through
`MarkdownSpellCheckRegions.checkableRanges` and calls `super` once per prose sub-range, so a
paragraph containing `inlineCode` still gets its real typos flagged. Suppressed: fenced code,
front matter, math, inline code spans, and link/image *destinations*. Link and image **text is
checked** — it is prose.

**Four things that were paid for in defects:**

(1) **`checkText(in:types:options:)` is the hook, and it is the one AppKit uses for as-you-type
checking** — verified by probe, not assumed. `textView(_:willCheckTextIn:options:types:)` fires
downstream of it, 1:1. Note the delegate method is `willCheckTextIn`, **not** `shouldCheckTextIn`:
the latter compiles, produces only a "nearly matches optional requirement" warning, and is never
called. Its options dictionary is keyed by `NSSpellChecker.OptionKey`.

(2) **Never call a whole-document pass from this path.** `ignoredRanges` is 18 ms at 730 KB and
`MarkdownRangeAnalyzer.ranges(in:)` has the same shape. The first implementation used the
whole-document passes with an `upTo` bound and measured **14.97 ms/call** — it failed the gate in
`MarkdownSpellCheckPerformanceTests`. The shipped version is a single walk that classifies prefix
lines by reading UTF-16 units through a `CFStringInlineBuffer` without allocating; the prefix
contributes only fence and `$$`-block *state*, so the real predicates run only on lines that can
emit a range. 2.26 ms in Debug, ~0.6 ms in an optimized build. Do not read a Debug number as what
users feel. The "~3.6× slower" figure measured for this loop was `-Onone` against `-O`, but the app's
Debug build already compiles at `-O` (the target sets no `SWIFT_OPTIMIZATION_LEVEL`); since the move
into `LineformCore` (2026-11), only the PACKAGE code it calls runs at `-Onone` in Debug, so the
Debug ratio now reads higher than before the move (5.7× → 10.7×) and still differs from an
optimized build (~23×). See
`docs/notes/shared-package-baseline.md` § Task 4.

**The gate is a RATIO, not a wall-clock ceiling (2026-07-27).** It measures `checkableRanges` and
the whole-document `ignoredRanges` back to back in the same run and requires the scoped path to be
at least **4×** faster; it measures **11.7×** (2.18 ms vs 25.45 ms on a developer Mac), and the
14.97 ms naive version it exists to reject would score barely above 1×. Measurement is best-of-N
batches on a monotonic clock, because scheduler preemption on a shared runner can only ever add
time — a mean absorbs one descheduled batch and reports it as a regression.

It began as an absolute 5 ms ceiling, which read ~2.2 ms locally and 5.5–8.4 ms on a GitHub
`macos-26` runner: **four CI failures in twelve runs, none of them a regression.** Raising the
number would have swapped a flaky gate for a blind one. The ratio takes the hardware out of the
question, so it is both stabler and stricter than any number tuned to one machine. **Do not put a
tight absolute ceiling back** — the remaining 30 ms backstop is only there to catch "everything got
slower at once", which a ratio cannot see.

(3) **AppKit provides no Spelling and Grammar menu, and this app replaces the Edit menu.** Nothing
supplies one for free — verified by dumping the live menu over Accessibility. Without the submenu
added to `AppCommands`, the feature has no off switch and `toggleContinuousSpellChecking` is
unreachable. Likewise `menu(for:)` replaces AppKit's context menu, which is where guesses, Learn,
and Ignore normally live; they have to be added by hand or a flagged word cannot be acted on.

(4) **Toggling has to be applied by hand, in both directions and across windows.** Enabling
checking does not make AppKit re-examine text that is already laid out, so underlines would not
appear until the next keystroke and the toggle would look broken; disabling leaves existing
underlines drawn. `applySpellCheckingEnabled` clears the `.spellingState` temporary attributes and
re-checks the visible range, and a notification broadcasts the change to every open text view —
the preference is app-wide, so two windows disagreeing reads as a bug.

(5) **Two guards in the context-menu path, both found in code review rather than QA.** The range
of the word being corrected is captured when the menu is BUILT (the click location is gone by the
time an item fires) and must be **revalidated against the stored word before editing**: live
reload is a debounced async dispatch and menu tracking runs in a common run-loop mode, so an
external rewrite can land underneath an open menu, leaving a range that points at different
characters or past the end of the text (`NSRangeException`). And right-click must **not** collapse
the selection onto the word when a non-empty selection already contains it — this menu also
carries Bold/Italic/Link, which act on the selection, so stealing it silently changes what they
format. Applying a correction then **resizes** that preserved selection by the length delta rather
than collapsing it, or the guard defeats itself the moment a suggestion is used. Only a selection
that *fully contains* the word is preserved; a partial overlap has its start shifted by the
replacement too, so it falls back to the caret rather than being subtly wrong. All three
decisions are pure functions on `LineformTextContextMenuPresentation` with regression tests.

**Suggestions show one candidate, not the whole list.** `NSSpellChecker.guesses` is a broad
phonetic net — for "teh" it returns the, ten, tbh, tex, feh, yeh, tea, ted — and listing them
buries the answer in noise. The list is ranked, so the first entry is the real candidate.
`NSSpellChecker.correction(forWordRange:…)` is preferred when present, but it returns nil whenever
the **system-wide** "Correct spelling automatically" setting is off, which is unrelated to this
app and cannot be depended on. The full list stays available at Edit ▸ Spelling and Grammar ▸ Show
Spelling and Grammar (⌘:).

The inline candidate list (`isAutomaticTextCompletionEnabled`) is **off**: it is a floating pill of
alternatives near the caret, defaults on, and becomes visible only once continuous checking is
enabled — so turning checking on silently introduces an unfamiliar hover-revealed control.

Spell checking routes through the system `NSSpellChecker` and nothing else — on-device, no
network. Corrections use the localized undoable path, so one ⌘Z reverses one correction.

## Table authoring

Three affordances, all built on the parser the renderer already uses: **Insert Table** (⌃⌘T)
writes a 3×2 skeleton, **Reformat Table** (⌃⌘R) aligns the pipes of the table under the caret,
and **Tab / Shift-Tab** move between cells inside a table. The decision surface is
`MarkdownTableEditing` — pure over `(text, selectedRange)`, no AppKit — so all of it is testable
in the default plan without a window. `LineformTextView` only applies outcomes.

**Detection delegates to `MarkdownTableParser`; it does not reimplement it.** `locate` walks the
maximal run of pipe-bearing lines around the caret, then picks the first line whose successor is a
delimiter row with a matching cell count — the same line `markdownBlocks` would settle on
(`MarkdownBlockGrouping.swift:427-444`). This is the `FileIdentity` lesson applied to a different
pair: if the editor's idea of "a table" and the renderer's ever diverge, Tab intercepts a
construct the reader never saw as a table, and Reformat rewrites it. The maximal-run detail
matters — a paragraph line that happens to contain a pipe can sit directly above a table, and the
renderer treats it as prose, so `locate` must too.

**Two different undo paths, deliberately.** Insert and Reformat are one-shot commands and go
through `applyWholeTextReplacement`, like Bold and Link: one ⌃⌘T, one ⌘Z. Tab is a per-keystroke
edit, so it must never touch that path. Most Tabs are `.select` and edit *nothing at all* — no
write, no undo step, no autosave churn — and the only Tab that writes, appending a row off the
last cell, uses the localized `replaceCharacters` path that list continuation established.

**Guard ordering is a performance requirement, not style.** Tab fires on a key the writer uses
constantly, so the first test is line-local `looksLikeRow`, which fails for essentially all prose
and costs one `lineRange`. Only after that, and after the block-local delimiter check, does the
whole-document `MarkdownWritingToolsProtection.isInsideCodeOrFrontMatter` scan run — the same
cheap-first ordering `MarkdownListContinuation` uses. A pipe table inside a fence is code and is
never navigated or rewritten.

**Reformat refuses rather than risks the file.** Cells are split GFM-style by
`MarkdownTableParser.split` (a pipe after an odd run of backslashes stays in the cell; since
2026-12-27 — before, every pipe split, and a `\|` in a header broke the table). But Reformat
rebuilds rows from the parsed cells, which hold the reader's text with the `\|` backslash
dropped, so writing them back would turn the escaped pipe into a boundary. It therefore declines
outright on `\|` or on any backtick in the region. The backtick half is deliberately over-broad: it passes up some tables it could safely
rewrite, and it never destroys one.

**Padding is APPENDED, never `String.padding(toLength:)`.** That method bridges to NSString and
measures in UTF-16 units, while `columnWidths` measures in Characters — so it silently TRUNCATED
every cell whose two measures disagree. `| 😀😀😀😀 |` came back as `| 😀😀 |`, and a decomposed
`café` as `cafe`, and Reformat writes that to the file. Appending `max(0, width - count)` spaces can
only ever add characters, so a cell is now impossible to shorten. Guarded by
`MarkdownTableEditingTests` and by the parsed-table round trip in `MarkdownRobustnessTests`.

**Delimiter colons are re-emitted from the original row, not from `table.alignments`.** The parser
maps both `---` and `:--` to `.left`, which is correct for rendering — they are identical there —
so rebuilding the delimiter from the parsed alignment silently erases every explicit-left
delimiter in the file. Caught by a test, not by QA; the rendered output would have looked fine.

**Reformat returns `nil` when the table is already aligned.** That is how idempotence is
expressed, and it is stronger than "produces the same string": a second ⌃⌘R registers no undo step
at all. A no-table, refused, or already-aligned Reformat is silent — no alert, no disabled menu
item. Disabling would mean `validateMenuItem:` plumbing through the responder chain for a command
whose only failure mode is "nothing happened".

**Tab geometry.** `contentRanges` mirrors `cells(in:)` but keeps the positions the parser throws
away. Tab selects a cell's *trimmed content* so typing replaces it; an empty cell yields a
zero-length caret where content would start in a reformatted row, not jammed against the pipe.
Navigation skips the delimiter row in both directions — nobody wants to Tab into `---`. Shift-Tab
at the head of the table is a consumed no-op (`.stay`), because inserting a literal tab there
would corrupt the construct. That case is named `stay` rather than `none` on purpose: `tabTarget`
returns `TabOutcome?`, and a bare `.none` would resolve to `Optional.none`, which means the
opposite — fall through and insert a tab.

A caret ahead of the first cell (⌘← puts it before the opening pipe) matches no cell at all. That
must select the *first* cell, not be folded into "already in cell 0", which skipped straight to the
second. Found in review, after the tests were green.

**Tab everywhere else is untouched.** The intercept only fires inside a real table, so a literal
tab still inserts in prose. That fall-through is the whole reason Tab could be claimed here when
list continuation deliberately left it alone. Like list continuation, the key path is not gated on
`textFormat` — only the menu rows are.

**The padded pipes will not visually line up in Lineform itself**, because the editor renders in a
proportional font. This is not a bug and should not be "fixed" by measuring display width: the
payoff is the *file* — aligned source reads correctly in any monospace editor and produces clean
Git diffs, which is the "real files" product thesis. Widths are grapheme counts, so CJK and emoji
cells under-pad; that is a known and accepted limitation of the same kind.

## Heading levels

⌘1–⌘6 set the heading level of the lines a selection touches, ⌘0 returns them to body text, and
pressing a line's current level clears it. `MarkdownHeadingEditing` owns the whole transform; it
is pure and AppKit-free, so it lives in the default test plan.

This shipped as a bug fix wearing a feature's clothes. The previous `.title` / `.section` commands
routed through `prefixSelection`, which prepended `"# "` to the **raw selection**: ⌘1 on
`## Section` produced `# ## Section` — not a heading in any dialect, invisible to
`MarkdownHeadingParser`, and therefore a line that silently vanished from the outline sidebar. A
caret mid-word split the word. Changing the level of a line that is *already* a heading is the
most common heading motion there is, so the shipped feature was broken on its main path.
`prefixSelection` is gone; both commands now route through this unit, which is why the fix reaches
⌘1 and ⌘2 and not only the new keys.

**Heading detection is local and does NOT reuse `MarkdownHeadingParser.heading(in:)`.** That
parser requires a non-empty title, so it reports `nil` for `"## "` — a heading whose text has not
been typed yet. Reusing it would classify that line as prose and prepend a second marker,
reintroducing the exact stacking bug this unit exists to remove. The local scanner accepts
1–6 hashes followed by a space **or end of line**. The two agree on every line that has content,
which is the only case the outline sidebar ever sees.

**`classify` and `MarkdownHeadingParser` must accept the same shape** — they are the write side and
the read side of "this line is a heading", and a disagreement means a command rewrites a line the
reader never saw as a heading, or leaves one the outline sidebar cannot see. Both now take up to
three columns of leading space and a space, a **tab**, or end of line after the hashes. The tab was a
live instance of the stacking bug: `##\tSection` is a real CommonMark heading, the parser rejected
it, and ⌘4 emitted `#### ##\tSection`. A heading the command writes always uses a space separator.
Guarded by `testHeadingDetectionAgreesWithTheOutlineParser`.

**The skip list is line-local first, protection second.** Blank lines, list items, blockquotes,
indented code blocks (four *columns* — a tab counts as four, or a tab-indented block reads as
prose), and fence delimiters are recognised from the line alone. List and blockquote detection
reuses `LinePrefix` from `MarkdownListContinuation`, promoted from `private` for exactly this —
one definition of "what markers start a line" rather than two that drift.

Fence *delimiters* need their own line-local check: `isInsideCodeOrFrontMatter` reports the
opening ``` as outside the block it opens, so without it the opening fence took a marker and broke
the block. A test caught this; it was not anticipated.

**Never call `isInsideCodeOrFrontMatter` per line.** It rescans from the start of the document on
every call, so a per-line loop makes Select All + a heading key quadratic in document length. The
block is classified with ONE scoped `protectedRanges(in:intersecting:)` pass instead.

**All-or-nothing decides the toggle direction.** A multi-line selection clears only when *every*
editable line already sits at the requested level; otherwise everything is raised to it. Without
that rule a mixed selection half-toggles and no second press ever returns it.

**A no-op returns `nil` and never reaches `applyWholeTextReplacement`** — the `reformatMarkdownTable`
precedent. A dead keypress must not leave an empty step on the undo stack.

**Selection follows the text, not the line.** The start shifts by the first touched line's marker
delta and the length by the deltas inside it, so `"Lineform"` selected whole stays selected whole.
A caret keeps its offset within the line's own content; a caret sitting *inside* markers being
rewritten is clamped to the new content start, which is the only honest place left for it.

## Outline fence tracking (2026-07-27)

`MarkdownOutlineParser` tracks fenced code with `MermaidFence.openingMarker` /
`isClosingFence` — the same CommonMark matching `markdownBlocks(in:)` uses — and splits with
`markdownSourceLines(in:)`. It is a second *caller* of that rule, never a second definition.

It used to toggle a flag on any line starting with ` ``` ` or `~~~`, and that disagreed with the
renderer on documents that are entirely ordinary: any note *about* Markdown, where a longer fence
wraps a shorter one, or a ``` block quoting a `~~~` line. The toggle closed on the inner delimiter,
so the rest of the block's `#` lines were listed as headings that do not exist — and, because the
state was then inverted for the remainder of the document, every real heading after it was
swallowed as "code" and disappeared from the sidebar. Clicking one of the phantom entries scrolled
into the middle of a code block.

Found by asserting the agreement directly rather than by reading either side:
`OutlineAndInsertionProbeTests` fuzzes fence-shaped documents and checks **both** directions — no
listed heading may sit inside a renderer-classified fence, and every heading the renderer treats as
prose must be listed. Both halves failed on the first run. `characterRange` still spans the line's
own text (excluding a CRLF `\r`), which is what the scroll restore expects.

## Editor-side fence tracking (2026-07-27)

The outline fix above closed one caller. A sweep for the same shape — *every* place that carries
fenced-code state across lines — found four more, all on the editor side, all invisible to the
suites because every fixture used one fence length:

- `MarkdownWritingToolsProtection.fencedCodeRanges` and its unit-level twin inside
  `protectedRanges(in:intersecting:)` compared `String(trimmed.prefix(3))`, so they matched the
  delimiter *character* but not the run *length*.
- `MarkdownWritingToolsProtection.isInsideCodeOrFrontMatter` — the per-keystroke check — did the
  same, via `fenceMarker`.
- Both math passes toggled a plain `inCodeFence` flag on any fence line, so they did not even
  match the character.
- `MarkdownSyntaxHighlighter.markdownBlockSpacingLineIndexes` and
  `SpeechTextExtractor.appendLineRun` toggled the same way.

The consequence is worst in the ```` ```` ````-wraps-```` ``` ```` shape, which is what every note
about Markdown looks like. The renderer kept the block whole; these passes ended it at the first
inner ` ``` `. So Writing Tools could rewrite embedded code, the spell checker underlined it, and
`isInsideCodeOrFrontMatter` told the heading and list-continuation commands that a code line was
prose — the same class of disagreement as the outline bug, reached from four more directions.

All of them now go through `MermaidFence`. The two hot paths that cannot bridge a `String` per line
use `FenceMarker`/`FenceRun`, a UTF-16 twin of the same rule; the added work is a run count on lines
that already matched three delimiter characters, so `MarkdownSpellCheckPerformanceTests` is
unaffected.

Pinned by `MarkdownWritingToolsProtectionTests`: the scoped walk and the whole-document pass must
agree on a corpus of fence shapes (that is what ties `FenceRun` to `MermaidFence`), and
`isInsideCodeOrFrontMatter` must agree with `ignoredRanges` at every offset.
`MarkdownRobustnessTests` then pins the *product* answer — for one nested-fence note, the outline,
the block grouper, HTML export, and read-aloud must all place the end of the code block in the same
spot.

## Image insertion and line endings (2026-07-27)

`ImageInsertionText` terminates the line it adds with `MarkdownLineEnding.inForce(at:in:)`, like
every other insertion path. It wrote a bare `\n`, so dropping or pasting an image into a
Windows-authored file left a lone LF in it — the document's endings being normalised a line at a
time, which is the one thing insertion must never do. The line-endings class had been closed over
Return, list continuation, and the table commands; this path was simply never in the sweep. When
adding a new path that writes a line, add it to `testImageInsertionPreservesCRLFEndings`'s
neighbourhood rather than trusting the invariant to be remembered.

## Ordered-list markers and the renderer's cap (2026-07-27)

`LinePrefix.scanOrdered` scanned digits without a bound and then emitted `number + 1`. Two defects
came out of the same line:

- **A crash.** A line beginning `9223372036854775807. ` parses to `Int.max`, and the increment
  trapped. Return on that line killed the app — no alert, no autosave, whatever was unsaved in
  other tabs gone with it.
- **A disagreement with the renderer.** `MarkdownBlockGrouping`'s list regex is `[0-9]{1,9}` —
  CommonMark's cap. A 10-digit marker therefore drew as a *paragraph* while Return continued it as
  a list, so the editor was maintaining a construct the reader could not see.

The scan is now bounded at nine ASCII digits, which makes the increment total *and* makes the two
definitions agree. It also stopped using `CharacterSet.decimalDigits`, which contains Arabic-Indic
and Devanagari digits that no renderer treats as a list marker.

The same pass fixed the separator: the renderer accepts `[ \t]+` after a marker and `LinePrefix`
accepted only a space, so `-\titem` drew as a bullet but Return dropped out of the list.

`InteropProbeTests` asserts both directions against the renderer's cap. The suite missed all of
this because every ordered-list fixture in it used a one- or two-digit marker and a space.

## Table Reformat's caret in a CRLF document (2026-07-27)

`caretAfterReformat` rebuilds the table's line ranges from the replacement text so it can put the
caret back in the cell it came from. It split on `\n` and kept each line's trailing `\r`.
`MarkdownTableRegion.lineRanges` excludes terminators by contract, and `contentRanges` reads a
`\r` as ordinary cell content — so a CRLF table gained a phantom trailing cell per row and ⌃⌘R
left the caret a column away from where the writer was typing.

The rebuild now drops a trailing `\r` from each range's length while still stepping over it. The
existing CRLF table tests all asserted the resulting *text*, which was correct throughout; only the
selection was wrong, and nothing was checking it.

## Document model and autosave (audited 2026-07-27)

Four defects, all rooted in `textFormat` doing two jobs — "this file is a `.txt`" and "this text has
been converted to plain" — plus one stat that lied.

**Live reload fired at most once per file.** `LineformDocument.modificationDate(at:)` read
`url.resourceValues(forKeys:)`. `URL` caches resource values on the instance, and
`DocumentReloadController.startWatching` early-returns while the path is unchanged, so it stats the
SAME `URL` value for the life of the watch. After the first applied snapshot the date never changed
again and `reloadFromDisk`'s `modificationDate == lastSeen` pre-check skipped the read forever: an
agent rewriting the open `.md` produced no reload and no "Updated" flash, and the editor kept showing
— and autosaving — the stale text. Now stats through `FileManager.attributesOfItem`, which has no
per-instance cache. The suite missed it because every `DocumentReloadControllerTests` fake returns a
stored constant from `modificationDate(at:)`, so `FileSystemDiskReader` was never exercised;
`testUnchangedModificationDateSkipsFullRead` actually enshrined the blind spot. There is now a test
using the real reader against a temp file.

**A UTF-8 BOM was dropped on read and never re-emitted.** `String(data:encoding:.utf8)` strips a
leading U+FEFF on Darwin, so the mark never reached `document.text` and `markdownData()` could not
put it back — the first write of any kind rewrote the head of every Notepad-authored file. Decoding
now validates with the failable initializer (so invalid UTF-8 is still rejected, not repaired) and
decodes with `String(decoding:as:)`, which preserves the mark. `FileSystemDiskReader.readText` uses
the same pair, or a BOM'd file would compare unequal to its own in-memory text and reload on every
save. This is also what makes the existing BOM handling in the parsing layer reachable on real files.
(2026-11-21: the pair is now `MarkdownFileCodec` in LineformCore, and `FileSystemDiskReader`,
`DocumentDiskReading`, `ReloadResult` and `DocumentFileWatcher` moved to the package's
`Documents/DocumentFileWatching.swift`, so the iPhone app reads and writes the same bytes.
`DocumentReloadController` stays in the Mac app.)

**`data(for:)` and `recordsSourceSave(for:)` disagreed in exactly one cell.** For a `.md` document
left in `.plainText` by Convert to Plain Text, the write emitted the source verbatim while
`recordsSourceSave` returned false, so `recordWrite` never ran: no "Saved" flash, "Last save:" frozen
at open time, a permanently amber status bar, and — through the `savedAt` observer —
`lastSyncedText` never refreshed, which disables live reload and the `activateSelectedTab` disk
reconcile. Both now derive from one `writesSourceVerbatim(for:)`. The old test asserting
`recordsSourceSave(for: .markdownText) == false` for a plain-text document was asserting the bug and
has been corrected; a new test iterates all four `(textFormat, contentType)` pairs and asserts the
two agree.

**Convert to Markdown corrupted a plain-text file.** `restoreConvertedMarkdown` set
`textFormat = .markdown` even with no stored conversion. A `.txt` opened from disk has exactly one
Format row — "Convert to Markdown" — and clicking it left the document in the state whose next write
takes `plainTextData()`, running the Markdown stripper over the user's file: both ``` lines deleted,
link URLs gone, every leading marker stripped. It now only flips when a conversion actually restored.

## Speech transport (audited 2026-07-27)

All four findings here were produced by probing the real `AVSpeechSynthesizer` rather than reading
the code, and all four survived an independent refutation pass. Two of them are the same shape as the
rest of this audit: a test fake that models what the source BELIEVES instead of what the framework
DOES, so the suite certified the bug.

**A stopped utterance reports `didFinish`, not `didCancel`.** The `SpeechSynthesizing` contract and
the `didCancel` comment both asserted the opposite. Because `stop()` and `speak()` are issued
back-to-back with no runloop spin, the stopped utterance's `didFinish` arrived ~30 ms later — after
`startSpeaking` had already set `.speaking` for the NEW utterance — and clobbered the transport to
`.idle` while audio was playing. Pause and Stop then greyed out with no way to stop the sound, and
because `state == .idle` a further Start Speaking skipped the `if state != .idle { stop() }` branch
entirely, so the next passage QUEUED behind the still-playing one (measured 4.45 s to silence for a
word that takes 0.8 s alone). `SystemSpeechSynthesizer` now tracks `currentUtterance` and forwards
`didFinish` only for it — an identity check, not a guess about which delegate method means what.

**`pauseSpeaking(at: .word)` is asynchronous.** A `continueSpeaking()` issued before the pause landed
returned `true` and was then overtaken by it, leaving audio permanently silent while `state` said
`.speaking` and the menu row read "Pause". The transport now keeps `state` as the user's INTENT (set
optimistically, so the menu responds to the click) and reconciles against the real
`didPause`/`didContinue` callbacks: a pause that lands when the intent is `.speaking` is immediately
undone, and vice versa.

**Read-aloud could be handed a range from the wrong text view.**
`LineformAppNotification.activeWindowPayload` cast `firstResponder as? NSTextView`, which also
matches an `NSSearchField`'s field editor and the Split-mode preview pane. Pressing ⌘F selects the
field's whole contents, so Start Speaking read only the first `query.count` characters of the
document; and a selection in the rendered preview is in RENDERED coordinates, which
`speechSource` explicitly refuses to substring source text with — but its guard covers `.read` and
`.split` is a different mode. Narrowed to `LineformTextView`. Convert to Plain Text reads the same
payload and wanted the same narrowing.

**Speech outlived its document.** `stop()` was wired only to `NSWindow.willCloseNotification`, but a
tabbed, sidebar-navigating window replaces its document without the window closing. Starting
read-aloud and then clicking another file in the sidebar left the previous document being read to the
end, with the menu's Pause/Stop acting on a document no longer on screen. `stop()` now runs from
`resetTransientDocumentState()`, the single choke point every document swap goes through — the same
place, and for the same reason, that the stale cross-mode scroll anchor is dropped.

## LinePrefix, the plain-text converter, and the perf gate (verified 2026-07-27)

Gaps found by adversarially verifying the same day's own fixes. See `rendering.md` for the two
data-loss ones in `MarkdownPlainTextConverter`.

**Return wrote a byte-order mark into the middle of the document.** `LinePrefix.scanWhitespace`
learned to skip a leading BOM so a BOM'd file's first line would continue as a list — but the caller
still captured `indent` from index 0, so the mark travelled into the continuation. Pressing Return on
`<BOM>- milk` inserted `\n<BOM>- `, and `markdownSourceLines` strips a BOM only at index 0, so the
new line kept a literal U+FEFF: `MarkdownBlockGrouping`'s list regex no longer matched, and the
bullet the writer had just created drew as a paragraph while the editor still called it a list —
the exact editor/renderer split the fix set out to close, reproduced one line down. `Data(text.utf8)`
then autosaved the bytes. The mirror case was worse: on a document that is only `<BOM>- `, Return
returned `.terminate(clearing:)` over a range covering the BOM, silently stripping the file's mark.
The scan is now split into `scanByteOrderMark` and `scanWhitespace` so a caller can skip the mark
without capturing it.

**A bare list marker was a list to the editor and a paragraph to the renderer.** `scanBullet` and
`scanOrdered` only checked a separator `if cursor < ns.length` — so a line that is exactly `-`, `*`,
`1.` or `1)` matched with empty content, and `outcome` returned `.terminate(clearing: lineRange)`:
pressing Return at the end of that line ERASED the character the writer had just typed.
`MarkdownBlockGrouping` requires `[ \t]+`. The separator is now required, not merely accepted when
present.

**`isInsideCodeOrFrontMatter` disagreed with its siblings about what a line is.** It walked with
`NSString.getLineStart`, which breaks on a lone `\r`, U+2028 and U+0085 as well as `\n`, while
`ignoredRanges`, `protectedRanges(in:intersecting:)` and the renderer all split on `\n` only. In a
document containing any of those (a paste from InDesign or some web sources inserts U+2028) it
reported "inside fenced code" for text drawn as prose — and `MarkdownListContinuation` and
`MarkdownTableEditing` gate on it, so Return-continuation and Tab-between-cells silently stopped
working there.

**The perf gate measured half the real cost.** Its fixture pinned the caret to the document
MIDPOINT, described in the source as "the worst case for the prefix walk". It is not: the walk runs
from offset 0 to `NSMaxRange(scope)`, so cost is linear in how far in the caret sits and the worst
case is end of file — which is also where a writer drafting a long document actually types. Measured
at 0.0114 ms per KB of prefix, exactly 2.00x from midpoint to EOF. The gate could not see a
regression confined to the second half of a file, and the headroom above its 4x floor was half what
the commit message claimed. The fixture now measures the last line.

## History (2026-11-12)

Per-passage version History: right-click a selection ▸ **Replace With…** (2026-11-14; was "Add
Alternative…", before that "Add to History"; offered only when the edge-trimmed selection stays on
one line and touches no front matter, fenced code or math — its field is one line,
`DocumentHistoryController.canAdd`) keeps the passage's current text as its original, enters History focused on it AND
opens the "Type a replacement" field with focus (`pendingAlternativeFieldID` →
`HistorySidebarModel.opensAlternativeField`, spent by `alternativeFieldDidOpen`, cleared when History
mode ends; leaving without adding still discards the one-version passage); History mode (the sidebar's History tab, or **View ▸ History**, ⌘Y)
shows passages with history and steps their versions. Spec:
`docs/superpowers/specs/2026-11-12-bring-your-own-ai-design.md` §5–§6. Pieces:
`PassageHistoryStore.swift` (store), `DocumentHistoryEngine` (passages, live ranges, versions),
`DocumentHistoryController` (one per editor window; the only thing that applies History's edits),
`LineformTextView+History.swift` (drawing, keys, applying edits), `HistorySidebar*` (sidebar).

- **Never in the document file.** The app's store is `RoutingPassageHistoryStore` (see **Sync**
  below): a document in the Lineform iCloud folder goes to the shared store, every other document to
  the local store, which is unchanged since 1.8. The local store is JSON under
  `~/Library/Application Support/Lineform/History/` (inside the sandbox container): `index.json`
  maps `FileIdentity.key` plus a bookmark to a `<uuid>.json` per document. Nothing is written until a
  version is actually kept. Cleanup: a deleted (or Trashed) file's entry goes, a passage no longer
  found is dropped, a passage untouched for 30 days (`FilePassageHistoryStore.staleInterval`) is
  dropped — `prune` runs once per app session, at the first document open, never at launch, on a
  background queue (opening never waits for it; the bookmark/folder checks run outside the store's
  lock). A file counts as deleted only on POSITIVE evidence: its bookmark resolves into the Trash,
  or its folder can be listed and the file is not in it (`FilePassageHistoryStore.confirmedMissing`).
  An unplugged drive, an unmounted network volume or a folder the sandbox cannot read proves
  nothing — that history stays until the 30-day rule. Bookmarks resolve `.withoutUI` and
  `.withoutMounting`. The store also persists on quit (`NSApplication.willTerminateNotification`)
  and window close, observed by the controller itself (not `applicationDidFinishLaunching`).
  **Settings ▸ Clear History** calls `DocumentHistoryController.clearAllHistory(in:)`: the store's
  `clearAll()`, then `didClearAllNotification` (object: the store), on which every controller on
  that store runs `reloadFromStore()`. `reloadFromStore` replaces the engine BEFORE leaving
  History mode, because leaving saves — the other order wrote the cleared history straight back
  (`SettingsClearHistoryTests.testClearHistoryCallsClearAll` catches it).
- **Sync (2026-11-22).** History for documents inside `<container>/Documents/` lives in
  `<container>/History/v1/` — a sibling of `Documents/`, so it syncs but never shows in Finder or
  Files. `HistoryLocation.classify` recognises the container from the URL alone (first ancestor
  `iCloud~com~lineform~app` with a `Documents` child); `load`/`save` never look the container up,
  only `prune` and `clearAll` do, on a background queue — and `prune` only when this device has
  shared History (a shared store was used this session, or the `HistoryShared` sidecar exists), so
  a Mac that never used the Lineform iCloud folder never sets the container up. Layout:
  `Documents/<key>/<device>.json`, one record per device per document (`key` = SHA-256 of the
  relative path, NFC + lowercased), and `Cleared/<device>.json` markers. Shared stores are keyed by
  `FileIdentity.key(for: container)`, so two spellings of one container share one store and lock.
  - **Device names** are `mac-<UUID>` / `iphone-<UUID>` (`HistoryDeviceIdentity`), kept in the
    Keychain (`SystemHistoryDeviceIDKeychain`: generic password, service
    `<bundle id>.history-device`, `AfterFirstUnlockThisDeviceOnly`, not synchronizable), so a
    backup restore or Migration Assistant never gives two live devices one record file. A name in
    user defaults (`LineformHistoryDeviceID.v1`, the first builds of this step) is moved there once
    and removed; when the Keychain cannot be used the name lives in defaults instead (same name
    every launch). On the Mac the Keychain is the legacy file keychain, which Migration Assistant
    and Time Machine DO carry to a new Mac, so the Mac appends a hardware salt (first 8 hex of
    SHA-256 of `IOPlatformUUID`, read by the app — `DocumentHistoryController.hardwareSalt()` —
    and passed in): `mac-<UUID>-<salt>`. No salt, the stored name alone. The name is read only when
    a shared document first uses History — both apps' `sharedStore` is a `LazyHistoryStore`, so
    nothing History-related runs at launch.
  - **Merge, never last-writer-wins.** A device writes only its own record; `HistoryMerge.merge`
    unions every record on read (passages by id, versions by createdAt + author + ordinal, scalars
    from the newest record). A passage missing from a record never deletes it (the engine drops
    what it cannot find in a stale `.md`); a version leaves only through a tombstone, a Clear
    History marker, or the 30-day rule. Unreadable, half-synced, future-format records and
    `.icloud` placeholders are skipped and never deleted (a placeholder is asked to download).
    iCloud conflict versions of a record (`NSFileVersion`) merge on read; prune folds them into the
    file and resolves them.
  - **Never fold another device's record into your own.** Add-wins holds only because each record
    stays where its device wrote it: this device's next save writes `engine.history`, which lacks
    every passage the engine could not locate. A move or a former-path retire therefore MOVES each
    record file under its own name (two files of one device are merged into the one already at the
    destination, keeping its name); only this device's own record gets the new `path` and
    `formerPaths`. Pinned by `testMoveKeepsOtherDevicesVersionsWhenTheEngineDropsAPassage` and
    `testFormerPathRetireKeepsOtherDevicesVersionsWhenTheEngineDropsAPassage`, which drop the
    passage before saving as the engine does — a test that saves the merged history back cannot
    catch this.
  - **Threads.** `load` stays synchronous (the Mac controller is unchanged) but never reads a record
    that is not downloaded: it starts the download, and the record merges at a later load. Every
    shared write — saves, moves, removes, Clear History, the bookmark sidecar — runs on the shared
    store's serial utility queue. Saves are coalesced per document (the last one wins) and kept in
    memory until written; `load` prefers that pending record to this device's record on disk. A
    move redirects a pending save to the new key, and a write that finishes after its key moved
    away keeps no state there; Clear History keeps pending saves (no write stores a passage
    touched at or before the clear) and rewrites post-clear History its folder delete removed;
    prune runs on the same queue. **Drain:** `PassageHistoryPersisting.flushPendingWrites()`
    writes everything queued on the calling thread and retries a held-back save once. The Mac
    calls it after persisting on `willTerminateNotification`; the iPhone inside the
    background-task assertion of `flushForBackground` (scene inactive or background). Without it
    a quit dropped the last versions' text and a passage was lost at the next open.
  - **This device's record evicted (iPhone `.<device>.json.icloud`, or not downloaded).** The save
    is not written over it unread: it stays pending (load shows it), the download is started, and
    the next save (or drain) retries. The same for an own record that cannot be decoded. A move
    neither merges nor removes such an old record, and never moves an `.icloud` stub by its
    literal name: it stays in the old folder, listed as a former path, and joins the new folder at
    a later save once it is readable.
  - **Tombstones.** A save tombstones versions gone from a passage still present. Delete Version
    also calls `noteVersionDeleted` (with the history from before the delete): the engine removes a
    two-version passage whole, which by itself would write nothing, and the version came back from
    the other device. A folder holding live tombstones is kept until they expire.
  - **Moves.** Inside → inside moves the records (above) with `formerPaths += [old]`; a reader also
    merges records still filed under a former path (a device that wrote there offline), and the next
    save moves them in. `formerPaths` keeps the 20 most recent; prune drops those whose folder is
    gone. Local → inside carries the local History in. **Inside → local** (`moveOutOfContainer`, on
    the router's own `moveQueue`, never the caller's thread) reads EVERY record through
    `SharedPassageHistoryStore.loadForMove`: a record not downloaded — an iPhone
    `.<device>.json.icloud` stub mapped to its logical `<device>.json`, or a dataless file — is read
    with a coordinated read that waits for iCloud (`CoordinatedFileAccess.readWaitingForDownload`,
    30 s per record). The local History ∪ the shared records is written locally (add-wins, so what
    the controller saved since the move is kept), and the shared folder is deleted only when that
    local copy is written AND every record was read. Before 2026-11-24 the stubs were skipped
    (`isRecordName` rejects dot names) and then deleted with the folder: another device's History
    was lost whenever an iPhone moved a document to On My iPhone. A record that could not be read
    (offline, a newer format) keeps the folder, and a sidecar entry under the OLD path whose bookmark
    resolves to the new place, so the session's next prune (`followBookmarks`) retries the move.
    After the local write the router posts `didMoveHistoryOutNotification` with the downloaded
    History; the open document's controller (both apps) folds it into its engine at its next save
    outside History mode (`adoptMovedHistory`), or that save would write the local copy back without
    the downloaded passages (`testMoveOutDownloadsAStubRecordBeforeDeletingTheSharedFolder`,
    `testMoveOutKeepsTheSharedFolderWhileARecordCannotBeDownloaded`,
    `testHistoryDownloadedByAMoveOutOfICloudIsKept`). Across containers works the same way.
    Moves made while the app was closed are followed by the local store's bookmarks and
    by a sidecar (`Lineform/HistoryShared/bookmarks.json`) for shared ones; an entry is added once
    (not per save) and dropped at prune when its History folder is gone.
  - **Migration** of 1.8/1.9 local History is lazy: on the document's first load, and at the
    session prune for every local entry inside the container; the local entry is removed only after
    the shared write succeeded (`testLocalHistoryStaysWhenTheSharedWriteFails`).
  - **Clear History** clears local at once, hides shared History from every later load, then writes
    this device's `Cleared` marker and deletes the shared folders of every store used this session
    and of the container — a device that was offline drops its pre-clear passages at its next
    merge; passages touched after the clear survive. The clear date is kept in
    `HistoryShared/pending-clear.json` until a marker is written: when the container is not
    reachable, the next store this device makes (after a relaunch too) writes the marker, without
    deleting folders, so History written elsewhere since the clear stays.
  - **Prune.** Absence is not proof in iCloud (`History/` and `Documents/` sync separately, and a
    rename made elsewhere may not have arrived): another device's record is deleted ONLY by the
    30-day `writtenAt` rule. This device's own record is deleted on positive evidence the document
    is gone (an `.icloud` placeholder counts as present) and only when it was written more than 7
    days ago and no record anywhere lists its path in `formerPaths`. Deleted documents' History
    therefore lingers up to 30 days, invisible. Prune rewrites only this device's record (stale
    passages, expired tombstones, gone former paths), keeping its `writtenAt`.
  - **Known limits.** (1) The text of a version key comes from the newest record (merge rule 3): if
    device B saves later with an older text for a NON-current version that A edited in place, A's
    edit is reverted. It needs a concurrent `.md` conflict, so it is low impact. (2) Tombstones
    expire 30 days after `deletedAt`: a device offline for longer that kept touching the passage
    brings a deleted version back (resurrection, never loss). (3) An own record that cannot be
    decoded blocks that document's shared saves until it is readable again.
- **Add stores only the original; replacements are the writer's (1.8 QA follow-ups, 2026-11-13).**
  `DocumentHistoryEngine.add` creates ONE version (the live text, `currentIndex 0`); adding a range
  that is already a passage adds nothing and returns that passage. 1.8.0 stored a frozen copy plus
  an identical live version, so the sidebar listed every added word twice ("gentle", "gentle").
  `addReplacement(_:to:in:)` appends the writer's own text, makes it current, and returns the
  `HistoryEdit` that puts it in the document. The typed text is made single-line
  (`singleLineReplacement`: line breaks, with the whitespace around them, collapse to one space) and
  given the live passage's OWN leading/trailing whitespace, so an accepted "AI rewrite. " keeps the
  space before the next sentence; it is nil when the text is empty or equals the trimmed current
  version, and text equal (trimmed) to another existing version SELECTS that version instead of
  appending a duplicate. The
  controller's `addReplacement(_:for:)` applies the edit through the same undo-disabled `didProduce`
  path as a step, so the session still collapses to one undo step on exit. Children stay with the
  version they were made in (hidden, as on a step), unlike `appendLive`, which only accepted AI
  changes use. **Leaving History mode (exit or `endHistoryModeWithoutEdit`) calls
  `discardUnrevisedPassages()`**: every one-version passage goes ("if you don't do anything, and go
  back, then it erases it, because nothing was added"). Accepted AI changes are ≥ 2 versions and are
  kept. A discarded passage's children are NOT discarded with it: they are reparented to its parent
  at its `parentVersionIndex` — its only version IS the live text, so they still sit exactly where
  that parent shows them (removing them would silently delete revised history nested in an unrevised
  sentence). `FilePassageHistoryStore.load` applies `DocumentHistoryEngine.preparedForLoad`:
  adjacent duplicates collapse, then every one-version passage is discarded (same reparenting). A
  one-version passage only exists while History mode is open on it, so one on disk is a session that
  never ended (quit while History was open; quit skips persisting in History mode, but the add
  already saved) or 1.8.0's doubled add. Accepted behaviour: an AI accept whose text is identical to
  the original is stored as two equal versions, so on the next load it collapses to one and is
  discarded — there was no change to keep. A passage added WHILE History mode is on records its
  version in `entryVersions` (Add never changes the text), or ⌘Z after a replacement left the
  replacement current over the restored original and the next locate dropped the passage. The
  controller fires `onRequestShowHistory(id)` after every add; `showPassage(_:text:)` enters History
  mode focused on it.
- **Showing History (2026-11-13).** `EditorContainerView.showHistory(focusing:)` is the one path for
  "open History on this passage": `HistoryMenuHandlers` subscribes it to `onRequestShowHistory`,
  DEFERRED a runloop turn (the request fires from inside `add` and from the end of an AI review,
  which must finish first). It hands AI to `AIActionController.yieldToHistory()`: a request or
  review ends, Mark's wash is dismissed (History never opens under it), and a message stays (the
  return after an AI action arrives just after a review ended; dropping it would lose a refusal). Then it
  switches to Write, calls `showPassage` — which checks the passage is in the text BEFORE entering
  History mode, so a stale id never leaves History on with nothing selected — and only if that
  succeeded opens the sidebar through `showSidebarIfHidden()` — AppKit's nil-targeted
  `toggleSidebar:` (so it slides; it reaches the key window, which is the requesting window in
  every current trigger) and ONLY when hidden; a bare `isShowingOutline = true` write snaps the
  column with no animation. The hook is set through `setShowHistoryHandler(owner:)` and cleared on
  the view's disappear by `clearShowHistoryHandler(owner:)`: it captures the whole editor view —
  every `@StateObject`, the controller included — so it is a retain cycle until cleared, and the
  owner token keeps a hierarchy rebuild (new appear before old disappear) from clearing the live
  hook. View ▸ History uses the
  same helper (it used to write the binding). The sidebar follows `isHistoryModeActive` onto its
  History tab and back to the tab it came from (`OutlineSidebarTab.historyModeTransition`).
- **One left edge and one right margin (2026-11-13).** Row icons sit on the icon column,
  `sidebarIconColumnLeading` 22 — the tab icons' 18pt frames (14 + 8), the Files rows' (6 + 12 + 4)
  and now History's version rows (6 + 0 + 12 + 4; they were at 26). Lead and secondary text —
  History's lead line, empty text and hint, Files' sort row, Markdown Basics' headings — start on
  `sidebarLeadTextLeading` (= 22; History's text was at 14, Basics' headings at 24). Trailing
  controls and row backgrounds end `sidebarTrailingInset` 12 from the edge: Exit (pulled 2pt past
  the picker's 14pt inset), the Files Choose/Change capsule, row backgrounds, History's prose, and
  Add +'s glyph (its hover pill reaches 6pt past). Pinned by
  `HistorySidebarPresentationTests.testEveryTabSharesOneLeftEdgeAndRightMargin`.
- **Shared lead-line spacing (2026-11-13).** Every sidebar tab puts its lead line
  `OutlineSidebarView.sidebarLeadLineTop` (20pt) under the tab divider and its first row or card
  `sidebarLeadToFirstRow` (12pt) under that — the Files tab's existing geometry (16pt padding + the
  sort row's 4pt inset; 8pt stack spacing + that inset). Outline (first heading row / empty text),
  Files, Markdown Basics (first heading → first card; every section's heading → its cards) and
  History (lead line → level switcher or first version) all read these, pinned by
  `HistorySidebarPresentationTests.testEveryTabUsesTheSharedLeadLineSpacing`. History's lead line
  takes the Files "Sort folders by" style (12pt medium, inactive-tab grey).
- **Sidebar controls.** **Exit** (calls `exitHistoryMode()`) sits at the trailing edge of the
  History row of the sidebar's TAB PICKER, shown only while History is the tab on screen
  (`OutlineSidebarTab.showsHistoryExit`, an overlay so the row keeps its geometry). History's
  content draws no header of its own (2026-11-13: the owner disliked "History" appearing twice);
  it starts under the tab divider with the Outline tab's gap. While a passage is selected, the
  first row under the divider is a quiet section row (2026-11-13, replacing the centred
  "Add Alternative" capsule): "Versions of selected text" with a borderless **Add +** on the same
  line (AX label "Add Version", 2026-11-14). The version rows' icons: the ORIGINAL (first) version
  is `doc.text` and is spoken "original" (`HistorySidebarRow.symbolName` / `isOriginal`,
  2026-11-14); the writer's versions the pencil, AI versions the sparkle. **Nothing moves when a passage is selected:** the empty
  state's "Click a highlighted passage…" and this label are the same view
  (`leadLine(leadText(…))`: `leadTextFontSize` 12pt, the secondary text colour, the 14pt
  `textInset`, `leadTextTopInset` = the tab divider gap), so selecting a passage swaps the text
  in place; Add is an OVERLAY on the label, vertically centred on it, so it cannot move the line
  (its pill's 6pt padding puts the glyph on the Exit capsule's trailing edge). Add's ink
  (`HistorySidebarPresentation.addButtonWhite`) is deliberately quieter than the Exit capsule's
  label — lighter in light chrome, darker in dark — and hover brightens it and draws a faint
  capsule behind "Add +" (`addButtonHoverFillOpacity`: white 0.10 on dark, black 0.05 on light —
  0.07 measured closer to Exit's solid capsule than the sidebar, so it was lowered).
  `HistorySidebarPresentationTests` pins all of it: quieter than Exit, ≥ 3:1 on the sidebar and
  on the hover pill (`Theme.contrastRatio`), the shared lead-line constants. The empty state has
  no Add. The field's placeholder is "Type a replacement" (2026-11-14). Add opens a text field at the END of
  the versions list (where the capsule was), for ONE passage
  (the row's Add, pressed while the field is open, just refocuses it;
  `HistoryReplacementFieldState`, keyed by `HistorySidebarModel.selectedPassageID`). The field
  carries a small circular return button at its trailing edge (`arrow.turn.down.left`, AX label
  "Add") that does exactly what Return does, disabled while the field is empty or whitespace
  (`canCommit`); it is `.focusable(false)`, so clicking it does not blur the field first (which
  would close it unsaved). The typed text stops `commitButtonGap` (7pt) before it and scrolls
  horizontally. Return (or the button) calls
  `addReplacement(_:for:)` with that passage, which the controller REFUSES when the selection has
  moved since. The field also closes when the selected passage id changes — the level buttons
  (Paragraph · Sentence · Word) take no focus from it, so without that a sentence-sized replacement
  typed, then "Paragraph" clicked, then Return replaced the whole paragraph. The engine makes the
  text one line (`singleLineReplacement`: every line terminator, `\r\n` `\n` `\r` U+2028 U+2029
  U+0085, with the whitespace around it, becomes one space — a pasted LF would otherwise land bare
  in a CRLF file or start new Markdown structure), ignores empty text and text equal to the current
  version, and SELECTS an existing version whose trimmed text matches instead of appending a
  duplicate. Esc (`onExitCommand`), focus loss, or the sidebar view disappearing (hidden while
  History stays on) closes it unsaved; every close reports `onReplacementFieldEnded` exactly once,
  so `historyReplacementFieldIsOpen` can never stay stuck. While the field is first responder it owns the
  keys — ← → edit the text, Esc closes the FIELD, not History — and on close
  `focusEditorForHistory()` makes the text view first responder again, so ← → step versions.
  The field's focus is written a runloop turn AFTER it is inserted
  (`HistorySidebarPresentation.requestReplacementFieldFocus`): a `@FocusState` write in the same
  pass (a bare `.onAppear`) is routinely dropped on macOS. Backstop: while the field is open the
  text view's `historyReplacementFieldIsOpen` is set, and any key that still reaches it — text
  (`refusesEditForHistoryReplacementField`, in `shouldChangeText`) or a caret move — types nothing,
  never leaves History, and asks the field for focus (`HistoryReplacementFieldSignal`); Esc there
  closes the field. History's own edits pass (`isApplyingHistoryEdit`); ending History clears it.
  Because the refusal sits in `shouldChangeText`, it covers every whole-text command too: while the
  field is open, formatting commands, heading keys, list toggles, Insert/Reformat Table and Find &
  Replace change nothing, and History stays on. Exit
  and Files' Change/Choose are `SidebarCapsuleButtonStyle` (11pt medium, h10, 22pt tall,
  the Files colours; `.quiet` / `.prominent`). The hint is left-aligned on the empty state's 14pt
  inset (`HistorySidebarPresentation.textInset`).
- **History around an AI action (2026-11-13).** `AIActionController.run` calls
  `DocumentHistoryController.aiActionWillStart()`; every end of the action — accept, reject,
  Esc / ✕, cancel, a message (same text, nothing to change), an error, a skipped edit — calls
  `aiActionDidEnd(recorded:changedRange:text:)` once (`settleHistory`).
  - History mode ON when the action started: the selected passage is kept and History mode ends
    (they never overlap). At the end History comes back through `onRequestShowHistory` (the
    editor's deferred `showHistory(focusing:)`) on the passage the accept recorded, else the one
    containing the changed range, else the one selected before — the first that locates; none →
    History stays off. **Caveat:** AI is not offered in History mode today (`allowsAIAction`, and
    History mode never holds a text selection), so this path is reachable only if that changes;
    it is tested at the controller level.
  - History mode OFF: an accept's recorded passage becomes `rememberedPassageID`; the next PLAIN
    entry (`enterHistoryModeFromTab`: the History tab, View ▸ History) selects it if it locates,
    instead of the empty state. Spent when used; cleared by `open`/`close` (a document swap) and by
    any entry with an explicit target (`showPassage`: Replace With…, a return after an AI action). A
    reject remembers nothing.
  - Not settled (`aiActionAbandoned`): Try Again keeps the context for the re-run
    (`endReview(settlingHistory: false)`); typing during a review, live reload / `abandon`,
    `yieldToHistory` (History opening on its own target), and Mark's marks (History would dismiss
    them) drop it. Without an editor nothing is located — `locateAll` drops passages it cannot
    find, so it must only ever see the real text.
- **An AI accept never opens History** (2026-11-13: editing is not History; History is something
  the writer chooses). The "document's first accept shows History" rule and
  `introduceAfterAIAccept` are gone (it had replaced a once-ever rule behind the
  `Lineform.history.didIntroduceAfterAI` default, which is not read either). What stays is the
  remembered passage: the next History-tab click selects it.
- **AI on any selection, and how an accept is recorded** (2026-11-13). `allowsAIAction` refuses
  only in History mode; it used to refuse on and inside a `.word` passage
  (`isInsideWordPassage`, spec §5's "nothing nests inside a word"), which is what hid the AI items
  when the writer selected words of a line they had already rewritten (a ≤ 3-word accepted change
  in one sentence classifies as `.word`). Now:
  - **Partial overlap:** `AIActionController.run` widens the selection over any passage it partly
    covers (`DocumentHistoryEngine.aiActionRange`, live ranges only, to a fixpoint), so the
    accepted change never straddles a passage boundary — an edit across a boundary DROPS that
    passage. The request then carries the whole passage.
  - **Equal to a passage:** a new version of it (the live-range match, as before).
  - **Inside a passage that can hold it** (a word inside a sentence/line, a sentence inside a
    paragraph): a nested child, as before.
  - **Strictly inside a passage that cannot** (inside a word, or the same level): a new version of
    that passage — its whole new text, with its old whole text rebuilt by putting `original` back
    at the change (`recordAccepted(inside:…)`); the version replaced keeps its author when it IS
    that text.
  - **Containing passages:** the accept's edits would drop them, so while it is applied
    (`aiAcceptWillApply`/`aiAcceptDidApply` → `beginSettingAside`) a dropped passage is SET
    ASIDE — versions kept, live range forgotten, skipped by `locateAll` — and `recordAccepted`
    files it under the recorded passage at the version its text lives in (`fileSetAside`, matched
    by its text appearing in that version), so stepping back shows it again. One the recording
    cannot file (nothing recorded, or its text is in no recorded version) is dropped as before
    when the recording finishes (`aiAcceptRecordingDidFinish`). Not covered: ⌘Z of the accept
    still drops the recorded passage (and what was filed under it), as any edit covering a
    passage does.
  - Kept refusals: the structure guard's (Markdown structure, line endings, control characters)
    are unchanged; History mode still refuses AI.
- **Layered boxes and the overview (2026-11-13).** Every visible passage draws as a rounded box
  (`HistoryPalette.layerCornerRadius` 3, the mockup's) in depth order
  (`HistoryModeDisplay.layerDepths`: one more than the passages around it; a twin range's finer
  level is inside), each depth one more layer (`layerFills`), all fills opaque composites:
  - overview: `washFill(depth)` — 0.08, then `nestedTintAlpha` 0.05 per extra layer (three full
    0.08 washes sit right at AA on Quiet, leaving no room for hover); hover `hoverFill(depth)` =
    the passage's own wash + 0.07, so hover brightens just that box and its children still draw
    over it;
  - a passage selected (QA: the layering vanished here — every other passage was ONE flat
    `focusOtherTint`): the selected passage is accent blue (`selectedFill`, 0.20 light / 0.30
    dark); passages inside it add ink layers over the blue (`selectedChildFill`, 0.07 per
    depth); every other passage, its parents included, `focusOtherFill(depth)` (0.10 stacked)
    under `focusOtherInk(depth)`, measured on that depth's fill (applied outer first, so the
    inner ink wins).
  `HistoryPaletteTests.testLayeredFillsStayDistinctAndReadable` pins every theme: each depth
  (1–3) darker than the one around it, full ink AA on wash/hover/selected/selected+nested (to
  depth 2), focus-other ink ≥ 3:1 per depth.
  **Back to the overview:** a click on ordinary text, or Esc, while a passage is selected sends
  `.deselect` (History stays on, nothing selected, the sidebar shows its empty-state text); Esc
  with nothing selected leaves History as before, and with the alternative field open Esc only
  closes the field. The sidebar hint follows: "… · Esc deselects" while a passage is selected,
  "… · Esc closes" otherwise.
- **Normal writing draws nothing.** No counters, tints, or underlines outside History mode. The receded
  ink in History mode is a layout-manager TEMPORARY attribute; the text storage is never touched.
- **One source of user edits.** `LineformTextView.shouldChangeText(in:replacementString:)` is the
  only place user edits reach History: after AppKit allowed the edit, before it lands, in the
  coordinates of the text before it (attribute-only changes, `replacementString == nil`, are not
  edits). History's own edits run inside `performHistoryEdit {}` so they are not reported back as
  typing (which would leave History mode) nor as edits (the engine already moved its ranges).
  **Every reported edit is trimmed to its minimal changed span first**
  (`noteHistoryUserEditIfNeeded` → `HistoryUndoCollapse.unambiguousEdit` of the replaced text
  against the replacement; it reads only the replaced range). That is what makes the text view's
  whole-text path safe: formatting commands, heading keys, list toggles, Insert/Reformat Table and
  Find & Replace replace the whole text, and NSTextView UNDOES and REDOES those as one
  document-spanning `shouldChangeText`. Reported untrimmed (the 2026-11-12 final review), that
  straddled every passage: after any save (which re-locates) one ⌘Z on a ⌘B dropped all history.
  Trimmed, passages outside the change keep their live ranges. **The trim never guesses a
  placement.** When inserted or deleted text repeats next to itself the change can sit at several
  offsets: deleting the first of `Keep this. Keep this. Keep this. End.` trims prefix-first to
  {22,11} but suffix-first to {0,11}. Reporting the greedy prefix-first one left a passage on the
  second sentence at {11,10} — now the original THIRD sentence, identical text, so verification
  passed and ← / → rewrote the wrong sentence (the insertion mirror left a passage on a newly
  inserted copy). `unambiguousEdit` computes both placements; when they differ it reports their
  UNION (earliest start to latest end, replacement rebuilt so the result text is identical), so
  every passage overlapping the ambiguous region straddles the edit and is dropped — history may
  disappear, wrong text may not. Ordinary typing has one placement and is reported exactly as
  before. The exit collapse is built with `unambiguousEdit` too: its ⌘Z / redo run outside
  `performHistoryEdit` and are reported against live ranges. Normally the version undo and the
  redo bracket clear those first, but a session that DELETED a version registers neither, so an
  ambiguous prefix-first collapse's undo left a passage on an identical earlier sentence. Such an
  exit now registers `registerInvalidationBracket` (live ranges forgotten after the text undo and
  before the text redo) and the collapse straddles any ambiguous region.
  Writes that bypass the text view
  (they set the binding) still call `noteWholeTextReplacement()` / `engine.invalidateLiveRanges()`
  and passages are re-found literally: live reload, Convert to Plain Text / Restore Markdown, the
  Read-mode checkbox toggle, and image Reconnect. A new binding writer must do the same.
- **Tracking is by live ranges.** (A literal re-find treats a boundary next to a CJK ideograph,
  kana or hangul character as a word boundary — those scripts have no spaces, and every Japanese
  word passage was dropped on reload, 2026-11-14; `foo` / `foo_bar` stays protected for alphabetic
  scripts.) Passages carry live ranges moved by every reported edit. Text is
  searched only when a document opens, after a reload, or after an invalidation, and only
  LITERALLY (the current version's exact text). Any doubt drops the passage: the failure mode is
  "history quietly disappears", never "the wrong text is replaced". Overlapping non-nested passages
  are rejected at locate time. `PassageHistoryText.locate` REFUSES to choose between identical
  occurrences unless the best context score leads the runner-up by `max(4, 25% of best)` — a tie
  went to the first occurrence until the final review, so a step could rewrite a "quick" the writer
  never selected. `_` is a word character there (`foo` never matches inside `foo_bar`).
- **Undo.** History-mode steps are applied with undo registration disabled, and while History mode
  is up the representable's coordinator vends a stand-in EMPTY `UndoManager` (`undoManager(for:)`),
  because the tab's real stack holds edits in entry-text coordinates and ⌘Z would replay one against
  the stepped text. On exit (`applyHistoryExit`) the entry text is restored with registration off,
  then one collapsed, minimal edit (entry → exit, `HistoryUndoCollapse.unambiguousEdit`, widened to
  Character boundaries so CRLF and a BOM outside the change are never rewritten) is applied through
  the normal undoable path, and a version-restore undo action is registered in the same group. One
  ⌘Z after leaving restores both the entry text and each passage's current version. A REDO bracket
  is registered in that group just BEFORE the collapse (`applyHistoryExit(beforeCollapse:)`), so on
  redo it runs first: it makes the exit versions current and clears the live ranges before the
  collapse's text redo. Without it the text redo ran first against ranges a save had re-found for
  the entry text, and a collapse spanning several passages dropped them all (undo → save → redo).
  The version-restore action and the bracket are skipped after a version was deleted in the session
  (indices shifted).
- **History mode holds no selection and shows no caret.** Entering collapses the selection
  (`applyHistoryDisplay`) and the `setSelectedRanges` override (`historyClampedSelection`) refuses
  any non-empty one for the whole mode (⌘A included); the caret is hidden
  (`shouldDrawInsertionPoint` / `hidesInsertionPointForHistory`) and, when a passage is selected,
  parked at that passage's END, so the keystroke that leaves inserts there. Found by hand: ⌘B, ⌘S,
  ⌘Z leaves the WHOLE document selected; History-mode clicks never reach `super.mouseDown`, so the
  selection survived and the first keystroke (leave, then type) replaced the entire document.
  `refusesHistoryModeReplacement` is the backstop: a user edit in History mode that would replace
  a surviving non-empty SELECTION (`range == selectedRange()`) with text is refused (mode left,
  caret moved to its end). Only that: a first version refused every range-replacing edit and so
  silently threw away ⌘B/⌘I, ⌘0–⌘6, Insert/Reformat Table, Find & Replace and spelling
  corrections issued in History mode — those leave the mode and apply.
- **History-mode visuals (2026-11-12, owner-approved "C + A"; focus fills revised 2026-11-13
  after 1.8 QA).** Entering: unchanged text receded (`recededInk`, ≥ 3.0:1), passages with history
  full ink on a gray wash (`tint`, 0.08 — the lightest that clears 1.15:1 off the light pages while
  three nested washes keep AA on Quiet; 0.09 does not), the hovered one on `hoverTint` (0.15) drawn
  opaque; no counters, so NOTHING reflows on entry. Focus (a passage clicked): the focused passage
  keeps the full ink and no fill; every OTHER passage stays visibly highlighted — `focusOtherTint`
  (0.10, drawn OPAQUE so nested passages never stack under the dimmed ink, ≥ 1.15:1 off the page)
  with `focusOtherInk` (0.38, raised by `readableInk` to ≥ 3:1 measured ON that tint); hovering
  one brings it to full strength (full ink on the opaque hover fill); unchanged text drops to
  `deepRecededInk` (0.22, ≥ 2.0:1). No blue. The first version drew NO fills while focused
  ("focus is carried by the inks"), and QA found the other passages simply vanished into the page
  once one was clicked; the owner's bar is "dark enough for accessibility … it can't be too
  faint". `HistoryPaletteTests` asserts every floor on every built-in theme (Quiet is Automatic
  Dark Mode's page), and `testOtherPassagesKeepAFillWhileOneIsFocused` renders the view and
  measures the drawn fill. All inks are temporary layout-manager attributes.
- **Cursor.** In History mode the pointer is the ARROW over any passage a click would
  select (never the pointing hand: the owner wants only the arrow and the I-beam; the hover
  highlight is what says a passage is clickable) (`historyCursor(at:)`, the same glyph hit-test as the click and hover) and the I-beam
  elsewhere. The History tracking area carries `.cursorUpdate`; `mouseMoved` sets the cursor AFTER
  `super` (which sets the I-beam) and `cursorUpdate` returns before `super` while History mode is
  on. Cursor rects are invalidated on entry and exit so leaving hands the I-beam back.
- **The counter** ("current/total", `HistoryCounter.text`) appears ONLY on the focused passage,
  and only when it has two or more versions (no "1/1" right after Replace With…, 2026-11-14).
  In right-to-left text the room is reserved on the NEXT character (kern widens a glyph on its
  visual right, so on the anchor it opened inside the passage) and widened by the ink overhang on
  both sides; the counter sits left of the passage's last glyph
  (`historyCounterReservation`). It is placed
  after its last non-whitespace glyph: medium tabular numerals (`HistoryCounterLayout`) at 0.75×
  the body size but never below 11pt (`minimumPointSize`; 2026-11-14 — a fixed 10pt was hard to
  read at small sizes), 4pt after the glyph, cap-aligned with the text, in `counterInk`
  (`readableInk`, AA on the PAGE, every theme). It sits OUTSIDE every passage box: its reserved
  space is cut out of each box on its line (`HistoryCounterLayout.carving`), so it is drawn on the
  page background, never on the selected passage's blue. Its room is RESERVED so it can never
  overlap text: extra `.kern` on that one character (`HistoryCounterSpacing`), written straight to
  the text storage the way the highlighter writes attributes — never through `shouldChangeText`,
  with undo registration disabled — and tagged with a marker holding the kern it replaced, so it
  is removed exactly when focus moves or History mode ends. The highlighter's `setAttributes`
  wipes it, so every highlighter pass calls `reapplyHistoryCounterSpacingIfNeeded()` — WITHOUT
  layout preservation (it restores the layout already on screen; anchoring there captured the
  unkerned layout and scrolled a line per pass when the reserved room wraps the passage). The reflow
  runs inside `preserveVisibleLayoutAnchorDuring(anchoringCharacterAt:)` on the focused passage's
  first character, so its first line stays where it was on screen. Enter → focus → exit leaves the
  string, the file, the undo stack and every kern value unchanged, and posts no text change
  (`testEnterFocusExitNeverChangesTheDocument`). Nested passages: only the focused one shows a
  counter. Rejected 2026-11-12, do not retry: version dots under the first word (in every
  position tried: hugging the line, centred in the gap, trailing) and the blue selection fill.
- **The context menu in History mode is Cut / Copy / Paste only** (2026-11-12, owner request).
  The formatting group (Heading 1, Heading 2, Bold, Italic, Code, Bulleted List, Link) is left out
  (`LineformTextContextMenuPresentation.showsFormattingCommands(for:isHistoryModeActive:)`, which
  `commandTitles(for:isHistoryModeActive:)` shares), because the writer is stepping versions, not
  formatting. Replace With… is left out too — explicitly, though the clamped caret already made
  it unreachable — and the AI group was already absent (`allowsAIAction`). The ⌘B/⌘I keys and the
  Format menu are untouched: they still leave the mode and apply, as above.
- **Edits go through the localized path** — `shouldChangeText` → `textStorage.replaceCharacters` →
  `didChangeText` — never `applyWholeTextReplacement`.
- **Leaving.** Esc, another sidebar tab, Read or Split mode, typing (the first keystroke leaves and
  types), switching documents, and live reload (reload wins: History mode closes WITHOUT the
  collapse, and passages are re-found). View ▸ History toggles: it enters (showing the sidebar) or
  leaves. It is enabled only while the key window's document has history
  (`LineformHistoryMenuState`, pushed by `HistoryMenuHandlers` in `EditorContainerView`).
- **History follows the file.** Sidebar file and folder renames (`retarget` /
  `retargetDirectory`, so stored history of files that are not open follows a folder rename too),
  and a Finder/iCloud move of the open file (`onExternalMove`). Save As retargets in the
  `NSDocument` save COMPLETION handler — not the async URL check — and only when the saved tab is
  still the selected one; an untitled document's first save stores its in-memory history then
  (`documentGotFile`). A Finder rename of a file open only in a BACKGROUND tab is not followed in
  the session; the store re-finds it by bookmark at the next launch's prune.
- **Untitled documents** keep history in memory only, and only while they stay the active
  document: a tab or sidebar swap, or closing, discards it — there is no file to key it to.
- **Accessibility.** History mode's click and arrow-key paths are hit-tested, so the text view
  offers them as `accessibilityCustomActions` while (and only while) History mode is on: Select
  Next/Previous Passage, Previous/Next Version, Exit History (`HistoryModeAccessibilityAction`).
  A sidebar version row's Delete from History is in its context menu AND its `.accessibilityActions`,
  both built from `HistorySidebarPresentation.rowActions`.
- Shortcut: ⌘Y (Safari's Show History). Checked against every main-menu row with
  `LINEFORM_DUMP_MAIN_MENU=1`, whose dump now prints each row's shortcut; 48 rows carry one and no
  two collide.

## AI actions and review (2026-11-12)

Bring-your-own AI (spec `docs/superpowers/specs/2026-11-12-bring-your-own-ai-design.md` §4). The
connection and network side is in `app-integration.md` § Bring your own AI; this section is what an
action does to the document. The two sections after it cover the text-view and overlay detail.

- **State machine** (`AIActionController.State`): `idle → running(action, provider) →
  reviewing(session) | marking(ranges) | message(text) → idle`. `run` is a SILENT no-op unless
  connected, the selection is non-empty, nothing is running or under review, and History allows it
  (`DocumentHistoryController.allowsAIAction`: not in History mode).
  It then builds the request, checks `AILimits` (≤ 400 segments, ≤ 24,000 UTF-16 units of prose,
  else "Select less text"), and only THEN calls `resolvedConnection()` — the one Keychain read —
  and the client. A generation token makes any reply after cancel/abandon a no-op. Write mode only;
  an action chosen in Split switches to Write as it starts; leaving Write ends the review.
- **What is sent.** Only `MarkdownStructureMap.proseSegments` of the selection — one JSON
  `{"action":…,"segments":[…]}` user message behind a fixed English system prompt
  (`AIActionPrompt`, deliberately not localized: it is a model instruction, never drawn). Mark
  sends the sentences the selection touches (`AISentenceSplitter`, prose only, list/quote markers
  excluded): sentences are found over the full lines of each touched block, so a boundary never
  cuts a construct, but only those whose prose range intersects the selection are kept — a partly
  selected sentence goes whole, a sentence the selection does not reach is never sent. Before the
  final review it sent every sentence of the touched lines, more than Privacy.md promised.
  Code, math, front matter, URLs, link destinations, image alt text, HTML, tables' pipes, every
  marker and every `* _ ~` are never sent.
- **What comes back is checked three times.** (1) `AIResponseParser.segments` takes the JSON
  between the first `{` and the last `}` and requires exactly `segments.count` strings, else the
  whole reply is "couldn't be used". (2) `MarkdownStructureGuard.admissibleRevisions` drops, per
  segment, any revision with a line terminator, a `Cc`, a `Cf` the original lacked, a different
  structure-punctuation sequence, or a different block signature. (3) The composed document must
  `verify` against the original's whole-document signature, or nothing is offered. Then the one
  change is verified again when it is accepted (below).
- **The structure rule, as built** (decisions paid for in review rounds — do not loosen):
  - Every `*`, `_` and `~` in the document is structure, paired or not. This closed a whole class of
    emphasis re-pairing bypasses; the cost is that the AI cannot fix a typo that touches one of them
    (`make_tset_file` stays as written). The signature also fingerprints which delimiter pairs with
    which, so prose beside a delimiter cannot re-pair emphasis.
  - Bare URLs, bare emails, `<autolinks>`, reference definitions and reference/shortcut links (judged
    against the WHOLE document's labels) are structure. HTML entities (`&amp;`, `&nbsp;`) are NOT —
    they remain prose and the AI may rewrite them.
  - The `Cf` (format character) rule fails CLOSED: a revision that adds a ZWJ, ZWNJ, ZWSP or bidi
    control the original segment did not contain is dropped. This also drops an AI's new emoji ZWJ
    sequence or Persian/Indic ZWNJ shaping — accepted as the price of never admitting invisible
    control characters.
  - "Unchanged" is canonical equivalence (an NFC-only renormalisation of a segment is "no
    change", the writer's bytes kept); the stale-segment and stale-text checks are exact UTF-16.
- **Rewrite family: one change per action** (QA 1.8, spec "AI review: option A"). Whatever the
  writer selected — a word, a sentence, several paragraphs; Trim, Cut in Half, Rephrase, Simplify,
  More Formal, More Casual, Another Word — is ONE `AIChange` and ONE Accept / Reject decision
  (`AIChangeBuilder.change`). Build 38 split a REWRITE into word-level hunks, each its own
  decision (a one-sentence rewrite came back as three); do not bring that back for the Rewrite
  family. The change's `range` runs from the first CHANGED segment to the last (unchanged
  segments at the edges are outside it; one in the middle is kept verbatim); `replacement` is that
  span with each changed segment rewritten and the document's own text between segments —
  markers, CRLF — byte-for-byte. It is APPLIED as `parts`, one edit per changed segment
  (`AIChange.edits`, descending): the span crosses line endings, and the text view refuses
  (skips) any AI edit that touches one.
- **Proofread: one suggestion per correction** (2026-11-14, build 39 notes item 6 — a four-word
  fix across a long paragraph used to strike the whole paragraph). The provider still returns one
  revised string per segment; `AIWordDiff.corrections` diffs each against its segment at WORD
  level: tokens tile the text (a run of word characters — whole `Character`s, so emoji and
  combining marks never split, an apostrophe between letters kept: "don't" — a whitespace run, or
  one other character), the shared prefix/suffix is skipped, an LCS (≤ 4M token pairs, else one
  span) finds kept tokens, and every run of contiguous changed tokens is ONE correction ("teh  cat"
  → "the cat" is one). Each correction is verified ON ITS OWN by the structure guard
  (`structurePreservingCorrections`), since any subset may be accepted; one that fails is merged
  with its neighbour in the same segment (a token MOVE, `$5` → `5$`, diffs into a deletion and an
  insertion, and the insertion alone makes `$5$` math) and dropped only if no merge passes. Zero
  corrections → "No changes suggested."; only refused revisions → the unusable-response message.
  The review: "Proofread · 2 of 4"; Return accepts the current one and moves on, Esc rejects it
  and moves on, ← / → move between pending ones (wrapping), a click on one makes it current, Accept
  All (shown while 2+ remain) accepts the rest, ✕ ends keeping what was decided (undecided ones
  rejected); the last decision ends the review.
- **Decisions are applied together, at the end** (2026-11-14). `AIReviewSession` only RECORDS
  decisions; `endReview` applies every accepted change's edits (`acceptedEdits`, descending, in
  the coordinates the review was built from — nothing under the overlay moves while it is up) in
  ONE `applyAIEdits` call: one undo group ("Accept Suggestion"), one ⌘Z, and one History version
  per changed paragraph. The structure guard verifies the whole accepted result against the
  CURRENT text first; a refusal applies nothing and shows "That change would alter the Markdown,
  so it wasn't applied."; an edit the text view skipped ends with "That change couldn't be
  applied…" and records nothing (what landed stays, one ⌘Z). Nothing accepted → nothing applied
  or recorded. `reviewNotice` and the per-accept apply are gone.
- **Hardening at the end** (2026-11-14). Before splicing, every accepted range must still read
  its `original` (exact UTF-16), or nothing is applied and "The text changed…" shows. When the
  editor is already GONE at the review's end — switching to Read tears the Write text view down
  before `onChange(of: displayMode)` ends the review, and accepted Proofread decisions were
  silently dropped — the edits go into the document through `AIActionController.documentFallback`
  (set by the editor only around that call): one write, each edit reported to History first,
  recorded once. That write is not on the text view's undo stack.
- **Proofread tokens** (2026-11-14): canonically equal tokens are EQUAL (Swift `String ==`), so an
  NFC reply to an NFD document is "No changes suggested" and never rewrites the writer's bytes;
  CJK ideographs, kana and hangul are one token per character (`AIWordDiff.isIdeographic`), so a
  one-particle fix is a one-character correction.
- **Esc rejects the current change.** `.rejectCurrent` (Esc, the card's Reject): a one-change
  review then ends; Proofread moves on. ✕ and a hand-off key send `.end`, which marks every
  pending change rejected before applying what was accepted. `endReview()` returns the ended
  session so this is asserted.
- **History.** Recorded once, when the review ends (last decision, End/Esc, or typing), and only if
  something was accepted: one passage per CHANGED paragraph (`acceptedPassages`). `abandon()`
  records nothing.
- **The selection after a review.** The reviewed passage stays selected in the editor under the
  overlay. Whenever `state` leaves `.reviewing` — Esc, the card's buttons, Return, a typed
  key, a tab swap's `endReview`, `abandon`, disconnect — its `didSet` calls
  `collapseSelectionForAI(at: caretEnd(of: selectionRange))` (the session keeps that range
  shifted by every accept). `caretEnd` stops BEFORE trailing `\n` / `\r\n`: a triple-click selects
  the line with its ending, and `NSMaxRange` put the typed key at the start of the next line. Mark
  collapses the same way when its marks appear — a selection draws over the wash and hid it. One choke point, so no exit can be missed. Without it the keystroke
  that ended a review (or the next Delete, Tab, Space or dictation) replaced the whole passage.
  The overlay's ⌫ only ends the review and is not re-sent: re-sent, it would delete the passage's
  last character.
- **A skipped edit ends the review.** `applyAIEdits` returns false when the text view skipped an
  edit (it would split a character or touch a line ending / BOM — never expected after the
  guards). The session's ranges then no longer describe the text, so the controller ends the
  review at once with "That change couldn't be applied, so the review ended.", records nothing in
  History and puts the caret at the passage's real end. Whatever did land stays (one ⌘Z).
- **Disconnect.** The controller observes `AIConnectionStore.connectedProvider`: a change away from
  the provider of a running request cancels it, and away from the provider a review came from
  abandons the review. Reconnecting the same provider (a new key) leaves both alone.
- **A reply that changes nothing** (2026-11-13). Proofread says "No changes suggested." — finding
  no errors is a legitimate answer. Trim, Cut in Half, Rephrase, Simplify, More Formal, More
  Casual and Another Word
  (`AIAction.mustChangeText`) exist to change the text, so they never say that
  (`AIActionController.unchangedMessage`): a reply whose segments equal the originals (edge
  whitespace ignored) is "<provider> returned the same text. Try again." ("Your AI…" for Other,
  the progress card's naming), and one whose revisions were all REFUSED by the structure guard is
  the unusable-response message. The prompts also ask for it: Rephrase "always change the wording",
  Trim "always remove at least some words", Cut in Half, Simplify, More Formal, More Casual and
  Another Word "never return … unchanged / the same word" (2026-11-14: Rephrase "say the same
  thing in different words"; Simplify "plainer words and shorter sentences"; More Formal / More
  Casual "shift the tone, keep the meaning, the facts and about the same length"). `scripts/ai-stub-server.py` honours the same contract (its `--self-check`
  asserts it).
- **Another Word** (2026-11-13) is an edit action like the others (`AIAction.anotherWord`, raw
  value `anotherWord`): instruction "return one different word, or a very short phrase … same
  meaning, same part of speech, matching its capitalization. Never return the same word."; progress
  "Finding another word with <provider>…", review card "Word ready", the same one-change review.
- **Find** (the menu's "Find ▸ Weakest Sentences / Long Sentences"; "Mark" until 2026-11-14 —
  the writer asks the AI to find sentences, not to mark them; `isMark`, `.marking` and the case
  names predate the rename) changes nothing: it shows `.marking(ranges)` as layout-manager temporary washes in
  `HistoryPalette.markWash` (2026-11-13: an OPAQUE ink wash, 0.12 light / 0.20 dark — the
  translucent History tint it used was barely visible on a dark page; `HistoryPaletteTests` pins it
  further off the page than the History tint, ≥ 1.2:1, with the text AA); the reply's 1-based sentence numbers are bounded before any `Int`
  conversion, deduped, and capped at `max(1, ceil(n/3))`, lowest numbers kept.
- **Counted messages are real plural variations** (2026-11-14): "%lld sentences found" (Find)
  and "%lld corrections suggested" (Proofread) carry `one`/`other` for es/fr/de and `other` for
  ja/zh-Hans, as `LocalizationCatalogTests` requires. ("1 change suggested" is a fixed message: a
  Rewrite-family action is one change.) 0 never reaches them — it becomes "No changes suggested."
  / "No sentences found.".
- **Not hands-on verified yet** (owed in GUI QA): the struck/highlighted change, keys and cards on screen, dead keys and IME
  hand-off (ja, zh-Hans, ⌥E), Focus/ruler assists (not mirrored in the overlay, so they vanish
  during a review), VoiceOver, German consent label fit.

## AI actions in the text view (2026-11-12)

`LineformTextView+AI.swift`; the controller is `AIActionController` (Lineform/AI).

- **Context menu.** After Paste and Replace With…: separator, Rewrite ▸ (Trim, Cut in Half, ─,
  Rephrase, Simplify, More Formal, More Casual — `AIAction.rewriteMenuGroups`, 2026-11-14:
  Rephrase replaced the directionless Rewrite), Proofread, Find ▸ (Weakest Sentences, Long
  Sentences). ABSENT, not disabled, unless
  `aiAvailabilityHandler` says yes for a non-empty selection — a whole-document structure
  analysis, so it is asked only when the menu is built. Both submenus carry
  `MainMenuIconDecorator.excludedMenuIdentifier`. The group is chosen by
  `LineformTextContextMenuPresentation.aiMenuEntries` (2026-11-13): a SINGLE-WORD selection
  (`isSingleWord`: trimmed, no whitespace inside, at least one letter) gets **Another Word** in
  place of the Rewrite submenu, with Proofread; **Find ▸ appears only when the selection touches
  at least two sentences** (`AISentenceSplitter`, counted only for multi-word selections). There
  is no no-selection case: the AI group needs a selection, so Find never runs on the whole
  document. AI actions have no main-menu entries.
- **One decision = one ⌘Z.** `applyAIEdits` opens ONE undo group and runs every edit through
  `shouldChangeText → textStorage.replaceCharacters → didChangeText`, so History hears each edit
  from its single user-edit source in pre-change coordinates. `breakUndoCoalescing` and
  `setActionName` happen INSIDE the open group: both register with the undo manager, and outside
  a group (an undo manager with `groupsByEvent` off) they raise. An edit that would split a
  composed character or touch a line ending / BOM is skipped, never widened.
- **Read-only review.** While `isAIReviewActive`, `shouldChangeText` refuses every edit except the
  review's own (`performAIEdit`) and History's (`performHistoryEdit`). A backstop: the review overlay
  holds focus. `insertTypedText` clears the flag itself before typing — the controller ends the
  review synchronously, before SwiftUI pushes the new state, so the ending keystroke is not refused.
- **Keys.** Esc (`cancelOperation:` in `doCommand(by:)`, after History's handling) cancels a
  running request, else dismisses marks; otherwise it is not taken.
- **Marks** are layout-manager TEMPORARY `.backgroundColor` in `HistoryPalette.tint` — the text
  storage is never touched — re-inked on a theme change, and dismissed by any real edit.
- **History.** An accepted review records one passage per CHANGED paragraph of the selection
  (`AIActionController.acceptedPassages`; accepted edits never add or remove a line ending, so
  original and accepted lines pair up). Before this, a multi-paragraph accept recorded one passage
  spanning the paragraphs.

## Selection toolbar and the AI comment card (2026-11-17)

> **2026-11-24:** the comment card is no longer opened — the toolbar's Ask opens the AI drawer
> (§ The AI drawer and sheet). The code below remains until the selection toolbar's redesign removes it.

`Lineform/Editor/SelectionToolbar.swift` (views, `SelectionToolbarPresentation`) and
`LineformTextView+SelectionToolbar.swift` (showing, placing, commands). Mockup of the agreed design:
`docs/superpowers/specs/2026-11-17-selection-toolbar-mockup.html`.

- **What it is.** A floating card over a text selection in the editor: Comment (only while an AI is
  connected) · Heading ▾ (Title ⌘1, Section ⌘2, Heading 3–6, Body ⌘0) · Bold · Italic ·
  Strikethrough · Code · List ▾ (Bulleted ⇧⌘8, Numbered ⇧⌘7, Blockquote) · Link. Every command is
  the Format menu's own selector sent to the text view; right-click and the Format menu are
  unchanged and remain the keyboard/VoiceOver route. Plain-text documents get no formatting
  buttons (and no bar at all without an AI). The two menus are native `NSMenu`s popped under their
  button, key equivalents shown (grey, right-aligned — the menu's own rendering).
- **When it shows.** `setSelectedRanges` → `selectionToolbarSelectionDidChange`. Mid-drag
  (`stillSelecting`) it hides; once a selection settles it shows — but only for a selection the
  WRITER made here: a left-mouse event inside this view's visible rect, or a key while this view is
  first responder (`isUserSelectionEvent`). Find, an outline jump, undo and other programmatic
  selections never summon it. It hides when the selection collapses (a click, typing), on Esc
  (`doCommand`, after History's handling and before the AI's), in History mode, while an AI request
  runs or a review is up, while marks are shown, and during IME composition. Selecting is not
  typing, so it never interrupts writing.
- **It holds still (2026-11-17, after hand-testing).** Placed ONCE, when a new selection settles;
  never re-placed after that — not by a formatting command, a scroll or a theme change (a theme
  change only re-inks it). A formatting command runs with `isAdjustingSelection` set and the bar
  then adopts the resulting selection as its `anchorRange`: commands rewrite the text and move the
  selection programmatically, sometimes through an empty selection, which used to hide and re-show
  the bar (a visible flash) and re-place it over the new text (it "moved with the text").
- **Dragging.** The bar and the card drag by any part that is not a control (a `DragGesture` on the
  root, minimum distance 3). The move is computed in SCREEN space from the press point, recovered
  as `NSEvent.mouseLocation − translation` on the first change (the gesture is recognised a few
  points in, and the view moves under the pointer, so its own coordinates would drift); the
  release applies the final position too, or a fast drag stopped short. Kept inside the text view.
- **Drag grip.** The comment card shows Apple's drag-handle symbol (`line.3.horizontal`, small,
  30% ink) in its top-right corner as the "you can move this" hint, with a 26 × 26 pt grab target
  (the corner, not just the glyph), an open-hand cursor and a "Drag to move" tooltip. The note keeps
  fully clear of it on the right (its I-beam must not overlap the hand). SF Symbols has no six-dot
  grip (`circle.grid.2x3` does not exist). The editor's `cursorUpdate`/`mouseMoved` stand down over
  the card (`isEventInsideFloatingControl` includes the toolbar's hosting view): otherwise the
  editor re-asserted its I-beam on every move and the hand flickered.
- **The card grows only downward.** `SelectionToolbarHostingView.pinnedTop`: NSHostingView re-sizes
  itself when the note wraps and moved its origin too, so the card grew up AND down. Every explicit
  placement goes through `move(to:)`, which pins the top edge; any other origin change keeps it. The
  root is also pinned to the top of the hosting view, so the frame catching up one pass later
  never shows the content centred.
- **Opening the comment card in place.** The card is measured BEFORE the switch on a throwaway
  `NSHostingView`, its frame set, then the mode changes — so the bar stays on screen until the card
  replaces it at the same centre, growing upward from the bar's bottom edge when the bar sat above
  the selection (`placedAbove`), downward from its top edge otherwise. Switching first and placing
  on the next runloop showed the old frame with the new content, a blank, then a jump below.
- **Placement.** A subview of the text view (so it scrolls with its text). Centred over the selection's FIRST line, 8 pt above it; below the LAST line when
  there is no room above inside the visible rect; always clamped into the visible rect
  (`SelectionToolbarPresentation.origin`, unit-tested). The last line is laid out only when the
  bar cannot sit above the first — a Select All on a long document would otherwise force layout of
  everything. The hosting view's size comes from `intrinsicContentSize`: with `sizingOptions = []`
  its `fittingSize` read 0 × 0 on first show and the bar landed half over the selected line.
  Menu anchors are button frames in a NAMED coordinate space on the root view; `.global` is not the
  hosting view's space and put the menus at the far side of the window.
- **Comment card.** Replaces the bar in place: the AI's name chip ("Your AI" for Other), a note
  field ("What should change?"), an **Action** pop-up (Custom, then the context menu's AI group with
  its own rules — one word: Another Word + Proofread; Find only for two or more sentences — shown
  flat, so Find's items read "Find Weakest Sentences" / "Find Long Sentences"), and Send. Return
  sends, Esc closes (and gives the selection back). Custom needs a note; any other action may be
  sent with or without one. It sends `AITextCommand.run(action, anchorRange, note:)` against the
  range the bar was shown for, then the ordinary review takes over (nothing changes until Accept).
- **The note wraps, under the chip.** The note is a plain `NSTextView` (`SelectionNoteTextView`),
  not a SwiftUI `TextField`: a `TextField` cannot indent only its first line, so wrapped lines
  started under the first line's text and left an empty column below the AI chip. Now the first
  line is indented by the chip's width (`firstLineHeadIndent`, the chip overlaid on it) and wrapped
  lines run back to the card's left edge. Only the FIRST paragraph is indented: a line added with
  ⇧/⌥Return starts at the left edge too (`applyIndent` re-styles after every change, since a new
  paragraph inherits the indent of the one it split from). The chip is deliberately small and quiet
  (11 pt medium, a faint accent fill) so it does not out-weigh the note. Up to ten lines, then it scrolls; a long note wraps
  instead of running off to the right. Return sends; ⌥Return or ⇧Return adds a line; Esc closes —
  all in `doCommand(by:)`, never `keyDown`. Its ink is pinned to the card's appearance (AppKit
  colours resolve against the view's appearance, not SwiftUI's colour scheme). The hosting view reports content
  size changes (`SelectionToolbarHostingView.onSizeChange`, from `invalidateIntrinsicContentSize`)
  and the card keeps its TOP edge and grows downward, moving up only if it would pass the bottom of
  the visible text. Return still sends; ⌥Return adds a line.
- **Selection while the card has focus.** The note field takes first responder, and AppKit paints
  an inactive selection OVER layout-manager temporary attributes, so a held highlight alone stayed
  faint grey. The live selection is collapsed while the card is open (guarded by
  `isAdjustingSelection` so the toolbar does not react to its own change) and the passage carries
  the highlighter stroke through `heldHighlightRange` (drawn behind the text like the selection,
  never a text or layout attribute; see "Highlighter selection"); Esc restores the selection.
- **Cursor.** The bar and the card's button row carry `CursorRectView(cursor: .arrow)` (the same
  fix as the floating cards and Settings); the note field keeps its I-beam. Synthetic pointer moves
  in automation do not produce cursor updates, so this is verified by hand, not by a test.
- **The note on the wire.** `AIActionPrompt.editPrompt` / `markPrompt` take `note:`: trimmed,
  sent as `"note"` in the user JSON (never spliced into the system text), plus one system line
  (`noteInstruction`). `AIAction.custom` ("Change the passage the way the writer's note asks") is
  an edit action that must change the text; `AIActionController.run` sends nothing for Custom
  without a note, and Try Again resends the same note (`reviewNote`).

## Whole-document AI (2026-11-22)

Ask AI for the whole document: the Mac's **Edit ▸ Ask AI…** with nothing selected, and the
iPhone's **Menu ▸ Document ▸ Ask AI…**. Both open the ordinary comment card or field for the
whole document, and the writer's Send runs `AIActionController.runWholeDocument`. With a
selection, the Mac's Edit ▸ Ask AI… opens the selection toolbar's comment card, exactly as the
toolbar's Ask button does, with no length policy. The iPhone row is always for the whole document.

- **One length policy, before anything opens.** `WholeDocumentAIPolicy.decision(for:)` in the
  package measures what would be SENT: the document's prose segments
  (`MarkdownStructureMap.proseSegments`), never code, front matter or other structure.
  - Up to `confirmWordCount` (1,500) words: `.run`. The comment opens at once.
  - Above that: `.confirm(words:)`. "Send the whole document (%lld words) to %@?", with Send and
    Cancel. Cancel is the default, so Return never sends a whole document by accident. The
    recipient is the provider's name, or Other's host (`recipient(for:otherEndpoint:)`).
  - Past `AILimits` (24,000 UTF-16 units of prose, or 400 segments): `.refuse`. The message card
    shows `refusalMessage` ("Select a part of the document — about 4,000 words at most."). No
    comment opens, nothing is sent and the Keychain is not read.
- **The controller refuses too.** `runWholeDocument` checks the policy again before
  `resolvedConnection()`, so a stale Send cannot read the key or send. Find counts sentences, so
  it can still pass the policy and go over the limit; in whole-document mode it then shows the
  same refusal, and Try Again keeps the mode.
- **Enablement.** Connected, an editor on screen (not Read), an editable document with text in it
  (not empty or only white space: `AskAICommand.hasText`, `DocumentSection.hasText`), and no
  request or review in progress; on the Mac, not in History mode. Absent on iPhone when it cannot
  act; disabled on the Mac, where the menu item always exists. The Mac publishes the item's state
  when the editor appears too (`AskAIMenuHandlers`), so it is enabled at launch when already
  connected. No keyboard shortcut.
- **Where the comment goes.** The Mac shows the comment card at the top centre of the visible
  editor, with no highlight; Esc puts the caret back. On iPhone the row closes the Menu sheet, and
  the screen runs `SelectionController.askAIForWholeDocument` from the sheet's `onDismiss`
  (a confirmation cannot be presented over a closing sheet). The confirmation is a
  `UIAlertController` whose `preferredAction` is Cancel. The comment field's range is the whole
  text (`anchorRange`, `isWholeDocument`), and Cancel puts the caret back where it was. On both
  apps the card carries a quiet "Whole document" subtitle (`SelectionToolbarModel.isWholeDocument`,
  `SelectionToolbarPresentation.wholeDocumentSubtitle`). On iPhone any change closes the field (an
  edit, a selection, an outside replacement), and Send runs the policy again: above the count the
  writer confirmed it asks again, past the limit it refuses.
- **The review.** The same overlay and cards as a selection's review, over the whole document.
  Every accept is re-verified with `MarkdownStructureGuard` and is one undo group. Leaving the
  review collapses the selection to `caretEnd`.
- **Privacy wording.** Every place that said only the selection is sent now names both cases: the
  passage you select, or the whole document when you choose Ask AI for it (`Privacy.md`,
  `Help.md`, `web/privacy.html`, the iPhone's Settings note). They also say what Find sends (each
  whole sentence the selection touches, or every sentence of the document), and the AI wording in
  `Privacy.md` and `web/privacy.html` covers both apps ("your device's Keychain"; "Connect Your AI
  (Lineform ▸ Connect Your AI… on Mac, Menu ▸ Settings on iPhone)"). The public marketing privacy page
  lives in its own repository; the owner updates it before this ships.
- Tests: package `WholeDocumentAIPolicyTests`; Mac `WholeDocumentAICommandTests`; iPhone
  `WholeDocumentAITests`.

## AI review overlay and cards (2026-11-12)

> **2026-11-24:** the bottom-right cards are gone (`AIReviewCards.swift` deleted). Progress,
> messages, Find's count and the decisions live in the AI drawer (§ The AI drawer and sheet); the
> overlay below is unchanged and nothing covers the editor's bottom any more (`bottomObscured: 0`).

`Lineform/AI/AIReview*.swift`, wired in `EditorContainerView` (one `AIActionController` per editor,
the app's one `AIConnectionStore.shared`).

- **The suggestions are an overlay, never the buffer.** While `state == .reviewing` in Write, an
  `AIReviewSurfaceRepresentable` (an `NSScrollView` + `AIReviewTextView`, a TextKit 1 stack like the
  editor's) lies exactly over the editor. It shows `AIReviewComposition`: for each PENDING change, the
  document's own original struck through and dimmed (TEMPORARY `.foregroundColor`
  `HistoryPalette.recededInk` + `.strikethroughStyle` single), then the replacement on a
  TEMPORARY `.backgroundColor` `HistoryPalette.reviewInsertTint` (the mockup's accent wash, returned
  opaque; ≥ 1.15:1 off the page with AA text on it, pinned in `HistoryPaletteTests`). Decided changes
  contribute nothing.
- **Inks inside a replacement are measured against the TINT.** `readableInk` puts the link ink at
  exactly 4.5:1 against the PAGE, so any visible tint takes it under AA (3.25:1 on Night; Quiet's
  inline code also fell to 4.497:1). No tint light enough to fix that is still visible, so the tint
  was NOT changed: `present` re-inks each storage foreground run in a replacement through
  `HistoryPalette.reviewReplacementInk` (a temporary attribute), which keeps on the tint the
  contrast the ink had on the page, up to AA (`Theme.readableInk(_:minimumRatio:on:)`). Body text
  already passes and is left alone; muted Markdown markers stay as muted as they were.
- **Option A, no pills (QA 1.8).** Build 38 put a ✓|✕ pill (a U+FFFC attachment) after every change
  and made the struck original a click-to-keep toggle. Both are gone, with the pill's hit-testing,
  ← / → navigation and the Keep / Next / Previous VoiceOver actions: one action is one change, decided
  on the card or with Return (accept) / Esc (end = reject; nothing pending is applied). The overlay
  takes no clicks and keeps an ARROW cursor (`resetCursorRects`, `cursorUpdate`, `mouseMoved`).
  Temporary strikethrough was pixel-checked to draw (TextKit 1 documents temporary attributes as
  "colours and underlines"; strikethrough is honoured too).
- **Drawn from `parts`, sentence by sentence.** The composition walks `AIChange.parts`, never the
  whole span: the span crosses list markers and line endings, which would otherwise be struck AND
  repeated. Text between parts is copied once as document text. Inside a part,
  `AIReviewComposition.differingSpan` drops identical leading/trailing SENTENCES
  (`enumerateSubstrings(.bySentences)`, as `AISentenceSplitter`; exact UTF-16) and the whitespace the
  two sides share at the remaining edges, so a paragraph whose middle sentence changed strikes that
  sentence alone. When what differs is a whole physical line (starts at a line start, ends before its
  terminator or at the end of the text), the replacement goes on its own line using
  `MarkdownLineEnding.inForce` — overlay only, never written; otherwise it follows inline after
  `AIReviewSession.separator`. "Whole line" also covers ALL of a line's prose after its Markdown
  marker prefix (`- `, `1. `, `> `, `- [ ] `, nested `> - `, indented): the replacement line then
  repeats that prefix so it reads as the same list/quote item (`wholeLineMarker`; overlay only, the
  document edit is unchanged). A leading U+FEFF on the document's first line is skipped before
  matching and never copied into the repeated marker. Prose before the change on the same line keeps
  it inline. Everything before the first change is byte-identical to the
  document and `matchGeometry(of:)` copies the editor's inset, padding, container width, frame width
  and paragraph style, so its lines sit on the editor's.
- **Scroll hand-over is by CHARACTER, never pixel y.** Past the first change the overlay is taller
  than the document (it also shows the struck originals), so a copied `bounds.origin.y` showed
  other text — a visible jump on every Esc / last decision, and on make when the selection began
  above the viewport. `topAnchor(of:)` takes the first character of the top line (and the offset
  into it); `AIReviewComposition.overlayIndex(forDocumentIndex:)` / `documentIndex(forOverlayIndex:)`
  map it through the composition's `insertions` (separators, line breaks and replacements — text the
  document lacks — map to the document index they stand at, the end of the struck original); `originY(in:showing:offset:)` puts that
  character's line at the top. On make it is applied now and again on the next turn (once SwiftUI has
  sized the scroll view); dismantle returns first responder to the editor. **The offset may be
  NEGATIVE** (2026-11-13): at rest at the top of a document the visible top is in the
  `textContainerInset`, above the first line; `topAnchor` clamped that to 0, so the overlay opened
  one inset (~28pt) lower and the whole document jumped up when a review started (and back when it
  ended). `LineformTextViewAITests.testReviewScrollHandOverKeepsTheTopInset` round-trips visible tops
  0, 10, 28 and 120 through `topAnchor`/`originY` on a windowless scroll view.
- **Review styling is temporary attributes only.** `MarkdownSyntaxHighlighter.highlight` resets every
  storage attribute over its range, so nothing review-specific lives in the storage: strike, dimming
  and highlight are all layout-manager temporary attributes, cleared and re-added on every present.
- **A decision redraws only its span.** The first `present` (and a profile change) is a whole pass.
  A decision's composition differs from the last only around the decided change, so `present`
  replaces just the differing UTF-16 span (`differingSpan`), re-tokenizes just its lines
  (`refreshTokens`; the analyzer is line-local, so this equals a whole pass — asserted), re-sets
  the strike, dimming and highlight, and does NOT `sizeToFit` (that lays out the whole document after the
  span; background layout grows the view instead). It also never sets `font` / `textColor`, which
  rewrite the whole storage. Measured at 700 KB: whole pass ~600 ms (~500 ms of it the full layout,
  ~80 ms highlighting), a decision ~11 ms. The one-time ~600 ms when a review opens on a very large
  document remains — the same full layout the editor pays when the document opens.
- **Keys: the overlay ROUTES, the editor still never intercepts `keyDown`.** In the overlay's
  `keyDown`, a key that is not a review key (arrows, Return/Enter, Esc, Page Up/Down, Home/End) and
  carries no ⌘/⌃ (and is not a function key) ends the review synchronously (`.end`), drops the editor's
  backstop (`prepareForAIHandOff`), makes the editor first responder and RE-SENDS the same event to
  `editor.keyDown`. The editor's own input context then handles it: plain text, dead keys (⌥E, ⌥U,
  ^ on ABC/French/German) and the first key of a Japanese/Chinese composition. Ending the review in
  `insertText` instead dropped that first keystroke — a dead key or an input method never reaches
  `insertText` on its first press. Review keys go to `interpretKeyEvents` (a NON-editable
  `NSTextView` drops key events before key binding — verified), and are decided in `doCommand(by:)`.
  `insertText → .typed` and `setMarkedText → .end` remain as fallbacks. The overlay also takes first
  responder in `viewDidMoveToWindow`: the representable's next-turn grab could run before SwiftUI put
  the view in a window, with no later update, so Return went to the read-only editor and did nothing
  until another key caused an update (hand-tested). The first change is current from the moment the
  session opens. Window-free tests cannot
  prove LineformTextView types from a re-sent event (its `keyDown` types nothing without a window);
  a plain text view stands in.
- **Undo can't reach underneath.** The overlay's `undoManager` is an empty private one: ⌘Z during a
  review is disabled rather than popping the document's stack (Task 7's open concern).
- **VoiceOver.** The overlay carries `accessibilityCustomActions` — exactly Accept Change, Reject
  Change (while a change is current) and End Review; its AX value is the composition as drawn.
  Progress is announced by the controller, never written into an AX value.
- **Cards (QA 1.8).** One floating card in the BOTTOM-TRAILING corner of `editorContent` (an
  overlay, never a laid-out bar), at the default-app card's inset (16), corner (12), padding (h14
  v13), type (title 13 semibold, body 11.5) and ✕ (18×18, 9pt bold, −2 offsets, top-trailing).
  `AIStatusCard`: a running request (spinner in the default-app card's 26pt icon slot,
  "Rephrasing with ChatGPT…", "Making it more formal with Claude…", "Esc to cancel", ✕ cancels), a
  message (steps aside after 8 s) or Find's count ("3 sentences found", "Esc clears highlights").
  `AIReviewCard`: "Rephrase ready" / "Simpler version ready" / "More formal version ready" / "More
  casual version ready" / "Trim ready" / "Cut ready" / "Word ready", "Return to accept · Esc to
  reject"; Proofread "Proofread · 2 of 4", "Return to accept · Esc to reject · arrow keys to move"
  (`title(for: session)`, `reviewHint(for:)`). Then Try Again (a small bordered icon button,
  `arrow.clockwise`, label and tooltip "Try Again"), Reject (bordered), Accept All (Proofread,
  2+ left; `offersAcceptAll`) + Accept (prominent). The row is a `ViewThatFits`: when it does not
  fit (German with Accept All) Accept All drops to a row of its own rather than truncating. Reject
  sends `.rejectCurrent`, ✕ `.end`. **Try Again** (2026-11-13) sends `.retry`: only while
  nothing is accepted, the controller ends the review (a reject — nothing was ever applied, so the
  original is untouched) and runs the SAME action on the session's `selectionRange` again,
  showing the normal progress card and then a new review. The retry's system prompt gains one
  last line, `Give a different result than: {"segments":[…]}`, holding the reply segments of the
  suggestion just discarded (`AIActionPrompt.editPrompt(_:segments:avoiding:)`; the user message is
  unchanged, and the list is dropped if it no longer lines up with the segments). A retry that
  comes back identical to the ORIGINAL gets the usual "returned the same text" message. No key
  shortcut. Both HUG their content up to `AnnouncementCard.maximumWidth` through `AICardWidthCap`
  — `.frame(maxWidth:)` grows to the cap whenever the overlay offers more, which was the old review
  card's dead space. Checked offscreen (NSHostingView + cacheDisplay) in Light and Quiet-dark next
  to the default-app card, at 720pt and the 220pt minimum content width. While an AI card is up the
  announcement / default-app card is hidden. `usesDarkChrome` is threaded. All floating cards
  (announcement, default app, AI) share ONE `FloatingCardChrome` modifier. The card's arrival and
  departure animate on `aiCardKind` from a persistent `ZStack`.
- **Composition cache.** `AIReviewCompositionCache` rebuilds only when the session or the editor's
  text changes; the container body re-evaluates far more often.
- **A refusal is seen, not only announced.** A refused accepted result (verified when the review
  ends) becomes `state = .message` (the status card). The review card never draws a notice.
- **The overlay draws decisions as they are made.** A pending change: original struck in the
  receded ink, replacement highlighted — the CURRENT one on `reviewInsertTint`, the other pending
  ones (Proofread) on the lighter `reviewInsertOtherTint` (0.07 light / 0.14 dark; AA-tested, links
  re-inked on it). An accepted (not yet applied) change: its replacement, plain, in place of the
  original — `AIReviewComposition.Insertion.documentLength` records the hidden original, so the
  index mapping (scroll hand-over) stays exact. A rejected one: the document. Rewrite-family
  changes are drawn at the SENTENCE that changed (`changedSentencePairs`: same sentence count and
  not all changed → each changed sentence struck with its replacement inline after it); every
  sentence changed, or sentences merged / split (Cut in Half), keeps the whole-span display (a
  whole line stacked on its own line). Proofread corrections are always inline. A LINE whose prose
  is split by links, code spans or other inline structure into several CHANGED segments is shown
  whole (2026-11-14): the line's prose struck, then its whole new text stacked below with the
  marker repeated (`AIReviewComposition.lineContent`) — interleaved pieces around a link were
  unreadable. **The card never covers the current change**: the overlay knows the card's measured
  height (`AIReviewCardHeightKey`, + inset + 8) and, when a review opens, the card is measured, or
  the current correction changes, scrolls the LEAST amount that puts the change's BOTTOM above
  the card's top (`revealOriginY`) — and not at all when it already is, so the no-jump fix holds.
  The rect is the union of EVERY drawn range of the change (struck, replacements, stacked lines),
  measured after laying the overlay out from the top: a first-line anchor and non-contiguous
  layout's estimated heights left a multi-line change's last lines under the card. A change taller
  than the room above the card is scrolled so its TOP sits at the visible top. The overlay takes
  ← / → (`.move`) and a click on a pending change (`.select`); its accessibility actions add Accept
  All and Next / Previous Change while 2+ are pending.
- **Find & Replace ends the review** (`replaceCurrentMatch` / `replaceAllMatches` call
  `endAIForDocumentChange()` first, like typing). Before this the backstop refused the edit after the
  search state had already moved on. The representable also drops `isAIReviewActive`
  (`keepsReviewBackstop`) BEFORE applying a requested replacement in the same update.
- **Where AI ends.** Leaving Write, entering History mode, a tab or document swap
  (`resetTransientDocumentState`, BEFORE `historyController.close` so accepted changes are recorded in
  the outgoing History) and window close call `endReview()` then `abandon()`. Live reload, Read-mode
  checkbox/image rewrites and Convert Text Format call `abandon()` (nothing applied or recorded). An
  action chosen in Split switches to Write as its request starts (`AIActionModeHandlers`).
- **ATS.** Plain `http` to `127.0.0.1` and `localhost` (the "Other" provider) works with no ATS key:
  checked from the test host against the stub. `ReleaseResourceTests.testATSAllowsAtMostLocalNetworking`
  permits at most `NSAllowsLocalNetworking`, never arbitrary loads.

## Highlighter selection (2026-11-24)

The caret is the highlighter's blue on both apps (owner review 2, 2026-11-24): the Mac's
`insertionPointColor` and the iPhone's `tintColor` (which also colours the selection handles) are
`HighlighterSelection.caretColor(for:)` — #2F6BDE on a light page, #6F9BFF on a dark one.

The editors' selection is a calm marker stroke instead of the system's flat fill (iPhone TestFlight
feedback §21; mockup `Lineform-mobile/docs/mockups/selection.html`). Both apps share the shape and
colour (`Packages/LineformCore/.../Editor/HighlighterSelection.swift`) and the line measuring
(`.../Markdown/Rendering/HighlighterSelectionLayout.swift`, TextKit 1 on both platforms).

- **Shape.** One straight stroke per line fragment the selection touches. Its box is the selected
  glyphs' extent (a line break is never painted; a selected empty line gets a 4 pt nib) and the
  line's pitch + 2 pt, centred on the glyphs and capped at 1.45 × the text height, so consecutive
  lines just touch with about 2 pt of overlap and a loose line height leaves a calm gap. The ends
  overshoot by 2–8 pt (left) and 1–10 pt (right), lean a little, and have a slightly rounded nib;
  top and bottom edges are only very slightly soft. Every varying value is a hash of the line
  fragment's first character index (the mockup's `rnd`), so a stroke never shimmers while a drag
  extends the selection.
- **Colour.** Lineform blue #2F6BDE at 19 % on light pages; #6F9BFF at 30 % on dark ones
  (`usesDarkChrome`). Each line is its own fill, so the overlap darkens like ink laid twice.
  **Increase Contrast** (Mac: `accessibilityDisplayShouldIncreaseContrast`, observed; iPhone:
  `accessibilityContrast == .high` or Darker System Colors) raises it to 34 % / 38 % and fills all
  lines as ONE shape, so overlaps never double. On a dark page a stronger blue LIGHTENS the ground
  under light ink, which is why the dark step is small. `HighlighterSelectionTests` asserts body
  ink on one fill is AA (4.5:1) in every theme at both strengths, and ≥ 3:1 on the calm overlap
  sliver.
- **Never stored.** Strokes are drawn behind the glyphs and never written to the text storage
  (nor as layout-manager temporary attributes), so copy, undo, autosave and the file never see them.
- **Mac** (`Lineform/Editor/HighlighterSelectionDrawing.swift`, `LineformTextView`).
  `selectedTextAttributes` is `[.backgroundColor: .clear]`; `drawBackground(in:)` paints the strokes
  after History's fills and Find's matches and before the Reading Ruler, so they sit under the
  glyphs. `setSelectedRanges` re-measures the VISIBLE lines only and invalidates just the lines
  whose stroke changed (old and new paint bounds, which include the overshoot AppKit's own
  selection invalidation would miss); typing with a caret costs one empty check. AppKit selection
  behaviour, Find, History's receded ink and the AI review overlay are unchanged. The comment
  card's held passage (`heldHighlightRange`) is stroked the same way. Tests:
  `HighlighterSelectionDrawingTests` (rendered pixels, no storage change, determinism).
- **Read/Split preview is unchanged** (system selection). Its code blocks, tables and callouts
  paint opaque backgrounds after `drawBackground`, which would hide a stroke drawn there; doing it
  properly needs a different drawing hook, so it was left out.
- **iPhone**: `iphone-app.md`, "Highlighter selection".

## Open bug: "Edited" stays in the title bar after a live reload (found 2026-11-06, not fixed)

**Seen on:** installed 1.7.5 (build 37, TestFlight), macOS 27.0.1.

**Steps:** open a file and leave its window open. Permanently delete the file (no Trash), create a
new file with the same name and different text, then open it from outside Lineform. AppKit re-shows
the existing document, and the window reconciles with disk when the app becomes active.

**Expected:** new text, the "Updated" flash, and no "Edited" in the title bar.

**Actual:** the new text and "Updated" flash appear, but the title bar still shows "Edited" under the
file name, and it was still there about eight seconds later. The file on disk stayed correct, and
closing the window showed no save prompt, so this looks cosmetic. Nothing was lost in the one run.

**Not verified:** whether any other external rewrite shows it. It was seen only in this one flow, and
ordinary live reload was not rechecked.

**Likely cause (untested):** `applyReload` writes `document.text` through the `FileDocument` binding
and then clears the change count synchronously. SwiftUI registers that binding write with the
`NSDocument` asynchronously, so it can mark the document edited after the clear. The comment in
`LineformSidebarFileOpener.replaceCurrentDocument` describes this same ordering, and that path adds a
deferred re-clear on the next main-queue turn. `applyReload` has no such re-clear.

**To fix:** reproduce on the steps above, confirm the cause, and add a test if the ordering can be
asserted. If the deferred re-clear is the fix, make sure it cannot wipe an edit typed in that same
turn: a real edit must keep its dirty state and autosave.

## The AI drawer and sheet (2026-11-24)

Supersedes the bottom-right AI cards (§ AI review overlay and cards) and the selection toolbar's
comment card (§ Selection toolbar and the AI comment card) as the place the writer talks to the AI.
The reference design is the approved prompt-words mockup (v11, `Lineform-mobile/docs/mockups/
prompt-words.html`; decisions in the 2026-11-23 TestFlight notes §8, §9, §9e and §15). Everything
that touches the document is unchanged: `AIActionController` runs the request; the review is still
the overlay (`AIReviewTextView` / `AIReviewOverlayTextView`) with the editor refusing edits while
`isAIReviewActive`; accepts go through the one structure-guarded, one-undo-group path; History
records once when the review ends; the Keychain is read only inside a run; whole-document requests
go through `WholeDocumentAIPolicy`; nothing is sent while the writer types.

**Where it lives.**
- Mac: the right-side inspector, the SAME `.inspector` slot as Reading Experience, one at a time
  (`EditorInspectorContent`, `AIDrawerView`, `AIConversationStore` in `Lineform/AI/AIDrawer.swift`).
  `isShowingReadingInspector` now means "the inspector is open"; the toolbar band and the Sonoma
  workaround follow it as before, so no inspector rule moved, and the tab bar stays inside
  `editorShell`. Same column width as Reading Experience (min 280, ideal 320, max 380). Opened by
  Edit ▸ Ask AI… (`AskAIMenuHandlers` → `openDrawer`; enabled whenever connected with an editable
  editor holding text, even mid-request: it only opens the drawer), the toolbar's AI button (an
  icon, `sparkle`, only while connected), the selection toolbar's Ask (it posts the same `askAI`
  notification for its window), and any AI action that starts elsewhere (the context menu's
  Rewrite / Proofread / Find: the drawer opens on `.running`). Aa switches the slot back; a
  disconnect closes the drawer. The drawer has a ✕ and no title.
- iPhone: the AI split (2026-11-26; `AISplit` with `AISheetView` as its card,
  `LineformiOS/AI/AISheet.swift`): the page becomes a rounded top card and the conversation a card
  under it; the grabber drags it up to a sheet or down to close; no ✕. The Mac view takes
  `phoneLayout` (`AIPhoneLayout`) only there: the quick actions scroll inside the card, and while
  the writer types to the AI they go and the field grows. Details: `iphone-app.md` § AI actions.
  Ask AI on the selection row opens it (`SelectionController.openAISheet`; the row goes, the
  selection stays). Menu ▸ Ask AI… runs the whole-document policy first, collapses the selection to
  a caret and opens it; the count the writer confirmed is not asked again
  (`AIConversation.confirmedWholeDocumentWords`), a larger one is. Read closes it. The sheet's top
  feeds `aiCardTopInWindow`, so the review overlay keeps the current change above it.
- The view is ONE SwiftUI file compiled into both apps, `Lineform/AI/AIConversationView.swift`
  (`AIConversationMetrics` per platform: thumb-sized on iPhone with a 44 pt minimum target;
  `AIConversationStyle` from the theme — Quiet draws a dark blue-grey writer bubble and a
  lighter-grey AI bubble with no shadow). Its only per-platform part is the input's text view.

**The conversation** (`AIConversation`, LineformCore). Memory only, never written. Mac: one per
open document (`AIConversationStore`, keyed by tab ID + document ID; a closed tab or a replaced
document drops it). iPhone: `SelectionController.conversation`, reset from
`OpenDocument.onDocumentSwap`. It attaches to the controller and mirrors its state: `.running` → a
working bubble (plus a request bubble when the run started elsewhere); `.reviewing` → a suggestion;
`.answer` → an answer; `.message` → a notice; `.marking` → "N sentences found". `.message` and
`.answer` are dismissed on the NEXT turn — never inside the `@Published` willSet being observed, or
the outer assignment would overwrite the dismissal.
- Start: the session note above the seven quick actions (`AIConversation.quickActions`), centred.
  Typing fades both; once anything is sent they are gone. A Reject that leaves nothing brings the
  start back.
- Requests go to the editor's selection when the writer sends (`target`); with nothing selected,
  to the whole document through the policy (`confirmWholeDocument`). A typed instruction while a
  suggestion is pending ends that review (nothing applied) and goes to the same range.
- A suggestion shows ONLY the new text (`AIReviewVersion.displayText`: the selection with every
  change accepted). Accept / Reject / Try Again are three equal pills above the input, only while
  pending. Accept is `.acceptAll` (Proofread's corrections together) and leaves no "Accepted" text;
  Reject is `.end` and removes the request and the suggestion; Try Again is `.retry` and appends a
  version to the SAME bubble ("v2 ‹ ›" pinned to its bottom edge). The controller passes through
  `.reviewing` as a review ends and on each overlay decision; the conversation recognises those
  echoes because their `currentVersion` is already one of its versions. Stepping versions while
  pending calls `AIActionController.restoreReview` (same text by exact UTF-16, same provider,
  nothing accepted), so Accept takes the version on screen; a failed or cancelled retry restores
  the version on screen. A text change in a bubble glides its height (0.32 s ease-in-out, layout
  animation) while the text dips to 18 % and fades back (0.3 s); Reduce Motion cuts.
- Questions: `AIRequestClassifier` calls an instruction a question only when it is clearly one (a
  wh-question; or an aux-verb opening / trailing "?" with no edit verb in its first five words and
  no curated word). It goes through `AIActionController.ask` with `AIActionPrompt.questionPrompt`
  (the prose pieces and the question; reply `{"answer"}`, plain-text fallback) and gets an answer
  bubble with no decisions. Everything else is a Custom edit whose prompt ALSO allows `{"answer"}`
  (`conversationInstruction`), so a question read as an edit still answers in prose.
- Blanks: a Custom edit may return up to two `assumptions` (phrase, "I assumed…" line, question,
  2–4 options). `AIResponseParser.assumptions` validates them (phrase verbatim in the admitted
  text, the line contains it, bounded lengths, no control or separator characters) and drops
  anything else — the reply then simply has no blank. The line under the suggestion carries the
  blank; it opens the options card with single-choice chips and "Something else…" (+ or Return adds
  it; Apply keeps what is typed). `AIActionController.applyAssumption` replaces the phrase in the
  revisions and re-runs `admissibleRevisions` / `AIChangeBuilder.change` / `verify`, then swaps the
  review: no request, the same bubble, the line gone. A choice that would alter Markdown is refused
  and announced.

**Prompt words** (`AIPromptLexicon`, LineformCore). 33 curated words in six groups — tone 11
(professional, formal, casual, friendly, polite, softer, diplomatic, direct, confident, natural,
neutral), length 3 (shorter, concise, longer), clarity 6 (clearer, simpler, jargon, flow, specific,
structured), energy 6 (punchier, engaging, enthusiastic, persuasive, creative, playful), polish 4
(better, cleaner, academic, humanize), audience 3 (beginners, experts, executives) — each with 4–7
refinements (a chip label and an explicit, checkable direction) and two defaults, chosen from the
2026-11-24 vocabulary research. `AIPromptLexiconTests` pins the shape and that nothing crude or
offensive is in it. `matches(in:)` runs on every keystroke, on the device, against a table
compiled once per conversation (`AIPromptTable`: every form, longest first, with its comparison
and boundary rules and a two-character folded opening that skips most forms without a search;
about 2 ms for 320 characters in unoptimized Debug): never overlapping, UTF-16 ranges. Matched words get a dotted underline
at once (solid once applied; washed while their card is open). Sent as
`AIPromptLexicon.instruction`: the typed text, a "Directions:" block (“more professional” means: …,
the chosen refinements or, for a word never opened, its defaults) and the fixed keep-constraint
("Keep the meaning, facts, numbers and every Markdown mark; change only the selected passage.").
The sent bubble is the typed text only.

**Prompt words in six languages (2026-11-24).** Each word also carries forms writers type in German,
French, Spanish, Japanese and Simplified Chinese (`AIPromptLexicon.formTables`; e.g. "kürzer",
"plus court", "acórtalo", "もっと短く", "更短"), chosen for how requests are phrased in that
language. ALL languages are matched whatever the interface language — a German writer on an
English iPhone still gets "kürzer" underlined — because every form was vetted against English and
the other languages: a form that is also an everyday word elsewhere is dropped or kept only inside
a phrase (French "court", "structuré" ≈ English "structure", "imagé" ≈ "image"; German
"natürlich" = "of course", "bestimmter", bare "direkt"/"knapp"; Spanish "claro", "de tú",
"legos"). Rules per form: English, French and Spanish are case- and accent-insensitive; German
is case-insensitive but umlaut-sensitive ("kurzer" ≠ "kürzer"); English "brief" and "kinder"
(German Brief, Kinder) match capitalized only at a sentence start; Latin-script forms need a word
boundary on each Latin edge, while a Japanese or Chinese edge needs none (no spaces) — instead
those lists prefer multi-character forms, the longest form wins ("非正式" is casual, not
"正式"), and a few `blockers` claim unrelated longer words (流れ星, 得体の知れ…, 正式版, 扩展名).
The options card is in the INTERFACE language: questions and chip labels are package-catalog
keys (English text, six languages, `extractionState: manual` because they are looked up through a
variable), resolved by `words(forLanguage:)` (a `.lproj`; `current` for the running app).
`Refinement.key` is the English label (stable identity); `label` is what the chip shows. What is
sent stays as it was for English: the typed word in the writer's own language and the English
direction ("“kürzer” means: Make it about half as long."), which every connected model follows;
the reply's language comes from the passage itself. Translations for native review:
`docs/notes/translations-to-review.md` § prompt words.

**The options card.** Inside the drawer / sheet, just above the input (and above the pills) —
never a popover. The question as heading, chips (white with a hairline and a soft shadow, black
when chosen), Apply (Lineform blue; left-aligned on the Mac, full width on iPhone) and ✕. Apply, ✕
or Esc are the only ways out (no click-outside). While it is up the rest dims to 45 %, greys and
stops responding, under a progressive blur: four masked bands of the system backdrop blur
(`AIProgressiveBlur`), clear at the top, blurrier toward the bottom. A Metal layer effect was built
first and dropped: a layer effect cannot draw platform views, and the thread's scroll view and the
input's text view rendered as SwiftUI's "unsupported" placeholder (seen on the iPhone simulator).

**The input.** A rounded box with a soft shadow, "Ask Lineform…", the send button inside it at the
bottom right (Lineform blue, `arrow.up`; a stop button while a request runs). Mac: an `NSTextView`
(Return sends, ⇧Return is a new line, ⌘Return also sends; an input method's Return confirms its
candidate first). iPhone: a `UITextView` (Return is a new line; Send is the button). A click or tap
opens a word's card only when it lands ON the word's glyphs: the nearest character to a tap in
empty space is the last one, which would otherwise open the last word's card. Each typed curated
word is also an accessibility action on the input.

**Accessibility.** The card is modal (`.isModal`, escape cancels) and the dimmed content is hidden
from VoiceOver while it is up; the blank is a button with a hint; every pill, arrow and the send
button is labelled; `PhoneAIHistoryAccessibilityTests.testAISheetAtDefaultAndAccessibilitySizes`
checks the sheet inside the window with labelled 44 pt targets in each AI state. Reduce Motion
drops the glides and fades and shows "Working…" instead of the dots.

**Testing without a key.** `scripts/ai-stub-server.py` answers questions and Custom notes too (a
note ending in "?" gets an answer; a note asking "firmer" gets a blank). On the simulator, write
`Lineform.ai.provider = other` and `Lineform.ai.otherEndpoint` into the app's defaults.

**Not built (2026-11-24).** Live AI words while typing (§9; the owner's default is curated words
only). Prompt-word lists for German, French, Spanish, Japanese and Simplified Chinese. The
comment card / comment field code is no longer reachable and is left for the selection
toolbar's and selection row's redesign to remove.

## Read-aloud word highlight (next round, Build 2, 2026-11-27)

In Read only (not Split's preview or the iPhone's Preview pane), with the profile's word
highlight on, the word being spoken sits on the highlighter, drawn exactly like a selection
(Mac `HighlighterSelectionDrawing` in `drawBackground`, iPhone a `HighlighterSelectionView`
under the text), measured over visible lines only, never a text attribute.

- **Mapping.** Start Speaking reads `SpeechTextExtractor.mapped(from:range:)`, a `SpokenTextMap`:
  the spoken text plus segments pairing each spoken run with its source line or block, and the
  base offset of a Write-mode start. `SpeechSynthesizing` gained `onWillSpeak`;
  `SystemSpeechSynthesizer` forwards `willSpeakRangeOfSpeechString` only for the current utterance
  (the same identity rule as `didFinish`). Both fakes model it (`speakWord`, current utterance
  only). `SpeechController` publishes `spokenRange`, keeps `spokenMap` and `spokenDocumentText`,
  and bumps `readingID` per reading.
- **Locating.** `ReadWordLocator` (package) indexes the render's `.sourceSpan` runs once per
  render, finds the segment's rendered block, then the word inside it with a forward cursor per
  block, so repeated words resolve in order. A word not found is not highlighted; asking for the
  same spoken word again returns the same range. When the document text differs from the text
  the reading started with (`spokenDocumentText`), nothing is highlighted.
- **Following.** The page follows the spoken line: with Line focus on, the band moves to it;
  otherwise, when the line would leave the view, the page scrolls so it sits 48 pt below the top
  (animated unless Reduce Motion). A scroll the reader starts (Mac live scroll, iPhone drag) calls
  `stopFollowing()`; the highlight keeps moving. Any read-aloud control (Start, Pause, Resume)
  resumes following, and on the iPhone a tap on the Read Aloud pill's status area does too (VoiceOver
  action "Follow reading"). There is no Mac Follow menu item (decisions record, 2026-11-27).
  Pause keeps the word; Stop and finish clear it.

## Change marks (next round, Build 4, 2026-11-27)

Spec: `docs/superpowers/specs/2026-11-27-change-marks-design.md`; decisions record item 10. Three
display-only marks, never in the text storage's string or saved attributes, never in undo, never
in the file:

- **Orange**: text changed outside Lineform while the file was open (an agent, another app,
  another device or person). Made by a reload.
- **Lighter AI ink**: words accepted from an AI suggestion, until the writer edits that word or the
  tab closes.
- **The review underline**: the AI review overlay (`AIReviewTextView`) underlines insertions in the
  thin AI purple (`ChangeMarkPalette.aiUnderline`) instead of the old tint; removals stay struck.
  `reviewInsertTint` / `reviewInsertOtherTint` are no longer drawn, so the AA re-inking on the tint
  (`reviewReplacementInk`) is gone from that path.

**Where they live.** `DocumentChangeMarks` (`Lineform/Documents/ChangeMarkServices.swift`): the
orange `TextMarks`, the `AIAuthorshipMarks` and the UTF-16 length of the text they describe. One per
open DOCUMENT in the window's `ChangeMarksStore` (keyed by `LineformDocument.id`, so a sidebar swap
of the tab's file starts clean): a tab switch keeps them, closing the tab drops them
(`performCloseTab` → `retain`). `resetTransientDocumentState` does not touch them: it is not a
close. `marks(forTextLength:)` returns nothing when the length is not the one they describe, so a
write nothing reported can only hide marks, never misplace them.

**Edits.** The ONE source is `LineformTextView.shouldChangeText(in:replacementString:)`, like
History: the edit is trimmed to the span that really changed (`DocumentChangeMarks.minimalEdit`,
common prefix and suffix, never splitting a surrogate pair) and applied in `didChangeText`, when
the new text exists (the AI word rule needs it). Untrimmed, Find & Replace, the formatting commands
and their undo — all one document-spanning edit — would wipe every mark. Writes through the binding
(Read checkbox, Reconnect) trim the same way (`noteBindingWriteForChangeMarks`). A length change no
edit explained clears the marks.

**Reload.** `EditorContainerView.applyReload` → `startChangeMarksDiff(from: document.text, to:
result.text)` before the text is replaced: `beginReload` clears the marks (bumping a generation),
the diff runs OFF the main thread (`ChangedRanges.marks` with earlier orange carried, `carry` for
the AI ink), and the result lands only if no newer reload started AND that document's text is still
exactly the reloaded text (UTF-16 compare; the document may be a background tab by then). The
background-tab reconcile in `activateSelectedTab` goes through the same `applyReload`, so it makes
orange like any reload. VoiceOver hears "Updated, N changes" once, as an `.announcementRequested`
on `NSApp`, never as the text area's value.

**Drawing (Write).** `ChangeMarksDrawing.swift`. Orange is painted in `drawBackground(in:)` right
before the highlighter selection, so it sits under the blue, with `HighlighterSelectionDrawing`'s
strokes in `ChangeMarkPalette.orangeFill` (`draw(_:fill:increasedContrast:dirtyRect:)`), measured
over the visible lines only. The AI ink is a layout-manager TEMPORARY `.foregroundColor` over the
visible window ± `highlightMargin`, re-applied after an edit, a scroll past the inked window, a
theme change and a marks change. History mode owns the temporary foreground (its receded ink
removes it over the whole text), so while History mode or an AI review is up neither mark is drawn;
History's exit re-inks.

**Drawing (Read and Split).** Source ranges map to rendered ranges through `.sourceSpan`
(`ReadSourceMarkMapper`, package, shared with iPhone). Orange is drawn from
`ReadLayoutManager.drawsAfterBackgrounds`, i.e. after the code-block, callout and table-cell
backgrounds and before the glyphs (from the view's `drawBackground` it would sit under those opaque
fills). The AI ink is a temporary `.foregroundColor` on the preview's layout manager. The preview
renders debounced text, so the marks are re-mapped only when the render on screen IS the
document's text; until then the mapping that matched the render shown stays. Not drawn in History
mode.

**Seen and written.** `MacChangeMarks` (lazy `ChangeMarkRecords`, iCloud key-value sync only in
Release and never under XCTest; flushes on resign-active and quit). Seen: a clean tab activated
with a file, an applied reload, closing a clean tab. Written: every confirmed save
(`noteSavedToReloadWatcher` and again on `onConfirmedSourceWrite`, once the file's final date is on
disk), the Save As `.txt` path, and the App Intents' staged note. A move follows the file
(`lastSeen.moved` beside `historyController.fileMoved`).

**Not done here.** The "Changed text" rotor (Build 7). Mac App Intents writing into existing
documents arrive in Build 7 and must call `MacChangeMarks.noteWrite` too.

## Embedded pictures in Write (2026-11-30)

Spec `docs/superpowers/specs/2026-11-30-embedded-images-design.md`; rendering side in
`rendering.md` § Embedded pictures.

- **Fold (display only).** `LineformEditorLayoutManager` keeps an `EmbeddedImageFoldIndex` current
  in `processEditing`. Only the edited LINES are re-read; folds on other lines are shifted, and a
  definition's removal range is redone from its stored line range, so typing beside a 10 MB base64
  line never re-reads it (fuzzed against a full rebuild in `EmbeddedImageTests`). The layout
  delegate (`EmbeddedImageFoldLayout`) hides the destination's glyphs and gives the first one the
  chip's width; `drawBackground` draws the chip ("image1 · PNG · 84 KB", `photo` symbol,
  `Theme.readableInk`). Never the text storage, attributes, undo or the file — copy and Find still
  see every character.
- **Caret and deletion.** The selection snaps out of a fold (click to the nearer side, arrows jump
  it); an edit that would cut a fold is refused. Backspace after / Delete before a chip removes the
  fold's `removalRange` (the whole definition line, or the whole `![…](…)`) as ONE undo step through
  `shouldChangeText → replaceCharacters → didChangeText`.
- **Linked ▾ / Embedded ▾ pill (Write only).** An overlay at the end of an own-line picture's line
  (`ImageEmbedding.picture(at:in:)`), right-aligned under the line when there is no room; shown on
  hover over the line and whenever the caret is on it, never on a timer. Its one menu item is also
  in the right-click menu, Format ▸ Image and the editor's accessibility custom actions.
  Embed in Note encodes off main (`ImageEmbedEncoder`; the menu's "≈ size" comes from a cached
  background encode keyed by path + mtime), then checks `ImageEmbedding.isCurrent` and applies
  `embedEdits` as one undo step; the linked file is never deleted. Save as File and Link writes the
  bytes as they are into `images/` (`ImageFileNaming`, coordinated, never overwriting;
  `ImageLinkRewrite.markdownDestination`) then applies `linkEdits` as one undo step. A failure
  beeps and changes nothing (the Mac has no image notice); an untitled document follows the paste
  path's rule.
- **Counts.** `DocumentStatistics` leaves `data:image` payloads out of the word and character
  counts.
- **Loose fold.** A bare `data:image/…;base64,` run of 256+ characters that is NOT a valid picture
  (a broken `![chart]data:…` with the `(` lost, a pasted URI) still folds to a chip, so a broken
  note never shows a wall of letters. It has no pill and no Backspace-removes-all.
- **Spell check** skips every `data:image` payload (`MarkdownSpellCheckRegions` subtracts
  `MarkdownTokenStyler.embeddedPayloads(longerThan: 0)`). Reading 7 MB of base64 cost ~4 s on the
  iPhone at open.
- **Typing-pause restyle — write only what changed.** `MarkdownTokenStyler.applyTokens` (both apps)
  leaves `data:image` runs longer than 2,048 characters untouched (they are hidden), and styles the
  rest through an `AttributeSink`: a private copy per piece of the scope, written back ONLY where
  the copy differs from the storage, each piece in its OWN begin/endEditing. Why both halves are
  load-bearing: `NSTextStorage` reports one edited range per transaction (the UNION of every write),
  so one transaction around writes on either side of a payload re-laid the payload anyway; and on
  iOS ANY attribute write makes `UITextView` re-measure to the end of the text
  (`_updateContentSize`), which froze a 6 MB note ~4 s per typing pause. A pass with nothing new to
  style now writes nothing (`testRepeatTypingPassLeavesAPayloadParagraphUnedited`). The full pass
  still styles everything.
- **Compare after font fallback (2026-12-26).** The sink compares the storage with a twin of each
  copy that has had `fixAttributes`, with the private `NSOriginalFont` removed from both sides
  (UIKit and AppKit text views both add it to substituted runs; keep the strip on both platforms,
  never behind `#if os(iOS)`). It
  writes the UNFIXED copy, so the storage substitutes once, as after a full pass. Why each part:
  the storage holds a substituted font per run of characters the profile font lacks, so an
  unfixed copy never compared equal and the "write only what changed" pass rewrote the window on
  EVERY pause (Japanese falls back to three fonts, kanji, kana and `、。`: ~1,900 runs a screen,
  230–267 ms a keystroke in a 1 MB note); ignoring `NSOriginalFont` is what makes typing a kana
  itself settle; writing the fixed copy instead made text-style symbols (`☺︎`,
  `↩︎`, `‼︎`) substitute twice to different fonts and never settle. Guarded by
  `MarkdownTokenStylerTests.testRepeatTokenPassOverFallbackFontsWritesNothing` (laid out, typed
  `あ 漢 、 カ ☺︎ ↩︎`; run it on both platforms). After: ~6.5 ms (iPhone) and ~8.5 ms (Mac) a
  keystroke typing `あ` in 1 MB of Japanese.
- **Open styles a plain attributed string (iPhone, 2026-12-26).** `setDocumentText` styles an
  `NSMutableAttributedString`, not an `NSTextStorage`: a text storage fixes fonts lazily, so 1 MB
  of Japanese arrived as ~300,000 font runs and `setAttributedText` inserted them one by one into
  a storage already holding as many (`NSMutableRLEArray insertObject:range:` memmove), a 69 s
  freeze on a reload with the page near the end. Open of 1 MB Japanese: 1 s → 0.11 s; English
  28 → 15 ms. `MarkdownTokenStyler.apply` takes any `NSMutableAttributedString` for this.
- **Mac font or theme change resets to one run first (2026-12-26).** `applyTypography` sets the
  whole text to base attributes before `font =` / `textColor =`: NSTextView applies those setters
  run by run, and 1 MB of Japanese (~300,000 fallback runs) took over 45 s; now ~5 s, which is
  TextKit laying the text out again. The full highlight right after writes the same base anyway.
  Numbers: `docs/notes/styled-write-speed-baseline.md`.
- **Other per-keystroke costs found by profiling a 6 MB note** (each was a whole-document walk):
  `DocumentSaveStatus.isDirty` compares the saved UTF-8 length before hashing; the Writing Tools
  math scan skips lines with no `$` or `\`; `MarkdownHorizontalRule.candidate` and
  `MathDelimiters.singleLineBlock` bail out on the first non-matching character; the fold layout
  delegates cache the last fold (`foldRange(containing:)` is a binary search) instead of a lookup
  per glyph.
- **Open styles first (iPhone).** `setDocumentText` styles a standalone `NSTextStorage` (no layout
  manager) and hands it to the view once, then runs only the diffing typing pass on the real
  visible window. Styling the view's own storage after the set made UITextView lay out the whole
  text a second time. Measured on a 2 MB embedded picture: open 2.26 s → 1.63 s; twenty pictures
  totalling 2 MB: ~1 s (simulator, Debug).
- **Known limits (2026-11-30).** Opening a note with multi-MB pictures is still slow on the
  iPhone: the one layout pass inside `setAttributedText` lays out every hidden character (about
  0.7 s per MB of base64 in the Debug simulator). Typing
  afterwards is smooth (1.1 MB note: main thread 95% idle while typing). On the Mac, Debug-build
  background layout costs ~0.15 s per key in a 6 MB note. The real fix is keeping payloads out of
  the text storage (a follow-up).

## Whole-text work after the first keystroke (2026-12-02)

After the first keystroke `document.text` is the text view's own `NSString`, and Swift-native work
on it is far slower than on a native string. Two places paid for that on the main thread:

- `recomputeDerived` (0.2 s after each typing pause, and at each save) now copies the text to a
  native string once (`TextIdentity.native`) before the word count, outline and slides checks.
  The review's benchmark: counting 280K characters, 19 ms bridged against 0.25 ms native; the
  copy costs about 0.4 ms. Search and a running presentation still get the original string.
- `DocumentSaveStatus.isDirty` compares against the kept saved text (`TextIdentity.same`, unit
  for unit) after the length check, instead of hashing the whole text on every render of a clean
  document, which with several tabs open ran for each clean tab on every keystroke. The length is
  UTF-16. The hash is made only when a saved text is pruned past the cap of 8, never at a save
  (12–15 ms on main per autosave at 280K before).

`LargeDocumentPerformanceTests` builds native fixtures, so it never measured the bridged path.

