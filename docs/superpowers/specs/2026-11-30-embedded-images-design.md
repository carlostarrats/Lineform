# Embedded pictures (base64 `data:` images) — design

Date: 2026-11-30 · Status: **approved by the owner 2026-11-30 with two changes (pill in Write only; embedded pictures go into every export that can hold them — linked pictures unchanged), folded in below** (mockup:
`Lineform-mobile/docs/mockups/embedded-images.html`) · Both apps (Mac + iPhone).

## The problem the owner saw

A friend exported a note from Codex with screenshots. Codex, Google Docs and similar tools write a
picture INTO the `.md` file as base64:

```markdown
Here is the dashboard:

![][image1]

[image1]: data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAA…(tens of KB)…
```

Google Docs writes the same thing with angle brackets: `[image1]: <data:image/png;base64,…>`.
Some tools write it inline instead: `![chart](data:image/png;base64,…)`.

Lineform showed the definition as one huge paragraph of letters (spell check underlining it) and
`![][image1]` as literal text, for two reasons:

1. Reference-style images (`![alt][id]` + `[id]: destination`) are not parsed anywhere.
2. `ImageResolver` treats every `data:` URL as remote, so it always draws the placeholder
   (rendering.md, "Inline local image rendering").

## What changes for the writer

| Where | Today | After |
|---|---|---|
| Read / Preview | wall of base64, `![][image1]` as text | the picture, where `![][image1]` sits |
| Styled PDF, Print | same wall | the picture |
| Write | wall of base64, red underlines | the line reads `[image1]: ` then a small chip **image1 · PNG · 84 KB**; no underlines |
| HTML export | wall as a paragraph | `<img src="data:…">` where the picture sits, definition line not emitted |
| Quick Look (Finder) | wall | definition hidden; the picture's place shows the usual `🖼` placeholder |
| The file | — | **never rewritten**, never split into image files |

## Decisions

### Read / Preview / Styled PDF / Print

- **Which images render.** `data:image/png|jpeg|jpg|gif|webp|heic|heif|svg+xml` with `;base64`
  (SVG only through the system decoder, see "AI and SVG"). Anything else (non-base64,
  `data:text/html`) stays the placeholder.
  `http(s)` stays the placeholder exactly as today — nothing is fetched.
- **Both spellings.** Inline `![alt](data:…)` and reference `![alt][id]`, `![alt][]` (collapsed:
  the alt is the label) and `![id]` (shortcut), resolved through `[id]: data:…` or
  `[id]: <data:…>` definitions anywhere in the document. Labels match case-insensitively with
  inner whitespace collapsed (CommonMark). The FIRST definition of a label wins (CommonMark).
- **Where.** Only an image ALONE on its line becomes a picture — the existing rule for local
  images. An inline-style picture mid-sentence stays the `🖼 alt` placeholder token, as local
  images do today; a reference-style one mid-sentence stays literal text (built: the flat inline
  pass has no document-wide definitions, and exports put them on their own line).
- **Definitions disappear.** A reference definition line whose destination is a `data:image`
  URL is not drawn in Read/Preview/PDF/Print/HTML/Quick Look/read-aloud. Definitions of ordinary
  URLs (`[site]: https://…`) keep rendering as they do today; making `[text][id]` reference LINKS
  work is a separate change (follow-up), so this one cannot hide a URL a link needs.
  A definition is recognised only as CommonMark allows: at most 3 spaces of indent, not inside a
  fenced code block or front matter, and not continuing a paragraph (the line before is blank,
  another definition, or the start of the document).
- **No Reconnect for embedded pictures.** Reconnect rewrites a path; there is no path. A picture
  that cannot be shown (malformed base64, unsupported type, over the caps, missing definition)
  is the `🖼 alt` placeholder with no pill.
- **Missing definition.** `![][image9]` with no `[image9]:` stays literal source text, as today
  (CommonMark: it is not an image).
- **Caps.** Decoded bytes ≤ 20 MB per picture; source pixels ≤ 100 megapixels (a decompression-bomb
  guard read from the header before decoding). Over either → placeholder. Decoding uses ImageIO's
  thumbnail path at the fitted pixel size, so a big photo is never decoded at full size.
- **No network.** Decoding is base64 → bytes → ImageIO, all on the device. The network-free
  promise holds; the invariant in CLAUDE.md is reworded from "`http(s)`/`data:` are never fetched"
  to "`http(s)` is never fetched; `data:image` is decoded on the device, never fetched".
- **Off the main thread, without a flash.** Rendering is synchronous today. Small pictures decode
  inline: a picture of ≤ 1 M base64 characters (~750 KB) decodes during the render (a few ms; no
  placeholder flash on open — the owner has flagged flashes before). Larger ones decode on a
  background queue: the render shows the placeholder, and when the decode lands
  the view re-renders once. Exports (Styled PDF, Print) always decode synchronously — they are
  off-screen and must be complete.
