import XCTest
@testable import LineformCore

/// The Share extensions' writer and the apps' pickup: shared text reaches disk exactly as
/// received, in the right folder, and never over another file.
final class SharedNoteWriterTests: XCTestCase {
    private var root: URL!
    private var iCloud: URL!
    private var shared: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedNoteWriterTests-\(UUID().uuidString)", isDirectory: true)
        iCloud = root.appendingPathComponent("iCloud/Documents", isDirectory: true)
        shared = root.appendingPathComponent("Group/Shared Notes", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func writer(iCloudAvailable: Bool = false,
                        write: @escaping SharedNoteWriter.ExclusiveWrite = SharedNoteWriter.writeExclusively) -> SharedNoteWriter {
        let iCloud = self.iCloud!, shared = self.shared!
        return SharedNoteWriter(iCloudFolder: { iCloudAvailable ? iCloud : nil },
                                sharedNotesFolder: { shared }, write: write)
    }

    // MARK: Naming and folder

    func testNoteIsNamedFromItsFirstLine() throws {
        let saved = try writer().save("# Grocery list\n- eggs\n")
        XCTAssertEqual(saved.url.lastPathComponent, "Grocery list.md")
        XCTAssertEqual(try Data(contentsOf: saved.url), Data("# Grocery list\n- eggs\n".utf8))
    }

    func testICloudFolderIsUsedWhenAvailable() throws {
        let saved = try writer(iCloudAvailable: true).save("Hello")
        XCTAssertEqual(saved.destination, .iCloud)
        XCTAssertEqual(saved.url.deletingLastPathComponent().standardizedFileURL, iCloud.standardizedFileURL)
    }

    func testSharedNotesFolderIsUsedWithoutICloud() throws {
        let saved = try writer().save("Hello")
        XCTAssertEqual(saved.destination, .sharedNotes)
        XCTAssertEqual(saved.url.deletingLastPathComponent().standardizedFileURL, shared.standardizedFileURL)
    }

    func testNoFolderAtAllIsAnError() {
        let writer = SharedNoteWriter(iCloudFolder: { nil }, sharedNotesFolder: { nil })
        XCTAssertThrowsError(try writer.save("Hello")) { XCTAssertEqual($0 as? SharedNoteError, .noFolder) }
    }

    // MARK: Never overwrite

    func testExistingFileIsNeverOverwritten() throws {
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let existing = shared.appendingPathComponent("Notes.md")
        try Data("the writer's older note".utf8).write(to: existing)

        let saved = try writer().save("Notes\nnew text")
        XCTAssertEqual(saved.url.lastPathComponent, "Notes 2.md")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "the writer's older note")
        XCTAssertEqual(try String(contentsOf: saved.url, encoding: .utf8), "Notes\nnew text")
    }

    func testICloudPlaceholderCountsAsTaken() throws {
        try FileManager.default.createDirectory(at: iCloud, withIntermediateDirectories: true)
        try Data().write(to: iCloud.appendingPathComponent(".Notes.md.icloud"))
        let saved = try writer(iCloudAvailable: true).save("Notes")
        XCTAssertEqual(saved.url.lastPathComponent, "Notes 2.md")
    }

    func testNameTakenAtTheLastMomentIsRetriedWithoutOverwriting() throws {
        let rival = Data("another app's file".utf8)
        let raced = Locked(false)
        let racingWrite: SharedNoteWriter.ExclusiveWrite = { data, url in
            if !raced.value {
                raced.value = true
                // Another writer takes the name between the listing and our write.
                try rival.write(to: url)
            }
            try data.write(to: url, options: .withoutOverwriting)
        }
        let saved = try writer(write: racingWrite).save("Plan\nours")
        XCTAssertEqual(saved.url.lastPathComponent, "Plan 2.md")
        XCTAssertEqual(try Data(contentsOf: shared.appendingPathComponent("Plan.md")), rival)
        XCTAssertEqual(try String(contentsOf: saved.url, encoding: .utf8), "Plan\nours")
    }

    // MARK: Exact bytes

