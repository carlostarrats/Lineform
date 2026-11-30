# Build 47 feedback: Ask AI on iPhone, Connect, selection — Design

Owner walkthrough of TestFlight build 47 (2026-11-28, his own OpenAI key). His verdict: "this
whole Ask AI thing in mobile is broken". This file records what was built for it and the small
calls made on the way. Mac parity work follows in its own pass.

## Decided (Claude's calls, for Carlos to review)

### The AI split (the two cards)
- **Seam per theme:** light themes use grey `#D9DADD`; Quiet and other dark chrome use black.
  This reverses the earlier all-black choice, as he asked.
- **Corners:** the bottom card's lower corners are concentric with the screen
  (`ConcentricRectangle`). Before, they were cut diagonally and clipped the input.
- **Input:** a capsule (radius = half its height, at most 22 pt), on both apps (shared view).
- **Open melt:** opening runs the same liquid separation as the drag, 0.6 s ease-in-out.
  Reduce Motion skips it.
- **Typing:** the card is laid out in a fixed screen frame, so it sits on the keyboard. Before,
  it floated about 133 pt above it.

### Asking
- **The selection stays visible** while the sheet is open, and every request goes to it.
- **Ask icon:** `sparkles.2` (one big star, one small) on the selection row and the format row.
  The Mac needs a macOS 14 fallback (the symbol is macOS 26).
- **Clarification chips echo the writer's word:** "make it nicer" → "Nicer how?". The text is
  "%@ how?" in every language, with the first letter capitalized.
- **Ask with nothing selected opens the sheet** for the whole document, so the writer says what
  to do. Above 1,500 words the length question ("Send the whole document (N words) to …?")
  comes at Send. Cancel keeps the typed instruction; Send runs it and keeps the count, so a
  later request isn't asked again unless the document grew.
- A typed instruction clears from the field only when the request actually starts.

### Review after an edit
- **Inline review** in the page (struck old text, underlined new text) with Accept / Reject /
  Try Again in the card.
- **After Accept:** the changed text keeps the lighter AI ink and gets a purple bar in the left
  margin, drawn beside the quote bars (12 pt from the text).
- **Change navigator:** a bar above the input shows "1 AI change" / "N AI changes". The ↑/↓
  buttons step through the changes (and wrap around). Each step scrolls the change near the
  top, flashes it, says "Change i of N" and announces it to VoiceOver. Runs of changes separated
  only by whitespace count as one change.
- **Undo** takes back an accepted change in one step. Known gap: after Redo the text comes back
  without its AI ink and margin bar.

### Connect Your AI
- **Connected means it works:** the key is checked with one small request before it's stored.
  A refused key shows a clear error (for example, a read-only key).
- **Editing a field clears the old error** (it was about the old value).
- **With the keyboard up**, the page keeps the band where the ← and page buttons sit, so a
  focused field scrolls in above them. The buttons stay visible (an earlier review needed a way
  back while typing).

### Search
- **Search this document uses iOS's own find bar** on the page: choosing the document in Files'
  scope menu closes the menu and opens the bar with the query typed so far ("1 of 7", ↑/↓,
  matches marked in place). Done puts the caret right after the current match with the keyboard
  up (Write). In Read the bar works the same, without a caret. A custom bar was tried and
  dropped: UIKit draws match highlights only for the text view's own search session.
- **Search cards appear whole:** while file contents are still being searched, a file matched
  only by its name waits for its line. When the search finishes, name-only matches show.

### Headings
- **Atkinson Hyperlegible Next's title (#) is weight 600** (stepped down at large sizes) instead
  of 700. Other fonts keep their bold; he said they look right.
- **Mac fix found on the way:** macOS doesn't report the variable Atkinson face as bold, so every
  resize rebuilt Atkinson headings at 400 (regular). Bold is now read from the weight axis.

### History
- **History is always in the menu.** It used to appear only once a passage had versions, so he
  found none. Empty, it explains how versions are made (Replace With… or an accepted AI
  suggestion). Verified: after an accepted AI change it lists the passage with 2 versions.

