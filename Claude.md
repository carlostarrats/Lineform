# Lineform Agent Guide

This file is for AI coding agents working in the Lineform repo. Read it before making changes. It explains what the app is, what quality means here, and how to verify work.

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
- Write mode for editing source Markdown.
- Read mode for rendered, calmer reading.
- Split/Preview mode for side-by-side writing and preview.
- Markdown outline navigation from document headings.
- Markdown formatting commands for common writing actions.
- Heading levels: ⌘1–⌘6 set the level of the lines a selection touches, ⌘0 returns them to body text, and pressing a line's current level clears it. They are named Heading 1–6 on both apps (Title and Section retired 2026-12-02), all in Format ▸ Heading with Body. List items, blockquotes, code, and front matter are skipped, not converted.
- List continuation on Return for bullets, numbered items, task checkboxes, and blockquotes; Return on an empty marker ends the construct.
- Table authoring: Insert Table (⌃⌘T) drops a 3×2 skeleton, Add Row / Add Column (Format menu, no shortcut) add an empty row below or column right of the caret's, Tidy Table (⌃⌘R, formerly Reformat Table) aligns the pipes of the table under the caret, and Tab/Shift-Tab move between cells inside a table only. Reformat declines on escaped pipes and backticks, and is a silent no-op when the table is already aligned.
- Live spell checking as you type, suppressed inside fenced code, front matter, math, inline code, and link/image destinations; autocorrect is off, grammar checking is unused, and right-click offers one ranked suggestion plus Learn/Ignore.
- Multi-document tabs, Find & Replace, cross-file search, and ⌘K quick open.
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

## Load-Bearing Invariants

Break one of these and something regresses that tests may not catch. Each was a real defect; the
file named after it carries the full story and the reasoning.

