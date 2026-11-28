import LineformCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Files › Workspace Folders, after "Sort folders by" (`read-mode-marks-and-folders.html`):
/// the switch (its explanation is VoiceOver's hint only, like every iPhone Settings row), then,
/// while it is on, one row per folder (its name, where it lives, a round ×) and Add Folder…,
/// which opens Apple's folder picker. Removing only stops showing a folder; its files are untouched.
struct WorkspaceFoldersRows: View {
    var files: FilesStore
    @State private var refusal: String?
    @Environment(\.wordMenuPalette) private var palette

    static var title: String { String(localized: "Workspace Folders") }
    /// The group's heading and its one drawn line (owner review B, 2026-11-27).
    static var groupTitle: String { String(localized: "Workspace") }
    static var caption: String {
        String(localized: "Add Dropbox or any other folder, on this iPhone or shared with others. Its notes show in Files beside your own.")
    }
    /// The switch's VoiceOver hint (no visible caption on iPhone).
    static var hint: String {
        String(localized: "Show folders from Dropbox, Working Copy, Nextcloud or a server connected in Files. Google Drive and OneDrive give single files only.")
    }
    static var addTitle: String { String(localized: "Add Folder…") }
    static var unavailableTitle: String { String(localized: "Unavailable") }
    static func removeLabel(_ name: String) -> String { String(localized: "Remove \(name)") }

    var body: some View {
        WordMenuToggleRow(
            title: Self.title,
            note: nil,
            hint: Self.hint,
            isOn: Binding(
                get: { files.showsWorkspaces },
                set: { files.setShowsWorkspaces($0) }
            )
        )
        .accessibilityIdentifier("settings.workspaceFolders")
        if files.showsWorkspaces {
            ForEach(files.workspaces, id: \.folder.id) { workspace in
                folderRow(workspace)
            }
            Button { presentFolderPicker() } label: {
                Text(Self.addTitle)
                    .foregroundStyle(palette.color(palette.blueText))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: WordMenuMetrics.minimumTarget, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous)
                            .fill(palette.color(palette.soft))
                    )
                    .contentShape(RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous))
            }
            .buttonStyle(WordMenuPressStyle())
            .accessibilityIdentifier("settings.addWorkspaceFolder")
            .alert(
                refusal ?? "",
                isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })
            ) {
                Button(String(localized: "OK"), role: .cancel) {}
            }
        }
    }

    /// Apple's folder picker, presented from the window's topmost controller. Not `.fileImporter`:
    /// the document screen already carries one (Reconnect), and SwiftUI then never presents a
    /// second, nested one — the button did nothing.
    private func presentFolderPicker() {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        guard var presenter = window?.rootViewController else { return }
        while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.allowsMultipleSelection = false
        let delegate = FolderPickerDelegate { url in Task { await add(url) } }
        FolderPickerDelegate.current = delegate
        picker.delegate = delegate
        presenter.present(picker, animated: true)
    }

    private func add(_ url: URL) async {
        if let refused = await files.addWorkspace(url) {
            refusal = refused.message
        } else {
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Added \(url.lastPathComponent)"))
        }
    }

    private func remove(_ workspace: PhoneWorkspace) {
        files.removeWorkspace(id: workspace.folder.id)
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Removed \(workspace.folder.name)"))
    }

    private func place(of workspace: PhoneWorkspace) -> String? {
        workspace.state == .unavailable ? Self.unavailableTitle : workspace.folder.location
    }

    private func folderRow(_ workspace: PhoneWorkspace) -> some View {
        let name = workspace.folder.name
        let place = place(of: workspace)
        return HStack(alignment: .center, spacing: 10) {
            // At large sizes the place wraps under the name instead of cutting it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(name).foregroundStyle(palette.color(palette.ink)).lineLimit(1)
                    if let place {
                        Text(place).font(.subheadline).foregroundStyle(palette.color(palette.secondary)).lineLimit(1)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(palette.color(palette.ink))
                    if let place {
                        Text(place).font(.subheadline).foregroundStyle(palette.color(palette.secondary))
                    }
                }
            }
            // The row reads as one element ("Notes, Dropbox"); × is its own button and also a
            // custom action here.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, place].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAction(named: Text(Self.removeLabel(name))) { remove(workspace) }
            Spacer(minLength: 8)
            Button {
                remove(workspace)
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.color(palette.secondary))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(palette.color(palette.field)))
                    .frame(width: WordMenuMetrics.minimumTarget, height: WordMenuMetrics.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(WordMenuPressStyle())
            .accessibilityLabel(Self.removeLabel(name))
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, minHeight: WordMenuMetrics.minimumTarget, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous)
                .fill(palette.color(palette.soft))
        )
    }
}

/// Holds the folder picker's callback while it is on screen (UIKit keeps its delegate weak).
@MainActor
private final class FolderPickerDelegate: NSObject, UIDocumentPickerDelegate {
    static var current: FolderPickerDelegate?
    private let onPick: (URL) -> Void

    init(onPick: @escaping (URL) -> Void) {
        self.onPick = onPick
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { onPick(url) }
        Self.current = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Self.current = nil
    }
}
