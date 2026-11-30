import Foundation

/// Where a Workspace Folder lives, in the words Files and Finder use: "Dropbox", "Google Drive",
/// "iCloud Drive", a server's or drive's name, or the local name the app passes ("This Mac").
/// Nil when nothing can be read. It never returns a path, a domain identifier or an account.
///
/// Confirmed on a Mac (2026-11-27): a folder in iCloud Drive reports
/// `ubiquitousItemContainerDisplayName` "iCloud Drive"; a folder on the startup disk reports
/// `volumeIsRootFileSystem`; another volume reports its `volumeLocalizedName`. File Provider
/// folders (Dropbox, Google Drive, OneDrive…) sit under `~/Library/CloudStorage/<Provider>-<account>`
/// and are named from that folder; no provider was installed on the test Mac, so that branch is
/// pinned by tests on the path only. On iPhone a provider's folder path names nothing reliable, so
/// it reads nil there unless it is iCloud Drive (to confirm on a device).
public enum WorkspaceLocationLabel {
    /// Provider folder names under `CloudStorage` that differ from how the provider writes its name.
    static let providerNames: [String: String] = [
        "GoogleDrive": "Google Drive",
        "OneDrive": "OneDrive",
        "Dropbox": "Dropbox",
        "Box": "Box",
    ]

    /// The label from what was read about the folder. `localName` is the platform's word for "on
    /// this device's own disk" (the Mac passes "This Mac"; the iPhone passes nil).
    public static func label(
        path: String,
        containerDisplayName: String?,
        volumeName: String?,
        isRootVolume: Bool?,
        localName: String?
    ) -> String? {
        let components = path.split(separator: "/").map(String.init)
        if let index = components.firstIndex(of: "CloudStorage"), index > 0, components[index - 1] == "Library",
           index + 1 < components.count {
            let folder = components[index + 1]
            let provider = folder.split(separator: "-", maxSplits: 1).first.map(String.init) ?? folder
            if !provider.isEmpty { return providerNames[provider] ?? provider }
        }
        if let containerDisplayName, !containerDisplayName.isEmpty { return containerDisplayName }
        if components.first == "Volumes", isRootVolume != true {
            if let volumeName, !volumeName.isEmpty { return volumeName }
            if components.count > 1 { return components[1] }
        }
        if isRootVolume == true { return localName }
        return nil
    }

    /// Reads the folder's resource values (a fresh URL, so nothing cached) and labels it.
    public static func label(for url: URL, localName: String?) -> String? {
        let fresh = URL(fileURLWithPath: url.path, isDirectory: true)
        let values = try? fresh.resourceValues(forKeys: [
            .ubiquitousItemContainerDisplayNameKey, .volumeLocalizedNameKey, .volumeIsRootFileSystemKey,
        ])
        return label(
            path: fresh.standardizedFileURL.path,
            containerDisplayName: values?.ubiquitousItemContainerDisplayName,
            volumeName: values?.volumeLocalizedName,
            isRootVolume: values?.volumeIsRootFileSystem,
            localName: localName
        )
    }
}