**Windows, tabs, and chrome** (`tabs-and-windows.md`)
- The tab bar lives INSIDE `editorShell`, in the VStack the reading inspector attaches to. Moving it above breaks the drawer's geometry and the toolbar tint.
- Never lay out a full-width bar at the top of window content — the translucent toolbar samples whatever is beneath it, so any such bar visibly recolors the navigation. Float chrome as an overlay card instead.
- `WindowChromeReader.dismantleNSView` must NOT clear the window appearance, and `ChromeView` must re-assert the themed appearance on every `viewDidChangeEffectiveAppearance`.
- The sidebar toggle is OWNED (`SidebarToggleReplacement`), never `NavigationSplitView`'s automatic one: that item resolves its ink at WINDOW CREATION and never re-resolves, so a window born dark keeps a white glyph on light themes (and the mirror). It is NOT `window.appearance` drift — every appearance layer reads correct while the glyph is wrong. Its flexible space (trailing edge), the tracking separator (stays pinned while the sidebar resizes), and sending AppKit's `toggleSidebar:` (the sidebar ANIMATES) are all load-bearing.
- `activateSelectedTab` must reconcile a CLEAN incoming tab with disk. Without it, switching to a background tab whose file changed externally shows a stale snapshot and the next keystroke autosaves over the external rewrite (silent data loss).
- Closing a BACKGROUND tab must not re-run `activateSelectedTab` (guard on `wasSelected`) — it would wipe the still-active tab's search state and undo stack.
- `EditorTabStore.locate` feeds a handoff that CLOSES the incoming window, so a stale record shows the user the wrong file. A closing window must call `retireIfOwned` (SwiftUI keeps closed scenes' stores alive, so the weak registry does not drop them), and a Finder move of the active file must retarget its tab through `onExternalMove`.
- `FileIdentity` is the single definition of "already open", shared by tab dedupe, `EditorTabStore.locate`, and the Save As guard. If they disagree, a file slips past dedupe and is then refused at save.
- "Does this tab hold unsaved work" is `DocumentTab.hasUnsavedWork` and nothing else — the tab-bar dot included. `DocumentSaveStatus.isDirty` alone omits the `fileURL == nil && !text.isEmpty` branch, so an untitled tab with typed content and a tab whose file was trashed from the sidebar (which nils its `fileURL`) drew NO dot while holding the only copy of their content.
- The Save-All-before-close chain must write each saved tab's new `fileURL` back to the store BEFORE activating the next tab, which clobbers `backingDocument.fileURL`. Without it a tab that was untitled at save time stays `fileURL == nil`: the close alert re-prompts, a second save panel writes a duplicate copy, and the tab is detached from its file for the rest of the session.
- File ▸ Open must keep the system menu item and native `NSDocumentController.beginOpenPanel`, then route authorized URLs through `openSidebarFile`; sending ⌘O through `DocumentGroup` creates a transient second window instead of a tab-native open.
- Closing the final tab must leave it in `EditorTabStore`, call `WindowCloseController.prepareForTabApprovedClose`, and dismiss the `DocumentGroup` scene. Removing the tab first destroys state needed by the native close and can leave an empty window that ignores ⌘W.
- Never set `NSApp.appearance`. Automatic Dark Mode reads the SYSTEM appearance from `NSApp.effectiveAppearance` (`SystemAppearanceMonitor`); windows are forced to their theme, so only the app-level value still reports the Mac's Light/Dark setting.
- The toolbar material is hidden with an explicit `Visibility.hidden` — the bare `.hidden` is ambiguous against `ShapeStyle` and TIMES OUT type-checking (build-blocking, not cosmetic).

**Editor motion** (`editor-behavior.md`)
- A NESTED layout-preservation pass must never schedule deferred restores or clear the outer anchor. Doing so reintroduces the live-drag text jump that only reproduces under a real HID drag — every automated test stayed green while users saw it.
- The cross-mode scroll restore must re-assert its target across several runloop ticks and bypass the clip view's transition lock. A single set is silently clobbered by the fresh view's own restore.

**Files sidebar and iCloud** (`files-sidebar.md`)
- Keep the file tree FLAT and LAZY (`visibleFileRows` + `LazyVStack`). Recursive `VStack`/`ForEach` froze large workspaces — the scan was never the bottleneck, view layout was.
- Every sidebar sub-view takes `usesDarkChrome` THREADED from the theme. Reading `@Environment(\.colorScheme)` in a nested control renders invisible text after a tab/inspector transition. A dynamic `NSColor` (the selection grey and its blue label) is the same rule for AppKit: resolve it inside `performAsCurrentDrawingAppearance` for that appearance, or it silently follows the SYSTEM light/dark instead of the theme.
- `directoryRescanDebounceInterval` MUST exceed `DirectoryEventMonitor.coalescingLatency`, or autosave churn hitches typing.
- EVERY write to a workspace's url (one per Workspace Folder) goes through `setURL(_:for:)`, which calls `retargetWorkspaceWatcher(_:)` for THAT workspace. `DirectoryEventMonitor` binds FSEvents to a path string with no `kFSEventStreamCreateFlagWatchRoot`, so a stream on a moved or renamed folder is silently dead — `setWorkspaceURL` retargeted and the bookmark-re-resolution branch did not, so renaming the workspace in Finder killed live refresh for the session while the tree still looked correct. Each workspace's scope is HELD (like the single one was), and a removed workspace's scope is released only when no tab in that window holds a file under it.
- The expensive iCloud scan runs ONLY when the Files tab appears — never at launch or view construction. Preserve this laziness.
- Never add an iCloud entitlement to Debug: it cannot be satisfied under ad-hoc signing and the test host stops launching (CI red).
- `@Published` didSet observers DO fire for assignments in `OutlineFileBrowserStore.init`, so persisted prefs must load via `Published(initialValue:)` backing storage — a plain assignment runs the init-forbidden iCloud scan.
- Sidebar rename/trash are deliberately UNCOORDINATED. A main-thread `NSFileCoordinator` write against the open document's own presenters can deadlock, and a presenter-observed trash makes `NSDocument` follow the file into the Trash where autosave resurrects it.
- The workspace chooser stays a native, asynchronous `NSOpenPanel` sheet attached to the key Lineform document window, with Lineform-specific title/message copy. Do not return to detached `runModal()` presentation or perform a scan before the user accepts a folder.

**Privacy** (`rendering.md`, `app-integration.md`)
- Remote `http(s)` image URLs are NEVER fetched — always a placeholder. The app's network-free invariant is a product promise, not an optimization. A `data:image` picture embedded in the note is decoded ON THE DEVICE (ImageIO, or the system image decoder for SVG — never a web view), capped at 20 MB / 100 megapixels, and never fetched (`rendering.md` § Embedded pictures).
- The AI request is the network path the writer opts into — see **AI actions** above. It is never a reason to fetch anything else (images stay placeholders; the reply is plain text, never rendered as Markdown or HTML).
- Spell checking routes through the system `NSSpellChecker` and nothing else — no bundled dictionary, no third-party service, no network-backed suggestions.
- The announcements setting gates the REQUEST, not the display: `AnnouncementStore.checkIfNeeded(isEnabled:)` must return before the fetcher is touched, so "off" means no outbound call at all. The feed is remote input and is treated as hostile — single-scheme (`https`) allowlist for links, control characters and over-length strings REJECTED rather than stripped, byte ceiling enforced as bytes arrive (never from `expectedContentLength`), and title/body rendered as plain `Text`, never Markdown or HTML. Dismissed ids are never pruned against the live feed, or an announcement the user dismissed eventually comes back. `AnnouncementFetching.fetch` must keep nil (the check LEARNED NOTHING) distinct from [] (read fine, publisher shows nothing): nil leaves the cache and the screen alone, [] retracts. Collapsing them lets one offline launch or one malformed deploy pull a live announcement off every screen. The throttle gates the NETWORK CALL only — `visible` is restored from the cached feed in `init`, or an undismissed card vanishes for a day after relaunch — and `AnnouncementFeed.encode`/`decode` are one wire format written twice, so they must round-trip (asserted at maximum feed size).
- Check for Updates runs ONLY when the writer chooses it — never wired into `applicationDidFinishLaunching` or a timer — and looks up the FIXED Release bundle id `com.lineform.app`, never `Bundle.main.bundleIdentifier` (Debug is `.debug`, with no listing). A lookup that learned nothing is "couldn't check", never "up to date", and only a strictly newer store version is offered. See `app-integration.md` ▸ Check for Updates.

**Accessibility** (`app-integration.md`)
- Every reader ink goes through `Theme.readableInk` (AA against the page). The two that did not were the two that were never theme-derived: link/image text used the system `NSColor.linkColor` (3.70:1 on Quiet) and the diagram/math fallback caption used a flat 0.6 alpha (below AA on four of five themes, at a size SMALLER than body text). `Theme.contrastRatio` is the one definition, in production, so a test cannot assert a rule the app does not use.
- Any window that BLOCKS the app must be operable without a mouse. The first-launch intro was not: a `.borderless` `NSWindow` cannot become key (so no key event reaches it) and its hand-drawn button had no AX identity — first launch was a dead end for VoiceOver, keyboard-only, and Switch Control users.
- Never put SwiftUI accessibility modifiers on `MarkdownTextViewRepresentable`. The `NSTextView` under it already carries label/role/help, and a text area's AX VALUE is its text — overriding it with a search summary replaces what the user is reading. Announce transient status instead.
- An affordance drawn as geometry and activated by hit-testing exists for assistive tech only via `accessibilityCustomActions` (Read-mode copy/Reconnect/checkbox) or `.accessibilityActions` (sidebar rows). Adding one means adding its mirror.

**Editor** (`editor-behavior.md`)
- `MarkdownRangeAnalyzer` must stay strictly LINE-LOCAL. Visible-window-scoped highlighting is only correct because of it; a cross-line construct silently breaks scoping.
- Only real writes flash "Saved"/"Autosaved". Load and external reload call `markSaved`, never `recordWrite`.
- `LineformDocument.data(for:)` and `recordsSourceSave(for:)` MUST both derive from `writesSourceVerbatim(for:)`. Written separately they disagreed for a `.md` document left in `.plainText` by Convert to Plain Text: that write emitted the source verbatim yet recorded nothing, so the status bar stuck on amber, the dirty hash froze, and `lastSyncedText` stopped updating — which disables live reload AND the background-tab disk reconcile.
- Decode document bytes by VALIDATING with `String(data:encoding:.utf8)` and then decoding with `String(decoding:as:)`. The validating initializer also strips a leading U+FEFF on Darwin, so the BOM never reached `text`, could not be re-emitted, and the first write silently rewrote the head of every Notepad-authored file. The loader and `FileSystemDiskReader` must use the same pair.
- Stat for live reload through `FileManager.attributesOfItem`, NEVER `url.resourceValues(forKeys:)`. `URL` caches resource values per instance and the reload controller re-uses one `URL`, so the modification date froze and live reload fired at most once per file — every later external rewrite produced no reload while the editor kept showing, and autosaving, the stale snapshot.
- The spell-check path must never call `MarkdownWritingToolsProtection.ignoredRanges` or `MarkdownRangeAnalyzer.ranges(in:)` — both are whole-document (18 ms at 730 KB) and it runs as the user types. Use `MarkdownSpellCheckRegions`, guarded by `MarkdownSpellCheckPerformanceTests`; that test runs in Debug, which measures ~3.6× slower than the build that ships.
- `LineformAppNotification.activeWindowPayload` casts to `LineformTextView`, NEVER the general `NSTextView`. Its `selectedRange` is used to substring `document.text` (read aloud, Convert to Plain Text), and the wide cast also matched a search field's FIELD EDITOR and the Split preview pane — whose ranges are in rendered coordinates, the thing the `.read` guard exists to prevent but could not catch for `.split`.
- `speechController.stop()` belongs in `resetTransientDocumentState()`, the choke point every document swap goes through. Wired only to `willCloseNotification`, read-aloud kept reading the PREVIOUS document after a tab switch or sidebar selection, with Pause/Stop acting on a document no longer on screen.
- Never infer cancel-vs-finish from which `AVSpeechSynthesizer` delegate method fires. A stopped utterance reports `didFinish`, not `didCancel` — `SystemSpeechSynthesizer` filters by utterance identity. `FakeSynthesizer` must model the SHIPPING behaviour (stop delivers finish; pause is deferred to a word boundary) or it certifies the bug instead of catching it.
- Read-aloud must NEVER set `utterance.voice` when the detected document language agrees with `AVSpeechSynthesisVoice.currentLanguageCode()` — nil voice IS the user's Spoken Content selection, and `AVSpeechSynthesisVoice(language:)` picks an arbitrary region (`fr` → fr-CA with fr-FR installed, `en` → en-US), so overriding on agreement forced every en-GB/en-AU user onto Samantha. `SpeechVoiceResolver` owns that decision and prefers an installed region-matched voice by identifier; its zh script inference (region → Hans/Hant) is what keeps a Traditional document off a Simplified voice. iPhone exception (owner, 2026-11-24): there a nil voice is the compact default, so `SystemSpeechSynthesizer(prefersBestQualityVoice: true)` sets the best installed voice for the language (`SpeechVoiceResolver.bestQualityVoice`: system default if enhanced/premium, else premium > enhanced > standard, never a novelty voice); the Mac never sets that flag.
- SwiftUI builds NO Spelling and Grammar menu and this app replaces the Edit menu, so the submenu in `AppCommands` is the only off switch; `menu(for:)` likewise replaces AppKit's context menu, so spelling guesses/Learn/Ignore only exist because they are added there by hand. Deleting either strands the feature with no way to control it.
- Keyboard intercepts in the text view hook `insertNewline`/`insertTab`/`insertBacktab`/`doCommandBy`, NEVER `keyDown` — `keyDown` fires before input-method handling and swallows Return during IME composition. Per-keystroke edits must use the localized `replaceCharacters` path, never `applyWholeTextReplacement` (it rewrites the whole document), and must not force a synchronous re-highlight (`didChangeText` already schedules the debounced one).
- `MarkdownHeadingEditing` must NOT detect headings with `MarkdownHeadingParser.heading(in:)`. That parser requires a non-empty title, so it reports `nil` for `"## "` and the line is then treated as prose and given a second marker — the `# ## Section` stacking bug, which produces a line the outline sidebar cannot see. It must also never call `isInsideCodeOrFrontMatter` per line: that rescans from the document start, making Select All + a heading key quadratic.
- `MarkdownFormattingCommand.apply` must align its incoming selection to composed-character boundaries first. Its edits convert through `Range(_:in:)`, which returns `nil` when a selection splits an emoji or a combining mark — the edit was then skipped while the command still returned the selection it *would* have produced, and `setSelectedRange` raises on that. Align at the entry point, not per edit site.
- Table Reformat pads by APPENDING spaces, never `String.padding(toLength:)` — that measures in UTF-16 while the widths measure in Characters, so it silently truncated emoji and decomposed-accent cells and wrote the loss to disk.
- `MarkdownHeadingEditing.classify` and `MarkdownHeadingParser` must accept the SAME heading shape (≤3 columns of indent; space, tab, or end of line after the hashes). A disagreement is the stacking bug from the other side.
- Ordered-list continuation must cap the marker at NINE ASCII digits, matching `MarkdownBlockGrouping`'s `[0-9]{1,9}`. Unbounded, `Int.max` overflowed `number + 1` and Return on that line CRASHED the app, and a 10-digit marker drew as a paragraph while Return continued it as a list.
- The selection is a highlighter stroke DRAWN behind the text (Mac `drawBackground`, iPhone a layer under the text with the system fill replaced through `UITextSelectionDisplayInteraction.highlightView`), never a text-storage or temporary attribute, and measured over the VISIBLE lines only — Select All on 1 MB must cost one screenful (`HighlighterSelection`, `editor-behavior.md` § Highlighter selection).
- Table Reformat must REFUSE on `\|` and on backticks. It rewrites the file through `MarkdownTableParser.cells(in:)`, which splits on every pipe — harmless while rendering, permanent data loss when written back. It must also re-emit delimiter colons read from the ORIGINAL row, not from `table.alignments`, which collapses `:--` into `---`.

**History** (`editor-behavior.md` § History)
- History never writes into the document file. The store lives under Application Support in the app container; nothing is stored until a version is kept.
- Normal writing draws NO history markers. History mode is the only place history is drawn, and its receded ink is a layout-manager temporary attribute, never a text-storage change.
- History-mode steps are undo-DISABLED (the coordinator vends an empty stand-in `UndoManager` while the mode is up) and collapse into ONE undoable edit on exit, plus a version-restore undo action — one ⌘Z after leaving restores text and current versions.
- User edits reach History only through `LineformTextView.shouldChangeText(in:replacementString:)`, TRIMMED to their minimal changed span (`HistoryUndoCollapse.unambiguousEdit`: a change in repeated text reports the union of its placements, so a passage there is dropped, never left on the wrong copy; the iPhone storage hook uses the same helper) before the engine sees them; History's own edits run in `performHistoryEdit {}`; a write that bypasses the text view (binding) calls `noteWholeTextReplacement()`. NSTextView undoes/redoes formatting and Find & Replace as ONE document-spanning edit — untrimmed, one ⌘Z after a save dropped every passage.
- `PassageHistoryText.locate` returns nil rather than choose between identical occurrences without a clear margin (`max(4, 25%)`); a tie went to the first and rewrote text the writer never selected. History may disappear; wrong text is never replaced.
- Prune deletes a file's history only on POSITIVE evidence (bookmark in the Trash, or folder listable and file absent) and runs off the main thread; an unplugged drive or network volume is not evidence.
- `DocumentHistoryController.reloadFromStore()` (Clear History) replaces the engine BEFORE leaving History mode — leaving saves, and the other order writes the cleared history straight back.
- History in iCloud is one record per device per document, merged on read (`HistoryMerge`); a device writes only its own record, a missing passage never deletes another device's versions, and only an explicit Delete Version writes a tombstone (`noteVersionDeleted`, called by Delete Version with the history from before the delete — the engine removes a two-version passage whole, which alone writes none).
- Every History file access goes through `CoordinatedFileAccess`.
- Never fold another device's History record into your own: a move or former-path retire MOVES each record file under its own name, and document absence never deletes another device's record (only its 30-day `writtenAt` does). This device's engine drops passages it cannot locate, so a record it writes may lack them — add-wins holds only while every record stays separate. Shared writes run on the shared store's queue; `load` never reads a record that is not downloaded. A move OUT of the container is the exception: it reads every record, waiting for iCloud off the main thread (`loadForMove`, stubs mapped to their logical names), and never deletes the shared folder while any record could not be read.

**Change marks** (`editor-behavior.md` § Change marks, `files-sidebar.md` § Amber dots, `iphone-app.md` § Change marks)
- Marks (orange, AI ink, amber dots) are DISPLAY state: never the text storage's string or saved attributes, never undo, never the file. Mac: `DocumentChangeMarks` per open document in the window's `ChangeMarksStore` (kept across tab switches, dropped on close, untouched by `resetTransientDocumentState`); iPhone: `OpenDocument.changeMarks`. Drawn only for the text length they describe — a write nothing reported hides them, never misplaces them.
- Edits reach the marks only through the editor's one edit hook (Mac `shouldChangeText`, trimmed by `DocumentChangeMarks.minimalEdit` and applied in `didChangeText`; iPhone the storage hook), like History. Untrimmed, Find & Replace and formatting (one document-spanning edit) wipe every mark.
- A reload's diff runs OFF the main thread and lands only if no newer reload started AND the document still holds exactly the reloaded text (UTF-16). Orange is drawn under the blue selection, over visible lines only; in Read after the block backgrounds (`ReadLayoutManager.drawsAfterBackgrounds`). History mode and an AI review suppress both marks until they end (History owns the temporary foreground).
- EVERY Lineform write into a document records its exact bytes (`MacChangeMarks.noteWrite` / `ChangeMarkRecords.noteWrite`) after it succeeds, or the writer's own save shows a dot. A new write path (Shortcuts, Scan) must call it.
- The records are made LAZILY (first document with a file, first write, Files on screen), never at launch; the iCloud key-value store only in Release and never under XCTest. Dots are worked out off main and only while Files is on screen; a file open anywhere never has one. The kvstore entitlement is Release-only on both apps — a capability: regenerate both profiles.

**AI actions** (`editor-behavior.md` § AI, `app-integration.md` § Bring your own AI)
- AI NEVER changes Markdown structure. Only `MarkdownStructureMap` prose segments are sent; every revision passes `MarkdownStructureGuard.admissibleRevisions` (no line terminator, no `Cc`, no new `Cf`, same structure punctuation, same block signature); the composed whole-document signature is verified, and so is EVERY accept against the current text (a subset of a verified reply can still change structure: `$5`→`5$` accepted half-way is `$5$`). A new `MarkdownTokenKind` or `MarkdownBlock` case needs a protection rule (`protection(of:)` switches exhaustively, so a new case stops the build; `MarkdownStructureInventoryTests` pins each existing case's classification — classify the new one deliberately, never as plain prose by default).
- No network unless connected AND the writer chose an action: nothing at launch, on window creation, or on opening Connect Your AI. The one exception is the writer's Connect tap itself (owner, 2026-11-28: "Connected must mean it really works"): `AIConnectionCheck.verify` sends ONE fixed one-word prompt with the typed key BEFORE anything is stored, and the key is saved only if the AI answered. No document text is ever in that request. `AIConnectionStore.resolvedConnection()` is the only Keychain read and runs only inside `AIActionController.run`. Nothing AI is wired into `applicationDidFinishLaunching`.
- Suggestions never enter the text storage until accepted — the review is an `AIReviewTextView` OVERLAY and the editor refuses edits while `isAIReviewActive`. Accepts go `shouldChangeText → replaceCharacters → didChangeText` in ONE undo group per decision, never `applyWholeTextReplacement`.
- Leaving `.reviewing` by ANY path collapses the editor's selection to the reviewed passage's TEXT end, before a trailing line ending (`AIActionController.state` didSet → `collapseSelectionForAI(at: caretEnd)`); Mark collapses it too, or the selection hides the wash. The passage stays selected under the overlay; without the collapse, the next keystroke, Delete, Tab or dictation replaced the whole passage. The overlay's ⌫ ends the review and is not re-sent.
- One AI action records History once, when the review ends: one passage per CHANGED paragraph. Abandon (reload, whole-text writers, disconnect) applies and records nothing; a tab or document swap ENDS the review and records what was accepted; a reply that arrives after the text changed is discarded (exact UTF-16 compare).
- API keys live ONLY in the Keychain (`SystemAIKeychain`, service `<bundle id>.ai`, not synchronizable). Never UserDefaults, never files, never logged (`AIConnection.description` redacts).
- The AI drawer (Mac) and sheet (iPhone) share ONE conversation model, `AIConversation`, and ONE view, `Lineform/AI/AIConversationView.swift`; the conversation is memory only (never written) and goes when its document closes. It only drives `AIActionController`: every rule above still holds through it. No request while the writer types — curated prompt words are matched on the device. A version step or a filled blank re-enters the review only through `restoreReview` / `applyAssumption` (same text, same provider, nothing accepted; blanks re-run the structure guard). The drawer shares the inspector slot with Reading Experience, one at a time (`EditorInspectorContent`). Details: `editor-behavior.md` § The AI drawer and sheet.
- Whole-document AI (a request from the drawer or sheet with nothing selected; the iPhone's word menu ▸ Connect Your AI ▸ Ask AI… asks before the sheet opens) goes through ONE policy, `WholeDocumentAIPolicy`, measured on the prose that would be sent: up to 1,500 words it runs, above that the writer confirms (Cancel the default), past `AILimits` it is refused before the Keychain is read. `runWholeDocument` re-checks it before `resolvedConnection()`. Any wording about what is sent names both cases: the passage you select, or the whole document when you choose Ask AI for it.

**Rendering** (`rendering.md`)
- Every INSERTION path (Return, list continuation, Insert Table, Tab's appended row, Reformat, image drop/paste) writes `MarkdownLineEnding.inForce(at:in:)`, never a bare `\n` — the document's endings are preserved, never normalised. It reads the caret's own line, never the whole document (per-keystroke). `ImageInsertionText` was outside this sweep and left a lone LF in Windows-authored files.
- Anything tracking fenced-code state across lines uses `MermaidFence.openingMarker`/`isClosingFence` (same delimiter character, closing run at least as long) — never a flag toggled on "starts with ``` or ~~~". A toggle disagrees with the renderer on any note *about* Markdown: it closed on an inner fence, so `MarkdownOutlineParser` listed headings that only exist inside code AND dropped every real heading after them.
- Code reading RAW document text (where offsets matter and `markdownSourceLines` can't be used) trims with `markdownLineTrimCharacters` = whitespace + `\r` + U+FEFF. `MarkdownWritingToolsProtection` must apply it in BOTH the whole-document passes and the scoped `isWhitespace` walk, which have to stay in agreement. Never split Markdown on `CharacterSet.newlines` — it splits `\r` and `\n` separately, so every CRLF yields an empty line (this doubled the document in Convert to Plain Text).
- `markdownSourceLines(in:)` is the ONE splitter every renderer uses. It strips a CRLF file's `\r` (without it no code fence ever closes and the document collapses into one code block) while reporting each line's range in the ORIGINAL text (the stripped `\r` still occupies a UTF-16 unit, so recomputed offsets drift and misaim checkbox toggle, Reconnect, copy, and scroll restore). Never fix CRLF by normalising the document text — that rewrites the user's file.
- A leading UTF-8 BOM is stripped like the `\r` — but it PRECEDES the line's text, so `markdownSourceLines` moves the range's `location` past it rather than only growing its length. `MarkdownHeadingParser`, `MarkdownHeadingEditing.classify`, `LinePrefix`, and `frontMatterRange` skip it too: had only the reader learned about it, ⌘1 on a BOM'd heading would stack a second marker. Never strip it from the document text.
- `MarkdownRangeAnalyzer` is the FOURTH implementation of code spans and links (with the renderer, the HTML emitter, and the appex) and must carry the same `(?<!\\)` and BOM handling. Without them the editor coloured escaped text as code — which also switched live spell checking OFF over prose, since `MarkdownSpellCheckRegions` suppresses those kinds.
- Anything comparing against a line-anchored construct in RAW document text splits on `"\n"` only. `NSString.getLineStart` also breaks on a lone `\r`, U+2028 and U+0085, so `isInsideCodeOrFrontMatter` saw line boundaries the renderer does not and reported "inside code" for prose.
- The mermaid orientation flip and the supported-type routing are coupled to the pinned BeautifulMermaid version. Re-check both if the pin moves, or diagrams render upside down or as garbage flowcharts. `uprightForMacOS` returns nil rather than the un-flipped image when its context allocation fails — handing back the input would put a MIRRORED diagram on screen.
- `MermaidSource` is the ONE definition of "what part of a mermaid block is the diagram". Front matter must be stripped AT THE SEAM before BeautifulMermaid, which reads `---` as the first line and throws. The classifier looked past front matter while the library did not, so a valid `title:`-prefixed diagram took the `.failed` path: no diagram, and 2,000 characters of the user's document written to the on-disk log — the path reserved for genuine library bugs.
- A number parsed out of document text must be BOUNDED before any `Int` conversion. This is the ordered-list `Int.max` rule generalized: `MermaidPieChart` accepted any positive `Double`, and the legend's `String(Int(v))` trapped on `inf` and on any value above `Double(Int.max)` — a hard crash in Read, Split, Export, and Print.
- A source range recorded for a rendered block takes BOTH endpoints from `lineRanges`, never a length recomputed from the rendered body. The body is joined from CR-stripped lines while `lineRanges` measures the original text, so on a CRLF file the code-block copy pill put truncated code on the pasteboard, losing one character per body line.
- Math images must stay CGImage-backed, or block math exports upside down in PDFs.
- `MathDelimiters.inlineSpans` is the ONE detector for `\(…\)`/`\[…\]`, and `backslashContentIsMath` the ONE rule for when `\(` is math vs an escaped paren (`see \(note\)` stays prose). Cross-line block state holds the OPENING `MathBlockFence.Delimiter` — `\]` closes only `\[`. The Quick Look appex hand-mirrors the WHOLE detector (`$` and backslash forms, block rules) as `QuickLookMarkdownRenderer.mathRanges` and shows math as verbatim source; `BackslashMathDelimiterTests` asserts every consumer agrees, including a seeded fuzz of the appex mirror.
- Convert to Plain Text must leave CODE verbatim: fenced bodies tracked with `MermaidFence`, and the inline strips + `unescape` applied only to the runs BETWEEN code spans. It rewrites and autosaves the user's file, and a whole-document unescape halved every doubled backslash in their code (`r"\\d+"` → `r"\d+"`). Its link/image patterns exclude `\n` for the same reason `MarkdownInlineSyntax` does — without it an unclosed `](` paired with a `)` on a later line and DELETED the line between.
- `LinePrefix` skips a BOM for matching but must NEVER copy it into the continuation; and a list marker requires a following space or tab, matching `MarkdownBlockGrouping`'s `[ \t]+` — accepting a bare `-` made Return ERASE the character the writer just typed.
- `MarkdownInlineSyntax` is the ONE emphasis definition — screen, HTML export, read-aloud, and Convert to Plain Text all read it. Underscore emphasis must NEVER fire inside a word (`make_test_file` rendered as "maketestfile", everywhere, including the file that conversion rewrites) and asterisk emphasis must never fire when flanked by spaces (`2 * 3`). `__bold__` stays unsupported on purpose: in prose it is nearly always a dunder. The Quick Look appex mirrors these by hand — it cannot import the file — including an `.image` pattern ordered BEFORE `.link`, or the link rule claims an image's `[alt](path)` and strands the `!` in the Finder preview.
- Every inline walk that appends plain runs between tokens must `unescape` them — `inlineMarkdown`, `inlineWithMath`, and `MarkdownHTMLRenderer.inlineHTML` are three implementations of one loop, and `inlineWithMath` had the lookbehind without the unescape, so adding one `$x$` to a line turned off escape processing for the whole line.
- Every `MarkdownInlineSyntax` opener carries `(?<!\\)` AND `unescape(_:)` runs on the plain runs between tokens. They are one feature: without the lookbehind `` \`x\` `` opened a code span and ate the backticks; without the unescape, declining to open left a bare `\*` on screen. Never unescape a code span's contents or a link/image DESTINATION.
- A path written into `![](…)` goes through `ImageLinkRewrite.markdownDestination(for:)` — a bare `)` ends the destination, so `photo (1).png` produced a link the app could not parse back. `ImageResolver` resolves the literal path FIRST, then its percent-decoded form (never the other way round).
- Embedded pictures never rewrite the file: Write FOLDS a `data:image` destination into a chip in LAYOUT only (hidden glyphs, `EmbeddedImageFoldIndex`, kept current per edit without rescanning the document) — never the text storage's string, saved attributes, undo, or the file. Linked ⇄ Embedded happens only when the writer chooses it, as ONE undo step, refused if the picture's line changed (`ImageEmbedding.isCurrent`). A `data:image` reference definition is the `.imageDefinition` block (never drawn, protected from AI as `.whole`). Details: `rendering.md` § Embedded pictures.
- NEVER declare a static CJK `.cascadeList`. CoreText's implicit substitution is locale-informed AND metric-compatible with the primary face (it picks optically-sized UI variants, and a bold conversion resolves CJK to a BOLD face on its own); a hardcoded list can only name the taller public families, which made line heights uneven inside one document and re-paginated exports. This was built, measured and removed — `CJKFontFallbackTests` pins the platform behaviour, including uniform mixed-script line heights for the system-derived faces (SF Pro, Monospaced). Non-system families (New York, Helvetica) have their own CJK metrics and were never uniform — that predates this branch and is not a defect to fix.

**Export** (`export-and-print.md`)
- `com.apple.security.print` must stay in BOTH entitlements files or printing fails outright.
- Save As → Markdown must drive `NSDocument.save(to:ofType:for:.saveAsOperation)`. A raw `Data.write` leaves the in-app document detached from the file.
- HTML export drops `javascript:`/`vbscript:`/`data:text/html` LINK destinations (text still renders). That is a closed set of executable schemes, not a URL policy — never grow it into a sanitizer, and leave image `src` alone (`data:image` is legitimate).
- HTML export is ONE-TO-ONE with the source: image paths, link URLs, and remote image URLs are emitted exactly as written — never resolved, rewritten, or inlined. Generated math/mermaid images embed. Any special case here means a non-one-to-one default crept back in. (An embedded `data:image` is already in the source, so it is emitted as written; embedded pictures render wherever a format can draw them — `export-and-print.md` § Embedded pictures in exports.)
- PDF export must go through `writePDFAtomically`. `NSPrintOperation` writes straight into its target, so a direct write truncates the file being overwritten.

**Build config and app shell** (`app-integration.md`)
- `AppIntents.framework` must stay LINKED in the app target's Frameworks phase. `import AppIntents` alone is not enough: without the link no `Metadata.appintents` is emitted and the Shortcuts/Spotlight/Siri actions silently never register. **This already shipped broken once.** Verify `Contents/Resources/Metadata.appintents` exists after any build-config change.
- No updater, external helper, or unsandboxed nested executable may be added. A `com.apple.security.temporary-exception.*` entitlement is a review flag by itself. `ReleaseResourceTests` asserts the absence of updater metadata and the mach-lookup exception, and asserts `LSApplicationCategoryType` + `ITSAppUsesNonExemptEncryption` are present — submission is rejected without the first.
- Every nested bundle must be signed correctly, and the Quick Look appex keeps its OWN sandbox entitlements. Xcode signs nested bundles from the App Store archive, and **Organizer's Validate App is the gate that catches a wrong or unsandboxed one**. Adding an app extension or embedded binary means re-validating before upload.
- `MainMenuIconDecorator` observes every `NSMenu` in the process (a detached SwiftUI `CommandMenu` has no supermenu to test), so any menu it must not touch carries `MainMenuIconDecorator.excludedMenuIdentifier`. Without it the editor's right-click menu came up wearing main-menu SF Symbols.
- Main-menu icons must be applied to the menu that POSTS the notification, never by walking `NSApp.mainMenu` on a tracking hook. SwiftUI builds `CommandMenu` replacements DETACHED and swaps them in, so the walk decorates the outgoing menu while the bare one is drawn. `didAddItem` is not enough on its own: SwiftUI updates a `CommandMenu`'s EXISTING items in place when it opens, clearing `image` with no insertion to observe, which is why `didChangeItem` is observed too — the `isDecorating` guard is what keeps our own `image` writes from feeding back.
- Document windows stay non-restorable (`ChromeView.viewWillMove(toWindow:)` sets `isRestorable = false`). `applicationShouldRestoreApplicationState` is NOT an `NSApplicationDelegate` method on macOS — it was the old "fix" and did nothing, so quit → relaunch reopened the last document whenever macOS kept windows.
- Cold launch and Dock reopen create an untitled document only when there are no visible windows, no open documents, and no first-launch intro to present. Removing any guard can duplicate a file-open document or cover the intro.
- Changing the default Markdown handler is always an explicit user action through `NSWorkspace.setDefaultApplication`; keep `LSHandlerRank` at `Alternate`, exclude `.txt`, and never add a helper, installer, entitlement, or Finder automation for it. The one-time invitation becomes eligible only on a launch after the first Markdown use; Settings remains the durable action.

**Localization** (`app-integration.md`)
- Text that renders DOCUMENT CONTENT (callout labels, Markdown syntax) is never localized — HTML export is one-to-one with the source and the Quick Look appex mirrors the renderers by hand. Only app chrome localizes.
- UI strings route through `String(localized:)` with the English text as the catalog key. A bare literal at an AppKit call site silently ships English in every other language — nothing fails, it just doesn't translate.
- Never localize an enum `rawValue` — it is persisted identity (UserDefaults, file contents, test fixtures). Add a `title` property instead.
- `MainMenuIconDecorator` resolves its title-keyed icons (all but the four rows exempted in `MainMenuIconDecoratorTests`) by localized menu title, so its runtime language must come from `Bundle.main.preferredLocalizations`, never `Locale.language.languageCode` — the latter collapses `zh-Hans` to `zh`, matching nothing and silently losing every title-keyed icon in Chinese.
- Catalog membership is NOT localization. `Button(someString)` / `.alert(someString,…)` pick SwiftUI's VERBATIM overload, so a `String` constant ships English however complete the catalog is — localize at the DEFINITION site. `LocalizationSourceSweepTests` scans the source for this; its allowlist needs a reason per entry.
- `String(localized:…locale:)` selects a value FORMAT, never an `.lproj`. Per-language assertions resolve through `Bundle(path: "<lang>.lproj")` — which is why `MarkdownReference.sections(in:)` and `Row.accessibilityLabel(in:)` take a bundle at all. The reference's 90-character sidebar ceiling then holds in EVERY language: the column does not get wider in German, so shorten the ENGLISH rather than raise the cap.

- A perf gate's fixture must sit at the WORST case, not a convenient one. `MarkdownSpellCheckPerformanceTests` pinned the caret to the document midpoint while the prefix walk runs from offset 0 to the scope's end — so it measured exactly half the real per-keystroke cost, and the headroom above its floor was half what the numbers claimed.

**Verification**
- The two test plans' quarantine lists must stay in lockstep (`TestPlanGuardTests`).
- Three invariants above are now asserted rather than remembered: the print entitlement in both
  configurations and the emitted `Metadata.appintents` (`ReleaseResourceTests`), and the rescan
  debounce exceeding the FSEvents coalescing latency (`OutlineSidebarViewTests`). Each had already
  shipped broken or could only be caught by hand.
- The repo-wide gates (`LocalizationSourceSweepTests`, `LocalizationCatalogTests`) belong in EVERY scoped `-only-testing` run, not only runs whose feature is localization. Any change that merely ADDS a hard-coded string trips the sweep, so scoping a run to the feature's own suites left that gate red across three tasks undetected.
- Never construct an `NSWindow` in the DEFAULT test plan — it crashes the test host. Window-hosting tests belong in `LineformHosted`.
- The test host IS the app, so `applicationDidFinishLaunching` runs on EVERY `xcodebuild test`. Anything wired there that calls out — network, XPC, a daemon — fires once per test run unless it is guarded by `AnnouncementStore.isRunningUnderTests` (`XCTestConfigurationFilePath`). The announcement check shipped without that guard and made the suite issue a live request to the production feed. Guard at the LAUNCH CALL SITE, never inside the method under test, or the tests for it become silent no-ops that still pass.
- When QA'ing a build by hand, open files with `open -a "$BUILT_PRODUCTS_DIR/Lineform.app" file.md`. A bare `open file.md` hands the file to whatever Lineform Launch Services prefers — usually an installed release — and reads exactly like your fix failing.
- Do not set `applicationIconImage` at runtime.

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

## Shared package (LineformCore)

`Packages/LineformCore` is a local Swift package (macOS 14 / iOS 26, Swift 6) that
the app links statically. Its only dependencies are BeautifulMermaid 1.0.4 and SwiftMath 1.7.3, pinned
exactly as the app pins them (the package commits its own `Package.resolved`; the app target no
longer links the two products directly). It holds Markdown parsing and HTML rendering
(`Markdown/`), the Read/Preview attributed-string renderer, its image, Mermaid, pie and math
providers and the export content (`ExportContent`) (`Markdown/Rendering/`), editing commands (`Editor/`), search and the file tree model (`Search/`), reading
profiles, speech, themes, fonts, palettes, export paper sizes (`ExportPaperSize`) and `LineformDesign` (`ReadingExperience/`), History, save status, the Markdown file codec, the live-reload file watcher, and the file pieces the iPhone app uses (document naming, the save folder, the folder monitor and the autosave planner) (`Documents/`), the AI model,
clients and Keychain (`AI/`), announcements and the update check (`App/`). Its tests live in
`Packages/LineformCore/Tests/LineformCoreTests`. The editor logic both apps share is in the package too:
token scoping (`MarkdownTokenScope`), token styling (`MarkdownTokenStyler`, in `Markdown/Rendering/`
because it writes to `NSTextStorage`), `MarkdownSpellCheckRegions`, `MarkdownStructureMap`,
`EditorReadingLayout`, `TypewriterScroll` and `ImageFileNaming`. The Files pieces both apps use are package code too: the tree scan
(`OutlineFileScanner`), the rename rule (`FileRenaming`), the outline tree (`MarkdownOutlineTree`),
the persisted key names and defaults (`LineformSettingKeys`) and the save-state and count wording
(`DocumentStatusText`); the Mac keeps `items(in:)`, `SidebarFileRenaming`, `outlineTree(from:)`,
the `…Key` constants and `EditorStatusFormatter` as forwarders. The iPhone editor also calls the
package editing commands both apps already shared (`MarkdownListContinuation`,
`MarkdownTableEditing`, `MarkdownHeadingEditing`, `MarkdownFormattingCommand`,
`MarkdownWritingToolsProtection`, `ImageInsertionText`, `ImageLinkRewrite.markdownDestination`),
so its edits, protected ranges and image links match the Mac. The Mac keeps its old names
(`MarkdownSyntaxHighlighter.highlight`/`refreshTokens`/`scopedTokenRange`/`tokens(in:scope:)`,
`LineformTextView.typewriterScrollOrigin`, …) as one-line forwarders, so Mac output is unchanged.
A few pure-looking files still stay in the app (`AIActionController`, `AISentenceSplitter`,
`DocumentHistoryController`); the list and the reasons are in
`docs/notes/shared-package-baseline.md`.

- **Purity.** The package never imports SwiftUI, Cocoa or WebKit, and never uses an app type.
  AppKit and UIKit are allowed only inside an `#if os(macOS)` / `#else` branch, and only in files
  under `Sources/LineformCore/Platform/` or `Sources/LineformCore/Markdown/Rendering/` (exact path
  prefixes, subfolders included). Every other file is platform-neutral. `PackagePurityTests`
  enforces this for `LineformCore` and `LineformCoreTestSupport`. If a file needs an app type,
  split the pure part out. Never add a dependency from the package to the app.
- **Platform seam.** `Sources/LineformCore/Platform/` holds the typealiases `PlatformColor`,
  `PlatformFont`, `PlatformImage`, `PlatformEdgeInsets` and `PlatformMutableParagraphStyle`
  (`NSColor`/`UIColor` and so on: typealiases, never wrappers) and the helpers that branch for
  you (`lineformSRGB`, `lineformCalibratedWhite`, `lineformSRGBComponents`, `lineformLink`,
  `lineformText`, `lineformTextBackground`, `lineformFont(_:adding:)`). Branch only on
  `#if os(macOS)` / `#else` (iOS); no other platforms. The macOS branch is always the exact
  AppKit call the app made before the move (`NSColor(calibratedWhite:)` stays calibrated,
  `NSFontManager` trait conversion stays, `NSScreen.main` is read at each render through the
  computed `RenderDisplayMetrics.current`), so Mac output does not change. iPhone-side choices
  and limits are in `docs/architecture/rendering.md`.
- **Render golden.** `LineformTests/RenderGoldenTests` pins the Mac renderer's attributes and
  pixels for `LineformTests/Fixtures/render-golden/corpus.md` against `golden.txt`, which records
  the macOS version and the main screen's scale (both tests skip on a mismatch). Re-record it
  only for a deliberate visual change, in its own commit, with before and after screenshots;
  never to make a refactor pass. Recording: run with `RECORD_RENDER_GOLDEN=1`
  (`TEST_RUNNER_RECORD_RENDER_GOLDEN=1` from `xcodebuild`). The Debug test host is sandboxed, so
  the file is written to the app container's `tmp` folder; copy it into the repo by hand.
- **Golden after a macOS update.** When the local macOS version changes, `RenderGoldenTests`
  skips. Re-record the golden in its own commit, on the new OS, from a commit where the Mac
  output is known good, and include before and after screenshots.
- **Access control.** Make `public` only what the app uses. That includes an explicit `public init`
  for every struct the app constructs, because memberwise inits are internal. A public type loses
  its implicit `Sendable`, so add it where Swift 6 needs it. No `@_exported`, `@_spi` or `open`.
- **Strings.** In the package, `String(localized:)` takes `bundle: .module`. A public default
  argument uses `Bundle.lineformCore`, because it cannot name the internal `.module`. Package keys live in
  the package catalog (`Sources/LineformCore/Resources/Localizable.xcstrings`, all six languages).
  Move keys with `scripts/move-strings.py`. Use `--keep-in-app` when app code still uses the key:
  it then stays in both catalogs, and `LocalizationCatalogTests` requires the two entries to be
  identical. Per-language tests for package strings read `.lproj` folders from
  `Bundle.lineformCore`.
- **Gates.** `xcodebuild test -scheme LineformCore -destination 'platform=macOS'` from
  `Packages/LineformCore` (not `swift test`: some toolchains' command-line SwiftPM does not
  compile the `.xcstrings` catalog, so the per-language tests fail), then the same package on iOS,
  `xcodebuild test -scheme LineformCore -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5'`
  from `Packages/LineformCore` (CI only builds the iOS tests), then the default plan (it also runs
  `LineformCoreTests`), then the hosted plan when the change calls for it (see Verification
  Commands). Run `xcodebuild clean` after changing the package catalog, or the app tests can read
  a stale bundle.
- Do not link `LineformCoreTestSupport` into `LineformTests`. It makes Xcode build `LineformCore`
  as a dynamic framework, and the package's resource-bundle lookup breaks. `LineformTests`
  compiles `AITestDoubles.swift` through a file reference instead.
- The app's Debug build compiles at `-O`, because the target sets no `SWIFT_OPTIMIZATION_LEVEL`.
  SwiftPM builds the package's Debug at `-Onone`. So moved code is slower in Debug only, and
  `MarkdownSpellCheckPerformanceTests`' Debug ratio reads differently from an optimised build.
  Measure performance with Release optimiser settings (method in the baseline note, § Task 4).

## iPhone app (LineformiOS)

The iPhone app is the `LineformiOS` target in `Lineform.xcodeproj`, with its sources in
`LineformiOS/` and tests in `LineformiOSTests/`. It shares the Mac's App Store listing, bundle
identifier (`com.lineform.app`), version and build, and links `LineformCore`. Minimum iOS 26.0,
iPhone only, portrait, except Read and slides (owner, 2026-11-27; `OrientationGate`). Details: `docs/architecture/iphone-app.md`.

- **Scheme and tests.** The shared `LineformiOS` scheme runs `LineformiOS.xctestplan` by default:
  `xcodebuild test -project Lineform.xcodeproj -scheme LineformiOS -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5'`.
  That everyday plan is the unit tests in English, with no UI tests and no performance suites.
  `LineformiOSRelease.xctestplan` (`-testPlan LineformiOSRelease`) runs only the slow suites:
  the UI accessibility audits in German, plus `PhonePerformanceBudgetTests` and
  `StylingPerformanceTests`. German is used because it is the longest of the six languages: if a
  label fits in German, it fits in every other language. `PhoneCatalogCompletenessTests` checks all six
  translations in the everyday plan. Run the release plan only before a TestFlight or App Store
  build, on a simulator with no leftover test documents.
  CI only builds these tests (`build-for-testing` for `generic/platform=iOS Simulator`). The Mac
  scheme and its archive never build the iOS target. Never link `LineformCoreTestSupport` into
  `LineformiOSTests`.
- **Debug has no iCloud.** `LineformiOSDebug.entitlements` is empty, the same rule as the Mac's
  Debug. Debug builds and tests always save to the on-device folder (On My iPhone › Lineform).
  Only Release carries CloudDocuments for `iCloud.com.lineform.app`. Do not add iCloud to Debug.
  Tests inject a temporary save folder and never touch the real container.
- **Autosave.** `AutosavePlanner` decides every save. A new document saves as soon as it has
  text, named from its first line; an Untitled document with nothing typed creates no file.
  While the name follows the first line, editing that line renames the file; a user rename or an
  opened file is never renamed automatically. Saves run 1 s after the last keystroke, at once on
  `scenePhase` `.inactive` or `.background` inside a background-task assertion, and before another
  document replaces this one. There is no "Not saved" state and no Save / Don't Save prompt. If
  that save fails, the current document stays (its text is never replaced) and a small calm notice
  shows. An open file deleted elsewhere, or moved into a Trash folder, keeps its text on screen and
  is never written back; the next change saves it as a new document. A new file is created with a
  non-replacing write. Every open reads off the main thread; a file with no local copy is downloaded
  first (the current document stays until the new text is in hand; an iCloud download error or 30 s
  ends the wait with a notice, and every exit of the open clears `downloadingName`), and an outdated
  local copy opens at once while the newer version downloads. Becoming active re-reads the open file
  (`reconcileWithDisk`). A reload read that a save overtook is read again, never applied stale. After iOS ends the app, `@SceneStorage` reopens the open file from its
  bookmark.
- **TextKit 1.** The editor is `UITextView(usingTextLayoutManager: false)`, matching the Mac
  editor's TextKit 1 stack. Do not switch it to TextKit 2.
- **Spell check.** The system checker is off (`spellCheckingType = .no`); `SpellCheckPass` runs
  `UITextChecker` over `MarkdownSpellCheckRegions.checkableRanges` of the visible window plus
  2,000 characters, 0.4 s after typing and after a scroll, never during marked text. Underlines
  are drawn by a shape layer and never stored in the text. Like the Mac's path it must never call
  `MarkdownWritingToolsProtection.ignoredRanges` or `MarkdownRangeAnalyzer.ranges(in:)`;
  `SpellCheckTests.testSpellPassIsScopedRatio` guards it. Writing Tools is `.none`, as on the Mac.
- **No stored property with a default on `LineformTextView`.** UIKit builds it through the
  `textViewUsingTextLayoutManager:` factory, on which Swift's property initializers never run and
  memory is zeroed instead (a `let spellCheck = SpellCheckPass()` read as nil and crashed; an
  optional `CGPoint` read as `(0, 0)`, not nil). Put new state in `LineformTextView.State`, the
  one object made on first use, behind a computed property. `EditorConstructionTests` reads every
  value through each init path.
- **Image paste.** A pasted or dropped image is a PNG (`UIImage.pngData()`) written with a
  coordinated, never-overwriting write into `images/` beside the document, named by
  `ImageFileNaming`, with its link on its own line (`ImageInsertionText`). A string on the
  pasteboard always pastes as text in `paste(_:)`; `paste(itemProviders:)` (paste and drop)
  decides from its providers only. A document never saved is saved first (`OpenDocument.flush`);
  if that fails, nothing is inserted. Never write an image outside the document's own folder or
  the save folder: when that folder is not writable, insert nothing and show the short image
  notice (no Application Support fallback). An image lands only in the document that was open
  when its paste or drop started. Image-only lines never name a document (`DocumentNaming`).
- **Write, Read and Preview.** `ModeSwitch` (the Mac's segmented control, value for value) floats
  at the top centre with no bar; the mode lives in `@SceneStorage("displayMode")`. A switch keeps
  the top paragraph (`ModePositionKeeper`, 14 pt top probe). Read is `LineformReadView`, a
  non-editable TextKit 1 `UITextView` that always renders with real `RenderDisplayMetrics` (the
  view's `displayScale`, the window's height), never the placeholder default. Read edits the
  document only through checkboxes and Reconnect, applied by the always-mounted editor as one
  ranged edit with its own undo, then `OpenDocument.edit(_:)`: ONE undo history in every mode, and
  ⌘Z or shake undoes a Read edit in Write, Read or Preview. A checkbox toggle or a Reconnect pick is
  refused when the text changed since the render, and Copy never edits. Preview is the editor over Read; linked scrolling copies the
  inset-normalised distance from the top, clamped, with an echo guard and no block mapping.
  Images load only from the document's folder or a Reconnect pick. Details:
  `docs/architecture/iphone-app.md`, "Write, Read and Preview".
- **First run.** On first launch only (`FirstRunGate`, per-device flag
  `LineformiOSFirstRunCompleted.v1`, set when the writer reaches the document), `FirstRunOverlay`
  shows the Mac's `FirstLaunchIntro/` wordmark writing itself, a little above centre
  (`FirstRunLayout.welcomeLiftFraction`, 5 %; referenced, not copied; file URLs only, no network),
  then Get Started; that shrinks the wordmark to the top and brings in the four points and Start
  Writing (`FirstRunCopy`, the one place the copy lives), which opens the blank page WITHOUT the
  keyboard. Nothing advances by itself. iPhone-only page changes go in through `FirstRunLineView.pageAdjustmentScript` and
  `window.lineformIntro*` values the intro treats as absent on the Mac, so the Mac's intro is
  unchanged. Scene-storage recovery wins over it, and the launch call site skips it under XCTest.
  WebKit stays in the iPhone target, never in the package.
- **Keyboard at launch** (owner, 2026-12-02). A launch onto the blank page in Write raises the
  keyboard with the caret in the page (`LaunchKeyboard`, decided once per launch); a reopened or
  opened document, Read or Preview, and a first-run launch never do. What's New and announcements
  show first. Details: `docs/architecture/iphone-app.md`, "Launch and scene restoration".
- **Styling sheet.** The word menu's Themes opens `StylingSheet` (the "Aa" button is gone), the Mac's
  Reading Experience panel with the same controls, order, ranges and wording
  (`ReadingExperienceControls` in the package is the one definition both read). It writes only
  through `ReadingProfileStore` (per device). While a slider is held (`StylingDrag`), the editor
  skips the reading assists and the Read view skips rendering: on 1 MB they cost about 0.64 s and
  1.2 s per change. Both catch up once when the drag ends. Details: `docs/architecture/iphone-app.md`,
  "Styling sheet".
- **History.** The word menu's History page (listed only when the document has history; tapping a
  passage opens it) and Replace With… (the selection row, its one entry point) enter History mode: read-only editor, passages on a
  wash drawn by `CAShapeLayer`s behind the text (never text attributes; the Mac's receded ink is not
  drawn — phone exception), tap selects the innermost passage, ← / → / Esc on a hardware keyboard,
  and `HistoryCard` at the bottom: the mockup's one-line bar ("Version 2/2", round ‹ ›, Done as an
  ink pill), the available levels as tabs above it only when there is more than one, and "Type a
  replacement" only in a Replace With… session (`offersReplacementField`); no version list, no
  Delete; the version line is adjustable and carries the passage actions for VoiceOver. The store is
  the Mac's router, made lazily (`LazyHistoryStore`: nothing at launch). Details:
  `docs/architecture/iphone-app.md`, "History".
- **Word menu.** One ⋯ button (`MoreButton`) opens `WordMenu`, a full-screen overlay (never a
  sheet) on the Mac's modal field wash (`WordMenuPalette` from `ChromeWash`, the one definition the
  Mac's ⌘K field uses: the theme's hue and two diagonals in light, one near-black wash for every
  dark theme; never on the document screen): Files, Outline, Markdown Basics, Themes,
  Settings, Export & Print, Read Aloud, History (only with history), Connect Your AI, About
  Lineform. It is a slide-over (owner, 2026-11-26, `mockups/popover-and-split.html`,
  `MenuSlideOver`): the page card shrinks to 90 % and slides right, leaving an 84 pt strip (tap or
  drag it to close), the words behind it; a section opens INSIDE the card, which slides back over
  the words ("page becomes it"); Themes, Read Aloud and History bring the page back first, then
  act. One fast spring for every move (`MenuSlideOverMotion`, none under Reduce Motion) and a
  light haptic at an open and a section's choice. Nothing on the open path may walk the document
  text (`WordMenuTiming`, `WordMenuStatusCounts`, `MarkdownEditor.Coordinator.knownText`). The
  words have no corner button; in a section ← sits bottom left and the round page button bottom
  right goes straight back to the document (owner's option A in `mockups/back-to-document.html`).
  NEVER clip the page card (or the AI split's page): a clip on the document screen breaks the
  editor's safe-area inset (the text jumps under the mode switch and the switch's glass glitches);
  corners are COVERED instead (`CornerFillets`, the split's `OutsidePage`); the name in the status line is tappable and offers Rename… (Files' rename, so the document follows and stops naming itself from its first line); and
  every page keeps `WordMenuMetrics.bottomClearance` below its last item. A card (Recent, folder,
  search) opens its document INSTANTLY: the menu closes straight to the page, no expansion or
  fade (owner review 3, 2026-11-24). After a card or search result opens a document, a round
  ← (`ResumeMenuButton`, ⋯'s twin at the bottom left, "Back to Files") reopens the menu exactly
  where the writer was (`WordMenuSession`: page, search text and scope, scroll); it fades (0.22 s, glass and
  arrow as one view) after 4 s or at the first keystroke, and never on a timer while VoiceOver runs. Markdown Basics is the
  mockup's grouped cards (name · Markdown · copy), exactly its rows (no label rows, Spelling or
  Search on iPhone); the Themes sheet has no title, says "Reset to Theme", and closes on a tap on
  its grabber or the page above it; Settings is single-line rows with no visible notes (each note
  is the VoiceOver hint): three switches, a Files group ("Show iCloud in Files" only when the
  iCloud container resolves, Show Hidden Folders, Sort folders by, Workspace Folders with its
  rows and Add Folder… while on) and "Clear Version History" last on its own (same wording on the Mac). Export & Print is exactly the mockup: Export PDF… / HTML… /
  Markdown…, Share…, Print…, Convert — no icons, no Paper Size, Styled PDF, Rich Text or Save As.
  Menu rows carry an icon only where the mockup draws one. The small words are 40 pt rows with
  44 pt targets; an empty, file-less page's status line is just "Untitled". The caret and selection
  handles are the highlighter's blue (`HighlighterSelection.caretColor`, both apps); the AccentColor
  asset makes untinted system controls Lineform blue (Preview's link button and the sliders keep
  system blue).
  Pages reach the editor only through `EditorCommands`, each command ONE undo step. Files rename,
  Trash and moves between iCloud and On My iPhone are coordinated (`.forMoving`), never replacing,
  unlike the Mac (ruling in `docs/architecture/files-sidebar.md`); Trash is `trashItem` only, and
  nothing is scanned until Files or a file search is on screen. Find & Replace lives in Files'
  search (never a bar on the page), in option C's one white card (field and replace row inside, a
  fixed 40 pt field, no clear button): its scope button picks All documents (cards) or the open
  document by its file name (count, ↑/↓, matches as rows, Replace / All through `EditorCommands`,
  Replace All one undo step); replace never reaches another file. Files shows only the search, "iCloud", "On My iPhone"
  and, while Settings › Workspace Folders is on, each Workspace Folder (each with its folders, its own documents as cards and a Lineform-blue round "+" making a document there; an empty root shows no empty-state text), then Recent — no Open from Files…, no New Folder. On My
  iPhone always shows beside iCloud, and New Document in a folder saves there
  (`OpenDocument.newDocument(in:)`). Convert to
  Plain Text / Markdown is the Mac's state machine verbatim (`TextFormatConversion`), through the
  editor. Check Document Now (the format row's Check Spelling, no longer in Settings) is the only
  whole-document spelling pass, and is never scheduled. Settings are per device under the Mac's `Lineform.settings.*` keys (`AppSettings`);
  Automatic Dark Mode applies the Mac's Quiet mapping from the trait collection's
  `userInterfaceStyle`. Every menu ink is measured (`WordMenuTests.testPaletteContrast`). Details:
  `docs/architecture/iphone-app.md`, "The word menu".
- **Scan** (iPhone only). Where the document camera works, every Files + is a Document / Scan
  pop-up; Scan reads the pages on the phone (Vision `RecognizeDocumentsRequest`), never writes a
  photo, and saves one basic Markdown note in that folder through the New Note path, opened in
  Read. Details: `docs/architecture/iphone-app.md`, "Scan (the + pop-up)".
- **Slides.** ⋯ ▸ Present (after Read Aloud, listed from `SlidesAvailability`'s cached background answer: nothing on the menu's open path walks the text) opens `SlidesView` full screen; it may turn sideways. `OrientationGate` is the one rule for orientation: Read and slides turn, the word menu and all its pages, first run and every other sheet stay upright.
- **Export, print, share, read aloud.** Same content as the Mac (`ExportContent`); `PhonePageLayout`
  paginates, and a line taller than the page never ends pagination or drops content (pictures are
  scaled to the page; any other tall line gets its own scaled page). UIKit calls
  `PhonePrintRenderer`'s `numberOfPages`/`drawPage` OFF main: never hop to main there; render on
  main beforehand. `OpenDocument.onDocumentSwap` is the only place read aloud stops on a swap.
- **Selection row, the AI sheet and AI.** The format row is the owner's format-row option 1
  exactly (`format-row-options.html`, `.b1`): a full-width 50 pt bar on Liquid Glass docked
  on the keyboard as the editor's `inputAccessoryView` (`FormatBarAccessoryView`; never a floating
  capsule), every command its own light chip (36 pt, 8 pt corners, 4 pt apart, 44 pt targets), shown
  scrolled to its start on a fresh show or a caret ↔ selection switch (a command that only changes
  its buttons leaves it in place). A settled selection raises `SelectionRow`
  (`SelectionController`, 0.35 s), and while the editor has the
  SOFTWARE keyboard up the row shows for a caret too (it goes with the keyboard; a hardware keyboard
  alone raises none; nothing about it changes while an input method composes). With a caret, Bold,
  Italic, Strikethrough and Code act on the word at the caret (else the Mac's paired markers, caret
  between), List, Blockquote and Heading on its line, Link, Image and Insert Table at the caret, Ask
  opens the AI sheet for the whole document (`askAIForWholeDocument`, `WholeDocumentAIPolicy`), and
  Replace With… and Another Word are hidden; each is still ONE undo step. The ⋯ button and the Read
  Aloud pill float just above the row. Since 2026-12-02 the row is the writing bar, a floating
  Liquid Glass pill (`docs/architecture/iphone-app.md` § The selection row): Ask (connected only),
  Aa, then typing: List, Table, paperclip (Add Photo, Take Photo, Add File, Add Scanned Text); a
  selection: B, I, Link, Replace (Replace With…, Another Word); a table row: + Row, + Column, Tidy.
  Aa opens the Format sheet as Notes does (`FormatSheetController`: keyboard and bar go, Apple's
  sheet with the system ✕, as tall as its contents: Heading 1–6 and Body at their sizes, B I S
  Code, Quote Link Spelling). It
  never changes the system edit menu, and the app's own selections never raise it. Ask AI opens
  the AI split (`AISplit`, owner, 2026-11-26: the page becomes a rounded top card on a black seam,
  `AISheetView` is the card under it; the keyboard goes down as it grows; a grabber only, drag up
  to a sheet, down to close; while the writer types to the AI the choices go, the box grows and the
  card sits on the keyboard with 14 pt around the field; a liquid melt only during the move), the
  Mac drawer's conversation; the comment field is no longer opened. The card is never gone while
  its decisions are needed: it cannot be dragged closed while a request runs or a suggestion waits
  (`AISheetView.locksDismissal`), it is brought back if a request starts without it, and a review
  ends if it goes by any other path.
  The review is `AIReviewOverlayTextView`, a read-only overlay with an EMPTY undo manager, and the
  editor refuses every edit path while `isAIReviewActive`; the decisions are the sheet's. Each
  accept is ONE undo group through `applyRuleEdit`. The word menu's Connect Your AI ▸ Ask AI… sends
  the whole document through the shared `WholeDocumentAIPolicy` (confirm above 1,500 words, refuse past
  `AILimits` before the Keychain is read). History is the document's `PhoneHistoryController`
  (`AIHistoryRecording`), the one `SelectionController.aiHistory` assignment in `DocumentScreen`:
  AI is off in History mode, entering History ends a review, and History records once when a review
  ends (abandoning records nothing), as on the Mac. Details: `docs/architecture/iphone-app.md`, "The
  selection row and comment field" and "AI actions and the review", and `editor-behavior.md` § The
  AI drawer and sheet.
- **Updates, announcements, review prompt, App Intents** (`LineformiOS/Integration/`). The word
  menu's About Lineform ▸ Check for Updates… is the Mac's command (`PhoneUpdateCommand`): only on a tap, one at a
  time, and the lookup reads the iPhone's listing (`entity=software`, `kind` "software" only — the
  store answers with the Mac entry until an iPhone build is listed, and that is "couldn't check").
  Announcements are the Mac's store rules (`PhoneAnnouncementStore`: the switch gates the request,
  once a day, checked when the scene becomes active, NEVER under XCTest at that call site), shown
  as a small one-time sheet on the plain sheet surface, with no icon, only when the page is idle
  (never over first run, the word menu, History, an AI review or the keyboard). The review prompt is the Mac's policy
  (`PhoneReviewPromptStore`, use = `OpenDocument.onConfirmedWrite`; the app's store is inert under
  XCTest). New Lineform Note and Open in Lineform route through `OpenDocument` (`PhoneIntentRouter`,
  attached after `prepare`); `AppIntents.framework` stays LINKED in the iPhone target too, and
  `PhoneAppIntentsTests` asserts `Metadata.appintents`. Details: `docs/architecture/iphone-app.md`.
