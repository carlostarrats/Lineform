# Change Marks — Design

Status: design, from the decisions record of 2026-11-27 (item 10, triage items 24, 25, 28 and part
of 48). Not yet planned or built. No code has changed.

Sources, in order of authority:

1. `docs/research/2026-11-27-decisions-record.md` § 10. Where anything below disagrees with it, the
   record wins.
2. Triage and code evidence: `docs/research/2026-11-27-what-else-verification-and-triage.md`
   (fourth pass, mockup reviews 1 and 2, "Your own edits on another device", "Current proposal").
3. Carlos's words: `docs/research/2026-11-27-carlos-messages.md` (messages 11–15 on own edits).
4. Approved mockup: `Lineform-mobile/docs/mockups/read-mode-marks-and-folders.html`, tabs Marks,
   Unread dots and Key. Mockups are approximate.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a choice made
while writing this spec that the owner has not confirmed; the builder may revisit those. The
answers to this spec's first-draft questions are in §14, "Decided (Claude's calls, for Carlos to
review)". The one point that was left open, the spelling squiggle, is now decided by Carlos (§14 item 4):
Apple's own look on both apps.

One mockup sentence is superseded. The mockup's Marks tab says the orange mark "shows whether the
file was open or closed". The record changed this: orange only while the file is open; a closed
file gets the dot instead. The Key tab's wording already says "while the file was open".

---

## 1. Problem

People now let agents and other apps rewrite their notes. Claude Code edits a plan. A co-worker
changes a shared file. Another device syncs a newer copy. Lineform reloads the new text quietly
(the "Updated" flash), but nothing says **what** changed, or **which files** changed while you were
elsewhere. Carlos: the marks must not be confused with the highlighter, History, spelling or AI.

Today:

- Live reload throws the old text away (`DocumentReloadController.applyDiskSnapshot` sets
  `lastSyncedText = diskText`; `EditorContainerView.applyReload` writes `document.text`; iPhone
  `OpenDocument.applyExternalChange` does the same). There is nothing to diff against.
- The Files sidebar (Mac) and Files cards (iPhone) show no sign that a file changed.
- AI text, once accepted, looks like your own text. History records authorship per passage
  (`HistoryVersion.author`), but only the Mac History sidebar shows it.
- Markdown Basics has no key for the marks.
- Live reload has not been checked against an agent's atomic replace (write a temp file, rename it
  over the original) [28].

Goals:

- Show text changed outside Lineform while the file is open (orange).
- Show files that changed while you weren't in them (amber dot).
- Never mark your own edits, on any of your devices.
- Show text you accepted from AI in lighter ink until you edit it or close the file.
- One key, "What the marks mean", in Markdown Basics on both apps.
- Confirm live reload survives atomic-rename saves.

Anti-goals (a failure even if it works):

- Anything written into the document, or into anyone's folder. No `.lineform/` folder, no hidden
  file attributes, no sidecar files.
- A private copy of any file's text. (Rejected: too much complexity.)
- Asking anyone to type their name.
- Marks that outlive the open file (orange, lighter ink), or a dot after your own edit.
- File names or paths in iCloud.
- Any cost while typing, or on the main thread for a 1 MB file.

## 2. The marks (both apps)

Every item ships on Mac and iPhone with the same treatment.

| Mark | Means | Where | Lasts |
|---|---|---|---|
| Orange highlight | Text changed outside Lineform while the file is open | Write, Read, Preview / Split | Until the file closes |
| Amber dot | The file changed while you weren't in it, and you might not know | Mac Files sidebar row, iPhone Files cards | Until you open it |
| Lighter ink | Words you accepted from an AI suggestion | Write, Read, Preview / Split | Until you edit those words or close the file |
| Purple underline, struck original | An AI suggestion still under review | The AI review overlay | Until Accept or Reject |
| Blue highlighter | Your selection | Unchanged | — |
| Squiggle | A possible misspelling | Write (Apple's own look on both apps, §14) | Unchanged |

### 2.1 Colours (approved, light / dark)

| Mark | Light | Dark |
|---|---|---|
| Orange highlight | `rgba(246,146,28,.22)` | `rgba(255,172,72,.27)` |
| Amber dot | `#E0A100`, darkened to reach 3:1 (see below) | `#F2B83A`, checked for 3:1 |
| AI underline | `#9B4DFF` | `#C69BFF` |
| AI text | the theme's secondary ink (`#6A6C70` on Original) | the theme's secondary ink |
| Spelling squiggle | Apple's standard red (Mac: AppKit's own; iPhone: drawn to match) | same |

