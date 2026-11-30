import Foundation

/// The key-value storage the fingerprints sync through: the user's iCloud key-value store in
/// Release (`UbiquitousKeyValueSync`), an in-memory store in Debug and tests (Debug carries no
/// iCloud entitlement, CLAUDE.md). Behind a protocol so tests inject a fake.
public protocol KeyValueSyncing: AnyObject, Sendable {
    func data(forKey key: String) -> Data?
    /// nil removes the key. Returns false when the store refused the write (quota).
    @discardableResult func set(_ data: Data?, forKey key: String) -> Bool
    var allKeys: [String] { get }
    /// Called by the store when another device changed keys: the changed keys, and whether the
    /// change was a quota violation.
    var onExternalChange: (@Sendable (_ keys: [String], _ quotaViolation: Bool) -> Void)? { get set }
}

/// A process-local key-value store: Debug builds, tests, and the fallback when iCloud is off.
public final class InMemoryKeyValueSync: KeyValueSyncing, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    private var handler: (@Sendable ([String], Bool) -> Void)?
    /// Tests: the store refuses writes past this many total bytes (a quota violation).
    public var byteQuota: Int?

    public init() {}

    public func data(forKey key: String) -> Data? { lock.withLock { values[key] } }

    @discardableResult
    public func set(_ data: Data?, forKey key: String) -> Bool {
        lock.withLock {
            if let data, let byteQuota {
                let others = values.filter { $0.key != key }.reduce(0) { $0 + $1.key.utf8.count + $1.value.count }
                if others + key.utf8.count + data.count > byteQuota { return false }
            }
            values[key] = data
            return true
        }
    }

    public var allKeys: [String] { lock.withLock { Array(values.keys) } }

    public var onExternalChange: (@Sendable ([String], Bool) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    /// Tests: another device wrote `data` under `key` (last writer wins, as the real store does).
    public func simulateExternalWrite(_ data: Data?, forKey key: String) {
        lock.withLock { values[key] = data }
        onExternalChange?([key], false)
    }
}

/// The user's iCloud key-value store (`NSUbiquitousKeyValueStore`): private to their Apple
/// account, synced by Apple between their own devices, no Lineform server. Needs the
/// `com.apple.developer.ubiquity-kvstore-identifier` entitlement, which only Release carries.
public final class UbiquitousKeyValueSync: KeyValueSyncing, @unchecked Sendable {
    private let store = NSUbiquitousKeyValueStore.default
    private let lock = NSLock()
    private var handler: (@Sendable ([String], Bool) -> Void)?
    private var observer: NSObjectProtocol?

    public init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: nil
        ) { [weak self] note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            self?.onExternalChange?(keys, reason == NSUbiquitousKeyValueStoreQuotaViolationChange)
        }
        store.synchronize()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    public func data(forKey key: String) -> Data? { store.data(forKey: key) }

    @discardableResult
    public func set(_ data: Data?, forKey key: String) -> Bool {
        if let data { store.set(data, forKey: key) } else { store.removeObject(forKey: key) }
        return true
    }

    public var allKeys: [String] { Array(store.dictionaryRepresentation.keys) }

    public var onExternalChange: (@Sendable ([String], Bool) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }
}

/// The save and seen fingerprints (change-marks spec §2.5 A and A2): which file contents are the
/// writer's own, on any of their devices.
///
/// - Keys are one per day, `fp.v1.YYYY-MM-DD` (saves) and `seen.v1.YYYY-MM-DD` (seen), values
///   packed fixed-length records (`SaveFingerprint`: hash, size, date). No name, path, folder,
///   device or text ever goes in.
/// - Every record lands in a LOCAL MIRROR at once (same-device answers are instant; persisted in
///   the app container so Debug, with no iCloud, still recognises its own saves). The synced store
///   gets only the latest record per document, at `flush()` (after a quiet spell, and at close,
///   background and resign-active). The per-document key is local only.
/// - A server change for one of our days merges this device's mirror back in and writes the
///   union (the store keeps the last writer). Nothing is deleted except by age (30 days) or
///   budget (256 KB, oldest days first).
/// - A quota violation drops the oldest days and retries once; if it is still refused, only the
///   local mirror is kept. Never throws: the cost of a failure is a possible dot after the
///   writer's own edit, never a file change.
public final class SaveFingerprintStore: @unchecked Sendable {
    public enum Kind: String, Sendable { case save = "fp", seen = "seen" }