- **Accessibility.** Every quiet chrome ink comes from `PhoneInk` (AA through `Theme.readableInk`,
  measured by `PhoneInkContrastTests`), or on the word menu's wash from `WordMenuPalette` (the
  same `readableInk`, measured by `WordMenuTests`), never a bare `.opacity`/`.secondary` on text. Document text
  follows the reading profile and never tracks Dynamic Type; all chrome does. Anything drawn and
  hit-tested needs a non-visual path (custom actions or a rotor), and nothing a VoiceOver user
  needs dismisses itself on a timer. `LineformiOSUITests` runs `performAccessibilityAudit()` in the
  release plan only (CI only builds it). Details: `docs/architecture/iphone-app.md`, "Accessibility".
- **Strings.** iPhone strings live in `LineformiOS/Localizable.xcstrings` (six languages), reusing
  the Mac's translation for the same English text. `LocalizationSourceSweepTests` scans
  `LineformiOS/` against that catalog. No iPhone string names a Mac or a sidebar
  (`SettingsTests.testNoMacOrSidebarWordingInIPhoneStrings`); package text that differs by
  platform (`MarkdownReference`) uses `#if os(iOS)` with its own keys, and the Mac's text stays
  byte for byte.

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

## Release Verification Gates (do not weaken)

A historical signing incident and a workspace-bookmark defect both shipped despite green tests.
Read `docs/postmortems/2026-07-02-launch-brick-and-file-access.md` before touching signing,
certificates, provisioning profiles, or sandbox/bookmark code. Current release steps live in
`docs/release/app-store-release.md`.

