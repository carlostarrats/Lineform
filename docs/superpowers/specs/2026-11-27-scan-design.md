# Scan a Printed Page — Design

Status: design, approved in conversation 2026-11-27, not yet planned or built.
Source of truth: `docs/research/2026-11-27-decisions-record.md`, item 12 (triage item 52).
Approved mockup: `Lineform-mobile/docs/mockups/presets-fonts-scan-slides.html`, the Scan tab
(steps 1 · Files +, 2 · Camera, 3 · New note). Carlos's exact words:
`docs/research/2026-11-27-carlos-messages.md`.

Marking: everything not tagged is the owner's decision. **[Claude's call]** marks a choice made
while writing this spec that the owner has not confirmed; the builder may revisit those. The
answers to the earlier open questions are under "Decided".

---

## 1. Problem

People with dyslexia or low vision often need printed pages (a handout, a letter, a book page) in
a form they can read with their own settings and have read aloud. Apps that do this charge for it.
Lineform already reads well. It has no way to get a printed page in.

Carlos: "That's accessibility. That has real value." It must run on the phone: "I'm not
downloading any models for this." It must not be a wall of text: "apply some kind of basic
markdown to it ... It doesn't need to be fancy."

Goals:
- Photograph one or more printed pages and get one Markdown note with their text.
- On the iPhone only. Nothing uploaded, no model downloaded, no photos kept.
- The note is an ordinary Lineform document: named, saved and autosaved by the existing rules.

Non-goals:
- No scan on the Mac.
- No images in the note. No PDF of the scan.
- No tables, columns, footnotes or styling recovered from the page. Basic Markdown only.
- No editing of the photos beyond what Apple's camera screen offers.

## 2. Behaviour on Mac

None. The Mac gets no Scan command, no camera use and no `NSCameraUsageDescription`. A scanned
note made on the iPhone is a plain `.md` file. The Mac opens it like any other.

## 3. Behaviour on iPhone

### 3.1 Entry: the + pop-up

- In Files, every blue **+** today makes a document straight away: the round + on a root
  ("iCloud", "On My iPhone": `FilesSection`, `WordMenuRoundButton`) and the "New Document" button
  inside a folder (`FolderView`, `WordMenuPrimaryButton`). Both call
  `OpenDocument.newDocument(in:)`.
