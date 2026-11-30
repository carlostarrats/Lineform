# Workspace Folders — Design

Status: design, agreed in conversation 2026-11-27, not yet planned or built. No code has changed.

Source of truth: `docs/research/2026-11-27-decisions-record.md`, item 11 (triage items 35, 36, 38,
39, 61, 62). Where this spec and the record disagree, the record wins. Carlos's exact words are in
`docs/research/2026-11-27-carlos-messages.md`. Code evidence for today's state is in
`docs/research/2026-11-27-what-else-verification-and-triage.md`.

Mockups (approximate; existing app designs stay as they are, builds add only what is new):
- `Lineform-mobile/docs/mockups/read-mode-marks-and-folders.html`, tab **Folders** (the iPhone
  Settings flow).
- `Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html`, tab **Folders (Mac)** (open-folder
  symbol and sidebar width). Open it through a local web server or Safari.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a choice made
while writing this spec that the owner has not confirmed; the builder may revisit those. Ten
larger calls made after the first draft are listed under **Decided (Claude's calls, for Carlos
to review)** at the end, and the body follows them.

---

## 1. Problem

- People keep notes outside iCloud: in Dropbox, in a Git repo (Working Copy), on a home server,
  in Nextcloud. Lineform should show those folders without any sign-in and without a sync fee.
- **iPhone:** there is no way to add a folder today. Files shows only iCloud and On My iPhone.
  `FilesSection.phoneRoots` filters the Workspace root out, and `FilesStore.chooseWorkspace` has no
  caller (`LineformiOS/Menu/FilesSection.swift:240-242`, `LineformiOS/Menu/FilesStore.swift:570`).
- **Mac:** the store holds exactly one folder, `OutlineFileBrowserStore.workspaceURL`, with one
  bookmark key, one held scope, one FSEvents monitor and one snapshot
  (`Lineform/Outline/OutlineSidebarView.swift:1199-1216`). People with several projects have to
  keep pressing Change.
- **Mac sidebar:** an expanded folder shows `chevron.down`, never an open folder
  (`OutlineSidebarView.swift`, `treeItemSystemImage`). The sidebar stops at 300 pt
  (`minimumColumnWidth` 220 / `idealColumnWidth` 260 / `maximumColumnWidth` 300,
  `OutlineSidebarView.swift:259-261`, used at `:449` and `EditorContainerView.swift:192-196`), so
  long file names are always cut.
- **Settings:** Clear Version History sits close to ordinary switches. It deletes, so it should
  stand apart.

What this spec adds:
1. Settings › Files › **Workspace Folders**, a switch, **off by default**. iCloud stays the default.
2. **Add Folder…** opens Apple's folder picker. One picker for everything. No sign-in to any
   provider inside Lineform.
3. **You start with one workspace and can add more**, on Mac and iPhone, with the same rows,
   spacing and treatment.
4. Each row shows the folder name and where it lives ("Notes · Dropbox"), and can be removed.
5. Copy that says what works.
6. Clear Version History in its own group at the bottom, in red.
7. Mac: an open-folder symbol for an expanded folder.
8. Mac: the sidebar drags up to 480 pt and remembers its width.
9. A help page, "Dropbox, Git, or any folder", written after the device tests.

## 2. Behaviour on Mac

### 2.1 Settings

- The Settings modal (`SettingsModal`, `Lineform/App/SettingsView.swift`) gets a **Workspace
  Folders** switch. Title, note and switch follow the existing `settingRow` pattern (title, note
  under it, switch on the right, dividers between rows).
- **Off by default only for people with no workspace.** A Mac that already has a workspace keeps
  it: the switch starts on, and that folder is the first row (decided 1).
- Note under the switch, Mac wording (decided 6): "Show folders from Dropbox, Google Drive,
  OneDrive, Nextcloud, a server, or any folder on your Mac." Their Mac apps place real folders on
  the Mac, so they all work as folders here. The Mac note has no "single files only" line.
- When the switch is on, the rows below it show:
  - one row per workspace: the folder name, then where it lives in the secondary ink, then a
    remove button (×). Example: "Notes · Dropbox".
  - an **Add Folder…** row last.
- When the switch is off, the rows are hidden. The list is kept, so turning the switch back on
  brings the same folders back (the mockup keeps its list while off).
- **Clear Version History** moves to its own group, last in the modal, with space above it, in
  red (`.destructive`). The confirmation alert and its wording stay as they are
  (`clearHistoryConfirmTitle`, `clearHistoryConfirmMessage`).

