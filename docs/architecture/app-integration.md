# App shell & OS integration

Settings, Mac App Store integration, Check for Updates, App Intents, Quick Look, announcements, and app identity.

Extracted from `CLAUDE.md` so the always-loaded file stays scannable. Content is verbatim —
these are the same load-bearing notes, not a summary. Read this file before changing anything
in this area.

- Settings: **Lineform › Settings… (⌘,)** presents `SettingsModal` (`Lineform/App/SettingsView.swift`) as a **Muse-style in-window modal** (a `MuseModalChrome` light card over a `MuseModalScrim`, close button, Esc/outside-click dismissal), deliberately **not** a native `Settings { }` scene or window, so every modal in the app matches. `MuseModalScrim` (and the presented card, via `View.modalArrowCursor()` / `onContinuousHover`) actively reasserts the **arrow cursor** while a modal is up, so the editor `NSTextView`'s I-beam doesn't linger over the scrim or buttons (suppressing it at the text view was tried and didn't work — the text view's `cursorUpdate` doesn't fire over the on-top modal; the cursor was simply stuck, so it must be re-set over the modal surfaces). `onContinuousHover` alone is **not enough over AppKit-backed controls**: the settings switches and the header's close button swallow the mouse-moved stream, so the stuck I-beam survived on exactly the things you click. Those two surfaces additionally carry `CursorRectView(cursor: .arrow)` (`Lineform/Editor/EditorFloatingControlSupport.swift`) — a zero-hit-test layer whose tracking area is **geometric**, so it keeps reporting under controls layered above it, and which seeds its hover state from the pointer's current position in `updateTrackingAreas` (a tracking area installed while the pointer is already inside sends no `mouseEntered`, so ⌘, under a resting pointer would otherwise keep the I-beam until the user moved). It is deliberately attached to `MuseModalHeader` and the settings rows, **never** to `MuseModalCard` itself: ⌘K's search field shares that card and must keep its I-beam. The menu item lives in `AppCommands` (`CommandGroup(replacing: .appInfo)`) and posts `LineformAppNotification.showSettings` (no payload); the **main** window's `EditorContainerView` presents the modal (main-window matching, not key-window payloads — it still works when a panel like About is key and can't match several windows at once). With zero documents open, the menu item creates a new document first (what ⌘N would do) so ⌘, always works. The card width clamps to the window (`SettingsModal.cardWidth(availableWidth:)`, down to 196pt) and its rows scroll under the pinned header when the window is short (`MuseModalScrollArea`; see "Every in-window card fits a short window" below), so neither a narrow nor a short window clips it. State lives in `LineformSettingsStore` (`Lineform/App/LineformSettings.swift`) — a shared `ObservableObject` backed by `UserDefaults` (`Lineform.settings.*` keys) via `@Published didSet`, **not** `@AppStorage`, mirroring `HiddenFoldersMenuState`; init reads backing storage directly (didSet fires on init assignments) with explicit fallbacks so absent keys yield the intended defaults. Three sidebar/launch prefs (plus Automatic Dark Mode, below, and the announcements and default-app rows): **Show sidebar on launch** (default on — a deliberate change from the old always-closed-on-launch behavior; seeds `EditorContainerView.isShowingOutline` at window construction, governing new windows only); **Allow root folders to expand and collapse** (tri-state, default nil/adaptive: `allowRootFolderCollapseChoice` is nil until the user touches the toggle, and the effective behavior — `LineformSettingsStore.effectiveAllowRootFolderCollapse(choice:iCloudRootVisible:)` — adapts: with no explicit choice, a lone Workspace root (iCloud unavailable or hidden) auto-locks open since one section has nothing to collapse against, so the EFFECTIVE default is off on Debug/signed-out Macs and on when iCloud shows; an explicit choice is persisted and always wins, and clearing it to nil `removeObject`s the key so a reset actually sticks. The "iCloud root visible" input is `OutlineFileBrowserStore.lastKnownICloudAvailable` — a **persisted** last-known fact every iCloud scan records (`Lineform.outline.lastKnownICloudAvailable`, optimistic true when never recorded) — NOT live root state, which is `.unavailable` until the deferred Files-tab scan and would flash locked geometry on first tab reveals; `ICloudSettingViewModel` seeds from the same persisted fact so the Settings toggle and sidebar agree from frame one. Locked geometry: locking only hides the root's disclosure chevron — the chevron slot is **always reserved** so root/file/folder icons stay pinned to the shared sidebar icon column (`OutlineSidebarView.sidebarIconColumnLeading`, 24pt) whether or not a chevron is drawn (no section left-shift on lock; the older `filesLockedDescendantShift` reclaim was removed when the sidebar adopted the unified icon column in the 2026-07-17 nav cleanup). The whole root header — chevron, icon, title — is the collapse click target, not just the title); and **Show iCloud in sidebar** (a **hide-only** persisted toggle that never writes to or deletes anything in iCloud Drive; hiding is render-only, so a live Files tab still scans/watches the container as usual — trivial cost since the folder must be empty to hide, and deliberately simpler than gating the store on the setting). The settings store is **injected down the view tree** (`EditorContainerView` → `OutlineSidebarView` → `OutlineFileBrowserView`, defaulting to `.shared` in production) so tests isolate it on their own defaults suite; the two sidebar prefs apply **live** via observation (no notification plumbing), composed through pure, tested helpers `OutlineSidebarView.iCloudRootVisible` / `rootDisclosureVisible` / `rootIsCollapsed`. The iCloud toggle is gated by `ICloudFolderProbe` (behind the `ICloudFolderProbing` protocol, read-only, resolves the container via the same `lineformICloudDocumentsURL` helper the sidebar uses, and checks emptiness with `OutlineFileBrowserStore.documentsFolderIsEmpty` — **conservative**: hidden/dot-folder content counts as non-empty regardless of the Show Hidden Folders setting; top-level-only scan since directories count regardless of contents; run **off-main** in a `Task.detached` fired only from the modal's `.task`) surfaced as an inline **"Checking…"** note through `ICloudSettingViewModel` (caches the last-known status across opens; latest-wins generation guard on refresh): the row is **always visible** — when iCloud is unavailable (Debug / not signed in) it renders disabled with "iCloud is not available on this Mac." (hiding it entirely read as a missing feature) — and the toggle is otherwise disabled only to block turning **off** a non-empty folder; re-showing a hidden root is always allowed (`ICloudSettingViewModel.isToggleDisabled(currentlyShown:)`), so a user can never get stuck unable to bring iCloud back. This preserves the iCloud-laziness invariant: the probe is self-contained, touches no window's `OutlineFileBrowserStore`, and never runs at launch/construction. Hosted editor motion tests inject an isolated store with `showSidebarOnLaunch=false` so the default-open sidebar doesn't perturb their geometry.
- Settings ▸ **Workspace Folders** (2026-11-27): after Show iCloud in sidebar, the switch (note: "Show folders from Dropbox, Google Drive, OneDrive, Nextcloud, a server, or any folder on your Mac."), then while on one row per folder ("Notes · Dropbox", × with "Remove Notes" for VoiceOver) and an **Add Folder…** link-style button opening the native sheet `NSOpenPanel` (`WorkspaceFoldersSettingsRows`, details in `files-sidebar.md` § Workspace Folders). The adaptive collapse default now counts visible roots (more than one → collapsible).
- Settings ▸ **Clear Version History** (2026-11-12; renamed from Clear History 2026-11-24 so it never sounds like it deletes documents; since 2026-11-27 in its own last group, with space above instead of a divider, and its button red / `.destructive`): a row whose `.bordered` `.small` **Clear…** button (matching Make Default, with the same `CursorRectView`) opens a destructive confirmation alert — Cancel is the Return default, as for sidebar Delete. Confirming calls `SettingsModal.clearHistory(store:)` → `DocumentHistoryController.clearAllHistory(in:)`, which empties the History store and refreshes every open editor (see `editor-behavior.md` § History). Document files are never touched.

**iCloud setting behavior (2026-08-13):** **Show iCloud in sidebar** is always allowed whenever iCloud is available, including when the Lineform iCloud folder has files: hiding it changes neither the files nor their availability in a native Save panel, so an emptiness gate only traps the user in the on state. When it is off, File ▸ Save / Save As for an untitled tab proposes the workspace folder, or the user Documents folder if no workspace exists, instead of Lineform iCloud. This is only an initial location — a writer can still explicitly choose iCloud. Untitled tabs also keep their `NSDocument` change count clear while typing, so AppKit cannot auto-save or show a save panel; `DocumentTab.hasUnsavedWork` and `WindowCloseController` retain the user-initiated Save / Don't Save / Cancel close flow. Existing files continue to use native autosave.

- **Automatic Dark Mode (2026-11-12)**: the first Settings row, **on by default**. While the Mac is in Dark Mode (including Auto appearance at night), the editor and Read/Split preview draw every light theme with the **Quiet** theme's page and ink; font, size, spacing, column and every other profile field stay the preset's own. Quiet and Night are already dark and are left alone. Since next round Build 1 the decision follows the DRAWN page: a light page tint maps to Quiet too (the tint is cleared for display), a Quiet or Night tint is already dark, and high contrast now means pure black or white ink on the page as it is, so it maps like its theme. The swap is **display-time only**: `ReadingProfile.displayProfile(automaticDarkMode:systemIsDark:)` returns a copy, and `EditorContainerView.displayProfile` feeds it to `currentTheme` (and so to window chrome, the sidebar's `usesDarkChrome`, and modals) and to the editor/preview representables. The stored profile is never rewritten, so the reading-experience picker still shows the user's theme and Light Mode restores it with no state to undo. **Export and print deliberately keep `readingProfileStore.activeProfile`** — a PDF must not come out dark because the Mac happened to be in Dark Mode. System appearance comes from `SystemAppearanceMonitor` (KVO on `NSApp.effectiveAppearance`), which is only correct because Lineform never sets `NSApp.appearance`; window `effectiveAppearance` and SwiftUI `colorScheme` report the theme the window was FORCED to, not the system setting, so they can never answer this question. Setting `NSApp.appearance` anywhere would silently break the feature. Note for QA: launching with `-AppleInterfaceStyle Dark` no longer changes `NSApp.effectiveAppearance` on macOS 27, so verify by switching the system appearance.
- Modal visual language (`MuseModalChrome` / `MuseModalCard` / `MuseModalScrim` in `Lineform/Editor/EditorChromeAndControls.swift`): the in-window modals — Settings, Connect Your AI and ⌘K Jump to File — render a **card over an atmospheric field**, per a Paper design whose hex stops are asserted literally in `EditorDisplayModeTests` (the effect lives in a ~10-value range, so a well-meaning "rounding" flattens it). The **field** is three layers: a vertical base wash, plus two 20% diagonal washes crossing TL→BR and BL→TR whose overlap is where the soft corner shading comes from — laid at `MuseModalScrim.fieldOpacity` (0.90) over a within-window `NSVisualEffectView` blur, so the page survives only as a faint ghost. The blur's appearance **follows the field**, not the window: a light blur under the dark field glows through the 10% the field doesn't cover. The **card** is a vertical wash with a 1pt outline. Light: field `#FFFFFF→#F1F7FF`, diagonals `#F4F4F4→#D5D5D5`, card `#FFFFFF→#F1F1F1`. Dark: field `#313030→#121212`, diagonals `#2C2C2C→#121212`, card `#313131→#202020`. The light **base wash** additionally follows the reader theme's hue (`MuseModalScrim.fieldGradientColors(for:usesDarkChrome:)`, threaded as `themeID` beside `usesDarkChrome`): Original keeps the design's cool `#FFFFFF→#F1F7FF`, Paper wears a warm `#FEFDFA→#FBF6ED`, Calm a cool-green `#FAFEFC→#ECFAF2`. Only the **hue** moves — all three bottoms sit at the same ~0.966 relative luminance and the same tint magnitude, so the field never reads lighter or heavier when the theme changes (asserted in `EditorDisplayModeTests`); the tops step off pure white by roughly a quarter of the bottom's deviation, enough to carry the hue through the whole field without reading as a color. The diagonal washes and the card stay **neutral** in every theme — the hue lives in one layer, so a new theme means one pair of stops, not three. Two things these stops are easy to get wrong. First, they are the **base** wash and only ~58% of their chroma reaches the screen (`0.64 × base` after the two neutral diagonals, then `× 0.90` field opacity over the blurred page), so channel separation has to be authored **wide**: Calm's first pass put green 3/255 above blue, which arrived as ~1.7/255 — measurably not-blue, visibly gray — and now leads by 8 with red trailing blue, so it reads as mint rather than as a slightly-off neutral. Screen-verified composited feet: Original `#F2F4F8`, Paper `#F6F3EF`, Calm `#EFF6F2`. Second, the field keys off `Theme.chromeTintID`, **not** `Theme.id`: high contrast deliberately strips theme color from the page, but `Theme.theme(for:)` keeps the user's `themeID` so the theme picker still shows their pick, so keying off `id` would tint a surface that is supposed to be neutral (`Theme.usesThemeTintedChrome` is false only for the high-contrast theme). Both appearances share **one** outline (⌘K's `black 0.08` / `white 0.14`) — the two modals must never carry different outlines. ⌘K formerly hand-rolled a copy of this recipe, which is exactly how the two drifted apart; it now goes through `museModalCard` with `padding`/`usesDarkChrome` parameters, and a modal needing different chrome should add a parameter rather than a second copy. `usesDarkChrome` is **threaded** from `currentTheme` into the scrim, the card, and Settings' text colors — never read from `@Environment(\.colorScheme)`, the same rule the sidebar is documented against; a test asserts the light and dark text colors differ so an environment read fails loudly instead of rendering invisible text. The All-Files search results page is deliberately **excluded**: it is a full-bleed opaque page, not a floating card.

