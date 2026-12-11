import XCTest
import LineformCore
@testable import Lineform

/// A shared note, once the Share extension said "Saved to Lineform", is the writer's: the Mac
/// pickup keeps it in a folder nothing prunes, and the New Lineform Note staging folder moves old
/// notes to the Trash instead of deleting them (2026-12-11 audit: shared notes were moved into the
/// staging folder and permanently deleted a week later). Temp folders only.
final class MacSharedNoteKeepingTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacSharedNoteKeepingTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testPickedUpNotesGoToTheKeptFolderNotTheStagingFolder() throws {
        let kept = try XCTUnwrap(MacSharedNotePickup.keptNotesFolder)
        let staging = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lineform/ShortcutNotes", isDirectory: true)
        let keptPath = kept.standardizedFileURL.path
        let stagingPath = staging.standardizedFileURL.path
        XCTAssertNotEqual(keptPath, stagingPath)
        XCTAssertFalse(keptPath.hasPrefix(stagingPath + "/"))
        XCTAssertFalse(stagingPath.hasPrefix(keptPath + "/"))
    }

    func testPickUpMovesEachWaitingNoteAndRecordsItsBytes() throws {
        let shared = try folder("Shared Notes")
        let kept = root.appendingPathComponent("Kept", isDirectory: true)
        let bytes = Data("# Groceries\r\nMilk\r\n".utf8)
        try bytes.write(to: shared.appendingPathComponent("Groceries.md"))

        var recorded: [(Data, URL)] = []
        let urls = MacSharedNotePickup.pickUp(from: shared, into: kept) { recorded.append(($0, $1)) }

        XCTAssertEqual(urls.map(\.lastPathComponent), ["Groceries.md"])
        XCTAssertEqual(try Data(contentsOf: kept.appendingPathComponent("Groceries.md")), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: shared.appendingPathComponent("Groceries.md").path))
        XCTAssertEqual(recorded.map(\.0), [bytes])
        XCTAssertEqual(recorded.map(\.1), urls)
    }

    func testNothingWaitingMakesNoFolder() throws {
        let shared = try folder("Shared Notes")
        let kept = root.appendingPathComponent("Kept", isDirectory: true)
        XCTAssertEqual(MacSharedNotePickup.pickUp(from: shared, into: kept) { _, _ in XCTFail() }, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: kept.path))
    }

    func testPruneTrashesOnlyOldNotesAndNeverDeletes() throws {
        let staging = try folder("ShortcutNotes")
        let now = Date()
        let old = staging.appendingPathComponent("Old.md")
        let fresh = staging.appendingPathComponent("Fresh.md")
        try Data("old".utf8).write(to: old)
        try Data("fresh".utf8).write(to: fresh)
        let longAgo = now.addingTimeInterval(-10 * 24 * 60 * 60)
        var values = URLResourceValues()
        values.contentModificationDate = longAgo
        values.contentAccessDate = longAgo
        var oldURL = old
        try oldURL.setResourceValues(values)

        var trashed: [String] = []
        LineformShortcutSupport.pruneOldNotes(in: staging, now: now) { trashed.append($0.lastPathComponent) }
        XCTAssertEqual(trashed, ["Old.md"])

        // The Trash refuses: the note stays where it is.
        LineformShortcutSupport.pruneOldNotes(in: staging, now: now) { _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
    }

    func testNewNoteIsNamedLikeEveryOtherNewNote() throws {
        let staging = try folder("ShortcutNotes")
        let url = try LineformShortcutSupport.stageNote(text: "# The birds: came *early* this year\nBody", in: staging)
        XCTAssertEqual(url.lastPathComponent,
                       DocumentNaming.uniqueFileName(base: DocumentNaming.baseName(fromText: "# The birds: came *early* this year")!,
                                                     existingNames: []))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# The birds: came *early* this year\nBody")

        let blank = try LineformShortcutSupport.stageNote(text: "", in: staging)
        XCTAssertEqual(blank.lastPathComponent, "\(DocumentNaming.untitledBaseName).md")
    }

    func testNewNoteNeverReplacesAFileThatAppearsAtTheLastMoment() throws {
        let staging = try folder("ShortcutNotes")
        let raced = staging.appendingPathComponent("Hello.md")
        let first = FirstCall()
        let url = try LineformShortcutSupport.stageNote(text: "Hello", in: staging) { data, target in
            if first.take() {
                // Another writer takes the name between the check and the write.
                try Data("theirs".utf8).write(to: raced)
                throw CocoaError(.fileWriteFileExists)
            }
            try SharedNoteWriter.writeExclusively(data, target)
        }
        XCTAssertEqual(url.lastPathComponent, "Hello 2.md")
        XCTAssertEqual(try String(contentsOf: raced, encoding: .utf8), "theirs")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Hello")
    }
}

/// True the first time only.
private final class FirstCall: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false

    func take() -> Bool {
        lock.withLock {
            defer { used = true }
            return !used
        }
    }
}