### 2.2 Add Folder…

- Opens the native `NSOpenPanel`, as today's Choose does (`chooseWorkspaceFolder()`): folders
  only, one at a time, **attached as a sheet to the key Lineform window**, asynchronous `begin`
  fallback, never `runModal()`. This is a load-bearing invariant (CLAUDE.md, Files sidebar).
- The panel allows New Folder (`canCreateDirectories = true`). Today it is `false`; the record
  says Apple's picker "has New Folder built in", and it is the answer to "what if the folder
  doesn't exist yet" (Carlos, mockup review 1).
- Title stays "Choose a Lineform Workspace". The message stays: it names Lineform's Files sidebar
  and says the files stay where they are. Prompt "Choose" becomes "Add" **[Claude's call]**.
- **Nothing is scanned before the writer accepts a folder.** Then: make the security-scoped
  bookmark, hold the scope, append the workspace, scan it.

### 2.3 Several workspaces in the store

`OutlineFileBrowserStore` moves from one `workspaceURL` to an ordered list of workspaces. Every
rule that holds for the one workspace today holds for **each** workspace:

| Today (one) | After (each workspace) |
|---|---|
| `workspaceURL` (`private(set)`) | `url`, `private(set)`, written only through the store |
| `workspaceBookmarkDefaultsKey` | its own bookmark, in one ordered list under a new key |
| `heldWorkspaceScopeURL`, `holdWorkspaceScope`, `releaseWorkspaceScope` | its own held scope, begun when its bookmark resolves or it is added, held until it is removed or the store deinits, balanced begin/end |
| `workspaceMonitor` | its own `DirectoryEventMonitor`, started and stopped with Files-tab visibility |
| `retargetWorkspaceWatcher()` | per workspace: **every** write to a workspace's URL tears down that workspace's stream (and its pending rescan) |
| `pendingWorkspaceRescan`, `scheduleWorkspaceRescan` | per workspace, same `directoryRescanDebounceInterval` (must stay above `DirectoryEventMonitor.coalescingLatency`) |
| `workspaceScanGeneration`, `applyWorkspaceScan` | per workspace; a scan applies only if its generation and URL still match that workspace |
| `workspaceSnapshotDefaultsKey`, `lastWorkspaceItems` | its own cached snapshot, so the first frame after launch shows each saved tree |
| `workspaceRoot` (one `OutlineFileRoot`, id `"workspace"`) | one root per workspace, with a stable id per workspace (not the path) |

- **Identity.** A workspace's id is a UUID made when it is added **[Claude's call]**. Collapse
  state, snapshots and the scan generation key on it, so a rename in Finder keeps them.
- **Order.** Workspaces show in the order they were added, below the iCloud root **[Claude's
  call]**: iCloud stays the default and stays first.
- **Sort.** One sort serves every root, as today (one global Sort row, the two keys reconciled at
  load). No per-workspace sort.
- **Init rule.** Persisted lists load through `Published(initialValue:)` backing storage, never a
  plain assignment in `init` (a didSet there runs the forbidden iCloud scan).
- **Laziness.** Nothing new runs at launch or view construction. Init loads snapshots and resolves
  bookmarks only; the iCloud scan still runs only when the Files tab appears.
- **Per window.** The store is per window (owned by `EditorContainerView`). Settings changes reach
  every window the way Show Hidden Folders does today: a broadcast, applied by a window only while
  its Files tab is visible, reconciled on the tab's next `onAppear`. Each window's store holds its
  own scopes; start/stop are counted by the system, so each store balances its own.
