# Product, features and repo map

Moved from `AGENTS.md` on 2026-12-09: the product context, the feature list, the
architecture-doc table, the directory map, the iCloud storage note and the PR / marketing
reference. `AGENTS.md` keeps the rules from these sections in short form.

## Product Context

Lineform is a free native macOS Markdown editor for calm writing, real local files, and readable long-form text. V1.0 is the first public version of the app. The app should feel quiet, native, file-based, and trustworthy. It is not a web editor, not a note-taking database, and not a cloud writing service.

Public-facing links:

- Product website: `https://lineform.app`
- GitHub repo: `https://github.com/carlostarrats/Lineform`
- Distribution: the **Mac App Store, and nothing else**. The app has no self-updater, alternate
  package, command-line helper, or helper installer. Do not add a second distribution path.
  (The optional `lineform` script in `skills/lineform` is installed by the person, outside the
  app; it writes plain files and opens them with `open -b com.lineform.app`.) Runbook: `docs/release/app-store-release.md`.

Core product principles:

- Real files: documents are plain UTF-8 Markdown or text files that remain portable across Finder, iCloud Drive, Git, and other editors.
- Native autosave: existing files use macOS document autosave and are written to their real `.md`, `.markdown`, or `.txt` file as the user writes. Untitled documents still need a user-chosen save location before they can become real files.
- Local-first privacy: there is no account system, no analytics by default, and no document upload. The one exception is the writer's own choice: for an AI action, the passage they select, or the whole document when they choose Ask AI for it, goes straight from their Mac or iPhone to the AI provider THEY connected — never to Lineform's developer. The file name is never sent.
- Native macOS behavior: prefer SwiftUI, AppKit, TextKit, document-based app patterns, system controls, and platform conventions.
- Calm writing: UI should reduce noise and support long drafting/review sessions.

## Main Features

