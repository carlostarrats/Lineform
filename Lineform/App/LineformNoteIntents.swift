import AppIntents
import AppKit
import LineformCore

// MARK: - Notes as entities: Add to Lineform Note, Get Note Text, Find Notes, Open Lineform Note
//
// The iPhone's four note actions (`LineformiOS/Integration/PhoneAppIntents.swift`) on the Mac, with
// the same type names, titles, parameters, short titles, icons and phrases (small-builds spec §2.3).
// The notes are `MacNoteLibrary`'s: the Lineform iCloud folder and every Workspace Folder.
//
// Add to Lineform Note never writes behind an open document:
//   • the note is the tab on screen in its window → through that window's editor, as ONE undo
//     step (a binding write, like a Read-mode checkbox); autosave then writes it. Refused while an
//     AI review is up or running, in History mode, or while an input method is composing.
//   • the note is a background tab → through that tab: a clean tab's file gets one coordinated
//     append and the tab takes the result (so the two never disagree); a tab with unsaved edits
//     gets the text in memory, saved with the rest when the writer next saves it.
//   • otherwise → one coordinated read-and-write of the file, keeping its line endings and BOM
//     (`NoteTextAppend`), its bytes recorded as Lineform's own write (`SaveFingerprint`).
// "Open" means `FileIdentity`, the rule tab dedupe uses (`EditorTabStore.locate`).
//
// Add, Get and Find run without opening a window. When one of them (or a note query) launches
// Lineform, the cold-launch Untitled window is not made (`ColdLaunchIntentGate`). Open Note is a
// foreground action and goes through Open in Lineform's path. Nothing is sent anywhere.

/// A Lineform note for Shortcuts, Siri and Spotlight.
struct LineformNoteEntity: AppEntity, Hashable, Sendable {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Lineform Note")
    static let defaultQuery = LineformNoteQuery()

    /// The root and the path inside it: "icloud:Folder/Note.md" or "workspace-<UUID>:Note.md".
    var id: String
    /// The file name without its extension.
    var title: String
    /// A Workspace Folder's name, shown as the note's place (nil for iCloud).
    var locationName: String?

    var displayRepresentation: DisplayRepresentation {
        // Interpolated, so a note's (or folder's) name is shown as it is and never looked up.
        DisplayRepresentation(title: "\(title)", subtitle: locationName.map { "\($0)" } ?? "iCloud")
    }
}

/// Spotlight's entity index needs macOS 15; on 14 the actions work and nothing is indexed.
@available(macOS 15.0, *)
extension LineformNoteEntity: IndexedEntity {}

/// The notes Shortcuts and Siri can pick from, and find by name.
struct LineformNoteQuery: EntityStringQuery {
    func entities(for identifiers: [LineformNoteEntity.ID]) async throws -> [LineformNoteEntity] {
        await ColdLaunchIntentGate.noteBackgroundAction()
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        return identifiers.compactMap { access.library.entity(forID: $0) }
    }

    func entities(matching string: String) async throws -> [LineformNoteEntity] {
        await ColdLaunchIntentGate.noteBackgroundAction()
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        return access.library.find(string, searchingContents: false).map(\.entity)
    }

    func suggestedEntities() async throws -> [LineformNoteEntity] {
        await ColdLaunchIntentGate.noteBackgroundAction()
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        return access.library.notes().map(\.entity)
    }
}

/// Add to Lineform Note: puts text at the end of a note, on a line of its own.
struct AddToLineformNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to Lineform Note"
    static let description = IntentDescription("Adds text to the end of a Lineform note.")

    @Parameter(title: "Note")
    var note: LineformNoteEntity

    @Parameter(title: "Text", description: "The text to add to the end of the note.")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$text) to \(\.$note)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ColdLaunchIntentGate.noteBackgroundAction()
        let id = note.id
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        guard let url = access.library.url(forID: id) else { throw LineformShortcutError.couldNotReadNote }
        try await MacNoteIntentRouter.append(text, toNoteAt: url)
        MacSpotlightIndex.shared.scheduleRefresh()
        return .result()
    }
}

/// Get Note Text: a note's text, for the next action.
struct GetLineformNoteTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Note Text"
    static let description = IntentDescription("Gets the text of a Lineform note.")

    @Parameter(title: "Note")
    var note: LineformNoteEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get the text of \(\.$note)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        ColdLaunchIntentGate.noteBackgroundAction()
        let id = note.id
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        guard let url = access.library.url(forID: id) else { throw LineformShortcutError.couldNotReadNote }
        return .result(value: try await MacNoteIntentRouter.text(ofNoteAt: url))
    }
}

