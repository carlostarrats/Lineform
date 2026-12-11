import Foundation
import LineformCore

// The Mac's note library for Shortcuts, Siri and Spotlight (small-builds spec §2.3): a Lineform
// note is a Markdown or text file in one of the roots the Files sidebar shows — the Lineform iCloud
// folder and every Workspace Folder while Settings › Workspace Folders is on — or in the folder
// that keeps notes shared while iCloud was off (`MacSharedNotePickup.keptNotesFolder`; not in the
// sidebar, so Find Notes, Open Note and Spotlight are how the writer gets back to them). Never a staged
// Shortcut note (`Application Support/Lineform/ShortcutNotes/`), never a file outside the roots.
//
// A note's id is its root plus the path inside it, as on iPhone: "icloud:Folder/Note.md" or
// "workspace-<UUID>:Note.md", where the UUID is the workspace's stable id (`WorkspaceFolder.id`),
// so an id keeps pointing at the right folder when folders are added, removed, renamed or moved.
//
// Plain file reads, called off the main thread. Workspace security scopes are taken when the
// library is opened for an action (`MacNoteLibrary.open`) and given back when it ends; the sidebar
// holds its own for as long as a window shows it.

/// One note as the library found it.
struct MacNote: Equatable, Sendable {
    var entity: LineformNoteEntity
    var url: URL
    var modifiedAt: Date?
}

struct MacNoteLibrary: Sendable {
    struct Root: Equatable, Sendable {
        /// "icloud" or "workspace-<UUID>".
        var id: String
        var folder: URL
        /// A Workspace Folder's name (nil for iCloud).
        var name: String?
    }

    typealias Scanner = @Sendable (URL) -> [OutlineFileTreeItem]

    static let iCloudRootID = "icloud"

    static func workspaceRootID(_ id: UUID) -> String { "workspace-\(id.uuidString)" }

    static let sharedNotesRootID = "shared"

    /// Never listed, whatever Show Hidden Folders says.
    static let excludedDirectoryNames: Set<String> = [".Trash"]

    /// The scan the sidebar's tree uses, with iCloud placeholders under their real names.
    static let liveScanner: Scanner = { url in
        OutlineFileScanner.items(
            in: url, showsHidden: false, sortOrder: .dateModified,
            includesICloudPlaceholders: true, alsoExcluding: excludedDirectoryNames
        )
    }