- **Every one of them** now opens a small pop-up with two choices, each with an icon:
  **Document** and **Scan**. The note saves in that root or folder.
  Document does what + does today. The mockup's icons are a page and a camera frame; the builder
  uses the nearest SF Symbols (`doc` and `doc.viewfinder`) **[Claude's call]**.
- The pop-up is the system menu (SwiftUI `Menu` on the + button), so it gets iOS 26's own glass,
  motion and accessibility **[Claude's call]**.
- If the device has no document camera (`VNDocumentCameraViewController.isSupported` is false:
  the Simulator, some restricted devices), the + behaves exactly as today, with no pop-up
  **[Claude's call]**.

### 3.2 The camera

- Scan presents Apple's document camera (`VNDocumentCameraViewController`, VisionKit), the same
  screen Notes uses. It finds the page edges and straightens the photo.
- **Keep taking pictures until Save.** The blue badge on the thumbnail counts the pages. Tapping
  the thumbnail lets the writer retake or delete a page. All of this is Apple's screen.
- **"Auto"** at the top is Apple's auto-capture switch. On Auto it takes the picture once the page
  is still; Manual means pressing the shutter. Lineform can't remove it.
- Cancel closes the camera. Nothing is read, nothing is created, Files stays as it was.
- The camera stays upright, like Files (the app is portrait outside Read and slides; see the
  slides spec).

### 3.3 Reading the text

- After Save, the camera closes and every page is read **on the phone** with Apple's Vision.
  Nothing is uploaded and no model is downloaded.
- Recognition uses Vision's document recognition, which gives a page's title, paragraphs and
  lists (`RecognizeDocumentsRequest`, new in iOS 26). The builder confirms the exact API on the
  iOS 26 SDK. If it does not give what this spec needs, the fallback is accurate text recognition
  (`RecognizeTextRequest`) plus the layout pass below, which then does all the grouping
  **[Claude's call]**.
- Language: automatic language detection, with the writer's preferred languages as hints
  **[Claude's call]**. Each page is read on its own, so a page in another language still works.
- Pages are read one at a time, in order, off the main thread. Each photo is released as soon as
  its page is read. **Photos are never written to disk**, never put in the note, never kept.
- After Save, the menu closes to the page. While pages are read, **"Reading 3 pages…"** shows in
  the same place as the success note (the page's notice), with **Cancel** for long scans. Cancel
  stops reading; nothing is created and nothing more is shown.

### 3.4 The Markdown: basic only

The testable core is pure package code, in two steps:

1. **Layout** (`ScanLayout`): turns what Vision returned for one page into blocks:
   `title`, `heading`, `paragraph`, `listItem(bullet | number(n))`. Input is plain values (text,
   bounding box, line height), so tests feed it made-up pages.
2. **Builder** (`ScanMarkdownBuilder`): turns the blocks of all pages into one Markdown string.

The rules:

- **Title.** The first page's title (Vision's, or the first block if it is clearly larger than
  the body text) becomes `# Title` on the first line.
- **Headings.** A short single-line block that is taller than the page's body text and does not
  end like a sentence becomes `## Heading`. Exact thresholds are tuned on real pages, not pinned
  in tests **[Claude's call]**. A later page's title becomes `##`, never a second `#`
  **[Claude's call]**.
- **Lists.** Only where the page has bullets or numbers. Bullets become `- `. Numbers keep the
  page's number (`3. `). The page's own bullet glyph (•, ◦, ▪, –) is removed.
- **Paragraphs.** Everything else. The wrapped lines of one paragraph are joined into one line:
  with a space between Latin-script lines, with no space where either side is Chinese or Japanese
  (Korean spaces its words, so it joins with a space). A line that ends in a hyphen keeps the hyphen and is joined with no space,
  so no character from the page is ever dropped **[Claude's call]**.
- **Tables and columns** on the page come out as plain paragraphs in Vision's reading order
  **[Claude's call]**.
- **Pages** follow each other in order. A paragraph continues across a page break when the
  page's last line has no ending punctuation (`.`, `!`, `?`, `:`, `;`, `。`, `！`, `？`, and a
  closing quote or bracket after one); it joins with the same space rule as wrapped lines.
  Otherwise the next page starts a new paragraph. No rule (`---`) between pages: a rule would
  start a new slide (slides spec).
- Blocks are separated by one blank line. Line endings are `\n` (a new file has no endings to
  keep).
- **The page's characters stay the page's.** Text from the page is escaped where Lineform would
  read it as Markdown: `* _ ` ~ [ ] ( ) ! \` with a backslash, the set
  `MarkdownInlineSyntax.escapedMarker` removes again, and `$` so a price never becomes math
  (`MathDelimiters` skips `\$`). The builder checks by test that each escape it writes shows
  without its backslash in Read; any mark that would show a backslash is left as it is.
- **The note never starts with `---`** (that would open front matter). The first line is always
  the title or the first block's text.
- Nothing Lineform-specific is written into the note. No "Scanned on…" line, no metadata.

### 3.5 Saving: the existing rules

- The note is made the way New Lineform Note makes one (`PhoneAppIntents.perform`, `.newNote`):
  `OpenDocument.newDocument(in: folder)` with the folder whose + was tapped, then
  `OpenDocument.edit(markdown)`, then `flush()` at once so the file exists before the
  confirmation.
- So it is named from its first line by `DocumentNaming` (the `#` is removed; 60 characters at a
  word boundary; a unique name, "Title 2.md" when "Title.md" exists), created with a
  non-replacing write, and autosaved from then on. While the name still follows the first line,
  editing the title renames the file, as for any new note.
- If the current document cannot be put away (its save failed), the scanned text must not be
  lost. It is written as a new file in the tapped folder, without touching the open document:
  `saveNewNoteBeside` gains a folder parameter (today it always uses the save folder)
  **[Claude's call]**. If that also fails, see Edge cases.
- On success the word menu closes straight to the page (as opening a card does), the display
  mode switches to **Read**, and the note shows in the current theme and reading profile.
- A short notice confirms: **"Scanned 2 pages into “Title”"** ("Scanned 1 page into “Title”"
  for one page), using the file's real base name. It is the existing notice
  (`OpenDocument.noticeDuration`: 4 s, 15 s while VoiceOver runs) and is announced.
- After iOS ends the app, `@SceneStorage` reopens the note from its bookmark, as for any file.

### 3.6 Copy (English; all six languages)

- Camera permission, `NSCameraUsageDescription`: **"Lineform uses the camera to scan printed
  pages into notes. The photos stay on your iPhone and aren't kept."**
- No text: **"No text found on these pages."**
- Done: **"Scanned %lld pages into “%@”"**, with plural forms in the catalog.
- Reading: **"Reading %lld pages…"** with **"Cancel"**, plural forms in the catalog.
- Camera off: **"Camera access is off. Turn it on in Settings › Lineform."** with a button that
  opens Settings.
- Menu: **"Document"**, **"Scan"**.

### 3.7 App Review and privacy

- Add a line to the iPhone review note in `docs/release/app-store-release.md`: "Files ▸ + ▸ Scan
  opens Apple's document camera (VisionKit). The text is recognized on the device with Vision.
  The photos are not stored or sent anywhere; only the recognized text is saved, as a Markdown
  file in the folder the user chose."
- App Privacy answers do not change: no data leaves the device.
- `Lineform/Resources/Privacy.md` (and the iPhone's privacy text, if separate) gains one plain
  line: the camera is used only when you choose Scan, and the photos are not kept.
- The purpose string must stay specific (App Review 5.1.1). The approved wording is.

## 4. iPad and Duo (later)

Only what would change:
- iPad: the + pop-up anchors as a popover; the camera is Apple's and works the same.
- iPhone Duo: nothing in the flow changes. Where Files lives on the open inner screen is part of
  the Duo layout questions (decisions record, row 58).
- Nothing in the layout or builder is phone-specific; it carries over as is.

## 5. Accessibility

- **VoiceOver.** The + keeps its label ("New Document in iCloud"); its pop-up items read
  "Document" and "Scan". The camera is Apple's screen with Apple's own VoiceOver support;
  Lineform adds nothing inside it. The progress line and the "Scanned…" and "No text found…"
  results are announced (`ChromeAnnouncer`). Focus lands on the note in Read, as after any open.
  Nothing the writer needs goes away on a timer while VoiceOver runs.
- **Dynamic Type.** The pop-up is the system menu and follows it. The progress line and notice
  are chrome and follow it. The note itself follows the reading profile, like every document.
- **Reduce Motion.** The pop-up and camera are system UI. Closing to the page has no motion
  already.
- **Increase Contrast.** Lineform inks on the progress line and notice come from `PhoneInk`
  (AA through `Theme.readableInk`). The note in Read follows item 8's Increase Contrast.
- Targets stay at least 44 × 44 pt.

## 6. Files

Verified today:
- `LineformiOS/Menu/FilesSection.swift`: the root's + (`WordMenuRoundButton`,
  `newDocument(in:)`, `newDocumentLabel(in:)`).
- `LineformiOS/Menu/FolderView.swift`: a folder page's "New Document" button, which gets the
  same pop-up.
- `LineformiOS/OpenDocument.swift`: `newDocument(in:)`, `edit(_:)`, `flush()`,
  `saveNewNoteBeside(_:)`, `noticeDuration`, `openNotice`.
- `LineformiOS/Integration/PhoneAppIntents.swift`: the New Note path this reuses.
- `LineformiOS/DocumentScreen.swift`: `switchMode(to:)`, the notice display.
- `LineformiOS/Info.plist`: no camera key today.
- `Packages/LineformCore/Sources/LineformCore/Documents/DocumentNaming.swift`,
  `AutosavePlanner.swift`.
- `Packages/LineformCore/Sources/LineformCore/Markdown/MarkdownInlineSyntax.swift`
  (`escapedMarker`), `MathDelimiters.swift`.
- `docs/release/app-store-release.md`, `Lineform/Resources/Privacy.md`.

New:
- `Packages/LineformCore/Sources/LineformCore/Markdown/ScanLayout.swift`: page values → blocks.
- `Packages/LineformCore/Sources/LineformCore/Markdown/ScanMarkdownBuilder.swift`: blocks →
  Markdown. Pure and platform-neutral (`PackagePurityTests`).
- `Packages/LineformCore/Tests/LineformCoreTests/ScanMarkdownBuilderTests.swift`,
  `ScanLayoutTests.swift`.
- `LineformiOS/Scan/DocumentCamera.swift`: the VisionKit camera in SwiftUI.
- `LineformiOS/Scan/ScanTextRecognizer.swift`: Vision → page values, behind a
  `ScanTextRecognizing` protocol so tests inject pages.
- `LineformiOS/Scan/ScanFlow.swift`: camera result → recognize → build → save → Read → notice.
- `LineformiOS/InfoPlist.xcstrings`: `NSCameraUsageDescription` in six languages (the Mac has
  `Lineform/InfoPlist.xcstrings`; the iPhone has none yet).
- `LineformiOSTests/ScanFlowTests.swift`.

Changed: `FilesSection.swift`, `FolderView.swift`, `OpenDocument.swift`, `DocumentScreen.swift`, `Info.plist`,
`LineformiOS/Localizable.xcstrings`, `LineformiOSTests/PhoneReleaseResourceTests.swift`,
`docs/architecture/iphone-app.md` (new "Scan" section), `CLAUDE.md` (one feature line in the
iPhone section), the release and privacy docs above.

## 7. Edge cases

- **No text found** (blank page, photo of a picture, all pages unreadable): "No text found on
  these pages." shows in the same place as the success note. Nothing is created; the current
  document stays.
- **Camera denied or restricted.** Checked before presenting
  (`AVCaptureDevice.authorizationStatus(for: .video)`). Not yet asked: present the camera; iOS
  asks with the purpose string. Denied or restricted: no camera; "Camera access is off. Turn it
  on in Settings › Lineform." with a button that opens Settings
  (`UIApplication.openSettingsURLString`).
- **Many pages.** No limit of Lineform's own **[Claude's call]**. Pages are read one at a time and
  each photo is released after its page, so memory stays at about one page. The note can be
  long; it saves like any long note.
- **CJK and mixed language.** CJK lines join without spaces; Latin lines with one. A page mixing
  both joins each seam by the characters on either side of it. `DocumentNaming` already handles a
  CJK first line. Text is stored as Vision returns it; it is never normalised.
- **Handwriting.** Not promised. Whatever Vision reads is used. If it reads nothing, "No text
  found on these pages."
- **Backgrounding.** While the camera is open, VisionKit keeps its pages when the writer comes
  back. Reading runs inside a background-task assertion, like
  `OpenDocument.flushForBackground`. If the system ends the scan (the camera or the reading),
  nothing is saved and nothing is shown. Once the note's text is in the document, the usual save
  on `.inactive` / `.background` covers it.
- **Unwritable folder** (iCloud unavailable, a folder made read-only elsewhere). The text is
  already in the open document, so the existing rule applies: it stays on screen, the calm notice
  "Couldn’t save this document. Your text is still here." shows, and the next save retries. No
  "Scanned…" notice until a write is confirmed. If the current document could not be put away
  AND the side write fails, the scanned text is kept and the flow shows the same save notice; it
  is never dropped silently **[Claude's call on how it is kept]**.
- **A file appears under the planned name at the last moment.** The existing non-replacing write
  plans the name again (`OpenDocument.save`).
- **Page text that looks like Markdown** at the start of a paragraph (`# 1 rule`, `> note`,
  `| a |`, `---`): Lineform's reader removes no backslash before these, so escaping would show
  one. They are written as read **[Claude's call]**. Rare, and the writer can edit them. The
  note's first line is never `---`.
- **The root disappears while the camera is open** (iCloud signed out): `newDocument(in:)` does
  not fall back to another folder today, so the write fails and the unwritable-folder case above
  applies. The text is never moved to a folder the writer did not choose.
- **Another open starts while reading** (a Shortcut, Files app): the open generation guard in
  `newDocument()` wins; the scan text then goes beside, as above.

## 8. What stays unchanged

- Document does exactly what + does today, on a root or in a folder. Recent, search and every
  other part of Files are unchanged.
- Autosave, naming, the non-replacing create, reload, History and AI rules are unchanged.
- Nothing is added to the Mac. No new network path. No photos anywhere on disk.
- The app stays portrait in Files and in the camera.

## 9. Tests

Per CLAUDE.md "What to test": behaviour and text safety, never design values (no icon names,
sizes, colours or animation values).

Package (`ScanMarkdownBuilderTests`, `ScanLayoutTests`):
- Title, headings, bullets and numbers come out as `#`, `##`, `- ` and `N. `; the page's bullet
  glyphs are gone; the page's numbers are kept.
- Wrapped lines join with a space in Latin text and with none in Chinese and Japanese (Korean, which spaces its words, joins with a space);
  a mixed page joins each seam correctly.
- A line-end hyphen is kept; no character of the input is lost (every non-whitespace character
  of the input appears in the output, in order, apart from removed bullet glyphs).
- Escaping: `2 * 3`, `make_test_file`, `` `x` ``, `[a](b)`, `$5 and $10` render in Read as the
  same characters (render through `MarkdownPreviewRenderer` and compare the plain string).
- Several pages stay in order with no `---`. A page whose last line has no ending punctuation
  continues its paragraph on the next page (Latin and CJK); one that ends a sentence starts a new
  paragraph.
- The output never starts with `---`; empty or whitespace-only input gives nil.
- NFD and CJK input are kept byte for byte (no normalisation).

iPhone (`ScanFlowTests`, with a fake recognizer and a temporary folder):
- A scan from a root's + and from a folder's + each saves exactly one file, a `.md`, in that
  root or folder, named from its title;
  an existing "Title.md" gives "Title 2.md" and is not touched.
- No image file is written anywhere in the folder.
- Nothing is created on the camera's Cancel, on Cancel while reading, or when no text is found.
- When the system ends the scan, nothing is created and no notice shows.
- When the current document's save fails, its text is kept and the scanned text still reaches
  disk beside it.
- When the folder is unwritable, the scanned text stays in the document, the save notice shows,
  and no "Scanned…" notice shows.
- The display mode is Read after a scan.
- The notice names the saved file's real base name and the right page count.

Release resources (`PhoneReleaseResourceTests`, `PhoneCatalogCompletenessTests`):
- `NSCameraUsageDescription` is present in the iPhone Info.plist, and absent from the Mac's.
- It and every new string are translated in all six languages; `LocalizationSourceSweepTests`
  passes.

Not testable in the Simulator: the camera itself (`isSupported` is false there). The owner's
review of the camera step needs a device.

## 10. Decided (Claude's calls, for Carlos to review)

1. Every blue + in Files, on a root and inside a folder (`FolderView`'s "New Document"), opens the
   Document / Scan pop-up.
2. Camera off: "Camera access is off. Turn it on in Settings › Lineform." with a button that opens
   Settings.
3. Backgrounding: VisionKit keeps its pages when the writer comes back. If the system ends the
   scan, nothing is saved and nothing is shown.
4. "No text found on these pages." shows in the same place as the success note.
5. While pages are read: "Reading 3 pages…" in that same place, with Cancel for long scans.
6. Joining pages: a paragraph continues across a page break when the page's last line has no
   ending punctuation; otherwise the next page starts a new paragraph.
7. **API (Build 5, 2026-11-27).** Checked against the SDK in Xcode 27.2 (iOS 27.2 SDK; the API is
   marked iOS 26.0, the deployment target) and run on a rendered test page:
   `RecognizeDocumentsRequest` gives the page's title, its paragraphs in reading order (each with
   its lines and their boxes) and its lists (marker type, marker string, item text). It does NOT
   mark headings, and list items also appear among the paragraphs. So the recognizer uses it, and
   `ScanLayout` still does the grouping: Vision's title, headings by letter size, list items by
   Vision's marker or the line's own glyph or number, paragraphs. `RecognizeTextRequest` is not
   needed.
8. **Heading size is measured as width per character, not line height.** On the test page the
   line box height of body lines ranged 0.012–0.019 (it follows ascenders and descenders) while a
   40 pt heading's was 0.019–0.021; width per character separated them cleanly (≈0.010 body,
   ≈0.016 heading, ≈0.023 title). A CJK character counts as two. Thresholds (title 1.35×, heading
   1.2× the body's char-weighted median) are starting values for tuning on real pages.
9. **Escapes:** only `\ * _ ` ~` and a `[` that has a `]` after it on the line. Measured through
   the renderer: `\$` shows its backslash in Read and "$5 and $10" is not math there, so `$` is
   left alone; `\[a\]` and `\(x\)` read as math, so `]`, `(` and `)` are left alone (an
   escaped `[` already stops every link and image); a lone `[` is never escaped, because a line
   `\[` opens a math block. `!` is left alone.
10. **A first paragraph that starts with `---`** becomes the `# ` title line, so the note never
    opens front matter.
11. **Markers that are neither a glyph nor a plain number** ("a.", "(2)", "1.2") make a `- ` item
    that keeps the marker at the start of its text, so no character is lost. Numbers keep their
    delimiter (`3.` or `12)`).
12. **Korean joins with a space** (changed at review, 2026-11-27): Korean spaces its words, so a
    wrapped Korean line joins the next like Latin text. Only Chinese and Japanese join with none.
13. **Camera off is a system alert** (the approved line, Settings and Cancel), not the page's
    notice: Scan is tapped inside Files, where the page's notice is hidden under the menu.
14. **If both the open document and the side write fail,** the scanned text is held in memory
    (`ScanFlow.heldNote`) and written into the chosen folder as soon as a save succeeds again or
    the app becomes active. It is lost only if iOS ends the app first.
15. **The camera's error callback** is treated like Cancel: nothing is read, created or shown.
16. **"Reading N pages…" sits in the notice's place with a Cancel button** (the plain notice with a
    trailing button, 44 pt target); the plain notices ("Scanned…", "No text found…") are the
    existing `openNotice` (4 s, 15 s under VoiceOver, announced).
17. **Debug-only preview:** launching a Debug build with `-LineformScanPreview` shows the pop-up in
    the Simulator and feeds the mockup's two pages through layout, builder, save, Read and the
    notice. It is compiled out of Release.