- **Updates and distribution:** Lineform ships only through the Mac App Store, which owns installation and updates. The app has no self-updater and no alternate package, and release notes live in App Store Connect. Its only update UI is **Lineform ▸ Check for Updates…** (see **Check for Updates** below), which only reads the App Store's version number and, if the writer asks, opens the App Store page — installing stays the App Store's job. Do not add an app-managed updater or a second distribution path. `ReleaseResourceTests` guards the absence of updater metadata and temporary-exception entitlements; `docs/release/app-store-release.md` is the only current release procedure.

- Standard macOS About panel showing `V1.7.3` (`AppMenuConfiguration.aboutVersionDisplay`, asserted by `AppCommandNotificationTests`). This is a HAND-MAINTAINED literal, not derived from `MARKETING_VERSION` — it silently drifted and shipped as `V1.2.0` while the app was 1.3.0 (caught 2026-07-25), then drifted to `V1.6.1` during the 1.7 bump (caught 2026-09-05). Bump it, and the test, in the same change as any version bump.

- **Main-menu SF Symbol icons** (`Lineform/App/MainMenuIconDecorator.swift`, installed from `LineformAppDelegate.applicationDidFinishLaunching`): every row in every menu carries a glyph, matching Apple's own iconed menus on macOS 26. This is an **AppKit pass over `NSMenu`, not SwiftUI `Label`s in `AppCommands`** — SwiftUI only owns the items we declare, while Undo/Redo, Cut/Copy/Paste, Services, Hide/Quit, Minimize/Zoom, the Window menu and AppKit's injected **Writing Tools** and **AutoFill** submenus never pass through `Commands`. Partial coverage is worse than none: a File menu where our rows have glyphs and the inherited ones don't reads as broken, so the whole bar is decorated in one place. Two lookup tables: `symbolsByAction` keyed by selector (stable and localization-proof — used for every standard AppKit item) and `symbolsByTitle` keyed by `normalizedTitle` (lowercased, trailing ellipses/periods stripped, app name removed) for SwiftUI's command items, which all share one private action and expose no other handle. Unmapped rows are deliberately left bare rather than given a filler glyph. The menu bar's own top-level row is skipped (Apple's apps don't icon it, and an image there spreads the titles). **The load-bearing part is *when* decoration runs.** A launch pass plus `didBeginTracking` is not enough: SwiftUI builds a replacement menu for `CommandMenu("Format")` **detached**, fills it, and only then swaps it in — so a walk of `NSApp.mainMenu` at that moment decorates the *outgoing* menu while the fresh bare one is what gets drawn. The symptom was Format alone rendering iconless while its `NSMenuItem`s provably had images set. The fix is to decorate **the menu that posted the notification**, which requires the selector-based observer (`MenuNotificationObserver`) — the block-based API can't hand a non-Sendable `NSMenu` into a main-actor closure. **`didAddItem` alone turned out to be insufficient (fixed 2026-07-26).** When a `CommandMenu` is about to open, SwiftUI now updates its EXISTING items in place instead of inserting fresh ones, and that update clears `image`. No `didAddItem` fires for an in-place update, and it lands after `didBeginTracking`, so Format regressed to drawing bare on every row — verified by rebuilding an older commit, and by `LINEFORM_DUMP_MAIN_MENU=1` showing every Format row holding an image two seconds after launch that was gone by the time the menu drew. `didChangeItem` is therefore observed too, despite being the notification our own writes post: an `isDecorating` re-entrancy guard swallows the round trip, and the identity check means a settled row is never written twice. `MainMenuIconDecoratorTests` pins both halves — that a cleared icon is re-applied, and that decoration does not recurse through its own notifications. Images are cached per symbol name so the repeated passes (one per inserted row) settle into a pointer comparison. Verification: `MainMenuIconDecoratorTests` asserts every symbol name resolves via `NSImage(systemSymbolName:)` — a typo fails silently and just renders a bare row, and this test caught two non-existent names on first run. To re-check the mapping against what AppKit and SwiftUI actually build, launch with `LINEFORM_DUMP_MAIN_MENU=1` (run the binary directly, not `open`) and read the stderr dump of title / selector / resolved symbol / whether an image is actually applied, where unmapped rows print `MISSING` and undecorated ones print `NO IMAGE` (resolution and application are different failures — the 2026-07-26 regression resolved perfectly and applied nothing).

- **macOS 27 SwiftUI menu symbols:** macOS 27 hides symbol images in most SwiftUI menus by
  default. The app-wide main menu is unaffected because `MainMenuIconDecorator` assigns AppKit
  menu-item images directly. The Files row context menu is intentionally iconed object/destination
  vocabulary, so its action group explicitly uses `.labelStyle(.titleAndIcon)`. Keep that override
  scoped to that menu; do not globally force symbols back into every SwiftUI menu.

- **Window-menu ownership:** add **New Window** with `CommandGroup(before: .windowList)`, never a second `CommandMenu("Window")`. `DocumentGroup` already supplies AppKit's native Window menu while a document is open; declaring another top-level menu with the same title leaves two Window menus in the live menu bar. The placement keeps New Window anchored in the system menu and leaves that route available when the last document closes.

- **Edit-menu singleton cleanup:** SwiftUI can inject **Start Dictation…** and **Emoji & Symbols** more than once while rebuilding a `DocumentGroup`'s reactive command tree (live-menu dump: two and three copies respectively). `MainMenuIconDecorator.removeDuplicateSystemSingletons` collapses only the duplicate public selectors `startDictation:` and `orderFrontCharacterPalette:`, preserving the first framework-owned item in full. Do not generalize this to duplicate titles: repeated wording can represent distinct commands, and title matching would break localization.

- App icon presentation is driven by the Icon Composer source `Lineform/Resources/AppIcon.icon` (built via `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`), which Xcode compiles into both the Tahoe dynamic icon in `Assets.car` and a correctly-inset legacy `AppIcon.icns` fallback for older macOS. The `.icon` art is intentionally full-bleed; Xcode bakes the standard macOS margin into the generated sizes, so do not drop full-bleed PNGs straight into an `.appiconset` (they render oversized on pre-Tahoe Macs). `Lineform/Resources/IconSource/*.png` holds flattened appearance previews of the same design for reference only. Do not set `NSApplication.shared.applicationIconImage` at runtime unless there is a proven platform bug and a regression test/release note covers it.

- **Automation and file opening:** there is no bundled command-line tool or installer. Finder, `open -b com.lineform.app <file>`, the Claude Code hook in `docs/agent-hooks.md`, App Intents, and the app's own Open command all enter through Launch Services and receive the appropriate sandbox grant. Do not add an external helper or unused App Group entitlement.

- **Default Markdown app suggestion (2026-09-04):** Lineform declares `.md` and `.markdown` as one editable Markdown document type in `Info.plist`, but it keeps `LSHandlerRank` at `Alternate` and changes the user's preferred handler only after an explicit **Make Default** action. `DefaultMarkdownAppStore` records the first real `.md`/`.markdown` open or save and snapshots that fact at process launch, so the quiet bottom-corner invitation cannot appear during the first session; it becomes eligible on the next launch, appears once, and **Not Now** resolves it permanently. `.txt` is intentionally excluded. Settings always carries the durable **Default Markdown app** row, whether or not the one-time invitation was dismissed. Both surfaces call AppKit's public `NSWorkspace.setDefaultApplication(at:toOpen:)` API through `SystemMarkdownDefaultApplicationHandler`; there is no helper, installer, entitlement, Finder automation, or launch-time filesystem scan. Status is re-read from Launch Services whenever Lineform becomes active because Finder or another editor can change the default while Lineform is away. The card is an overlay inside `editorShell`, mutually exclusive with `AnnouncementCard`, so it does not become a full-width top row that recolors the translucent toolbar.

- **Cold launch and Dock reopen own a Lineform window (2026-09-05):** on macOS 15 and later, the `DocumentGroup` scene uses `.defaultLaunchBehavior(.suppressed)` so SwiftUI never presents its generic Open browser while launch routing settles. `LineformAppDelegate` then gives Launch Services a short 250 ms delivery window before calling `FirstLaunchIntroPresenter.openColdLaunchDocumentIfNeeded()`. That grace period is intentional: a Finder/file-intent launch can deliver its document after `applicationDidFinishLaunching`, and creating New on the next runloop still wins that race and strands the requested file behind an extra Untitled window. The helper creates a normal untitled editor only when no document arrived and the first-launch intro is not showing. macOS 14 retains the unmodified document scene because `SceneLaunchBehavior` is unavailable there, while the same guarded helper supplies the normal editor when SwiftUI leaves no document. The scene availability branch uses explicit `return` statements; this disables `SceneBuilder` for that property and permits the macOS 15 modifier to coexist with the macOS 14 return type. When Lineform remains running after its last document window closes, `applicationShouldHandleReopen` likewise creates a normal untitled document and returns `false`, preventing `DocumentGroup` from substituting its generic Open browser. It does so only when there are no visible windows and `NSDocumentController.shared.documents` is empty; an existing minimized or hidden document defers to the system so it returns without gaining a duplicate untitled document. Do not replace the shared document controller — `PlatformDocumentController` owns SwiftUI's document plumbing. Never perform a directory scan from either launch path. **Launch never restores the previous session (2026-11-17).** Every document window is made non-restorable in `ChromeView.viewWillMove(toWindow:)` (`isRestorable = false`), so Quit and Keep Windows, the system "Close windows when quitting" setting turned off, a relaunch after restart/login, or an app killed by an update all start with a fresh Untitled window. The earlier `applicationShouldRestoreApplicationState` delegate method was a no-op — it is not an `NSApplicationDelegate` method on macOS, so it was never called and TestFlight builds reopened the last document. Reproduce with `defaults write com.lineform.app.debug NSQuitAlwaysKeepsWindows -bool true`, open a file, quit, relaunch (then `defaults delete` the key). Folder selection belongs only to the explicit Files-sidebar **Choose** action, while Finder double-click and file intents remain the routes for opening a specific file directly.

