# Shared package (LineformCore)

Moved from `AGENTS.md` on 2026-12-09 (it was the "Shared package (LineformCore)" section).


`Packages/LineformCore` is a local Swift package (macOS 14 / iOS 26, Swift 6) that
both apps, both Share extensions and the Quick Look appex (since 2026-12-11) link statically; the widget extension does not. Its only dependencies are BeautifulMermaid 1.0.4 and SwiftMath 1.7.3, pinned
exactly as the app pins them (the package commits its own `Package.resolved`; the app target no
longer links the two products directly). It holds Markdown parsing and HTML rendering
(`Markdown/`), the Read/Preview attributed-string renderer, its image, Mermaid, pie and math
providers and the export content (`ExportContent`) (`Markdown/Rendering/`), editing commands (`Editor/`), search and the file tree model (`Search/`), reading
profiles, speech, themes, fonts, palettes, export paper sizes (`ExportPaperSize`) and `LineformDesign` (`ReadingExperience/`), History, save status, the Markdown file codec, the live-reload file watcher, and the file pieces the iPhone app uses (document naming, the save folder, the folder monitor and the autosave planner) (`Documents/`), the AI model,
clients and Keychain (`AI/`), announcements and the update check (`App/`). Its tests live in
`Packages/LineformCore/Tests/LineformCoreTests`. The editor logic both apps share is in the package too:
token scoping (`MarkdownTokenScope`), token styling (`MarkdownTokenStyler`, in `Markdown/Rendering/`
because it writes to `NSTextStorage`), Styled Write's line layout and per-edit check
(`MarkdownWriteLayout`, `MarkdownWriteLineTracker`, `WriteEmptyLineLayout`, also in `Markdown/Rendering/`), `MarkdownSpellCheckRegions`, `MarkdownStructureMap`,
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