- **Migration.** The existing single bookmark (`Lineform.outline.workspaceBookmark`), its snapshot
  and its sort carry over as the first workspace. The old keys are read once and left in place
  **[Claude's call]**, so a downgrade still finds its folder. When a bookmark exists at migration,
  the Workspace Folders switch is stored as on (decided 1). With no bookmark it stays off.

### 2.4 The sidebar

- Each workspace is its own root section on the existing root card (`rootCardIsExpanded`, solid
  when closed, fading to transparent through its real content height). The same chevrons, icon
  column (`sidebarIconColumnLeading`), indent step and flat lazy tree (`visibleFileRows` +
  `LazyVStack`) are used. No new tree code: the flattener takes all roots.
- The root title is the folder's name (`workspaceTitle(for:)`), with the full path as the
  `.help()` tooltip and the `~`-relative path in the empty state, as today. Two roots with the same
  name are told apart by their location text (2.6) and tooltip.
- The "Allow root folders to expand and collapse" setting covers every root. Its adaptive default
  ("collapsible only while the iCloud root is visible") becomes "collapsible while more than one
  root is visible" **[Claude's call]**.
- The sidebar keeps its Choose / Change pill (decided 2). It now opens **Add Folder…** (the same
  `NSOpenPanel` sheet as 2.2). Managing the list (removing, seeing every folder) is in Settings.
  The near-black first-run Choose and the quiet grey Change keep their current looks.
- Consumers of the one workspace move to the list:
  - ⌘K quick open and All Files search read every visible root (`QuickOpenIndex`,
    `CrossFileSearchModel`, `ReissueCrossFileSearchOnRootChange` at
    `EditorContainerView.swift:822`).
  - `refreshRoots(affecting:)` re-scans only the workspace(s) whose folder contains the URL.
  - `NewDocumentSaveLocation.preferredDirectory` (`Lineform/Editor/SaveAsExport.swift:89-97`,
    called at `EditorContainerView.swift:2297` and `:2981`) proposes the first workspace
    **[Claude's call]**. It is still only a proposal; the panel lets the writer go anywhere.

### 2.5 Removing a workspace

- × removes the row at once, with no confirmation (as in the mockup). It only stops showing the
  folder. **The files are untouched.** Nothing is deleted, moved or written.
- Its bookmark, snapshot and collapse state are dropped; its monitor stops; its pending rescan is
  cancelled.
- **Its scope is released only when no open tab in that window holds a file under it.** A tab
  opened from the folder reads and autosaves under that held scope; releasing it while the tab is
  open brings back the 1.1.1 "you don't have permission" bug, this time mid-session **[Claude's
  call on the mechanism]**. The scope is released when the last such tab closes or moves away.
- The same holds when the switch is turned off.

### 2.6 Where it lives

- The row and the root show the provider or place: "Dropbox", "Working Copy", "iCloud Drive", a
  server's name, "This Mac" for a local folder **[Claude's call on "This Mac"]**.
- Read from the folder's resource values: on the Mac a File Provider folder sits under
  `~/Library/CloudStorage/<Provider>-…`, a server under `/Volumes/<name>`. The builder confirms the
  exact keys on a real Mac and iPhone (`volumeLocalizedName`, the File Provider domain display name,
  `ubiquitousItemContainerDisplayName` for iCloud Drive). When nothing can be read, the row shows
  only the name. It never shows a raw path or a domain identifier.

### 2.7 Open-folder symbol

- An expanded folder shows a custom **open folder** symbol in the one icon column, in place of
  today's `chevron.down`. It is drawn as a custom SF Symbol (template exported from the SF Symbols
  app, all weights and scales, monochrome), so it matches `folder` in weight, size and baseline.
  Apple has no open-folder symbol.
- A collapsed folder keeps `folder`, and hover still previews `chevron.right`.
- Dropped: Apple's `folder.fill`, and chevron only.
- Root headers keep their separate chevrons; only tree rows change.
- Hovering an expanded folder shows the normal row hover fill and nothing else; the open-folder
  symbol stays (decided 5).

### 2.8 Sidebar width

- `maximumColumnWidth` goes from 300 to **480 pt**, in both places it is used (the column width
  in `EditorContainerView` and the `.frame(maxWidth:)` in `OutlineSidebarView`). Minimum (220)
  and ideal (260) stay.