### Settings, Export & Print, Read Aloud (verified in the simulator, light and dark)
- **Settings:** Automatic Dark Mode (off → light page), spell check (off removes underlines, even
  while typing), Show Hidden Folders (a `.` folder appears dimmed in Files), Sort folders by
  (Date Modified puts the newest first), Workspace Folders (off removes the workspace section),
  Clear Version History (asks first; the AI-edited passage's History is empty after).
  Announcements: gated by the setting in code and covered by `PhoneAnnouncementTests`; no live
  announcement was available to show.
- **Export:** PDF (white Letter page, full text, also in dark mode), HTML, Markdown (the file's
  own text), Plain Text (Markdown stripped), Share (the document's file), Print (system panel with
  the full preview). The file sheet from the File name field has a grabber and drags down.
- **Read Aloud:** frame-by-frame recordings show the word highlight stepping word by word in Read
  (from the first word) and in Write (from the caret). The eye hides it while reading goes on.

## Desktop (Mac parity pass, 2026-11-28)

### Decided (Claude's calls, for Carlos to review)
- **Ask icon:** the toolbar and the selection row use `sparkles.2`, falling back to `sparkles`
  on macOS 14–15 (the symbol is macOS 26).
- **Ask while the chat is open:** the selection row's Ask is greyed out (35% opacity) and its
  help says "Ask in the open chat". The open chat already takes the request.
- **No cancel with the chat closed:** a running request or a waiting suggestion now shows a small
  capsule at the bottom of the page. It has Stop while running, and Reject / Accept (Accept is the
  prominent button) when the suggestion waits, plus "Show Chat".
- **A selection sent by itself:** not reproduced, and no code path sends without Send or a
  quick action. Greying out Ask while the chat is open removes the one route found.
- **Export Plain Text:** File ▸ Export As ▸ Plain Text… writes the words without Markdown marks
  (the same converter as iPhone). It has its own failure alert.
- **Settings:** grouped in iPhone's order. First the general switches (Automatic Dark Mode,
  Announcements, Show sidebar on launch, Default Markdown app), then FILES (Show iCloud, root
  folders collapse), WORKSPACE (its own group), and HISTORY (Clear Version History, last).
- **Leaving search:** the All Files page has a "Close Search" button (Esc still works). Closing,
  or an empty search losing focus, now really ends search: the This File / All Files bar goes
  away. Before, it stayed even after a click in the text.
- **Write ↔ Read flash:** the switch is instant. The mode animation used to cross-fade the two
  layouts, so for a moment both texts showed, offset. Chrome animations are unchanged.
- **Page tint:** the same fixed row as iPhone (shared code). Choosing a theme moves the
  selection. Under Automatic Dark Mode with a light theme, the row shows iPhone's note.
- **Themes panel:** switches instead of checkboxes. Reset to Default is bordered with blue text.
  Font and Line Focus are Liquid Glass buttons on macOS 26 (the pop-up on older systems). The
  cards' "Aa" is 24 pt (iPhone's is 30 pt on wider cards), so it reads the same against the card.
  The button keeps its "Reset to Default" title, which Help.md and the docs use.
- **Quote bars in Write:** the grey bar beside `>` lines, 10 pt left of the text, and the purple
  bar beside accepted AI text, as on iPhone. A text repaint is widened to the whole row, so a bar
  draws as soon as it is typed.
- **Read Aloud in Write:** the spoken word is on the highlighter in the source
  (`ReadWordLocator(sourceText:)`). The page follows the voice until the writer scrolls. An edit
  hides the highlight for the rest of that reading.
- **Connect check:** the same one-request check as iPhone. "Checking…" shows while it runs. A
  refusal is shown and nothing is stored; editing a field clears it.
- **AI change navigator:** the AI drawer shows "1 AI change" / "Change i of N" with ↑ ↓ above
  the input. A step scrolls the change to the top, flashes it (the system find indicator) and
  announces it. The Mac's change marks are now observable, as iPhone's are.