/// Find Notes: notes by name, and optionally by what they contain.
struct FindLineformNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Notes"
    static let description = IntentDescription("Finds Lineform notes by name, and optionally by what they contain.")

    @Parameter(title: "Name", default: "")
    var name: String

    @Parameter(title: "Search Contents", default: false)
    var searchesContents: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Find notes matching \(\.$name)") {
            \.$searchesContents
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[LineformNoteEntity]> {
        ColdLaunchIntentGate.noteBackgroundAction()
        let query = name
        let searchesContents = searchesContents
        let overrides = MacNoteIntentRouter.openTabOverrides()
        let found = await Task.detached {
            let access = MacNoteLibrary.open()
            defer { access.close() }
            return access.library.find(query, searchingContents: searchesContents, overrides: overrides).map(\.entity)
        }.value
        return .result(value: found)
    }
}

/// Open Lineform Note: opens a note picked in Shortcuts or Siri, or tapped in Spotlight, through
/// Open in Lineform's path (it lands as a tab exactly as a Finder open does).
struct OpenLineformNoteIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Lineform Note"
    static let description = IntentDescription("Opens a note in Lineform.")

    @Parameter(title: "Note")
    var target: LineformNoteEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let id = target.id
        let access = await MacNoteLibrary.openForAction()
        defer { access.close() }
        guard let url = access.library.url(forID: id) else { throw LineformShortcutError.couldNotOpen }
        LineformShortcutSupport.openInLineform(url)
        return .result()
    }
}

// MARK: - Open tabs

/// What a window's editor offers the note actions for its ON-SCREEN tab. Set by
/// `EditorContainerView` (the view owns the binding, the AI controller and History).
struct NoteIntentEditorBridge {
    /// The on-screen tab's text, unsaved edits included.
    var text: @MainActor () -> String
    /// Appends through the editor as one undo step; false when the editor refuses the edit.
    var append: @MainActor (String) -> Bool
    /// A background tab's text changed from `old` to `new` (its marks shift with it).
    var noteBackgroundEdit: @MainActor (_ documentID: UUID, _ old: String, _ new: String) -> Void
}

/// Whether the editor must refuse an intent's edit right now: an AI request running or its
/// suggestion under review, History mode, or an input method composing. Never a partial write.
enum NoteIntentEditRefusal {
    static func refuses(aiState: AIActionController.State, isHistoryModeActive: Bool, hasMarkedText: Bool) -> Bool {
        switch aiState {
        case .running, .reviewing: return true
        case .idle, .marking, .message, .answer: break
        }
        return isHistoryModeActive || hasMarkedText
    }
}

extension EditorTabStore {
    /// Add to Lineform Note on one of this window's BACKGROUND tabs. A clean tab with a file: the
    /// file gets one coordinated append (`appendToFile`) and the tab takes the result, marked
    /// saved, so its snapshot and the file agree. A tab with unsaved work: the text goes into
    /// its in-memory document. False when the tab is gone or the file could not be written.
    func appendToBackgroundTab(
        id: UUID,
        addition: String,
        saveStatus: DocumentSaveStatus = .shared,
        appendToFile: (URL) async -> String?
    ) async -> Bool {
        guard let index = tabs.firstIndex(where: { $0.id == id }), id != selectedTabID else { return false }
        let tab = tabs[index]
        if let url = tab.fileURL, !tab.hasUnsavedWork(documentSaveStatus: saveStatus) {
            guard let newText = await appendToFile(url) else { return false }
            // The file has the text. Bring the tab along only if it is still that clean background
            // tab; one that was selected meanwhile reconciles with disk itself.
            if let now = tabs.firstIndex(where: { $0.id == id }), id != selectedTabID,
               tabs[now].document.id == tab.document.id,
               !tabs[now].hasUnsavedWork(documentSaveStatus: saveStatus) {
                intentBridge?.noteBackgroundEdit(tab.document.id, tabs[now].document.text, newText)
                tabs[now].document.text = newText
                saveStatus.markSaved(documentID: tab.document.id, text: newText)
            }
            return true
        }
        let old = tab.document.text
        let newText = NoteTextAppend.appending(addition, to: old)
        intentBridge?.noteBackgroundEdit(tab.document.id, old, newText)
        tabs[index].document.text = newText
        return true
    }
}

/// The note actions' way into open tabs and files.
@MainActor
enum MacNoteIntentRouter {
    /// Lineform's own write into `url`: its exact bytes, so the write shows no dot and no orange.
    typealias NoteWrite = @Sendable (Data, URL) -> Void