- Apple Shortcuts / App Intents (2026-07-18): two local-first App Intents in `Lineform/App/LineformAppIntents.swift` — **New Lineform Note** (a `text` parameter → opens a note pre-filled with it) and **Open in Lineform** (an `IntentFile` → opens that Markdown/text file) — registered via `LineformAppShortcuts: AppShortcutsProvider` so they appear in the Shortcuts app, Spotlight, and Siri with no user setup. Because Raycast can run any Apple Shortcut, this also covers Raycast (no separate extension). Both are foreground intents (`static let openAppWhenRun = true`) and open through Launch Services targeting `Bundle.main.bundleURL` (`NSWorkspace.open(_:withApplicationAt:configuration:)`) so a `.txt` can't open in TextEdit and a user-picked file gets a Powerbox grant like a Finder double-click — **no new entitlement** (`user-selected.read-write` already covers the picked-file read). "New note" **stages** the text into the app's OWN container (`Application Support/Lineform/ShortcutNotes/`, always sandbox-writable; a note untouched for 7 days is moved to the Trash, never deleted outright, because macOS updates access dates lazily and a note still open can look untouched; the prune runs off the main actor after the note is staged and skips every file open in a tab or document), named by `DocumentNaming` and written with `SharedNotePickup.writeNew` (coordinated, exclusive: the same rules as every other new note; until 2026-12-11 it had its own 40-character namer and a check-then-write that could replace a file) and opens it as a real autosaving document the user can Save As anywhere; a truly untitled `DocumentGroup` document cannot be created pre-filled. **Swift 6 gotchas (build-blocking):** the `AppIntent` `title`/`description`/`openAppWhenRun` requirements must be `static let` (a `static var` trips strict-concurrency "nonisolated global mutable state"), and `@Parameter(... supportedContentTypes:)` on an `IntentFile` is macOS 15+ — omitted here since the deploy target is 14. The build runs `ExtractAppIntentsMetadata` automatically (no pbxproj phase needed) and emits `Contents/Resources/Metadata.appintents` — **but only if `AppIntents.framework` is explicitly LINKED in the app target's Frameworks build phase.** `import AppIntents` alone is not enough: without the link, `appintentsmetadataprocessor` prints "Metadata extraction skipped. No AppIntents.framework dependency found," no `Metadata.appintents` is produced, and the Shortcuts/Spotlight/Siri actions silently never register (this shipped broken until the framework was added). The intent filename sanitizer rejects only characters a filename cannot carry and preserves non-ASCII scripts; do not regress to an ASCII allowlist. Verify after any build-config change that `Contents/Resources/Metadata.appintents` exists in the built app. No AppIntents *extension* target — the intents live in the app target and run in-process on the main actor.

- **Note actions on the Mac (next round, Build 7, 2026-11-27).** The iPhone's four note actions — **Add to Lineform Note** ("Add to Note"), **Get Note Text**, **Find Notes**, **Open Lineform Note** ("Open Note") — with the same type names, titles, parameters, short titles, icons and phrases (`Lineform/App/LineformNoteIntents.swift`; phrases in the shared `AppShortcuts.xcstrings`; six App Shortcuts of the ten allowed). `LineformNoteEntity` ("Lineform Note") has the iPhone's id shape, root plus path inside it: `icloud:Folder/Note.md` or `workspace-<UUID>:Note.md`, where the UUID is the Workspace Folder's stable `WorkspaceFolder.id`, so ids survive folders being added, removed, renamed or moved. Its subtitle is "iCloud" or the workspace's name. **`MacNoteLibrary`** (`Lineform/App/MacNoteLibrary.swift`) is the Mac file source: the iCloud folder through `OutlineFileBrowserStore.lineformICloudDocumentsURL` (nil in Debug, which has no iCloud entitlement) plus every Workspace Folder while the switch is on, each resolved from its bookmark like the sidebar (`resolveWorkspaceBookmark`; one that does not resolve has no notes). Workspace scopes are taken by `MacNoteLibrary.open` and given back when the action ends (`Access.close`); the sidebar holds its own. It scans with `OutlineFileScanner` (iCloud placeholders by their real names, never `.Trash`), never lists a staged New Lineform Note (`Application Support/Lineform/ShortcutNotes/`), and an id with `..`, an empty path, an unknown root or a non-note resolves to nothing. **Add never writes behind an open tab** (`FileIdentity` via `EditorTabStore.locate`): the window's on-screen tab takes it through its editor as a binding write (one ⌘Z, autosave writes it; `NoteIntentEditorBridge`, installed by `EditorContainerView`), refused — nothing written, "couldn't add" — while an AI request runs or is under review, in History mode, or while an input method composes (`NoteIntentEditRefusal`); a clean background tab's file gets one coordinated append and the tab takes the result, marked saved; a background tab with unsaved edits gets the text in memory; otherwise it is one coordinated read-and-write of the file. The append rule is the package's `NoteTextAppend` (both apps): its own line, the file's line endings and BOM kept, and the bytes that landed recorded with `MacChangeMarks.records.noteWrite` (no dot, no orange). Get returns an open tab's text (unsaved edits included), otherwise the file's (`FileSystemDiskReader`). Find's "Search Contents" reads like cross-file search (`CrossFileSearchFileReader`), open tabs' text standing in for their files. Open Note goes through `LineformShortcutSupport.openInLineform`. **Cold launch:** Add, Get, Find and the note query mark `ColdLaunchIntentGate.backgroundActionStarted`; the launch's Untitled check then does not run. A plain launch is active by the 0.25 s check and opens as before; a launch that is neither active nor running a background action polls for up to 3 s and then opens anyway. **Spotlight** (`MacSpotlightIndex`, the iPhone's rules): title and location only, never text, macOS 15+ (`IndexedEntity` is conditional on 15; the deploy target is 14), refreshed 2 s after activation, a Workspace Folders change, the open document's file changing, or an Add; the first refresh in a process replaces all, later ones send only the change; installed from `applicationDidFinishLaunching` behind `AnnouncementStore.isRunningUnderTests` and inert under XCTest. Tests: `MacNoteIntentsTests` (temp folders only).
- **Quick Look extension**: a bundled app extension (`LineformQuickLook.appex`) that renders Markdown files with formatted previews in Finder (Space bar) and Spotlight. Implemented as a view controller-based extension (`PreviewViewController` in `LineformQuickLook/QuickLookPreviewProvider.swift`) using `QLPreviewingController` from `QuickLookUI`. Renders Markdown **directly to an `NSAttributedString`** with a custom lightweight converter (`QuickLookMarkdownRenderer`, which reads the document through `LineformCore`'s parsers — `markdownSourceLines`, `MermaidFence`, `MathDelimiters`/`MathBlockFence`, `MarkdownInlineSyntax`, `MarkdownFrontMatter`, `MarkdownReferenceDefinition` — since 2026-12-11, when the target started linking the package like the Share extensions; it hand-mirrored them before, ~400 lines kept in step by agreement tests; the appex grew by the package and its SwiftMath resource bundle, as the Share extension did; headings, code blocks, lists, blockquotes, inline formatting, links, horizontal rules) shown in a read-only `NSTextView` — there is **no HTML string and no web view**, so no script/HTML injection surface. Link runs are restricted to `http`/`https`/`mailto` schemes (`styledToken`) — a preview in Finder/Spotlight never makes `file://` or arbitrary-scheme links from doc content clickable. Images render as their **alt text**: the appex has no access to the document's folder and never fetches a remote URL, so there is nothing to draw. **Math** (`$…$`, `$$…$$`, `\(…\)`, `\[…\]`) renders as its LaTeX **source, verbatim** — the appex links no typesetter — detected by the app's own `MathDelimiters.inlineSpans` (a hand-mirror, `mathRanges`, from 2026-11-12 to 2026-12-11); display blocks stay on their own lines, and paragraph text is inline-formatted one source line at a time, matching the app's line-local pass. See `rendering.md` ("Backslash math delimiters"). Its `.image` pattern must stay ordered before `.link` — see `rendering.md` for why omitting it left a stray `!` in the preview. The file is read AND rendered off the main actor (`QuickLookPreviewText`; 2026-12-11 audit: nothing capped it and a 50 MB log stalled the preview). Two caps: the read stops at `maximumReadBytes` (room for a picture as large as the app decodes, `EmbeddedImageData.maxDecodedBytes`, as base64, plus the text), and the rendered text stops at 1 MB (`maximumRenderedBytes`, the cross-file search cap) measured AFTER base64 picture payloads are elided — the renderer never shows a payload, so a document exported with a screenshot still renders formatted with its placeholder. Over the cap the beginning is rendered, cut at a line break, with a "Preview truncated" line. A first cut capped file bytes and showed plain text, which turned every export with a base64 screenshot into raw text. A file cut at the read cap decodes as UTF-16 when it starts with a UTF-16 byte-order mark. The appex carries SwiftMath's resource bundle (~7 MB) it never reads, because LineformCore links SwiftMath; removing it with a script phase collides with Xcode's own copy of the bundle under user-script sandboxing, so it stays. The extension is sandboxed with read-only file access (`LineformQuickLook/LineformQuickLook.entitlements`). Its `CFBundleVersion`/`CFBundleShortVersionString` track the app via `$(CURRENT_PROJECT_VERSION)`/`$(MARKETING_VERSION)` (the QuickLook target sets both build settings), since an embedded extension's version must match the parent app. Bundle identifiers: `com.lineform.app.quicklook` (Release) and `com.lineform.app.debug.quicklook` (Debug), both prefixed with the parent app's identifier as required for embedded extensions. The extension is embedded in the main app via a "Embed Extensions" copy files build phase.

- **Share extensions (2026-12-01; spec `docs/superpowers/specs/2026-12-01-send-to-lineform-design.md` §1–2).** Lineform is in the share sheet on both platforms: `LineformShareMac` (embedded in `Lineform.app/Contents/PlugIns` by the "Embed Extensions" phase; `com.lineform.app.share`, Debug `com.lineform.app.debug.share`) and `LineformShareiOS` (embedded in the iPhone app by "Embed Foundation Extensions"; `com.lineform.app.share`). Both link `LineformCore` and compile `LineformShareShared/ShareNoteSaving.swift` by reference; each has its own `ShareViewController` (AppKit / UIKit) and its own sandbox entitlements.
  - **No compose sheet.** The note is written FIRST (`ShareNoteSaving.save`, off the main thread), and only then does the small box appear: "Saved to Lineform" under an SF Symbol `checkmark` on the system material in the system font (Dynamic Type on iPhone), about 1 s, then `completeRequest`. A failure shows "Couldn't save", one line of why (`SharedNoteError.reason`, package strings), and OK; it never closes by itself. VoiceOver: the result is announced; with VoiceOver on, the iPhone box waits for the announcement to finish (5 s at most) and the Mac's stays 3 s. The box is custom (no public API for Apple's "Copied" HUD), so it is in `custom-ui-register.md`. Strings: "Saved to Lineform" and "Couldn't save" are in each app's catalog (referenced into each appex's Resources, the widget pattern); the reasons are in the package catalog, all six languages.
  - **What it accepts** (`NSExtensionActivationRule`, a predicate in each `Info.plist`): every attachment must conform to `public.plain-text` or `net.daringfireball.markdown`, or be a URL that is not a file URL. Images, PDFs, HTML and anything mixed with them never offer Lineform. A shared file becomes its own note from its bytes (UTF-8 exactly as stored via `MarkdownFileCodec`, or UTF-16 with a BOM; the original is only read); text becomes one note; a web link on its own becomes `# <page title>` + the link (or just the link without a title); a link beside text is appended unless the text already holds it.
  - **Writing** is `SharedNoteWriter` (LineformCore): Lineform's iCloud folder (`iCloud.com.lineform.app/Documents`) when the ubiquity container resolves, else the app group's `Shared Notes/`; named from the first line by `AutosavePlanner`/`DocumentNaming` (iCloud placeholders count as taken); a coordinated `.withoutOverwriting` write, retried with the next free name on a last-moment clash; the text's exact UTF-8 (BOM and CRLF kept). Empty text is refused. Tests: `SharedNoteWriterTests`.
  - **App groups.** Mac: `TV4QZT7A7X.com.lineform.app` (re-added to both app entitlement files; the App ID and profiles already carried it). iPhone: `group.com.lineform.app` (already on the app). `SharedNoteLocations.appGroupIdentifier` is the one definition.
  - **Entitlements.** Release: iCloud (CloudDocuments, `iCloud.com.lineform.app`) + the app group (Mac adds sandbox, user-selected read-only and its application identifier). Debug: the app group only, never iCloud, so every Debug share lands in `Shared Notes/`. No kvstore entitlement: the extension never writes change-mark records (below).
  - **Mac pickup** (`MacSharedNotePickup`, installed from `applicationDidFinishLaunching` behind `isRunningUnderTests`, run on every `didBecomeActive`, skipped while the first-launch intro shows): off main, notes in `Shared Notes/` are MOVED into `Application Support/Lineform/Shared Notes/` (`MacSharedNotePickup.keptNotesFolder`) so they are never opened twice, each recorded with `MacChangeMarks.records.noteWrite`, then opened as tabs the writer can Save As anywhere. That folder is never pruned: after "Saved to Lineform" the note is the writer's. Do not move them into the New Lineform Note staging folder: until 2026-12-11 they went there and were permanently deleted 7 days after the writer closed the tab without Save As (`MacSharedNoteKeepingTests`). `MacNoteLibrary` lists the folder as its own root (`shared`, shown as "Shared Notes"), so Find Notes, Open Note and Spotlight reach these notes; the sidebar does not show it. Once, on the first pickup after 2026-12-11, every note left in the staging folder moves into the kept folder (`rescueStagedNotesOnce`): nothing marks which staged notes came from a share, and keeping a New Lineform Note is harmless where pruning a shared one is not. A note open in a tab is skipped and the rescue retries until none is left. A source is deleted only after its copy is written; a note that cannot be read or written stays for the next activation.
  - **Change marks.** The extension cannot reach the app's change-mark records (they live in the app container). A note it wrote straight into iCloud is noted in the app group's ledger (`Shared Notes/.marks/`, `SharedNoteMarkLedger`, one small JSON file per note: path + the 12-byte hash). On activation the app drains it: a note whose current bytes still hash to what the extension wrote gets `noteWrite`; a changed or deleted note is just dropped; a note not downloaded here is kept for a later try (30 days). A brand-new note has no last-seen record, so it never shows a dot before then anyway (`UnreadDecision`); the record matters for a name that was once opened and later deleted, and it makes the bytes "own" on the writer's other devices.
  - **Signing.** Mac Release follows Quick Look: manual, Apple Distribution, profile `Lineform Share Mac App Store`. iPhone Release is automatic with the team. Both need the App ID `com.lineform.app.share` (iCloud + App Groups capabilities, container `iCloud.com.lineform.app`, groups as above) and their profiles before archiving; re-run Organizer's Validate App (new nested bundle).