    func testBOMAndCRLFAreKeptAsReceived() throws {
        let text = "\u{FEFF}Title\r\nline one\r\nline two\r\n"
        let saved = try writer().save(text)
        let bytes = try Data(contentsOf: saved.url)
        XCTAssertEqual(bytes, Data(text.utf8))
        XCTAssertEqual(Array(bytes.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(saved.data, bytes)
    }

    func testSharedFileBytesRoundTripExactly() throws {
        let original = Data("\u{FEFF}# Draft\r\n\r\nCafé — 日本語\r\n".utf8)
        let saved = try writer().save(try SharedNoteWriter.text(ofFileData: original))
        XCTAssertEqual(try Data(contentsOf: saved.url), original)
    }

    func testFileThatIsNotTextIsRefused() {
        XCTAssertThrowsError(try SharedNoteWriter.text(ofFileData: Data([0xFF, 0xD8, 0xFF, 0x00, 0xC3]))) {
            XCTAssertEqual($0 as? SharedNoteError, .unreadableFile)
        }
    }

    func testEmptyTextIsRefusedAndWritesNothing() {
        XCTAssertThrowsError(try writer().save(" \n\t\r\n")) { XCTAssertEqual($0 as? SharedNoteError, .emptyText) }
        XCTAssertTrue((try? FileManager.default.contentsOfDirectory(atPath: shared.path))?.isEmpty ?? true)
    }

    func testLinkNoteHoldsTitleAndLink() throws {
        let link = URL(string: "https://example.com/a/b?c=1")!
        XCTAssertEqual(SharedNoteWriter.noteText(forLink: link, title: "A Page"), "# A Page\n\nhttps://example.com/a/b?c=1\n")
        XCTAssertEqual(SharedNoteWriter.noteText(forLink: link, title: nil), "https://example.com/a/b?c=1\n")
        let saved = try writer().save(SharedNoteWriter.noteText(forLink: link, title: "A Page"))
        XCTAssertEqual(saved.url.lastPathComponent, "A Page.md")
    }

    // MARK: Pickup

    func testPickupMovesNotesWithoutOverwritingAndDeletesSourceAfterWrite() throws {
        let device = root.appendingPathComponent("On My iPhone", isDirectory: true)
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: device.appendingPathComponent("Notes.md"))
        let first = try writer().save("Notes\r\nshared")

        let moved = SharedNotePickup.moveAll(from: shared, into: device)
        XCTAssertEqual(moved.map(\.url.lastPathComponent), ["Notes 2.md"])
        XCTAssertEqual(try Data(contentsOf: moved[0].url), Data("Notes\r\nshared".utf8))
        XCTAssertEqual(try String(contentsOf: device.appendingPathComponent("Notes.md"), encoding: .utf8), "kept")
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
    }

    /// A note that waited as "Notes 2" (its name was taken in the app group) is named from its
    /// text again where it lands, never "Notes 2 2" (found by hand, 2026-12-01).
    func testPickupNamesTheNoteFromItsTextNotItsWaitingName() throws {
        let device = root.appendingPathComponent("On My iPhone", isDirectory: true)
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: device.appendingPathComponent("Notes 2.md"))
        _ = try writer().save("Notes\none")
        _ = try writer().save("Notes\ntwo")

        let moved = SharedNotePickup.moveAll(from: shared, into: device)
        XCTAssertEqual(Set(moved.map(\.url.lastPathComponent)), ["Notes.md", "Notes 3.md"])
        XCTAssertEqual(try String(contentsOf: device.appendingPathComponent("Notes 2.md"), encoding: .utf8), "kept")
    }

    func testPickupKeepsTheSourceWhenTheWriteFails() throws {
        let device = root.appendingPathComponent("On My iPhone", isDirectory: true)
        let note = try writer().save("Important")
        let failing: SharedNoteWriter.ExclusiveWrite = { _, _ in throw CocoaError(.fileWriteNoPermission) }

        XCTAssertTrue(SharedNotePickup.moveAll(from: shared, into: device, write: failing).isEmpty)
        XCTAssertEqual(try String(contentsOf: note.url, encoding: .utf8), "Important")
    }

    // MARK: Change-mark ledger

    func testLedgerReportsOnlyNotesStillHoldingTheBytesWritten() throws {
        let unchanged = try writer(iCloudAvailable: true).save("Unchanged")
        let edited = try writer(iCloudAvailable: true).save("Edited")
        let ledger = SharedNoteMarkLedger(sharedNotesFolder: shared)
        ledger.record(unchanged.data, at: unchanged.url)
        ledger.record(edited.data, at: edited.url)
        try Data("Edited on another device".utf8).write(to: edited.url)

        var reported: [(Data, URL)] = []
        ledger.drain { reported.append(($0, $1)) }
        XCTAssertEqual(reported.map(\.1.standardizedFileURL), [unchanged.url.standardizedFileURL])
        XCTAssertEqual(reported.first?.0, unchanged.data)

        var again = 0
        ledger.drain { _, _ in again += 1 }
        XCTAssertEqual(again, 0, "a settled entry is not reported twice")
        XCTAssertTrue(SharedNotePickup.waitingNotes(in: shared).isEmpty, "the ledger is never picked up as a note")
    }
}

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