    static let liveNoteWrite: NoteWrite = { data, url in MacChangeMarks.records.noteWrite(data, to: url) }

    /// Add to Lineform Note (see the file header for the three paths).
    static func append(_ addition: String, toNoteAt url: URL, noteWrite: @escaping NoteWrite = liveNoteWrite) async throws {
        guard !addition.isEmpty else { return }
        if let open = EditorTabStore.locate(url) {
            if open.tabID == open.store.selectedTabID {
                guard let bridge = open.store.intentBridge, bridge.append(addition) else {
                    throw LineformShortcutError.couldNotAddText
                }
                return
            }
            let appended = await open.store.appendToBackgroundTab(id: open.tabID, addition: addition) { file in
                await appendToFile(addition, at: file, noteWrite: noteWrite)
            }
            guard appended else { throw LineformShortcutError.couldNotAddText }
            return
        }
        guard await appendToFile(addition, at: url, noteWrite: noteWrite) != nil else {
            throw LineformShortcutError.couldNotAddText
        }
    }

    /// One coordinated append, off the main thread.
    nonisolated static func appendToFile(_ addition: String, at url: URL, noteWrite: @escaping NoteWrite) async -> String? {
        await Task.detached {
            NoteTextAppend.appendToFile(addition, at: url, didWrite: { noteWrite($0, url) })
        }.value
    }

    /// Get Note Text: an open tab's text (what the writer sees, unsaved edits included), otherwise
    /// the file's, read with coordination.
    static func text(ofNoteAt url: URL) async throws -> String {
        if let text = openTabText(for: url) { return text }
        guard let text = await Task.detached(operation: { FileSystemDiskReader().readText(at: url) }).value else {
            throw LineformShortcutError.couldNotReadNote
        }
        return text
    }

    /// The text of the tab showing `url`, if one does.
    static func openTabText(for url: URL) -> String? {
        guard let open = EditorTabStore.locate(url),
              let tab = open.store.tabs.first(where: { $0.id == open.tabID })
        else { return nil }
        if open.tabID == open.store.selectedTabID, let bridge = open.store.intentBridge { return bridge.text() }
        return tab.document.text
    }

    /// Every open tab's text, keyed by `FileIdentity.key`, for Find Notes.
    static func openTabOverrides() -> [String: String] {
        var overrides: [String: String] = [:]
        for tab in EditorTabStore.allOpenTabs {
            guard let url = tab.fileURL else { continue }
            let key = FileIdentity.key(for: url)
            if overrides[key] == nil, let text = openTabText(for: url) { overrides[key] = text }
        }
        return overrides
    }
}

// MARK: - Cold launch

/// Add, Get and Find (and a note query) run without a window. When one of them launched Lineform,
/// the cold-launch path makes no Untitled window; a later Dock click or ⌘N still opens one as
/// usual. A plain launch is active by the time the launch check runs and opens its window as
/// today; a launch that is neither active nor running a background action waits a little for one
/// or the other, then opens the window anyway.
@MainActor
enum ColdLaunchIntentGate {
    enum Decision: Equatable {
        case open
        case skip
        case wait
    }

    /// How long a launch that is not active waits before making its window anyway.
    nonisolated static let timeout: TimeInterval = 3
    nonisolated static let pollInterval: TimeInterval = 0.1

    private(set) static var backgroundActionStarted = false

    /// A background note action (or a note query) started in this process.
    static func noteBackgroundAction() {
        backgroundActionStarted = true
    }

    nonisolated static func decide(isActive: Bool, backgroundActionStarted: Bool, waited: TimeInterval) -> Decision {
        if backgroundActionStarted { return .skip }
        if isActive { return .open }
        return waited >= timeout ? .open : .wait
    }

    /// Runs `open` (the cold-launch Untitled check) once the decision is open; never when a
    /// background action launched the app.
    static func openWhenDecided(waited: TimeInterval = 0, open: @escaping @MainActor () -> Void) {
        switch decide(isActive: NSApp.isActive, backgroundActionStarted: backgroundActionStarted, waited: waited) {
        case .open: open()
        case .skip: return
        case .wait:
            DispatchQueue.main.asyncAfter(deadline: .now() + pollInterval) {
                MainActor.assumeIsolated {
                    openWhenDecided(waited: waited + pollInterval, open: open)
                }
            }
        }
    }

    #if DEBUG
    static func resetForTesting() { backgroundActionStarted = false }
    #endif
}