- The signing cert MUST be embedded in the app's provisioning profile. A mismatch passes
  every static check but AMFI SIGKILLs the app at launch on every machine (this shipped
  as 1.1.0 build 14). The same mismatch happened again on 2026-07-29 when Xcode reused a cached
  profile after a capability change. After any cert or
  capability change, dump the profile's whole `Entitlements` dict and read it; do not trust a
  `plutil -extract` of a single dotted key, which silently returns nothing.
- "It launches" is not "it works": before calling a release done, open a real document
  from a workspace folder after a relaunch (the sandbox-bookmark path; a same-session
  NSOpenPanel grant hides bookmark bugs). The workspace security scope is HELD by
  `OutlineFileBrowserStore` for its lifetime — never revert to transient
  start/stopAccessingSecurityScopedResource around the directory scan (that was the
  1.1.1 file-access bug).

## Verification Commands

**What to test (owner, 2026-11-26).** This is a note-taking app. Its real failure points are
losing or corrupting the writer's text: save, autosave, reload, files and folders, History, the AI
applying an edit to the right text, Markdown editing on odd input (CRLF, a BOM, CJK, NFD), and
export. Those get tests. Do not add tests that pin a design value (a spacing, size, radius, colour
hex, icon name, animation end point) or that grep the app's own source for a line of code. The
owner's simulator review catches design changes, and those tests break on every redesign.
Thresholds that protect people (AA contrast, 44 pt targets, Reduce Motion) are fine. Every test
plan has a 60-second per-test timeout, so a hung test fails instead of stalling the run for hours.
Run only the suites that cover the change while building. Run the everyday plans once before a
PR, and the release plans only before a TestFlight or App Store build.

