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
- **Mac save flows could overlap on the shared `NSDocument`.** One `activeSaveFlow` per window;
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
