import Foundation

/// Why a shared note could not be saved. `reason` is the one line the Share extension's
/// "Couldn't save" box shows.
public enum SharedNoteError: Error, Equatable, Sendable {
    /// The text has nothing but whitespace: no note is made.
    case emptyText
    /// A shared file is not text Lineform can read (not UTF-8 or UTF-16).
    case unreadableFile
    /// The share held nothing the extension could load.
    case nothingToSave
    /// Neither the iCloud folder nor the app group's folder could be reached.
    case noFolder
    /// The disk is full.
    case outOfSpace
    /// Any other write failure.
    case writeFailed

    /// One line for the failure box.
    public var reason: String {
        switch self {
        case .emptyText:
            return String(localized: "There's no text to save.", bundle: .module)
        case .unreadableFile:
            return String(localized: "That file isn't text Lineform can open.", bundle: .module)
        case .nothingToSave:
            return String(localized: "There's nothing here Lineform can save.", bundle: .module)
        case .noFolder:
            return String(localized: "Lineform's notes folder isn't available.", bundle: .module)
        case .outOfSpace:
            return String(localized: "There isn't enough storage space.", bundle: .module)
        case .writeFailed:
            return String(localized: "The note couldn't be written to disk.", bundle: .module)
        }
    }
}

/// Where the Share extensions put a note and where the apps pick it up.
public enum SharedNoteLocations {
    /// The app group both an app and its Share extension carry. The Mac uses the team-prefixed
    /// form its App ID and profiles already hold; the iPhone the `group.` form.
    public static var appGroupIdentifier: String {
        #if os(macOS)
        return "TV4QZT7A7X.com.lineform.app"
        #else
        return "group.com.lineform.app"
        #endif
    }

    /// The folder inside the app group that holds notes waiting for the app.
    public static let sharedNotesFolderName = "Shared Notes"

    /// The hidden folder inside `Shared Notes/` that holds the change-mark ledger.
    static let ledgerFolderName = ".marks"

    /// `<app group>/Shared Notes`, or nil when the process has no app group entitlement.
    public static func sharedNotesFolder(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent(sharedNotesFolderName, isDirectory: true)
    }
}

/// Saves text shared from another app (a Share extension) as a new Lineform note.
///
/// - **Folder.** Lineform's iCloud folder (`iCloud.com.lineform.app/Documents`, the
///   `DocumentFolderResolver` folder) when iCloud is available to the process; otherwise the app
///   group's `Shared Notes/` folder, which the app empties the next time it becomes active.
/// - **Name.** From the first line, by the rules every new note follows (`AutosavePlanner`,
///   `DocumentNaming`), unique in the folder (an iCloud placeholder counts under its real name).
/// - **Never overwrites.** The write is coordinated and exclusive (`.withoutOverwriting`); a name
///   taken at the last moment is retried with the next free name.
/// - **Bytes.** The text's exact UTF-8 (`MarkdownFileCodec.encode`): a BOM and CRLF line endings
///   stay as received.
///
/// Blocking file I/O, and the live iCloud lookup blocks too: call it off the main thread.
public struct SharedNoteWriter: Sendable {
    /// Where a note went.
    public enum Destination: Equatable, Sendable {
        /// Lineform's iCloud folder: the note is in place, nothing more to do.
        case iCloud
        /// The app group's `Shared Notes/`: the app moves it on next activation.
        case sharedNotes
    }

    /// A saved note.
    public struct Saved: Equatable, Sendable {
        public let url: URL
        public let destination: Destination
        /// The bytes written, for the change-mark record.
        public let data: Data
    }

    /// Writes `data` to a new file at `url`, throwing `CocoaError(.fileWriteFileExists)` instead
    /// of replacing a file already there. Tests inject last-moment collisions and failures.
    public typealias ExclusiveWrite = @Sendable (_ data: Data, _ url: URL) throws -> Void

    /// How many names are tried before giving up.
    static let maximumAttempts = 20