    /// Posted (on the main queue) when another device's records arrived: open Files views
    /// re-check their dots.
    public static let didChangeNotification = Notification.Name("LineformSaveFingerprintStoreDidChange")

    public static let retention: TimeInterval = 30 * 24 * 60 * 60
    public static let byteBudget = 256 * 1024
    static let keyVersion = "v1"

    private let sync: KeyValueSyncing
    private let mirrorURL: URL?
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    /// day key → records this device wrote (both kinds; the key names the kind).
    private var mirror: [String: Set<SaveFingerprint>] = [:]
    /// Local per-document token → the latest record not yet in the synced store.
    private var pending: [String: (kind: Kind, record: SaveFingerprint, day: String)] = [:]
    /// Membership caches, rebuilt when the synced store or the mirror changed.
    private var cachedHashes: Set<Data>?
    private var cachedRecords: [SaveFingerprint]?
    private var syncDisabled = false

    public init(sync: KeyValueSyncing, mirrorURL: URL?, now: @escaping @Sendable () -> Date = Date.init) {
        self.sync = sync
        self.mirrorURL = mirrorURL
        self.now = now
        if let mirrorURL, let data = try? Data(contentsOf: mirrorURL),
           let stored = try? JSONDecoder().decode([String: [Data]].self, from: data) {
            mirror = stored.mapValues { Set($0.flatMap(SaveFingerprint.unpack)) }
        }
        sync.onExternalChange = { [weak self] keys, quota in self?.handleExternalChange(keys: keys, quotaViolation: quota) }
    }

    /// The mirror file in the app container: `<Application Support>/Lineform/Fingerprints.json`.
    public static func defaultMirrorURL(home: URL) -> URL {
        home.appendingPathComponent("Library/Application Support/Lineform/Fingerprints.json")
    }

    // MARK: Recording

    /// Record a fingerprint. `document` is a local token (a path key) used only to keep the
    /// latest record per document for the next flush; it never leaves this device.
    public func record(_ fingerprint: SaveFingerprint, kind: Kind, document: String) {
        lock.withLock {
            let day = Self.dayKey(kind, now())
            var records = mirror[day] ?? []
            if records.insert(fingerprint).inserted {
                mirror[day] = records
                invalidateCaches()
            }
            pending[document + "|" + kind.rawValue] = (kind, fingerprint, day)
        }
        persistMirror()
    }

    /// Push the latest pending record per document to the synced store. Duplicates are skipped.
    public func flush() {
        let batch: [(kind: Kind, record: SaveFingerprint, day: String)] = lock.withLock {
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        guard !batch.isEmpty else { return }
        lock.withLock {
            guard !syncDisabled else { return }
            prune(now: now())
            for (day, records) in Dictionary(grouping: batch, by: \.day) {
                let existing = SaveFingerprint.unpack(sync.data(forKey: day) ?? Data())
                var known = Set(existing)
                var merged = existing
                for record in records.map(\.record) where known.insert(record).inserted {
                    merged.append(record)
                }
                if merged.count != existing.count { writeDay(day, merged) }
            }
            invalidateCaches()
        }
    }

    // MARK: Questions

    /// Whether `hash` is one of the writer's saves or seen contents, on any device.
    public func containsHash(_ hash: Data) -> Bool {
        lock.withLock { hashes().contains(hash.prefix(SaveFingerprint.hashLength)) }
    }

    /// Whether a not-downloaded file with this size and date matches a save or seen record.
    public func containsMetadata(size: Int64, modificationDate: Date?) -> Bool {
        lock.withLock { records().contains { $0.matchesMetadata(size: size, modificationDate: modificationDate) } }
    }

    /// The keys this store owns in the synced store (tests: no key may name a file).
    public var syncedKeys: [String] {
        sync.allKeys.filter(Self.isOwnKey)
    }

    // MARK: Server changes and pruning

    func handleExternalChange(keys: [String], quotaViolation: Bool) {
        lock.withLock {
            if quotaViolation {
                recoverFromQuota()
            } else {
                // Another device may have overwritten a day this device also wrote: merge ours back.
                for key in keys where Self.isOwnKey(key) {
                    guard let ours = mirror[key], !ours.isEmpty else { continue }
                    let theirs = SaveFingerprint.unpack(sync.data(forKey: key) ?? Data())
                    let missing = ours.subtracting(theirs)
                    if !missing.isEmpty, !syncDisabled { writeDay(key, theirs + missing.sorted { $0.hash.lexicographicallyPrecedes($1.hash) }) }
                }
            }
            invalidateCaches()
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.didChangeNotification, object: self) }
    }