- Document-based macOS app for Markdown and plain text files.
- Native macOS autosave for existing files, with Save/Save As still available and untitled files prompting for a destination when needed.
- Opening Lineform with no document creates a normal untitled editor window, and launching never reopens the previous session's documents (windows are non-restorable). File ▸ Open replaces only a pristine untitled tab; otherwise it adds the selected file as a tab in the current window.
- After a person has used a Markdown document, Lineform can make itself the default app for `.md` and `.markdown` files through a one-time invitation or the durable Settings action.
- Files selected from the left Files sidebar switch the CURRENT TAB in place, Apple Notes-style — browsing a workspace does not accumulate tabs. ⌘-click, or the row's context menu, opens in a new tab or a new window instead. A tab holding unsaved work prompts (Save / Cancel / Don't Save) before it is replaced; in practice that is mostly untitled documents, since existing files are already autosaved by the document system — so do not describe the prompt as a guaranteed step before every navigation.
- Write mode for editing source Markdown, styled like Read since 2.0.1 (both apps): headings at Read's sizes with their `#` marks in marker ink, empty lines at half height (Block Spacing moves them), and front matter folded to one gray line until the caret enters it. Text, file and undo are never changed by the styling (`docs/architecture/iphone-app.md` § Styled Write, `editor-behavior.md` § Styled Write).
- Read mode for rendered, calmer reading.
- Split/Preview mode for side-by-side writing and preview.
- Markdown outline navigation from document headings.
- Markdown formatting commands for common writing actions.
- Heading levels: ⌘1–⌘6 set the level of the lines a selection touches, ⌘0 returns them to body text, and pressing a line's current level clears it. They are named Heading 1–6 on both apps (Title and Section retired 2026-12-02), all in Format ▸ Heading with Body. List items, blockquotes, code, and front matter are skipped, not converted.
- List continuation on Return for bullets, numbered items, task checkboxes, and blockquotes; Return on an empty marker ends the construct.
- Table authoring: Insert Table (⌃⌘T) drops a 3×2 skeleton, Add Row / Add Column (Format menu, no shortcut) add an empty row below or column right of the caret's, Tidy Table (⌃⌘R, formerly Reformat Table) aligns the pipes of the table under the caret, and Tab/Shift-Tab move between cells inside a table only. Reformat declines on escaped pipes and backticks, and is a silent no-op when the table is already aligned.
- Live spell checking as you type, suppressed inside fenced code, front matter, math, inline code, and link/image destinations; autocorrect is off, grammar checking is unused, and right-click offers one ranked suggestion plus Learn/Ignore.
- Multi-document tabs, Find & Replace, cross-file search, and ⌘K quick open.
- Tags in search (2.0.1, both apps): a note's tags come from front matter `tags:` and inline `#tag` words. On Mac, typing `#` in All Files search offers tags as tokens; on iPhone, Files search shows the most used tags as chips. No tag editing or tag pages (`docs/architecture/search.md`).
- Read/Preview rendering of Mermaid diagrams, LaTeX math (`$…$`/`$$…$$` and the AI-tool `\(…\)`/`\[…\]` spellings), GFM tables, task checkboxes, GitHub-style callouts, code-language syntax highlighting with a copy button, and local (never remote) inline images, including pictures embedded in the note as base64 (`![][image1]` + `[image1]: data:image/png;base64,…`, as Codex and Google Docs export them).
- Save As retargets the Markdown file; File ▸ Export As writes a copy as HTML, PDF, Styled PDF, or Rich Text (.rtf), plus Print (⌘P). Exported HTML is one-to-one with the source: image paths, link URLs, and remote image URLs are emitted exactly as written. Pictures embedded in the note render wherever a format can draw them (owner, 2026-11-30).
- Read-aloud of the rendered text (Edit ▸ Speech), skipping code, math, and diagrams.
- Slides: View ▸ Present (⌥⌘P) shows the note full screen, one `---` section per slide (`MarkdownSlides.split` is the one definition; only `-` rules, never inside code, math or front matter); offered only with two or more slides. Read-only: presenting never changes the note.
- Change marks: text an agent, another app or another device changed while the file was open is drawn orange (cleared by editing it or closing the tab); a file changed since you last opened it gets an amber dot in the Files sidebar; words accepted from an AI suggestion are in lighter ink; the AI review underlines insertions in purple. Your own edits are never marked (save fingerprints, synced through your iCloud key-value store). Markdown Basics ends with "What the marks mean".
- History: right-click a selection ▸ Add to History keeps per-passage versions (Paragraph · Sentence · Word); the sidebar's History tab (shown only when the document has history) or View ▸ History (⌘Y) enters a read-only History mode that steps them. Stored in the app container, or for documents in the Lineform iCloud folder in the container's hidden `History/` folder, shared with the user's other devices; never in the file; 30-day cleanup; Settings ▸ Clear Version History removes every kept version (never a document).
- Bring your own AI: Lineform ▸ Connect Your AI… connects Claude, ChatGPT, Google or an OpenAI-compatible server with the user's key (Keychain); a model per provider from a curated list, cheapest first and the cheapest by default, shown by name ("Claude Sonnet 5.5"; stored as the model ID); the Connect button says "Connect" with what is sent and to whom in small text under it; the AI drawer (right side, in Reading Experience's inspector slot; Edit ▸ Ask AI…, the toolbar's AI icon, the selection toolbar's Ask) holds a session-only conversation: quick actions, typed instructions whose curated words (`AIPromptLexicon`) get a dotted underline and an options card, plain answers to questions, Accept / Reject / Try Again with versions, and blanks. Right-click Rewrite / Proofread / Find still work and open the drawer. Each suggestion is reviewed as a read-only overlay in the editor. Write mode only; absent (not disabled) when nothing is connected.
- Selection toolbar: selecting text in the editor floats one-click formatting (Heading ▾, Bold, Italic, Strikethrough, Code, List ▾, Link) over it; while an AI is connected its Ask opens the AI drawer. Right-click and the Format menu are unchanged.
- ⌘E toggles Write ↔ Read; Split stays on the toolbar and View menu.
- Reading profiles for type size, line height, block spacing, margins, column width, caret width, focus, ruler, and themes.
- Automatic Dark Mode (Settings, default on): while the Mac is in Dark Mode every preset draws with Quiet's page and ink but keeps its own font and layout. Display only — export and print keep the chosen theme.
- Apple Books-style reader themes plus accessibility-oriented font and contrast options. Each reading preset keeps its own edits; Reset to Default resets only the current preset.
- Native Writing Tools protection around Markdown regions such as fenced code and front matter.
- In-app announcements: a once-a-day read of a small static JSON file on the marketing site surfaces at most one dismissible card in the editor. No account, no identifier, no server. The Settings toggle (default on) gates the network request itself, not just the display.
- What's New and the review ask (spec `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`): a card once per big release for existing users (`WhatsNewRelease.current`; Debug `LINEFORM_SHOW_WHATS_NEW=1`) that says what is new and NEVER asks for a rating (owner, 2026-12-01). The stars are only ever Apple's own sheet (`AppStore.requestReview`), with the App Store write-review page as the fallback: `AutomaticReviewCadence` asks after 3 sessions over 3 days, then each version or every 30 days, at least 7 days apart; `ReviewAskPolicy` stops everything once Rate is tapped. Asks never come back to back (`PromptSpacing`): What's New and announcements wait a day after any other ask, the review sheet a week. Help menu (Mac) and About (iPhone) carry Rate, Send Feedback, Share and the other app.
- Lineform ▸ Check for Updates… (under About): on the writer's choice only, one App Store lookup for the current version, then one alert that can open the App Store page; never installs anything.
- Local release/help resources bundled in the app.
- SF Symbol icons on every main-menu row, matching Apple's iconed menus on macOS 26.
- Localized interface: Spanish, French, German, Japanese, and Simplified Chinese — app chrome only, including the sidebar's Markdown Basics prose; text that renders document content stays in the document's language. Read-aloud picks its voice from the document's detected language rather than the interface's.

