# Styled Write: speed before the change

Recorded 2026-12-26 on `main` (before the 2.0.1 changes), for `docs/research/2026-12-26-styled-write-plan.md`.
The styled Write change is measured against the "After the Japanese fix" tables. Never asserted.

- Machine: Apple M4 Pro, 24 GB, macOS 27.3. Debug (the test host). iPhone: simulator "SC 17 Pro",
  393 × 852 pt window. Mac: hosted plan, 1100 × 800 window.
- iPhone: `PhonePerformanceBudgetTests.testStyledWriteBaseline*` (`-testPlan LineformiOSRelease`).
  Mac: `StyledWriteSpeedHostedTests` (`-testPlan LineformHosted`). One test per note, so each
  fits the 60 s allowance.
- Notes (`StyledWriteFixtures`, about 1 MB each): the existing corpus; heading-dense (every other
  line a heading, H1–H6); Chinese and Japanese prose with a heading every ten paragraphs; the
  corpus with CRLF line endings and a BOM.
- Caret and page at the END of the note. A keystroke is the edit, the typing-pause token pass and
  (iPhone) the visible spell pass; on the Mac also a frame (visible layout + display).

## After the Japanese fix (2026-12-26, after Fable's review) — the baseline for styled Write

Keystrokes type `あ` in the Japanese note and `字` in the Chinese one (fallback-font characters);
`a` elsewhere.

iPhone (ms, medians):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 15.0 | 1.48 | 1.48 | 0.73 | 3.5 | 8.9 |
| Heading-dense | 14.8 | 1.66 | 1.79 | 0.65 | 3.4 | 8.7 |
| Chinese | 33.3 | 0.97 | 1.00 | 0.75 | 5.2 | 8.2 |
| Japanese | 107 | 6.34 | 6.30 | 6.16 | 77.1 | 13.0 |
| CRLF + BOM | 17.0 | 1.48 | 1.47 | 0.73 | 3.4 | 8.9 |

Mac (ms, medians):

| Note | Open (new editor in a window) | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|
| Corpus | 1,775 | 0.78 | 0.80 | 0.84 | 1,593 |
| Heading-dense | 1,587 | 0.69 | 0.64 | 0.68 | 1,325 |
| Chinese | 1,194 | 0.77 | 2.75 | 0.79 | 1,200 |
| Japanese | 4,753 | 8.67 | 8.21 | 8.36 | 4,667 |
| CRLF + BOM | 1,796 | 0.75 | 0.77 | 0.78 | 1,581 |

The Mac's Japanese open and font-size change (~5 s) are TextKit laying out 1 MB of text with
~300,000 font-fallback runs. Left as is.

## After headings and the tighter page (iPhone, 2026-12-26, branch `styled-write-headings`)

Write sizes headings like Read, empty lines are half height, the page is 26 pt lines at 17 pt with
no letter spacing. Same tests and notes as above.

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 36.8 | 1.58 | 1.59 | 0.77 | 19.9 | 7.6 |
| Heading-dense | 47.2 | 1.77 | 1.93 | 0.79 | 30.2 | 7.5 |
| Chinese | 60.1 | 1.03 | 1.06 | 0.75 | 31.4 | 6.8 |
| Japanese | 154 | 6.41 | 6.48 | 6.30 | 118 | 1,296 |
| CRLF + BOM | 36.5 | 1.55 | 1.56 | 0.73 | 18.9 | 8.0 |

Budgets run in the same pass: open 1 MB 36.4 ms (was 66 before the fixes below), keystroke
1.61 ms, Write → Read at the end 426 ms (was 667), reading-assists profile setter 347 ms (was 505).

- **Typing is unchanged.** Open and font-size change cost more (finding headings and code blocks
  over the whole note, ~10 ms per MB) but stay well under a frame's worth on English.
- **Japanese Read → Write (1.3 s) is not new work.** The whole Japanese test takes 24.4 s at both
  the old and the new line spacing. The cost is TextKit choosing fallback fonts for all of 1 MB of
  Japanese (`fixFontAttributeInRange`, quadratic `NSMutableRLEArray` inserts) the first time
  layout reaches the end. At 1.5 line height the test paid it in an untimed step (jumping the
  caret to the end); at 1.3 it lands in the timed switch. Fixing fonts eagerly after the base pass
  was tried and is worse (the test ran past 60 s). Left for its own investigation.
- **Budget (e) "at the end" swings between runs** of the same code (Read → Write 8 ms or
  ~280 ms, Write → Read ~430 or ~730 ms). The code before this work measured 580 / 1,026 ms in the
  same session, so it is not this change; compare (e) only within one run.
