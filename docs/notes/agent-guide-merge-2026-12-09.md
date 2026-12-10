# Agent guide merge, 2026-12-09

Until 2026-12-09 the repo had two drifted copies of the agent guide: `AGENTS.md` and `Claude.md`
(both tracked; `Claude.md` is what Claude Code loads as `CLAUDE.md` on the case-insensitive
macOS file system). They were merged: `Claude.md` is now only `@AGENTS.md`, `AGENTS.md` keeps
short rules, and the long text moved to:

- `docs/architecture/invariants.md`: the full load-bearing invariants.
- `docs/architecture/product-and-features.md`: product context, feature list, doc table,
  directory map, iCloud storage note, PR / marketing reference.
- `docs/architecture/shared-package.md`: the LineformCore section.
- `docs/architecture/iphone-app.md` § At a glance: the iPhone app section.

Most differences were one copy adding to the other; the merged text keeps the fuller version.
The cases below were real disagreements. Each was settled by checking the code on
`docs/trim-agent-instructions` (2026-12-09) and the dated notes in the text. The wording that
lost is kept here verbatim.

## Settled in favour of `Claude.md`

1. Heading names. `Claude.md` (dated 2026-12-02, commit 0d77106 "Name heading levels Heading 1–6
   on both apps") wins; `AppCommands.swift` uses "Heading 1". Old `AGENTS.md` wording:

- Heading levels: ⌘1–⌘6 set the level of the lines a selection touches, ⌘0 returns them to body text, and pressing a line's current level clears it. Title (⌘1) and Section (⌘2) stay on the Format menu; Heading 3–6 and Body are in Format ▸ Heading. List items, blockquotes, code, and front matter are skipped, not converted.

2. Workspace watcher. The code has `setURL(_:for:)` and `retargetWorkspaceWatcher(_:)` per
   Workspace Folder. Old `AGENTS.md` wording:

- EVERY write to `workspaceURL` must call `retargetWorkspaceWatcher()`. `DirectoryEventMonitor` binds FSEvents to a path string with no `kFSEventStreamCreateFlagWatchRoot`, so a stream on a moved or renamed folder is silently dead — `setWorkspaceURL` retargeted and the bookmark-re-resolution branch did not, so renaming the workspace in Finder killed live refresh for the session while the tree still looked correct.

3. Remote and `data:` images. Embedded `data:image` pictures are now decoded on the device
   (`EmbeddedImageFoldIndex` exists). Old `AGENTS.md` wording:

- Remote `http(s)`/`data:` image URLs are NEVER fetched — always a placeholder. The app's network-free invariant is a product promise, not an optimization.

- HTML export is ONE-TO-ONE with the source: image paths, link URLs, and remote URLs are emitted exactly as written — never resolved, rewritten, or inlined. Only generated math/mermaid images embed. Special cases accumulating here mean a non-one-to-one default crept back in.

4. iPhone first run: "centred" became "a little above centre" (`FirstRunLayout.welcomeLiftFraction`
   exists). Old `AGENTS.md` wording:

  shows the Mac's `FirstLaunchIntro/` wordmark writing itself, centred (referenced, not copied; file
  URLs only, no network), then Get Started; that shrinks the wordmark to the top and brings in the
  four points and Start Writing (`FirstRunCopy`, the one place the copy lives). Nothing advances by
  itself. iPhone-only page changes go in through `FirstRunLineView.pageAdjustmentScript` and

5. iPhone History card. `offersReplacementField` exists. Old `AGENTS.md` wording:

  and `HistoryCard` at the bottom (levels, versions, Delete, "Type a replacement", Done). The store is

6. iPhone word menu wash and motion. `ChromeWash` and `MenuSlideOver` exist. Old `AGENTS.md` wording:

  sheet) on the Mac Settings wash (`WordMenuPalette`: white → #F1F1F1, or #2A2A2A → #1C1C1C for
  every dark theme; never on the document screen): Files, Outline, Markdown Basics, Themes,
  Lineform. Navigation is INSTANT (no motion); the corner button is ✕ on the words and ← in a page.

7. iPhone Check Document Now location. Old `AGENTS.md` wording:

  editor. Check Document Now (Settings) is the only whole-document spelling pass, and is never
  scheduled. Settings are per device under the Mac's `Lineform.settings.*` keys (`AppSettings`);

8. iPhone selection row and AI. `AISplit` and `FormatSheetController` exist. Old `AGENTS.md` wording:

- **Selection row, comment field and AI.** A settled selection raises `SelectionRow` above the
  keyboard or home indicator (`SelectionController`, 0.35 s): Ask AI (connected only), Heading,
  Bold, Italic, Strikethrough, Code, List, Link, Blockquote, Replace With… (History's, where it
  can keep the selection) and Another Word. It
  the comment field (note, Action menu, Send; nothing is sent while marked text is composing).
  editor refuses every edit path while `isAIReviewActive`; cards sit above the keyboard. Each

9. Smaller wording that `Claude.md` extended (kept here so nothing is lost):

- Local-first privacy: there is no account system, no analytics by default, and no document upload.
- Opening Lineform with no document creates a normal untitled editor window. File ▸ Open replaces only a pristine untitled tab; otherwise it adds the selected file as a tab in the current window.
- Read/Preview rendering of Mermaid diagrams, LaTeX math, GFM tables, task checkboxes, GitHub-style callouts, code-language syntax highlighting with a copy button, and local (never remote) inline images.
- Save As retargets the Markdown file; File ▸ Export As writes a copy as HTML, PDF, Styled PDF, or Rich Text (.rtf), plus Print (⌘P). Exported HTML is one-to-one with the source — image paths and link URLs are emitted exactly as written.
- History: per-passage versions (Paragraph · Sentence · Word) in a read-only History mode. Stored in the app container, or for documents in the Lineform iCloud folder in the container's hidden `History/` folder, shared with the user's other devices; never in the file; 30-day cleanup; Settings ▸ Clear Version History removes everything.
- Apple Books-style reader themes plus accessibility-oriented font and contrast options.

## Settled in favour of `AGENTS.md`

10. Window appearance on macOS 27. `Claude.md` said `ChromeView` re-asserts the themed appearance
    on every change, on every macOS. `AGENTS.md` limits that to macOS 14–26 and makes SwiftUI the
    only authority on macOS 27+; both guarding tests exist
    (`testMacOS27RepeatedThemeChangesNeverInstallAnAppKitAppearanceWriteBack`,
    `testThemeSwitchStressAcrossEditorSurfacesStaysResponsiveAndResourceBoundedOnMacOS27`).
    Old `Claude.md` wording:

- `WindowChromeReader.dismantleNSView` must NOT clear the window appearance, and `ChromeView` must re-assert the themed appearance on every `viewDidChangeEffectiveAppearance`.

11. `AGENTS.md` had rules `Claude.md` lacked, all kept: delayed SwiftUI write-backs matching the tab
    UUID, Save All timing, untitled-tab save panels, `dismissWindow` on the final tab, macOS 27
    Don't Save, the draft autosave URL, app-review engagement, duplicate Quick Look entries.

## Still open

- None from the iPhone section. The two items below were settled from the code on 2026-12-09.

## Superseded

12. iPhone selection row (settled from the code, 2026-12-09). `SelectionRow.swift` builds only the
    writing bar: a 52 pt Liquid Glass capsule (`.glassEffect(.regular, in: Capsule())`) with items
    spread by `Spacer`s, no scrolling. `rowGeneration` is still counted but no view reads it, so the
    "scrolled to its start" rule no longer does anything. Strikethrough, Code, Heading and Spelling
    moved to the Aa Format sheet. The bullet in `iphone-app.md` § At a glance now describes the
    writing bar only. Superseded wording (format row, 2026-11-24):

  The format row is the owner's format-row option 1 exactly (`format-row-options.html`, `.b1`): a
  full-width 50 pt bar on Liquid Glass docked on the keyboard as the editor's `inputAccessoryView`
  (`FormatBarAccessoryView`; never a floating capsule), every command its own light chip (36 pt,
  8 pt corners, 4 pt apart, 44 pt targets), shown scrolled to its start on a fresh show or a caret ↔
  selection switch (a command that only changes its buttons leaves it in place). [...] With a
  caret, Bold, Italic, Strikethrough and Code act on the word at the caret (else the Mac's paired
  markers, caret between), List, Blockquote and Heading on its line, Link, Image and Insert Table at
  the caret, [...] and Replace With… and Another Word are hidden.

13. iPhone Check Document Now (settled from the code, 2026-12-09). It is the Spelling button in the
    Aa Format sheet (`FormatPanel`, `SelectionRow.swift`; `SelectionController.perform(.checkSpelling)`
    calls `checkDocumentNow()`). No menu or Settings page calls it. Superseded wording:
    "Check Document Now (the format row's Check Spelling, no longer in Settings)".
