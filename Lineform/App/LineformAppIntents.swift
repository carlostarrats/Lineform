import AppIntents
import AppKit
import LineformCore

// Apple Shortcuts / Spotlight / Siri integration (and Raycast, which runs any Shortcut). Local-first
// actions — no network, no new entitlement:
//
//   • New Lineform Note — opens Lineform with a note pre-filled from the given text.
//   • Open in Lineform — opens a Markdown/text file in Lineform.
//   • Add to Lineform Note, Get Note Text, Find Notes, Open Lineform Note — over the notes in the
//     iCloud folder and the Workspace Folders (`LineformNoteIntents.swift`, `MacNoteLibrary`).
//
// The first two are foreground intents (they present a window). Opening always routes through Launch
// Services targeting THIS app bundle, so it lands in Lineform (never TextEdit for a .txt) and the
// sandbox grants access to a user-picked file the same way a Finder double-click does. A new note
// is staged into the app's OWN container (always writable under the sandbox) and opened through the
// document system, so it becomes a real, autosaving document the user can then Save As anywhere
// (a truly untitled DocumentGroup document cannot be created pre-filled).

struct NewLineformNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "New Lineform Note"
    static let description = IntentDescription("Opens a new note in Lineform, pre-filled with the given text. Save it wherever you like.")
    static let openAppWhenRun = true

    @Parameter(title: "Text", description: "The note's starting text.", default: "")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let url = try LineformShortcutSupport.stageNote(text: text)
        LineformShortcutSupport.openInLineform(url)
        return .result()
    }
}

struct OpenInLineformIntent: AppIntent {
    static let title: LocalizedStringResource = "Open in Lineform"
    static let description = IntentDescription("Opens a Markdown or text file in Lineform.")
    static let openAppWhenRun = true

    @Parameter(title: "File", description: "The Markdown or text file to open.")
    var file: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let url = file.fileURL else {
            throw LineformShortcutError.noFileURL
        }
        LineformShortcutSupport.openInLineform(url)
        return .result()
    }
}

/// Registers the intents with the system so they appear in Shortcuts, Spotlight, and Siri (and can
/// be run from Raycast's Shortcuts support) with no user setup.
struct LineformAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NewLineformNoteIntent(),
            phrases: [
                "New note in \(.applicationName)",
                "Create a note in \(.applicationName)"
            ],
            shortTitle: "New Note",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: OpenInLineformIntent(),
            phrases: [
                "Open a file in \(.applicationName)"
            ],
            shortTitle: "Open in Lineform",
            systemImageName: "doc.text"
        )
        // The note actions (`LineformNoteIntents.swift`), as on iPhone; their phrases are in the
        // same `AppShortcuts.xcstrings`.
        AppShortcut(
            intent: AddToLineformNoteIntent(),
            phrases: [
                "Add to a note in \(.applicationName)",
                "Add text to a note in \(.applicationName)"
            ],
            shortTitle: "Add to Note",
            systemImageName: "text.append"
        )
        AppShortcut(
            intent: GetLineformNoteTextIntent(),
            phrases: [
                "Get note text from \(.applicationName)"
            ],
            shortTitle: "Get Note Text",
            systemImageName: "doc.plaintext"
        )
        AppShortcut(
            intent: FindLineformNotesIntent(),
            phrases: [
                "Find notes in \(.applicationName)",
                "Search notes in \(.applicationName)"
            ],
            shortTitle: "Find Notes",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: OpenLineformNoteIntent(),
            phrases: [
                "Open a note in \(.applicationName)"
            ],
            shortTitle: "Open Note",
            systemImageName: "doc.text.magnifyingglass"
        )
    }
}

