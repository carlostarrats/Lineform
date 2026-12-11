import AppKit
import LineformCore

/// Picks up what the Share extension (`LineformShareMac`) could not put straight into iCloud.
/// Each time Lineform becomes active (never under XCTest, never while the first-launch intro is
/// up), off the main thread:
///
/// 1. The change-mark ledger: a note the extension wrote into iCloud that still holds the bytes it
///    wrote is recorded as Lineform's own write, so it never gets an amber dot.
/// 2. Notes in the app group's `Shared Notes/` (iCloud off, and every Debug build) are MOVED into
///    `Application Support/Lineform/Shared Notes/` first (so they are never opened twice),
///    recorded, then opened as real autosaving documents the writer can Save As anywhere. That
///    folder is never pruned: once the extension said "Saved to Lineform" the note is the
///    writer's, even if they close its tab without Save As. (Until 2026-12-11 they went into the
///    New Lineform Note staging folder, which deletes files untouched for 7 days.) They open as TABS in
///    the frontmost document window, placed the way File ▸ Open places files (several shares
///    opened as several windows when this went through Launch Services, found by hand
///    2026-12-01). A source is deleted only after its copy is written.
@MainActor
enum MacSharedNotePickup {
    private static var observer: NSObjectProtocol?
    private static var isRunning = false

    /// Starts listening for activation. Called once from `applicationDidFinishLaunching`, never
    /// under XCTest.
    static func install() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { MacSharedNotePickup.run() }
        }
    }

    static func run() {
        guard !isRunning, !FirstLaunchIntroPresenter.shouldShowIntro else { return }
        isRunning = true
        Task {
            let notes = await Task.detached(priority: .utility) { pickUp() }.value
            await open(notes)
            isRunning = false
        }
    }

    /// Opens `notes` as tabs in the frontmost document window. At a cold launch that window may
    /// not exist yet, or not be listening yet, so delivery is retried for up to 3 s until a window
    /// confirms it took them; failing that, each note goes through Launch Services (a window per
    /// note, but never a note left unopened).
    private static func open(_ notes: [URL]) async {
        guard !notes.isEmpty else { return }
        for _ in 0..<30 {
            if let window = NSApp.orderedWindows.first(where: { $0.windowController?.document != nil && $0.isVisible }) {
                let payload = LineformAppNotification.OpenFilesPayload(windowNumber: window.windowNumber, urls: notes)
                LineformAppNotification.openFiles.post(object: payload)
                if payload.isHandled {
                    window.makeKeyAndOrderFront(nil)
                    return
                }
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        for url in notes { LineformShortcutSupport.openInLineform(url) }
    }

    /// Where picked-up notes are kept: `Application Support/Lineform/Shared Notes/`. Unlike the
    /// New Lineform Note staging folder (`LineformShortcutSupport.stagingFolder()`), nothing here
    /// is ever pruned.
    nonisolated static var keptNotesFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Lineform/Shared Notes", isDirectory: true)
    }

    nonisolated private static func pickUp() -> [URL] {
        guard let shared = SharedNoteLocations.sharedNotesFolder() else { return [] }
        SharedNoteMarkLedger(sharedNotesFolder: shared).drain { data, url in
            MacChangeMarks.records.noteWrite(data, to: url)
        }
        guard let kept = keptNotesFolder else { return [] }
        return pickUp(from: shared, into: kept) { data, url in
            MacChangeMarks.records.noteWrite(data, to: url)
        }
    }

    /// Moves the notes waiting in `shared` into `kept`, calling `didWrite` for each, and returns
    /// the moved notes' URLs. Blocking I/O: call it off the main thread.
    nonisolated static func pickUp(from shared: URL, into kept: URL, didWrite: (Data, URL) -> Void) -> [URL] {
        guard !SharedNotePickup.waitingNotes(in: shared).isEmpty else { return [] }
        return SharedNotePickup.moveAll(from: shared, into: kept).map { moved in
            didWrite(moved.data, moved.url)
            return moved.url
        }
    }
}
