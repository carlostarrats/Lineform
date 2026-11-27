import Foundation

/// Apple's "last edited by" for a shared item (change-marks spec §2.5 B), where the sync service
/// fills it: `ubiquitousItemIsShared` and `ubiquitousSharedItemMostRecentEditorNameComponents`.
/// Empty means the most recent editor is the current user (tested on iCloud Drive, 2026-11-27).
///
/// Read off the main thread from a FRESH `URL` each time: resource values cache per `URL`
/// instance, the same trap as the live-reload stat rule. Never stored, never sent.
public enum SharedItemEditor {
    /// The other person's name when the file is shared and someone else edited it last; nil for
    /// "you", for an unshared file, and wherever the provider does not say.
    public static func otherEditorName(at url: URL) -> String? {
        let fresh = URL(fileURLWithPath: url.path)
        guard let values = try? fresh.resourceValues(forKeys: [
            .ubiquitousItemIsSharedKey, .ubiquitousSharedItemMostRecentEditorNameComponentsKey,
        ]), values.ubiquitousItemIsShared == true,
              let components = values.ubiquitousSharedItemMostRecentEditorNameComponents else { return nil }
        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// Whether `url` is an iCloud item whose bytes are not on this device (a placeholder), from a
    /// fresh `URL`. Reading its contents would start a download, which the dot never does.
    public static func isNotDownloaded(_ url: URL) -> Bool {
        let fresh = URL(fileURLWithPath: url.path)
        guard let values = try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true,
              let status = values.ubiquitousItemDownloadingStatus else { return false }
        return status == .notDownloaded
    }

    /// A placeholder's size and modification date from its iCloud metadata, on a fresh `URL`.
    public static func placeholderMetadata(_ url: URL) -> (size: Int64, date: Date?)? {
        let fresh = URL(fileURLWithPath: url.path)
        if let values = try? fresh.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
           let size = values.fileSize {
            return (Int64(size), values.contentModificationDate)
        }
        return FileMetadata.stat(url)
    }
}
