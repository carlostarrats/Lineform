import Foundation

/// The three stores behind "your own edits are never marked" and the amber dot, as one object each
/// app makes LAZILY (never at launch): the per-device last-seen records, the synced save/seen
/// fingerprints and the dot scanner.
///
/// Every Lineform write into a document calls `noteWrite` with the exact bytes it wrote; opening a
/// file, an applied reload and closing call `noteSeen` with the text then on screen (the codec is
/// one-to-one, so its UTF-8 is the bytes on disk). The hashing and the stat run on a utility queue,
/// never on the main thread.
public final class ChangeMarkRecords: @unchecked Sendable {
    public let lastSeen: LastSeenStore
    public let fingerprints: SaveFingerprintStore
    public let unread: UnreadScanner
    private let queue = DispatchQueue(label: "com.lineform.change-mark-records", qos: .utility)
    private let flushLock = NSLock()
    private var flushWork: DispatchWorkItem?
    /// The quiet spell after the last record before the latest ones go to the synced store.
    public static let flushDelay: TimeInterval = 20

    public init(lastSeen: LastSeenStore, fingerprints: SaveFingerprintStore) {
        self.lastSeen = lastSeen
        self.fingerprints = fingerprints
        self.unread = UnreadScanner(lastSeen: lastSeen, fingerprints: fingerprints)
    }

    /// The app's records under `home`'s Application Support. `syncsWithICloud` is true only in
    /// Release builds (which carry the key-value store entitlement) and never under XCTest; Debug
    /// and tests use an in-memory store, with the local mirror so same-device edits still count.
    public static func live(home: URL, syncsWithICloud: Bool) -> ChangeMarkRecords {
        let sync: KeyValueSyncing = syncsWithICloud ? UbiquitousKeyValueSync() : InMemoryKeyValueSync()
        return ChangeMarkRecords(
            lastSeen: LastSeenStore(fileURL: LastSeenStore.defaultFileURL(home: home)),
            fingerprints: SaveFingerprintStore(sync: sync, mirrorURL: SaveFingerprintStore.defaultMirrorURL(home: home))
        )
    }

    /// Lineform just wrote `data` into `url` (a save, Save As, Convert, a Read checkbox or
    /// Reconnect edit, an App Intent, Scan): the bytes are the writer's own, and seen.
    public func noteWrite(_ data: Data, to url: URL) {
        queue.async { [self] in
            let fingerprint = SaveFingerprint.of(data, at: url)
            fingerprints.record(fingerprint, kind: .save, document: FileIdentity.key(for: url))
            lastSeen.record(fingerprint, for: url)
            scheduleFlush()
        }
    }

    /// The writer saw `text` as the content of `url` (open, applied reload, close).
    public func noteSeen(_ text: String, at url: URL) {
        queue.async { [self] in
            let fingerprint = SaveFingerprint.of(MarkdownFileCodec.encode(text), at: url)
            fingerprints.record(fingerprint, kind: .seen, document: FileIdentity.key(for: url))
            lastSeen.record(fingerprint, for: url)
            scheduleFlush()
        }
    }

    /// Push the latest records to the synced store now (close, background, resign-active).
    public func flushNow() {
        flushLock.withLock { flushWork?.cancel(); flushWork = nil }
        queue.async { [fingerprints] in fingerprints.flush() }
    }

    /// Tests: wait until every queued record has been taken.
    public func waitUntilIdle() {
        queue.sync {}
        lastSeen.waitForWrites()
    }

    private func scheduleFlush() {
        let work = DispatchWorkItem { [fingerprints] in fingerprints.flush() }
        flushLock.withLock {
            flushWork?.cancel()
            flushWork = work
        }
        queue.asyncAfter(deadline: .now() + Self.flushDelay, execute: work)
    }
}
