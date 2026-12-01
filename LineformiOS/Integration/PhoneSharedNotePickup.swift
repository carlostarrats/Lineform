import Foundation
import LineformCore
import os

/// Picks up what the Share extension (`LineformShareiOS`) could not put straight into iCloud.
/// Each time the scene becomes active (never under XCTest, at the call site), off the main thread:
///
/// 1. The change-mark ledger: a note the extension wrote into iCloud that still holds the bytes it
///    wrote is recorded as Lineform's own write, so it never gets an amber dot.
/// 2. Notes in the app group's `Shared Notes/` (iCloud off, and every Debug build) are moved into
///    the on-device folder (On My iPhone › Lineform), coordinated and never overwriting, each
///    recorded as Lineform's write; a source is deleted only after its copy is written.
///
/// It only ever CREATES new files beside the others, so the open document is never touched;
/// Files sees them through its folder monitor.
enum PhoneSharedNotePickup {
    private static let running = OSAllocatedUnfairLock(initialState: false)

    static func run() {
        guard running.withLock({ isRunning in
            if isRunning { return false }
            isRunning = true
            return true
        }) else { return }
        Task.detached(priority: .utility) {
            defer { running.withLock { $0 = false } }
            guard let shared = SharedNoteLocations.sharedNotesFolder() else { return }
            SharedNoteMarkLedger(sharedNotesFolder: shared).drain { data, url in
                PhoneChangeMarks.shared.records.noteWrite(data, to: url)
            }
            guard !SharedNotePickup.waitingNotes(in: shared).isEmpty else { return }
            let device = DocumentFolderResolver.live().deviceFolder
            for moved in SharedNotePickup.moveAll(from: shared, into: device) {
                PhoneChangeMarks.shared.records.noteWrite(moved.data, to: moved.url)
            }
        }
    }
}
