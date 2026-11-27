import Foundation

/// Per-device "last seen" records (change-marks spec §2.4): for each file this device has opened,
/// when it was last seen and the fingerprint of the bytes seen then. A file with no record never
/// gets a dot, so the first launch after the update dots nothing.
///
/// Stored as one small JSON file in the app container beside History, never in iCloud, never in a
/// folder or a file. Keyed by path through `FileIdentity.key`, never by inode: an atomic replace
/// gives a file a new inode on every save and the record must survive it. Follows in-app renames
/// and moves (`moved(from:to:)`, called where History's `fileMoved` is) and presenter moves.
/// Pruned like History: untouched for 30 days, or the file is POSITIVELY gone (in the Trash, or its
/// folder is listable and the file absent). An unplugged drive is not evidence.
public final class LastSeenStore: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var lastSeen: Date
        public var fingerprint: SaveFingerprint
    }

    public static let retention: TimeInterval = 30 * 24 * 60 * 60

    private let fileURL: URL?
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let writeQueue = DispatchQueue(label: "com.lineform.last-seen-write", qos: .utility)
    private var writeScheduled = false

    /// `fileURL` nil keeps the records in memory only (tests).
    public init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = stored
        }
    }

    /// `<Application Support>/Lineform/LastSeen.json`, beside History.
    public static func defaultFileURL(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/Lineform/LastSeen.json")
    }

    public func entry(for url: URL) -> Entry? {
        let key = FileIdentity.key(for: url)
        return lock.withLock { entries[key] }
    }

    public func entry(forKey key: String) -> Entry? {
        lock.withLock { entries[key] }
    }

    /// The file at `url` was seen with these bytes' fingerprint (open, applied reload, own save,
    /// close).
    public func record(_ fingerprint: SaveFingerprint, for url: URL, at date: Date = Date()) {
        let key = FileIdentity.key(for: url)
        lock.withLock { entries[key] = Entry(lastSeen: date, fingerprint: fingerprint) }
        scheduleWrite()
    }

    /// An in-app rename or move, or a presenter move: the record follows the file.
    public func moved(from old: URL, to new: URL) {
        let oldKey = FileIdentity.key(for: old), newKey = FileIdentity.key(for: new)
        guard oldKey != newKey else { return }
        lock.withLock {
            if let entry = entries.removeValue(forKey: oldKey) { entries[newKey] = entry }
        }
        scheduleWrite()
    }

    /// A folder moved: every record under it follows.
    public func movedDirectory(from oldDirectory: URL, to newDirectory: URL) {
        let oldPrefix = FileIdentity.key(for: oldDirectory) + "/"
        let newPrefix = FileIdentity.key(for: newDirectory) + "/"
        guard oldPrefix != newPrefix else { return }
        lock.withLock {
            for (key, entry) in entries where key.hasPrefix(oldPrefix) {
                entries[key] = nil
                entries[newPrefix + key.dropFirst(oldPrefix.count)] = entry
            }
        }
        scheduleWrite()
    }

    /// Drop records untouched for 30 days and records whose file is positively gone. Run off the
    /// main thread (it stats folders).
    public func prune(now: Date = Date(), isConfirmedGone: (URL) -> Bool = LastSeenStore.confirmedGone) {
        let snapshot = lock.withLock { entries }
        let cutoff = now.addingTimeInterval(-Self.retention)
        var dropped: [String] = []
        for (key, entry) in snapshot {
            if entry.lastSeen < cutoff || isConfirmedGone(URL(fileURLWithPath: key)) { dropped.append(key) }
        }
        guard !dropped.isEmpty else { return }
        lock.withLock {
            for key in dropped where entries[key] == snapshot[key] { entries[key] = nil }
        }
        scheduleWrite()
    }

    /// Positive evidence only: the path is inside a Trash, or its folder lists and the file is
    /// absent (`FilePassageHistoryStore.confirmedMissing`).
    public static func confirmedGone(_ url: URL) -> Bool {
        if url.pathComponents.contains(".Trash") { return true }
        return FilePassageHistoryStore.confirmedMissing(url)
    }

    /// Tests: wait for pending writes.
    public func waitForWrites() {
        writeQueue.sync {}
    }

    private func scheduleWrite() {
        guard let fileURL else { return }
        let shouldSchedule = lock.withLock { () -> Bool in
            if writeScheduled { return false }
            writeScheduled = true
            return true
        }
        guard shouldSchedule else { return }
        writeQueue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.lock.withLock { () -> [String: Entry] in
                self.writeScheduled = false
                return self.entries
            }
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
