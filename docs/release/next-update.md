# Next update: 2.0.1 (build 62)

2.0 has been live on both stores since 2026-12-03 (iPhone build 61, Mac build 58). 2.0.1 ships
both apps together on branch `release-2.0.1`. Delete this file once 2.0.1 is submitted.

## What's in it

- **Age range (California AB 1043, in force 2027-01-01).** Both apps ask Apple for the age range at
  launch. Before archiving, do the "Next release only: age range" section in
  `app-store-release.md`.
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

> Faster typing and fixes for saving and shared notes.
> Lineform now supports Apple's age range check.

## Steps

1. Age-range steps from `app-store-release.md`, then delete that section.
2. Run the full tests once, then open a PR, merge on green CI, archive and upload both apps, and
   put them on TestFlight.
3. After the owner says go, submit both apps for review with a MANUAL release, and release them
   together.
