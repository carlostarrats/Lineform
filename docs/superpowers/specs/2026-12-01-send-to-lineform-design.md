# Send to Lineform: Share extensions, the `lineform` command and the agent skill

**Status:** approved by Carlos in conversation, 2026-11-30 (built from 2026-12-01).
**Goal:** get text out of Claude, Codex or any other app and into Lineform without saving a file to
the Desktop and opening it by hand. The work has four parts:

1. **iPhone Share extension**: Lineform appears in the share sheet and saves the shared text as a
   note.
2. **Mac Share extension**: the same thing from the Mac's Share menu.
3. **`lineform` command and Lineform agent skill**: for Claude Code, Codex and other agents
   (decisions record item 16, sources 31 and 32).
4. **Custom-UI list**: a record of every custom piece that imitates native UI, so each one can be
   re-matched after an OS redesign (`docs/architecture/custom-ui-register.md`).

Skipped: showing Lineform inside Claude or Codex (an MCP view, decisions record item 34).

## 1 and 2. Share extensions (iPhone and Mac, same behaviour)

### What the person sees (option 3, chosen 2026-11-30)

- In any app's share sheet (Claude, Safari, Notes and others), they tap **Lineform**.
- There is no compose sheet. The note is written to disk first. Only then does a small
  **"Saved to Lineform"** box appear (a check symbol over the words) for about one second, and the
  extension closes. The person stays in the app they shared from.
- If the write fails, the box says **"Couldn't save"**, with a one-line reason, and stays until it
  is tapped or clicked. It never says "Saved" unless the file is on disk.
- Lineform does not open: iOS doesn't let a share extension open its main app.
- The box is built from system parts (SF Symbol `checkmark`, the system material, the system font,
  Dynamic Type), so it looks native. Apple has no public API for its own "Copied" box, so this
  is a custom piece and is listed in `custom-ui-register.md`.
- Mac: the same box (mockup approved 2026-12-01). macOS dims the sharing window and shows the
  box centred over it; measured by hand from TextEdit on 2026-12-01: "Saved" visible for 0.9 s, then
  about 0.2 s of fade, and the sharing window is active again. Return presses OK on the failure
  box. The box is one fixed size, 260 × 140 pt: the share session shows the view at the size it has
  when first presented and ignores every later change (the view's frame, `preferredContentSize`
  and the window's size were all tried), so it starts big enough for the longest failure reason
  (checked by hand with "Lineform's notes folder isn't available.", which fits on one line). Found by hand: a Mac text selection arrives as the item's content text
  with no attachments (handled), and the view needs a real starting frame or it stays 0×0 and
  draws nothing.
- iPhone (owner ruling, 2026-12-01: option A): iOS always presents a share extension in the
  sharing app's own full-height sheet, and the extension can't resize or hide it with public API.
  A see-through workaround made the box float, but the host app drew a white card sliding away
  on exit, and it depended on undocumented view layout. So the box sits in Apple's own sheet,
  which then slides away. That sheet is native and updates with iOS.

### What it accepts

- Plain text (the main case: a Claude reply).
- A `.md`, `.markdown` or `.txt` file: its text is saved as a new note (the original file is
  never touched).
- A web link on its own: saved as a note holding the page title (when the sharing app gives
  one) and the link. Saving the article itself is item 53 and isn't part of this work.
- Anything else (images, PDFs): the extension doesn't offer itself
  (`NSExtensionActivationRule`).
- Plain text is matched with `UTI-EQUALS` (`public.plain-text`, `public.utf8-plain-text`,
  `public.utf16-plain-text`), never `UTI-CONFORMS-TO`: source code (`public.swift-source` and
  the rest) conforms to plain text, and with conforms the extension was offered for a `.swift`
  file (found by hand, 2026-12-01). Markdown and rich text still use conforms. On iPhone the
  Lineform icon can still appear for a code file: that is the app's own "open in" (its document
  types claim plain text, as before), not the extension.

### Where the note goes

The note goes where Lineform already keeps notes, so it shows up in Files and the sidebar with no
extra step:

| Situation | Where the note is written |
|---|---|
| iCloud available (Release) | Lineform's iCloud folder: `iCloud.com.lineform.app` `/Documents` (iCloud Drive › Lineform), on both devices. Same folder as `DocumentFolderResolver`. |
| iPhone, iCloud off | The app group `group.com.lineform.app`, folder `Shared Notes/`. The app moves it into On My iPhone › Lineform the next time it becomes active (coordinated move, never overwriting). |
| Mac, iCloud off (and every Debug build) | The app group `TV4QZT7A7X.com.lineform.app` (Mac form), folder `Shared Notes/`. The next time Lineform becomes active, the note is moved into New Lineform Note's staging folder and opens as a TAB in the frontmost window, placed the way File ▸ Open places files (a blank Untitled tab is replaced). Several waiting notes open as several tabs, never several windows. |

Small calls I made (per the "make small calls myself" rule):

- The note is named from its first line with the existing rules: `DocumentNaming` /
  `AutosavePlanner` in LineformCore, the same as a new iPhone note. A name is never reused or
  overwritten (`coordinatedWrite(..., replaceExisting: false)`, with a retry on a name clash).
- The text is written exactly as received, apart from the line endings the codec keeps.
- A note moved out of `Shared Notes/` is named from its text again where it lands, never from the
  name it waited under ("Notes 2" stays "Notes …", never "Notes 2 2").
- Testing a Debug build on the Mac: the team-prefixed app group opens only for a binary signed by
  that team, and Debug signs ad hoc, so an ad hoc Debug extension fails with "Couldn't save". Re-sign
  the built app and extension with the Apple Development identity (keeping their entitlements) to
  test by hand. Release is signed by the team, so this only affects local testing.
- "Saved" means saved on disk in Lineform's storage. In the iCloud-off cases, the file sits in
  the app group until Lineform next opens. It's on disk either way, so nothing is lost, and
  "Saved" is true.
- No extra Settings row, no prompts, no network.

### Targets and entitlements

- `LineformShareiOS` (iOS share extension, `com.lineform.app.share`): iCloud container plus app group
  `group.com.lineform.app`, the same as the app.
- `LineformShareMac` (macOS share extension, `com.lineform.app.share`): sandbox, iCloud container,
  app group. The Mac app re-adds its app group key: the July note in `Lineform.entitlements` says
  the App ID and profiles still carry it.
- Debug builds of both extensions carry no iCloud entitlement (the existing rule), so they always use
  the app group path.
- Shared code: a small `SharedNoteWriter` in LineformCore (name, write, never overwrite, pick the
  folder), unit-tested, used by both extensions and by the apps' "pick up shared notes" step.

## 3. The `lineform` command and the agent skill

### Background

A command installed *by* the App Store app is impossible: a sandboxed helper can't launch the
app or open a file (`2026-07-29-sandboxed-cli-helper-design.md`, closed). Item 16 is the route
that stays within the rules: a small shell script the person installs from the site or the repo,
outside the app, which uses `open -b com.lineform.app`. Opening a file that way gives Lineform the
same access a Finder double-click does.

### The command (`skills/lineform/bin/lineform`, POSIX sh, macOS)

| Usage | What it does |
|---|---|
| `lineform FILE...` | Opens each file in Lineform (`open -b com.lineform.app`). |
| `lineform new [TEXT]` / `... \| lineform new` | Writes TEXT (or stdin) as a new note in the notes folder, named from its first line, never overwriting, then opens it. |
| `lineform folder` | Prints the notes folder new notes go to. |
| `lineform watch [DIR]` | Opens in Lineform any Markdown/text file created or changed under DIR while it runs. Works with every AI and every editor, with no setup inside the AI (owner ruling 2026-12-01: "Claude Code only is unacceptable"). |
| `lineform help` | Prints the commands and what Lineform renders: **the skill tells agents to read this first**, so the skill doesn't rely on facts that can go stale. |
| `lineform version` | Prints the command's version. |