- **After Fable's first review:** the per-edit check is bounded and code-aware (typing beside a
  6 MB picture or on a code comment no longer scans the note); a fence typed mid-note re-checks
  only where code blocks moved: corpus 14 ms, heading-dense 48, Chinese 22, Japanese 74, CRLF 12
  (edit, check and undo, median). Other numbers unchanged within noise.
- **What made the first build slow (do not retry):** a paragraph style per empty line (Japanese
  Read → Write 13 ms → 1.3 s, open 107 → 471 ms). Empty lines are now shrunk at layout time in
  `EmbeddedImageFoldLayout.shrinkEmptyLine`, with nothing written to the text. Six literal
  searches for heading starts were replaced by one `#` search (8.3 → 2.2 ms per MB).
- **Read** found its copy and reconnect pills with `enumerateAttribute` over the whole text
  storage on every layout pass, which forces every font to be fixed; it now records them once
  from the rendered string (`recordPillSources`), and `refitBlockAttachments` finds pictures by
  their U+FFFC character.

## After styled Write on the Mac (2026-12-27, branch `mac-styled-write`)

Mac (ms), same tests and notes, before (`3c7ed2c`) and after built side by side and run
alternately on one machine, five rounds; round 1 ran under heavy load and is left out. Median
[min–max] of rounds 2–5. The page is now 26 pt lines at 17 pt, no letter spacing, a 600 pt column.

| Note | | Open | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|---|
| Corpus | before | 1,859 [1,801–1,890] | 0.81 [0.78–0.83] | 0.81 [0.78–0.82] | 0.81 [0.81–0.84] | 1,636 [1,592–1,699] |
| | after | 938 [932–979] | 0.87 [0.86–0.90] | 0.88 [0.87–0.89] | 1.26 [1.25–1.30] | 1,043 [1,032–1,071] |
| Heading-dense | before | 1,641 [1,601–1,670] | 0.67 [0.66–0.71] | 0.65 [0.63–0.68] | 0.68 [0.67–0.71] | 1,338 [1,317–1,418] |
| | after | 640 [636–650] | 0.86 [0.84–0.89] | 0.86 [0.85–0.88] | 1.31 [1.28–1.34] | 910 [903–922] |
| Chinese | before | 1,238 [1,215–1,257] | 0.78 [0.77–0.80] | 2.66 [2.57–2.98] | 0.81 [0.79–0.88] | 1,254 [1,211–1,270] |
| | after | 578 [573–589] | 0.88 [0.85–0.89] | 2.81 [2.72–2.91] | 1.31 [1.30–1.32] | 932 [913–963] |
| Japanese | before | 4,857 [4,800–5,049] | 8.74 [8.65–8.91] | 8.39 [8.12–8.73] | 8.54 [8.28–8.73] | 4,716 [4,652–4,932] |
| | after | 4,550 [4,544–4,611] | 9.04 [8.65–9.12] | 8.87 [8.61–9.21] | 12.56 [12.48–13.30] | 4,800 [4,780–4,854] |
| CRLF + BOM | before | 1,841 [1,803–1,890] | 0.78 [0.76–0.82] | 0.79 [0.76–0.81] | 0.79 [0.78–0.80] | 1,635 [1,607–1,708] |
| | after | 930 [923–953] | 0.82 [0.80–0.85] | 0.83 [0.82–0.90] | 1.21 [1.19–1.33] | 1,036 [1,029–1,044] |

- Open and font-size change are faster (corpus open 1,859 → 938): no letter spacing means far
  fewer runs to lay out.
- The test's keystroke includes the typing-pause pass after every key. In the app that pass runs
  0.25 s after typing stops (`scheduleMarkdownHighlighting`), not between keys of a burst. Timed by
  phase, the part a key costs while typing (the edit and its layout) is 0.02–0.05 ms over before;
  the pause pass is 0.04 (corpus) to 0.14 ms (heading-dense) over, for writing the headings' own
  fonts: finding heading lines (0.07 ms a screen) and copying and writing back their extra runs.
- `## ` costs 0.4 ms more on English and 4 ms more on Japanese. The tracker restyles exactly the
  one line that became a heading (logged: one 116-character line per `## `), and AppKit re-fonts
  and lays out that line at heading size; Japanese pays for its font fallback on that line.
- Four costs found and fixed (details in `docs/architecture/editor-behavior.md` § Styled Write
  (Mac)): every pause re-searched the note for code blocks (keystroke 9 ms); `## ` went to the
  whole-note check (11 ms); a font-size change laid Japanese out an extra time (7.2 s); and, after
  profiling, three per-key costs:
  - Typing in a Chinese heading was 4.5 ms: the 23 pt heading at the 1.3 line height left the
    layout height at x.5 pt, AppKit asked the editor for that height on every key, the editor
    rounds up, and each request ran the scroll-preservation pass (1.8 ms). A request that rounds
    back to the current height now returns at once (`LineformTextView.setFrameSize`).
  - The remembered code blocks (a thousand in 1 MB) were rebuilt on every key (0.07 ms); now
    shifted in place from the first block the edit reaches (`MarkdownWriteLayout.shift`).
  - The heading fonts and paragraph styles were built on every pause and key (0.13 ms a pause);
    now built once per profile.

