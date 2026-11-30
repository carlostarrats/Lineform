import LineformCore
import XCTest
@testable import LineformiOS

/// The iPhone's change marks (change-marks spec §4, §12): a reload marks what it changed, off the
/// main thread; a swap clears the marks and records what was seen; every confirmed write records
/// its fingerprint and a failed one none; the editor shifts marks as the writer types.
///
/// Every test works in its own temporary folder with in-memory records (`InMemoryKeyValueSync`,
/// `LastSeenStore(fileURL: nil)`): nothing touches the app's records, the key-value store or an
/// iCloud container. Files change on disk without coordination, so the watcher stays out of it
/// and each reload is the one the test asks for.
@MainActor
final class PhoneChangeMarksTests: XCTestCase {
    private var folder: URL!
    private var records: ChangeMarkRecords!
    private var originalPost: ((UIAccessibility.Notification, Any?) -> Void)?
    private var announcements: [String] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("change-marks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        records = ChangeMarkRecords(lastSeen: LastSeenStore(fileURL: nil),
                                    fingerprints: SaveFingerprintStore(sync: InMemoryKeyValueSync(), mirrorURL: nil))
        originalPost = ChromeAnnouncer.post
        ChromeAnnouncer.post = { [weak self] notification, argument in
            if notification == .announcement, let text = argument as? String { self?.announcements.append(text) }
        }
    }

    override func tearDownWithError() throws {
        if let originalPost { ChromeAnnouncer.post = originalPost }
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Reload

    func testReloadMarksOnlyTheReloadedText() async throws {
        let (document, url) = try await openDocument("One two three\nfour\n")
        try Data("One TWO three\nfour five\n".utf8).write(to: url)

        let outcome = await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(outcome, .reload)
        XCTAssertEqual(markedText(document), ["TWO", "five"])
        XCTAssertTrue(document.changeMarks.ai.isEmpty)
        XCTAssertEqual(announcements, [OpenDocument.updatedAnnouncement(changes: 2)], "one announcement, after the marks")
    }

    func testLineEndingsOnlyDrawNoOrange() async throws {
        let (document, url) = try await openDocument("First\r\nSecond\r\n")
        try Data("First\nSecond\n".utf8).write(to: url)

        await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(document.text, "First\nSecond\n")
        XCTAssertTrue(document.changeMarks.changed.isEmpty)
        XCTAssertTrue(announcements.isEmpty)
    }

    func testCRLFChangeMarksTheChangedWordOnly() async throws {
        let (document, url) = try await openDocument("Hello\r\nworld\r\nend\r\n")
        try Data("Hello\r\nthere\r\nend\r\n".utf8).write(to: url)

        await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(markedText(document), ["there"])
    }

    func testByteOrderMarkOnlyDrawsNoOrange() async throws {
        let url = folder.appendingPathComponent("BOM.md")
        try (Data([0xEF, 0xBB, 0xBF]) + Data("Plain words".utf8)).write(to: url)
        let document = makeDocument()
        try await document.open(url)
        try Data("Plain words".utf8).write(to: url)

        await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(document.text, "Plain words")
        XCTAssertTrue(document.changeMarks.changed.isEmpty)
    }

    func testByteOrderMarkFileMarksTheChangeAtTheRightOffset() async throws {
        let url = folder.appendingPathComponent("BOM.md")
        try (Data([0xEF, 0xBB, 0xBF]) + Data("Plain words".utf8)).write(to: url)
        let document = makeDocument()
        try await document.open(url)
        try (Data([0xEF, 0xBB, 0xBF]) + Data("Plain prose".utf8)).write(to: url)

        await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(markedText(document), ["prose"])
    }

    func testCJKChangeMarksTheChangedCharacters() async throws {
        let (document, url) = try await openDocument("今日は晴れです。\n")
        try Data("今日は雨です。\n".utf8).write(to: url)

        await document.applyExternalChange()
        await document.waitForChangeMarks()

        let marked = markedText(document).joined()
        XCTAssertTrue(marked.contains("雨"), marked)
        XCTAssertFalse(marked.contains("今日"), "unchanged text is not orange: \(marked)")
    }

    func testSeveralReloadsAddUp() async throws {
        let (document, url) = try await openDocument("alpha beta\ngamma delta\n")
        try Data("alpha BETA\ngamma delta\n".utf8).write(to: url)
        await document.applyExternalChange()
        await document.waitForChangeMarks()
        try Data("alpha BETA\ngamma DELTA\n".utf8).write(to: url)
        await document.applyExternalChange()
        await document.waitForChangeMarks()

        XCTAssertEqual(markedText(document), ["BETA", "DELTA"])
    }

    func testBecomingActiveMarksABackgroundChange() async throws {
        let url = folder.appendingPathComponent("Away.md")
        try Data("Written here\n".utf8).write(to: url)
        let document = makeDocument(ubiquitousItems: FakeUbiquitousItems(arrivingText: nil))
        try await document.open(url)
        try Data("Written elsewhere\n".utf8).write(to: url)

        await document.reconcileWithDisk()
        await document.waitForChangeMarks()

        XCTAssertEqual(markedText(document), ["elsewhere"])
    }

    /// The writer typed while the reload's read was in flight and the save landed first: the
    /// stale read is dropped, and with it any marks.
    func testASaveThatOvertookTheReadYieldsNoMarks() async throws {
        let url = folder.appendingPathComponent("Race.md")
        try Data("Disk 0".utf8).write(to: url)
        let reader = GatedReader()
        let document = makeDocument(reader: reader)
        await document.prepare()
        try await document.open(url)
        try Data("Disk 1 from elsewhere".utf8).write(to: url)
        reader.holdNextRead()
        let reload = Task { _ = await document.applyExternalChange() }
        try await waitUntil { reader.isHolding }

        document.edit("Typed while the read was in flight")
        await document.flush()
        reader.release()
        await reload.value
        await document.waitForChangeMarks()

        XCTAssertEqual(document.text, "Typed while the read was in flight")
        XCTAssertTrue(document.changeMarks.isEmpty)
    }

    /// The diff arrives after the writer typed: the text is no longer the reloaded one, so its
    /// marks never land.
    func testMarksForTextThatMovedOnAreDropped() async throws {
        let (document, url) = try await openDocument("Before\n")
        try Data("After the reload\n".utf8).write(to: url)

        await document.applyExternalChange()
        document.edit("After the reload, typed\n")
        await document.waitForChangeMarks()

        XCTAssertTrue(document.changeMarks.changed.isEmpty)
    }

    // MARK: - Swap and last-seen

    func testASwapClearsTheMarksAndRecordsWhatWasSeen() async throws {
        let (document, url) = try await openDocument("Mine\n")
        try Data("Theirs\n".utf8).write(to: url)
        await document.applyExternalChange()
        await document.waitForChangeMarks()
        XCTAssertFalse(document.changeMarks.changed.isEmpty)

        let replaced = await document.newDocument()
        records.waitUntilIdle()

        XCTAssertTrue(replaced)

        XCTAssertTrue(document.changeMarks.isEmpty)
        XCTAssertEqual(document.changeMarks.textLength, 0)
        let entry = try XCTUnwrap(records.lastSeen.entry(for: url))
        XCTAssertEqual(entry.fingerprint.hash, SaveFingerprint.hash(of: MarkdownFileCodec.encode("Theirs\n")))
        XCTAssertEqual(records.unread.state(for: url, isOpen: false), .read, "seen here: no dot")
    }

    func testOpeningRecordsWhatWasSeen() async throws {
        let (_, url) = try await openDocument("Opened\n")
        records.waitUntilIdle()

        XCTAssertEqual(records.lastSeen.entry(for: url)?.fingerprint.hash,
                       SaveFingerprint.hash(of: MarkdownFileCodec.encode("Opened\n")))
    }

    // MARK: - Fingerprints

    func testAConfirmedWriteRecordsItsFingerprint() async throws {
        let document = makeDocument()
        await document.prepare(restoringStoredPath: "")
        document.edit("A new note\r\nwith CRLF")

        let saved = await document.flush()
        records.waitUntilIdle()

        XCTAssertTrue(saved)
        let url = try XCTUnwrap(document.url)
        let bytes = try Data(contentsOf: url)
        XCTAssertEqual(bytes, MarkdownFileCodec.encode("A new note\r\nwith CRLF"))
        XCTAssertTrue(records.fingerprints.containsHash(SaveFingerprint.hash(of: bytes)), "the exact bytes written")
        XCTAssertNotNil(records.lastSeen.entry(for: url))
    }

    func testAnInPlaceSaveRecordsItsFingerprint() async throws {
        let (document, url) = try await openDocument("Start\n")
        document.edit("Start, then more\n")

        await document.flush()
        records.waitUntilIdle()

        XCTAssertTrue(records.fingerprints.containsHash(SaveFingerprint.hash(of: try Data(contentsOf: url))))
    }

    func testAFailedWriteRecordsNoFingerprint() async throws {
        let document = makeDocument(writer: FailingWriter())
        await document.prepare(restoringStoredPath: "")
        document.edit("Never reaches disk")

        let saved = await document.flush()
        records.waitUntilIdle()

        XCTAssertFalse(saved)
        XCTAssertFalse(records.fingerprints.containsHash(SaveFingerprint.hash(of: MarkdownFileCodec.encode("Never reaches disk"))))
    }

    func testAddToNoteRecordsTheBytesItWrote() throws {
        let url = folder.appendingPathComponent("Note.md")
        try Data("Line one".utf8).write(to: url)

        XCTAssertTrue(PhoneNoteText.append("Line two", toFileAt: url, records: LazyChangeMarkRecords(records)))
        records.waitUntilIdle()

        XCTAssertTrue(records.fingerprints.containsHash(SaveFingerprint.hash(of: try Data(contentsOf: url))))
    }

    // MARK: - Typing

    func testTypingShiftsMarksAndIsNeverOrange() {
        let marks = DocumentChangeMarks()
        marks.set(changed: TextMarks([NSRange(location: 4, length: 5)]), ai: TextMarks(), textLength: 20)

        // Two units typed at the start: the run moves.
        marks.applyEdit(in: NSRange(location: 0, length: 0), replacementLength: 2,
                        newText: String(repeating: "x", count: 22) as NSString)
        XCTAssertEqual(marks.changed.ranges, [NSRange(location: 6, length: 5)])

        // One unit typed inside the run: it splits, and the typed unit is not marked.
        marks.applyEdit(in: NSRange(location: 8, length: 0), replacementLength: 1,
                        newText: String(repeating: "x", count: 23) as NSString)
        XCTAssertEqual(marks.changed.ranges, [NSRange(location: 6, length: 2), NSRange(location: 9, length: 3)])
    }

    func testAnEditNoEditorReportedDropsTheMarks() async throws {
        let (document, url) = try await openDocument("Before\n")
        try Data("After\n".utf8).write(to: url)
        await document.applyExternalChange()
        await document.waitForChangeMarks()
        XCTAssertFalse(document.changeMarks.isEmpty)

        document.edit("After, longer\n")

        XCTAssertTrue(document.changeMarks.isEmpty, "a mark is dropped, never left on the wrong text")
    }

    /// The editor: its storage hook shifts the marks, an accepted AI range gets the lighter ink,
    /// and an edit in an AI word drops that word.
    func testEditorShiftsMarksAndInksAIText() {
        let editor = LineformTextView.make(profile: .original)
        editor.setDocumentText("Hello brave world")
        let marks = DocumentChangeMarks()
        marks.clear(textLength: 17)
        editor.changeMarks = marks

        editor.noteAIAuthored(TextMarks([NSRange(location: 6, length: 5)]))
        XCTAssertEqual(marks.ai.marks.ranges, [NSRange(location: 6, length: 5)])
        let ink = editor.textStorage.attribute(.foregroundColor, at: 7, effectiveRange: nil) as? UIColor
        XCTAssertEqual(ink, ChangeMarkPalette.aiText(for: Theme.theme(for: .original)))

        editor.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "Oh, ")
        XCTAssertEqual(marks.ai.marks.ranges, [NSRange(location: 10, length: 5)], "shifted with the text")

        editor.textStorage.replaceCharacters(in: NSRange(location: 12, length: 0), with: "x")
        XCTAssertTrue(marks.ai.isEmpty, "an edit inside the AI word drops it")
    }

    // MARK: - Helpers

    private func makeDocument(
        reader: any DocumentDiskReading = FileSystemDiskReader(),
        writer: any DocumentFileWriting = FileSystemDocumentWriter(),
        ubiquitousItems: any UbiquitousItemAccessing = LiveUbiquitousItems()
    ) -> OpenDocument {
        let folder = self.folder!
        return OpenDocument(folderProvider: { folder }, reader: reader, writer: writer, ubiquitousItems: ubiquitousItems,
                            changeMarkRecords: LazyChangeMarkRecords(records))
    }

    private func openDocument(_ text: String, named name: String = "Shared.md") async throws -> (OpenDocument, URL) {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        let document = makeDocument()
        try await document.open(url)
        return (document, url)
    }

    private func markedText(_ document: OpenDocument) -> [String] {
        let ns = document.text as NSString
        return document.changeMarks.changed.ranges.map { ns.substring(with: $0) }
    }

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 3) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(condition(), "timed out")
    }
}
