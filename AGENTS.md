# Lineform Agent Guide

Rules and commands for AI coding agents in the Lineform repo. This file loads in every session, so
it holds only what applies every time. Long-form detail lives in `docs/architecture/`.

## Product

Lineform is a free native Markdown editor for macOS and iPhone: calm writing, real local files,
readable long-form text. It is not a web editor, a note database, or a cloud writing service.
Website `https://lineform.app`; repo `https://github.com/carlostarrats/Lineform`.

- Documents are plain UTF-8 Markdown or text files, portable across Finder, iCloud Drive, Git and
  other editors. Existing files autosave in place through native document autosave; untitled
  documents need a user-chosen location first.
- Local-first: no account, no analytics by default, no document upload. The one exception is the
  writer's choice of an AI action: the selected passage, or the whole document when they choose Ask
  AI for it, goes straight to the AI provider they connected, never to Lineform's developer. The
  file name is never sent. Don't add uploads, accounts, default analytics, or an app-owned document
  database without an explicit product decision.
- Distribution is the Mac App Store only. No self-updater, alternate package, command-line helper,
  or helper installer; don't add a second path. (The optional `lineform` script in
  `skills/lineform` is installed by the person outside the app.) Runbook:
  `docs/release/app-store-release.md`.
- Prefer native SwiftUI, AppKit, TextKit, document-based patterns and system controls. UI should be
  quiet and task-focused.

Feature list, directory map and iCloud-container background:
`docs/architecture/product-and-features.md`. Read it when you need to know what a feature does or
where code lives.

## Where the detail lives

Before changing an area, read its file: each records decisions that were paid for in regressions.
Update it in the same change; new decisions, rejected alternatives and "do not retry" notes belong
there, not here.

| Area | File |
|---|---|
| Tabs, window/nav chrome, background-tab safety | `docs/architecture/tabs-and-windows.md` |
| Files sidebar: scanning, watching, file ops | `docs/architecture/files-sidebar.md` |
| Read/Preview rendering: blocks, mermaid, math, code, images | `docs/architecture/rendering.md` |
| Save As, export, print, typography presets | `docs/architecture/export-and-print.md` |
| Find & Replace, cross-file search, ⌘K | `docs/architecture/search.md` |
| Live reload, highlighting, save state, view modes, speech, History, AI, change marks | `docs/architecture/editor-behavior.md` |
| Settings, App Intents, Quick Look, identity, distribution, AI connection | `docs/architecture/app-integration.md` |
| Shared package `Packages/LineformCore` | `docs/architecture/shared-package.md` |
| iPhone app `LineformiOS` | `docs/architecture/iphone-app.md` |
| Custom UI that imitates native (add a row when you build one) | `docs/architecture/custom-ui-register.md` |
| Full text and history of every invariant below | `docs/architecture/invariants.md` |

## Load-Bearing Invariants

Each rule was a real defect, and tests may not catch a regression. One line each here; the full
reasoning is in `docs/architecture/invariants.md` and the area file named in the heading.