iPhone after the shared tracker (same tests, another simulator busy on the machine): corpus open
37.0, key 1.74, `## ` 0.84; Japanese open 162, key 6.75, Read → Write 1,294. Within noise of the
headings record above.

## Before the fix (first recording)

iPhone (ms, medians):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 28.5 | 1.57 | 1.50 | 0.77 | 4.0 | 10.3 |
| Heading-dense | 27.6 | 1.69 | 1.80 | 0.61 | 3.5 | 6.6 |
| Chinese | 162 | 4.34 | 4.38 | 4.16 | 6.3 | 6.3 |
| Japanese | 68,800 (page at end) / 1,038 (at top) | 267 | 34.5 | 19.1 | 107 | 1,736 |
| CRLF + BOM | 30.0 | 1.48 | 1.45 | 0.65 | 3.5 | 6.7 |

Mac (ms, medians):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|
| Corpus | 1,779 | 0.71 | 0.69 | 0.70 | 1,608 |
| Heading-dense | 1,567 | 0.58 | 0.56 | 0.59 | 1,333 |
| Chinese | 1,185 | 4.57 | 6.43 | 4.56 | 1,272 |
| Japanese | 4,816 | 232 | 231 | 231 | over 45 s |
| CRLF + BOM | 1,772 | 0.68 | 0.69 | 0.69 | 1,601 |

## Cause and fix

- The typing pass styles a copy of the visible window and writes it back only if it changed. The
  stored text carries a substituted font per run of characters the profile font lacks (and, in a text view,
  a private `NSOriginalFont`); the copy did not, so they never matched and every pause rewrote the
  window. Japanese mixes three fallback fonts (kanji, kana, `、。`): ~1,900 runs a screen against
  ~80 for Chinese. Fix: compare against a fixed twin of the copy, ignoring `NSOriginalFont`, and
  write the unfixed copy (`MarkdownTokenStyler.AttributeSink.commit`, both apps).
- iPhone open handed UITextView a text storage that had split 1 MB of Japanese into ~300,000 font
  runs, inserted one by one into a storage holding as many: the 69 s freeze. Fix: style a plain
  attributed string (`setDocumentText`).
- Mac font and theme changes applied `font =` / `textColor =` run by run over ~300,000 runs. Fix:
  reset the text to one run of base attributes first (`LineformTextView.applyTypography`).

## Notes

- The Mac test's first editor setup (frame and resizing set by hand) re-entered layout and crashed
  in `EmbeddedImageFoldTypesetter.init()` (AppKit makes a second typesetter for nested layout).
  The app's own setup (`makeNSView` order) does not; the test now uses it. No crash reports of
  this from real use.
- Budgets for the change are in the plan review ("How to measure the speed gate").

## Tags and one-line front matter (2026-12-27)

Before = `814cc7e`, after = branch `tags-front-matter`, built once each and run alternately, five
rounds, medians (same machine and method as above; the Chinese and Japanese notes open with front
matter, so the fold is on in them). The one outlier was the after build's first Chinese run
(Read → Write 321 ms, then 6.3 / 4.5 / 6.1 / 6.3 ms), a cold start.

iPhone (ms, medians, before → after):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 36.2 → 36.1 | 1.60 → 1.62 | 1.60 → 1.63 | 0.77 → 0.77 | 20.1 → 20.1 | 6.5 → 6.5 |
| Chinese | 63.5 → 63.3 | 1.04 → 1.03 | 1.06 → 1.08 | 0.76 → 0.76 | 31.5 → 31.7 | 6.0 → 6.3 |
| Japanese | 155.1 → 155.9 | 6.44 → 6.51 | 6.43 → 6.54 | 6.27 → 6.30 | 118.9 → 118.8 | 1,267 → 1,294 |

Mac (ms, medians, before → after):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|
| Corpus | 936 → 937 | 0.84 → 0.88 | 0.86 → 0.90 | 1.25 → 1.27 | 1,028 → 1,038 |
| Japanese | 4,562 → 4,567 | 9.14 → 9.16 | 8.69 → 8.59 | 12.41 → 12.55 | 4,754 → 4,795 |

Two small differences held in all five rounds: Mac corpus keystrokes +0.04 ms (no front matter
in that note) and iPhone Japanese Read → Write +27 ms (+2%, on a figure that was already 1.27 s).
Both stay far under a frame for typing; the Japanese Read → Write cost predates this change.