Two test plans (`Lineform.xctestplan`, `LineformHosted.xctestplan`). The split exists because a few
tests host a real `NSWindow` + `NSHostingView`: load-sensitive and prone to test-host crashes.
Background, failure modes, and the "is this a real regression or machine state?" recipe:
`docs/notes/hosted-test-plan.md`.

**Default gate — the everyday command** (~1100 tests, seconds, crash-free; what CI and ⌘U run):

```sh
xcodebuild test \
  -project Lineform.xcodeproj \
  -scheme Lineform \
  -destination 'platform=macOS' \
  -parallel-testing-enabled NO
```

**Hosted plan — opt-in**, before releases touching editor motion, drawer/inspector presentation,
theme or window appearance, reload scroll behavior, or PDF export/print. Add
`-testPlan LineformHosted`. **Quit Xcode first**:
these measure sub-second animations and fail spuriously under load.

- Keep `-parallel-testing-enabled NO`: AppKit state contaminates across parallel runners.
- No signing flags needed — Debug ships no iCloud entitlement, so the host signs ad-hoc.
- Do not weaken, delete, or fold the hosted tests back into the default plan. Their placement was the
  problem, not their existence.
- A hosted failure on a busy or long-uptime machine is usually machine state. Re-run the same test at
  a known-good commit before calling it a regression.