**Windows, tabs, chrome** (`tabs-and-windows.md`)
- Keep the tab bar inside `editorShell`, in the VStack the reading inspector attaches to; above it breaks the drawer geometry and toolbar tint.
- Never put a full-width bar at the top of window content: the translucent toolbar samples it and recolors. Float chrome as an overlay card.
- `WindowChromeReader.dismantleNSView` doesn't clear the window appearance. macOS 14–26: `ChromeView` re-asserts the themed appearance on each `viewDidChangeEffectiveAppearance` and heals drift via KVO. macOS 27+: SwiftUI is the only authority; pinning or observing AppKit appearance causes an unbounded AttributeGraph loop.
- Both macOS 27 theme guards block release: `testMacOS27RepeatedThemeChangesNeverInstallAnAppKitAppearanceWriteBack` (default plan) and `testThemeSwitchStressAcrossEditorSurfacesStaysResponsiveAndResourceBoundedOnMacOS27` (hosted). Don't mock the hosted one or infer it from the unit test.
- The sidebar toggle is our own `SidebarToggleReplacement`, not `NavigationSplitView`'s, whose glyph ink is fixed at window creation. Its trailing flexible space, tracking separator and `toggleSidebar:` (animates) all matter.
- `activateSelectedTab` reconciles a clean incoming tab with disk, or a stale snapshot autosaves over an external rewrite. Delayed SwiftUI text/format write-backs must match the selected tab's document UUID.
- Closing a background tab doesn't re-run `activateSelectedTab` (guard `wasSelected`); it would wipe the active tab's search state and undo stack.
- A closing window calls `retireIfOwned`, and a Finder move retargets its tab via `onExternalMove`; a stale `EditorTabStore.locate` record shows the wrong file.
- `FileIdentity` is the one definition of "already open" (dedupe, `locate`, Save As guard); disagreement lets a file past dedupe, then refuses it at save.
- "Holds unsaved work" is `DocumentTab.hasUnsavedWork` only, tab-bar dot included; `isDirty` alone misses untitled-with-text and trashed-file tabs.
- Save-All-before-close writes each saved tab's new `fileURL` to the store before activating the next tab, or the tab detaches and a duplicate copy is written.
- File ▸ Open keeps the system item and `NSDocumentController.beginOpenPanel`, then `openSidebarFile`; ⌘O through `DocumentGroup` makes a stray second window.
- Save All starts after `windowShouldClose` returns, and save callbacks unwind before the next tab activates or the window closes (re-entry deadlocks). Save-and-close uses `performCloseTab`. One save flow per window (`SaveFlowGate`): the flows share one `NSDocument`, so a second is refused while one runs.
- Untitled-tab saves from Save-and-close, Save All or save-then-switch use the tab-ID-scoped `NSSavePanel` and `SaveAsConflict`; the shared `NSDocument`'s panel can offer the previous tab's real file for Replace.
- Closing the final tab leaves it in `EditorTabStore`, calls `WindowCloseController.prepareForTabApprovedClose`, and dismisses with window-specific `dismissWindow`; otherwise you get an empty window that ignores ⌘W.
- macOS 27 Don't Save on a dirty final tab finishes its sheet first, then uses destructive `dismissWindow` for that discard only; check its provisional autosave is gone too.
- An untitled tab's draft autosave URL stays with its `DocumentTab` across switches (capture before repointing, clear native draft state, delete only after explicit Don't Save). Accept on the installed TestFlight build with iCloud; Debug missed it.
- Never set `NSApp.appearance`; Automatic Dark Mode reads the system appearance from `NSApp.effectiveAppearance` (`SystemAppearanceMonitor`).
- Hide the toolbar material with explicit `Visibility.hidden`; bare `.hidden` times out type-checking (build-blocking).

**Editor motion** (`editor-behavior.md`)
- A nested layout-preservation pass never schedules deferred restores or clears the outer anchor; that brings back a live-drag jump only a real HID drag shows.
- The cross-mode scroll restore re-asserts over several runloop ticks and bypasses the clip view's transition lock, or the new view's restore clobbers it.

**Files sidebar and iCloud** (`files-sidebar.md`)
- Keep the file tree flat and lazy (`visibleFileRows` + `LazyVStack`); recursive views froze large workspaces.
- Sidebar sub-views take `usesDarkChrome` from the theme, not `@Environment(\.colorScheme)`; resolve dynamic `NSColor`s inside `performAsCurrentDrawingAppearance`, or they follow the system instead of the theme.
- `directoryRescanDebounceInterval` exceeds `DirectoryEventMonitor.coalescingLatency`, or autosave churn hitches typing.
- Every write to a workspace's URL goes through `setURL(_:for:)`, which calls `retargetWorkspaceWatcher(_:)`; FSEvents on a moved folder go silently dead. Each workspace scope is held, released only when no tab in the window uses it.
- The iCloud scan runs only when the Files tab appears, never at launch or view construction.
- No iCloud entitlement in Debug: ad-hoc signing can't satisfy it and the test host won't launch.
- `OutlineFileBrowserStore.init` loads prefs via `Published(initialValue:)`; a plain assignment fires didSet and runs the forbidden iCloud scan.
- Sidebar rename/trash stay uncoordinated: coordination can deadlock against the open document, and a presenter-observed trash lets autosave resurrect the file.
- The workspace chooser is an async `NSOpenPanel` sheet on the key document window, with Lineform copy; no `runModal()`, no scan before the user accepts.