    private let iCloudFolder: @Sendable () -> URL?
    private let sharedNotesFolder: @Sendable () -> URL?
    private let write: ExclusiveWrite

    /// - Parameters:
    ///   - iCloudFolder: Lineform's iCloud `Documents` folder, or nil when iCloud is unavailable.
    ///   - sharedNotesFolder: the app group's `Shared Notes/` folder, or nil without an app group.
    ///   - write: the exclusive write (the real one by default).
    public init(
        iCloudFolder: @escaping @Sendable () -> URL?,
        sharedNotesFolder: @escaping @Sendable () -> URL?,
        write: @escaping ExclusiveWrite = SharedNoteWriter.writeExclusively
    ) {
        self.iCloudFolder = iCloudFolder
        self.sharedNotesFolder = sharedNotesFolder
        self.write = write
    }

    /// The writer a Share extension uses: the iCloud container (nil in Debug, which carries no
    /// iCloud entitlement) and the platform's app group.
    public static func live() -> SharedNoteWriter {
        SharedNoteWriter(
            iCloudFolder: {
                FileManager.default.url(forUbiquityContainerIdentifier: DocumentFolderResolver.containerIdentifier)?
                    .appendingPathComponent("Documents", isDirectory: true)
            },
            sharedNotesFolder: { SharedNoteLocations.sharedNotesFolder() }
        )
    }

    /// Saves `text` as a new note and returns where it went. Throws `SharedNoteError`.
    public func save(_ text: String) throws -> Saved {
        guard text.contains(where: { !$0.isWhitespace }) else { throw SharedNoteError.emptyText }
        let candidates: [(URL, Destination)] = [
            iCloudFolder().map { ($0, .iCloud) },
            sharedNotesFolder().map { ($0, .sharedNotes) },
        ].compactMap { $0 }
        guard let (folder, destination) = candidates.first(where: { Self.prepareFolder($0.0) }) else {
            throw SharedNoteError.noFolder
        }
        let data = MarkdownFileCodec.encode(text)
        var taken: Set<String> = []
        for _ in 0..<Self.maximumAttempts {
            var planner = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
            guard case .create(let fileName) = planner.textChanged(
                text, existingNames: Self.existingNames(in: folder).union(taken)
            ) else { throw SharedNoteError.emptyText }
            let url = folder.appendingPathComponent(fileName, isDirectory: false)
            switch Self.coordinatedWrite(data, to: url, using: write) {
            case .written:
                return Saved(url: url, destination: destination, data: data)
            case .fileExists:
                taken.insert(fileName)
            case .failed(let error):
                throw error
            }
        }
        throw SharedNoteError.writeFailed
    }

    // MARK: - Shared input

    /// The note for a web link shared on its own: the page title as a heading (when the sharing
    /// app gives one that is not just the link again) and the link on its own line.
    public static func noteText(forLink link: URL, title: String?) -> String {
        let address = link.absoluteString
        let heading = title?
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let heading, !heading.isEmpty, heading != address else { return address + "\n" }
        return "# \(heading)\n\n\(address)\n"
    }

    /// The text of a shared `.md`, `.markdown` or `.txt` file's bytes: UTF-8 exactly as stored
    /// (`MarkdownFileCodec`: a BOM and CRLF stay), or UTF-16 when the file starts with a UTF-16
    /// byte-order mark. Throws `.unreadableFile` otherwise.
    public static func text(ofFileData data: Data) throws -> String {
        if let text = MarkdownFileCodec.decode(data) { return text }
        let head = [UInt8](data.prefix(2))
        if head == [0xFF, 0xFE] || head == [0xFE, 0xFF], let text = String(data: data, encoding: .utf16) {
            return text
        }
        throw SharedNoteError.unreadableFile
    }

    // MARK: - Writing

    enum WriteOutcome {
        case written
        case fileExists
        case failed(SharedNoteError)
    }

