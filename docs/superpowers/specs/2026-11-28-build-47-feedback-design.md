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
