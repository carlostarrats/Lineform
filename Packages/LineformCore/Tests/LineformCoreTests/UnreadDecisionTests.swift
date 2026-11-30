import XCTest
@testable import LineformCore

/// The full dot table (change-marks spec §13).
final class UnreadDecisionTests: XCTestCase {
    private let seenHash = Data(repeating: 1, count: 12)
    private let ownHash = Data(repeating: 2, count: 12)
    private let foreignHash = Data(repeating: 3, count: 12)
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private var lastSeen: LastSeenStore.Entry {
        LastSeenStore.Entry(lastSeen: date, fingerprint: SaveFingerprint(hash: seenHash, size: 10, modificationDate: date))
    }

    private func decide(_ entry: LastSeenStore.Entry?, _ current: UnreadCurrentState, open: Bool = false,
                        editor: String? = nil) -> UnreadState {
        UnreadDecision.decide(
            lastSeen: entry, current: current, isOpen: open, otherEditorName: editor,
            isOwnHash: { $0 == self.ownHash },
            isOwnMetadata: { size, date in size == 20 && date == self.date.addingTimeInterval(60) }
        )
    }

    func testNeverOpenedHereGetsNoDot() {
        XCTAssertEqual(decide(nil, .downloaded(hash: foreignHash)), .read)
    }

    func testUnchangedGetsNoDot() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: seenHash)), .read)
    }

    func testChangedAndYoursGetsNoDot() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: ownHash)), .read)
    }

    func testChangedAndNeitherGetsADot() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: foreignHash)), .unread(editor: nil))
    }

    func testANamedOtherEditorGetsADotWithTheName() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: ownHash), editor: "Sam"), .unread(editor: "Sam"))
    }

    /// Claude Code on your own Mac: "last edited by" is empty, but the write is not a Lineform
    /// save, so its hash is foreign: dot.
    func testEmptyEditorWithAForeignHashGetsADot() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: foreignHash), editor: nil), .unread(editor: nil))
    }

    func testPlaceholderMatchingASaveOrSeenRecordGetsNoDot() {
        XCTAssertEqual(decide(lastSeen, .placeholder(size: 20, modificationDate: date.addingTimeInterval(60))), .read)
        XCTAssertEqual(decide(lastSeen, .placeholder(size: 10, modificationDate: date)), .read, "unchanged since seen")
    }

    func testPlaceholderMatchingNothingGetsADot() {
        XCTAssertEqual(decide(lastSeen, .placeholder(size: 21, modificationDate: date.addingTimeInterval(90))), .unread(editor: nil))
    }

    func testAFileOpenInATabGetsNoDot() {
        XCTAssertEqual(decide(lastSeen, .downloaded(hash: foreignHash), open: true, editor: "Sam"), .read)
    }

    /// The scanner end to end on real files: an agent's atomic replace after you last saw the file
    /// dots it; your own Lineform save does not.
    func testScannerOnRealFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("unread-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("plan.md")
        let records = ChangeMarkRecords(lastSeen: LastSeenStore(fileURL: nil),
                                        fingerprints: SaveFingerprintStore(sync: InMemoryKeyValueSync(), mirrorURL: nil))
        try Data("mine\n".utf8).write(to: url)
        records.noteSeen("mine\n", at: url)
        records.waitUntilIdle()
        XCTAssertEqual(records.unread.state(for: url, isOpen: false), .read)

        let temp = folder.appendingPathComponent(".plan.tmp")
        try Data("agent wrote this\n".utf8).write(to: temp)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(30)], ofItemAtPath: temp.path)
        XCTAssertEqual(Darwin.rename(temp.path, url.path), 0)
        XCTAssertEqual(records.unread.state(for: url, isOpen: false), .unread(editor: nil))
        XCTAssertEqual(records.unread.state(for: url, isOpen: true), .read)

        // Lineform saves over it: yours, no dot.
        let mine = Data("my new text\n".utf8)
        try mine.write(to: url, options: .atomic)
        records.noteWrite(mine, to: url)
        records.waitUntilIdle()
        XCTAssertEqual(records.unread.state(for: url, isOpen: false), .read)
    }
}
