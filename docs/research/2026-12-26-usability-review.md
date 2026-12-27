# Usability review: what would make Lineform a really good version of itself

**Date:** 2026-12-26
**Asked by:** Carlos: "Something isn't quite there about this app."
**Status:** Review only. Nothing built, nothing decided. Where this disagrees with
`2026-11-27-decisions-record.md`, that file still wins until Carlos says otherwise. I say so each
time I push against it.
**Goes deeper than:** `2026-12-26-reading-experience.md` (the checklist pass). I don't repeat its
table; I refer to it where it was right.

**How I looked.** iPhone: I used the Debug build in the simulator with four sample notes (one
2,500-word report with a table, code, math, checkboxes, callouts, a footnote and front matter). I
went through first run, Menu, Files, search, Write, Read, Outline, Themes, Line Focus, Read Aloud,
History, Export, the writing bar, the Format sheet and selecting text. Mac: I could open the sample
note and capture Write, but I couldn't click in the Mac window from here, so Mac Read, the AI
drawer, History and ⌘K are judged from the code and docs. AI was not connected, so the AI flow is
judged from code too.

---

## Diagnosis

**Lineform is an editor that has a reading mode. It is not yet a reading app that can also edit.**
That is the thing that isn't there.

You can see it in four places:

1. **The front door is a blank writing page.** Every launch lands on "Untitled" in Write. To read
   something you tap Menu, Files, the note, then Read. Four taps, every time. The app has no idea
   what you were reading or where you stopped.
2. **Read is a picture of the file, not a place to be.** The Write / Read / Preview switch sits on
   top of the words the whole time you read (it covered a checkbox line and a quote in my
   screenshots). There is no sense of where you are, nothing to do with a passage except Copy, and
   the app forgets your place when you leave.
3. **Write and Read are two separate worlds.** Write shows raw Markdown with no shape at all: a
   `# Heading` is the same size and weight as body text, on both apps. So you're always choosing
   between "the view I can edit" and "the view I can stand to look at". Every strong competitor has
   closed that gap one way or the other. Lineform hasn't, and the three-way switch at the top of
   every screen is the scar.
4. **Good reading has to be set up.** The reading aids are real and well made, but every one is a
   setting you go and find: a sheet with nine presets, five tints, a font menu, five sliders and
   three switches; Read Aloud in the small grey part of the Menu; Line Focus under the sliders. The
   page you get before touching anything is loose and flat.

None of this is a missing feature. The parts exist. They are arranged around writing a file, and
the thing Carlos cares about is reading one.

---

## Flow by flow

### Opening and finding notes

