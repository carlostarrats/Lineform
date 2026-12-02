# Next update (after 2.0)

Decided 2026-12-02. Lineform 2.0 (build 58, iPhone + Mac) is in App Review, released MANUAL.
iPhone is approved; Mac is still waiting. Release both 2.0 versions together first. Everything
merged to `main` after build 58 ships in the next update, shortly after 2.0 is live.

## In `main` but not in 2.0 (build 58)

- **PR #39 — keyboard on a blank launch, cheaper typing** (merged 2026-12-02, `dbb1b83`)
  - iPhone: opening onto the blank page puts the caret in the page and raises the keyboard
    without a tap. Reopened documents, Files opens, first run, and Read/Preview launches are
    unchanged. What's New shows first; the keyboard follows when it closes.
  - Both apps: whole-text comparisons per keystroke use `TextIdentity` instead of `String ==`
    (was ~38 ms per MB on non-ASCII text).
  - iPhone: autosave lists the folder only on create/rename; search over large notes is
    debounced; workspaces resolve only when the switch is on; views follow a revision counter.
  - Mac: statistics, outline and slides read a native copy of the text; save status compares
    against saved text instead of hashing; date-only Files scans no longer re-encode.

Add any later merges to this list.

## When 2.0 is live on both stores

1. Bump the build number (and version, e.g. 2.0.1) for both apps.
2. Follow `docs/release/app-store-release.md`: archive, upload, TestFlight, then submit both.
3. What's New text for both apps, same words, two lines max.
4. Delete this file once the update is submitted.