- **Cache.** `EmbeddedImageProvider` mirrors `ImageAttachmentProvider`: an `NSCache` of the small
  fitted raster keyed by (payload length + full hash, fit box, scale), plus a failure cache. The
  base64 text is never copied into the cache.

### Write mode — the chip (needs approval, see mockup)

- The base64 payload of every `data:image` destination — in a definition line AND in an inline
  `![alt](data:…)` — is **folded** into one chip: `image1 · PNG · 84 KB` (label, type, decoded
  size; inline images use the alt text, or "Image" when empty). The rest of the line stays
  visible source: `[image1]: ` then the chip; `![chart](` chip `)`.
- **Display only**, like change marks: the text storage, the file, undo, autosave, search and
  copy all still hold the full base64. Copying a selection that includes a chip copies the real
  text. Folding is done in layout (TextKit 1 glyph generation: the payload's glyphs are hidden and
  one glyph is given the chip's width), so the line is ONE line tall instead of hundreds.
- **Caret.** The chip is one unit: arrow keys jump over it, a click lands before or after it,
  a selection can include it whole but never half of it.
- **Delete.** Backspace just after the chip, or Delete just before it, removes the **whole
  definition line** (for an inline image: the whole `![…](…)`) in one undo step. Typing can never
  land inside the payload.
- **Chip look.** Theme-derived: a rounded capsule, a `photo` glyph, the reader's secondary ink on
  a faint fill; AA contrast on all five themes (`Theme.readableInk`). Same words on Mac and iPhone.
- **Spell check** skips link/image definition destinations (`MarkdownSpellCheckRegions`), the
  same way it already skips inline link/image destinations.
- **`MarkdownRangeAnalyzer` stays line-local**: a definition line is recognised from its own
  text, never by looking at other lines. Folding uses the same line-local test (a definition
  that is "continuing a paragraph" is still folded in Write — folding is about not showing a
  wall, not about whether Read treats it as a definition).

### Exports — embedded pictures go wherever a format can hold them (owner, 2026-11-30)

Owner (correcting an earlier "every export" reading): "If the image is embedded and it can be
exported, it makes sense to do so." ONLY embedded pictures change. Linked pictures stay exactly as
today in every export, and no preflight changes (`ImageExportPreflight` still runs for Styled PDF
and Print only). Remote `http(s)` pictures are never fetched. All of this lives in the shared
`ExportContent`, so both apps match.

| Format | Linked picture | Embedded picture | Definition line |
|---|---|---|---|
| Styled PDF, Print | unchanged (the picture when it resolves) | the picture | not printed |
| PDF (Normal, raw source) | unchanged (its source line) | the source with the base64 folded to its chip text `[image1 · PNG · 84 KB]`, then the picture under it | its chip text, never the base64 |
| RTF (Mac) | unchanged (placeholder caption) | the picture | not written |
| HTML | unchanged (path as written) | the `data:` URI as written | not emitted |

- **Normal PDF** stays "the source as typed" — the base64 is the one thing it no longer prints
  (pages of letters are not the source anyone wants on paper); every other character is verbatim.
- **RTF**: Cocoa's RTF writer drops attachments, so each embedded picture is written as a standard
  `{\pict\pngblip …}` group (PNG, at its fitted size), which Word and Google Docs read. Pages and
  TextEdit do not show it (Cocoa's RTF reader ignores `\pict`); Styled PDF is the answer there.
- **HTML stays one-to-one**: an embedded picture is already a `data:` URI in the source, so it is
  emitted as written. Reference-style pictures emit `<img src>` with their definition's destination.

- **Quick Look appex** (Finder) never draws pictures: it hides `data:image` definition lines and
  draws `![][id]` as the `🖼` placeholder.

### Parity and where code lives

All parsing and decoding is in `Packages/LineformCore` (`Markdown/`): `MarkdownReferenceDefinitions`
(line test + document collection), `EmbeddedImage` (parse `data:` → type + payload range, decoded
size estimate), `EmbeddedImageDecoder` (caps + ImageIO), and `EmbeddedImageProvider` in
`Markdown/Rendering/`. The chip's fold logic (which ranges, what label) is shared; only the
drawing/selection glue is per-app (`LineformTextView`, `LineformiOSTextView`).

## Embedding as a choice (owner, 2026-11-30)

Owner: "I want linking as default, but … embedding should be a choice", on Mac and iPhone.

- **Linking stays the default.** A pasted or dropped picture is still written to `images/` beside
  the note and linked, exactly as today.
- **Every picture has a state pill**, not only new ones (owner, 2026-11-30: "it going away is
  weird because what if you want to change it later?"). It reads the picture's current state:
  **Linked ▾** or **Embedded ▾**. Clicking it drops a small menu with ONE choice, the opposite
  state: **Embed in Note (≈ 340 KB)** on a linked picture (the size is the estimate after
  shrinking, so the writer sees what the note will grow by), **Save as File and Link** on an
  embedded one. Choosing nothing keeps it as it is. Nothing about the pill is on a timer.
- **Write only (owner, 2026-11-30: "Read mode should be clean").** Read has no pill on pictures,
  and neither does Preview's rendered side; in Split the pill lives on the Write side.
- **Where it sits in Write:** at the end of the picture's own line (after `)` — after the chip for
  an inline embedded picture, after `![][image1]` for a reference-style one). The definition
  line's chip gets no pill: one control per picture, on the line where the picture appears.
  When the line's last fragment has no room left, the pill sits just under its end, right-aligned
  in the text column, never pushing text (it is an overlay). A linked picture whose file is missing
  gets no pill (nothing to embed; Read's Reconnect is unchanged). Remote `http(s)` pictures get no
  pill (nothing is fetched).
- **When it shows.**
  - *Mac:* on hover over the picture line, and whenever the caret is on that line, so a keyboard
    user sees it. Right-click on the line offers the same choice.
  - *iPhone:* tapping the picture line puts the caret there and shows it; it stays while the caret
    is on that line. Long-press adds the same choice to the system edit menu.
  - *Right after a paste or drop* the pill is already showing on the new picture (the caret is on
    its line); after that it behaves like every other picture's.
- **Without a mouse.** Mac: Format ▸ Image ▸ Embed in Note / Save as File and Link acts on the
  picture at the caret (menu bar, keyboard reachable). Both apps: the choice is an accessibility
  custom action on the editor while the caret is on a picture line.
- **Save as File and Link** writes the picture into `images/` beside the note (the paste path's
  coordinated, never-overwriting write and `ImageFileNaming`; same "folder not writable" notice,
  and nothing changes) and replaces the data URI with the path. For a reference-style picture the
  image line becomes `![alt](images/…)` and its definition line is removed only when no other
  image in the note uses that label.
- **Embedding shrinks first:** longest side 2048 px (never enlarged); PNG stays PNG when the
  picture has transparency or came in as PNG (screenshots), otherwise JPEG at quality 0.8 (photos,
  HEIC). Written as an inline `![alt](data:image/…;base64,…)` on the same line, keeping the alt.
  Write shows it folded as the chip at once.
- **One undo step** through the normal edit path (Mac `shouldChangeText → replaceCharacters →
  didChangeText`; iPhone `EditorCommands`), so autosave, change marks and History see an ordinary
  edit. The original picture file is never deleted or moved — embedding only changes the note.
- **Off the main thread:** reading and recompressing the picture runs in the background; the edit
  lands only if the line still holds exactly the image text it started from (else nothing
  happens), like Reconnect's stale-range check.

## AI and SVG

- **AI cannot add pictures**, and this change does not let it. Every AI revision passes
  `MarkdownStructureGuard`, which refuses any structure change — an image or a definition line is
  structure. That stays true; an embedded payload is never sent to an AI either (it is not a
  `MarkdownStructureMap` prose segment).
- **SVG** (`data:image/svg+xml;base64,…` and linked `.svg`) is decoded only through the system
  image decoder (`NSImage(data:)` / `UIImage(data:)`), never a web view or anything that can run
  script. Where the platform's decoder returns nothing, the 🖼 placeholder shows. Embedding a
  linked SVG keeps it as SVG (no rasterising).

## Tests (targeted)

Package: definition line parsing (indent, `<…>`, title, CRLF, BOM on line 0, label case and
whitespace, first-wins, inside fence, continuing a paragraph), reference resolution (full,
collapsed, shortcut, missing definition), `data:` parsing (types, missing `;base64`, whitespace
inside payload), decoder (valid PNG, malformed base64, unsupported type, over 20 MB, over 100 MP),
block grouping (`.image` for a reference image, definition lines dropped), HTML export (`<img>`
for reference, definition not emitted), spell-check regions skip a definition destination, fold
ranges for Write, embed/un-embed text rewrites (alt kept, CRLF line, shared label kept, stale line
refused), shrink rules (PNG with alpha stays PNG, photo → JPEG, never enlarged). Mac + iPhone:
chip fold/caret/delete and the embed/un-embed edit as one undo step on each text view.

## Follow-ups (not in this change)

- Reference-style LINKS (`[text][id]` + `[id]: https://…`).
- Keep multi-MB payloads OUT of the text storage (substitute a placeholder character, keep the
  bytes beside the document model, splice them back on save/copy). Measured 2026-11-30 on the
  iPhone simulator: opening a note with 7.8 MB of base64 takes ~7 s and 1.1 MB ~2–3 s, all of it
  TextKit laying out the hidden payload inside `setAttributedText`. Typing after open is smooth.
- The iPhone pill menu's "Embed in Note (≈ 179 KB)" wraps to two lines.

## Built and measured (2026-11-30)

- Loose fold: a bare `data:image` run of 256+ characters outside picture syntax folds to a chip
  (no pill), so a broken note never shows base64.
- Spell check skips every payload (it cost ~4 s at open on the iPhone for 7 MB).
- Typing pauses restyle through a diffing `AttributeSink`: only changed attributes are written,
  each piece in its own transaction, never a payload paragraph. Before: ~4 s freeze per pause in a
  6 MB note on the iPhone; after: 1.1 MB note 95% idle while typing.
- Per-keystroke whole-document walks removed: dirty check, Writing Tools math scan, rule and `$$`
  candidates, per-glyph fold lookup.

## Large embedded images: "Load this note faster?" (owner-approved, 2026-11-30)

Mockup: `Lineform-mobile/docs/mockups/large-pictures-notice.html`. A note whose embedded base64
adds up to `LargeEmbeddedImages.threshold` (3 MB) is slow to open, because TextKit lays out the
hidden payload. The fix the writer can choose is to move the pictures into files.

- **Alert, once the note is open** — the system alert on both apps (owner: "it looks fake… not a
  native one" about a drawn card, so no drawn card): title "Load this note faster?", message "Its
  embedded images slow it down.", buttons Convert to Linked Images (default; Return on the Mac)
  and Not Now (Esc). iPhone: `UIAlertController`. Mac: `NSAlert` as a sheet on the note's window.
- **Not Now** is remembered per note (`LargeImagesDecline`, the note's path, last 300 notes); that
  note never asks again. A sheet taken down because another note replaced this one is not an answer.
- **Convert** writes every embedded picture into `images/` beside the note (never overwriting, no
  file picker) and rewrites the note as ONE edit: one layout, one Undo puts every picture back.
  If any picture cannot be written, nothing changes and no files are left.
- **Menu item**, only while the note has embedded pictures: iPhone ⋯ ▸ Convert to Linked Images;
  Mac Format ▸ Image ▸ Convert to Linked Images.
- **Untitled notes** get no alert (no folder for the images). The iPhone shows only the loader.
- **Loader — iPhone only.** "Loading images…" in a small centred pill with a spinner while the
  note goes in (the page opens empty, the text goes in on a later turn). The Mac has no pill: its
  window is not on screen until the text is laid out, so a pill inside it was never seen (built,
  captured every 0.5 s, removed). Small call, recorded here.
- **Mac sandbox:** a note opened on its own from Finder gives the sandbox that one file, not its
  folder. Convert (and Save as File and Link) then asks ONCE with the system open panel, already
  on the note's folder ("Choose this note’s folder so Lineform can save its images there.", Grant
  Access); the grant is a security-scoped bookmark (`ImagesFolderAccess`, last 100), so that
  folder and every folder below it never ask again, across relaunches. Cancel changes nothing.
- **Undo takes the files away too:** Convert and Save as File and Link register the written files
  in the SAME undo group as the text (`LinkedImageFiles`): Undo moves them to a holding folder in
  the app's temporary folder and removes an `images/` folder Convert created once it is empty;
  Redo puts them back, never over another file. A failed or stale Convert deletes what it wrote.
- **Live reload** of a large note does not ask again (only an open or a sidebar switch does).
- **Open-time speed-up both apps get:** the fold scan reads each payload's size without copying
  it (`EmbeddedImage.summary(ofDestination:)`), which removed about 1 s of a 7.8 MB note's Mac open.

- **Slides check:** `MarkdownSlides.isPresentable` first jumps from `-` to `-` for a line that
  could be a `-` break (`mayHaveBreak`; base64 has no `-`), so a note with none skips the split:
  0.185 s → 0.016 s on 7.8 MB, on every text change, both apps.

Measured 2026-11-30 (Mac Debug, 7.8 MB embedded note, `open` to window): 3.8 s (about 7 s before
this work); the same note after Convert: 0.27 s. What is left of the 3.8 s is TextKit 1 typesetting
one glyph per hidden base64 character. Tried and rejected: one glyph for a whole fold through a
custom `NSGlyphGenerator` (TextKit 1 needs a glyph for every character; it regenerates forever),
null glyphs for the payload (2.88 s vs 2.95 s, and breaks the fold's line layout). Kept: a
typesetter that answers the fold's control characters itself (`EmbeddedImageFoldTypesetter`,
3.1 → 2.95 s layout). Convert is the fix the writer gets for the rest.
