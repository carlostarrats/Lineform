import XCTest
@testable import LineformCore

/// The synced store holds only fixed-length hash records under day keys: no path, no name, no
/// text (change-marks spec §2.5, §13).
final class SaveFingerprintStoreTests: XCTestCase {
    private final class Clock: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private func fingerprint(_ byte: UInt8, size: Int64 = 10) -> SaveFingerprint {
        SaveFingerprint(hash: Data(repeating: byte, count: 12), size: size, modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(byte)))
    }

    func testOnlyHashRecordsUnderDayKeysReachTheSyncedStore() throws {
        let sync = InMemoryKeyValueSync()
        let clock = Clock()
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil, now: { clock.now })
        let path = "/Users/someone/Secret Plans/plan.md"
        store.record(fingerprint(1), kind: .save, document: path)
        store.record(fingerprint(2), kind: .seen, document: path)
        store.flush()

        let keys = sync.allKeys.sorted()
        XCTAssertEqual(keys, ["fp.v1.2027-01-15", "seen.v1.2027-01-15"])
        for key in keys {
            XCTAssertFalse(key.contains("plan"))
            let value = try XCTUnwrap(sync.data(forKey: key))
            XCTAssertEqual(value.count % SaveFingerprint.packedLength, 0)
            XCTAssertNil(String(data: value, encoding: .utf8).flatMap { $0.contains("plan") ? $0 : nil })
        }
        XCTAssertTrue(store.containsHash(fingerprint(1).hash))
        XCTAssertTrue(store.containsHash(fingerprint(2).hash), "opening a file adds a seen record")
    }

    func testOnlyTheLatestRecordPerDocumentIsSynced() {
        let sync = InMemoryKeyValueSync()
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil)
        for byte: UInt8 in 1 ... 5 { store.record(fingerprint(byte), kind: .save, document: "doc") }
        store.flush()
        let synced = sync.allKeys.flatMap { SaveFingerprint.unpack(sync.data(forKey: $0) ?? Data()) }
        XCTAssertEqual(synced, [fingerprint(5)])
        // Every save is still known on this device at once.
        XCTAssertTrue(store.containsHash(fingerprint(3).hash))
    }

    func testThirtyDayPruning() {
        let sync = InMemoryKeyValueSync()
        let clock = Clock()
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil, now: { clock.now })
        store.record(fingerprint(1), kind: .save, document: "a")
        store.flush()
        clock.now = clock.now.addingTimeInterval(31 * 24 * 60 * 60)
        store.record(fingerprint(2), kind: .save, document: "b")
        store.flush()
        XCTAssertFalse(store.containsHash(fingerprint(1).hash))
        XCTAssertTrue(store.containsHash(fingerprint(2).hash))
        XCTAssertEqual(sync.allKeys.count, 1)
    }

    func testBudgetPruningDropsTheOldestDayFirst() {
        let sync = InMemoryKeyValueSync()
        let clock = Clock()
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil, now: { clock.now })
        // Fill past the budget across days.
        let perDay = (SaveFingerprintStore.byteBudget / SaveFingerprint.packedLength) / 3 + 10
        var firstDayKey: String?
        for day in 0 ..< 4 {
            for index in 0 ..< perDay {
                var bytes = withUnsafeBytes(of: UInt32(day * 100_000 + index)) { Data($0) }
                bytes.append(Data(repeating: 7, count: 8))
                store.record(SaveFingerprint(hash: bytes, size: 1, modificationDate: nil), kind: .save, document: "d\(index)")
            }
            store.flush()
            if day == 0 { firstDayKey = sync.allKeys.first }
            clock.now = clock.now.addingTimeInterval(24 * 60 * 60)
        }
        store.record(fingerprint(9), kind: .save, document: "last")
        store.flush()
        let total = sync.allKeys.reduce(0) { $0 + $1.utf8.count + (sync.data(forKey: $1)?.count ?? 0) }
        XCTAssertLessThanOrEqual(total, SaveFingerprintStore.byteBudget)
        XCTAssertFalse(sync.allKeys.contains(firstDayKey ?? ""), "the oldest day went first")
    }

    func testAQuotaViolationDegradesWithoutThrowing() {
        let sync = InMemoryKeyValueSync()
        sync.byteQuota = 10
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil)
        store.record(fingerprint(1), kind: .save, document: "a")
        store.flush()
        XCTAssertTrue(sync.allKeys.isEmpty)
        XCTAssertTrue(store.containsHash(fingerprint(1).hash), "the local mirror still answers")
        sync.simulateExternalWrite(nil, forKey: "fp.v1.2000-01-01")  // no crash on a later change
    }

    /// Two devices write the same day: the store keeps the last writer, so a server change that
    /// dropped this device's hashes gets them merged back, and the other device's stay.
    func testServerChangeMergesOurRecordsBackAndKeepsTheirs() throws {
        let sync = InMemoryKeyValueSync()
        let store = SaveFingerprintStore(sync: sync, mirrorURL: nil)
        store.record(fingerprint(1), kind: .save, document: "a")
        store.flush()
        let key = try XCTUnwrap(sync.allKeys.first)
        // The other device's write replaced the day with only its own record.
        sync.simulateExternalWrite(SaveFingerprint.pack([fingerprint(2)]), forKey: key)
        let merged = Set(SaveFingerprint.unpack(sync.data(forKey: key) ?? Data()))
        XCTAssertEqual(merged, [fingerprint(1), fingerprint(2)])
        XCTAssertTrue(store.containsHash(fingerprint(2).hash), "another device's save counts as yours")
    }

    func testPlaceholderMetadataMatches() {
        let store = SaveFingerprintStore(sync: InMemoryKeyValueSync(), mirrorURL: nil)
        let record = fingerprint(3, size: 99)
        store.record(record, kind: .save, document: "a")
        XCTAssertTrue(store.containsMetadata(size: 99, modificationDate: record.modificationDate))
        XCTAssertFalse(store.containsMetadata(size: 98, modificationDate: record.modificationDate))
    }

    func testTheMirrorSurvivesRelaunch() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mirror-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        SaveFingerprintStore(sync: InMemoryKeyValueSync(), mirrorURL: url).record(fingerprint(4), kind: .save, document: "a")
        let relaunched = SaveFingerprintStore(sync: InMemoryKeyValueSync(), mirrorURL: url)
        XCTAssertTrue(relaunched.containsHash(fingerprint(4).hash))
    }
}
