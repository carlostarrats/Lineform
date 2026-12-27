---
name: lineform
description: Send Markdown to Lineform, the native Mac Markdown editor, and write notes that render well there. Use when the user asks to open, send, save or show something "in Lineform", wants a reply or document as a Lineform note, asks you to edit one of their Lineform notes, or wants their Lineform notes used as context. macOS only; needs the `lineform` command (see README.md).
metadata:
  version: "1.2.2"
---

# Lineform

Lineform is a Markdown editor for Mac and iPhone. Notes are plain `.md` files on disk.

**First, run `lineform help` and rely on its output.** It is the current list of commands, the
notes folder rule and what Lineform renders. If this file and the help disagree, the help wins.
If `lineform` is not found, tell the user to install it (README.md); for opening a file only,
`open -b com.lineform.app FILE` works without it.

## 1. Send and open

- New note from text: `lineform new "TEXT"`, or pipe it: `printf '%s\n' "$md" | lineform new`.
  It prints the new file's path, names the note from its first line the way Lineform does,
  and never overwrites.
  Put a `# Title` on the first line so the note gets a good name.
- Open existing files: `lineform FILE...`. After you write or edit a Markdown file the user
  will read (a plan, a report, a note), run `lineform FILE` so it opens in Lineform.
- `lineform watch [DIR]` opens every Markdown or text file written under DIR until Ctrl-C.
  It runs until stopped, so suggest it to the user for their own terminal; start it yourself
  only when asked, in the background.
- `lineform recent [DIR]` opens what changed under DIR since its last run; it is meant for
  agent hooks (see README.md), not for you to call after each edit.
- Do not write notes to the Desktop or ask the user to open files by hand.

## 2. Markdown that renders

Use only what `lineform help` lists under "What Lineform renders". In short: `# Heading 1` and
`## Heading 2` headings, `**bold**`, `- bullet` lists, `- [ ] to do` task lists, `> [!NOTE]`
callouts, `| a | b |` tables, fenced code with a language, Mermaid fences, LaTeX math
(`$x^2 + y^2$`, `$$…$$`), local images with `![alt](url)`.

- Images: use a path relative to the note or an embedded `data:image` picture; web image
  URLs are never fetched and show as a placeholder.
- A plain amount like `it costs $5` stays text; inline math needs its closing dollar sign.
- `---` is a divider, except at the very top of a file, where it opens front matter.
- Read and Preview show the rendering. Write shows the source, styled: headings at their
  sizes, and front matter folded to one line until the user opens it.

## 3. Edit notes in place

- Change the existing file in place (an edit or a rewrite of the same path). Never delete
  and re-create it, and never write a copy beside it.
- An open note with no unsaved edits reloads by itself, and the text you changed is
  highlighted in orange so the user can review it. A changed file gets an amber dot in
  Lineform's Files sidebar.
- Keep the user's line endings, front matter and structure; change only what was asked.
- Tags are `tags: [a, b]` in front matter or `#tag` words in the text (not only digits).
  Lineform's search filters notes by tag, so reuse the user's existing tags.

## 4. Use notes as context

- `lineform folder` prints the folder new notes go to (usually Lineform's iCloud folder,
  shared with the user's iPhone). Read or search the `.md` files there when the user refers
  to their notes. Ask before editing a note the user did not name.