    /// The real exclusive write: `.withoutOverwriting` creates the file exclusively, so a file
    /// that appeared at the last moment is never replaced.
    public static let writeExclusively: ExclusiveWrite = { data, url in
        try data.write(to: url, options: .withoutOverwriting)
    }

    /// A coordinated, never-replacing write of `data` to `url`.
    static func coordinatedWrite(_ data: Data, to url: URL, using write: ExclusiveWrite) -> WriteOutcome {
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
            do { try write(data, url) } catch { writeError = error }
        }
        if let error = writeError as? CocoaError, error.code == .fileWriteFileExists { return .fileExists }
        if let error = writeError ?? coordinationError {
            if let cocoa = error as? CocoaError, cocoa.code == .fileWriteOutOfSpace { return .failed(.outOfSpace) }
            let posix = (error as NSError).underlyingErrors.first as NSError?
            if posix?.domain == NSPOSIXErrorDomain, posix?.code == Int(ENOSPC) { return .failed(.outOfSpace) }
            return .failed(.writeFailed)
        }
        return .written
    }

    /// Makes `folder` if it is missing. False when it cannot be made.
    static func prepareFolder(_ folder: URL) -> Bool {
        (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
    }

    /// The file names in `folder`, an iCloud placeholder counted under its real name.
    static func existingNames(in folder: URL) -> Set<String> {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(entries.compactMap(OutlineFileScanner.realName(ofEntry:)))
    }
}

/// The apps' half: moves the notes a Share extension left in the app group's `Shared Notes/`
/// into a folder of the app's, never overwriting, and deleting each source only after its copy
/// is safely written.
public enum SharedNotePickup {
    /// One note moved.
    public struct Moved: Equatable, Sendable {
        public let url: URL
        public let data: Data
    }

    /// The notes waiting in `source` (visible `.md` files; the hidden ledger is skipped), oldest
    /// first.
    public static func waitingNotes(in source: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .creationDateKey]
        let items = (try? FileManager.default.contentsOfDirectory(
            at: source, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []
        return items
            .filter { $0.pathExtension.lowercased() == "md" }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return a == b ? $0.lastPathComponent < $1.lastPathComponent : a < b
            }
    }

    /// Moves every waiting note from `source` into `destination`, named from its text again by the
    /// rules every new note follows (`DocumentNaming`, the next free name: "Notes 2.md"), not from
    /// the name it waited under, which may already carry a number ("Notes 2" → "Notes 2 2"). A
    /// note whose bytes are not text keeps its waiting name. Each note is read and written coordinated, never over an existing
    /// file, and its source is deleted only after the write succeeded; a note that could not be
    /// read or written stays where it is for the next try. Blocking I/O: call it off main.
    public static func moveAll(
        from source: URL,
        into destination: URL,
        write: @escaping SharedNoteWriter.ExclusiveWrite = SharedNoteWriter.writeExclusively
    ) -> [Moved] {
        let notes = waitingNotes(in: source)
        guard !notes.isEmpty, SharedNoteWriter.prepareFolder(destination) else { return [] }
        var moved: [Moved] = []
        for note in notes {
            guard let data = CoordinatedFileAccess.read(note) else { continue }
            let base = (try? SharedNoteWriter.text(ofFileData: data)).flatMap(DocumentNaming.baseName(fromText:))
                ?? (note.lastPathComponent as NSString).deletingPathExtension
            guard let url = writeNew(data, base: base, in: destination, using: write) else { continue }
            moved.append(Moved(url: url, data: data))
            CoordinatedFileAccess.remove(note)
        }
        return moved
    }