- TCC caveat for ANY CLI test run: the re-signed host can prompt for Documents access and block the
  run. Warn the user first; never run the suite unattended and assume it finished.

## Quality Bar

Before claiming a change is complete:

- Run the commands that prove the claim.
- Read the output and report exact pass/fail counts.
- Do not hide residual risk. If a manual UI state was not exercised, say so.

## Coding Guidelines

- Follow existing patterns before introducing new abstractions.
- Keep edits scoped to the feature or bug being handled.
- Prefer structured parsing/helpers over ad hoc string manipulation when reasonable.
- Keep Markdown handling structure-preserving.
- Keep UI native, restrained, and task-focused.
- Keep app identity surfaces consistent: Finder, Dock, Cmd-Tab, About, the App Store Connect record, and release docs should all point to the same versioned build. (The README is NOT one of these surfaces — see the no-download-links rule below.)
- Public updates ship through the App Store and nowhere else. The app has no self-update mechanism and must not grow one.
- Avoid unrelated refactors and metadata churn.
- Preserve user work in the git tree. Do not revert changes you did not make.
- Use focused tests for narrow changes and broader tests for shared behavior.

## Privacy And Safety

Lineform is local-first. Do not add behavior that uploads document contents, requires an account, collects analytics by default, or converts user documents into an app-owned database without an explicit product decision.

