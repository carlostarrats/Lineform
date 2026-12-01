# Lineform skill and `lineform` command

Lets Claude Code, Codex and other agents send Markdown to [Lineform](https://lineform.app) on
your Mac, write notes that render well there, and edit them so you can review the changes.

The command is a small shell script you install yourself. It is not part of the Lineform app
(the App Store app can't install command-line tools); it writes ordinary files and opens them
with `open -b com.lineform.app`, the same as a double-click in Finder.

## Install the skill

```sh
npx skills add carlostarrats/Lineform
```

Or copy this `lineform` folder into `~/.claude/skills/` (or your agent's skills folder).

## Install the command

```sh
mkdir -p ~/.local/bin && curl -fsSL https://raw.githubusercontent.com/carlostarrats/Lineform/main/skills/lineform/bin/lineform -o ~/.local/bin/lineform && chmod +x ~/.local/bin/lineform
```

Make sure `~/.local/bin` is on your `PATH`, then run `lineform help`.

Only want to open files, never create notes? A shell function in `~/.zshrc` is enough:

```sh
lineform() { open -b com.lineform.app "$@"; }
```

## Use

| Command | What it does |
|---|---|
| `lineform FILE...` | Opens each file in Lineform. |
| `lineform new [TEXT]` | Saves TEXT (or stdin) as a new note, named from its first line exactly as Lineform names notes, never overwriting, then opens it. |
| `lineform folder` | Prints the notes folder: `$LINEFORM_FOLDER` if set, else Lineform's iCloud folder if it exists, else `~/Documents/Lineform`. |
| `lineform watch [DIR]` | Until Ctrl-C, opens every `.md`, `.markdown` or `.txt` file created or changed under DIR (default: the current folder), once per burst of writes. Works with any AI agent; skips hidden folders, `.git`, `node_modules`, `.build` and `DerivedData`. Uses `fswatch` when installed, otherwise checks once a second. |
| `lineform recent [DIR] [--since-stamp FILE]` | Opens every `.md`, `.markdown` or `.txt` file under DIR changed since the last `recent` for DIR (first time: the last 10 seconds), each once, and prints nothing. For agent hooks that don't say which file changed. The stamp is kept in DIR's `.git` folder, or in `$TMPDIR` keyed by DIR, or in FILE. |
| `lineform help` | Prints the commands and what Lineform renders. |
| `lineform version` | Prints the version. |

Commands are only ever added, never renamed or removed, so scripts that use this keep working.

`lineform new` names notes with a copy of Lineform's own naming rule (it uses `osascript`,
which ships with macOS), so a note it makes is named exactly like one made in Lineform.

## Any agent: open what it writes

- **Any agent, no setup:** run `lineform watch` in the project folder while the agent works.
- **Hooks:** recipes for agents that can run a command after a file edit are at
  [lineform.app/hooks.html](https://lineform.app/hooks.html). For OpenAI Codex, GitHub Copilot
  CLI and Devin, whose hooks don't say which file changed, install `lineform-hook` too (it
  runs `lineform recent` on the session's folder, or does the same with `open` when the
  command isn't installed). Codex runs a hook only after you trust it once: type `/hooks` in
  Codex and trust the Lineform hook.

```sh
mkdir -p ~/.local/bin && curl -fsSL https://raw.githubusercontent.com/carlostarrats/Lineform/main/skills/lineform/bin/lineform-hook -o ~/.local/bin/lineform-hook && chmod +x ~/.local/bin/lineform-hook
```
- **AGENTS.md:** agents that read `AGENTS.md` (Codex, Cursor, GitHub Copilot, Gemini CLI and
  others) follow a line there without any hook. Add this to your project's `AGENTS.md`:

```markdown
## Lineform
After writing or editing a Markdown note the user will read, run `lineform <file>` to open it
in Lineform (if `lineform` isn't installed: `open -b com.lineform.app <file>`). Edit notes in
place, never delete and re-create them, so Lineform's live reload and change marks show the edit.
```