    /// Drop days past the 30-day window from the synced store and the mirror, then the oldest
    /// synced days until the feature is under its byte budget. Caller holds the lock.
    private func prune(now: Date) {
        let cutoff = Self.dayString(now.addingTimeInterval(-Self.retention))
        for key in sync.allKeys where Self.isOwnKey(key) {
            if let day = Self.day(of: key), day < cutoff { sync.set(nil, forKey: key) }
        }
        for key in mirror.keys {
            if let day = Self.day(of: key), day < cutoff { mirror[key] = nil }
        }
        trimToBudget(Self.byteBudget)
    }

    private func trimToBudget(_ budget: Int) {
        var keys = sync.allKeys.filter(Self.isOwnKey).sorted { (Self.day(of: $0) ?? "") < (Self.day(of: $1) ?? "") }
        func total() -> Int { keys.reduce(0) { $0 + $1.utf8.count + (sync.data(forKey: $1)?.count ?? 0) } }
        var size = total()
        while size > budget, let oldest = keys.first {
            size -= oldest.utf8.count + (sync.data(forKey: oldest)?.count ?? 0)
            sync.set(nil, forKey: oldest)
            keys.removeFirst()
        }
    }

    private func recoverFromQuota() {
        trimToBudget(Self.byteBudget / 2)
    }

    /// Write one day; on refusal drop the oldest days and retry once, then fall back to the
    /// mirror alone. Caller holds the lock.
    private func writeDay(_ day: String, _ records: [SaveFingerprint]) {
        let data = SaveFingerprint.pack(records)
        if sync.set(data, forKey: day) { return }
        recoverFromQuota()
        if !sync.set(data, forKey: day) { syncDisabled = true }
    }

    private func hashes() -> Set<Data> {
        if let cachedHashes { return cachedHashes }
        let built = Set(records().map(\.hash))
        cachedHashes = built
        return built
    }

    private func records() -> [SaveFingerprint] {
        if let cachedRecords { return cachedRecords }
        var all = mirror.values.flatMap { $0 }
        for key in sync.allKeys where Self.isOwnKey(key) {
            all.append(contentsOf: SaveFingerprint.unpack(sync.data(forKey: key) ?? Data()))
        }
        cachedRecords = all
        return all
    }

    private func invalidateCaches() {
        cachedHashes = nil
        cachedRecords = nil
    }

    private func persistMirror() {
        guard let mirrorURL else { return }
        let snapshot: [String: [Data]] = lock.withLock {
            mirror.mapValues { [SaveFingerprint.pack(Array($0))] }
        }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: mirrorURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: mirrorURL, options: .atomic)
    }

    // MARK: Keys

    static func dayKey(_ kind: Kind, _ date: Date) -> String {
        "\(kind.rawValue).\(keyVersion).\(dayString(date))"
    }

    static func isOwnKey(_ key: String) -> Bool { day(of: key) != nil }

    /// The `YYYY-MM-DD` of one of our keys, or nil for any other key.
    static func day(of key: String) -> String? {
        for kind in [Kind.save, .seen] {
            let prefix = "\(kind.rawValue).\(keyVersion)."
            if key.hasPrefix(prefix) {
                let day = String(key.dropFirst(prefix.count))
                return day.count == 10 ? day : nil
            }
        }
        return nil
    }

    static func dayString(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