## Credits And Third-Party Materials

Keep attribution accurate when changing fonts, bundled resources, README copy, app metadata, or release docs:

- Atkinson Hyperlegible Next is bundled under the SIL Open Font License 1.1 and is credited to Braille Institute of America, Inc. (copyright line: The Atkinson Hyperlegible Next Project Authors).
- OpenDyslexic is bundled under the SIL Open Font License 1.1 and is credited to Abbie Gonzalez, with Reserved Font Name OpenDyslexic.
- The bundled font license files must remain in `Lineform/Resources/Fonts`.
- `Lineform/Resources/FontLicenseReview.md` should stay in sync with the bundled font set.

## Documentation Expectations

Update docs when behavior, workflows, or quality gates change:

- Keep `README.md` user-facing: website, privacy, about, credits, and only a compact source-build section.
- **The GitHub README carries NO download links — this is the owner's standing decision, not an omission.** Do not add a package URL, download badge, or release badge to `README.md`; the product website and the Mac App Store are where downloads live. A release version bump therefore does NOT touch the README.
- Use this file for AI coding agent context and repo operating rules — product context, invariants, verification, and policy. It is loaded in full every session, so keep it lean.
- Use `docs/architecture/*.md` for per-area implementation detail. New feature narrative goes there, not here; add at most a one-line feature entry and, if the change creates a rule that can never be broken, one line under Load-Bearing Invariants.
- Use `docs/release/app-store-release.md` for App Store submission, signing, and TestFlight. It is the only release runbook.
- Use `Lineform/Resources/*.md` for user-facing bundled app/help/release docs.
- The Lineform agent skill (`skills/lineform`) must be updated when you change: Markdown rendering, change marks/live reload, the notes folder, the `lineform` command, or the Shortcuts actions. `scripts/check-lineform-skill.sh` (CI) catches drift; the command only adds options, never renames/removes.
- Custom UI that imitates native must be listed in `docs/architecture/custom-ui-register.md` (add a row when you build one).

## PR / Marketing / Positioning Reference

For any PR, marketing, positioning, audience, or public-copy question ("how do I describe Lineform," "who is it for," "what's the one-liner," "is this claim safe to publish"), consult `POSITIONING_AND_MARKETING.md` at the repo root. It holds the verified positioning, target audience, plain-language feature list, differentiation vs. competitors, honesty constraints, launch-surface copy (Show HN / X / App Store / website), and a fact sheet (version, platform, license, privacy).

- It is a **local, untracked** working doc (in `.gitignore`) — it does not get committed or auto-updated by release tooling, so treat its facts as a dated snapshot. Its verification stamp names the app version it was checked against; if a question turns on a specific capability and the build has moved on, re-verify against the current code before making any public claim. Never publish a capability the shipped build can't demonstrate.
- Load-bearing rules from that doc: say "free" and "source-available" (never "open source" — PolyForm Shield 1.0.0); "No AI built in. Connect your own if you want it." (never "No AI inside" — bring-your-own AI shipped); only Atkinson Hyperlegible Next + OpenDyslexic are bundled fonts; and distribution is Mac App Store-only.

Keep this file current when major features, architecture, or verification gates change.