enum LineformShortcutError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case noFileURL
    /// Open Lineform Note: the note is gone (its root was removed, or the file was).
    case couldNotOpen
    /// Add to Lineform Note: the note could not be read as text or written, or the editor refused
    /// the edit (an AI review is up or running, History mode, or an input method is composing).
    case couldNotAddText
    /// Get Note Text (and Add): the note is gone, or could not be read as text.
    case couldNotReadNote

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noFileURL, .couldNotOpen: return "That file couldn't be opened in Lineform."
        case .couldNotAddText: return "Lineform couldn't add the text to the note."
        case .couldNotReadNote: return "That note couldn't be read."
        }
    }
}

enum LineformShortcutSupport {
    /// Open `url` in THIS app via Launch Services, targeting the app bundle explicitly so a `.txt`
    /// can't open in TextEdit and so a user-picked file gets a Powerbox grant (as with a double
    /// click). Works whether Lineform is already running or being launched to service the intent.
    @MainActor
    static func openInLineform(_ url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: Bundle.main.bundleURL, configuration: configuration)
    }

    /// Write the note text to a new `.md` in the app's container and return its URL. The
    /// document system opens it as a real (autosaving) document; the user can Save As elsewhere.
    /// Named by the rules every new note follows (`DocumentNaming`, as the Share extensions and
    /// iPhone do), written coordinated and exclusively, so a file that appears between the name
    /// check and the write is never replaced.
    @MainActor
    static func stageNote(text: String) throws -> URL {
        let directory = try stagingFolder()
        let url = try stageNote(text: text, in: directory)
        // Pruning reads and trashes files: off the main actor, and never a note open in a tab
        // (an open note's access date can look 7 days old; macOS updates it lazily).
        let open = openFileKeys().union([MacNoteLibrary.key(url)])
        Task.detached(priority: .utility) {
            pruneOldNotes(in: directory, skipping: open)
        }
        return url
    }

    /// Every file open in a tab or a document, as `MacNoteLibrary.key` paths. Main actor: the tab
    /// registry and the document controller live there.
    @MainActor
    static func openFileKeys() -> Set<String> {
        let tabURLs = EditorTabStore.allOpenTabs.compactMap(\.fileURL)
        let documentURLs = NSDocumentController.shared.documents.compactMap(\.fileURL)
        return Set((tabURLs + documentURLs).map(MacNoteLibrary.key))
    }

    static func stageNote(
        text: String,
        in directory: URL,
        write: @escaping SharedNoteWriter.ExclusiveWrite = SharedNoteWriter.writeExclusively
    ) throws -> URL {
        let data = MarkdownFileCodec.encode(text)
        let base = DocumentNaming.baseName(fromText: text) ?? DocumentNaming.untitledBaseName
        guard let url = SharedNotePickup.writeNew(data, base: base, in: directory, using: write) else {
            throw CocoaError(.fileWriteUnknown)
        }
        MacChangeMarks.records.noteWrite(data, to: url)
        return url
    }

    /// The app container's staging folder for New Lineform Note, made if missing. `stageNote`
    /// prunes it afterwards. Shared notes never come here: they are the writer's
    /// (`MacSharedNotePickup.keptNotesFolder`).
    static func stagingFolder() throws -> URL {
        let directory = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Lineform/ShortcutNotes", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Moves notes untouched (neither modified nor accessed) since `now - 7 days` to the Trash.
    /// Never a permanent delete: the access date is updated lazily, so a note still open, or one
    /// the writer closed without Save As, can look untouched. A note the Trash refuses stays, and
    /// so does one whose `MacNoteLibrary.key` is in `skipping` (open in a tab). Blocking I/O.
    nonisolated static func pruneOldNotes(
        in directory: URL,
        skipping open: Set<String> = [],
        now: Date = Date(),
        trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        let cutoff = now.addingTimeInterval(-7 * 24 * 60 * 60)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .contentAccessDateKey]
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for item in items where !open.contains(MacNoteLibrary.key(item)) {
            let values = try? item.resourceValues(forKeys: keys)
            let lastTouched = [values?.contentModificationDate, values?.contentAccessDate]
                .compactMap { $0 }
                .max()
            if let lastTouched, lastTouched < cutoff {
                try? trash(item)
            }
        }
    }
}
