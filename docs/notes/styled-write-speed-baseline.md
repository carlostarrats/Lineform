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

## After the Japanese fix (2026-12-26) — the baseline for styled Write

iPhone (ms, medians):

| Note | Open | Key in body | Key in heading | Type `## ` | Font-size change | Read → Write |
|---|---|---|---|---|---|---|
| Corpus | 28.2 | 1.49 | 1.49 | 0.72 | 3.6 | 7.6 |
| Heading-dense | 27.1 | 1.73 | 1.84 | 0.62 | 3.6 | 8.0 |
| Chinese | 76.7 | 1.13 | 1.13 | 0.88 | 5.6 | 7.4 |
| Japanese | 1,002 | 7.94 | 7.77 | 7.53 | 76.9 | 11.1 |
| CRLF + BOM | 28.9 | 1.44 | 1.44 | 0.67 | 3.4 | 6.0 |

Mac (ms, medians):

| Note | Open (new editor in a window) | Key in body | Key in heading | Type `## ` | Font-size change |
|---|---|---|---|---|---|
| Corpus | 1,853 | 0.75 | 0.75 | 0.77 | 1,637 |
| Heading-dense | 1,641 | 0.65 | 0.62 | 0.68 | 1,372 |
| Chinese | 1,211 | 0.72 | 2.81 | 0.82 | 1,253 |
| Japanese | 4,950 | 7.34 | 7.08 | 7.55 | 4,904 |
| CRLF + BOM | 1,861 | 0.73 | 0.72 | 0.74 | 1,666 |

Japanese open (iPhone ~1 s, Mac ~5 s) and the Mac font-size change are TextKit laying out 1 MB of
text with ~300,000 font-fallback runs; a plain `UITextView` needs 0.78 s for the same note. Left
as is.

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
  stored text carries a substituted font per run of characters the profile font lacks; the copy
  did not, so they never matched and every pause rewrote the window, which the system then had to
  re-split into font runs. Japanese mixes three fallback fonts (kanji, kana, `、。`): ~1,900 runs a
  screen against ~80 for Chinese. Fix: `fixAttributes` on the copy before comparing
  (`MarkdownTokenStyler.AttributeSink.commit`, both apps).
- Mac font and theme changes applied `font =` / `textColor =` run by run over ~300,000 runs. Fix:
  reset the text to one run of base attributes first (`LineformTextView.applyTypography`).

## Notes

- The Mac test's first editor setup (frame and resizing set by hand) re-entered layout and crashed
  in `EmbeddedImageFoldTypesetter.init()` (AppKit makes a second typesetter for nested layout).
  The app's own setup (`makeNSView` order) does not; the test now uses it. No crash reports of
  this from real use.
- Budgets for the change are in the plan review ("How to measure the speed gate").