- **Diagram failures stay local.** A failed Mermaid block renders captioned source and writes only to the anonymous local log at `~/Library/Application Support/Lineform/DiagramLog/`. The app has no submission link or document-content reporting endpoint. `MermaidRenderingTests.testFailedDiagramOffersNoWayToSendTheSource` guards that privacy boundary.

- **In-app announcements (2026-07-29)**: a pull-based channel for occasional product news — the app reads a small static `announcements.json` from the marketing site and shows at most one dismissible card. Built deliberately as a **pull**, not APNs push: real push needs a server, stored device tokens, and a `Device ID` entry on the App Privacy label, and — because "there's a new app" is promotional — App Store guideline **4.5.4** consent copy plus an in-app opt-out. A static file fetched over HTTPS needs none of that, keeps the label at **Data Not Collected**. Four pieces: `AnnouncementFeed` (pure decode + validation), `AnnouncementFetcher` (the app's only automatic production network request, behind `AnnouncementFetching` so no test touches the network), `AnnouncementStore` (`@MainActor ObservableObject`, throttle + dismissed ids + selection), and `AnnouncementCard` (the overlay). **The Settings toggle gates the REQUEST, not the display** — `checkIfNeeded(isEnabled:)` returns before touching the network, so "off" means the app makes no outbound call at all; that is the honest answer to what `network.client` is for and is asserted by a spy fetcher, not assumed. Turning the setting off ALSO retracts the display: the toggle calls `retractForDisabledSetting()` (clears `visible` mid-session), and `init` gates its cache restore on the setting, so a user who turns announcements off does not see the card again this session or have it come back from cache next launch. The request gate is the promise; the display gate is what makes "off" match the user's expectation. Hardening, all because the feed is remote input: streamed with a hard 64 KB abort **counted as bytes land** (`expectedContentLength` is server-supplied and therefore untrusted), 200-only, `Content-Type` must be JSON (a captive portal's HTML login page is never buffered), entry count capped, every string length-bounded and **rejected** — never truncated or stripped — if it carries a control character OR a Unicode line separator (U+2028/U+2029/U+0085 are Zl/Zp/Cc-NEL, NOT in `CharacterSet.controlCharacters`, yet SwiftUI `Text` still breaks a line on them; the sanitizer unions `controlCharacters` with `newlines` so a one-liner stays one line), and `actionURL` restricted to a single-scheme **allowlist** (`https`) rather than a denylist of dangerous schemes. Titles/bodies render as plain `Text`, never Markdown or HTML, so there is no rendering surface at all. Version gating compares **numerically per component** so 1.10 sorts above 1.9, and each component is bounded before any `Int` conversion (the ordered-list `Int.max` rule, generalized). Dismissed ids are kept **forever and never pruned against the live feed** — an id that fell out of the feed costs a few bytes, whereas pruning eventually re-shows something the user already dismissed. A failed check still **stamps** the interval, so an offline Mac doesn't retry on a hot loop. **The throttle governs the network call, not the card**: the last good feed is cached (`Lineform.announcements.cachedFeed`, re-read through `AnnouncementFeed.decode` so cached bytes face the same validation as fetched ones — one validator, no second way in) and `visible` is restored in `init`. Without that cache an announcement the user never dismissed vanished on the next launch and stayed gone until the check fell due again, up to a day later. `fetch()` therefore distinguishes **nil (learned nothing: offline, timeout, unusable payload) from [] (read fine, publisher is showing nothing)** — nil leaves the cache and the screen untouched, [] clears both. Collapsing the two let one offline launch, or one malformed deploy, silently pull a live announcement off every screen. `AnnouncementFeed.encode`/`decode` are a matched pair on one wire format and a round-trip test pins them, including at maximum feed size: if they drift the cache stops decoding and every relaunch loses the card, which is the exact failure the cache exists to prevent. Feed decoding is lenient per-entry: one malformed entry is skipped without discarding the valid ones around it, so a single typo can't kill the channel. **Platform targeting (2026-11-23):** an entry may carry an optional `platforms` list (`"mac"`, `"ios"`); the Mac shows only entries without it or naming `"mac"`, the iPhone only those without it or naming `"ios"` (`Announcement.appliesTo(appVersion:platform:)`, the running platform by default). An entry **without** `platforms` reaches **both** apps, so its text must be platform-neutral. Unknown keys stay ignored by `Decodable`, so older Mac builds read a feed using the field exactly as before (they show every entry — so an `"ios"`-only entry still reaches Mac builds older than the field); the Mac's behaviour changes only for entries that use it. The cache round-trips the field. Debug-only QA seam `LINEFORM_ANNOUNCEMENT_FEED_JSON` injects a feed with no network (compiled out of Release). Placement is load-bearing — see `AnnouncementCard`'s header and the note in `tabs-and-windows.md` about top-edge chrome.

- **App Store review prompt (2026-09-05)**: Lineform uses StoreKit's system review sheet directly. Never add a custom "Are you enjoying Lineform?" pre-prompt: App Review guideline 5.6.1 requires the provided rating API, and the system owns the wording, actions, accessibility, localization, frequency limit, and whether a request is displayed. `AppReviewPromptStore` records only local `UserDefaults` state: the capped number of process sessions containing at least one successful source-file write, the first such date, and the last marketing version for which Lineform made a request. Launches, reading, browsing, and edits that have not reached disk do not count. `LineformDocument.fileWrapper(configuration:)` is only SERIALIZATION, not proof of a successful safe write: explicit save flows count from `NSDocument`'s successful completion callback, while ordinary Save/autosave is confirmed only when `DocumentReloadController` reads the serialized bytes back through the existing file presenter. That first readback is confirmation-only — it must never enter the external-reload policy while AppKit's safe write may still be in flight — and a no-op serialization matching the previous baseline does not count. Never move the engagement call back into `DocumentSaveStatus.recordWrite`; a later filesystem failure would count work that never reached disk. Production eligibility requires four engaged sessions spanning at least seven days and another real write in the current process. Every confirmed write restarts a four-second quiet-period task; the active editor requests the sheet only while the app is active and no Lineform alert, sheet, search field, inspector, settings/quick-open overlay, default-app invitation, or announcement is visible. Returning to the foreground may recreate the delay but never counts as engagement. The version is claimed immediately before `AppStore.requestReview(in:)`, so multiple windows cannot request together and Lineform asks at most once per marketing version even if StoreKit suppresses it. StoreKit applies its own broader system limits. The system prompt has no effect in TestFlight. `LINEFORM_FORCE_REVIEW_PROMPT=1` is a DEBUG-only eligibility seam, compiled out of Release; it emits an explicit stderr trace when Lineform reaches the StoreKit request so QA can distinguish our presentation path from StoreKit choosing not to display its UI. Use an Xcode development run to inspect the system sheet itself.

## Check for Updates (2026-11-18)

**Lineform ▸ Check for Updates…** sits in the application menu directly under About (icon
`arrow.down.circle`). The owner originally asked for the File menu; the spec moved it to the
Mac-conventional place and flagged that — moving it is one line in `AppCommands.swift`.

- **User-initiated only.** The lookup runs only when the writer chooses the command — never at launch,
  never on a timer, never from `applicationDidFinishLaunching`. The announcement check stays the app's
  only automatic request.
- **Endpoint:** a plain GET of `https://itunes.apple.com/lookup?bundleId=com.lineform.app&entity=macSoftware`.
  The bundle id is the FIXED Release id (`AppStoreUpdateChecker.storeBundleID`), never
  `Bundle.main.bundleIdentifier`: Debug builds are `com.lineform.app.debug`, which has no store listing.
  The request adds no locale or country parameter of its own (URLSession still sends its standard
  User-Agent and Accept-Language headers, as for the announcement check).
- **Per platform (2026-11-23).** The lookup is `AppStoreUpdateChecker.lookupURL(for: AppStorePlatform)`:
  the Mac's form above (unchanged, and it still reads the first entry, with or without a `kind`); the
  iPhone's is `entity=software` and reads only an entry whose `kind` is "software". Before an iPhone
  build is listed, the store answers every form with the Mac entry, which the iPhone reports as
  "couldn't check". See `iphone-app.md` ▸ Check for Updates.
- **Privacy shape, same as `AnnouncementFetcher`:** ephemeral session, no cookies, no credentials, no
  identifiers, 10 s request and resource timeouts. App Privacy stays **Data Not Collected**.
- **The response is hostile input** (`AppStoreLookup`): 200-only; `Content-Type` must contain `json` or
  `javascript` — Apple serves this endpoint as `text/javascript; charset=utf-8`, and anything else (a
  captive portal's HTML page with status 200) is refused before it is buffered; the body is capped at
  512 KB **counted as bytes arrive**, never from `expectedContentLength`. Only the first result is read.
  `version` must match `\A[0-9]{1,4}(\.[0-9]{1,4}){0,3}\z` (ASCII digits, bounded before any `Int`
  conversion); `trackViewUrl` must be `https`, host exactly `apps.apple.com` (no look-alike suffixes), and
  at most 512 characters. Anything that breaks a rule produces NO listing.
- **Results:** every failure — offline, timeout, bad status, wrong content type, oversize, unusable
  payload, `resultCount` 0 — is `.failed` ("couldn't check"), never "up to date". Only a store version
  strictly NEWER than the running one is an update; the same or an older one (a TestFlight or freshly
  approved build ahead of the listing) reports "up to date", so a downgrade is never offered. Versions
  compare numerically per component.
- **One alert at a time, zero windows fine.** `AppUpdateCommand.run()` ignores a second choice while a
  run is in flight or its alert is up (`runModal()` spins a nested run loop the menu can still reach),
  and resets on every path. The `NSAlert` runs app-modal, so it works with no document window open. The
  App Store page opens only when the writer chooses **Open App Store**; `presentAlert` only reports which
  button was chosen and never touches `NSWorkspace`.
- **File split:** `AppUpdateCheck.swift` (lookup, validation, version decision, `AppStoreUpdateChecker`)
  and `AppUpdatePresentation.swift` (alert text, six languages) are Foundation-only and live in the shared
  package (`Packages/LineformCore/Sources/LineformCore/App/`); `AppUpdateCommand.swift` is the AppKit half, with the checker, alert, and URL opener
  injected.
- **No test may hit the network.** Checker tests go through `StubURLProtocol`
  (`Packages/LineformCore/Sources/LineformCoreTestSupport/AITestDoubles.swift`); command tests inject a fake checker and a `present` closure, so
  the default plan never builds an `NSAlert`.

## Bring your own AI (2026-11-12)

> **2026-11-24:** the writer talks to the AI in a conversation — the Mac's right-side drawer (in
> Reading Experience's inspector slot) and the iPhone's sheet — with quick actions, curated prompt
> words, answers to questions, versions and blanks. The connection, the wire and the Keychain are
> unchanged; questions add one request shape (`questionPrompt`, JSON `answer`), and Custom edits
> may return `answer` or `assumptions`. Nothing is sent while typing. Details: `editor-behavior.md`
> § The AI drawer and sheet.

`Packages/LineformCore/Sources/LineformCore/AI/` (model, prompts, clients, Keychain, review composition) and
`Lineform/AI/` (`AIActionController`, `AISentenceSplitter`, the review and Connect views). What an action does to the document is in `editor-behavior.md` § AI actions and
review; this is the connection, the wire, and the rules around them.

- **Connect Your AI modal.** Lineform ▸ Connect Your AI… (after Settings…, `sparkles` icon) opens
  an in-window Muse modal presented EXACTLY like Settings (owner request, 2026-11-12; it was a
  separate 680×460 `NSWindow` until then): `ConnectAIView` (`Lineform/AI/ConnectAIView.swift`) is a
  `museModalCard` over a `MuseModalScrim`, with the shared `MuseModalHeader` (title + ✕, whose
  `.cancelAction` makes Esc close), the shared corner radius and entrance motion, and `usesDarkChrome`
  threaded from the theme. The menu item goes through `AppMenuConfiguration.presentInMainWindow`
  (shared with Settings: with zero documents it creates one first) and posts
  `LineformAppNotification.showConnectAI`; the MAIN window's `EditorContainerView` presents it.
  Settings and Connect share one state value, `presentedAppModal: EditorAppModal?`, so they replace
  each other instead of stacking; ✕, Esc and a scrim click set it to nil. The card is 640pt wide
  (`ConnectAIView.cardWidth(availableWidth:)`, clamped like Settings) and its two columns are at
  most 380pt tall (`bodyHeight(availableHeight:)`), so it stays inside short windows and the pane
  scrolls. A fresh view per presentation, so a typed key never lingers after it closes and the
  missing-key check runs on every opening. Providers: Claude, ChatGPT, Google, Other (an
  OpenAI-compatible address, optional key and model). Return in any field connects; there is no
  default button. ⌘W is Close Tab as with Settings up (the old window-closing special case,
  `closeTabClosesWindowDirectly`, went with the window).
- **Every in-window card fits a short window** (owner, 2026-12-27: Settings ran off the bottom of a
  short window, with no way to scroll). Settings, the announcement and the first-launch welcome
  card wrap their long part in `MuseModalScrollArea`: as tall as its content up to a cap worked
  out from the window height (each view's `verticalChrome` / `pointsStepChrome` keeps 24pt above
  and below the card), then it scrolls. Their headers and buttons stay put. A plain ScrollView with a
  max height is greedy and would leave a tall empty card, so the area measures its content. Its
  scroller sits in the card's trailing padding (`scrollerInset`, more than the always-visible
  scroller's ~17pt), and the content is pinned to the area's measured width, so rows never move
  when a scroller appears. Don't make the content width follow the scroller or the measured
  height: at the threshold the text re-wraps and the layout loops, settling 17pt too narrow. Kept as in-window cards rather than a page: every modal in
  the app looks the same, and short windows only needed scrolling. Connect AI and ⌘K cap their
  own heights; What's New (~390pt) fits the minimum window. Width: Settings and the
  announcement shrink to the page column down to 196pt, and a Settings row puts its button under
  its text whenever the two don't fit side by side (`actionRow`, `ViewThatFits` with a 160pt text
  ideal width; Spanish "Make Default" is ~194pt, so a fixed window-width cutoff doesn't work).
  Connect AI still keeps a 280pt floor (its 160pt provider list needs it), so it can overhang a
  column narrower than ~304pt.
- **Consent is the Connect button and the small text directly under it** (the owner's review,
  2026-11-24; both apps, `ConnectAIPresentation.connectTitle` / `consentNote`). The button says
  "Connect"; under it, in small secondary text, "Lineform will send the passage you select, or
  the whole document when you choose Ask AI for it, to Anthropic / OpenAI / Google / <host>."
  (both cases named, owner review 4, 2026-11-24) ("…to that address." before a host is typed), then the
  privacy note ("Lineform sends only the text you act on, only when you choose an AI action,
  directly to the provider you connected, under your account and that provider's terms.
  Lineform's developer receives nothing."). VoiceOver reads the same text as the button's hint. The
  billing note (a Claude/ChatGPT/Gemini subscription does not cover API use) sits at the top of the
  pane. This is the App Review 5.1.2(i) disclosure and explicit permission — see
  `docs/release/app-store-release.md` §6. Never move the disclosure away from the button.
- **The Model picker names the models** by product name ("Claude Haiku 5.5", "GPT-6.1 Terra",
  "Gemini 4 Hydrogen": `AIModelOption.displayName`, never translated). The stored choice is the
  model ID (see Models below).
- **Connecting sends nothing.** `connect`/`connectOther` validate locally, write the Keychain and
  defaults, and return. The key is not tested — a bad or expired key surfaces as "The key wasn't
  accepted. It may have expired." on the first action. One connection at a time: connecting deletes every other provider's key.
  Disconnect deletes the key and the Other settings; an editor's request in flight is cancelled and a review from that provider abandoned (`AIActionController` observes `connectedProvider`).
- **Keychain.** `SystemAIKeychain`: generic password, service `<bundle id>.ai`, account
  `AIProvider.rawValue`, `kSecAttrSynchronizable = false`, legacy file keychain (no
  `kSecUseDataProtectionKeychain`, so no new entitlement). The secret is read ONLY by
  `resolvedConnection()`, inside an action. Opening the modal runs `hasKey` — an existence query
  with no `kSecReturnData`/attributes — so a connected provider whose item was deleted shows
  "Paste it again to reconnect" instead of a false "Connected". Never UserDefaults, never files;
  `AIConnection.description` redacts the key.
- **Key guidance.** Under "Create an API key" each big-three pane says how to make a key that can
  do as little as possible (`ConnectAIPresentation.keyGuidance`): ChatGPT — Restricted, Model
  capabilities set to Request, everything else off; Claude and Google — a key just for Lineform
  with a monthly spend limit. Other has none.
- **Models.** The writer picks any model in the provider's list (owner decision 2026-11-24: their
  choice, not ours, but the default is the cheapest). `AIProvider.models` is the one curated, static
  table (no network fetch), cheapest first; the first is the default. It lists the provider's
  current general-purpose chat models and leaves out the top tier (Claude Fable / Mythos, GPT
  Astra and any `-pro`, Gemini 4 Carbon and Argon, which Google prices and positions as Carbon's
  efficient variant) and every non-chat model (embedding, image, audio, TTS, live, transcription).
  Picked with a plain menu picker (Mac `.menu`, iPhone the word menu's `Menu`). Stored per provider
  as the model ID under `Lineform.ai.model.<provider.rawValue>`; changeable while connected, no key
  re-entry, takes effect at the next action (`resolvedConnection()` reads it). A saved ID no longer
  in the list falls back to the default. Other has no list (its model is typed).
  | Provider | Models, cheapest first (default first) |
  |---|---|
  | Claude | `claude-haiku-5-5`, `claude-sonnet-5-5`, `claude-opus-5-5` |
  | ChatGPT | `gpt-6-luna`, `gpt-6.1-terra`, `gpt-6.2-sol` |
  | Google | `gemini-3.5-flash-lite`, `gemini-3.8-flash`, `gemini-4-hydrogen`, `gemini-4-neon` |
  Verified 2026-11-24 against platform.claude.com/docs/en/about-claude/models/overview,
  developers.openai.com/api/docs/models (the redirect target of platform.openai.com/docs/models;
  each GPT model page lists `v1/chat/completions` as supported) and aistudio.google.com/docs/models
  plus its pricing and choosing-a-model pages (all four Gemini IDs stable; Google's
  OpenAI-compatibility page uses `gemini-4-hydrogen` in its chat examples but does not enumerate
  which models it serves — re-check if a Google request returns 404).
  **Migration:** the earlier two-tier choice (`Lineform.ai.tier.<provider>`, `standard` /
  `higherQuality`) is converted once at `AIConnectionStore.init` — `standard` → the default,
  `higherQuality` → the model it sent (`claude-sonnet-5-5`, `gpt-6.1-terra`, `gemini-3.8-flash`,
  fixed in `AIProvider.migratedModelID(fromTier:)`) — and the tier key removed; a model already
  saved wins.
- **Endpoints** (one constant each on `AIProvider`):
  - Claude: `https://api.anthropic.com/v1/messages`, `anthropic-version: 2026-10-21`,
    `x-api-key`. Raw HTTP, no SDK. Per the claude-api skill the body opts into
    server-side refusal fallbacks (`"fallbacks": "default"`, header
    `anthropic-beta: server-side-fallback-2026-07-01`); fallback targets stay on Anthropic, so no
    new recipient. Only `text` content blocks are read. `max_tokens` 16,000; no thinking, no
    temperature, no tools, no streaming. `stop_reason: max_tokens` is an unusable reply.
  - ChatGPT: `https://api.openai.com/v1/chat/completions`, `Authorization: Bearer`.
  - Google: `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions`
    (Google's OpenAI-compatible endpoint, same client).
  - Other: the typed address normalised to `…/chat/completions`. `http` only for this Mac —
    `localhost`, `127.0.0.1`, `[::1]`; `https` for anything else, `*.local` included (another
    machine on the network would see the key and the text in the clear). A stored address that no
    longer meets the rule (an `http://….local` saved by 1.8) is dropped at init and refused by
    `resolvedConnection()` (`AIEndpointValidation.isPermitted`), so Other reads as not connected. No model typed → `"default"`.
    Known minor: a query string on the typed address is dropped.
- **Transport** (`URLSessionAITransport`): ephemeral session, no cookie storage, no URL cache;
  every redirect REFUSED (a redirect could carry the key to another host — a 3xx is an unusable
  response); status checked before body (non-2xx reads at most 4,096 bytes, so a huge 401 still
  maps to "key wasn't accepted"); reply capped at 262,144 bytes counted as bytes arrive, never from
  `Content-Length`; 60 s request / 120 s resource timeouts. Errors map to a short, localized,
  actionable message (`AIClientError`); replies are plain text, never rendered as Markdown/HTML.
- **ATS needed no exception.** Plain `http` to `127.0.0.1` and `localhost` (Other → Ollama, LM
  Studio, the stub) works with no `NSAppTransportSecurity` key: probed from the test host (the app
  with its real Info.plist and Debug sandbox) with raw `URLSession` and the real client.
  `ReleaseResourceTests.testATSAllowsAtMostLocalNetworking` permits at most `NSAllowsLocalNetworking`,
  never arbitrary loads. `com.apple.security.network.client` was already present (announcements).
- **Network rule.** No request unless connected AND the writer chose an action: nothing at launch,
  at document-window creation, on opening Connect Your AI, or on Connect. Nothing AI is wired into
  `applicationDidFinishLaunching` — the test host is the app, so anything there would run on every
  `xcodebuild test`. Building `EditorContainerView`'s `AIActionController` reads UserDefaults only.
- **Tests never touch the real network or Keychain.** `InMemoryAIKeychain` (with `readCount`, so a
  test can assert the secret was not read), `FakeAIClient`, `FakeAITransport` and `StubURLProtocol`
  stand in. Manual checks use `scripts/ai-stub-server.py` (stdlib, binds 127.0.0.1 only; `--mangle`,
  `--delay`, `--status`, `--junk`) through the Other provider. Never enter a real API key while
  developing.
- **Strings.** Brand names (Claude, ChatGPT, Google, Anthropic, OpenAI) are not translated
  (sweep-exempt with reasons); `AIProvider`/`AIAction` rawValues are persisted identity; the model
  instructions in `AIActionPrompt` stay English (exempt at the `modelInstruction` declaration only).

## Localization (Phase 1, 2026-08-05)

App chrome is localized into Spanish, French, German, Japanese, and Simplified Chinese; document
content (rendered Markdown, callout labels, HTML/PDF export output) never is — see the invariant in
`CLAUDE.md`. Three String Catalogs carry the strings, one per Xcode target concern:
`Lineform/Localizable.xcstrings` (UI strings, keyed by the English literal), `Lineform/InfoPlist.xcstrings`
(the `Markdown Document` and `Plain Text Document` type names plus the `NSHumanReadableCopyright`
About-panel string — the spec forbids adding a localized bundle display name), and
`Lineform/AppShortcuts.xcstrings` (the two
App Intents' Shortcuts-app copy). `knownRegions` in the pbxproj and the six `<lang>.lproj` folders the
build emits are the ground truth for which locales actually ship — verify with `ls
Contents/Resources/*.lproj` in a built app, not by reading the catalog.

**Populating a catalog from code is a two-step, CLI-only procedure — Xcode's "write back to .xcstrings
on build" only happens inside the Xcode GUI.** Build with a scratch `-derivedDataPath`, then sync the
stringsdata it emits into the catalog:

```sh
xcodebuild build -project Lineform.xcodeproj -scheme Lineform -destination 'platform=macOS' -derivedDataPath build-loc
find build-loc -name '*.stringsdata' -print0 | xargs -0 -I{} echo --stringsdata {} > /tmp/sd-args.txt
xcrun xcstringstool sync Lineform/Localizable.xcstrings $(tr '\n' ' ' < /tmp/sd-args.txt)
rm -rf build-loc
```

Two traps, both silent (no error, no non-zero exit):
- **`--skip-marking-strings-stale` is mandatory whenever the sync is scoped to specific
  `--stringsdata` files** (as opposed to the file-list form above, which covers everything at once).
  Without it, syncing one file's stringsdata DELETES every key contributed by other files that
  weren't in this pass — this happened once during development and wiped an entire prior task's keys.
  Always `git diff Lineform/Localizable.xcstrings` after syncing and confirm the change is purely
  additive.
- **`sync` matches a stringsdata entry's table name against the target file's BASENAME.** Syncing into
  a renamed scratch copy of the catalog silently no-ops rather than erroring — don't "test the
  procedure safely" on a copy, test on the real catalog and rely on `git diff`/`git checkout` to undo.

`SWIFT_EMIT_LOC_STRINGS` is already `YES` in both configurations; nothing else needs to change to make
a new `String(localized:)` call show up in the next sync.

**`MainMenuIconDecorator`'s localized-title resolution** (`Lineform/App/MainMenuIconDecorator.swift`):
110 of its icon mappings key off `symbolsByTitle` (`normalizedTitle` — lowercased, ellipses/periods and
the app name stripped) rather than a selector, because SwiftUI `CommandMenu` rows share one private
action and expose no other handle. Matching by title only works if the decorator knows each row's
*localized* title, so it builds a per-language alias map at process start
(`localizedSymbolsByNormalizedTitle(languageCode:)`) from two sources: `SystemMenuItemTitles.titles`
(AppKit-provided rows — Writing Tools, Services, window management) and the app's own
`Lineform/Localizable.xcstrings` catalog (`allEnglishTitleKeys`, read back via
`Bundle(path:).localizedString(forKey:value:table:)`). The runtime language comes from
`Bundle.main.preferredLocalizations.first`, never `Locale.current.language.languageCode` — the latter
collapses `zh-Hans` to `zh`, which matches no `.lproj` and no catalog entry, silently reverting every
title-keyed icon to bare in Chinese. `SystemMenuItemTitles.swift` is generated, not hand-written: run
`packaging/extract-system-menu-titles.py`, which reads AppKit's `.loctable` files under
`AppKit.framework/Versions/C/Resources` for es/fr/de/ja/zh_CN and regenerates the Swift table. Two
built-in exception mechanisms in that script matter if system wording changes on a future macOS:
`EXCLUDED_TABLES` drops `FunctionKeyNames.loctable` (keycap legends like "Find"/"Print"/"Pause", not
menu commands — several languages leave them in English, which the sweep would otherwise mistake for a
real translation), and an `OVERRIDES` block replaces Apple's own inconsistent Format ▸ Heading wording
(fr/es abbreviation drift, and zh-Hans rendering both "Title" and "Heading" as 标题, which collided two
rows in one submenu) — non-binding for Apple's own menus but load-bearing here because Heading 3–6 are
Lineform's own `CommandMenu` rows matched against this table as an alias, not a title AppKit ever draws.
**`Passwords` and `Credit Card`** (AutoFill submenu rows) were recorded as permanent icon losses on the
grounds that Apple ships no translation for them. That is false: macOS 26.5's `InputManager.loctable`
carries both, they are in the generated `SystemMenuItemTitles.swift`, and they resolve in all five
languages today — `MainMenuIconDecoratorTests` asserts it rather than exempting them.

**`localizedAliases(languageCode:)` prefers the CATALOG value over AppKit's.** For ~25 titles the two
sources disagree — Spanish "Preview" is `Previsualizar` in Apple's table and `Vista previa` in ours —
and the catalog value is the one the app actually displays, so a test reading Apple's asserted a title
Spanish Lineform shows nowhere. The preference is safe to state because
`localizedSymbolsByNormalizedTitle` registers BOTH alias sets regardless (asserted: Spanish resolves
the Preview symbol under `vista previa` AND `previsualizar`). The catalog lookup must distinguish
"untranslated" from "translated to the English word" — hence the sentinel in `catalogTitle(_:in:)` —
or an untranslated catalog key would shadow a real Apple translation with the English fallback.

`Preview` is in `lineform-glossary.json`, so a translator choosing a second word for it now fails
`testGlossaryTermsTranslateConsistently` instead of quietly splitting the term across screens.
`Split`, by contrast, has a glossary row but no catalog key — its row is inert, kept for the day the
mode gains a menu title.

**Test locale.** The default test plan pins the process to `en`/`US` (`EditorDisplayModeTests`,
`ReadingProfileStoreTests` and others read `Locale(identifier: "en_US")` explicitly) so date formatting,
plural rules, and string assertions stay byte-identical regardless of the machine running them.
Non-English behavior — the decorator's alias resolution, plural category selection, format-specifier
agreement — is asserted by feeding a language code into the pure functions above
(`localizedAliases(languageCode:)`, catalog decode) rather than by flipping the process locale.

**The first-launch intro overlay** (`Lineform/App/FirstLaunchIntroOverlay.swift`) draws its copy in a
bundled `WKWebView` page, and the catalog cannot reach bundled HTML — that, not the window's
borderless/screen-saver-level nature, is the constraint (its native button localizes normally). So
`localizationUserScript()` BUILDS a small string table from the catalog at runtime via
`String(localized:)` and injects it; nothing is kept in sync with the catalog by hand. The one
hand-maintained coupling is the `data-l10n-id` attributes in
`Lineform/Resources/FirstLaunchIntro/index.html`: a new or renamed id has to be added on both sides.

**CJK word counting** (`Packages/LineformCore/Sources/LineformCore/Editor/DocumentStatistics.swift`): the status bar switches from a word
count to a character count when text `isPredominantlyCJK` — a **content-based**, not locale-based,
decision (`counts.hanKana * 2 > counts.wordForming`), so it applies correctly to a CJK document opened
under any app language and leaves a non-CJK document alone under a CJK app language. Hangul is
deliberately excluded from the Han/Kana scan: Korean is space-separated and already counts correctly as
words, so folding it in would misclassify ordinary Korean prose as needing a character count.

**Two glossaries under `docs/notes/`** back the terminology-consistency gate: `apple-terminology-glossary.json`
(Apple's own translations for OS-level terms, extracted via `packaging/extract-apple-glossary.py`, so
Lineform's copy doesn't invent a different word for something the OS already named) and
`lineform-glossary.json` (Lineform-specific terms — "Workspace", "Reading Experience" — that must
translate identically everywhere they appear, since a translator choosing a synonym on one screen breaks
the decorator's title-matching on another).

**Five gate tests in `LineformTests/LocalizationCatalogTests.swift`** enforce catalog integrity on every
run of the default plan: every catalog key is translated in every shipped language
(`testEveryKeyIsTranslatedInEveryLanguage`), format specifiers (`%@`, `%lld`, …) match in count and order
across languages (`testFormatSpecifiersMatchAcrossLanguages`), glossary terms translate consistently
(`testGlossaryTermsTranslateConsistently`), each language's catalog plural `variations` follow that
language's actual plural rules rather than copying English's two-category shape
(`testPluralCategoriesFollowEachLanguagesRules`), and multi-argument counted strings vary each argument
independently (`testMultiArgumentCountedStringsVaryEveryArgumentIndependently`). `MainMenuIconDecoratorTests`
separately asserts the decorator's per-language alias resolution.

**A sixth gate scans the SOURCE, not the catalog** (`LineformTests/LocalizationSourceSweepTests.swift`).
The five above all pass on a display string that never reached the catalog at all, which is how ~40
strings shipped English with every gate green — including `Rename`, `Cancel` and `Delete`, which WERE
catalog keys and still drew English because they are declared as `String` constants and
`Button(_:)` / `.alert(_:…)` read a `String` with their VERBATIM overload. The gate lexes every
`Lineform/**.swift` (comments, multi-line literals and interpolation included — regex handles none of
the three) and requires each display-copy-shaped literal to be either a catalog key at a
`LocalizedStringKey` position or a `String(localized:)` call at its definition site. Everything else
needs an explicit allowlist entry with a one-line reason; a second test fails any entry that stops
matching, and a third re-checks the "no UI consumer" entries by probing for reads of those symbols,
so neither the allowlist nor its reasons can quietly rot into the hole they were written to close.

**Every allowlist is inside a liveness gate — there are six of them, not three.**
`testEveryAllowlistEntryStillMatchesSomething` covers `exemptFiles`, `exemptLiterals` and
`exemptDeclarations`; `testEveryCalleeAllowlistEntryIsLiveOrRecordedAsUnused` covers `exemptCallees`
and `localizedStringKeyCallees`, which need a different rule because they name a position in a
FRAMEWORK API and several are listed before the app has a call site (`Toggle`, `navigationTitle`,
`precondition`) — so the assertion is on the split: every name is either live or recorded in
`calleesWithNoCallSiteToday`, and moving between the two is one line. `LocalizationCatalogTests`
carries the sixth, `glossaryExemptions`, which the sweep cannot see at all; it is a static rather
than a local so `testEveryGlossaryExemptionStillNamesACatalogKey` can assert each entry still names
a translatable catalog key. An exemption matches the WHOLE key verbatim, the display-width ceiling
makes rewording these strings likely, and a stale entry silences the glossary check for that string
with every other gate still green.

**It is a strong default-deny check, not an airtight one** — treat a green run as "nothing obvious
escaped", not as proof. Its "is this display copy?" filter cannot see: literals containing a
character outside `alnum` + `` ,.'?!:;&()-/ `` + curly quotes/ellipsis (an em dash, a straight quote,
a stray `%` — a literal like `"Draft — do not ship"` would slip past hidden by its em dash);
hyphen/slash single tokens (`Auto-Save`); intercapped words (`AutoFill`); lowercase-initial copy of
fewer than three words (`selected`, `iCloud`); `"""` multi-line literals, which the lexer skips;
and enum `rawValue`s, skipped structurally and therefore invisible if one is ever drawn directly.
The full list is on `isDisplayCopy` in the test. Widening the filter trades against false positives
on the ~500 identifier-shaped literals it currently rejects, so widen deliberately.

## Localization (Phase 2, 2026-08-05)

Phase 2 shipped two of the spec's five items: the sidebar's Markdown Basics prose (item 1) and
read-aloud voice selection (item 4). **Item 2, the CJK font cascade, was built, measured, and
removed** — `MarkdownFontCascade` existed on this branch and no longer does. The measurement and the
reasoning are in "CJK fallback: why Lineform declares NO font cascade" below; that section is the
authority, and nothing in this file may read as though a cascade shipped. Items 3 (bundling BIZ
UDGothic) and 5 (CJK reading-preset tuning) remain deferred for the reasons already in
`docs/superpowers/specs/2026-08-05-localization-phase-2-prose-and-fonts-design.md` — 8.9 MB paid by
every user for item 3, and no mechanism to vary a preset by script without minting new persisted
profile identities for item 5. The catalog grew 264 → 300 keys.

**`String(localized:…locale:)` cannot select an `.lproj`** — its `locale:` argument formats
interpolated values, nothing more. Anything that must be *asserted* per language resolves through
`Bundle.main.path(forResource: languageCode, ofType: "lproj")` → `Bundle(path:)` (`Bundle.lineformCore`
in place of `Bundle.main` for a string that lives in the package catalog), which is why
`MarkdownReference.sections(in bundle:)` and `Row.accessibilityLabel(in bundle:)`
(`Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownReference.swift`) take a bundle at all, defaulting to the package's own
bundle (`.module`, or its public alias `Bundle.lineformCore`) so no production call site changed. `MarkdownReferenceTests.testLanguageResolutionComesFromTheBundleNotTheLocale`
pins the distinction; the English-asserting tests resolve through an explicit `en.lproj` bundle
rather than `.main`, so the suite survives being run on a non-English Mac.

**`rendersSyntaxAsCode == false` is the predicate the whole row hangs off.** Five rows put a *label*
where the other 24 put literal Markdown — `Tab`, `Return`, `Block Spacing`, `Spelling`, `Skipped`.
Those five are app chrome, so they localize, render as prose rather than code, and offer **no copy
button**: `Row.copyableSyntax` (and `Row.copyAffordance()`, which pairs that text with its localized
`Copy %@` label) is nil there. The copy button is an argument *against*
offering it on a label row, not for localizing one — it puts `row.syntax` on the pasteboard, and on
a label row that is a translated UI word (a Japanese user was copying `スペル` ready to paste into a
Markdown file, where it means nothing). The 24 syntax rows never localize: they are document
content, and they are the only rows worth copying. The two keycaps are treated alike — an earlier
cut routed `Tab` through the catalog and left `Return` a bare literal exempted with the opposite
reason. `testLabelRowsLocalizeAndSyntaxRowsDoNot` (against the committed catalog, so a verbatim
translation like `Tab` is still asserted rather than skipped), `testExactlyFiveRowsAreLabelsNotSyntax`,
and `testOnlyLiteralSyntaxRowsOfferCopy` assert the split in every direction. `"flowchart LR"` is
now the reference's only source-sweep allowlist entry; the whole-file exemption is gone.

**The copy button needs its accessibility mirror.** A Markdown Basics row is collapsed with
`.accessibilityElement(children: .ignore)` so its AX value is one coherent phrase ("Bold. Syntax:
`**bold**`") rather than three fragments — which also SUPPRESSES the child copy `Button`, so from
2026-08-05 the row carries a `.accessibilityActions` mirror (the same pattern as the Files sidebar
rows). Both the button and the mirror unwrap one `Row.copyAffordance()` and call one
`performCopy(rowID:copyText:)`; the pasteboard write is the static, pasteboard-injectable
`OutlineMarkdownBasicsTabView.writeToPasteboard`, which is how the default (window-free) test plan
asserts what lands on the pasteboard. Keeping copy text and label in one optional is what stops a
row from offering an action it has no text for, and stops the two labels drifting.

**The 90-character sidebar ceiling holds in all six languages**
(`testExplanationsStayConciseInEveryLanguage`) — the column does not get wider in German. German
expansion of 30–35% put roughly eight rows over the cap, and the fix was to shorten the *English*,
not to raise the ceiling. Measured headroom at the end of the pass: de 86, fr 87, es 82.

**The ceiling measures DISPLAY WIDTH, not `String.count`.** A CJK character occupies two columns, so
counting `Character`s measured ja and zh-Hans at half their real width — the gate was tight for Latin
(2 characters of headroom) and permitted ~2× overflow for CJK, which is the one direction it was never
meant to be loose in. `MarkdownReferenceTests.displayWidth(of:)` sums UAX #11 East Asian Wide and
Fullwidth scalars as 2 and everything else as 1, measured on each grapheme's first scalar so a
combining mark never widens the cluster it attaches to. Same 90 limit, now comparable across scripts.

**Keyboard glyphs survive translation, connective prose does not.** `⌘1`, `⌘2 to ⌘6` and the like
are glyphs, not words — but the English word joining two of them is not, and shipping it as a
protected token left "⌘2 to ⌘6" untranslated in all five languages. Protect the glyph, translate
the sentence around it.

**A cold translation review changed 51 values across the five languages** (`3d3c32a`), reviewed one
language per reviewer with no knowledge of provenance. Two were outright wrong and both were
product claims, not style: German rendered "Callout" as `Hinweis`, which is the NOTE label rather
than the construct, and Spanish said the app draws a *bookmark* for a remote image where the
English promises a **placeholder** — that sentence is the app's never-fetch-remote-images privacy
promise, so a wording drift there misstates what the app does. French carried the same loss.

**Spanish "Vista previa" is now the one word for the Preview mode.** The app had three for one
thing: `Previsualizar` on the toolbar, `Previsualización` in Phase 1's chrome, and Apple's own
standard `Vista previa`. Standardized on Apple's, deliberately reaching back into Phase 1's keys to
do it. `SystemMenuItemTitles.swift` still contains `Previsualizar` and must keep it — that file is
a generated record of AppKit's own wording, not Lineform copy.

**Glossary exemptions match on the WHOLE CATALOG KEY, not the term.** The `Tab` exemption (keycap
vs. document tab) therefore does not cover a different string that also contains "Tab"; a second
exemption was needed for the Shift-Tab explanation. It also means an exemption disables the
consistency gate for *every* term in that string, so a later reword of an exempted key can hide a
real inconsistency.

**Editing `Localizable.xcstrings` by hand: never round-trip it through a JSON serializer.** It
reflows the entire file and buries the change. Insert new key blocks as text at their sorted
positions.

## CJK fallback: why Lineform declares NO font cascade (2026-08-05)

Lineform attaches no `.cascadeList` to any font. CJK reaches a face through CoreText's implicit
substitution, which is what the unmodified platform does. This section exists because the opposite
was built on this branch — `MarkdownFontCascade`, an explicit `["Hiragino Sans", "PingFang SC"]`
attached to every resolved font and re-attached after every `NSFontManager` trait conversion — and
was then measured and **removed**. Do not rebuild it.

**The premise was false.** The feature's rationale was that implicit substitution is "unchosen" and
the app should choose deliberately. Measured on macOS 26 with `CTFontCreateForString`:

| primary face | what CJK resolves to, bare |
|---|---|
| `.systemFont` | `.PingFang UI SC` / `.PingFangUITextSC-Regular` |
| `.systemFont` + `.boldFontMask` | `.PingFangUITextSC-Bold` — **traitBold set** |
| `.monospacedSystemFont` + `.boldFontMask` | `.PingFangUITextSC-Semibold` — traitBold set |
| `withDesign(.serif)` (the New York reading font) | `Songti SC`, a SERIF Han face |
| Helvetica, Comic Sans MS | `PingFang SC`, `Songti SC` |

So `NSFontManager.convert` dropping an attached cascade — the finding the whole design was built
around — was a problem that existed **only because we attached one**. Bare, the converted font
resolves CJK to a correctly-weighted CJK face with no help from us.

**It degraded typography.** The system substitutes optically-sized UI variants (`.PingFang UI Text
SC`, `.CJK Symbols Fallback SC`) whose metrics match the Latin primary. The public families a
hardcoded list can name are taller. One mixed EN/zh/ja document at 16pt, line-fragment heights:

- bare: `18, 18, 18, 18, 18`
- with the cascade `["Hiragino Sans", "PingFang SC"]`, the order that shipped: `18, 24, 24, 18, 24`
  — two distinct line heights (18 and 24) on one page. Reversing it to PingFang-first is worse, not
  better: `18, 22, 27, 18, 27`, three distinct heights.

The fixture is `CJKFontFallbackTests.mixedScriptDocument` (EN / zh / ja / EN / ja) measured through
`NSLayoutManager` line-fragment rects, and it is the same figure the Phase 2 spec quotes — these two
numbers are the evidence for a never-do rule and must not be allowed to disagree again.

PDF export re-paginated with it (+11% height on a CJK block), and the serif reading font lost its
serif Han face (Songti SC → PingFang/Hiragino). The cascade also cost 2× per `convert` call on a
per-keystroke path in Split mode, which is what the `NSCache` memo on `monospaced(ofSize:)` existed
to offset — a cost that only existed because of the feature.

**The `japaneseFirst` branch bought nothing.** Deriving the order from
`Bundle.main.preferredLocalizations` was an attempt to rescue the feature after a hardcoded
Hiragino-first order was found rendering pure Chinese in a Japanese face (most characters of a
Chinese sentence are shared Han). But under a Japanese interface that branch simply reproduces the
original bug, and under the PingFang-first default Japanese still reaches Hiragino through kana,
which is script-exclusive. Both branches were strictly worse than doing nothing.

**What the tests pin now.** `LineformTests/CJKFontFallbackTests.swift` replaces
`MarkdownFontCascadeTests`. It asserts, bare: every `FontOption` resolves the CJK samples to a real
glyph in a real family (never LastResort); a bold conversion of system/mono/serif resolves CJK to a
face with `traitBold`; the serif reading font keeps a serif Han face; a mixed EN/zh/ja document has
ONE line height at a fixed size for the system-derived faces (SF Pro, Monospaced); and no font the
app resolves or renders with declares a cascade list at all. One counterfactual test asserts that a
declared cascade *does* break the line-height uniformity, so the rule keeps its reason attached
rather than remembered. Non-system families (New York, Helvetica) have their own CJK metrics and
were never uniform (New York bare measures roughly `19, 22, 22, 19, 22` on the same fixture) — that
predates this branch and is inherent to those families, not a regression to fix.

The old suite is the cautionary half of this: 18 of its assertions checked only that a list was
ATTACHED, which is how a Japanese-first order shipped green, and none of them measured a line
height, which is how the degradation shipped green too.

**What survived the removal**: `FontOption.resolved(for:)` is non-optional
(`option(for:) ?? defaultOption`). A `FontID` can be RETIRED — still declared so persisted
`ReadingProfile`s decode, but removed from `groupedOptions` (`.lexend` today) — and the old
`?? .systemFont(…)` tails at the three render sites were reachable through exactly that gap.

It is kept as **forward insurance, not as a fix for a visible defect**, and the earlier claim that
it corrected a user-visible mismatch was wrong. `defaultOption` is SF Pro and its `availableFont`
IS `.systemFont(ofSize:)`, so post-revert `option(for:)?.resolvedFont(size:) ?? .systemFont(size)`
and `resolved(for:).resolvedFont(size:)` produce the same face for every declared id — asserted by
`testRetiredFontIDRendersTheSameFaceAsTheOldBareFontTail`. `ReadingExperienceInspector.visibleFontID`
already showed the default for a retired id, so nothing on screen disagreed either. The two forms
diverged only WHILE the cascade existed (the tail alone produced an uncascaded face), which is how
the gap was found. What the API buys now: the retired id's other properties are corrected too, the
next retirement cannot structurally reintroduce that divergence, and three independent copies of
one fallback are gone. `ReadingProfileStore` still persists a retired id with no self-heal on
decode: a pre-existing divergence, unchanged.

## Read-aloud voice (2026-08-05)

`AVSpeechUtterance` with no `voice` follows the **UI** language, so a Japanese-UI user reading an
English document heard English spoken by a Japanese voice. `SpeechLanguageDetector`
(`Packages/LineformCore/Sources/LineformCore/ReadingExperience/SpeechLanguageDetector.swift`) runs `NLLanguageRecognizer` over the
extracted spoken text and returns a BCP-47 code, or nil. The `SpeechSynthesizing` seam widened to
`speak(_:languageCode:)` so the protocol, `SystemSpeechSynthesizer`, `SpeechController.startSpeaking`
and `FakeSynthesizer` move together — and the fake still models the SHIPPING stop/pause semantics
(a stopped utterance reports `didFinish`; pause defers to a word boundary), which is the standing
invariant in `CLAUDE.md`.

Two conservative gates: a 12-character minimum and a 0.65 confidence floor, below which the voice
is left alone. Both are load-bearing rather than padding — gibberish scored Polish at 0.48, which
the floor rejects. `AVSpeechSynthesisVoice(language:)` returns nil for an uninstalled language and
that nil is fine: it lands back on the system default. The single floor applies to every script
even though 12 characters of Japanese carries more evidence than 12 of English; that is heuristic
tuning, not a defect. `NaturalLanguage` auto-links, so no pbxproj Frameworks-phase edit was needed
(verified with `otool -L`).

**It identifies from a bounded SAMPLE, not the document.** `SpeechController.startSpeaking` hands it
the whole extracted text, so an uncapped `processString` made Edit ▸ Speech hitch in proportion to
document size for an answer the first few hundred words already settle. Leading whitespace is
dropped lazily, the sample is `prefix(4_000)`, and the 12-character minimum is a prefix-bounded
count rather than a grapheme walk over the document — all three exist so the cost is O(sample), not
O(document). `testDetectionCostDoesNotScaleWithDocumentLength` asserts it as a ratio (absolute
milliseconds flake on a loaded runner).

**Detecting a language is not a reason to override the voice.** The first version assigned
`AVSpeechSynthesisVoice(language: detected)` whenever detection succeeded, which fixed the edge
case by breaking the common one: an en-GB or en-AU user reading ordinary English prose lost the
voice they chose in System Settings ▸ Accessibility ▸ Spoken Content and got en-US Samantha,
because that initializer picks an arbitrary region for a bare tag. Measured on this machine:
`fr` → fr-CA Amélie (fr-FR Thomas installed), `zh-Hant` → zh-CN Tingting (zh-TW Meijia installed),
`en` → en-US Samantha, `pt` → pt-BR, `nl` → nl-BE.

`SpeechVoiceResolver` (`Packages/LineformCore/Sources/LineformCore/ReadingExperience/SpeechVoiceResolver.swift`) is the pure decision:
detected language + `AVSpeechSynthesisVoice.currentLanguageCode()` + `Locale.current.region` +
`speechVoices()` → `.keepSystemDefault` / `.voice(identifier:)` / `.language(_:)`. Two rules:

- **The user's selection wins unless the document disagrees with it.** When the detected language is
  compatible with the system voice's tag, `utterance.voice` is left nil — which IS the user's own
  Spoken Content selection. Only a genuine mismatch overrides.
- **An override keeps the region.** An installed voice is chosen by identifier (document's explicit
  region first, then the user's region, then any region, then a region-less tag, ties broken by
  `speechVoices()` order so the answer is deterministic). `AVSpeechSynthesisVoice(language:)` is the
  last resort, for a language with nothing installed; its nil is still fine — it lands back on the
  system default.

Compatibility is script-aware, and that is load-bearing for Chinese: `zh-Hant` and `zh-CN` share a
language subtag, so without inferring the script from the region (CN/SG/MY → Hans, TW/HK/MO → Hant)
a Traditional document "agrees with" a Simplified system voice and is read in Simplified. Voices
take a supplied `[SpeechVoiceCandidate]` rather than calling `speechVoices()` themselves, so
`SpeechVoiceResolverTests` asserts region and script preference without depending on which voices
the running machine has installed. `"Hans"`/`"Hant"` are exempted in `LocalizationSourceSweepTests`
as ISO 15924 subtags — they are compared against BCP-47 tags, never displayed.

## Accessibility (2026-07-27 audit)

- **The first-launch intro must be dismissable without a mouse.** It is a borderless,
  screen-saver-level window covering the display that orders every other app window out, and its
  only control is a hand-drawn `NSView`. Two things made it a dead end: a `.borderless` `NSWindow`
  answers `false` to `canBecomeKey`, so no key event ever reached the content
  (`FirstLaunchIntroWindow` overrides it), and the button had no accessibility identity or key
  handling (it is now `.button` with a label, `accessibilityPerformPress`, focus-ring drawing, and
  Space/Return in `keyDown` — a plain `NSView` never routes keys through `interpretKeyEvents`, so
  `insertNewline(_:)` is never sent). A VoiceOver, keyboard-only, or Switch Control user could not
  get past first launch. Escape is deliberately not wired: leaving marks the intro complete and
  opens the first document, so it should be a deliberate press.
- **Do not put SwiftUI accessibility modifiers on `MarkdownTextViewRepresentable`.** `LineformTextView`
  sets its own label, role, and help through AppKit and is a real `NSTextView`, so VoiceOver reads it
  by character, word, and line and tracks the caret. Restating the label through SwiftUI buys nothing
  and risks flattening that. The search summary in particular is NOT the editor's AX value — the value
  of a text area is its text — so it is spoken as an `.announcementRequested` from
  `announceSearchStatus`, which is also what gives a VoiceOver user any feedback at all when pressing
  Return in the find field. Announcements are dropped when VoiceOver is off.
- **An icon that is the only signal for a state carries a label** (the workspace-disconnected glyph).
  Decorative icons that sit beside their own text label do not.
- **Contrast has a gate, not an opinion.** Body text and caret vs. every theme background, and the
  high-contrast profile over every theme, are asserted in `ThemeTests` alongside the existing code-token,
  diagram-ink, and Info-tab checks. Body text was the one pairing that had only ever been asserted
  "not equal".
- **Rotors (next round, Build 7, 2026-11-27).** Write and Read (Split's preview too), on both
  apps, carry VoiceOver's Headings, Links and Lists rotors (system types, so VoiceOver names them)
  and a "Changed text" rotor over the orange runs, shown only while orange shows. They go on the
  text views themselves (`accessibilityCustomRotors`: Mac `TextNavigationRotors` on
  `LineformTextView` and `MarkdownPreviewTextView`; iPhone `PhoneNavigationRotors.swift` on
  `LineformTextView` and `LineformReadView`), never as SwiftUI modifiers, and the views' value stays
  their text. The items are one pure package definition, `MarkdownNavigationItems` (source ranges
  for Write; the render's own ranges for Read, mapped through `.headingSourceRange` and
  `ReadSourceMarkMapper`), worked out only when VoiceOver searches and cached until the text or
  render changes (`NavigationItemsCache`). Headings are the outline's (never inside a fence, math or
  front matter); links are their labels; a list is one item (as Safari's rotor). Landing scrolls the
  item into view and leaves the caret and selection alone; Write searches start at the caret, Read
  at the top of the visible page. The Mac's delegate is `@unchecked Sendable` and fills its result
  inside `MainActor.assumeIsolated` (AppKit asks on main; the protocol is not MainActor). The rotor
  holds its delegate weakly, so `TextNavigationRotors` keeps them alive.
- Read-mode overlay affordances (code copy, image Reconnect, task checkboxes) are drawn geometry
  activated by hit-testing, so they exist for assistive tech only through
  `accessibilityCustomActions`; sidebar row actions are mirrored from the context menu into
  `.accessibilityActions`. Keep both mirrors when adding an affordance of either kind.

## Integration audit notes

- `MainMenuIconDecorator` observes every `NSMenu` because SwiftUI builds some command menus while
  detached. App-owned context menus must therefore carry
  `MainMenuIconDecorator.excludedMenuIdentifier`; narrowing observation to the visible main menu
  breaks icon decoration when SwiftUI swaps a detached menu into place.
- The app supplies its own **Spelling and Grammar** submenu because SwiftUI does not build one for
  this command tree. Its rows need explicit icon mappings and responder-chain actions.
- `LineformAppIntents.noteTitle(from:)` rejects only characters that cannot appear in filenames
  and preserves non-ASCII scripts. An ASCII allowlist collapses many languages to “New Note” and
  creates filename collisions.

## Reading presets keep their own edits

Next round, Build 1 (2026-11-27): the built-in presets are two groups, `ReadingPreset.themes`
(Original, Quiet, Paper, Code, Calm, Focus) and `ReadingPreset.accessibility` (Low vision, Dyslexia,
Listening, with new fixed ids). The old Accessible, Dyslexia, Low Light and High Contrast presets are
retired; a stored override for a retired id is ignored. Each profile also keeps a page tint
(`PageTint`), Line Focus (`LineFocus`) and Word Highlight When Reading Aloud, stored as optional
keys (nil = default) so older profiles still decode and an unknown value decodes as the default.
Increase Contrast is a setting (`Lineform.settings.increaseContrast`), OR'd with the system's
(`IncreaseContrast.isEffective`), and reaches drawing only as the display profile's
`increasesContrast` (never encoded). Export pins `pageTint = .themeOwn` and
`increasesContrast = false`.

`ReadingProfileStore` holds one `activePresetID` (`Lineform.activeReadingPresetID`) and a per-preset
override map (`Lineform.readingPresetOverrides`, JSON `[uuidString: ReadingProfile]`). `update(_:)` writes
the edited profile into the active preset's slot; `applyPreset` loads the override if present, else the
pristine preset. "Reset to Default" calls `resetCurrentPreset()`, which clears only the active preset's
override (no active preset → `resetToDefault()`). The legacy `Lineform.activeReadingProfile` key is still
written, and on first launch of this scheme it is filed into its matching preset's slot (by profile id,
falling back to `matchingPresetID`). Overrides store the user's real profile; Automatic Dark Mode still
derives its display profile on top of it. Card selection follows `activePresetID`, not profile equality.

## Change marks: iCloud key-value store (next round, Build 4, 2026-11-27)

Both apps' RELEASE entitlements (`Lineform/Lineform.entitlements`,
`LineformiOS/LineformiOS.entitlements`) carry `com.apple.developer.ubiquity-kvstore-identifier` =
`$(TeamIdentifierPrefix)com.lineform.app`, the one shared store the Mac and iPhone use for the
change marks' save/seen fingerprints (`SaveFingerprintStore`, day keys `fp.v1.YYYY-MM-DD` and
`seen.v1.YYYY-MM-DD`, 30-day and 256 KB budgets). Debug entitlements stay empty (the iCloud rule:
an ad-hoc-signed test host cannot satisfy it), and Debug and tests use the in-memory store
(`ReleaseResourceTests`, `PhoneReleaseResourceTests` assert both). The records are made lazily —
the first document seen with a file, the first write, or the Files tab on screen — never in
`applicationDidFinishLaunching`. Adding the entitlement is a capability change: the App ID needs
iCloud with key-value storage and both provisioning profiles must be regenerated and their whole
`Entitlements` dict read before the next archive (postmortem 2026-07-02;
`docs/release/app-store-release.md` § 2 and § 5). No required-reason API is added:
`NSUbiquitousKeyValueStore` is not one, and the stats use the file-timestamp reasons already
declared on iPhone (the Mac ships no manifest).

Strings: "Changed since you last opened it", "Edited by %@" and the plural "Updated, %lld changes"
are in both apps' catalogs with the same six translations; the key's rows are package strings
(`MarkdownReference`, "What the marks mean").

## Age range (AB 1043)

California's Digital Age Assurance Act (AB 1043) starts 2027-01-01. It covers every app downloaded in
California, whether or not it is made for children: the app asks the system for the person's age range
when it is downloaded and launched, and whatever comes back counts as known (owner, 2026-12-26).

- Both apps ask once per launch through Apple's Declared Age Range (`Lineform/App/AgeSignalCheck.swift`,
  one file in both targets), with Apple's bands 13 / 16 / 18. Apple decides whether the law reaches
  this person (`requiredRegulatoryFeatures` contains `.declaredAgeRangeRequired`, macOS/iOS 26.4+;
  `isEligibleForAgeFeatures` on 26.2–26.3; nothing before). Lineform never guesses from location.
- When: iPhone, after the launch restore and once first run is gone (`AgeSignalLaunchCheck` on
  `DocumentScreen`); Mac, over the first visible document window, which the first-launch intro hides
  until it closes. Never under XCTest. macOS 14–25 has no age range: recorded as not required.
- `AgeSignal` (LineformCore) keeps the answer on this device only (`UserDefaults.standard`, never synced
  or sent). Lineform collects nothing about the person, so the answer changes nothing in the app. If a
  feature ever collects or shares personal data, check it against the known range first.
- Prompt spacing: the first answer (share or decline) counts as an ask for `PromptSpacing`, since that is
  when Apple's sheet shows. What's New waits until the check has run on an earlier launch
  (`WhatsNewGate`), so the two never land in the same launch.
- The `com.apple.developer.declared-age-range` entitlement is Release only on both apps (ad-hoc Debug
  can't carry it; the request fails quietly there). The App ID needs the Declared Age Range capability
  and both profiles must be regenerated before the next archive (`docs/release/app-store-release.md`).
- The package never imports DeclaredAgeRange: its module re-exports SwiftUI (`PackagePurityTests`).
