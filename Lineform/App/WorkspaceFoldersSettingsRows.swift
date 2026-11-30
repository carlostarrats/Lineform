import AppKit
import SwiftUI
import LineformCore

/// Settings › Workspace Folders: the switch, one row per folder ("Notes · Dropbox", ×) and
/// Add Folder…. Reads and writes the shared list (`WorkspaceFolderList`) and switch in defaults,
/// then tells every window (`workspaceFoldersChanged`); each window's `OutlineFileBrowserStore`
/// resolves the bookmarks and holds its own scopes. Nothing here resolves a bookmark for access
/// or scans a folder.
@MainActor
final class WorkspaceFoldersSettingsModel: ObservableObject {
    @Published private(set) var folders: [WorkspaceFolder] = []
    @Published var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled, !isReloading else { return }
            defaults.set(isEnabled, forKey: LineformSettingKeys.showWorkspaceFolders)
            LineformAppNotification.workspaceFoldersChanged.post()
        }
    }
    /// Folders whose bookmark no longer resolves (the drive is unplugged, the folder is gone).
    @Published private(set) var unavailableIDs: Set<UUID> = []

    private let defaults: UserDefaults
    /// True while `reload()` mirrors a change made elsewhere, so it is not written back or posted.
    private var isReloading = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Never a plain assignment: the didSet would post a change nobody made.
        _isEnabled = Published(initialValue: WorkspaceFolderList.isEnabled(in: defaults))
        reload()
    }

    func reload() {
        let list = WorkspaceFolderList.load(from: defaults).folders
        folders = list
        unavailableIDs = Set(list.filter { OutlineFileBrowserStore.resolveWorkspaceBookmark($0.bookmark) == nil }.map(\.id))
        let enabled = WorkspaceFolderList.isEnabled(in: defaults)
        if enabled != isEnabled {
            isReloading = true
            isEnabled = enabled
            isReloading = false
        }
    }

    func addFolder() {
        OutlineFileBrowserStore.presentAddWorkspaceFolderPanel(defaults: defaults) { [weak self] _ in
            self?.reload()
        }
    }

    func remove(_ folder: WorkspaceFolder) {
        OutlineFileBrowserStore.removeWorkspaceFolder(id: folder.id, defaults: defaults)
        reload()
    }
}

struct WorkspaceFoldersSettingsRows: View {
    @ObservedObject var model: WorkspaceFoldersSettingsModel
    /// THREADED from the theme (never `@Environment(\.colorScheme)`).
    var usesDarkChrome: Bool

    static let title = String(localized: "Workspace Folders")
    static let note = String(localized: "Add Dropbox or any other folder, on this Mac or shared with others. Its notes show in the sidebar beside your own.")
    static let addTitle = String(localized: "Add Folder…")
    static let unavailableTitle = String(localized: "Unavailable")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switchRow
            if model.isEnabled {
                ForEach(model.folders) { folder in
                    folderRow(folder)
                }
                Button(Self.addTitle) { model.addFolder() }
                    .buttonStyle(.link)
                    .font(.system(size: 13))
                    .padding(.top, 10)
                    .background(CursorRectView(cursor: .arrow))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: LineformAppNotification.workspaceFoldersChanged.name)) { _ in
            model.reload()
        }
    }

    private var switchRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(Self.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome))
                Text(Self.note)
                    .font(.system(size: 11))
                    .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)

            Toggle(Self.title, isOn: $model.isEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .background(CursorRectView(cursor: .arrow))
        .accessibilityElement(children: .combine)
    }

    private func folderRow(_ folder: WorkspaceFolder) -> some View {
        let place = model.unavailableIDs.contains(folder.id) ? Self.unavailableTitle : folder.location
        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                Text(folder.name)
                    .foregroundStyle(MuseModalChrome.primaryTextColor(usesDarkChrome: usesDarkChrome))
                if let place {
                    Text(verbatim: " · " + place)
                        .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .truncationMode(.middle)

            Spacer(minLength: 12)

            Button {
                model.remove(folder)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(MuseModalChrome.secondaryTextColor(usesDarkChrome: usesDarkChrome))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Remove \(folder.name)"))
        }
        .padding(.top, 10)
        .background(CursorRectView(cursor: .arrow))
        // One element per folder; removing is a named action, never the row's default action.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([folder.name, place].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAction(named: String(localized: "Remove \(folder.name)")) { model.remove(folder) }
    }
}