**Today.** iPhone launches to a blank page with the keyboard up. Menu (the ⋯ button, bottom right)
→ Files → note. Files shows the folder list, and under it "Recent" cards that, with a few notes,
are the same notes again. Card previews show raw Markdown ("[ ] Bread [ ] Coffee [x] Olive oil",
"[!NOTE] This is a sample…"). Search is good and fast, but shows one line per note ("…ute at high
tide.") even when the word is there 33 times, cut mid-word, in a card that's two-thirds empty. The
Menu only opens from the button; you can drag it closed but not open. In the Menu, "Markdown
Basics" (a help page) is one of the three big words, above Themes and Read Aloud.

**What great looks like.** Apple Notes and iA Writer put you back where you were. Readwise Reader
and Matter open on "what you were reading", with how far along you are. iA Writer opens its library
with one swipe from the left edge. Bear's list shows two clean lines of each note, never symbols.

**The change.**
- **Launch puts you back in the last note, in the mode you left it, at the paragraph you left.**
  A blank page only when there are no notes yet, or when you tap New. This overturns the 12-02
  decision (blank page + keyboard at launch). I think that decision was right for a writing app
  and wrong for a reading one. New note stays one tap away (and the widget and Shortcuts already
  cover "I just want to jot").
- **Swipe from the left edge opens Files directly.** The Menu button stays for everything else.
- **One list in Files, not two.** Recent cards on top only when they differ from what's below;
  previews in plain words (strip `[ ]`, `[!NOTE]`, `#`, `**`); show a small "34 %" or "unread dot"
  where there's something to say.
- **Search shows every match in a note** (three, then "30 more"), whole words, and tapping one
  lands on that line in Read with the word marked.
- **Menu order follows the app's purpose:** Files, Outline, Read Aloud, Themes big; Markdown Basics
  moves down next to About.

### Writing

**Today.** Raw source, calm, fast. Markers are dimmed, quotes get a bar, links are blue. That's
all. Headings don't look like headings. A note written by an agent opens on seven lines of
`---` / `title:` / `tags:` before the first word. On the Mac the same, with the outline beside it.

**What great looks like.** Two honest answers exist. Typora, Bear, Craft, Notes and Obsidian's live
preview hide the symbols, so there is one view. iA Writer keeps the symbols but makes the source
itself handsome: headings are bold and bigger, the `#` hangs in the margin, so the text edge stays
straight and the page has shape while you type.

**The change.** Hiding the symbols is parked (item 6) for good reasons: it touches the caret,
selection, History and AI ranges. I agree with parking it. **Take iA's answer instead: style, don't
hide.**
- Headings in Write get weight and a size step (smaller steps than Read). This is drawing only; the
  text doesn't change, so History, AI ranges and spell check are untouched. Line heights change, so
  the place-keeping between Write and Read needs a check.
- Bold looks bold, italic looks italic, with the `**` still there and dim.
- Front matter folds to one dim line ("title, date, author, 2 more") that opens on a tap. The
  layout-only fold already exists for embedded pictures; this is the same trick.
- **Tap a paragraph in Read and choose Edit → Write opens with the caret in that sentence.** Read
  already knows which source line a checkbox came from. This one move is most of what "live
  preview" gives people: fix the typo you just saw, without hunting for it in the source.

Once Write looks like a page, Preview on the iPhone (the editor stacked over Read on a phone
screen) stops earning its third of the switch. I'd make the switch two-way on iPhone and keep
Preview on the Mac, where there's room. That breaks "same on both"; your own rule says usability
wins.

### Read mode

**Today.** Clean, native, correct. Tables, code with a copy button, math, checkboxes that work,
a date-and-author line from the front matter. But:
- The mode switch floats over the text and never leaves. So does the ⋯ button.
- The default page is very loose. "Line Height 1.5" measures about 1.8 on screen (30 pt lines for
  17 pt type), and the gap between paragraphs is about two and a half lines. An iPhone screen
  holds roughly 13 lines of body text. It reads like a double-spaced draft.
- Headings 2 and 3 are barely bigger than body (the first review covered this; it's right).
- Code has no background, so a code block looks like oddly coloured body text. The table doesn't
  use the width. Block math is small.
- `[^1]`, `==highlight==` and `> [!summary]` show as raw symbols. Agents write all three.
- Nothing remembers your place. Nothing shows how far you are.
- Select text and you get Copy, Look Up, Translate. That's the whole conversation.
- A link to another note doesn't open it. Only web and mail links do anything.

**What great looks like.** Apple Books: one tap and everything but the words is gone; tap again and
it's back, with a thin line showing where you are. Kindle: "6 min left in chapter". Reeder and
Matter: the article opens where you stopped, always. Notion: a faint list of headings at the edge
with the current one marked. Bear: tap a footnote number and the note pops up there.

**The change.**
- **Chrome leaves when you scroll down in Read and returns when you scroll up or tap.** Both apps.
  On the Mac the toolbar can stay; the sidebar and status line fade.
- **Set the page** (first review, bets 1–3) and add what it missed: real line spacing near 1.45,
  a paragraph gap under one line, a quiet tinted box behind code and callouts, tables that fill
  the column. Aim for 18–20 lines on an iPhone screen at the default size.
- **Remember the place per note, on the device.** Reopen at that paragraph. Nothing written into
  the folder.
- **A hairline of progress and "N min left"**, shown with the chrome, hidden with it.
- **Tap the note's name at the top → the headings**, current one marked. The Outline is two taps
  and a full screen away today and doesn't know where you are.
- **Draw what agents write:** all the callout types, `==highlight==`, footnotes as a tap-to-show
  popover. The first review listed these as separate small items. Together they are the difference
  between "Lineform shows my file" and "Lineform shows half my file as symbols".
- **Links between notes open the note, with a back button.** Plain `[text](other-note.md)` links,
  which every Markdown app and GitHub understand. No index, no promise to fix links on rename.
  This is the smallest honest version of parked item 41, and it turns a folder into something you
  can walk through.

### Reading aids: themes, presets, Line Focus

**Today.** The presets are thoughtful (Low vision, Dyslexia, Listening are rare and good). But the
sheet is a control panel: "17 pt", "12 px", "0.5", "820 px". Column Width at 820 px means nothing
on a phone. Line Focus works well, but its lit lines sit at the very top of the screen, tucked
under the mode switch, and you only find it at the bottom of the sheet.

**What great looks like.** Apple Books' panel: six looks, a size control, done; "Customize" is a
second level. iA Writer has almost no settings at all, because the default is the product.

**The change.**
- **Two levels.** Level one: themes, page tint, a bigger/smaller text control, Line Focus. Level
  two ("More"): font, spacing sliders, the switches. On iPhone, drop Column Width, and say "Tight /
  Normal / Open" rather than numbers.
- **Line Focus rests a third of the way down the screen**, where eyes rest, not under the switch.
- **Line Focus and Read Aloud get a place on the Read chrome** (they are the reading features),
  not only inside the sheet and the Menu.

### Read aloud

**Today.** Menu → Read Aloud. It starts from the top of the note even if you're in Section 4. The
bar has Pause, End and a word-highlight switch. No speed. No skip. No "from here". The app declares
no background audio, so I expect it to stop when the phone locks (not tested on a device).

**What great looks like.** Matter and Readwise Reader made listening half of reading: speed, skip
a sentence back, play from where you tap, controls on the lock screen, keeps going in your pocket.

**The change.** Start from the paragraph on screen. Select text → "Read from here". A speed
control (three or four steps). Back / forward one paragraph. Keep playing with the screen off,
with lock-screen controls and the note's name. This is the reading aid with the most headroom, and
it uses no AI and no server.

### Outline

**Today.** Mac: in the sidebar, every row with the same icon, long titles cut off. iPhone: Menu →
Outline, full screen, good indent lines. Neither marks where you are. Neither folds.

**The change.** Mark the current section. On iPhone, reach it from the note's name (above). On Mac,
drop the repeated icons and let indentation do the work, so titles fit. Folding a section (parked
item 10) is worth doing after place-keeping, not before.

### History

**Today.** A careful, original idea: keep versions of a passage, step through them. But you'd
never find it. The iPhone page says "No earlier versions yet." and stops. It doesn't say how a
version gets made (select text → Add to History, behind the ">" in the edit menu).

**What great looks like.** Apple's own Versions and Google Docs don't ask you to decide in advance.
iA Writer's Authorship shows whose words are whose without you doing anything.

**The change.** At minimum, the empty page says how: "Select a passage and choose Add to History
to keep this version." Better: keep a version by itself at the moments that matter (before an AI
edit lands, which it does; and when a file changes underneath you, which is exactly when you want
"what did it say before?"). Then History is a safety net you discover on the day you need it.

### Change marks

**Today.** Orange for text something else changed, an amber dot on changed files, lighter ink for
AI words. This is Lineform's most distinctive idea and it's nearly invisible: you learn what the
colours mean at the bottom of Markdown Basics.

**The change.** The first time orange appears, one line at the top: "An agent changed 3 passages.
Show me." with next / previous. That turns a colour into a review flow, which is what people who
work with agents actually need. It also answers the "render-as-HTML" crowd better than any layout
feature: they want to see what the agent did.

### AI (judged from code)

**Today.** Bring your own key; quick actions; review as an overlay with Accept / Reject. Write
only. Absent until connected. Honest and safe.

**The change.** The gap is in Read. "Ask about this note" and "explain this passage" are reading
acts, and Read is where you can't reach them. Allow Ask (answers only, no edits) from a selection
in Read. No rule bends: the reply is already plain text.

### Export

**Today.** A plain list: PDF, HTML, Markdown, Plain Text, Share, Print. Fine. The page has no back
arrow (Files, Outline and History do); you leave through ⋯.

**The change.** Add the back arrow. Put "Share as PDF" in the Read chrome's share button, since
sending someone a nice page is the usual reason to export.

### iPhone writing bar and Format sheet

**Today.** The bar is right: four things while typing, B / I / Link / Replace on a selection,
table commands in a table. The Format sheet replaces the keyboard, like Notes. Two problems. The
heading row opens scrolled to "Body", so Heading 1, 2 and 3, the ones people use, are off screen
to the left. And three things you need on a phone aren't anywhere: a checklist in the List menu,
indent / outdent for list items (no Tab key on the phone), and undo on the bar (it's inside the
sheet, or shake).

**The change.** Fit the seven styles in one row without scrolling (short labels: H1 H2 H3 H4 H5 H6
Body, each at a hint of its size). Add Checklist to List. When the caret is in a list, the bar
shows indent and outdent. Put undo on the bar.

---

## Obsidian 1.16 mobile: what to take, what to leave

I went through the frames. Obsidian's update is about making a power tool feel native. Lineform is
already native, so most of the lesson is in the details.

| Obsidian shows | Verdict | Why |
|---|---|---|
| Native, opens faster, smoother | Already have | Lineform's edge. Keep measuring launch-to-text. |
| Swipe to switch tabs | **Take the gesture, not the tabs** | The phone has no tabs and shouldn't. But swiping is how Obsidian makes moving around free. Lineform's version: edge swipe opens Files. |
| Tap empty space to create | Leave | Lineform already opens on a page you can type on. |
| Properties header | **Take half** | Obsidian turns front matter into an editable form. Wrong for Lineform: it's a form on top of your text. The right half: Read shows *all* the top-of-file lines quietly (status, tags), not only title, date, author; Write folds them to one line. |
| Backlinks | Leave for now | Needs links first, then an index of every file. Do plain links (above). Revisit when links are used. |
| Live preview | **Take the feeling, not the mechanism** | "Style, don't hide" plus "tap in Read to edit there". See Writing. |
| Contextual toolbar | Already have | Lineform's three states are cleaner than Obsidian's seven icons. Borrow only undo. |
| Draw and scan | As decided | Scan is in. Drawing stays a later idea; it's a picture saved beside the note, so it fits when wanted. |
| Formatting keyboard | **Take three details** | All heading levels visible at once; lists and indent in the same panel; a highlight button (once `==` is drawn). Obsidian's panel is denser than Lineform should be, but its heading row is better. |
| Markdown gamepad | Leave, **except two buttons** | You said no on 12-02 and I agree: a control pad is the opposite of calm. But two things on it fix real phone problems: indent / outdent, and move a line up or down. Those belong on Lineform's bar when the caret is in a list. The cursor pad duplicates the space-bar trackpad. Selection mode is a power tool. |
| Visual table editing | Leave | Decided: tables stay typeable. The table bar already covers it. |
| Footnotes in a sheet | **Take** | The pattern is right: tap the number, a small card shows the note. Lineform shows `[^1]` raw today, which is a visible flaw in agent-written notes. I'd move footnotes from "eventually" to soon. |
| Lock-screen voice capture | Leave | It's a capture feature for a capture app. Lineform's lock-screen move is the reading one: a widget that says "Continue: Harbour survey, 34 %". |

The one thing in the video that should sting: at no point does Obsidian's phone app show a symbol
you didn't ask to see. Lineform's Write shows all of them, unstyled. That's the gap "style, don't
hide" closes at low risk.

---

## Object-oriented / typed notes: the argument

**What they are.** In Capacities a note is a Book, a Person, a Meeting, each with its own fields
and its own page look. Tana lets you stack types. Obsidian's version is lighter: a few lines at the
top of the file, shown as a form, queried by "Bases".

**What people get from them.** Three things. Notes of a kind look alike. You can ask for "all
books I finished this year". And an object page feels made: a header, a few facts, then the text.

**Why it doesn't fit Lineform.**
- **It needs a database.** "All books" means reading every file and keeping an index. The ground
  rules say no app-owned document database, and for good reason: it's the point where your notes
  start living in the app instead of the folder.
- **It needs forms.** Fields have to be edited somewhere. That's a settings screen on top of every
  note. Not calm, and not Markdown.
- **It asks you to design before you write.** People who love these tools enjoy building the
  system. Lineform's promise is that there is no system: open a file, read it, write in it.
- **Lineform's notes increasingly aren't typed by the reader at all.** They're written by agents.
  An agent can put `type: meeting` at the top without any help. What's missing isn't a way to
  declare types. It's a reader that makes what's declared easy to see.

**What's true in it, and what to do about that.**
- The "this page feels made" part is real, and it's a reading feature. Lineform's front matter
  header is the place for it: show status, tags and any other top-of-file lines as one quiet row
  under the title. No editing form. The file is the form.
- The "find all of a kind" part is mostly covered by search you already have: searching
  `status: draft` finds them. If that becomes a weekly habit, the smallest next step is the
  Tolaria one already parked: Files can group by a `type:` line. No schemas, no fields.
- The thing typed-note users actually feel, underneath, is **connection**: getting from this note
  to that one and back. Plain links between notes give that for almost no cost.

**Verdict: skip the system, take the header and the links.** I'd change my mind if Carlos's own
folder grew past a few hundred notes and he kept wanting lists by kind. Until then, typed notes
solve an organising problem, and the missing thing here is a reading one.

---

## Where the identity should bend, and where it shouldn't

- **Bend:** launch on a blank page → launch where you left off. (Reading app.)
- **Bend:** identical controls on Mac and iPhone → the phone drops Column Width and Preview.
  (Your "usability over parity" rule already allows it.)
- **Bend slightly:** Read never changes the file except checkboxes → Highlight writes `==…==`, on
  a deliberate tap. It's plain text other apps read.
- **Don't bend:** plain files, no database, no hidden syntax, no built-in AI, no forms over text.
  Nothing above needs any of those.

---

## Ranked top 5

1. **Come back to where you were.**
   *What you'd see:* open Lineform and you're in the note you were reading, in Read, at the same
   paragraph, with a thin progress line and "6 min left". Swipe from the left edge for Files.
   *Why:* it's the single change that makes the app behave like a reader. Today it greets you with
   a blank page and four taps.

2. **Read gets out of its own way.**
   *What you'd see:* scroll down and the switch and button fade; only the page is left. Tap and
   they return, with Line Focus, Read Aloud and the headings list right there.
   *Why:* the switch covers your text today, and the reading aids are buried. This fixes both with
   one behaviour.

3. **Set the page, and draw everything in it.**
   *What you'd see:* tighter lines, clear heading steps, code and callouts in quiet boxes, about
   19 lines per screen instead of 13. Footnotes pop up, highlights are highlighted, every callout
   type is a box.
   *Why:* this is the page before any setting is touched. It's also what makes agent-written notes
   look designed instead of half-raw.

4. **One page, not two worlds.**
   *What you'd see:* in Write, headings look like headings and the top-of-file lines fold away. In
   Read, tap a sentence → Edit puts the caret there. On iPhone the switch is just Write / Read.
   *Why:* it removes the constant choice between the view you can edit and the view you can read,
   without the risk of hiding symbols.

5. **Read aloud becomes a player, and Read becomes something you can act in.**
   *What you'd see:* "Read from here", a speed control, skip back a paragraph, keeps going with the
   phone locked. Select text in Read: Highlight, Read from here, Ask. Links to other notes open
   them.
   *Why:* listening and marking are what the best reading apps are loved for, and Lineform has the
   hard parts built already.

Smaller things worth doing whenever the area is touched: Checklist and indent on the writing bar;
all heading levels visible in the Format sheet; History's empty page says how; Export gets a back
arrow; Files shows one list with clean previews; search shows every match; Markdown Basics moves
down the Menu; "An agent changed 3 passages. Show me."
