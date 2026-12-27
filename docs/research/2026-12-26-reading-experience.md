# Making reading in Lineform feel truly good

**Date:** 2026-12-26
**Asked by:** Carlos: "what can we do to make the reading aspect … just a lot better? … there's something not quite there."
**Status:** Research only. Nothing built, nothing decided. Read `2026-11-27-decisions-record.md` first. That file still wins where the two disagree.

---

## What's missing (short answer)

Lineform has spent the last rounds adding **reading aids**: Line focus, read-aloud highlight,
presets, tints, Increase Contrast, checkboxes, tables, a front matter header. They are good, and
you have to switch them on. What's missing is the plain page you get **before** you switch
anything on. Three things are holding it back:

1. **The page isn't set like a page yet.** Read uses Write's settings. On Mac the default line
   is about 90 characters long (820 pt column, 17 pt SF Pro, plus 0.5 pt of extra letter spacing).
   That is at the very top of the comfortable range (45–90; about 65 is ideal). All body text gets
   extra letter spacing, and typographers advise against that for normal-size lowercase text.
   Headings are only slightly bigger than the body: Heading 2 is +3 pt, Heading 3 is +2 and
   Heading 4 is +1, all bold. You can't see the shape of a long note at a glance. The result
   reads like a nicely set editor, not like a page someone designed.
   (`ReadingProfile.swift:144-156`, `MarkdownPreviewRenderer.swift:52-59`, `MarkdownTextStyle.swift`.)
2. **You can't tell where you are in a long read.** Read has no progress line and no "minutes
   left". As far as I can find in the code, a file doesn't reopen where you stopped. Today only
   the switch between Write and Read keeps your place (`ModePositionKeeper`). The outline lives
   in the Mac sidebar and the iPhone Menu, away from the page, and you can't fold a section. A
   2,000-line agent report is one long wall.
3. **Plain Markdown can carry more structure than Lineform shows.** People and agents already
   write summaries, "tl;dr" boxes, folding callouts, `==highlights==` and footnotes. Lineform
   draws only GitHub's five callout types and no footnotes or highlights. Everything else falls
   back to a plain quote or raw text.

The "render-as-HTML" trend shows the same gap from the other side. People turn agent output into
HTML pages because they want four things: **a summary at the top, structure they can move
through, a clear hierarchy, and a way to respond.** Lineform can give all four from plain `.md`
files, with no HTML. That is the opportunity, and it fits the ground rules.

---

## All ideas, one table

Verdicts: **Now** = do in the next round. **Later** = good, but not next. **Skip** = doesn't fit.
Sizes are rough. Small is about a day or two, medium is about a week, large is more than that.
"Both apps" applies to every row unless a row says otherwise.

