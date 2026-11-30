import XCTest
@testable import LineformCore

/// The per-device record is keyed by path, so it survives an atomic replace, follows a rename,
/// and is pruned only on positive evidence (change-marks spec §2.4, §13).
final class LastSeenStoreTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("seen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func fingerprint(_ text: String, _ url: URL) -> SaveFingerprint {
        SaveFingerprint.of(Data(text.utf8), at: url)
    }

    func testSurvivesAnAtomicReplace() throws {
        let url = folder.appendingPathComponent("plan.md")
        try Data("one".utf8).write(to: url)
        let store = LastSeenStore(fileURL: nil)
        store.record(fingerprint("one", url), for: url)
        let temp = folder.appendingPathComponent(".plan.tmp")
        try Data("two".utf8).write(to: temp)
        XCTAssertEqual(Darwin.rename(temp.path, url.path), 0)
        XCTAssertEqual(store.entry(for: url)?.fingerprint.hash, SaveFingerprint.hash(of: Data("one".utf8)))
    }

    func testFollowsARename() throws {
        let old = folder.appendingPathComponent("old.md")
        let new = folder.appendingPathComponent("new.md")
        try Data("x".utf8).write(to: old)
        let store = LastSeenStore(fileURL: nil)
        store.record(fingerprint("x", old), for: old)
        try FileManager.default.moveItem(at: old, to: new)
        store.moved(from: old, to: new)
        XCTAssertNil(store.entry(for: old))
        XCTAssertNotNil(store.entry(for: new))
    }

    func testPrunedOnlyOnPositiveEvidence() throws {
        let present = folder.appendingPathComponent("present.md")
        let gone = folder.appendingPathComponent("gone.md")
        let unplugged = URL(fileURLWithPath: "/Volumes/NoSuchDrive-\(UUID().uuidString)/notes.md")
        try Data("p".utf8).write(to: present)
        try Data("g".utf8).write(to: gone)
        let store = LastSeenStore(fileURL: nil)
        store.record(fingerprint("p", present), for: present)
        store.record(fingerprint("g", gone), for: gone)
        store.record(SaveFingerprint(hash: Data(count: 12), size: 1, modificationDate: nil), for: unplugged)
        try FileManager.default.removeItem(at: gone)

        store.prune()
        XCTAssertNotNil(store.entry(for: present))
        XCTAssertNil(store.entry(for: gone), "folder listable and file absent: gone")
        XCTAssertNotNil(store.entry(for: unplugged), "an unreadable folder is not evidence")

        store.prune(now: Date().addingTimeInterval(31 * 24 * 60 * 60))
        XCTAssertNil(store.entry(for: present), "untouched for 30 days")
    }

    func testPersistsAcrossLaunches() throws {
        let file = folder.appendingPathComponent("LastSeen.json")
        let url = folder.appendingPathComponent("doc.md")
        try Data("d".utf8).write(to: url)
        let store = LastSeenStore(fileURL: file)
        store.record(fingerprint("d", url), for: url)
        store.waitForWrites()
        XCTAssertNotNil(LastSeenStore(fileURL: file).entry(for: url))
    }
}
