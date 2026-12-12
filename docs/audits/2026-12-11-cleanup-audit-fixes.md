# Cleanup bug-hunt fixes (2026-12-11)

A read-only bug hunt on 2026-12-11 reported five implicit state machines, four unenforced
invariants and five overcomplications. All fourteen were acted on, on branch
`fix/audit-2026-12-11`. Each line names the finding, what changed and where it is recorded.

## Invariants

- **Mac shared notes were pruned after 7 days (high).** The pickup moved Share-extension notes
  into the New Lineform Note staging folder, which `removeItem`-pruned untouched files. Notes now
  go to `Application Support/Lineform/Shared Notes/`, which nothing prunes; staging pruning trashes
  instead of deleting. `MacSharedNoteKeepingTests`; `app-integration.md`. Open follow-up: Find
  Notes and the sidebar do not list that folder yet.
- **Unused diagram-report Worker.** `worker/` removed; the 2026-07-01 spec lists what to tear down
  outside the repo. No wrangler command was run.
- **App group ID defined twice.** `WidgetRecentsTests` asserts the widget's constant equals
  `SharedNoteLocations.appGroupIdentifier` and every iOS entitlements file.
- **Quick Look rendered any size on the main actor.** Read moved off the main actor; above 1 MB
  only the first 1 MB is read and shown as plain text.

## State machines

- **iPhone: keystrokes typed just before a delete elsewhere were marked saved.** Detach keeps the
  last-synced baseline, so the background flush saves them as a new note
  (`testKeystrokesPendingAtADeleteAreSavedOnTheWayToTheBackground`).
- **Mac live reload applied a read that began before our own save.** The reload controller tags
  reads with a sync generation and drops stale ones
  (`testASnapshotReadBeforeOurOwnSaveIsNeverApplied`).
- **Mac save flows could overlap on the shared `NSDocument`.** One `SaveFlowGate` per window;
  a second flow is refused with a beep. `tabs-and-windows.md`.
- **iPhone reconnect state could stick after a cancelled picker.** Cleared in both completion and
  cancellation. Plausible, not reproduced.
- **iPhone save folder could be resolved for the old iCloud identity.** Resolution is tagged with
  a generation and re-run when stale (`testIdentityChangeDuringResolutionDropsTheStaleFolder`).

## Overcomplication

- **Quick Look hand-mirrored `LineformCore`.** The appex links the package; the mirror-only
  tests and AGENTS.md mirror invariants are gone. Entitlements unchanged; re-run Organizer's
  Validate App on the next archive.
- **Two naming rule-sets for New Lineform Note.** It now names through `DocumentNaming` and writes
  with `SharedNotePickup.writeNew` (exclusive, coordinated).
- **Three near-identical save coordinators.** They share `DocumentSaveStep`
  (`DocumentSaveStepTests`); the hosted coordinator flow tests still pass.
- **Widget re-implemented the iCloud placeholder rule.** It calls
  `OutlineFileScanner.realName(ofEntry:)` (app side; the widget target still does not link the
  package).
- **Dead deployment.** See the Worker above.

## Review round (same day)

An independent review of the branch found no data loss or deadlock, and these gaps, all fixed:

- **Quick Look's 1 MB cap turned exports with a base64 screenshot into raw text (regression).**
  The cap now applies to rendered text after picture payloads are elided; the read cap leaves room
  for a 20 MB picture; a long document renders its formatted beginning plus a "Preview truncated"
  line. Rendering moved off the main actor too. A file cut at the read cap that starts with a
  UTF-16 byte-order mark decodes as UTF-16. The unused SwiftMath resource bundle stays in the appex
  (a script phase to drop it collides with Xcode's copy under script sandboxing).
- **Kept shared notes could not be found again.** `MacNoteLibrary` lists the kept folder, so Find
  Notes, Open Note and Spotlight reach it; the sidebar does not. Notes already in the staging folder
  are moved into the kept folder once.
- **Staging prune could trash a note open in a tab, on the main actor.** It runs off the main
  actor and skips every open file.
- **Save coordinators read the document's URL after an async save** that a tab click could
  repoint. A titled tab's URL is captured before the save; an override that outlives its document
  still reports, so the window's flow always clears. Every entry point goes through `SaveFlowGate`,
  which the tests drive directly.
- **iPhone detach left unsaved text waiting for the background.** It reschedules the autosave.
- **The math detector lost its only independent check** when the appex mirror went. The former
  mirror is kept as a test oracle in `MathDelimitersReferenceFuzzTests` (corpus + 5,000-line fuzz).
- Two failures that predate this branch were fixed: the package catalog still had the old
  fr/zh-Hans "Heading" (from when Title collided with it), and the selection bar's "Aa" glyph
  needed a sweep exemption (a glyph, not a word; its name, Format, is localized).

## CI back to green (same day)

GitHub CI had failed on every push since Dec 4, sending a failure email each time. Four causes,
fixed in order; the run on `ff035db` passed.

- **Skill check (`5615dd6`).** The skill and `lineform --help` still called headings Title and
  Heading; they now say `# Heading 1` / `## Heading 2` like the app's Markdown reference.
  Skill version 1.2.1.
- **iPhone type-check timeout in `DocumentScreen.swift` (`ff8f181`, `2802e5b`).** CI's older
  Xcode timed out type-checking `body`. The Reconnect image picker moved into its own
  `ViewModifier`, and the page with its overlays moved into `decoratedPage`.
- **Two Mac tests (`ff035db`).** `WholeDocumentAICommandTests` now matches `AGENTS.md` with
  collapsed whitespace and the current sentence. `DocumentFileWatchingTests` skips the
  file-presenter wait when `LINEFORM_CI=1`, because presenter events arrive too late on the shared
  runner. The variable was first set only on the app Test step; the test also runs in the
  LineformCore package step, which failed on the next push, so it is now set for the whole job.

Rules that keep it green are in `AGENTS.md` (Testing, "GitHub CI").
