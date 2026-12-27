# Styled Write: speed before the change

Recorded 2026-12-26 on `main` (before the 2.0.1 changes), for `docs/research/2026-12-26-styled-write-plan.md`.
These are the "before" numbers the styled Write change is measured against. Never asserted.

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

## iPhone (ms, medians)

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 28.5 | 1.57 | 1.50 | 0.77 | 4.0 | 10.3 |
| Heading-dense | 27.6 | 1.69 | 1.80 | 0.61 | 3.5 | 6.6 |
| Chinese | 162 | 4.34 | 4.38 | 4.16 | 6.3 | 6.3 |
| Japanese | 1,038 (open at top) | **267** | 34.5 | 19.1 | 107 | **1,736** |
| CRLF + BOM | 30.0 | 1.48 | 1.45 | 0.65 | 3.5 | 6.7 |

## Mac (ms, medians)

| Note | Open (new editor in a window) | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|
| Corpus | 1,779 | 0.71 | 0.69 | 0.70 | 1,608 |
| Heading-dense | 1,567 | 0.58 | 0.56 | 0.59 | 1,333 |
| Chinese | 1,185 | 4.57 | 6.43 | 4.56 | 1,272 |
| Japanese | 4,816 (one run) | **232** | **231** | **231** | **over 45 s** (not run) |
| CRLF + BOM | 1,772 | 0.68 | 0.69 | 0.69 | 1,601 |

## Japanese is a bug today, on both apps

Found while recording this; not caused by styled Write.

- iPhone: replacing the text of a 1 MB Japanese note while the page is near its end (a live reload
  from another device) took **68–69 s** in `setDocumentText`. Opening the same note at the top
  takes 1.0 s; a plain `UITextView` needs 0.78 s just to lay it out.
- iPhone: a keystroke near the end costs 267 ms (Chinese 4 ms).
- Mac: every keystroke near the end costs about 230 ms; a font-size change near the end ran past
  45 s.
- Chinese of the same size is fast, so it is Japanese specifically (kana / Japanese line breaking
  through TextKit 1 laying out to the end), not CJK in general. Fix before styled Write, then
  re-record this row.

## Notes

- The Mac test's first editor setup (frame and resizing set by hand) re-entered layout and crashed
  in `EmbeddedImageFoldTypesetter.init()` (AppKit makes a second typesetter for nested layout).
  The app's own setup (`makeNSView` order) does not; the test now uses it. No crash reports of
  this from real use.
- Budgets for the change are in the plan review ("How to measure the speed gate").
