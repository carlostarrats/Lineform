# Small builds: announcements label, VoiceOver rotors, Mac Shortcuts, `lineform` command and skill — Design

Status: design, from the decisions record of 2026-11-27, not yet planned or built.
Source: `docs/research/2026-11-27-decisions-record.md`, items 1, 14, 15 and 16 (triage items 1, 20,
23, 29, 31, 32). That record wins over this file. None of these items has a mockup: none adds a
visible design (item 1 is a word change).

Marking: everything not tagged comes from the record. **[Claude's call]** marks a technical choice
made while writing this spec; the builder may revisit it. The points that were open are answered
under "Decided (Claude's calls, for Carlos to review)" at the end.

---

## 1. Problem

- **Item 1.** Settings calls the announcement switch "In-app notifications". People read that as
  push notifications or tracking. Lineform sends no push and tracks nothing.
- **Item 14.** Blind writers move through a document by heading, link and list with VoiceOver's
  rotor. Lineform has none of these. Today the iPhone editor has three rotors (misspelled words,
  Marked sentences, Passages; `LineformiOS/Editor/LineformiOSTextView.swift:637-735`). The iPhone
  Read view has none. It only marks heading levels as text attributes
  (`LineformReadView.markingHeadingLevels`, `LineformiOS/Read/LineformReadView.swift:366-390`). The
  Mac has no rotors at all. Blind users ask for this by name on AppleVis.
- **Item 15.** The iPhone has six Shortcuts actions. The Mac has two: New Lineform Note and Open in
  Lineform (`Lineform/App/LineformAppIntents.swift`). Add to Note, Get Note Text, Find Notes and Open
  Note are iPhone only (`LineformiOS/Integration/PhoneAppIntents.swift:336-724`). Mac automators
  and agents (through Shortcuts) can't reach a note's text.
- **Item 16.** Terminal users and coding agents have no documented way to open a file in Lineform,
  and agents don't know which Markdown Lineform draws.

## 2. Behaviour on Mac

### 2.1 "Lineform announcements" (item 1)

- The Settings row title becomes **"Lineform announcements"**
  (`Lineform/App/SettingsView.swift:39`, `announcementsTitle`).
- Each translation uses that language's natural word for "announcements", never its word for
  "notifications". Today's French ("Notifications dans l’app"), Chinese ("App 内通知") and German
  ("Mitteilungen in der App", the iOS word for notifications) all change.
- The note under it stays as it is.
- The switch, its key (`checksForAnnouncements` / `Lineform.settings.*`), its default (on) and the
  request gate don't change.

### 2.2 Rotors (item 14)

- **Write** (`LineformTextView`, an `NSTextView`): three rotors, **Headings**, **Links** and
  **Lists**, through `NSAccessibilityCustomRotor` with the system types `.heading`, `.link` and
  `.list`. VoiceOver names them, so there are no new strings **[Claude's call]**.
- **Read** (`MarkdownPreviewTextView`, `Lineform/Preview/MarkdownPreviewViewRepresentable.swift:85`):
  the same three rotors over the rendered text.
- **Split** shows both views, and each one has its own rotors.
- Where the items come from:
  - Headings in Write: `MarkdownOutlineParser`. The outline sidebar uses it too, so headings in
    code fences are never listed. In Read: the `.headingSourceRange` runs.
  - Links in Write: the link spans the editor already finds (`MarkdownRangeAnalyzer`, `linkText`).
    In Read: runs with a link attribute.
  - Lists in Write: `MarkdownBlockGrouping`'s `.list` blocks. In Read: the rendered runs whose
    `.sourceSpan` falls in one of those blocks.
  - The Lists rotor steps by **whole list**, as Safari's does. Each item of the rotor is one list
    block, not one list item.
- Landing on an item moves VoiceOver to it and speaks it. The caret and the selection stay where
  they are, as with the iPhone's misspelling rotor.
- The items are worked out only when VoiceOver asks for them. They are kept until the text (Write)
  or the render (Read) changes. Nothing runs while the writer types **[Claude's call]**.

### 2.3 Shortcuts parity (item 15)

- Four new Mac actions, with the iPhone's type names, titles, parameters, short titles, icons and
  phrases:
  - **Add to Lineform Note** ("Add to Note"): adds text to the end of a note, on a line of its own.
  - **Get Note Text**: returns a note's text.
  - **Find Notes**: finds notes by name, and by their text when **Search Contents** is on.
  - **Open Lineform Note** ("Open Note"): opens a note.
- **A Mac note** is a Markdown or text file in one of the roots the Files sidebar shows: the
  Lineform iCloud folder and **every workspace folder** (record item 11 makes several possible). It
  is never a staged Shortcut note (`Application Support/Lineform/ShortcutNotes/`) and never a file
  outside those roots.
- **The entity.** `LineformNoteEntity` has the same type name and display name ("Lineform Note") as on
  iPhone. Its id is the root plus the path inside it, as on iPhone. Each workspace root uses the
  stable id item 11 stores for its row, so an id still points to the right folder when folders are
  added or removed **[Claude's call]**. Its subtitle is "iCloud" or the workspace folder's name.
- **The query.** `LineformNoteQuery` (by id, by name, suggestions) reads a Mac note library. This is
  the "Mac file source" the record asks for. It reads the iCloud folder through the sidebar's helper
  (`OutlineFileBrowserStore.lineformICloudDocumentsURL`). It reads each workspace through its saved
  security-scoped bookmark (today `LineformSettingKeys.workspaceBookmark`; after item 11, the list
  of workspace bookmarks) and holds access only while the action runs. It scans with the shared
  `OutlineFileScanner`.
- **Background actions on a cold launch.** Add to Note, Get Note Text and Find Notes run without
  opening a window, as on iPhone. When one of them launches Lineform, the cold-launch path
  (`FirstLaunchIntroPresenter.openColdLaunchDocumentIfNeeded`) does **not** make its Untitled
  window. A later Dock click or ⌘N still opens one as usual. Open Note and the two existing actions
  are foreground actions and open their window as today.
- **Spotlight.** The Mac indexes notes like the iPhone (`PhoneSpotlightIndex`): each note's title and
  location only, never its text, in the local Spotlight index only. Refreshed (debounced) when the
  app becomes active, when the open document gets, changes or loses its file, and when the sidebar
  rescans a root. A tap in Spotlight runs Open Lineform Note. It never scans iCloud at launch: the
  first refresh waits until the app is active and idle, like the iPhone's **[Claude's call on the
  timing]**. Inert under XCTest.
- **Add to Note** never writes behind an open document:
  - If the note is open in any tab (`FileIdentity`), the text goes in through that tab's document as
    one undo step. Autosave then writes it.
  - Otherwise it is one coordinated read-and-write of the file, keeping its line endings and BOM
    (`PhoneNoteText.appending`'s rule). The sidebar and live reload hear it like any outside change.
- **Get Note Text** returns an open tab's text, unsaved edits included. Otherwise it returns the
  file's text, read with coordination.
- **Find Notes**' contents search reads files the way cross-file search does
  (`CrossFileSearchFileReader`: no download, nothing over 1 MB). An open tab's text stands in for
  its file.
- **Open Note** goes through `LineformShortcutSupport.openInLineform`, the path Open in Lineform
  already uses. It lands as a tab exactly as a Finder open does.
- Nothing is sent anywhere. No new entitlement: the workspace bookmark and iCloud container are
  already granted.

### 2.4 `lineform` command and agent skill (item 16)

- Both go on **one "Use with agents" page** on the website (`../Lineform-marketing/`).
- **The command** is published on that page, outside the app. Apple never reviews it:

  ```sh
  lineform() { open -b com.lineform.app "$@"; }
  ```

  It goes into `~/.zshrc` (or `~/.bashrc`). `lineform notes.md` opens the file in Lineform through
  Launch Services, the same way the Claude Code hook in `docs/agent-hooks.md` does. That grants
  access the way a Finder double-click does.
- **The agent skill** is a `SKILL.md` in **its own public GitHub repo** (not a folder in the Lineform
  repo), installed with `npx skills add <owner>/<repo>`. It teaches an agent:
  - which Markdown Lineform draws (callouts, Mermaid, math in both spellings, tables, task boxes,
    front matter, local images only);
  - how to open a file in Lineform (`open -b com.lineform.app <file>`);
  - that Lineform reads plain files: write plain Markdown and nothing Lineform-specific.
- The skill describes only what the shipped build does. Features still being built (What changed,
  Line focus, slides) go in when they ship. The review step (record row 26) is later.
- **Later, not now:** the Settings row that copies the command or saves the skill (record row 32b).
  The Claude Code plugin (row 33) is optional and later.

## 3. Behaviour on iPhone

### 3.1 "Lineform announcements" (item 1)

- The Settings row title becomes **"Lineform announcements"**
  (`LineformiOS/Menu/SettingsSection.swift:85`). The note (the VoiceOver hint) stays.
- It reuses the Mac's translation for the same English text, as every iPhone string does.

### 3.2 Rotors (item 14)

- **Write** (`LineformTextView` in `LineformiOS/Editor/`): add **Headings**, **Links** and **Lists**
  next to today's three rotors. Use `UIAccessibilityCustomRotor(systemType: .heading / .link /
  .list)` through the existing `rangeRotor` and `rotorTarget`. The items come from the same sources
  as on the Mac (2.2).
- **Read** (`LineformReadView`): the same three rotors over the rendered text, from
  `.headingSourceRange`, link runs and `.sourceSpan`. The heading-level attributes stay: they give
  each heading its level when VoiceOver reads it.
- **Preview** (the editor over Read): each view keeps its own rotors.
- Landing on an item doesn't move the caret, and nothing is announced on top of VoiceOver's own
  speech.

### 3.3 Shortcuts (item 15)

- The six actions stay as they are.
- **The note library covers iCloud plus every workspace folder**, as on the Mac. Today it has iCloud
  and On My iPhone (`PhoneNoteLibrary.live`, `FilesSection.phoneRoots`); once record item 11 brings
  Workspace folders to the iPhone, each one becomes a root of `PhoneNoteLibrary`, with its own
  stable id, and Spotlight indexes its notes too. On My iPhone stays a root.
- The comment in `LineformAppShortcuts` ("iPhone only (the Mac has no note entity yet)") goes, since
  both apps have them now.

### 3.4 Command and skill (item 16)

- Nothing on iPhone. The command is a Mac shell command. The skill is used by agents on a Mac.

## 4. iPad and Duo (later)

- Rotors, the renamed row and the six Shortcuts actions come over with the iPhone code unchanged.
- Nothing here needs a new layout decision.
- Workspace folders as note roots (3.3) come over with them.

## 5. Accessibility

- **Never** put SwiftUI accessibility modifiers on `MarkdownTextViewRepresentable` (invariant).
  The rotors go on the AppKit and UIKit views themselves (`accessibilityCustomRotors`). The text
  view's accessibility value stays its text.
- Rotors add no announcements. VoiceOver speaks the item it lands on. Announcements stay for
  short-lived status only, and are dropped when VoiceOver is off (`app-integration.md` §
  Accessibility).
- Rotor items follow the document, not the screen: a heading off screen is still found, and the view
  scrolls to it.
- **AppleVis (owner step).** After the rotors ship, Carlos submits Lineform to the AppleVis app
  directory himself (Mac and iPhone). That is a listing, not code, and nobody else posts it.
- Update `Lineform/Resources/AccessibilityNutritionLabel.md`: VoiceOver can move by heading, link and
  list in Write and Read.
- The new Shortcuts parameters and errors are app chrome: they are localized like the iPhone's.

## 6. Files

Verified paths, changed:

| File | Change |
|---|---|
| `Lineform/App/SettingsView.swift:39` | Row title "Lineform announcements" |
| `LineformiOS/Menu/SettingsSection.swift:85` | Row title "Lineform announcements" |
| `Lineform/Localizable.xcstrings`, `LineformiOS/Localizable.xcstrings` | New key in all six languages; the old key goes once nothing uses it |
| `Lineform/Resources/Privacy.md:21` | "(Lineform announcements)" |
| `../Lineform-marketing/privacy.html:69`, `../Lineform-marketing/info/index.html:168,418` | The new name |
| `docs/architecture/iphone-app.md:1105,1614`, `docs/release/app-store-release.md:368` | The new name |
| Comments in `LineformiOS/DocumentScreen.swift`, `LineformiOS/Integration/PhoneAnnouncementStore.swift`, `LineformiOSTests/PhoneAnnouncementTests.swift` | The new name |
| `LineformiOSTests/SettingsTests.swift:57,64` | The pinned English row titles |
| `Lineform/Editor/LineformTextView.swift` | Mac Write rotors |
| `Lineform/Preview/MarkdownPreviewViewRepresentable.swift` | Mac Read rotors (`MarkdownPreviewTextView`) |
| `LineformiOS/Editor/LineformiOSTextView.swift` | Three more rotors in `accessibilityCustomRotors` |
| `LineformiOS/Read/LineformReadView.swift` | Read rotors |
| `Lineform/App/LineformAppIntents.swift` | The four actions in `LineformAppShortcuts`; new `LineformShortcutError` cases (couldn't read, couldn't add, couldn't open) |
| `LineformiOS/Integration/PhoneAppIntents.swift` | Remove the "iPhone only" comment; `PhoneNoteLibrary` gets the workspace roots once item 11 lands |
| `Lineform/App/FirstLaunchIntroPresenter` (cold-launch path) and `LineformAppDelegate` | No Untitled window when a background action launched the app |
| `Lineform/AppShortcuts.xcstrings` | Already holds the four phrases (the iPhone reads them from here); check the Mac target picks them up |
| `Lineform/Resources/AccessibilityNutritionLabel.md` | The VoiceOver line |
| `docs/architecture/app-integration.md` | The Mac's note entity, query and library; the rotors under Accessibility |

New files:

| File | What |
|---|---|
| `Lineform/App/LineformNoteIntents.swift` | Mac `LineformNoteEntity`, `LineformNoteQuery` and the four intents **[Claude's call on the name]** |
| `Lineform/App/MacNoteLibrary.swift` | The Mac file source: roots, scan, id lookup, find, append **[Claude's call]** |
| `Lineform/App/MacSpotlightIndex.swift` | The Mac's Spotlight index, the iPhone's change-only rules **[Claude's call on the name]** |
| `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownNavigationItems.swift` | One pure definition of heading, link and list ranges in source text, for both editors **[Claude's call]** |
| `LineformTests/MacNoteIntentsTests.swift` | Mac intent tests |
| Its own public GitHub repo with `SKILL.md` | The agent skill (outside this repo) |
| A "Use with agents" page on the website (`../Lineform-marketing/`) | The command and the skill's install line |

`AppIntents.framework` must stay **linked** in both app targets' Frameworks phase. Check that
`Contents/Resources/Metadata.appintents` exists in the built Mac app after this change.

## 7. Edge cases

- **Rename.** German and French run long. Check the Mac row and the iPhone row in German.
  "Lineform" is a name and is never translated. Use the same word for "announcements" in the
  Privacy text and on the website as in Settings.
- **Rotors on odd text.** CRLF, a BOM, CJK and NFD text: ranges come from `markdownSourceLines`, so
  offsets stay in the original text. A heading inside a code fence is never a heading
  (`MermaidFence` rules). An escaped `\[x](y)` is not a link.
- **Rotors while the text changes.** A rotor step after an edit uses fresh ranges. A range past the
  end of the text resolves to nothing; it never crashes.
- **Rotors in History mode or during an AI review.** Write's rotors still work over the text on
  screen. The AI review is an overlay with its own view; it gets no rotors.
- **Empty document, no headings.** The rotor reports nothing. VoiceOver says so itself.
- **Read links.** A link landed on by the rotor opens the way it does today (activate). Remote
  images stay placeholders.
- **Add to Note on a note open in a tab while an AI review is up, or in History mode.** The editor
  refuses edits then. The action fails with "couldn't add" and writes nothing.
- **Add to Note on a note in a background tab.** It goes through that tab's document, never the file,
  so the tab's snapshot and the file can't disagree.
- **A note open in two windows.** `FileIdentity` decides one tab. That is the same rule as tab
  dedupe.
- **A note id with `..`, or a root that is gone** (workspace removed, iCloud signed out): resolves to
  nothing. The action fails; nothing is written outside a root.
- **A note in iCloud that isn't downloaded.** Find Notes skips its contents. Get Note Text and Add to
  Note do what the iPhone does for the same file.
- **The workspace bookmark is stale or moved.** Resolve it the way the sidebar does. If it doesn't
  resolve, the workspace has no notes for this action.
- **Background actions on a cold launch** (Add, Get, Find with Lineform not running): no Untitled
  window. A Finder open or a foreground action that arrives in the same launch still opens its
  document as today.
- **Spotlight and a removed workspace.** Its notes leave the index on the next refresh. A tap on a
  stale result fails as Open Note does for a gone note.
- **`lineform` with a missing file.** `open` reports the error itself; Lineform doesn't create the
  file. `lineform` with no file launches Lineform.
- **The skill and an atomic save.** Don't tell agents that live reload survives replace-style saves
  until record item 10's reload check (triage 28) passes.

## 8. What stays unchanged

- The announcements switch: what it gates, its key, its default, the feed rules.
- No command-line helper, installer or second distribution path in the app. The `lineform` function
  lives on the website and only calls `open`.
- Today's three iPhone rotors and every Read custom action (copy, Reconnect, checkboxes).
- The text views' accessibility value, label and role.
- New Lineform Note and Open in Lineform on both apps.
- The iPhone's six actions and its Spotlight rules (title and location only). Its library only gains
  workspace roots.
- No network, no new entitlement, nothing written into anyone's folders except the text Add to Note
  was asked to add.
- The document file format.

## 9. Tests

Following CLAUDE.md "What to test": tests for the writer's text, odd input, and the gates. No tests
that pin a design value or grep the source.

- **Add to Lineform Note (Mac):**
  - Text goes on a line of its own and keeps CRLF and a BOM. The rest of the file's bytes are
    untouched.
  - A note open in a tab gets the text through the document as one undo step. ⌘Z removes exactly
    the addition. The file is not written behind the tab.
  - Refused during an AI review and in History mode, with nothing written.
  - A note in a background tab goes through that tab.
- **Get Note Text (Mac):** returns an open tab's unsaved text, and a closed file's text.
- **Ids (Mac):** an id resolves only to a note inside its root; `..`, an empty path, an unknown root
  and a staged Shortcut note resolve to nothing.
- **Find Notes (Mac):** by name, then by contents; an open tab's text stands in for its file.
- **Roots (both apps):** notes in iCloud and in every workspace folder are listed; a removed
  workspace's ids resolve to nothing.
- **Cold launch (Mac):** a launch for a background action makes no Untitled document; a plain cold
  launch still does.
- **Spotlight (Mac):** sends only the change, never the text (the iPhone's
  `testSpotlightSendsOnlyTheChange` case).
- **Rotor ranges** (package, both apps): headings, links and lists on CRLF, BOM, CJK and NFD text;
  headings and links inside code fences are not items; ranges stay in the original text.
- **Rotor stepping:** forward and back from the caret and from the current item, using the existing
  `rotorTarget` cases plus a range past the end.
- **Gates:** `ReleaseResourceTests` (Mac `Metadata.appintents`), `PhoneAppIntentsTests`
  (`testAppIntentsMetadataIsEmittedIntoTheApp`, `testTheIntentStringsAreLocalized`),
  `LocalizationSourceSweepTests`, `LocalizationCatalogTests` and `PhoneCatalogCompletenessTests` in
  every scoped run.
- **Rename:** the pinned English titles in `SettingsTests` change to the new name. The catalog
  completeness tests check all six translations.
- **By hand:** VoiceOver on Mac and iPhone, Write and Read, moving by heading, link and list. Each
  Mac action run once from the Shortcuts app. `lineform file.md` from Terminal. `npx skills add`
  from a clean machine.

## Decided (Claude's calls, for Carlos to review)

1. **Lists rotor:** steps by whole list, as Safari's does (2.2).
2. **Background Mac actions on a cold launch:** Add, Get and Find skip the Untitled window (2.3).
3. **Spotlight on the Mac:** yes. Notes are indexed like the iPhone, title and location only, in the
   local index only (2.3).
4. **Note roots:** iCloud plus every workspace folder (item 11), on both apps. On My iPhone stays a
   root on iPhone (2.3, 3.3).
5. **The skill:** its own public GitHub repo, installable with `npx skills add` (2.4).
6. **The website:** the command and the skill go on one "Use with agents" page (2.4).
7. **Translations:** each language's natural word for "announcements", not "notifications" (2.1).
8. **AppleVis:** an owner step. Carlos submits it himself after the rotors ship (5).

Made while building (Build 7, 2026-11-27):

9. **German consistency:** with "Lineform-Ankündigungen", the announcement card's German strings
   say "Ankündigung" too ("Ankündigung: %@", "Ankündigung ausblenden") (2.1).
10. **Read links** are found through the render's `.sourceSpan` (`ReadSourceMarkMapper`), not a new
    `.link` attribute, so the render and its golden are unchanged (2.2).
11. **Where a rotor starts:** Write searches from the caret; Read (and Split's preview) from the top
    of the visible page, because Read's selection is not a reading position (2.2, 3.2).
12. **Changed text rotor** is offered only while orange shows; in Read it steps the rendered orange
    runs (2.2).
13. **Add to Note, background tab:** a clean tab's FILE gets one coordinated append and the tab takes
    the result, marked saved (its snapshot could be older than the file, and appending to it would
    later autosave over an outside change); a tab with unsaved edits gets the text in memory (2.3).
14. **Add to Note, on-screen tab:** also refused while an AI request is still running and while an
    input method composes; a Find's marks or a message are cleared, as a Read checkbox does (2.3).
15. **Cold launch:** the note query (picking a note in Shortcuts) counts as a background action too.
    A launch that is neither active nor running one waits up to 3 s, then makes its window (7).
16. **Spotlight on the Mac** needs macOS 15 (the entity index); on macOS 14 the actions work and
    nothing is indexed. Refreshed 2 s after activation, a Workspace Folders change, the open
    document's file changing, and an Add (2.3).
17. **One append rule:** `NoteTextAppend` moved into the package; the iPhone's `PhoneNoteText`
    forwards to it, so both apps append the same way (2.3, 3.3).
18. **A workspace note's subtitle** is the name the Settings row shows (`WorkspaceFolder.name`) (2.3).
19. **iCloud notes are listed whatever "Show iCloud in Files" says**, as on iPhone: the switch hides
    a sidebar row, not the notes (2.3).
20. **Privacy.md** gains one line on Shortcuts, Siri and Spotlight: names and folders only, never
    text, local index only (5).
21. (Review) The Privacy.md line on Shortcuts, Siri and Spotlight stays: it is accurate (Spotlight is
    given only each note's name and folder, checked in both apps' note entity) and it covers a new
    way the notes can be reached.
22. (Review B) **Files search:** the "This note / All documents" picker shows only once you type
    (or while searching inside the open note); an empty search field shows just the list.
23. (Review B) **⋯ menu:** the words stay still while the menu card slides open, and the slide
    starts one run-loop turn after the menu is built, so the card doesn't stall halfway.
24. (Review B) **The note's name shows its extension** ("Review B tour.md") at the top and in the
    menu header, from the file's real name.
25. (Review B) **iPhone Read margins are half the theme's margin** (`ReadingProfile.onPhone`);
    the Mac keeps the full margin.
26. (Review B) **Increase Contrast was not stuck:** the white page came from the Low vision preset.
    Both apps now say under the switch what it does: "Darkens grey text, lines and highlights.
    The page color stays the same."
27. (Review B) **Word highlight moved out of Themes.** iPhone: while Read Aloud runs, ⋯ becomes an
    eye button (eye = on, eye.slash = off); ✕ ends reading and ⋯ comes back. Mac: Edit ▸ Speech ▸
    Highlight Spoken Word. Same setting on both.
28. (Review B) **Add Folder keeps Apple's own folder picker** (it has its own Cancel).
29. (Review B) **Workspace gets its own group in Settings** with one line under it: "Add Dropbox or
    any other folder, on this iPhone or shared with others. Its notes show in Files beside your
    own." The Mac's Workspace Folders note says the same for the Mac.
30. (Review B) **Mac announcements are a modal now**, like the iPhone's sheet: the Settings
    modal's card over its scrim, centred, with the title, the body, the action as a full-width
    prominent button and "Not now" under it. Not now, Escape, a click outside and the action all
    dismiss it for good. It waits while Settings, Connect Your AI, ⌘K or the default-app card is
    up. The bottom-corner card is gone (the default-app card keeps that corner).
31. (Review B) **Announcements may carry a picture.** Optional `imageURL` and `imageDescription`
    in `announcements.json` (older builds ignore both keys). Most entries have none and look as
    before. The picture sits above the title, fitted to the width, at most 240 pt tall; a soft
    16:9 placeholder holds its place while it loads, and a picture that fails takes no space.
    Only https on lineform.app (or a subdomain) is accepted, so an announcement never contacts
    another server; a bad address skips the entry. The description is VoiceOver's; without it the
    picture is decorative. Same on both apps.
    Feed example: `{"id":"slides-2026-12","title":"…","body":"…","actionLabel":"See how",
    "actionURL":"https://lineform.app/info/","imageURL":"https://lineform.app/assets/x.jpg",
    "imageDescription":"…","platforms":["mac"]}`. `platforms` already picks the app(s).
32. (Review B) **Check for Updates…** was already in the Lineform menu, under About Lineform.
33. (TestFlight 46 review) **The page measures its own status-bar clearance.** Write's editor
    and Read/Preview's view no longer take UIKit's safe area (`contentInsetAdjustmentBehavior
    = .never`). They work out the status bar's and home indicator's bands from where they sit
    in the window (`MeasuredSafeAreaPage`, in `ModeSwitch.swift`). While the word menu or the
    Ask AI split moves the page card, SwiftUI swaps the page between "top of the screen with a
    62 pt safe area" and "62 pt down with none". The two halves of that swap landed on
    different frames, so the text and the name jumped 62 pt up beside the pill at ⋯, on the
    way back, and going to a section. Checked frame by frame in a recording: the name now
    stays under the pill in every frame.
34. (TestFlight 46 review) **Themes from the menu: the sheet starts with the close.** Before,
    it waited for the card to settle: ⋯ came back, nothing moved for a beat, then the sheet
    rose. Now it rises as the card lands (`closeWordMenu(overlapping:)`). Read Aloud and
    Present still wait, because they act on the page that came back.
35. (TestFlight 46 review) **Search: "Searching…" shows only while there are no results on
    screen.** Over the cards it came and went with every keystroke, pushing them down and
    back up. VoiceOver still hears the status (`statusText` is unchanged). The Mac's search
    has no such line, so it has no change.