- Light or dark follows the page, the same rule as the highlighter (`usesDarkChrome`).
- **The dot reaches 3:1** against the page or card it sits on, the minimum for non-text UI
  [Claude's call]. `#E0A100` on white measures 2.27:1, so the light-theme dot is darkened
  (same hue, lower lightness) until it reaches 3:1 on every light theme, page tint and card
  surface. The dark dot (`#F2B83A`, about 9:1 on `#1E1E1E`) gets the same check.
- Every ink still passes through `Theme.readableInk`. Body ink on the orange highlight must stay
  AA (4.5:1) on every theme and every page tint from item 8, like the blue
  (`HighlighterSelectionTests`).
- One definition both apps read: a new `ChangeMarkPalette` in the package, next to
  `HighlighterSelection` and `HistoryPalette` [Claude's call on the name and place].

### 2.2 Orange: what changed while open

- **What counts.** Any change that did not come from typing in this window: an agent, another app,
  another device's sync, another person. In practice: every applied live reload, and the
  background-tab and became-active reconciles that apply a reload.
- **How it is found.** At reload the old text is still in memory: it is the text being replaced
  (Mac `reloadController.lastSyncedText` before it is overwritten; iPhone `text` before
  `applyExternalChange` sets it). Lineform diffs old against new with the AI review's word diff
  (`AIWordDiff.tokens` and the LCS in `AIWordDiff.corrections(original:revised:)`,
  `Packages/LineformCore/Sources/LineformCore/AI/AIChangeBuilder.swift`). Each correction's
  replacement, placed in the new text, is one orange run.
- **The text applies first.** The reload is never held for the diff. The diff runs off the main
  thread; its ranges arrive afterwards and are dropped if the text changed in the meantime (the
  same exact-UTF-16 rule a late AI reply follows). A newer reload cancels an older diff.
- **Drawn like the blue highlighter, same strength, in orange.** Same stroke shape as
  `HighlighterSelection` (one stroke per line fragment, line breaks never painted), measured over
  the visible lines only. Drawn behind the glyphs. Never a text-storage attribute in the
  document's string, never in undo, never saved. Under the blue selection when they overlap
  [Claude's call].
- **Several reloads add up.** Marks from an earlier reload are carried through the next diff
  (unchanged text keeps them; text the next change replaced takes the new mark).
- **Your typing.** Text you type is never orange. Marks shift with your edits. Typing inside an
  orange run splits it; the untouched parts stay orange [Claude's call].
- **Deletions.** Removed text gets no mark this round. It has no range in the new text and draws
  nothing (Apple Notes doesn't mark deletions either) [Claude's call].
- **Nothing readable changed.** A change that is only line endings (CRLF ↔ LF) or only a BOM draws
  no orange. The "Updated" flash still shows [Claude's call].
- **Cleared when the file closes**: the tab or window closes, the sidebar or a Files card swaps
  the document, or the iPhone opens another file or New Document. Leaving Lineform for another
  app is not closing.
- **History and AI.** History mode draws only History (its own mode). The AI review overlay draws
  only the review. Orange comes back when either ends. A reload still ends both, as today.

### 2.3 Amber dot: changed while you weren't in it

- A small amber dot beside the file's name: in front of the title on iPhone cards (mockup), in the
  same place on the Mac sidebar row.
- Shown when all of these hold:
  1. This device has a **last-seen record** for the file (§2.4). A file never opened on this
     device gets no dot.
  2. The file changed since then.
  3. The change was neither yours nor already seen by you on another device (§2.5).
- **"Edited by Sam."** When the sync service names another editor (§2.5 B), the name shows where
  the file's modified date shows today: the Mac sidebar row's tooltip / subtitle and the iPhone
  card's meta line, as "Edited by Sam". It is also added to the VoiceOver label. Only when a name
  is known; no name, no line [Claude's call].
- Gone once you open the file. A file open in any tab or window gets no dot: orange covers it.
- Decided off the main thread, only while Files is on screen (the existing laziness: nothing is
  scanned at launch or view construction). The modification date is the cheap first check; a file
  is read and hashed only when its date moved. Results are cached by path, modification date and
  size, so a rescan does not hash again [Claude's call].
- Only files the scan already lists (`.md`, `.markdown`, `.txt`). Folders never get a dot
  [Claude's call].

### 2.4 The last-seen record (per device)

- One small record per file this device has opened: when you last saw it, and the fingerprint
  (§2.5) of the bytes you last saw [Claude's call: the fingerprint makes "changed" exact when a
  sync service moves dates around; it is a hash, not a copy].
- Updated when the file opens, after each applied reload while open, after each of your saves,
  and when the file closes.
- Stored in the app container beside History (Mac: Application Support inside the sandbox; iPhone:
  the app container). Never in iCloud, never in a folder, never in a file.
- Keyed by path through `FileIdentity.key`, never by inode: an atomic replace gives the file a new
  inode on every save (see `FileIdentity`'s own note), and the record must survive it.
- Follows in-app renames and moves (the places History already calls `fileMoved`) and presenter
  moves.
- Pruned like History: untouched for 30 days, or the file is positively gone (in the Trash, or the
  folder is listable and the file absent). An unplugged drive is not evidence [Claude's call].
- A file with no record gets no dot, so first launch after the update does not dot every file,
  and a file an agent creates that you have never opened gets none either [Claude's call].
- This local record answers "have I opened this file here, and has it changed since". Whether a
  change is yours, or already seen on another of your devices, is answered by the synced
  fingerprints and seen set in §2.5. Neither stores a path in iCloud.

### 2.5 Your own edits are never marked

Two signals. Neither writes anything into a folder or asks for a name.

**A. Save fingerprints (every folder).**

- Each time Lineform writes a document, it hashes the exact bytes it wrote: SHA-256 (CryptoKit),
  first 12 bytes kept [Claude's call on the length]. One helper, `SaveFingerprint`, used by every
  write path so the hashed bytes are the written bytes, BOM and line endings included:
  - Mac: the bytes `LineformDocument.data(for:)` produces, recorded when the write is confirmed
    (`DocumentReloadController.noteSaved` / `onConfirmedSourceWrite`).
  - iPhone: the bytes `OpenDocument.save` hands to `coordinatedWrite`, after `.written`.
  - Every other write Lineform makes into a document: Save As, Convert to Plain Text / Markdown,
    Read checkbox and Reconnect edits (they save through the editor), `PhoneAppIntents` Add to
    Note and New Lineform Note, the Mac Shortcuts actions from item 15, new notes from Scan
    (item 12).
- Stored in the user's **iCloud key-value storage** (`NSUbiquitousKeyValueStore`): private to their
  Apple account, synced between their own devices by Apple, no Lineform server.
- **Each record is a hash plus the file's size and modification date** right after Lineform's
  write (read with a FileManager stat, never cached resource values) [Claude's call]. The size and
  date let a not-downloaded file be checked without downloading it (below).
- **Hashes and metadata only.** No file name, path, folder, device name or text. A Dropbox folder
  at a different path on each device still works, because nothing is keyed by path.
- **Dropped after 30 days** (the History window).
- **A file is yours** when the hash of its current bytes is one of your fingerprints. Then no dot.

**A2. The seen set (synced "seen").**

- When you open a file, Lineform records its current content hash (with size and modification
  date) as **seen**, in the same key-value store, with the same 30-day pruning and the same "no
  paths" rule [Claude's call].
- So reading a file on your Mac also counts on your iPhone: another device shows no dot when the
  file's current hash is in your saves **or** your seen set.
- The local last-seen record (§2.4) stays per device; only hashes travel.

**Not-downloaded files (placeholders).**

- Downloaded files compare the hash.
- A placeholder compares its size and modification date, read from its iCloud metadata on a fresh
  `URL`, against the size and date in your save and seen records. iCloud and Dropbox keep a file's
  modification date as it syncs, so a match means it is yours or seen. No download is needed
  [Claude's call].
- If the size and date match no record, the placeholder gets a dot.

**B. Apple's "last edited by" (where the sync service fills it).**

- Read through the `ubiquitousSharedItem…` resource keys: `ubiquitousItemIsShared`,
  `ubiquitousSharedItemCurrentUserRole`, `ubiquitousSharedItemMostRecentEditorNameComponents`.
- Tested on iCloud Drive (2026-11-27): in a shared folder, the last editor stays empty after your
  own edits on your Mac and your iPhone. Empty means "you".
- Read off the main thread from a fresh `URL` each time (resource values cache per `URL`
  instance; the same trap as the live-reload stat rule). Never stored. A known name is shown as
  "Edited by Sam" (§2.3).
- Whether Dropbox and other providers fill it is unknown. The design does not depend on it.

**How they combine** [Claude's call]:

- A named last editor who is not you → dot.
- Otherwise the fingerprints decide: the current hash (or, for a placeholder, size and date) is in
  your saves or your seen set → no dot; otherwise → dot.

Example: Claude Code edits a plan on your own Mac. "Last edited by" stays empty, because the edit
came from your own account. But Claude Code's write is not a Lineform save, so its hash is not in
your fingerprints, and the file gets a dot. That is right: you might not know about it. Why not
"empty editor → never a dot": that rule would hide exactly this change. Carlos's tested case (his
own Mac and iPhone edits in a shared folder) still shows no dot, because his fingerprints match.

**Fingerprint store layout** [Claude's call], sized for the store's limits (1 MB total, 1024 keys,
64-byte keys):

- One key per day for saves, `fp.v1.YYYY-MM-DD`, and one per day for seen, `seen.v1.YYYY-MM-DD`.
  Each value is `Data` of packed records: a 12-byte hash, the size, the modification date
  (about 28 bytes). 30 days ≈ 62 keys.
- Autosave runs often (Mac autosave, iPhone 1 s after typing). Every save's hash goes into a
  **local mirror** at once (same-device answers are instant). The store gets only the **latest
  hash per document** after a quiet spell, and at close, background and resign-active. Duplicates
  are skipped.
- Budget: the feature keeps its total under 256 KB (the app has no other key-value use today).
  Over budget, the oldest days go first.
- Two devices writing the same day key: the store keeps the last writer. So on
  `didChangeExternallyNotification` (server change), Lineform merges its local mirror's hashes for
  that day back in and writes the union. Nothing is ever deleted except by age or budget.
- On a server change, open Files views re-check their dots: a dot shown before another device's
  hashes arrived disappears when they do.

## 3. Behaviour on Mac

- **Write.** Orange strokes are drawn in `LineformTextView.drawBackground(in:)` with the selection
  strokes (`Lineform/Editor/HighlighterSelectionDrawing.swift`), measured over visible lines only,
  invalidating just the lines whose marks changed. Lighter AI ink is a layout-manager TEMPORARY
  `.foregroundColor` over the AI ranges, re-applied after each scoped highlighting pass (the same
  mechanism History's receded ink and the review overlay use). Neither touches the text storage's
  string or attributes that are saved.
- **Read and Split preview.** Source ranges map to rendered ranges through `.sourceSpan` (the
  cross-mode restore seam). The preview's code blocks, tables and callouts paint opaque
  backgrounds after `drawBackground`, which is why Read has no highlighter today. Read uses the
  same highlighter drawing as Write, in orange [Claude's call]. That needs a drawing hook that runs
  after the block backgrounds and before the glyphs (for example the layout manager's background
  pass), measured over the visible lines only. Lighter AI ink: temporary
  `.foregroundColor` on the mapped range. Mapping inside a line with stripped inline markup is
  approximate, as the scroll restore already is.
- **Tabs.** Marks belong to the tab's document. A background tab keeps its marks. The
  background-tab reconcile in `activateSelectedTab` that applies a reload produces orange like any
  reload. Closing a tab clears its marks. `resetTransientDocumentState` is not a close: it must not
  clear marks of a document that stays open in its tab [Claude's call on where they live:
  per-tab state, not window state].
- **Status bar.** Unchanged: the green "Updated" flash.
- **Files sidebar.** The dot is drawn in the file row (`OutlineSidebarView`), on the shared icon
  column rules, with `usesDarkChrome` threaded from the theme (never `@Environment(\.colorScheme)`).
  The unread state lives in the store that already scans the tree (`OutlineFileBrowserStore`, in
  `Lineform/Outline/OutlineSidebarView.swift`), computed after the scan, off the main thread.
  "Edited by Sam" goes where the row shows its modified date today (tooltip / subtitle).
- **Spelling squiggle: unchanged.** AppKit keeps drawing it from `.spellingState` temporary
  attributes, in the system's own look (Carlos, 2026-11-27: Apple's own look on both apps). No
  custom drawing. The spell-check scoping rules (`MarkdownSpellCheckRegions`) are untouched.
- **AI review overlay** (`Lineform/AI/AIReviewTextView.swift`). Removals stay struck. Insertions
  get the thin purple underline (approved in the mockup) **instead of** today's tint:
  `reviewInsertTint` and `reviewInsertOtherTint` are no longer drawn on replacements
  [Claude's call]. The re-inking for AA on the tint (`reviewReplacementInk`) is then not needed
  for insertions.
- **Key.** A new last section in the sidebar's Markdown Basics tab
  (`Lineform/Outline/OutlineMarkdownBasicsTabView.swift`), §5.

## 4. Behaviour on iPhone

Same marks, same rules. Differences only:

- **Write.** UIKit has no temporary attributes. Orange is a shape layer under the text, built from
  TextKit 1 line fragments like `HighlighterSelectionView` and the spelling underlines
  (`LineformiOS/Editor/LineformiOSTextView+Highlighter.swift`). Lighter AI ink is a
  `.foregroundColor` display attribute in the editor's text storage, applied by the token-styling
  pass after token colours, inside the same scope (styling already writes colours there; the
  string and the file never change). New state goes in `LineformTextView.State`, never a stored
  property with a default.
- **Read.** `LineformReadView` uses the system selection, so orange is a layer behind the text,
  the lowest subview like `ReadTableGridView`'s grid, from rendered ranges mapped from source
  [Claude's call].
- **Reload.** `OpenDocument.applyExternalChange` hands the old and new text to the diff before it
  sets `text`. Marks arrive only if `syncGeneration` and `text` still match. `reconcileWithDisk`
  (becoming active) is a reload like any other: the file was open, so changes made while Lineform
  was in the background show orange.
- **Closing.** `OpenDocument.onDocumentSwap` (another file, New Document) clears the marks and
  updates the last-seen record. Going to the background is not closing.
- **Files cards.** The dot sits before the title on `DocumentCard` (`LineformiOS/Menu/FolderView.swift`)
  and on every card that shows a document: folder pages, Recent and search results. Unread state
  comes from `FilesStore`, only while Files or a file search is on screen. "Edited by Sam" goes on
  the card's meta line, where the modified date shows today.
- **Spelling squiggle.** Lineform's own scoped spell check stays (the system checker stays off
  for speed on large files). Its shape layer
  (`LineformiOS/Editor/LineformiOSTextView+SpellCheck.swift`) is drawn in Apple's standard red
  (`UIColor.systemRed`) so it matches the system's look. Only its colour changes.
- **AI review overlay** (`LineformiOS/AI/AIReviewOverlay.swift`, `AIReviewOverlayTextView`): same
  change as the Mac: thin purple underline on insertions instead of the tint, removals struck.
  Accepts still go through `applyRuleEdit`, one undo group each.
- **Opening a file** records its hash in the seen set (§2.5 A2), as on the Mac.
- **Key.** A last group in ⋯ ▸ Markdown Basics (`LineformiOS/Menu/BasicsSection.swift`), §5.

## 5. The key: "What the marks mean"

One shared definition in `MarkdownReference`
(`Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownReference.swift`), a new section
`marks`, last. Both apps show the same six rows, in this order (mockup Key tab):

| Sample | Explanation |
|---|---|
| Highlighted in orange | Changed outside Lineform while the file was open: an agent, another app, someone else |
| Dot beside a file | Changed since you last opened it |
| Lighter text | Written by your connected AI; turns normal once you edit it |
| ~~struck~~ underlined | An AI suggestion waiting for Accept or Reject |
| Highlighted in blue | Your selection |
| Squiggly underline | A possible misspelling |

- Each sample is drawn with the real mark, from `ChangeMarkPalette` and the highlighter's colours,
  on the theme's page.
- The rows are app chrome: they localize (six languages, package catalog, `bundle:` resolution as
  the reference already does). They have no copy button: they are not Markdown.
- They need a new row kind. Today a non-code row is a "label row", and the iPhone drops every label
  row (`sections(in:)` removes `!rendersSyntaxAsCode`). The new kind must survive that filter and
  carry a stable `identifier` (never translated text), as the label rows do [Claude's call on the
  shape: a `mark` sample on `Row`].
- iPhone: a new group `("marks", […])` at the end of `BasicsSection.basicsGroupRowIDs`, titled
  "What the marks mean".
- Mac: shown as the last section of the sidebar tab, after Search.
- The reference's 90-character explanation ceiling holds in every language. The first row is 84
  characters in English. If the German (or any) translation passes 90, the English is shortened,
  for example to "Changed outside Lineform while open: an agent, another app, someone else", and
  the cap stays (CLAUDE.md, Localization) [Claude's call].
- No iPhone string names a Mac or a sidebar.

## 6. Reload check against atomic-rename saves [28]

Claude Code and many tools save by writing a temp file and renaming it over the original. The
original inode is gone; a new one sits at the same path.

What must hold, on both apps, for at least three such saves in a row:

- Each save reloads (the presenter keeps hearing changes after the first replace).
- The watcher reports a change, never a delete or a move (`DocumentFileWatcher`: the iPhone's
  `onDelete` checks the file is gone after the writer; here it is back at once).
- `FileSystemDiskReader.modificationDate` (FileManager stat, never cached resource values) sees
  each new date, so the `lastSeenModificationDate` pre-check never swallows a save.
- The text and the orange marks are right after each save.
- The Mac's framework `NSDocument` does not raise its "changed by another application" alert on the
  next autosave of a clean document.
- The last-seen record and the dot survive the inode change (keyed by path, §2.4).

How it is checked:

- An automated package test with real files in a temporary folder: uncoordinated temp-file write
  plus `rename(2)`, as a command-line tool does, three times.
- A manual run with Claude Code's Write and Edit tools against an open file on the Mac, and against
  an iCloud file open on the iPhone. Listed in the record's "Tests that wait for the build".
- If any step fails, fixing live reload comes before orange, which depends on it.

Related, not fixed here: the open bug "Edited stays in the title bar after a live reload"
(`editor-behavior.md`). The check should note whether atomic saves show it.

## 7. iPad and Duo (later)

The same marks and rules carry over. Only these would change:

- Files with previews beside the text (open Duo, iPad, parked row 11): the dot sits on those
  preview rows too.
- Wide layouts show Write and Read side by side more often: orange must draw in both panes at once
  (as Split already needs on the Mac).
- A hardware keyboard: the "Changed text" rotor (§8) wants a key command to jump between changes.
  Decide with iPhone keyboard shortcuts (parked row 60).

## 8. Accessibility

**VoiceOver**

- Orange is never colour alone [Claude's call]:
  - After a reload that marked text, VoiceOver hears "Updated" plus the number of changes, once
    (a transient announcement, never the text view's accessibility value — CLAUDE.md: no SwiftUI
    accessibility modifiers on the editor's representable).
  - A "Changed text" rotor steps between orange runs in Write and Read (Mac custom rotor; iPhone
    `UIAccessibilityCustomRotor`), alongside item 14's headings, links and lists rotors.
- The dot: "Changed since you last opened it" is added to the file's label (mockup), plus
  "Edited by Sam" when a name is known. Mac: `OutlineSidebarView.fileRowAccessibilityLabel`.
  iPhone: the card's label in `DocumentCard`.
- Lighter AI ink gets no rotor of its own. The Mac History sidebar already says "by AI"
  [Claude's call].
- The key's rows read as one phrase each: the sample's name, then the explanation. The drawn sample
  is decorative.

**Dynamic Type**

- Document marks follow the reading profile, not Dynamic Type (document text never tracks it).
- The dot and the key rows are chrome: they follow Dynamic Type on iPhone. The dot grows with the
  card title's font; the key rows wrap, never truncate.

**Reduce Motion**

- Nothing animates: marks appear and clear at once, the dot has no fade.

**Increase Contrast** (system setting, and item 8's in-app row)

- Orange follows the blue highlighter's rule: a stronger fill, all lines as one shape so overlaps
  never double, body ink still AA on it [Claude's call: the blue's alphas step 19 → 34 % and
  30 → 38 %; orange steps by the same ratio].
- Lighter AI ink darkens with item 8's grey text. It stays AA either way.
- The dot reaches 3:1 at all times (§2.1): the light amber is darkened, hue kept, because
  `#E0A100` on white measures only 2.27:1. The dark dot is checked the same way.
- The purple underline and the squiggle keep at least 3:1 against every page.

## 9. Privacy and App Store

- **New entitlement**: `com.apple.developer.ubiquity-kvstore-identifier` =
  `$(TeamIdentifierPrefix)com.lineform.app`, in **Release only**: `Lineform/Lineform.entitlements`
  and `LineformiOS/LineformiOS.entitlements`. The Mac and iPhone share the bundle id, so they share
  one store, which is the point.
- **Never in Debug** (`LineformDebug.entitlements`, `LineformiOSDebug.entitlements` stay without
  iCloud; CLAUDE.md invariant). Debug and tests use an injected in-memory store behind a protocol,
  and a local fallback so the dot works in Debug builds [Claude's call].
- **Provisioning.** The App ID's iCloud capability needs key-value storage, so both profiles are
  regenerated. Per the release gates: after the capability change, dump each profile's whole
  `Entitlements` dict and read it; then Organizer's Validate App; then open a workspace file after
  a relaunch.
- **App Privacy answer: Data Not Collected stands** [Claude's reasoning; owner check, as for BYO
  AI]. The hashes go to the user's own iCloud account, readable only by the app on their own
  devices. The developer cannot access them. Apple's definition of "collect" is data transmitted
  off the device in a way the developer or its third-party partners can access. Record the
  reasoning in `docs/release/app-store-release.md` § 5.
- **Privacy manifest** (`LineformiOS/PrivacyInfo.xcprivacy`): `NSUbiquitousKeyValueStore` is not
  in Apple's required-reason API list as of this spec; the builder re-checks the current list.
  Modification-date reads for the dot are already declared (3B52.1, DDA9.1). The Mac ships no
  manifest.
- **Export compliance**: hashing is not encryption; `ITSAppUsesNonExemptEncryption` is unchanged.
  The builder confirms.
- **Privacy.md** (`Lineform/Resources/Privacy.md`) gains one plain paragraph: to avoid marking your
  own edits, Lineform keeps short fingerprints of what it saved and what you opened (a hash, the
  file's size and date; not your text, not file names) in your own iCloud key-value storage,
  synced only between your devices, removed after 30 days; and a
  per-device record of when you last opened each file, in Lineform's own folder. The website's
  privacy page gets the same sentence.
- **The key-value store holds** save and seen records: a hash, a file size and a modification
  date each. No names, paths or text.
- **"Last edited by" names** come from the sync service. They are read to decide the dot and shown
  as "Edited by Sam" on that file's row or card. They are never stored or sent.
- **Network.** Lineform makes no new request. iCloud syncs the store; that is Apple's service, as it
  already is for the iCloud Drive container.

## 10. Files

Verified paths that change:

| File | Change |
|---|---|
| `Lineform/Documents/DocumentReloadController.swift` | Publish the old text with each `ReloadResult` (or keep it until applied) so the view can diff |
| `Packages/LineformCore/Sources/LineformCore/Documents/DocumentFileWatching.swift` | `ReloadResult` may carry `previousText`; watcher unchanged unless the atomic-save check fails |
| `Packages/LineformCore/Sources/LineformCore/Documents/DocumentReloadPolicy.swift` | Unchanged (named so nobody changes it) |
| `Lineform/Editor/EditorContainerView.swift` | `applyReload` starts the diff, owns per-tab marks, clears them on close; save confirmation records a fingerprint |
| `Lineform/Documents/LineformDocument.swift` | Hash the bytes `data(for:)` returns |
| `Lineform/Editor/LineformTextView.swift`, `Lineform/Editor/HighlighterSelectionDrawing.swift` | Draw orange strokes (the squiggle stays AppKit's) |
| `Lineform/Preview/MarkdownPreviewViewRepresentable.swift` | Orange and AI ink in Read / Split via `.sourceSpan` |
| `Lineform/AI/AIReviewTextView.swift` | Purple underline for replacements |
| `Lineform/Outline/OutlineSidebarView.swift` | Row dot, row label, unread state in `OutlineFileBrowserStore` |
| `Lineform/Outline/OutlineMarkdownBasicsTabView.swift` | Render the marks section |
| `LineformiOS/OpenDocument.swift` | Diff at `applyExternalChange`; fingerprint after `.written`; last-seen updates; clear on swap |
| `LineformiOS/Editor/LineformiOSTextView+Highlighter.swift`, `LineformiOS/Editor/LineformiOSTextView+SpellCheck.swift` | Orange layer; squiggle in Apple's standard red |
| `LineformiOS/Read/LineformReadView.swift` | Orange layer and AI ink in Read |
| `LineformiOS/AI/AIReviewOverlay.swift` | Purple underline for replacements |
| `LineformiOS/Editor/LineformiOSTextView+Editing.swift` | `applyRuleEdit` accepts record AI ranges |
| `LineformiOS/Menu/FolderView.swift`, `LineformiOS/Menu/FilesStore.swift` | Card dot, card label, unread state |
| `LineformiOS/Menu/BasicsSection.swift` | The "marks" group |
| `LineformiOS/Integration/PhoneAppIntents.swift` | Fingerprint Add to Note / New Lineform Note writes |
| `Packages/LineformCore/Sources/LineformCore/AI/AIChangeBuilder.swift` | Reuse `AIWordDiff`; no behaviour change for the AI |
| `Packages/LineformCore/Sources/LineformCore/AI/AIActionController.swift` | Hand accepted replacement ranges to the authorship marks when a review ends |
| `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownReference.swift` | `marks` section, new row kind |
| `Packages/LineformCore/Sources/LineformCore/Resources/Localizable.xcstrings` | Key strings, six languages |
| `LineformiOS/Localizable.xcstrings`, `Lineform/Localizable.xcstrings` | Dot's VoiceOver phrase, rotor name, announcement |
| `Lineform/Lineform.entitlements`, `LineformiOS/LineformiOS.entitlements` | KV store identifier (Release only) |
| `Lineform/Resources/Privacy.md`, `docs/release/app-store-release.md` | Privacy paragraph; App Privacy reasoning |
| `docs/architecture/editor-behavior.md`, `files-sidebar.md`, `iphone-app.md`, `CLAUDE.md` | New sections; one invariant line each where a rule must never break |

New files [Claude's call on names; all package files pure, platform code only in `Platform/` or
`Markdown/Rendering/`]:

| File | Holds |
|---|---|
| `Packages/LineformCore/Sources/LineformCore/Documents/ChangedRanges.swift` | Old text + new text → orange ranges in the new text, built on `AIWordDiff`; carries earlier marks through |
| `Packages/LineformCore/Sources/LineformCore/Documents/TextMarks.swift` | A set of UTF-16 ranges that shift with edits (shared by orange and AI ink) |
| `Packages/LineformCore/Sources/LineformCore/Documents/SaveFingerprint.swift` | Hash of written bytes |
| `Packages/LineformCore/Sources/LineformCore/Documents/SaveFingerprintStore.swift` | Protocol over the KV store, save and seen day keys (hash, size, date), local mirror, merge, 30-day and budget pruning |
| `Packages/LineformCore/Sources/LineformCore/Documents/LastSeenStore.swift` | Per-device last-seen records, pruning |
| `Packages/LineformCore/Sources/LineformCore/Documents/UnreadDecision.swift` | The pure dot decision (§2.3, §2.5) |
| `Packages/LineformCore/Sources/LineformCore/Documents/SharedItemEditor.swift` | Reads the `ubiquitousSharedItem…` keys from a fresh URL |
| `Packages/LineformCore/Sources/LineformCore/AI/AIAuthorshipMarks.swift` | Accepted AI ranges; a word you edit leaves the set |
| `Packages/LineformCore/Sources/LineformCore/ReadingExperience/ChangeMarkPalette.swift` | The colours in §2.1 |
| `Lineform/Editor/ChangeMarksDrawing.swift` | Mac Write drawing |
| `LineformiOS/Editor/LineformiOSTextView+ChangeMarks.swift`, `LineformiOS/Read/ReadChangeMarksView.swift` | iPhone drawing |

## 11. Edge cases

- **1 MB diff off the main thread.** The text applies at once; the diff follows. Shared prefix and
  suffix are trimmed at UTF-16 level before tokenizing, snapped to token edges, so a typical agent
  edit tokenizes only the changed middle [Claude's call]. A middle past `AIWordDiff.maximumCells`
  (4 M token pairs) falls back to one span: the whole changed middle is orange. A whole-file
  rewrite marks the whole file; that is true. Measured in Release, like the other 1 MB budgets.
  A newer reload, a close, or any edit before the result lands drops the result.
- **CRLF and BOM.** Ranges are UTF-16 offsets in the document text, which keeps its `\r` and its
  BOM (never normalised). Tokens never split a composed character, so CJK, emoji and NFD accents
  stay whole. Line-ending-only or BOM-only changes draw no orange but are not yours, so the dot
  shows. Canonically equal text (NFC vs NFD) draws nothing (`String ==`), but its bytes hash
  differently, so the dot shows.
- **Same content in two files.** A fingerprint is content only. If file B holds exactly the bytes
  you once saved or opened in file A, B looks like yours: no dot. Rare (empty files, templates);
  accepted.
- **Deletions** draw no mark this round (§2.2).
- **An agent restores your exact earlier text.** It hashes as yours: no dot. The content is yours.
- **File deleted while open.** Mac: unchanged framework behaviour; marks stay until the tab closes.
  iPhone: the document detaches and keeps its text; marks stay until the next swap. The last-seen
  record is pruned on positive evidence.
- **File moved or renamed.** In Lineform or by the presenter: marks and the last-seen record
  follow. A closed file moved in Finder or Files loses its record: no dot at the new path
  (accepted).
- **iCloud not downloaded.** Lineform never downloads a file just to draw a dot. A placeholder is
  checked by size and modification date against your save and seen records (§2.5). Two different
  versions with the same size and the same date would look alike; accepted as very rare. A sync
  service that rewrote modification dates would make placeholders show dots after your own edits;
  the hash check corrects it once the file is downloaded. An outdated local copy that opens while
  the newer version downloads: the arriving version is a reload, so it shows orange.
- **iOS ended the app; scene restoration reopens the file.** The old text is gone, so there is no
  orange, and opening updates the record, so no dot. A change made in between is not marked
  (accepted gap).
- **Key-value store full** (`NSUbiquitousKeyValueStoreQuotaViolationChange`). Drop the oldest days
  and retry once. If still full, keep only today's local mirror. The cost is a possible dot after
  your own edit on another device; never a lost or wrong file.
- **Key-value store unavailable** (Debug, iCloud off for Lineform, the store not yet synced on a
  new device). The store still answers locally, so same-device edits are recognised; other
  devices' edits may dot until it syncs, and the dot clears when it does.
- **Signed out of the Apple account.** No sync and no "last edited by". Same-device edits are
  still yours. Edits from your other devices show a dot. The record's accepted "only gap".
- **Fingerprints arrive after the file.** Your iPhone save syncs the file to the Mac before the
  hash: a brief dot, cleared on the store's server-change notice.
- **Reload while you have unsaved edits.** Unchanged: `.ignoreDirty`, no reload, no orange.
- **AI marks and undo.** Undoing an accept removes the text and its marks. Redo does not bring the
  lighter ink back [Claude's call]. A reload carries AI marks through the diff like orange; AI
  text the reload replaced loses them.
- **Writing Tools session.** Reloads are deferred during a session (existing rule); so is the diff.

## 12. What stays unchanged

- The file. Marks, records and fingerprints never touch a document's bytes or any folder.
- `DocumentReloadPolicy`: dirty documents are never clobbered; the "Updated" flash; `markSaved`
  (not `recordWrite`) on reload.
- The live-reload stat rule (FileManager, never cached resource values) and the background-tab
  reconcile.
- The blue highlighter, its colours and its drawing; History mode and its drawing; the AI rules
  (structure guard, overlay, one undo group per decision, abandon on reload).
- Spell-check scoping and its performance gate. The Mac squiggle is untouched; only the iPhone
  squiggle's colour changes, to Apple's standard red.
- The Files scan's laziness and flat, lazy tree; the iPhone's coordinated rename and Trash.
- No network request is added. No iCloud in Debug. No account, no name to type.
- Markdown Basics' existing rows and the iPhone's group list; the key is added at the end.

## 13. Tests (CLAUDE.md "What to test")

Tests cover losing or corrupting text, applying marks to the right text, odd input, and the
privacy promises. No test pins a hex value, size or icon. Thresholds that protect people (AA,
3:1 for graphics, 44 pt) are fine.

Package (`Packages/LineformCore/Tests/LineformCoreTests/`):

- `DocumentFileWatchingTests`: three uncoordinated temp-write + `rename(2)` saves in a real temp
  folder each fire `onChange`, never `onDelete` or `onMove`; the stat sees each new date.
- `ChangedRanges`: insert, replace, delete-only (no range), whole rewrite, a middle past
  `maximumCells` (one span); CRLF, BOM, CJK, emoji and NFD input give ranges on composed-character
  edges in the new text; line-ending-only change gives none; earlier marks carried through a
  second diff.
- `TextMarks` / `AIAuthorshipMarks`: ranges shift with edits before, inside and after; an edit
  inside an AI word removes that word only; undo of an accept removes the marks.
- `SaveFingerprintStore` with an in-memory store: only fixed-length records (hash, size, date) are
  stored and keys match `fp.v1.YYYY-MM-DD` or `seen.v1.YYYY-MM-DD` (no path, no name); opening a
  file adds a seen record; 30-day pruning; budget pruning drops oldest first;
  a quota violation degrades without throwing; a server change that dropped this device's hashes
  gets them merged back, and another device's hashes are never removed.
- `SaveFingerprint`: the hash of what was written equals the hash of what is read back, for BOM
  and CRLF files.
- `UnreadDecision`: the full table — never opened here (no dot); unchanged; changed and yours;
  changed and seen on another device; changed and neither; named other editor (dot, name known);
  empty editor with a foreign hash (Claude Code on your Mac: dot); placeholder whose size and date
  match a save or seen record (no dot) and one that matches none (dot); file open in a tab.
- `SaveFingerprint`: the size and date recorded are the ones a fresh stat reads after the write.
- `LastSeenStore`: survives an atomic replace (new inode, same path); follows a rename; pruned only
  on positive evidence.
- `MarkdownReferenceSectionsTests` / `MarkdownReferenceTests`: the marks section is last on both
  platforms, survives the iPhone filter, has stable identifiers in every language, no copy
  affordance, and every explanation within the 90-character ceiling in every language.
- Contrast: body ink on the orange fill is AA on every theme and page tint, at both strengths; AI
  ink is AA; the purple underline and squiggle are ≥ 3:1 against every page; the dot is ≥ 3:1
  against every page, tint and card surface it sits on, light and dark.

Mac (`LineformTests/`):

- `DocumentReloadControllerTests`: a reload publishes the previous text; a stale diff result
  (text changed, tab switched) is dropped; saving after a reload with orange writes exactly the
  disk text (marks never in the file).
- A tab with marks keeps them across a tab switch and loses them on close.
- Every document write path records a fingerprint (save, Save As, Convert, Shortcuts writes).

iPhone (`LineformiOSTests/`):

- `OpenDocumentTests`: `applyExternalChange` produces marks for the reloaded text only;
  `reconcileWithDisk` after a background change marks it; a swap clears marks and updates the
  last-seen record; a save that overtook the read yields no marks.
- `AutosaveTests`: each confirmed write records its fingerprint; a failed write records none.
- `OutlineBasicsTests`: the marks group shows last with its six rows.

Repo-wide gates in every scoped run: `LocalizationSourceSweepTests`, `LocalizationCatalogTests`,
`PhoneCatalogCompletenessTests`. `ReleaseResourceTests` and `PhoneReleaseResourceTests` assert the
KV store entitlement is in Release and absent from Debug.

Manual, after the build (record § "Tests that wait"): Claude Code atomic saves against an open file
on Mac and iPhone; an edit from a different Apple account in a shared iCloud folder (dot, and
whether a name appears); Dropbox's "last edited by".

## 14. Decided (Claude's calls, for Carlos to review)

1. **Combining the signals.** A named other editor forces a dot; otherwise the fingerprints
   decide. Example: Claude Code editing a file on your own Mac leaves "last edited by" empty, but
   its write is not a Lineform save, so the file correctly gets a dot (§2.5).
2. **The other editor's name** shows where the file's modified date shows today (Mac sidebar row
   tooltip / subtitle, iPhone card meta line) as "Edited by Sam", and in the VoiceOver label. Only
   when a name is known (§2.3).
3. **AI review:** insertions get the thin purple underline approved in the mockup, instead of
   today's tint; removals stay struck (§3, §4).
4. **Spelling squiggle (decided by Carlos, 2026-11-27):** Apple's own look on both apps. The Mac
   keeps AppKit's squiggle unchanged (no custom drawing). The iPhone keeps Lineform's own scoped
   spell check and draws its underline in Apple's standard red to match. The "pinker" idea is
   dropped.
5. **Dot contrast:** the light-theme amber is darkened, hue kept, until it reaches 3:1 against the
   page (the non-text UI minimum). The dark dot gets the same check (§2.1).
6. **Never-opened files:** no dot (§2.3, §2.4).
7. **Not-downloaded files:** every save and seen record also stores the file's size and
   modification date. Placeholders compare those (iCloud and Dropbox keep modification dates), so
   no download is needed. Downloaded files compare the hash (§2.5).
8. **Deletions:** no marks this round; Apple Notes doesn't mark them either (§2.2).
9. **Mac Read:** the same highlighter drawing as Write, in orange (§3).
10. **"Seen" syncs between your devices** through the same key-value store: opening a file records
    its current hash as seen (same pruning, no paths). Another device shows no dot when the current
    hash is in your saves or your seen set (§2.5 A2).
11. **Key wording:** if the German row (or any translation) passes 90 characters, the English is
    shortened (§5).

### Still open (for Carlos)

Nothing. Item 4 was decided by Carlos on 2026-11-27.
