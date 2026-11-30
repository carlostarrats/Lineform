import Foundation

/// Whether a file in Files gets the amber dot (change-marks spec §2.3, §2.5): it changed while you
/// weren't in it, and the change was neither yours nor already seen by you on another device.
public enum UnreadState: Equatable, Sendable {
    case read
    /// Dot. `editor` is the other person's name when the sync service names one ("Edited by Sam").
    case unread(editor: String?)

    public var isUnread: Bool { if case .unread = self { return true } else { return false } }
    public var editorName: String? { if case let .unread(editor) = self { return editor } else { return nil } }
}

/// The file as it is now, for the decision.
public enum UnreadCurrentState: Equatable, Sendable {
    /// The bytes are on this device: their hash decides.
    case downloaded(hash: Data)
    /// An iCloud placeholder: its size and modification date decide, never a download.
    case placeholder(size: Int64, modificationDate: Date?)
}

/// The pure dot decision. Combining the signals (spec §14 item 1): a named other editor forces a
/// dot; otherwise the fingerprints decide.
public enum UnreadDecision {
    public static func decide(
        lastSeen: LastSeenStore.Entry?,
        current: UnreadCurrentState,
        isOpen: Bool,
        otherEditorName: String?,
        isOwnHash: (Data) -> Bool,
        isOwnMetadata: (Int64, Date?) -> Bool
    ) -> UnreadState {
        // Open in a tab or window: orange covers it.
        if isOpen { return .read }
        // Never opened on this device: no dot (first launch dots nothing; an agent's new file too).
        guard let lastSeen else { return .read }
        // Unchanged since you last saw it.
        switch current {
        case let .downloaded(hash):
            if hash.prefix(SaveFingerprint.hashLength) == lastSeen.fingerprint.hash { return .read }
        case let .placeholder(size, date):
            if lastSeen.fingerprint.matchesMetadata(size: size, modificationDate: date) { return .read }
        }
        // Someone else, named by the sync service.
        if let name = otherEditorName, !name.isEmpty { return .unread(editor: name) }
        // Yours (saved by Lineform on any of your devices) or already seen on another device.
        switch current {
        case let .downloaded(hash):
            return isOwnHash(hash) ? .read : .unread(editor: nil)
        case let .placeholder(size, date):
            return isOwnMetadata(size, date) ? .read : .unread(editor: nil)
        }
    }
}

/// Works out the dot for files the Files view lists, OFF the main thread and only while Files is
/// on screen. The modification date and size are the cheap first check: a file is read and hashed
/// only when they moved, and results are cached by path, date and size, so a rescan hashes
/// nothing again. Both apps use it.
public final class UnreadScanner: @unchecked Sendable {
    private let lastSeen: LastSeenStore
    private let fingerprints: SaveFingerprintStore
    private let lock = NSLock()
    private struct CacheKey: Hashable { let path: String; let size: Int64; let time: Double? }
    private var hashCache: [CacheKey: Data] = [:]

    public init(lastSeen: LastSeenStore, fingerprints: SaveFingerprintStore) {
        self.lastSeen = lastSeen
        self.fingerprints = fingerprints
    }

    /// The dot for `url`. `isOpen` is whether a tab or window has it open. Blocking file I/O:
    /// never call on the main thread.
    public func state(for url: URL, isOpen: Bool) -> UnreadState {
        if isOpen { return .read }
        let key = FileIdentity.key(for: url)
        guard let entry = lastSeen.entry(forKey: key) else { return .read }
        let current: UnreadCurrentState
        if SharedItemEditor.isNotDownloaded(url) {
            guard let meta = SharedItemEditor.placeholderMetadata(url) else { return .read }
            current = .placeholder(size: meta.size, modificationDate: meta.date)
        } else {
            guard let stat = FileMetadata.stat(url) else { return .read }
            // Same size and date as last seen: unchanged without reading a byte.
            if entry.fingerprint.matchesMetadata(size: stat.size, modificationDate: stat.date) { return .read }
            guard let hash = hash(of: url, key: key, size: stat.size, date: stat.date) else { return .read }
            current = .downloaded(hash: hash)
        }
        return UnreadDecision.decide(
            lastSeen: entry, current: current, isOpen: false,
            otherEditorName: SharedItemEditor.otherEditorName(at: url),
            isOwnHash: fingerprints.containsHash,
            isOwnMetadata: fingerprints.containsMetadata
        )
    }

    private func hash(of url: URL, key: String, size: Int64, date: Date?) -> Data? {
        let cacheKey = CacheKey(path: key, size: size, time: date?.timeIntervalSince1970)
        if let cached = lock.withLock({ hashCache[cacheKey] }) { return cached }
        guard let data = CoordinatedFileAccess.read(url) else { return nil }
        let hash = SaveFingerprint.hash(of: data)
        lock.withLock {
            if hashCache.count > 4096 { hashCache.removeAll() }
            hashCache[cacheKey] = hash
        }
        return hash
    }
}