    /// Writes `data` as a new file in `folder`, named `<base>.md` or its next free variant
    /// (`DocumentNaming.uniqueFileName`), coordinated and never over an existing file. Nil when
    /// the write failed. Also the Mac's New Lineform Note write. Blocking I/O.
    public static func writeNew(_ data: Data, base: String, in folder: URL,
                                using write: SharedNoteWriter.ExclusiveWrite = SharedNoteWriter.writeExclusively) -> URL? {
        var taken: Set<String> = []
        for _ in 0..<SharedNoteWriter.maximumAttempts {
            let name = DocumentNaming.uniqueFileName(
                base: base, existingNames: SharedNoteWriter.existingNames(in: folder).union(taken)
            )
            let url = folder.appendingPathComponent(name, isDirectory: false)
            switch SharedNoteWriter.coordinatedWrite(data, to: url, using: write) {
            case .written: return url
            case .fileExists: taken.insert(name)
            case .failed: return nil
            }
        }
        return nil
    }
}

/// The change-mark ledger. A Share extension cannot reach the app's change-mark records (they live
/// in the app's own container), so it notes each note it wrote STRAIGHT into iCloud here, in the
/// app group (`Shared Notes/.marks/`, one small file per note). When the app next becomes active it
/// reads the ledger: a note whose bytes still hash to what the extension wrote is recorded as
/// Lineform's own write (`ChangeMarkRecords.noteWrite`), so it never gets an amber dot for the
/// writer's own text. A note changed since (or gone) is only dropped from the ledger.
///
/// Notes left in `Shared Notes/` need no entry: the app records them as it moves them.
public struct SharedNoteMarkLedger: Sendable {
    /// An entry older than this is dropped unread.
    static let maximumAge: TimeInterval = 30 * 24 * 60 * 60

    private let folder: URL

    /// - Parameter sharedNotesFolder: the app group's `Shared Notes/` folder.
    public init(sharedNotesFolder: URL) {
        folder = sharedNotesFolder.appendingPathComponent(SharedNoteLocations.ledgerFolderName, isDirectory: true)
    }

    private struct Entry: Codable {
        var path: String
        var hash: Data
    }

    /// The extension wrote `data` to `url`. Failure-tolerant: a ledger that cannot be written
    /// only means the note may show a dot if a same-named file was once opened.
    public func record(_ data: Data, at url: URL) {
        let entry = Entry(path: url.standardizedFileURL.path, hash: SaveFingerprint.hash(of: data))
        guard let encoded = try? JSONEncoder().encode(entry) else { return }
        CoordinatedFileAccess.write(encoded, to: folder.appendingPathComponent(UUID().uuidString + ".json"))
    }

    /// Calls `didWrite` with the bytes and URL of every recorded note whose file still holds the
    /// bytes the extension wrote, then empties the ledger of every entry it settled. An entry whose
    /// file cannot be read right now (not downloaded) is kept for a later try, up to 30 days.
    /// Blocking I/O: call it off the main thread.
    public func drain(didWrite: (Data, URL) -> Void) {
        guard let entries = CoordinatedFileAccess.contents(of: folder) else { return }
        let now = Date()
        for entryURL in entries where entryURL.pathExtension == "json" {
            guard let raw = CoordinatedFileAccess.read(entryURL),
                  let entry = try? JSONDecoder().decode(Entry.self, from: raw)
            else {
                CoordinatedFileAccess.remove(entryURL)
                continue
            }
            let noteURL = URL(fileURLWithPath: entry.path)
            if SharedItemEditor.isNotDownloaded(noteURL) {
                // Never download a note for this: try again later, for a while.
                let age = FileMetadata.stat(entryURL)?.date.map { now.timeIntervalSince($0) } ?? .infinity
                if age > Self.maximumAge { CoordinatedFileAccess.remove(entryURL) }
                continue
            }
            guard FileManager.default.fileExists(atPath: noteURL.path) else {
                CoordinatedFileAccess.remove(entryURL)
                continue
            }
            if let data = CoordinatedFileAccess.read(noteURL), SaveFingerprint.hash(of: data) == entry.hash {
                didWrite(data, noteURL)
            }
            CoordinatedFileAccess.remove(entryURL)
        }
    }
}