### Verified on the Mac (Debug app)
- Export As lists Plain Text, and the exported file is the text without marks.
- Settings shows the four groups. Close Search ends search and the scope bar goes.
- Write ↔ Read: a frame captured mid-switch shows no doubled text, in both directions.
- Tint row: Paper, then Quiet, moves the selection to the matching swatch; the order is fixed.
  Themes panel checked in light (Paper) and dark (Quiet).
- Quote bar in Write, including a quote typed just now; Read keeps its bar.
- Read Aloud in Write: the highlight steps word by word ("quiet" → "held").
- Connect: an unreachable Other address is refused with "Couldn't reach the AI…". The existing
  connection is kept, and editing a field clears the error.

### Not verified live (needs full-screen control or a real request)
- The pending-change capsule and the AI change navigator. Both build, but the AI drawer's Send
  can't be pressed in the background, and the connected ChatGPT key wasn't used for a test.
- The tint note under Dark Mode. The Mac stayed in light appearance; the rule is the same as
  iPhone's.
- Choosing an item in the glass Font / Line Focus menus. Opening a menu in the background is
  refused.

## Build 47 feedback, round 2 (2026-11-28)

The owner's second pass over the same build. Decided items, with Claude's small calls marked.

### iPhone
- **File name tag:** at most 3/4 of the page width, then it truncates (the tag above the text and
  the mode switch's name). The menu's status line keeps the name on one line.
- **Auto-name (Claude's call):** at most 32 characters, cut at a word boundary, with trailing
  punctuation dropped (no "Notes from today." file names).
- **Find:** "…" hides while iOS's find bar is up. The bar's end is polled (every 0.25 s once it
  has settled), because UIKit sends no end notification for Done; after it the caret goes right
  after the current match with the keyboard up.
- **"…" above the keyboard:** always `bottomChromeSpacing` (12 pt) above whatever is under it: the
  format row, or the bare software keyboard when the row is hidden. It is lifted by the measured
  keyboard overlap and ignores SwiftUI's own keyboard inset: right after a sheet (Themes) closed,
  that inset counted the format row twice and "…" floated 50 pt high until the next keystroke.
- **After the AI card closes** the format row comes back for the caret or selection.
- **Review underline (Claude's call):** drawn by its own layer 4 pt below the line, trimmed to the
  inserted words (no stub under a leading space). The review overlay copies the editor's inset
  behaviour; it had been adjusted for the safe area twice and sat 62 pt below the page.
- **AI bar after Accept:** 1.5 pt (was 3), both apps.
- **The split:** the card takes 60 % at rest and 70 % while the writer types to the AI. After Send
  or Accept the keyboard goes down and the input stays; a tap on the input brings it back. No
  scale-back of the page while the card moves (Claude's call).
- **Sheet pulled up:** the page card keeps its own colour and round corners above the sheet (no
  square black corners, no mismatched grey). Verified in Black, Quiet and light (Listening, white).
- **Change navigator** sits on the card's surface (it floated with no backing).
- **Black tint seam (Claude's call):** `#3A3A3C`, a lighter grey than the page, so the two cards
  read apart. Quiet keeps black, light themes keep `#D9DADD`.
- **Read Aloud eye:** the word highlight is on by default (`ReadingProfile.wordHighlightEnabled`).

### Convert to Markdown (both apps)
- **Where:** iPhone, a small text pill ("Convert to Markdown", blue text, no icon, the Reset to
  Default style) under the menu's file row. Mac, Format ▸ Convert to Markdown, greyed out when it
  does not apply.
- **When it is offered:** the note has words and none of the writer's own Markdown (headings,
  quotes, emphasis, code, links, images, tables, rules, task boxes), and converting would change
  something. Plain `- ` / `* ` / `1. ` list markers do not count as Markdown (Claude's call:
  that is how anyone jots notes). It is read from the text every time, so old files get it too,
  and once converted it is not offered again.
- **What it does** (`NotesToMarkdown`): a short first line becomes `# Title`; a short `Label:` line
  becomes `## Label`; typographic bullets become `- ` (indented ones nest); `1)` / `1:` / `1 -`
  become `1. `; `[ ]` / `[x]` become task boxes; each plain line becomes its own paragraph. One
  undo step on both apps. The Mac offers it up to 100,000 UTF-16 units (the check runs as the
  text changes).
- **It reads the note's context** (owner, 2026-11-28, later the same day): a heading's words say
  what its lines are (`NotesToMarkdown.sectionKind`). To do, tasks, shopping, groceries, packing,
  errands, chores, reminders → every line below gets a checkbox (`- [ ]`). Things to know, tips,
  ideas, notes, key points, facts, links, ingredients → bullets. Top 10 / best 5 / "5 things",
  steps, instructions, directions, how to → numbered 1, 2, 3. Code, snippet, script, command, or a
  language name → one fenced block, but only when the lines hold code (so "Code review" over prose
  stays prose). Quotes → blockquotes. Math, equations, formulas, physics → display math. A plain
  `Label:` over two or more short lines also makes bullets. A heading without a colon counts when
  it names one of these, has six words or fewer, and does not read as a sentence ("I need to do…").
  The section ends at the first blank line after its lines.
- **Anywhere in a note:** a clearly-code line (`$ npm install`, `def f():`, `function f() {`,
  `import Foundation`, an HTML tag, a SQL statement…) starts a fenced block that runs while the
  lines still read as code, with the language guessed (`CodeGuess`; prose such as "let me know" or
  "go to the store" never counts). A whole line in quotation marks becomes `> …`, and a `— Name` /
  `- Name` after it stays with the quote as its attribution. An equation line (`E = mc²`,
  `a² + b² = c²`) becomes `$$…$$` with ×, ÷, √, π, ², ≤ written as LaTeX (`MathGuess`). Tables
  are not made (owner: nobody writes them in notes).
- **Links are clickable** (owner: "If you have a link, it should be clickable"): in Read and
  Preview on both apps, `[text](url)`, `<url>`, and bare `https://…` / `www.…` addresses carry
  the address (`.lineformLinkURL`, a custom key so the text view never restyles or opens it on its
  own) and open in the browser on a tap (iPhone) or click (Mac, with a pointing-hand cursor). Only
  `http`, `https` and `mailto` open (`MarkdownPreviewRenderer.openableURL`); a relative path or a
  script scheme opens nothing. Write mode is unchanged: a tap there places the caret. Converted
  notes keep links exactly as written.

### Verified
- iPhone (simulator, light and dark): name cap, menu name, "…" hidden in find and back after
  Done, "…" after the Themes sheet, format row after the card closes, underline position, Accept
  (keyboard down, input kept, navigator backed, thin bar), 70/30 while typing, send dismisses the
  keyboard, Convert to Markdown pill, Black seam, sheet pull-up in Black, Quiet and light (Listening, white).
- Mac: Format ▸ Convert to Markdown is listed (new build).

- iPhone: a mixed note (to do, things to know, a link, top 3, a quoted line with its author, an
  equation, a shell command) converted with the keyboard up; Read showed checkboxes (one toggled),
  bullets, the blue link (tapped: Safari opened lineform.app), 1–3, the quote, rendered math and
  the code block with its copy button.

### Not verified live
- Mac: clicking a link in Read. The background driver can only move the caret, not send a real
  click; the link draws in link colour, and the click path is the checkbox click's.
- Mac: choosing Convert to Markdown. Like View ▸ Present it follows the key window, and a Debug
  app driven in the background has none, so it shows greyed out there. The rule is unit-tested
  (`NotesToMarkdownTests`).
- Mac: the 1.5 pt AI bar needs an accepted AI change; the connected ChatGPT key wasn't used.

## Retest after "the AI experience is broken" (2026-11-28, evening)

Carlos: the keyboard doesn't come back for much of the AI flow, the seam grey is wrong on tinted
pages, the keyboard only shows the styling row, lines vanish, and a file switch showed the old
file. Fixed and checked in the simulator:

- **Card closed but "still open" (the main one).** Dragging the card closed while typing to the
  AI: the keyboard went at the drag's start, which re-laid the card out, and SwiftUI dropped the
  gesture with no `onEnded`. The card was gone but `isShowingAISheet` stayed true, so the
  keyboard never came back and later page taps raised the keyboard with no format row. A drag
  that stops moving with no live gesture now settles itself (`AISplit.settleIfDropped`).
  Checked: Ask → tap the input → drag closed brings back the keyboard and the row; Reject →
  close, the same.
- **Seam per page tint.** Light pages get the seam as a tint of their own page colour at the
  white seam's density (white → #D9DADD, cream → a cream tint, blue-grey → a blue-grey tint);
  dark pages keep black (`lightSeam(on:)`).
- **Lines vanished after a re-style** (tint or theme change): the re-style shrank the text
  view's `contentSize`, and the canvas is clipped to it. `settleContentSizeToLayout()` grows it
  back after `applyProfile()`, and once more after UIKit's own pass.
- **Accept or Reject while typing** puts the keyboard away; a tap on the input brings it back.
- **Hardware keyboard:** ⋯ and ← lift above the format row by the row's own measured height.
  "A software keyboard is up" is read from the keyboard notification only (never the row's own
  height), or a hardware keyboard would raise the caret row.
- **Big files** (150 KB or more) show "Opening <name>" while they load, instead of the old page.
- **File switch:** Files card → another document, and selection → ⋯ → Files → another document,
  both show the new file. The old-file report didn't reproduce; it may have been the slow open
  of a big file, now covered.

## Evening review, 2026-11-28 (iPhone; every item mirrored on the Mac where it exists)

- **Purple vertical line after Accept: removed.** The AI change bar in the left margin is gone on
  both apps (iPhone `QuoteBars`, Mac `ChangeMarksDrawing`, `QuoteBarLayout.aiWidth`). Accepted
  words still show in lighter ink; the review still underlines insertions. Quote bars stay.
- **Find highlights hug the words.** The system find decoration ran ~10 pt above and ~3 pt below
  the text, so stacked lines touched. The editor now draws its own (`+FindHighlights`): one
  rounded rect per line, 1.5 pt above and below the glyphs; the current match yellow, others a
  faint ink wash. The find bar itself is the system's `UIFindInteraction` bar (the ✓ on the left,
  "2 of 10" and ↑/↓ are Apple's layout, not ours); it sits on the keyboard. It was at the screen's
  bottom edge only because the simulator was in hardware-keyboard mode (no software keyboard).
- **History card:** more space between the grey line and the results; ‹ › moved 18 pt further
  from Done.
- **Spacing:** every grey caption (`WordMenuNote.gapBelow`, 12 pt) has room before the choices
  under it (Connect Your AI, Settings' Workspace note, …). Pages that go straight from title to
  rows (Settings, About, Export & Print, Outline) get 12 pt more under the title
  (`startsWithRows`). Files, search, Themes and Markdown Basics are unchanged, as asked.
- **Liquid drag:** dragging the AI card bends its top edge with the drag's speed (up to 14 pt) and
  it springs back with a low-damped wobble on release. None under Reduce Motion.
- **Heading leading is optical** (both apps, Read, Preview and export): a heading's line-height
  multiple shrinks with its size, `1 + (m − 1) × body / size`, never below 1.08, so a large title's
  wrapped lines no longer look looser than the body.
- **Read Aloud start (kept):** a selection reads the selection; a caret in Write reads from the
  caret to the end (like Books and Kindle reading from where you are); Read mode, or a caret at
  the end, reads the whole document. The Mac now also falls back to the whole document when the
  caret is at the end (iPhone parity).
- **Keyboard missing after Accept in the simulator:** Simulator ▸ I/O ▸ Keyboard ▸ Connect
  Hardware Keyboard hides the software keyboard once the Mac keyboard is used (⌘K toggles it). A
  phone has no such mode; the app's own path brings the keyboard back.
- **"kkkk" / "ssss" text:** no document on disk had repeated-letter runs and the code has no path
  that writes repeated characters; consistent with a held simulator key repeating. Watch for it on
  a real phone.
- **Connect Your AI ▸ Other, model choice:** Claude, ChatGPT and Google pick from a curated list
  (cheapest by default). Other takes the model name the provider documents, typed at Connect, and
  Connect checks it really answers. Fetching the server's `/v1/models` list to offer a picker is a
  possible later step (owner decision).

## Evening review 2, 2026-11-28

- **Grey text → content gap.** `WordMenuNote.gapBelow` is 24 pt (was 12), so the space under any
  grey note is clearly larger than the title-to-note space above it. Checked: History, Connect
  Your AI.
- **Other provider: Model row.** On the Connect tap (the writer's tap, no document text) Lineform
  also asks the server for its models (`GET …/models`, `AIServerModels`; OpenAI-style `data[].id`
  or Ollama `models[].name`, hostile names dropped, at most 200). With no model typed, the check
  uses the first listed one. Connected, Other shows "Model ⌃⌄" like the big three, a menu of the
  listed models (`AIConnectionStore.setOtherModel`, only names from the list); a server with no
  list shows the name, or "Server default". Mac parity in `ConnectAIView`.
- **The menu's status line shows the full file name** ("Birds of the Estuary.md"), the same as the
  page's name tag.
- **Liquid drag, visible.** Bend reach 30 pt at drag speed / 1300 (was 14 pt / 2200, too small to
  see). The page's bottom edge bends opposite at 70 %, so the grey seam itself flexes: pull down and
  the page sags while the card's top dips; push up and the card bulges while the page gives way.
  The card's bend is drawn over the card (a dip under it was hidden). Low-damped spring back on
  release; none under Reduce Motion.

## Evening review 3 (2026-11-28)

- **History page:** with no history it says only "No earlier versions yet."; with history the one grey line is "Tap a passage to see its earlier versions." (the "your file only ever holds the current text" sentence is gone).
- **One place for the first line of content on every menu page.** A grey note or group label sits where Markdown Basics' first label sits; a page that starts with rows (Settings, About, Outline with headings) puts its first row where Basics' first card sits (`WordMenuMetrics.titleBottom` plus a hidden label's room, so it holds at every text size). Outline's empty text is a left-aligned grey note in that place; Export & Print's "File name" label sits there too.
- **AI split drag no longer sticks:** the edge wobble and the card height shared one animated value, so the wobble's spring dragged the height behind the finger. The wobble now animates in its own views (`EdgeBendView`).
- **Files root icons never change when a root opens** (owner). Only folders inside a root open and close (the Mac's tree already does; on iPhone a folder opens as its own page). On the Mac, the first workspace keeps the tray icon and each Workspace Folder added after it is a plain folder, matching the iPhone. iCloud and On My iPhone keep their icons on both apps.

## Black page visibility (owner, 2026-11-28, build 48)

On the pure Black page tint, faint washes vanished: History passage washes and the selected
passage, the "Version 2/2" bar, the text selection, find highlights, the Read Aloud pill, the
comment field, change marks and the reading ruler. Quiet's grey page and the menus were fine.

Decision: one rule, `LineformColors.washAlpha(_:over:)`. A page is Black when every sRGB channel is
below 0.06; on it a wash's alpha doubles (selection 1.5×), capped at 1. Every other page is
unchanged, byte for byte. Used by `HistoryPalette.opaqueFill`, `HighlighterSelection.fillColor`,
`ChangeMarkPalette.orangeFill` (still capped at AA), `PhoneInk.flatten`, the iPhone find highlights
and reading ruler, and the Mac's find highlights and reading ruler (Mac parity). Checked in the
simulator on Black: History mode, selection, the format row, the AI split and review.

## Word menu header never moves the list (build 50)

Owner, TestFlight build 49: on a brand-new note, ⋯ showed "Untitled", then the save state and
counts arrived and pushed Files and everything below down. "Everything files and below should not
move."

The status block (name, save state, counts) and the Convert to Markdown pill now sit in one
block of fixed height. A hidden template (three status lines and the pill) sets the height, and
the visible lines are drawn on top of it. "Untitled" alone, the save state, the counts and the
pill coming or going all change inside that space.

Verified on video, frame by frame: the Files row's top is at the same y in every menu-open frame.
States covered: a saved note, a new empty note ("Untitled"), a note right after typing with the
keyboard up (Saved, counts and pill), and after Convert (pill gone). Each was opened 3 or more
times.