**Privacy** (`rendering.md`, `app-integration.md`)
- Remote `http(s)` images are never fetched (placeholder); the network-free promise is product, not optimization. Embedded `data:image` decodes on device (ImageIO or system SVG decoder, never a web view), capped at 20 MB / 100 MP.
- The opted-in AI request never justifies fetching anything else; the reply is plain text, never rendered as Markdown or HTML.
- Spell checking uses system `NSSpellChecker` only: no bundled dictionary, third-party service, or network suggestions.
- Announcements: the setting gates the request itself (`checkIfNeeded(isEnabled:)` returns before the fetcher). The feed is hostile input: https-only links, reject (don't strip) control chars and over-length strings, byte cap as bytes arrive, plain `Text`. Keep fetch `nil` (learned nothing) distinct from `[]` (retract); never prune dismissed ids; throttle only the network call; encode/decode round-trip.
- Check for Updates runs only on the writer's choice (never at launch or on a timer), looks up fixed `com.lineform.app`, treats no answer as "couldn't check", offers only a strictly newer version.

**Accessibility** (`app-integration.md`)
- Every reader ink goes through `Theme.readableInk` (AA on the page); `Theme.contrastRatio` is the one production definition.
- A window that blocks the app works without a mouse; the borderless first-launch intro once couldn't become key and stranded VoiceOver and keyboard users.
- No SwiftUI accessibility modifiers on `MarkdownTextViewRepresentable`; its AX value is the document text. Announce transient status instead.
- A hit-tested drawn affordance needs an `accessibilityCustomActions` / `.accessibilityActions` mirror.

**Editor** (`editor-behavior.md`)
- `MarkdownRangeAnalyzer` stays line-local; visible-window highlighting depends on it.
- Only real writes flash "Saved"/"Autosaved"; load and reload call `markSaved`, never `recordWrite`.
- Count app-review engagement from a successful `NSDocument` completion or exact file-presenter readback, never `DocumentSaveStatus.recordWrite`, since the safe write can still fail.
- `LineformDocument.data(for:)` and `recordsSourceSave(for:)` both derive from `writesSourceVerbatim(for:)`; when they disagreed, live reload and background reconcile stopped.
- Decode bytes by validating with `String(data:encoding:.utf8)` then `String(decoding:as:)` (loader and `FileSystemDiskReader` alike), or the BOM is lost on first write.
- Stat for live reload with `FileManager.attributesOfItem`, never `url.resourceValues`, which caches per `URL` and froze reload.
- The spell-check path never calls whole-document `ignoredRanges` or `ranges(in:)`; use `MarkdownSpellCheckRegions` (guarded by `MarkdownSpellCheckPerformanceTests`, run in Debug ~3.6× slower than shipping).
- `activeWindowPayload` casts to `LineformTextView`, not `NSTextView`, or it picks up field editors and the Split preview in rendered coordinates.
- `speechController.stop()` lives in `resetTransientDocumentState()`, so read-aloud stops on every document swap.
- Never infer cancel vs finish from the `AVSpeechSynthesizer` delegate (stop reports finish); `SystemSpeechSynthesizer` filters by utterance, and `FakeSynthesizer` models shipping behaviour.
- Read-aloud leaves `utterance.voice` nil when document language matches `currentLanguageCode()` (nil is the user's choice); `SpeechVoiceResolver` decides, including zh script. iPhone exception (2026-11-24): `prefersBestQualityVoice: true` picks the best installed voice; the Mac never sets it.
- The Spelling and Grammar submenu in `AppCommands` and the hand-added guesses in `menu(for:)` are the only controls; SwiftUI builds neither.
- Text-view key intercepts hook `insertNewline`/`insertTab`/`insertBacktab`/`doCommandBy`, never `keyDown` (breaks IME). Per-keystroke edits use localized `replaceCharacters`, never `applyWholeTextReplacement` or a synchronous re-highlight.
- `MarkdownHeadingEditing` doesn't use `MarkdownHeadingParser.heading(in:)` (nil for `"## "`, causes `# ##` stacking) or per-line `isInsideCodeOrFrontMatter` (quadratic).
- `MarkdownFormattingCommand.apply` aligns its selection to composed-character boundaries at entry, or a split emoji makes `setSelectedRange` raise.
- Table Reformat pads by appending spaces, never `String.padding(toLength:)` (UTF-16 vs Characters truncated cells on disk).
- `MarkdownHeadingEditing.classify` and `MarkdownHeadingParser` accept the same heading shape (≤3 indent; space, tab or EOL after hashes).
- Ordered-list continuation caps markers at nine ASCII digits, matching `MarkdownBlockGrouping`; unbounded, `Int.max + 1` crashed.
- The selection is a highlighter stroke drawn behind text over visible lines only (`HighlighterSelection`), never a text attribute; Select All on 1 MB costs one screenful.
- Table Reformat refuses on `\|` and backticks (it rebuilds rows from the parsed cells, which drop the `\|` backslash) and re-emits delimiter colons from the original row. Every table reader splits cells through `MarkdownTableParser.split` (GFM: `\|` stays in the cell).

**History** (`editor-behavior.md` § History)
- History never writes into the document; the store is in Application Support, empty until a version is kept.
- Normal writing draws no history markers; History mode's receded ink is a temporary attribute, never text storage.
- History-mode steps are undo-disabled (stand-in `UndoManager`) and collapse into one undoable edit on exit plus a version-restore action.
- User edits reach History only via `shouldChangeText(in:replacementString:)`, trimmed by `HistoryUndoCollapse.unambiguousEdit` (iPhone uses the same helper); History's edits run in `performHistoryEdit {}`; binding writes call `noteWholeTextReplacement()`. Untrimmed, one ⌘Z dropped every passage.
- `PassageHistoryText.locate` returns nil without a clear margin (`max(4, 25%)`) between identical occurrences: history may vanish, wrong text is never replaced.
- Prune deletes history only on positive evidence (file in Trash, or folder listable and file absent), off main; a missing volume is not evidence.
- `reloadFromStore()` (Clear History) replaces the engine before leaving History mode, or leaving writes the old history back.
- iCloud History is one record per device per document, merged on read (`HistoryMerge`); only explicit Delete Version writes a tombstone (`noteVersionDeleted`).
- Every History file access goes through `CoordinatedFileAccess`.
- Never fold another device's record into yours; moves move each record under its own name; absence never deletes another's record (only its 30-day `writtenAt`). Moving out of the container reads every record first (`loadForMove`) and keeps the shared folder if any read fails.

**Change marks** (`editor-behavior.md`, `files-sidebar.md` § Amber dots, `iphone-app.md`)
- Marks (orange, AI ink, amber dots) are display state only: never text storage, undo, or file. Mac `DocumentChangeMarks` in the window's `ChangeMarksStore`; iPhone `OpenDocument.changeMarks`. Drawn only for the length they describe.
- Edits reach marks only through the editor's one edit hook, trimmed by `DocumentChangeMarks.minimalEdit`; untrimmed, Find & Replace wipes every mark.
- A reload's diff runs off main and lands only if no newer reload started and the text still matches exactly. Orange draws under the selection, visible lines only; History and AI review suppress marks.
- Every Lineform write records its bytes (`noteWrite`) after success, or the writer's own save shows a dot; new write paths must call it.
- Records are made lazily, never at launch; the iCloud key-value store is Release-only and off under XCTest; dots computed off main while Files is visible. The kvstore entitlement is Release-only on both apps (regenerate both profiles).

**AI actions** (`editor-behavior.md` § AI, `app-integration.md` § Bring your own AI)
- AI never changes Markdown structure: only `MarkdownStructureMap` prose is sent, every revision and every accept passes `MarkdownStructureGuard`. A new `MarkdownTokenKind`/`MarkdownBlock` case needs a deliberate protection rule (`MarkdownStructureInventoryTests`).
- No network unless connected and the writer chose an action. The exception is the Connect tap: `AIConnectionCheck.verify` sends one fixed prompt before storing the key. `resolvedConnection()` is the only Keychain read, only inside `AIActionController.run`.
- Suggestions stay out of text storage until accepted (`AIReviewTextView` overlay; editor refuses edits while `isAIReviewActive`). Each accept is one undo group via `replaceCharacters`, never `applyWholeTextReplacement`.
- Leaving `.reviewing` by any path collapses the selection to the passage's text end (`collapseSelectionForAI`), or the next keystroke replaces the passage.
- One AI action records History once when the review ends (per changed paragraph); abandon records nothing; a late reply after the text changed is discarded.
- API keys live only in the Keychain (`SystemAIKeychain`, not synchronizable); never UserDefaults, files, or logs.
- Mac drawer and iPhone sheet share `AIConversation` and `AIConversationView`; memory only, gone on close; it only drives `AIActionController`. Prompt words match on device; re-entry only via `restoreReview` / `applyAssumption`.
- Whole-document AI goes through `WholeDocumentAIPolicy` (run ≤1,500 words, confirm above, refuse past `AILimits` before the Keychain read). Wording about what is sent names both cases: selected passage, or the whole document when chosen.

**Rendering** (`rendering.md`)
- Every insertion path writes `MarkdownLineEnding.inForce(at:in:)`, never bare `\n`; it reads only the caret's line.
- Fenced-code tracking uses `MermaidFence.openingMarker`/`isClosingFence`, never a toggle, which misreads notes about Markdown.
- Raw-text trims use `markdownLineTrimCharacters` (whitespace, `\r`, U+FEFF), in both `MarkdownWritingToolsProtection` passes. Never split on `CharacterSet.newlines` (CRLF doubles lines).
- `markdownSourceLines(in:)` is the one splitter: strips `\r` but reports ranges in the original text. Never normalise the document's line endings.
- A leading BOM is skipped like `\r` (range `location` moves past it) in `markdownSourceLines`, heading parser/editing, `LinePrefix`, `frontMatterRange`; never strip it from the text.
- `MarkdownRangeAnalyzer`, the renderer and HTML emitter all carry `(?<!\\)` and BOM handling for code spans and links, or spell checking turns off over prose.
- Line-anchored comparisons on raw text split on `"\n"` only; `getLineStart` also breaks on `\r`, U+2028, U+0085.
- Mermaid orientation flip and type routing are tied to the pinned BeautifulMermaid; re-check when the pin moves. `uprightForMacOS` returns nil, never the unflipped image, on allocation failure.
- `MermaidSource` defines the diagram part; strip front matter at the seam before BeautifulMermaid.
- Bound any number parsed from document text before converting to `Int` (`MermaidPieChart` crashed on `inf`).
- A rendered block's source range takes both endpoints from `lineRanges`, never a recomputed body length (CRLF truncation).
- Math images stay CGImage-backed, or block math exports upside down.
- `MathDelimiters.inlineSpans` and `backslashContentIsMath` are the one detector for `\(…\)`/`\[…\]`; `\]` closes only `\[`.
- Convert to Plain Text leaves code verbatim (unescape only between code spans) and its link patterns exclude `\n`; it rewrites the user's file.
- `LinePrefix` never copies a BOM into continuation, and a list marker needs a following space or tab.
- `MarkdownInlineSyntax` is the one emphasis definition (screen, HTML, read-aloud, conversion, Quick Look): no intra-word underscore, no space-flanked asterisk, no `__bold__`. Consumers try `.image` before `.link`.
- Every inline walk unescapes plain runs between tokens (`inlineMarkdown`, `inlineWithMath`, `inlineHTML`).
- Every inline opener has `(?<!\\)` and plain runs get `unescape(_:)`; never unescape code-span contents or link/image destinations.
- Paths written into `![](…)` go through `ImageLinkRewrite.markdownDestination(for:)`; `ImageResolver` tries the literal path before the percent-decoded one.
- Embedded pictures never rewrite the file: Write folds `data:image` into a layout-only chip (`EmbeddedImageFoldIndex`). Linked ⇄ Embedded only on the writer's choice, one undo step, refused if the line changed.
- Never declare a static CJK `.cascadeList`; CoreText's implicit substitution keeps line heights uniform (`CJKFontFallbackTests`).

**Export** (`export-and-print.md`)
- `com.apple.security.print` stays in both entitlements files, or printing fails.
- Save As → Markdown drives `NSDocument.save(to:ofType:for:.saveAsOperation)`; a raw write detaches the document.
- HTML export drops only `javascript:`/`vbscript:`/`data:text/html` link destinations; never grow it into a sanitizer, leave image `src` alone.
- HTML export is one-to-one with the source: paths and URLs emitted as written; only generated math/mermaid images embed. Special cases mean a non-one-to-one default crept in.
- PDF export goes through `writePDFAtomically`; `NSPrintOperation` truncates the target in place.

**Build config and app shell** (`app-integration.md`)
- `AppIntents.framework` stays linked in the app target (shipped broken once). After build-config changes, check `Contents/Resources/Metadata.appintents` exists.
- No updater, external helper, unsandboxed nested executable, or `temporary-exception` entitlement. `ReleaseResourceTests` checks this and the required Info.plist keys.
- Every nested bundle is signed correctly and the Quick Look appex keeps its own sandbox entitlements; Organizer's Validate App is the gate. Re-validate after adding an extension or binary, or after linking a package into one (Quick Look links `LineformCore` since 2026-12-11).
- The Quick Look appex renders through `LineformCore`'s parsers; don't copy package rules into it. It keeps only its own styling, verbatim math, picture placeholders and the `http`/`https`/`mailto` link restriction.
- Menus `MainMenuIconDecorator` must not touch carry `excludedMenuIdentifier`.
- Main-menu icons are applied to the menu that posts the notification (SwiftUI swaps detached menus); observe both `didAddItem` and `didChangeItem`, guarded by `isDecorating`.
- Document windows stay non-restorable (`isRestorable = false` in `ChromeView.viewWillMove(toWindow:)`); `applicationShouldRestoreApplicationState` does nothing on macOS.
- Mac shared-note pickup keeps notes in `Application Support/Lineform/Shared Notes/`, never the New Lineform Note staging folder, which prunes; once the extension says "Saved to Lineform" the note is the writer's. `MacNoteLibrary` lists that folder so the writer can find the notes again. Staging pruning trashes, never deletes, and skips open files (access dates update lazily).
- Launch and Dock reopen create an untitled document only with no visible windows, no open documents, and no intro to show.
- Default Markdown handler changes only by explicit user action via `NSWorkspace.setDefaultApplication`; `LSHandlerRank` stays `Alternate`, `.txt` excluded.
- Development and QA builds must not pile up duplicate Lineform Quick Look entries in Login Items & Extensions: reuse a stable build location, record the baseline, clean up only task-created copies and registrations, never blanket-reset, and report gaps.

**Localization** (`app-integration.md`)
- Text that renders document content (callout labels, Markdown syntax) is never localized; only chrome is.
- UI strings use `String(localized:)` with English as the key; a bare AppKit literal silently ships English.
- Never localize an enum `rawValue` (persisted identity); add a `title`.
- `MainMenuIconDecorator` gets its language from `Bundle.main.preferredLocalizations`, not `Locale.language.languageCode` (loses `zh-Hans`).
- `Button(someString)` uses the verbatim overload; localize at the definition. `LocalizationSourceSweepTests` checks; allowlist entries need a reason.
- `String(localized:…locale:)` picks a format, not an `.lproj`; per-language tests load `Bundle(path: "<lang>.lproj")`. The 90-character sidebar ceiling holds in every language: shorten the English.

**Tests and verification**
- Put perf-gate fixtures at the worst case, not a convenient one.
- Keep the two test plans' quarantine lists in lockstep (`TestPlanGuardTests`).
- Include `LocalizationSourceSweepTests` and `LocalizationCatalogTests` in every scoped `-only-testing` run; any added string can trip them.
- Never construct an `NSWindow` in the default test plan (crashes the host); use `LineformHosted`.
- The test host is the app, so `applicationDidFinishLaunching` runs every test run: guard outbound calls at the launch call site with `AnnouncementStore.isRunningUnderTests`.
- For manual QA, open files with `open -a "$BUILT_PRODUCTS_DIR/Lineform.app" file.md`; bare `open` may launch an installed release.
- Don't set `applicationIconImage` at runtime.

## iPhone app and shared package

- `LineformiOS` (iPhone only, iOS 26+, portrait except Read and slides) shares the Mac's listing, bundle id and build, and links `LineformCore`. Before changing it, read `docs/architecture/iphone-app.md` (start with § At a glance).
- `Packages/LineformCore` is shared by both apps. It never imports SwiftUI, Cocoa or WebKit, uses AppKit/UIKit only under `Platform/` or `Markdown/Rendering/` inside `#if os(macOS)`, and never depends on the app (`PackagePurityTests`). Rules for access control, strings, render golden and gates: `docs/architecture/shared-package.md`.
- Never link `LineformCoreTestSupport` into `LineformTests` or `LineformiOSTests`.
- iPhone Debug has no iCloud (same as Mac); don't add it. The iPhone editor stays TextKit 1.
- iPhone Files Trash (`FilesStore.trash`) runs off the main thread and is never wrapped in a coordinator of ours: `FileManager.trashItem` coordinates itself through the File Provider, and nesting it in our `.forMoving` claim froze the app (2026-12-28). Rename and moves stay coordinated. `FilesStoreTests` uses `CoordinatingTrashOperations`, which hangs if it is re-wrapped.

## iCloud storage

Ship updates only through the App Store, which replaces the app in place (never tell users to delete and re-drag). Don't run-then-delete local Release/Export or TestFlight copies of `com.lineform.app` while signed into the production iCloud account: macOS may treat it as an uninstall and purge the app-owned container. Details: `docs/architecture/files-sidebar.md`.

## Release Verification Gates (do not weaken)

A signing incident and a workspace-bookmark defect both shipped despite green tests. Before
touching signing, certificates, profiles, or sandbox/bookmark code, read
`docs/postmortems/2026-07-02-launch-brick-and-file-access.md`. Release steps:
`docs/release/app-store-release.md`.

- The signing cert has to be embedded in the app's provisioning profile; a mismatch passes static
  checks but AMFI kills the app at launch (shipped as 1.1.0 build 14; recurred 2026-07-29 from a
  cached profile). After a cert or capability change, dump and read the whole `Entitlements` dict;
  `plutil -extract` on one dotted key silently returns nothing.
- "It launches" is not "it works": before calling a release done, open a real document from a
  workspace folder after a relaunch (a same-session grant hides bookmark bugs). The workspace
  security scope is held by `OutlineFileBrowserStore` for its lifetime; never go back to transient
  start/stop around the scan (the 1.1.1 bug).

## Verification Commands

**What to test (owner, 2026-11-26).** The real failure points are losing or corrupting the
writer's text: save, autosave, reload, files and folders, History, AI edits landing on the right
text, odd input (CRLF, BOM, CJK, NFD), and export. Test those. Don't add tests that pin a design
value (spacing, size, radius, colour, icon, animation end point) or grep app source; design changes
are caught in the owner's simulator review. Thresholds that protect people (AA contrast, 44 pt
targets, Reduce Motion) are fine. Every plan has a 60-second per-test timeout. While building, run
the suites that cover the change; run the everyday plans once before a PR; run release plans only
before a TestFlight or App Store build.

Mac has two plans, `Lineform.xctestplan` and `LineformHosted.xctestplan`; the hosted one holds
tests that host a real `NSWindow` and are load-sensitive. Background and the "regression or
machine state?" recipe: `docs/notes/hosted-test-plan.md`.

Default gate (~1100 tests, what CI and ⌘U run):

```sh
xcodebuild test \
  -project Lineform.xcodeproj \
  -scheme Lineform \
  -destination 'platform=macOS' \
  -parallel-testing-enabled NO
```

Hosted plan: add `-testPlan LineformHosted` before releases touching editor motion,
drawer/inspector presentation, theme or window appearance, reload scroll, or PDF export/print.
Quit Xcode first, since these time sub-second animations and fail under load.

- Keep `-parallel-testing-enabled NO`: AppKit state leaks across parallel runners.
- No signing flags needed; Debug has no iCloud entitlement, so the host signs ad-hoc.
- Don't weaken, delete, or fold hosted tests back into the default plan; their placement was the
  problem, not their existence.
- A hosted failure on a busy or long-running machine is usually machine state; re-run at a
  known-good commit before calling it a regression.
- Any CLI test run can trigger a TCC prompt for Documents access that blocks it. Warn the user
  first, and don't assume an unattended run finished.

iPhone (everyday plan, English unit tests, no UI or perf suites):

```sh
xcodebuild test -project Lineform.xcodeproj -scheme LineformiOS \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=26.5'
```

Add `-testPlan LineformiOSRelease` for the slow suites (German UI accessibility audits,
`PhonePerformanceBudgetTests`, `StylingPerformanceTests`) only before a TestFlight or App Store
build, on a simulator with no leftover test documents. CI only builds iOS tests.

GitHub CI (`.github/workflows/ci.yml`) runs on the `macos-26` runner, whose Xcode is older and
slower at type-checking than a current local Xcode. A failing run emails Carlos on every push, so
keep it green:
- A large SwiftUI `body` or long modifier chain can pass locally and time out type-checking on CI
  ("unable to type-check this expression in reasonable time"). Split it into computed properties
  or `ViewModifier`s (as in `DocumentScreen.swift`); `-Xfrontend -warn-long-expression-type-checking=150`
  locally finds the slow ones.
- The workflow sets `LINEFORM_CI=1` for every test step (job-level `TEST_RUNNER_LINEFORM_CI`;
  a step-level setting missed the LineformCore package step). Tests that depend on
  timing the shared runner can't meet, such as file-presenter delivery, skip that wait when it is
  set; keep the rest of the test running.
- Tests that read `AGENTS.md` should match collapsed whitespace, since the file is re-wrapped.

LineformCore (from `Packages/LineformCore`; use `xcodebuild`, not `swift test`, which may not
compile the `.xcstrings` catalog), then the iOS variant with the simulator destination above, then
the default Mac plan. Run `xcodebuild clean` after changing the package catalog.

```sh
xcodebuild test -scheme LineformCore -destination 'platform=macOS'
```

## Quality Bar

Before calling a change complete, run the commands that prove the claim, read the output, and
report exact pass/fail counts. Say plainly if a manual UI state wasn't exercised.

## Coding Guidelines

- Follow existing patterns and module boundaries; move responsibilities across directories only
  when directly needed.
- Keep edits scoped; avoid unrelated refactors and metadata churn. Don't revert changes you didn't
  make.
- Prefer structured parsing/helpers over ad hoc string manipulation; keep Markdown handling
  structure-preserving.
- Keep app identity surfaces (Finder, Dock, Cmd-Tab, About, App Store Connect, release docs) on
  the same versioned build. The README is not one of them.
- Use focused tests for narrow changes and broader tests for shared behavior.

## Credits

When changing fonts, bundled resources, README copy, metadata or release docs, keep attribution
accurate. Atkinson Hyperlegible Next (SIL OFL 1.1, Braille Institute of America, Inc.; copyright
line "The Atkinson Hyperlegible Next Project Authors") and OpenDyslexic (SIL OFL 1.1, Abbie
Gonzalez, Reserved Font Name OpenDyslexic) are the only bundled fonts. Their license files stay in
`Lineform/Resources/Fonts`, and `Lineform/Resources/FontLicenseReview.md` tracks the bundled set.

## Documentation

Update docs when behavior, workflows or quality gates change.

- `README.md` is user-facing: website, privacy, about, credits, a compact source-build section.
  It carries no download links or badges (the owner's standing decision); a version bump doesn't
  touch it.
- This file holds only always-applicable rules and commands. New feature narrative goes in
  `docs/architecture/*.md`; add a line here only for a new rule that can never be broken.
- `docs/release/app-store-release.md` is the only release runbook. `Lineform/Resources/*.md` holds
  user-facing bundled docs.
- Update the agent skill `skills/lineform` when you change Markdown rendering, change marks/live
  reload, the notes folder, the `lineform` command, or the Shortcuts actions;
  `scripts/check-lineform-skill.sh` (CI) catches drift. The command only adds options, never
  renames or removes.

## Public copy

For PR, marketing or positioning questions, read `POSITIONING_AND_MARKETING.md` (repo root,
untracked, a dated snapshot; re-verify capabilities against current code). Say "free" and
"source-available", never "open source" (PolyForm Shield 1.0.0); say "No AI built in. Connect your
own if you want it.", never "No AI inside"; distribution is Mac App Store only. Never publish a
capability the shipped build can't demonstrate. More: `docs/architecture/product-and-features.md`.