- **It remembers its width.** The last width the writer dragged to is saved and used for new
  windows and the next launch **[Claude's call: one app-wide value, not per window]**.
- Long names still end in "…" when cut.
- The sidebar toggle rules are untouched: the owned toggle, its flexible space, the tracking
  separator that stays pinned while the sidebar resizes, and AppKit's animated `toggleSidebar:`.
- The editor keeps its minimum width. When the window is too narrow for the saved width plus the
  editor's minimum, the sidebar takes what is left, never the editor's minimum **[Claude's call]**.

## 3. Behaviour on iPhone

### 3.1 Settings

- The word menu's Settings (`LineformiOS/Menu/SettingsSection.swift`), Files group, gets a
  **Workspace Folders** switch after "Sort folders by", as in the mockup. Off by default.
- The switch has **no visible caption**. Its explanation is the VoiceOver hint only, like every
  other iPhone Settings row (decided 7): "Show folders from Dropbox, Working Copy, Nextcloud or a
  server connected in Files. Google Drive and OneDrive give single files only." The mockup's
  visible caption is not built.
- On: one row per workspace (name, then where it lives in `PhoneInk` secondary, then a round ×),
  then **Add Folder…**. Rows use the existing word-menu row metrics (`WordMenuChrome.swift`: 40 pt
  rows, 44 pt targets).
- Off: the rows are hidden; the list is kept.
- **Clear Version History** stays last, on its own, in red, with space above it. Today it is
  already its own "History" group with `isDestructive: true`; the change is that it stays last
  after the new rows. The "History" label stays as it is (decided 8).

### 3.2 Add Folder…

- Opens Apple's folder picker: `.fileImporter(allowedContentTypes: [.folder])`, the path the
  dormant code already documents (`iphone-app.md`, Files ▸ Workspace). It has New Folder built in.
- Dropbox, Working Copy, Nextcloud and servers added in Files (Connect to Server) appear there
  through their own apps. Lineform never sees an account or password.
- On accept, `FilesStore` does what `chooseWorkspace(_:)` does today, per workspace: start the
  scope, make a plain bookmark (`.withSecurityScope` is macOS only; on iOS a bookmark made while
  the scope is held carries the grant), append it, scan while Files is visible.

### 3.3 Several workspaces in the store

- `FilesRootID.workspace` (one case) becomes one root per workspace with a stable id **[Claude's
  call: `case workspace(UUID)`]**. `roots` lists iCloud, On My iPhone, then each workspace in the
  order added.
- Each workspace has its own bookmark, held scope, state (`.available` / `.unavailable`),
  `DocumentFolderMonitor` while Files is on screen, and scan (latest wins per root).
- `FilesStore.shared` lives as long as the app, so scopes are held for the app's lifetime unless a
  workspace is removed (3.5).
- Bookmarks re-resolve at launch and are refreshed when stale, as `loadWorkspaceBookmark()` does
  today. Nothing is scanned until Files or a file search is on screen.
- Migration: an existing `Lineform.outline.workspaceBookmark` on the phone (possible only from an
  old build) carries over as the first workspace.

### 3.4 Files

- `phoneRoots` stops filtering workspaces out. Each workspace shows **beside iCloud and On My
  iPhone** (mockup), with the same heading treatment: folder icon, its name, its folders as rows,
  its own documents as rows, and the Lineform-blue round + that makes a document there
  **[Claude's call on the +]**.
- An unavailable workspace keeps its heading and says "Workspace folder unavailable" (the existing
  notice), never an empty list.
- Recent, Files' search, Export & Print's chooser and the App Intents entity list all read
  `phoneRoots` today. Workspaces join all four, like iCloud and On My iPhone (decided 4). The
  App Intents entity id is root + path, so it uses the workspace's stable id, never its folder
  path alone. Spotlight indexing of workspace files follows the same rule as the other roots
  **[Claude's call]**.
- Rename and Trash inside a workspace are coordinated (`.forMoving`), as everywhere on iPhone.
  A provider that refuses `trashItem` gets the existing error notice. There is no `removeItem`
  path.
- Moves between a workspace and iCloud or On My iPhone stay refused (`.cannotMove`), as today.

### 3.5 Removing a workspace

- Same as the Mac: × removes it at once; files untouched; bookmark and monitor dropped.
- If the open document lives in it, the scope is held until that document is replaced, so its
  next autosave still works **[Claude's call]**.

## 4. iPad and Duo (later: only what would change)

- iPad and iPhone Duo come after iPhone and Mac settle, so this design moves over once.
- The Settings rows and the picker carry over as they are.
- What would change: on the open Duo and iPad there is room for a sidebar, so the Mac's root
  sections, open-folder symbol and adjustable width may apply there instead of the iPhone's word
  menu. That is part of the parked layout questions (record row 58, and row 11 "note list with
  previews").
- The 480 pt width and the remembered width are Mac-only until then.

## 5. Accessibility

**VoiceOver**
- The switch: label "Workspace Folders"; its caption is also its hint.
- Each workspace row reads as one element: "Notes, Dropbox". The × is its own button, "Remove
  Notes", and is also a custom action on the row.
- Add Folder… is a button. After a folder is added, VoiceOver announces "Added Notes" **[Claude's
  call]**; after a remove, "Removed Notes".
- Mac sidebar: an expanded folder's state is announced as expanded or collapsed, not as the
  symbol's name. The open-folder symbol is decorative to assistive tech. Row actions stay mirrored
  through the shared `rowActionButtons` builder.
- The sidebar's resize stays the system split-view divider, which VoiceOver can already adjust.

**Dynamic Type**
- iPhone: all of these rows are chrome and follow Dynamic Type. At large sizes the location wraps
  under the name instead of cutting it **[Claude's call]**. The × keeps its 44 pt target.
- Mac: Settings rows follow the system text size as the existing rows do.
- Document text is unaffected (it follows the reading profile).

**Reduce Motion**
- Rows appear and go without movement. The root card and the sidebar's own resize are unchanged.

**Increase Contrast**
- The location text uses the existing secondary inks (`PhoneInk` on iPhone, the sidebar's
  secondary on Mac), which already pass AA through `Theme.readableInk`. The red Clear Version
  History must pass AA on both chrome modes, and darkens with Increase Contrast.
- The open-folder symbol uses the same ink as `folder`.

## 6. Files

**Verified paths (read for this spec)**
- `Lineform/Outline/OutlineSidebarView.swift`: `OutlineFileBrowserStore` (`workspaceURL`,
  `workspaceRoot`, `chooseWorkspaceFolder`, `folderSelectionPanel`, `loadWorkspaceBookmark`,
  `resolveBookmark`, `holdWorkspaceScope`, `releaseWorkspaceScope`, `retargetWorkspaceWatcher`,
  `setWorkspaceURL`, `refreshWorkspaceRoot`, `applyWorkspaceScan`, `refreshRoots(affecting:)`,
  `SecurityScopedResourceAccessing`), the column-width constants, `treeItemSystemImage`, the
  Choose/Change pill.
- `Lineform/Outline/DirectoryEventMonitor.swift`.
- `Lineform/Editor/EditorContainerView.swift`: `navigationSplitViewColumnWidth`, cross-file search
  reissue, save-panel proposals.
- `Lineform/Editor/SaveAsExport.swift`: `NewDocumentSaveLocation`.
- `Lineform/App/SettingsView.swift`: `SettingsModal`, `clearHistoryRow`, `allowCollapseBinding`.
- `LineformiOS/Menu/FilesStore.swift`: `FilesRootID`, `FilesRoot`, `roots`,
  `WorkspaceBookmarking`, `LiveWorkspaceBookmarks`, `loadWorkspaceBookmark`,
  `checkWorkspaceFolder`, `chooseWorkspace`, `holdScope`, `releaseScope`.
- `LineformiOS/Menu/FilesSection.swift`: `phoneRoots`, `heading(for:)`.
- `LineformiOS/Menu/SettingsSection.swift`, `LineformiOS/Menu/WordMenuChrome.swift`.
- `LineformiOS/Menu/SearchController.swift`, `LineformiOS/Menu/ExportPrintSection.swift`,
  `LineformiOS/Integration/PhoneAppIntents.swift` (all read `phoneRoots`).
- `Packages/LineformCore/Sources/LineformCore/App/LineformSettingKeys.swift`
  (`workspaceBookmark`, `workspaceSnapshot`, `workspaceSortOrder`).
- `Packages/LineformCore/Sources/LineformCore/Documents/FileIdentity.swift`.
- `Lineform/Lineform.entitlements`, `Lineform/Info.plist`, `LineformiOS/Info.plist`.
- `Lineform/Resources/Help.md`.

**New files** **[Claude's call on names and placement]**
- `Packages/LineformCore/Sources/LineformCore/Documents/WorkspaceFolderList.swift`: the pure list
  both apps share. Ordered entries (id, bookmark data, last known name, location label), add
  (duplicate and overlap rules from section 7), remove, persistence under one new key, and the
  one-time migration from the single bookmark. No AppKit or UIKit.
- `Packages/LineformCore/Sources/LineformCore/Documents/WorkspaceLocationLabel.swift`: URL resource
  values → "Dropbox" / "Working Copy" / server name / nil. Platform-neutral, or under `Platform/`
  if it needs a platform branch.
- `Lineform/App/WorkspaceFoldersSettingsRows.swift`: the Mac rows, Add Folder… and ×.
- `LineformiOS/Menu/WorkspaceFoldersRows.swift`: the iPhone rows, caption, Add Folder… and ×.
- `Lineform/Resources/Assets.xcassets/folder.open.symbolset/`: the custom symbol. If the iPad
  later needs it, it moves to a shared asset catalog.
- New keys in `LineformSettingKeys`: the workspace list, the Workspace Folders switch, the
  sidebar width.
- New strings in both catalogs, all six languages. Shared English text reuses the same key.
- Docs to update in the same change: `docs/architecture/files-sidebar.md` (several workspaces;
  each workspace keeps every watcher and scope rule), `docs/architecture/iphone-app.md` (Files no
  longer dormant), and the Files sidebar lines in `CLAUDE.md` (the `retargetWorkspaceWatcher`
  invariant becomes per workspace).

**Help page (item 38)**
- Written **after** the device tests (Tests that wait for the build, item 36). Title: "Dropbox,
  Git, or any folder".
- Content, in plain short sentences:
  - iCloud is the default. Workspace Folders is for folders that live somewhere else.
  - Turn on Settings › Files › Workspace Folders, then Add Folder…. Apple's picker opens. Make a
    new folder there if you need one.
  - No sign-in inside Lineform. Sign in once in the Dropbox or Working Copy app; that app adds
    itself to the picker.
  - What works on iPhone: Dropbox, Working Copy, Nextcloud, servers connected in Files. Google
    Drive and OneDrive give single files only there.
  - What works on the Mac: Dropbox, Google Drive, OneDrive, Nextcloud and servers, because their
    Mac apps give real folders.
  - One workspace can't sit inside another, and a folder can't be added twice.
  - Removing a folder only stops showing it. Your files stay where they are.
  - Lineform writes nothing extra into your folders.
  - Git: Lineform doesn't commit or push. Working Copy (iPhone) or your Git tool (Mac) does.
- Only behaviour the device tests confirmed goes on the page.
- It lives in two places (decided 9): a section in the bundled help (`Lineform/Resources/Help.md`,
  and the iPhone's bundled help when it has one) and a page on lineform.app (`web/`). Both say the
  same thing.

## 7. Edge cases

**Stale bookmarks**
- A stale bookmark is refreshed under the same entry when it resolves, as today (Mac
  `resolveBookmark`, iPhone `loadWorkspaceBookmark`).
- A bookmark that no longer resolves leaves its row in Settings, marked unavailable, and its root
  shows the unavailable state (Mac `folder.badge.questionmark` + cached snapshot; iPhone "Workspace
  folder unavailable"). It is never removed silently **[Claude's call]**. The writer removes it or
  adds the folder again.
- **Relaunch is the test.** A same-session `NSOpenPanel` grant hides bookmark bugs. Every new
  workspace path is checked after a relaunch (postmortem 2026-07-02, Incident 2).

**Folder renamed or moved**
- The bookmark follows it. The store re-points that workspace's URL **and calls that workspace's
  `retargetWorkspaceWatcher()`** in the same step. FSEvents is bound to a path string with no
  `kFSEventStreamCreateFlagWatchRoot`, so a missed retarget leaves a dead stream while the tree
  still looks right.
- The row and root take the new name. Collapse state survives (it keys on the workspace id).
- Open tabs follow through the existing `onExternalMove` / `noteMoved` path.

**Folder deleted**
- The root shows the unavailable state with its cached snapshot. History prune still needs
  positive evidence: an unavailable workspace is not evidence that its files are gone.
- An open document from it follows today's rule (Mac: the tab keeps its text; iPhone: text stays
  on screen and is never written back to the missing path).

**Provider offline**
- A server that is not mounted, or a provider that is signed out, reads as unavailable. Nothing is
  deleted or forgotten.
- Files that are only in the cloud (Dropbox online-only, File Provider dataless files) are fetched
  by the provider on a coordinated read. The builder confirms on a device that opening one waits
  and then opens, and that a failure shows a notice, never an empty document (item 36, including
  leaving mid-edit).
- iCloud's placeholder rules (`.Name.icloud` stubs, `isICloudPlaceholder`) are iCloud-only. They
  are not extended to other providers without a device test.

**Google Drive and OneDrive**
- On iPhone their File Providers offer single files, not folders, so they don't appear as
  choosable folders. The copy says so. One file can still open through Files
  (`LSSupportsOpeningDocumentsInPlace`) or Open in Lineform, as today.
- On the Mac, Google Drive for desktop and OneDrive place real folders under
  `~/Library/CloudStorage`, so they work as workspaces there, and the Mac copy says so (decided 6).

**Same folder added twice**
- Not added. Compared with `FileIdentity`, not by path string. The picker's answer shows "This
  folder is already inside “Notes”." and nothing is added (decided 3; the same message as an
  overlap). VoiceOver announces it.

**Overlapping folders** (one workspace inside another)
- Not allowed (decided 3). A folder inside an existing workspace, or one that contains an existing
  workspace, is refused with "This folder is already inside “Notes”." (the existing workspace's
  name), and nothing is added. For a folder that contains an existing workspace the same message
  names that workspace **[Claude's call on reusing the wording]**.
- The check compares resolved, standardized paths on a component boundary (never a bare
  `hasPrefix`), and runs on every add, including migration.
- Two workspaces that come to overlap later (a folder moved in Finder) both stay; the rule applies
  only when adding **[Claude's call]**. Tabs still dedupe through `FileIdentity`.

**iCloud container chosen as a workspace**
- Choosing Lineform's own iCloud folder, or On My iPhone › Lineform, is not added: it already shows
  as its own root (the mockup's picker ignores iCloud Drive and On My iPhone). A short note says
  where it already is **[Claude's call on the note]**.
- A folder **inside** Lineform's iCloud folder or On My iPhone › Lineform is refused like any
  overlap: "This folder is already inside “Lineform”." (decided 3).
- Another iCloud Drive folder (outside Lineform's container) is allowed. Its files are not covered
  by the iCloud root's `ensureDownloaded`, so they behave like any provider's files.

**Many files**
- The tree stays flat and lazy. Each workspace scans off the main thread with
  `OutlineFileScanner` to its depth limit, debounced, latest wins.
- Several workspaces scan independently; one slow server never blocks another root or typing.
- ⌘K and All Files search cover every visible root with no per-folder cap, as today. Their cost
  grows with the total; measure with three large workspaces before shipping **[Claude's call]**.
- There is no limit on the number of workspaces (decided 10). Settings rows and the sidebar are
  already lazy or short enough; the measurement above is the guard.

**No iCloud and the switch off (Mac)**
- A Mac with no iCloud (signed out, or any Debug build) and no workspace has no root to show.
  The Files tab keeps showing the sidebar's Choose pill (decided 2), which opens Add Folder…, so
  it is never a blank tab. Existing users with a workspace keep it on (decided 1).

## 8. What stays unchanged

- iCloud is the default and stays first. Its laziness (scanned only when Files appears), its
  hidden/dimmed root states and `ensureDownloaded` are untouched.
- On iPhone, On My iPhone always shows.
- No sign-in, no account, no provider SDK, no per-provider page. Settings stays the one page;
  a two-column page like Connect Your AI isn't needed.
- Nothing is written into anyone's folders. No `.lineform/` folder, no xattrs.
- The workspace chooser stays a native, asynchronous `NSOpenPanel` sheet on the key window.
- Mac rename and Trash stay uncoordinated; iPhone rename and Trash stay coordinated. Trash is
  `trashItem` only. No folder delete.
- Click switches the current tab in place; ⌘-click opens a new tab.
- Show Hidden Folders, `node_modules` and `.git` exclusion, the document-only tree, the one global
  Sort row.
- The `usesDarkChrome` threading rule for every sidebar sub-view and dynamic `NSColor`.
- Clear Version History's behaviour and confirmation (only its place and colour change).
- Moves between a workspace and iCloud or On My iPhone stay refused.
- Each device keeps its own workspace list. Bookmarks don't sync, and a Mac path means nothing on
  an iPhone.

## 9. Tests

Per CLAUDE.md "What to test": test what can lose or misplace the writer's files or access, not
design values. No tests that pin a spacing, size, colour, icon name or width number.

**Mac (`LineformTests/OutlineSidebarViewTests.swift`, `LineformSettingsTests.swift`,
`SettingsClearHistoryTests.swift`)**
- Each workspace's scope is begun once when its bookmark resolves, never ended by re-scans, and
  ended exactly once on remove and on deinit (the existing `SecurityScopedResourceAccessing`
  double, now per workspace).
- Removing a workspace while a tab holds a file under it keeps the scope until that tab goes.
- A bookmark that re-resolves to a new path (rename in Finder) retargets **that** workspace's
  watcher and no other. The existing rename test, per workspace.
- A scan for workspace A never lands in workspace B; a scan from before a remove is dropped
  (generation and URL guards).
- `refreshRoots(affecting:)` re-scans only the workspace that contains the URL.
- Migration: an existing single bookmark becomes the first workspace with its snapshot and sort;
  the old keys are left readable.
- Persisted lists load without running the iCloud scan in `init`.
- `NewDocumentSaveLocation` proposes the first workspace when iCloud is hidden.
- Clear Version History still clears every history and never touches a document.
- The rescan-debounce-exceeds-coalescing assertion still holds.

**iPhone (`LineformiOSTests/FilesStoreTests.swift`, `FilesSectionTests.swift`,
`SettingsTests.swift`, `SearchTests.swift`)**
- Add, relaunch (a fresh store over the same defaults), resolve, scan: through the
  `WorkspaceBookmarking` double. Stale bookmark refreshed; unresolvable bookmark reads unavailable
  and stays in the list.
- Remove while the open document is in that workspace: its next autosave still lands.
- Rename and Trash inside a workspace are coordinated and reach the open document's presenter.
- `phoneRoots` includes each workspace, so Recent, search, Export & Print's chooser and the App
  Intents entities see its files; an App Intents entity id survives a relaunch.
- `SettingsTests.testNoMacOrSidebarWordingInIPhoneStrings` covers the new strings.

**Shared (`Packages/LineformCore/Tests/LineformCoreTests`)**
- `WorkspaceFolderList`: duplicate refused through `FileIdentity`; a folder inside or containing
  a workspace refused (component boundary: `/a/Notes` vs `/a/Notes 2` is not an overlap);
  Lineform's own iCloud folder, the on-device folder and folders inside them refused; order kept;
  remove; round trip through persistence; migration turns the switch on only when a bookmark
  exists.
- `WorkspaceLocationLabel`: known locations give names; unknown gives nil, never a path.

**Gates**
- `LocalizationSourceSweepTests` and `LocalizationCatalogTests` in every scoped run (new strings
  in six languages).
- Contrast thresholds for the location ink and the red row (AA) are allowed tests.

**By hand (owner and device; listed in the record's "Tests that wait for the build")**
- Dropbox and Working Copy folders on a real iPhone, including leaving mid-edit (item 36).
- **Relaunch path on both apps:** add a folder, quit, relaunch, open a document from it, edit, and
  check the save reached disk. Release gate; same-session tests don't count.
- A server folder disconnected and reconnected.
- Three large workspaces: typing, ⌘K and All Files search stay smooth.

## 10. App Review / Info.plist notes

- **No new entitlements.** The Mac already has `com.apple.security.app-sandbox` and
  `com.apple.security.files.user-selected.read-write`, and today's workspace already makes
  security-scoped bookmarks with them. The builder confirms after a relaunch in a TestFlight
  build. Never add a `temporary-exception` entitlement.
- **No new Info.plist keys on iPhone.** The folder picker needs no usage string.
  `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` are already set. No
  `NSUbiquitousContainers` change.
- **No network.** Lineform makes no request for this; providers sync through their own apps.
  Privacy details in App Store Connect stay as they are (nothing collected). `Privacy.md` and
  `web/privacy.html` can say that folders you add stay where they are and Lineform writes nothing
  extra into them.
- Don't name Dropbox, Google or Microsoft in App Store metadata as integrations or partners. The
  in-app and help copy says what works with Apple's picker, which is a statement of compatibility.
- Before upload: Organizer's Validate App, then the TestFlight relaunch test above (CLAUDE.md
  Release Verification Gates).

---

## Decided (Claude's calls, for Carlos to review)

These were open in the first draft. Claude decided them on 2026-11-27, and the body follows
them. Carlos reviews them; any he changes go back into the body.

1. **Existing Mac workspaces stay.** A Mac that already has a workspace keeps it: the switch
   starts on, and that folder is the first row. Off by default only for people with none.
2. **The Mac sidebar keeps its Choose / Change pill.** It now opens Add Folder…. Managing the
   list is in Settings.
3. **No workspace inside another.** The picker answer shows "This folder is already inside
   “Notes”." and nothing is added. The same applies to adding the same folder twice, and to a
   folder inside Lineform's iCloud folder or On My iPhone › Lineform.
4. **On iPhone, workspaces join Recent, search, Export & Print and Shortcuts**, like iCloud and On
   My iPhone.
5. **Hovering an expanded folder (Mac)** shows the normal row hover. Nothing else changes.
6. **Mac copy** says Dropbox, Google Drive, OneDrive, Nextcloud and servers work as folders on
   the Mac, because their apps give real folders there. The iPhone copy keeps the "single files
   only" note for Google Drive and OneDrive.
7. **The iPhone switch has no visible caption.** Its explanation is the VoiceOver hint only,
   matching today's Settings rows.
8. **The iPhone "History" label stays** as it is.
9. **The help page** goes in the app's bundled help docs and on the website.
10. **No limit** on the number of workspaces.
