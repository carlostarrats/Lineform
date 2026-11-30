import Foundation

/// One folder the writer added under Settings › Files › Workspace Folders.
///
/// `id` is made when the folder is added and never changes, so the folder's root, its cached
/// tree, its collapse state and its App Intents ids survive a rename or move in Finder or Files.
/// `bookmark` is the platform's bookmark (security-scoped on the Mac, plain on iPhone); the list
/// never resolves it. `name` and `location` are what the row shows until the bookmark resolves.
public struct WorkspaceFolder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var bookmark: Data
    public var name: String
    /// Where the folder lives ("Dropbox", "iCloud Drive", a server's name), or nil when nothing
    /// could be read. Never a path (`WorkspaceLocationLabel`).
    public var location: String?

    public init(id: UUID = UUID(), bookmark: Data, name: String, location: String? = nil) {
        self.id = id
        self.bookmark = bookmark
        self.name = name
        self.location = location
    }
}

/// The ordered list of Workspace Folders both apps keep, per device, under one key.
///
/// Pure: no AppKit or UIKit, and it never resolves a bookmark or touches a folder. The apps own
/// the bookmarks, the held security scopes, the watchers and the scans; this decides what may be
/// added, keeps the order (the order the folders were added), and reads and writes the list.
public struct WorkspaceFolderList: Equatable, Sendable {
    public private(set) var folders: [WorkspaceFolder]

    public init(folders: [WorkspaceFolder] = []) {
        self.folders = folders
    }

    /// Why a folder was not added. Each names the folder the writer already sees in Files.
    public enum Refusal: Error, Equatable, Sendable {
        /// The folder is already a workspace, is inside one, or holds one (the workspace's name), or
        /// is inside one of Lineform's own folders.
        case alreadyInside(String)
        /// The folder IS one of Lineform's own folders (its iCloud folder, or On My iPhone ›
        /// Lineform), or holds one: it already shows as its own root.
        case alreadyShown(String)
        /// The folder could not be bookmarked (the system refused access), so it cannot be kept.
        case unreadable(String)

        /// The one line the picker's answer shows.
        public var message: String {
            switch self {
            case .alreadyInside(let name):
                String(localized: "This folder is already inside “\(name)”.", bundle: .module)
            case .alreadyShown(let name):
                String(localized: "“\(name)” already shows in Files.", bundle: .module)
            case .unreadable(let name):
                String(localized: "Lineform can’t keep access to “\(name)”.", bundle: .module)
            }
        }
    }

    /// A folder that already shows in Files, by the name Files gives it.
    public struct ShownFolder: Sendable {
        public var name: String
        public var url: URL
        public init(name: String, url: URL) {
            self.name = name
            self.url = url
        }
    }

    /// Whether `candidate` may be added. `existing` are the current workspaces (resolved), `own`
    /// are Lineform's own folders (its iCloud folder, the on-device folder). Paths are compared
    /// through `FileIdentity.key` (symlinks, case, `/private`) and on a COMPONENT boundary, so
    /// `/a/Notes 2` is never "inside" `/a/Notes`. Nil means it may be added.
    public static func refusal(
        adding candidate: URL,
        existing: [ShownFolder],
        own: [ShownFolder]
    ) -> Refusal? {
        let key = FileIdentity.key(for: candidate)
        for folder in own {
            let ownKey = FileIdentity.key(for: folder.url)
            if key == ownKey || isInside(ownKey, key) { return .alreadyShown(folder.name) }
            if isInside(key, ownKey) { return .alreadyInside(folder.name) }
        }
        for folder in existing {
            let existingKey = FileIdentity.key(for: folder.url)
            if key == existingKey || isInside(key, existingKey) || isInside(existingKey, key) {
                return .alreadyInside(folder.name)
            }
        }
        return nil
    }

    /// Whether the path `inner` is strictly inside the folder path `outer`.
    public static func isInside(_ inner: String, _ outer: String) -> Bool {
        let folder = outer.hasSuffix("/") ? outer : outer + "/"
        return inner.hasPrefix(folder) && inner.count > folder.count
    }

    public mutating func append(_ folder: WorkspaceFolder) {
        guard !folders.contains(where: { $0.id == folder.id }) else { return }
        folders.append(folder)
    }

    /// Removes the folder with `id` and returns it. Nothing on disk changes.
    @discardableResult
    public mutating func remove(id: UUID) -> WorkspaceFolder? {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return nil }
        return folders.remove(at: index)
    }

    /// Replaces the stored folder with the same id (a refreshed stale bookmark, a new name after a
    /// rename). An unknown id changes nothing.
    public mutating func update(_ folder: WorkspaceFolder) {
        guard let index = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[index] = folder
    }

    // MARK: - Persistence

    /// The list as stored, or an empty list. A value that does not decode reads as empty and is
    /// left in place (never overwritten by a read).
    public static func load(from defaults: UserDefaults) -> WorkspaceFolderList {
        guard let data = defaults.data(forKey: LineformSettingKeys.workspaceFolders),
              let folders = try? JSONDecoder().decode([WorkspaceFolder].self, from: data)
        else { return WorkspaceFolderList() }
        return WorkspaceFolderList(folders: folders)
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(folders) else { return }
        defaults.set(data, forKey: LineformSettingKeys.workspaceFolders)
    }

    /// The defaults key of one workspace's cached tree, keyed by its id (never its path).
    public static func snapshotKey(for id: UUID) -> String {
        LineformSettingKeys.workspaceSnapshot + "." + id.uuidString
    }

    /// The Workspace Folders switch, off unless the writer (or the migration) turned it on.
    public static func isEnabled(in defaults: UserDefaults) -> Bool {
        LineformSettingKeys.bool(
            LineformSettingKeys.showWorkspaceFolders,
            default: LineformSettingKeys.Defaults.showWorkspaceFolders,
            in: defaults
        )
    }

    /// The one-time move from the single workspace (`Lineform.outline.workspaceBookmark`) to the
    /// list. Runs once per device (a flag), and only while no list is stored. When the old
    /// bookmark exists it becomes the first workspace, with its cached tree copied under the new
    /// id, and the switch is stored ON so the writer keeps seeing the folder they had. With no
    /// bookmark the switch is left alone (off by default). The old keys are READ, never removed,
    /// so an older build still finds its folder. Sort needs nothing: one sort already serves
    /// every root.
    ///
    /// `name` names the old bookmark's folder (the app resolves it with its own options); nil
    /// keeps "Workspace" until the bookmark next resolves.
    @discardableResult
    public static func migrateIfNeeded(
        in defaults: UserDefaults,
        name: (Data) -> String? = { _ in nil }
    ) -> WorkspaceFolder? {
        guard !defaults.bool(forKey: LineformSettingKeys.workspaceFoldersMigrated) else { return nil }
        defaults.set(true, forKey: LineformSettingKeys.workspaceFoldersMigrated)
        guard defaults.data(forKey: LineformSettingKeys.workspaceFolders) == nil,
              let bookmark = defaults.data(forKey: LineformSettingKeys.workspaceBookmark)
        else { return nil }
        let folder = WorkspaceFolder(
            bookmark: bookmark,
            name: name(bookmark) ?? String(localized: "Workspace", bundle: .module)
        )
        WorkspaceFolderList(folders: [folder]).save(to: defaults)
        if let snapshot = defaults.data(forKey: LineformSettingKeys.workspaceSnapshot) {
            defaults.set(snapshot, forKey: snapshotKey(for: folder.id))
        }
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        return folder
    }
}