    /// Where New Lineform Note stages its notes: never a note.
    static var stagedNotesFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Lineform/ShortcutNotes", isDirectory: true)
    }

    var roots: [Root]
    /// Folders inside a root that never hold notes (the staged Shortcut notes).
    var excludedFolders: [URL] = []
    var scanner: Scanner = MacNoteLibrary.liveScanner

    // MARK: Opening

    /// The library for one action, with its workspace scopes taken. Call `close()` when the action
    /// is done (the scopes are given back).
    final class Access: @unchecked Sendable {
        let library: MacNoteLibrary
        private let scoped: [URL]
        private var isClosed = false
        private let lock = NSLock()

        init(library: MacNoteLibrary, scoped: [URL]) {
            self.library = library
            self.scoped = scoped
        }

        func close() {
            lock.lock()
            defer { lock.unlock() }
            guard !isClosed else { return }
            isClosed = true
            for url in scoped { url.stopAccessingSecurityScopedResource() }
        }

        deinit { close() }
    }

    /// The roots now: the iCloud folder when the container resolves (never in Debug, which has no
    /// iCloud entitlement), then each Workspace Folder whose bookmark resolves, while the switch is
    /// on. A bookmark that does not resolve (a removed drive, a folder gone) gives that workspace
    /// no notes. Runs off the main thread (the iCloud lookup can block).
    static func open(
        defaults: UserDefaults = .standard,
        iCloudFolder: @Sendable () -> URL? = { OutlineFileBrowserStore.lineformICloudDocumentsURL(fileManager: .default) },
        resolveBookmark: @Sendable (Data) -> URL? = { OutlineFileBrowserStore.resolveWorkspaceBookmark($0)?.url },
        sharedNotesFolder: @Sendable () -> URL? = { MacSharedNotePickup.keptNotesFolder }
    ) -> Access {
        var roots: [Root] = []
        var scoped: [URL] = []
        if let iCloud = iCloudFolder() {
            roots.append(Root(id: iCloudRootID, folder: iCloud))
        }
        let workspaces = WorkspaceFolderList.isEnabled(in: defaults) ? WorkspaceFolderList.load(from: defaults).folders : []
        for workspace in workspaces {
            guard let url = resolveBookmark(workspace.bookmark) else { continue }
            guard !roots.contains(where: { key($0.folder) == key(url) }) else { continue }
            if url.startAccessingSecurityScopedResource() { scoped.append(url) }
            roots.append(Root(id: workspaceRootID(workspace.id), folder: url,
                              name: workspace.name.isEmpty ? url.lastPathComponent : workspace.name))
        }
        // Last, and only when no other root already holds it.
        if let shared = sharedNotesFolder(), FileManager.default.fileExists(atPath: shared.path),
           !roots.contains(where: { key(shared) == key($0.folder) || key(shared).hasPrefix(key($0.folder) + "/") }) {
            roots.append(Root(id: sharedNotesRootID, folder: shared, name: shared.lastPathComponent))
        }
        let library = MacNoteLibrary(roots: roots, excludedFolders: [stagedNotesFolder].compactMap { $0 })
        return Access(library: library, scoped: scoped)
    }

    /// `open` off the main thread, for an intent.
    static func openForAction() async -> Access {
        await Task.detached { MacNoteLibrary.open() }.value
    }

    // MARK: Notes

    /// Every note, most recently changed first (then by name).
    func notes() -> [MacNote] {
        var found: [MacNote] = []
        for root in roots {
            func walk(_ items: [OutlineFileTreeItem]) {
                for item in items {
                    if item.isDirectory {
                        walk(item.children)
                    } else if !isExcluded(item.url), let entity = entity(for: item.url, in: root) {
                        found.append(MacNote(entity: entity, url: item.url, modifiedAt: item.modifiedAt))
                    }
                }
            }
            walk(scanner(root.folder))
        }
        return found.sorted { lhs, rhs in
            switch (lhs.modifiedAt, rhs.modifiedAt) {
            case let (l?, r?) where l != r: return l > r
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.entity.title.localizedStandardCompare(rhs.entity.title) == .orderedAscending
            }
        }
    }

    /// The entity for a file inside `root`, or nil for a file that is not a note.
    func entity(for url: URL, in root: Root) -> LineformNoteEntity? {
        let rootPath = Self.key(root.folder)
        let path = Self.key(url)
        guard path.hasPrefix(rootPath + "/") else { return nil }
        let relative = String(path.dropFirst(rootPath.count + 1))
        guard OutlineFileScanner.supportedFileExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        return LineformNoteEntity(
            id: "\(root.id):\(relative)",
            title: url.deletingPathExtension().lastPathComponent,
            locationName: root.id == Self.iCloudRootID ? nil : root.name
        )
    }

    /// The file an id names, when it is still there (or iCloud still has it as a placeholder). An
    /// id that leaves its root (`..`), names no root (a removed workspace, iCloud signed out), is
    /// empty, is a staged note or is not a note resolves to nothing.
    func url(forID id: String) -> URL? {
        guard let colon = id.firstIndex(of: ":"),
              let root = roots.first(where: { $0.id == String(id[..<colon]) })
        else { return nil }
        let relative = String(id[id.index(after: colon)...])
        let components = relative.split(separator: "/", omittingEmptySubsequences: false)
        guard !relative.isEmpty,
              !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else { return nil }
        let url = components.reduce(root.folder) { $0.appendingPathComponent(String($1)) }
        guard entity(for: url, in: root) != nil, !isExcluded(url) else { return nil }
        let manager = FileManager.default
        let stub = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        guard manager.fileExists(atPath: url.path) || manager.fileExists(atPath: stub.path) else { return nil }
        return url
    }

    func entity(forID id: String) -> LineformNoteEntity? {
        guard let url = url(forID: id), let root = root(containing: url) else { return nil }
        return entity(for: url, in: root)
    }

    /// The notes whose name matches `query` (literal, case- and diacritic-insensitive, as Search),
    /// then — with `searchingContents` — the ones whose text does. An empty query is every note.
    /// `contents` reads a note's text the way cross-file search does (no download, nothing over
    /// 1 MB); `overrides` (keyed by `FileIdentity.key`) stands in for it, for open tabs.
    func find(
        _ query: String,
        searchingContents: Bool,
        overrides: [String: String] = [:],
        contents: (URL) -> String? = { CrossFileSearchFileReader().readSearchableText(at: $0) }
    ) -> [MacNote] {
        let all = notes()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        func matches(_ text: String) -> Bool { !EditorSearchResolver.matches(in: text, query: trimmed).isEmpty }
        let byName = all.filter { matches($0.entity.title) }
            .sorted { $0.entity.title.localizedStandardCompare($1.entity.title) == .orderedAscending }
        guard searchingContents else { return byName }
        let named = Set(byName.map(\.entity.id))
        let byContents = all.filter { note in
            guard !named.contains(note.entity.id) else { return false }
            guard let text = overrides[FileIdentity.key(for: note.url)] ?? contents(note.url) else { return false }
            return matches(text)
        }
        return byName + byContents
    }

    private func root(containing url: URL) -> Root? {
        let path = Self.key(url)
        return roots.first { path.hasPrefix(Self.key($0.folder) + "/") }
    }

    private func isExcluded(_ url: URL) -> Bool {
        let path = Self.key(url)
        return excludedFolders.contains { path == Self.key($0) || path.hasPrefix(Self.key($0) + "/") }
    }

    /// A path compared through resolved symlinks (`/var` and `/private/var` are one place).
    static func key(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