| # | Idea | Verdict | What the reader sees | What Lineform has today | Size |
|---|---|---|---|---|---|
| 1 | Read gets its own line length | **Now** | Lines of about 65–75 characters in Read, even when Write is wider | One column setting (820 pt) shared by Write and Read | Small |
| 2 | No extra letter spacing on body text | **Now** | Tighter, more even text; headings slightly tighter still | +0.5 pt on body and headings in every theme | Small |
| 3 | Clearer heading steps and spacing | **Now** | Each heading level looks different; more space above a heading than below it, so it sits with its own text | +11/+3/+2/+1 pt, all bold; spacing comes partly from blank lines in the file | Small–medium |
| 4 | Progress and time left | **Now** | A hairline progress bar at the top of Read; "6 min left" where the word count is | Word count only; reading time open since July (items 49–50) | Small |
| 5 | Reopen where you stopped | **Now** | A long note opens in Read at the paragraph you left | Kept only between Write and Read | Small |
| 6 | Chapter map on the page | **Now** | Mac: the outline marks the section you're in. iPhone: a tap on the title shows the headings, with the current one marked | Mac outline sidebar; iPhone Outline in the Menu | Medium |
| 7 | Every Obsidian callout type, including folding ones | **Now** | `> [!summary]`, `[!question]`, `[!example]`, `[!quote]` etc. draw as boxes with an SF Symbol. `[!note]-` starts closed and opens on a tap | GitHub's 5 types only; anything else is a plain quote | Small |
| 8 | A summary at the top | **Now** | A `> [!summary]` / `[!tldr]` block, or a `summary:` / `description:` line at the top of the file, shows as a quiet box under the title | Front matter header shows title, date and author; other keys are hidden | Small |
| 9 | `==highlights==` | **Now** | Highlighted text looks like a highlighter mark in Read | Parked 2026-12-02 (Carlos's mymind reference) | Small |
| 10 | Agent skill writes "briefing-shaped" Markdown | **Now** | Agent reports open with a title, a summary box, numbered takeaways, then detail. They look designed in Lineform and stay readable anywhere | `lineform` agent skill (item 16) | Small |
| 11 | Copy as prompt | **Now** | Select text in Read → "Copy for agent": the passage, the file path and the heading it sits under, ready to paste into any agent | Ask / comment-to-AI in the selection bar (connected AI only) | Small |
| 12 | Fold a section under a heading | **Later (soon)** | Tap a heading's arrow to hide its section; folds stay put while the file is open | Parked item 10 | Medium |
| 13 | Footnotes as popovers | **Later (soon)** | A small number; tap it and the note pops up beside the text | Not drawn at all (parked 17a) | Medium |
| 14 | Sidenotes on wide screens | Later | Notes sit in the margin beside their line on Mac / iPad / open Duo | Parked 17b | Medium |
| 15 | "Brief me" | Later (strong) | On a long note: a sheet with the gist, 3–7 takeaways and a chapter list, made by the connected AI. Not saved unless you tap Save, which makes a normal `.md` next to it | Ask exists; no summary view | Medium |
| 16 | Highlight while reading | Later | Select → Highlight writes `==…==` into the file, so the mark works in any app | Needs #9 first | Small–medium |
| 17 | Light hyphenation on iPhone | Later | Fewer ragged gaps in a narrow column; never in the Dyslexia preset | None | Small |
| 18 | Type that grows with a wide Mac window | Later | Text size rises a little as the window widens, so the page keeps its proportions (iA Writer does this) | Fixed size | Small–medium |
| 19 | Hanging punctuation | Later | Opening quote marks sit in the margin so the text edge stays straight | None; TextKit has no built-in support | Medium |
| 20 | Link previews | Later | Hover or long-press a link to another note to see its first lines | Waits on links between notes (item 41) | Medium |
| 21 | Notes in the margin for an agent | Later | A note on a passage that an agent can read | Parked item 27 | Medium |
| 22 | Tabs inside one document (Briefing / Transcript / Source) | Skip | — | Three files in a folder does this already, and plain Markdown has no tabs | — |
| 23 | Filter chips, sliders, live widgets | Skip | — | Needs code in the page. This is HTML's real strength; leave it to HTML | — |
| 24 | Drop caps, small caps, ornaments | Skip | — | Pretty on Gwern's site, but busy in a notes app | — |
| 25 | A new "pull quote" syntax | Skip | — | `> [!quote]` (row 7) covers it with no new syntax | — |
| 26 | Page turns like Books | Skip | — | Scrolling suits notes; maybe revisit for iPad | — |
| 27 | Object-oriented notes (Capacities, Tana) | **Skip** | — | See verdict below | Large |
| 28 | Folder as a table or cards | Later, unchanged | — | Still "talk about later" from 2026-11-28 | Large |

---

## The strongest bets

### 1. Set the page (rows 1–3): the biggest change for the least work

This is what makes Lineform feel designed before any setting is touched. Everything else in
this doc builds on it.

- **Line length.** Butterick's
  [rules](https://practicaltypography.com/summary-of-key-rules.html) put a comfortable line at 45–90
  characters, and book typesetters aim for about 65. Lineform's 820 pt default gives about 90 at
  17 pt. Give **Read its own default column** of about 640–680 pt on Mac (roughly 70 characters).
  Write stays as it is: when you're writing you want room, and when you're reading you want a
  page. The slider stays, so anyone can widen it again.
- **Letter spacing.** Butterick's [letterspacing page](https://practicaltypography.com/letterspacing.html)
  says normal-size lowercase text doesn't need extra spacing, and headlines usually get less, not
  more. SF Pro and New York already adjust their own spacing for each size. Set body spacing to 0
  in Read and a small negative value on headings 1–2. This also helps the "weights read a bit
  thick" feeling (parked item 15), because loose spacing makes bold look heavier.
- **Headings.** Butterick's [headings page](https://practicaltypography.com/headings.html)
  recommends showing headings mainly with **space**: more above than below, so a heading clearly
  belongs to the text after it. Each level should get the smallest size step that still looks
  different, and two or three levels are enough. Today Heading 2, 3 and 4 differ by only 1 pt
  each, and the space around them depends on how many blank lines the file has. Proposal: fixed
  space above (about 1.6× the paragraph gap) and below (about 0.5×), and a scale like +9 / +4 /
  +1.5 / 0. Heading 4 could stay at body size and set itself apart with weight alone.
- Cost: changes to a few constants and paragraph styles. Render goldens and PDF page breaks will
  move, so record new goldens. Carlos tunes the numbers in the simulator, as with the presets.

### 2. Know where you are (rows 4, 5, 6, then 12): the long-read fix

Kindle and Apple Books both show time or pages left in the chapter. Readwise Reader
[made its progress view more detailed](https://apps.apple.com/app/id1567599761) and remembers
your place in every document. Notion now puts a quiet table of contents along the page's right
edge. Gwern.net combines a table of contents, an abstract at the top and
[collapsible sections](https://gwern.net/design), so very long pages are still pleasant to read.

For Lineform:
- A **hairline progress bar** at the top of Read, in the theme's hairline colour, plus "N min left".
  The earlier research warned that [Bear's estimate is wrong](https://apps.apple.com/us/app/bear-markdown-notes/id1016366447?see-all=reviews).
  Count only the words still below you, leave code and tables out, and use about 230 words a
  minute. While read-aloud is on, use its actual speed.
- **Reopen where you stopped.** Store the position per file on the device, keyed the same way the
  unread dots are. Nothing is written into the folder, so this keeps the "nothing hidden in your
  folders" rule.
- **Chapter map.** Mark the current section in the outline Lineform already has. On iPhone, a tap
  on the title (or the Menu's Outline) jumps to a heading. Folding sections (row 12) comes next.
  It is the same mapping problem as checkbox taps, which is already solved.

### 3. A rich page from plain Markdown (rows 7–10): the answer to "render-as-HTML"

**What the trend says.** Thariq Shihipar (Claude Code team) argued in May that agents should
often write self-contained HTML instead of Markdown. His
[gallery](https://thariqs.github.io/html-effectiveness/) shows why: diagrams, side-by-side
comparisons, collapsible sections, things that are easy to skim, and "export" buttons that turn
UI tweaks back into text for the agent. [Simon Willison](https://simonwillison.net/2026/May/8/unreasonable-effectiveness-of-html/)
found it convincing for output. [Justin Duke's reply](https://jmduke.com/posts/be-careful-what-you-make-easier/)
is the important counterpoint. Thariq admits HTML is slower to generate, has noisy diffs and is
harder to edit. The real fix for a 500-line plan nobody reads is a shorter, better-shaped plan,
not a fancier format. Todd Dailey's render-as-html skill (briefing / transcript / source tabs,
numbered takeaways with pins, a chapter map, a thesis box, "copy as prompt") is a polished
example of the pattern. I couldn't find his post online, so this description comes from Carlos's
summary.

**What Lineform should take from it:** the *shape*, not the format. Almost everything in Todd's
briefing already has a plain Markdown form that other apps understand:

| In the HTML briefing | Plain Markdown that Lineform would draw |
|---|---|
| Thesis box / pull quote | `> [!quote]` or `> [!abstract] Thesis` |
| "What to take away" cards | A numbered list under `## Takeaways`, or one `> [!tip]` per takeaway |
| Notable claims | `> [!question]` / `> [!example]` callouts |
| Chapter map | Headings, and the chapter map from bet 2 |
| Collapsed transcript | `> [!note]- Transcript` (folding callout, closed by default) |
| Summary at top | `> [!summary]` or a `summary:` line at the top of the file |
| Pins | `==highlight==` (row 9), later highlight-while-reading (row 16) |
| Light/dark toggle | Already there: themes and tints |
| Copy as prompt | Row 11 |

Obsidian's [callouts](https://help.obsidian.md/callouts) already define this vocabulary. It has
about a dozen types with aliases (`summary`/`tldr`, `question`/`faq`, `example`, `quote`, `bug`,
`success`…) and `+`/`-` for folding. Lineform stops at GitHub's five (`MarkdownBlockGrouping.swift:259`).
Drawing the full set as monochrome SF Symbols (as today) is small work. Unknown types should draw
as a Note box with the type as its title, as Obsidian does, rather than becoming a plain quote.
Then add a few lines to the `lineform` agent skill: "for reports and briefings, open with a
title line at the top of the file, a `[!summary]` box, then numbered takeaways, then detail; put
long raw material in a closed `[!note]-`." Any agent, not only Claude, will then produce pages
that look designed in Lineform, show cleanly on GitHub and in Obsidian, and stay diffable plain
text. That answers every complaint Duke makes about HTML.

What doesn't carry over, honestly: tabs, filter chips and live widgets need code in the page.
Lineform shouldn't imitate them (rows 22–23). When someone truly needs an interactive page,
that's HTML's job.

### 4. Brief me (row 15, with 11): reading agent output fast

Readwise Reader's Ghostreader puts summaries and questions next to the text, and in 2026 it can
[see your whole library](https://readwise.io/reader/update-aug2026). One reviewer
[warns](https://dev.to/pickuma/readwise-reader-review-is-it-worth-it-for-developers-in-2026-33kf)
that summaries strip the nuance out of technical documents. Lineform's version must stay inside
the ground rules. There is no AI built in, so it uses whatever AI the person connected, and
nothing is saved by itself:

- On a long note, "Brief me" opens a sheet with three to five sentences of gist, 3–7 takeaways
  (each one jumps to its place in the text) and the chapter list. It is written in the bet 3
  Markdown, so it draws with the same renderer. **This clashes with a standing rule:**
  `AGENTS.md` says the AI reply is "plain text, never rendered as Markdown". Brief me needs an
  explicit product decision to relax that for this one view. Until then, it shows as plain text,
  or it only works through the agent route (an agent writes the brief file and Lineform opens it).
- **Save** writes it as an ordinary `Name – brief.md` beside the original, only when tapped.
- Row 11 ("Copy for agent") is the reverse direction and needs no AI at all. It copies the
  selected passage with its file path and heading, so you can tell any agent "change this". It is
  Todd's "copy as prompt", made for an app that works with any agent.

Build bet 3 first. Once agents write briefing-shaped files, "Brief me" is only needed for notes
that weren't written that way.

### 5. Read with a pencil (rows 9, 16, then 13–14): later, but it's where reading becomes active

Readwise, Kindle and Apple Books all let you mark text while you read. Distill and Gwern put notes
[in the margin](https://gwern.net/sidenote) instead of at the bottom of the page. For Lineform,
the plain-file version is `==highlight==`, which iA Writer, Bear, Obsidian and Typora already read.
Draw it first (row 9), then add a Highlight button in Read's selection bar that writes the
marks (row 16). This is the one reading feature that changes the file, so it's a deliberate tap,
never automatic. Footnote popovers and sidenotes (already parked) belong to the same family.

---

## Object-oriented notes: verdict

**Skip.** Nothing has changed since 2026-11-27.

- **Where it stands.** The Nov 26 research put "Tags and databases" on the skip list. The
  decisions record (2026-11-27) kept it there. On 2026-11-28, "Note types" (Tolaria's `type:` line)
  and "Databases / folder as a table" (the 2026-11-21 brainstorm, Obsidian Bases, Quiet.md) went
  into **"To talk about later"**, with nothing decided. No later decision changed that.
- **What it is.** In Capacities every note has a type (Book, Person, Meeting) with its own
  fields. Tana's "supertags" can be stacked on one note. Reviewers praise Capacities' gentle start
  but say Tana takes [weeks to learn](https://www.asianefficiency.com/technology/tana-vs-capacities-vs-logseq/)
  and is [cloud-only](https://dev.to/pickuma/tana-review-an-outliner-based-pkm-tool-that-thinks-in-graphs-8l8).
- **Why it doesn't fit.** It's an organising system, not a reading improvement. It needs
  definitions of types, forms for fields and views that query them. That is the "notes system"
  the research said would turn a reader into something else. It also makes you design a
  structure before you write, which works against "open the app and just write".
- **The part that does help reading** is already here or close. The front matter header shows a
  note's title, date and author. Bet 3's summary box gives every note a lead. If Carlos later
  wants "see what an agent put in this folder", the light version is Tolaria's "lenses, not
  schemas": an optional `type:` line that the Files list can group by. That belongs to the parked
  folder-views talk, not to reading.

---

## Sources

- Practical Typography: [key rules](https://practicaltypography.com/summary-of-key-rules.html),
  [headings](https://practicaltypography.com/headings.html),
  [letterspacing](https://practicaltypography.com/letterspacing.html)
- Gwern.net: [design features](https://gwern.net/design), [sidenotes](https://gwern.net/sidenote)
- Distill: [article guide (margin notes, hover footnotes)](https://distill.pub/guide)
- Thariq Shihipar's [HTML gallery](https://thariqs.github.io/html-effectiveness/); Simon Willison's
  [write-up](https://simonwillison.net/2026/May/8/unreasonable-effectiveness-of-html/); Justin Duke,
  [Be careful what you make easier](https://jmduke.com/posts/be-careful-what-you-make-easier/)
- Obsidian [callouts](https://help.obsidian.md/callouts)
- iA Writer: [responsive type](https://ia.net/topics/bringing-responsiveness-the-app-world),
  [preview templates](https://ia.net/writer/support/preview/templates)
- Readwise Reader: [Aug 2026 update](https://readwise.io/reader/update-aug2026),
  [App Store](https://apps.apple.com/app/id1567599761),
  [developer review](https://dev.to/pickuma/readwise-reader-review-is-it-worth-it-for-developers-in-2026-33kf)
- Capacities and Tana: [Asian Efficiency comparison](https://www.asianefficiency.com/technology/tana-vs-capacities-vs-logseq/),
  [Tana review](https://dev.to/pickuma/tana-review-an-outliner-based-pkm-tool-that-thinks-in-graphs-8l8)
- Lineform code read for this doc: `ReadingProfile.swift`, `ReadingPreset.swift`, `Theme.swift`,
  `MarkdownTextStyle.swift`, `MarkdownPreviewRenderer.swift`, `MarkdownBlockGrouping.swift`,
  `LineformiOS/Menu/OutlineSection.swift`, `LineformiOS/DocumentScreen.swift`
