# Next update: 2.0.1 (build 63)

2.0 has been live on both stores since 2026-12-03 (iPhone build 61, Mac build 58). 2.0.1 ships
both apps together on branch `release-2.0.1`. Delete this file once 2.0.1 is submitted.

## What's in it

- **Age range (California AB 1043, in force 2027-01-01).** Both apps ask Apple for the age range at
  launch. Before archiving, do the "Next release only: age range" section in
  `app-store-release.md`.
- **Styled Write (both apps, 2026-12-26/27).** Write looks like Read: headings at their sizes with
  gray `#` marks, empty lines at half height, a tighter page (line height ×1.3, 8 pt paragraph
  spacing; was 1.5 / 12) and a 600 pt column on the Mac (was 820). An untouched page moves to the
  new defaults; a page the writer changed keeps its settings. Rules: `docs/architecture/iphone-app.md`
  § Styled Write and `editor-behavior.md` § Styled Write.
- **Block Spacing changes Write too (both apps, 2026-12-27).** It sets the gap between paragraphs in
  Write (a third of a line at 0, half at the default, a full line at the top). Before, it did
  nothing in Write. The control's label still says "(Read / Preview)" on both apps and Markdown
  Basics still says it is for Read and Preview: fix the label and that line before submitting.
- **Edit Table (iPhone, 2026-12-27).** With the caret in a table, the writing bar shows Aa · Edit
  Table · Tidy. Edit Table opens a sheet of cells with + Row and + Column; the table can still be
  edited as text. Tables with a backtick, or over 2,000 cells, stay text-only.
- **Tags in search (both apps, 2026-12-27).** Tags come from front matter `tags:` and inline `#tag`.
  iPhone: tag chips under the Files search; a tap filters. Mac: typing `#` in All Files search
  offers tags. Spec: `docs/architecture/search.md`.
- **Front matter on one line (both apps, 2026-12-27).** Write folds front matter to one gray line
  (date · author · tags); tapping it or moving the caret in opens it. The file never changes.
- **Widgets redesigned (iPhone, 2026-12-27).** Small, medium and large, headed by the L mark and
  "Recent"; the large one shows each note's folder.
- **Tagline.** The first-run screen on both apps now says "Calm Markdown writing" (all six
  languages), matching lineform.app.
- **Mac: speed work from PR #39.** Statistics, outline and slides read a native copy of the text.
  Save status compares against the saved text. Typing does cheaper whole-text comparisons.
- **Mac look (PR #42).** The quote bar is 1.5 pt and centred under the list markers, and the AI card
  and selection toolbar use solid surfaces.
- **2026-12-11 bug-hunt fixes, both apps.** Save flows have one gate, Mac shared notes are no longer
  pruned, Quick Look renders off the main thread with a cap, the widget's app group is pinned, the
  iPhone keeps keystrokes typed just before a file is deleted elsewhere, and the iPhone autosave
  reschedules. The full list is in `docs/audits`.
- **Long Japanese notes no longer lag (both apps, 2026-12-26).** Typing Japanese near the end of a
  1 MB note went from 230–267 ms a key to about 6–9 ms; a live reload near the end no longer
  freezes the iPhone for over a minute; a Mac font-size change went from over 45 s to about 5 s.
  Opening is faster on iPhone for every note (1 MB English 28 → 15 ms, Japanese 1 s → 0.11 s).
  Reviewed by Fable until clean (4 rounds). Cause and test: `docs/architecture/editor-behavior.md`.
- **CI fixes.** These are only for GitHub; they don't change the apps.

## App Store "What's New" (same words on both, two lines max)

Paste each language into its App Store Connect localization, on the Mac and the iPhone version.

- English (U.S.)
  > Write now looks like Read. Search by tag, and front matter folds to one line.
  > New iPhone widgets and table editor, faster Japanese notes, and Apple's age range check.
- Spanish (Mexico / Spain)
  > Escritura ahora se ve como Lectura. Busca por etiqueta; el front matter cabe en una línea.
  > Nuevos widgets y editor de tablas en iPhone, notas en japonés más rápidas y la comprobación de edad de Apple.
- French
  > Écriture ressemble désormais à Lecture. Recherchez par tag ; le front matter tient sur une ligne.
  > Nouveaux widgets et éditeur de tableaux sur iPhone, notes japonaises plus rapides et contrôle d'âge d'Apple.
- German
  > Schreiben sieht jetzt aus wie Lesen. Suche nach Tags, Front Matter auf einer Zeile.
  > Neue iPhone-Widgets und Tabelleneditor, schnellere japanische Notizen und Apples Altersprüfung.
- Japanese
  > 「執筆」が「閲覧」と同じ見た目に。タグで検索でき、フロントマターは1行にまとまります。
  > iPhoneの新しいウィジェットと表エディタ、日本語の長いノートの高速化、Appleの年齢確認に対応。
- Simplified Chinese
  > “写作”现在与“阅读”外观一致。可按标签搜索，前置元数据折叠为一行。
  > 全新 iPhone 小组件和表格编辑器，日文长笔记更流畅，并支持 Apple 年龄范围检查。

Mode and tag words follow the apps' own translations (`Localizable.xcstrings`: Write = Escritura,
Écriture, Schreiben, 執筆, 写作; Read = Lectura, Lecture, Lesen, 閲覧, 阅读; Tags = Etiquetas, Tags,
Tags, タグ, 标签).

## Steps

1. Age-range steps from `app-store-release.md`, then delete that section.
2. Run the full tests once, then open a PR, merge on green CI, archive and upload both apps, and
   put them on TestFlight.
3. After the owner says go, submit both apps for review with a MANUAL release, and release them
   together.
