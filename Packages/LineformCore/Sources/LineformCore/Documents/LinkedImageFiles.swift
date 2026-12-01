import Foundation

/// The picture files Convert to Linked Images wrote into `images/`, kept in step with the note's
/// Undo: Undo takes them away (into a holding folder in the app's temporary folder) together with
/// the text, and Redo puts them back. Register it inside the SAME undo group as the text edit, so
/// one ⌘Z / one shake restores both.
///
/// Never overwrites: a file whose place has been taken in the meantime (another file with that
/// name) is left where it is, and a file that is already gone is skipped.
public final class LinkedImageFiles: @unchecked Sendable {
    /// Where each file belongs.
    public let files: [URL]
    /// The `images/` folder Convert itself created (nil when it was already there): Undo removes
    /// it again once it is empty.
    public let createdFolder: URL?
    private let holding: URL
    private let fileManager: FileManager

    public init(files: [URL], createdFolder: URL? = nil, fileManager: FileManager = .default) {
        self.files = files
        self.createdFolder = createdFolder
        self.fileManager = fileManager
        holding = fileManager.temporaryDirectory
            .appendingPathComponent("LinkedImageFilesUndo", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    /// Registers "take the files away" as part of the current undo group. The undo manager does
    /// not retain its targets, so it is its own target and the action holds this object.
    public func registerUndo(with undoManager: UndoManager) {
        undoManager.registerUndo(withTarget: undoManager) { [self] manager in
            takeAway()
            registerRedo(with: manager)
        }
    }

    private func registerRedo(with undoManager: UndoManager) {
        undoManager.registerUndo(withTarget: undoManager) { [self] manager in
            putBack()
            registerUndo(with: manager)
        }
    }

    /// Deletes the files and the folder Convert created (if empty): the note was not changed after
    /// all, so nothing it wrote is left behind.
    public func discard() {
        for file in files { try? fileManager.removeItem(at: file) }
        if let createdFolder, (try? fileManager.contentsOfDirectory(atPath: createdFolder.path))?.isEmpty == true {
            try? fileManager.removeItem(at: createdFolder)
        }
    }

    /// The held copy of the file at `index` (each file keeps its name in its own slot).
    func heldURL(at index: Int) -> URL {
        holding.appendingPathComponent(String(index), isDirectory: true)
            .appendingPathComponent(files[index].lastPathComponent)
    }

    /// Moves every file into the holding folder (Undo).
    func takeAway() {
        for index in files.indices {
            let held = heldURL(at: index)
            guard fileManager.fileExists(atPath: files[index].path) else { continue }
            try? fileManager.createDirectory(at: held.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileManager.moveItem(at: files[index], to: held)
        }
        if let createdFolder, (try? fileManager.contentsOfDirectory(atPath: createdFolder.path))?.isEmpty == true {
            try? fileManager.removeItem(at: createdFolder)
        }
    }

    /// Moves every held file back to its place (Redo), never over another file.
    func putBack() {
        for index in files.indices {
            let held = heldURL(at: index)
            guard fileManager.fileExists(atPath: held.path), !fileManager.fileExists(atPath: files[index].path) else { continue }
            try? fileManager.createDirectory(at: files[index].deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fileManager.moveItem(at: held, to: files[index])
        }
    }
}