Deep reference lives in `docs/architecture/` — verbatim, not summarized. **Read the file for an area
before changing anything in it**; each one records decisions that were paid for in regressions.

| Area | File |
|---|---|
| Multi-document tabs, window/nav chrome, background-tab safety | `docs/architecture/tabs-and-windows.md` |
| Files sidebar: scanning, watching, virtualization, file ops, visuals | `docs/architecture/files-sidebar.md` |
| Read/Preview rendering: blocks, mermaid, math, code, callouts, images | `docs/architecture/rendering.md` |
| Save As, Export As, HTML/PDF/RTF export, print, typography presets | `docs/architecture/export-and-print.md` |
| Find & Replace, cross-file search, ⌘K quick open | `docs/architecture/search.md` |
| Live reload, scoped highlighting, save-state, view modes, speech | `docs/architecture/editor-behavior.md` |
| Settings, App Intents, Quick Look, app identity, distribution | `docs/architecture/app-integration.md` |

## Architecture Map

Important directories:

- `Lineform/App`: app entry point, menu commands, notifications, and update-check wiring.
- `Lineform/Documents`: document model, UTF-8 Markdown/text file read/write, save status.
- `Lineform/Editor`: editing container, TextKit bridge, syntax highlighting, formatting commands, writing tools protections.
- `Lineform/Preview`: Markdown preview rendering and preview view bridge.
- `Lineform/Outline`: Markdown heading parser and outline sidebar UI.
- `Lineform/ReadingExperience`: reading profiles, presets, themes, fonts, and reading experience controls.
- `Lineform/Resources`: bundled privacy/help/release/accessibility docs.
- `Packages/LineformCore`: the shared Mac and iPhone package; AppKit and UIKit only behind its platform seam (see Shared package below).
- `LineformTests`: XCTest coverage for app behavior, editor behavior, reading experience, and Markdown handling.
- `docs`: deeper project docs, including implementation specs and plans.

Prefer existing module boundaries. Do not move responsibilities across directories unless the change clearly improves maintainability and is directly needed.

`docs/architecture/` mirrors these areas in prose. It is the long-form half of this file: the same
load-bearing detail, moved out so this one stays scannable and cheap to load every session. When you
touch an area, read its file first and update it in the same change — that is where new decisions,
rejected alternatives, and "do not retry this" notes belong. Keep only rules that apply *always* in
this file.

## iCloud Storage

The Files sidebar's iCloud root is an app-owned iCloud Drive container (`NSUbiquitousContainers`,
public document scope), owned by `OutlineFileBrowserStore`. Two rules are load-bearing and listed
above; the rest — Debug/Release entitlement split, dimmed-vs-hidden root states, `ensureDownloaded`
materialization, purge protection — is in `docs/architecture/files-sidebar.md`.

App-owned containers are still subject to iCloud purge when macOS believes the app was uninstalled.
The durable protections are operational, not code: ship updates through the App Store, which
replaces the app in place (never instruct users to delete the old app and drag a new one), and do
not run-then-delete locally built Release/Export copies of `com.lineform.app` while signed into the
production iCloud account. TestFlight builds count as locally installed copies for this purpose.

## PR / Marketing / Positioning Reference

For any PR, marketing, positioning, audience, or public-copy question ("how do I describe Lineform," "who is it for," "what's the one-liner," "is this claim safe to publish"), consult `POSITIONING_AND_MARKETING.md` at the repo root. It holds the verified positioning, target audience, plain-language feature list, differentiation vs. competitors, honesty constraints, launch-surface copy (Show HN / X / App Store / website), and a fact sheet (version, platform, license, privacy).

- It is a **local, untracked** working doc (in `.gitignore`) — it does not get committed or auto-updated by release tooling, so treat its facts as a dated snapshot. Its verification stamp names the app version it was checked against; if a question turns on a specific capability and the build has moved on, re-verify against the current code before making any public claim. Never publish a capability the shipped build can't demonstrate.
- Load-bearing rules from that doc: say "free" and "source-available" (never "open source" — PolyForm Shield 1.0.0); "No AI built in. Connect your own if you want it." (never "No AI inside" — bring-your-own AI shipped); only Atkinson Hyperlegible Next + OpenDyslexic are bundled fonts; and distribution is Mac App Store-only.
