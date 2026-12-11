import XCTest
import LineformCore
@testable import Lineform

/// The Mac's note actions (small-builds spec §2.3, §9): the writer's text goes in on a line of its
/// own with the file's bytes kept, never behind an open tab, never during an AI review or History;
/// ids never leave their root; Find, roots, the cold-launch gate and Spotlight's change. Every file
/// is in a temporary folder.
@MainActor
final class MacNoteIntentsTests: XCTestCase {
    private var folder: URL!
    private var written: [(Data, URL)] = []

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacNoteIntentsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        EditorTabStore.resetRegistryForTesting()
        ColdLaunchIntentGate.resetForTesting()
        written = []
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        EditorTabStore.resetRegistryForTesting()
    }

    private func file(_ path: String, _ bytes: [UInt8]) throws -> URL {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(bytes).write(to: url)
        return url
    }

    private func file(_ path: String, _ text: String) throws -> URL {
        try file(path, Array(text.utf8))
    }

    private var recorder: MacNoteIntentRouter.NoteWrite {
        let box = WriteBox()
        recorderBox = box
        return { data, url in box.append(data, url) }
    }
    private var recorderBox: WriteBox?

    // MARK: Add to Lineform Note

    /// A note no tab shows: one coordinated write, on a line of its own, BOM and CRLF kept, the
    /// rest of the bytes untouched, and its exact bytes recorded as Lineform's own write.
    func testAppendingToAClosedNoteKeepsItsBytesAndRecordsTheWrite() async throws {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let url = try file("Windows.md", bom + Array("one\r\ntwo\r\n".utf8))
        try await MacNoteIntentRouter.append("three\nfour", toNoteAt: url, noteWrite: recorder)
        let expected = Data(bom + Array("one\r\ntwo\r\nthree\r\nfour\r\n".utf8))
        XCTAssertEqual(try Data(contentsOf: url), expected)
        XCTAssertEqual(recorderBox?.items.map(\.0), [expected], "the save fingerprint is the bytes that landed")

        let binary = try file("Binary.md", [0xFF, 0xFE, 0x00, 0xD8])
        do {
            try await MacNoteIntentRouter.append("x", toNoteAt: binary, noteWrite: recorder)
            XCTFail("a file that is not text is refused")
        } catch {
            XCTAssertEqual(error as? LineformShortcutError, .couldNotAddText)
        }
        XCTAssertEqual(try Data(contentsOf: binary), Data([0xFF, 0xFE, 0x00, 0xD8]), "and never written")
    }

    /// The note on screen in a window goes through that window's editor, never the file; a refusal
    /// (AI review, History, composing) fails the action and writes nothing.
    func testTheOnScreenTabTakesTheTextThroughItsEditor() async throws {
        let url = try file("List.md", "- milk")
        let document = LineformDocument(text: "- milk\n- bread")
        let store = EditorTabStore(initialDocument: document, fileURL: url)
        var received: [String] = []
        var accepts = true
        store.intentBridge = NoteIntentEditorBridge(
            text: { "- milk\n- bread" },
            append: { addition in
                guard accepts else { return false }
                received.append(addition)
                return true
            },
            noteBackgroundEdit: { _, _, _ in }
        )
        try await MacNoteIntentRouter.append("eggs", toNoteAt: url, noteWrite: recorder)
        XCTAssertEqual(received, ["eggs"])
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "- milk", "never written behind the tab")

        accepts = false
        do {
            try await MacNoteIntentRouter.append("more", toNoteAt: url, noteWrite: recorder)
            XCTFail("a refused edit is a failure")
        } catch {
            XCTAssertEqual(error as? LineformShortcutError, .couldNotAddText)
        }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "- milk")
        XCTAssertTrue(recorderBox?.items.isEmpty ?? true)
        withExtendedLifetime(store) {}
    }

    func testTheEditorRefusesDuringAIAndHistoryAndComposition() {
        XCTAssertFalse(NoteIntentEditRefusal.refuses(aiState: .idle, isHistoryModeActive: false, hasMarkedText: false))
        XCTAssertFalse(NoteIntentEditRefusal.refuses(aiState: .marking([]), isHistoryModeActive: false, hasMarkedText: false))
        XCTAssertFalse(NoteIntentEditRefusal.refuses(aiState: .answer("a"), isHistoryModeActive: false, hasMarkedText: false))
        XCTAssertTrue(NoteIntentEditRefusal.refuses(aiState: .running(.trim, .claude), isHistoryModeActive: false, hasMarkedText: false))
        XCTAssertTrue(NoteIntentEditRefusal.refuses(aiState: .idle, isHistoryModeActive: true, hasMarkedText: false))
        XCTAssertTrue(NoteIntentEditRefusal.refuses(aiState: .idle, isHistoryModeActive: false, hasMarkedText: true))
    }

    /// A clean background tab: the file gets the text and the tab takes the result, still clean, so
    /// the two agree when the writer switches to it.
    func testACleanBackgroundTabAndItsFileAgree() async throws {
        let url = try file("Clean.md", "- milk\n")
        let note = LineformDocument(text: "- milk\n")
        DocumentSaveStatus.shared.markSaved(documentID: note.id, text: note.text)
        let store = EditorTabStore(initialDocument: LineformDocument(text: "front"))
        let front = store.selectedTabID!
        let noteTab = store.openTab(document: note, fileURL: url)
        store.selectTab(id: front)
        try await MacNoteIntentRouter.append("eggs", toNoteAt: url, noteWrite: recorder)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "- milk\neggs\n")
        let tab = try XCTUnwrap(store.tabs.first { $0.id == noteTab })
        XCTAssertEqual(tab.document.text, "- milk\neggs\n")
        XCTAssertFalse(tab.hasUnsavedWork(documentSaveStatus: .shared))
        XCTAssertEqual(store.selectedTabID, front, "the writer's tab stays where it is")
    }

    /// A background tab with unsaved edits: the text joins them in memory; the file is not written
    /// behind them.
    func testABackgroundTabWithUnsavedEditsGetsTheTextInMemory() async throws {
        let url = try file("Dirty.md", "- milk\n")
        let note = LineformDocument(text: "- milk\n- bread\n")
        DocumentSaveStatus.shared.markSaved(documentID: note.id, text: "- milk\n")
        let store = EditorTabStore(initialDocument: LineformDocument(text: "front"))
        let front = store.selectedTabID!
        let noteTab = store.openTab(document: note, fileURL: url)
        store.selectTab(id: front)
        try await MacNoteIntentRouter.append("eggs", toNoteAt: url, noteWrite: recorder)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "- milk\n")
        XCTAssertEqual(store.tabs.first { $0.id == noteTab }?.document.text, "- milk\n- bread\neggs\n")
        XCTAssertTrue(recorderBox?.items.isEmpty ?? true)
    }

    // MARK: Get Note Text

    func testGetNoteTextReturnsAnOpenTabsUnsavedTextOrTheFile() async throws {
        let open = try file("Open.md", "saved")
        let closed = try file("Closed.md", "\u{FEFF}on disk\r\n")
        let store = EditorTabStore(initialDocument: LineformDocument(text: "front"))
        let front = store.selectedTabID!
        store.openTab(document: LineformDocument(text: "saved and typed"), fileURL: open)
        store.selectTab(id: front)
        let openText = try await MacNoteIntentRouter.text(ofNoteAt: open)
        XCTAssertEqual(openText, "saved and typed")
        let closedText = try await MacNoteIntentRouter.text(ofNoteAt: closed)
        XCTAssertEqual(closedText, "\u{FEFF}on disk\r\n")
        do {
            _ = try await MacNoteIntentRouter.text(ofNoteAt: folder.appendingPathComponent("Gone.md"))
            XCTFail("a gone note is a failure")
        } catch {
            XCTAssertEqual(error as? LineformShortcutError, .couldNotReadNote)
        }
    }

    // MARK: The library

    private func library(staged: URL? = nil) -> MacNoteLibrary {
        MacNoteLibrary(
            roots: [
                .init(id: MacNoteLibrary.iCloudRootID, folder: folder.appendingPathComponent("iCloud")),
                .init(id: "workspace-A", folder: folder.appendingPathComponent("Work"), name: "Work"),
            ],
            excludedFolders: [staged].compactMap { $0 }
        )
    }

    func testIdsResolveOnlyInsideTheirRoot() throws {
        _ = try file("iCloud/Ideas/Groceries.md", "- milk")
        _ = try file("iCloud/Ideas/Photo.png", "x")
        _ = try file("Work/ShortcutNotes/Staged.md", "x")
        _ = try file("Outside.md", "x")
        let library = library(staged: folder.appendingPathComponent("Work/ShortcutNotes"))
        XCTAssertNotNil(library.url(forID: "icloud:Ideas/Groceries.md"))
        XCTAssertEqual(library.entity(forID: "icloud:Ideas/Groceries.md")?.title, "Groceries")
        for bad in ["icloud:../Outside.md", "icloud:Ideas/../../Outside.md", "icloud:", "icloud:/Ideas/Groceries.md",
                    "workspace-B:Groceries.md", "nothing", "icloud:Ideas/Photo.png", "icloud:Ideas/Gone.md",
                    "workspace-A:ShortcutNotes/Staged.md"] {
            XCTAssertNil(library.url(forID: bad), bad)
        }
    }

    func testFindByNameThenContentsWithOpenTabsStandingIn() throws {
        let groceries = try file("iCloud/Groceries.md", "- milk")
        _ = try file("Work/Recipes.md", "buy groceries first")
        let journal = try file("Work/Journal.txt", "nothing here")
        let library = library()
        XCTAssertEqual(library.find("grocer", searchingContents: false).map(\.entity.title), ["Groceries"])
        XCTAssertEqual(library.find("GROCER", searchingContents: true).map(\.entity.title), ["Groceries", "Recipes"])
        let overrides = [FileIdentity.key(for: journal): "groceries, typed but not saved"]
        XCTAssertEqual(Set(library.find("grocer", searchingContents: true, overrides: overrides).map(\.entity.title)),
                       ["Groceries", "Recipes", "Journal"])
        XCTAssertEqual(library.find("", searchingContents: false).count, 3, "an empty query is every note")
        XCTAssertEqual(library.find("grocer", searchingContents: false).first?.url.lastPathComponent,
                       groceries.lastPathComponent)
        XCTAssertEqual(library.find("Recipes", searchingContents: false).first?.entity.locationName, "Work")
        XCTAssertNil(library.find("Groceries", searchingContents: false).first?.entity.locationName, "iCloud's subtitle")
    }

    /// iCloud plus every Workspace Folder while the switch is on, each by its stable id; a removed
    /// workspace's ids resolve to nothing, and the switch off leaves only iCloud.
    func testRootsAreICloudAndEveryWorkspaceFolder() throws {
        let suite = "MacNoteIntentsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let iCloud = folder.appendingPathComponent("iCloud")
        let one = folder.appendingPathComponent("One")
        let two = folder.appendingPathComponent("Two")
        _ = try file("iCloud/A.md", "a")
        _ = try file("One/B.md", "b")
        _ = try file("Two/C.md", "c")
        let first = WorkspaceFolder(bookmark: Data("one".utf8), name: "One")
        let second = WorkspaceFolder(bookmark: Data("two".utf8), name: "Two")
        let folders: [Data: URL] = [Data("one".utf8): one, Data("two".utf8): two]
        func open() -> MacNoteLibrary.Access {
            MacNoteLibrary.open(defaults: defaults, iCloudFolder: { iCloud }, resolveBookmark: { folders[$0] },
                                sharedNotesFolder: { nil })
        }
        WorkspaceFolderList(folders: [first, second]).save(to: defaults)
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        var access = open()
        XCTAssertEqual(access.library.roots.map(\.id),
                       ["icloud", "workspace-\(first.id.uuidString)", "workspace-\(second.id.uuidString)"])
        XCTAssertEqual(Set(access.library.notes().map(\.entity.title)), ["A", "B", "C"])
        let secondID = "workspace-\(second.id.uuidString):C.md"
        XCTAssertNotNil(access.library.url(forID: secondID))
        access.close()

        var list = WorkspaceFolderList(folders: [first, second])
        list.remove(id: second.id)
        list.save(to: defaults)
        access = open()
        XCTAssertNil(access.library.url(forID: secondID), "a removed workspace's notes are gone")
        XCTAssertNotNil(access.library.url(forID: "workspace-\(first.id.uuidString):B.md"), "the others keep their ids")
        access.close()

        defaults.set(false, forKey: LineformSettingKeys.showWorkspaceFolders)
        access = open()
        XCTAssertEqual(access.library.roots.map(\.id), ["icloud"])
        access.close()
    }

    /// Notes shared while iCloud was off are kept outside the sidebar's roots; the library lists
    /// them, so Find Notes, Open Note and Spotlight reach them (2026-12-11 audit).
    func testKeptSharedNotesAreALibraryRoot() throws {
        let suite = "MacNoteIntentsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let kept = folder.appendingPathComponent("Shared Notes")
        let missing = folder.appendingPathComponent("Never made")
        _ = try file("Shared Notes/Groceries.md", "Milk")

        let access = MacNoteLibrary.open(defaults: defaults, iCloudFolder: { nil }, sharedNotesFolder: { kept })
        defer { access.close() }
        XCTAssertEqual(access.library.roots.map(\.id), [MacNoteLibrary.sharedNotesRootID])
        let note = try XCTUnwrap(access.library.notes().first)
        XCTAssertEqual(note.entity.title, "Groceries")
        XCTAssertEqual(note.entity.locationName, "Shared Notes")
        XCTAssertEqual(access.library.url(forID: note.entity.id).map(MacNoteLibrary.key), MacNoteLibrary.key(note.url))

        let none = MacNoteLibrary.open(defaults: defaults, iCloudFolder: { nil }, sharedNotesFolder: { missing })
        defer { none.close() }
        XCTAssertEqual(none.library.roots.map(\.id), [], "no folder yet, no root")
    }

    // MARK: Cold launch and Spotlight

    func testABackgroundActionSkipsTheColdLaunchWindow() {
        XCTAssertEqual(ColdLaunchIntentGate.decide(isActive: true, backgroundActionStarted: false, waited: 0), .open,
                       "a plain launch opens its window as today")
        XCTAssertEqual(ColdLaunchIntentGate.decide(isActive: false, backgroundActionStarted: true, waited: 0), .skip)
        XCTAssertEqual(ColdLaunchIntentGate.decide(isActive: true, backgroundActionStarted: true, waited: 0), .skip)
        XCTAssertEqual(ColdLaunchIntentGate.decide(isActive: false, backgroundActionStarted: false, waited: 0.5), .wait)
        XCTAssertEqual(ColdLaunchIntentGate.decide(isActive: false, backgroundActionStarted: false,
                                                   waited: ColdLaunchIntentGate.timeout), .open,
                       "a launch that never becomes active still gets its window")
    }

    func testSpotlightSendsOnlyTheChange() {
        let a = LineformNoteEntity(id: "icloud:A.md", title: "A")
        let b = LineformNoteEntity(id: "workspace-X:B.md", title: "B", locationName: "Work")
        let first = MacSpotlightIndex.change(from: nil, to: [a, b])
        XCTAssertTrue(first.replacesAll)
        XCTAssertEqual(first.indexed, [a, b])
        let renamed = LineformNoteEntity(id: "workspace-X:B.md", title: "B", locationName: "Renamed")
        let next = MacSpotlightIndex.change(from: [a.id: a, b.id: b], to: [renamed])
        XCTAssertFalse(next.replacesAll)
        XCTAssertEqual(next.removedIDs, ["icloud:A.md"])
        XCTAssertEqual(next.indexed, [renamed])
        XCTAssertTrue(MacSpotlightIndex.change(from: [a.id: a], to: [a]).isEmpty)
    }
}

/// The writes a test recorded.
private final class WriteBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [(Data, URL)] = []
    var items: [(Data, URL)] { lock.withLock { stored } }
    func append(_ data: Data, _ url: URL) { lock.withLock { stored.append((data, url)) } }
}
