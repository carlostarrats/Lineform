import AppKit
import CoreSpotlight
import LineformCore
import os

/// Keeps Spotlight's list of Lineform notes current on the Mac, by the iPhone's rules
/// (`PhoneSpotlightIndex`): each note's TITLE and LOCATION as a `LineformNoteEntity`, never its
/// text, in the local index only. A tap runs Open Lineform Note.
///
/// Refreshed (debounced) when the app becomes active, when the Workspace Folders change, when an
/// open document gets or changes its file, and after Add to Lineform Note. Nothing scans at
/// launch: the first refresh comes `debounce` after the app is first active, so a launch for a
/// background action (never active) scans nothing. The first refresh in a process replaces
/// everything Lineform indexed; later ones send only the change. macOS 15 and later (the entity
/// index's minimum); inert before that and under XCTest — guarded at the install call site too.
@MainActor
final class MacSpotlightIndex {
    static let shared = MacSpotlightIndex(isEnabled: !AnnouncementStore.isRunningUnderTests)

    struct Change: Equatable {
        /// Drop everything indexed before (the first refresh in a process).
        var replacesAll: Bool
        var removedIDs: [String]
        var indexed: [LineformNoteEntity]

        var isEmpty: Bool { !replacesAll && removedIDs.isEmpty && indexed.isEmpty }
    }

    static let debounce: TimeInterval = 2

    private let isEnabled: Bool
    /// What Spotlight has from this process, by id; nil before the first refresh.
    private var indexed: [String: LineformNoteEntity]?
    private var refreshTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private let log = Logger(subsystem: "com.lineform.app", category: "spotlight")

    init(isEnabled: Bool) {
        if #available(macOS 15.0, *) {
            self.isEnabled = isEnabled
        } else {
            self.isEnabled = false
        }
    }

    /// What to send Spotlight to go from `old` (nil: unknown, replace all) to `notes`.
    nonisolated static func change(from old: [String: LineformNoteEntity]?, to notes: [LineformNoteEntity]) -> Change {
        guard let old else { return Change(replacesAll: true, removedIDs: [], indexed: notes) }
        let new = Set(notes.map(\.id))
        let removed = old.keys.filter { !new.contains($0) }.sorted()
        let changed = notes.filter { old[$0.id] != $0 }
        return Change(replacesAll: false, removedIDs: removed, indexed: changed)
    }

    /// Starts listening for the moments that refresh the index. Called once from
    /// `applicationDidFinishLaunching`, never under XCTest.
    func install() {
        guard isEnabled, observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, LineformAppNotification.workspaceFoldersChanged.name] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MacSpotlightIndex.shared.scheduleRefresh() }
            })
        }
    }

    /// Refreshes `debounce` after the last call.
    func scheduleRefresh() {
        guard isEnabled else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.debounce))
            guard !Task.isCancelled else { return }
            await self?.refresh()
        }
    }

    private func refresh() async {
        guard #available(macOS 15.0, *) else { return }
        let notes = await Task.detached {
            let access = MacNoteLibrary.open()
            defer { access.close() }
            return access.library.notes().map(\.entity)
        }.value
        let change = Self.change(from: indexed, to: notes)
        guard !change.isEmpty else { return }
        do {
            try await Self.send(change)
            indexed = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        } catch {
            log.error("Spotlight could not be updated: \(error.localizedDescription, privacy: .public)")
        }
    }

    @available(macOS 15.0, *)
    nonisolated private static func send(_ change: Change) async throws {
        let index = CSSearchableIndex.default()
        if change.replacesAll {
            try await index.deleteAppEntities(ofType: LineformNoteEntity.self)
        } else if !change.removedIDs.isEmpty {
            try await index.deleteAppEntities(identifiedBy: change.removedIDs, ofType: LineformNoteEntity.self)
        }
        if !change.indexed.isEmpty {
            try await index.indexAppEntities(change.indexed)
        }
    }
}