- Notes folder: `$LINEFORM_FOLDER` when set; otherwise Lineform's iCloud folder
  (`~/Library/Mobile Documents/iCloud~com~lineform~app/Documents`) when it exists; otherwise
  `~/Documents/Lineform` (created).
- Names follow the app's `DocumentNaming` exactly (32 characters, "Untitled", the same marker
  and character rules), so a note from the command looks like one made in Lineform. The check
  script compares the two on a fixture table.
- Fails loudly (non-zero exit and a message) when Lineform isn't installed or a write fails.
- Backward compatible forever: options are only ever added, never renamed or removed.
- Install: one line that copies the script into `~/.local/bin` (documented in the skill's README
  and on the site), or the same as a shell function for people who prefer that.

### The skill (`skills/lineform/SKILL.md`)

Installed with `npx skills add carlostarrats/Lineform` (the repo is public) or by copying the
folder into `~/.claude/skills/`. Its jobs, each checked against the code when written:

1. **Send and open:** use `lineform new` / `lineform FILE`.
2. **Write Markdown that looks right in Lineform:** what renders, taken from the renderer and
   `MarkdownReference`, not from memory.
3. **Edit notes so changes can be reviewed:** edit files in place (Lineform live-reloads, and
   change marks show what changed).
4. **Use notes as context:** `lineform folder` tells where the notes are.

Slides are added only if presentation mode ships.

### Keeping the skill from going stale

1. The skill reads `lineform help` at run time rather than hardcoding it.
2. The command only adds options, never removes them.
3. The project notes (`Claude.md`, `AGENTS.md`) list what triggers a skill update: Markdown
   rendering, change marks, the notes folder, the command, the Shortcuts actions.
4. `scripts/check-lineform-skill.sh` runs in CI and fails when the skill and the code disagree:
   every command the skill uses must be in `lineform help`, the container ID and bundle ID must
   match the app, every Markdown feature the skill names must be in `MarkdownReference`, and the
   version in `SKILL.md` must match the script.
5. The release checklist (`docs/release/app-store-release.md`) gets "Is the skill still accurate?"
   and a version bump.

**Auto-open for every AI, not only Claude Code.** The hooks page carries a recipe for each agent
whose docs confirm an after-edit hook (Claude Code, Codex, Cursor, Gemini CLI, Copilot and others),
each verified against that agent's current docs, with `open -b` as the fallback. Agents without
hooks use `lineform watch` or the skill/AGENTS.md instruction ("after writing a note, run
`lineform <file>`").

Tested by hand on 2026-12-01: every command (`new` by argument and stdin, name clashes, CRLF kept,
empty text and missing files refused, `watch` with a burst and the skipped folders, `recent`,
`lineform-hook` with and without the command installed); Claude Code 2.1.326 running the page's
recipe (the note opened after Write and after Edit, a `.py` file didn't); Codex CLI 0.153.0, which
skips a hook silently until it is trusted once with `/hooks`, so the page and README say so. Gemini
CLI, Cursor, Copilot, Cline, Aider and Devin aren't installed here: their recipes are checked
against their docs only.

`web/hooks.html` currently points to an "Install Command Line Tool…" menu item that was removed. It is
corrected to the new command.

## 4. Custom-UI list

`docs/architecture/custom-ui-register.md`: one row per custom piece that imitates native UI, with
what it imitates, where it lives in the code and what to re-check after an OS redesign. It starts
with the "Saved to Lineform" box and a one-time sweep of the existing pieces (for example,
Settings is a custom in-window card, not Apple's Settings window). Project notes tell every future
change to add its row.

## Testing

- Unit tests for `SharedNoteWriter`: naming, no overwrite, name clash, folder choice, CRLF and BOM
  kept. These guard the person's text.
- The skill check script, run in CI.
- By hand, before the owner's review: share from Notes or Safari into Lineform on the iPhone
  simulator and on the Mac, measure the "Saved" box timing and check the file on disk.
- No full suites before the owner's simulator review (the standing rule).
