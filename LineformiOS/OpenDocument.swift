import Foundation
import LineformCore
import Observation
import SwiftUI
import UIKit
import os

/// Applies a Read edit (a checkbox toggle, a Reconnect) to the editor that stays mounted under
/// Read: `newText` is the whole new text, applied as ONE localized ranged edit with the editor's
/// undo registration, so the document keeps one undo history in every mode. False when it was not
/// applied (nothing changed, or an input method is composing).
@MainActor
protocol ReadEditApplying: AnyObject {
    func applyReadEdit(_ newText: String) -> Bool
}

/// The one document the iPhone app has open: its file (nil for a new document that has no text
/// yet), its text, and the live-reload watcher on that file.
///
/// Reads go through `NSFileCoordinator` and `MarkdownFileCodec`, so a file keeps its bytes (a
/// leading BOM, CRLF line endings). Live reload follows `DocumentReloadPolicy`: an external change
/// replaces the text only while the text still equals `lastSyncedText`, so in-memory edits that
/// disk does not have yet are never overwritten.
///
/// Saving is automatic and never asks. `AutosavePlanner` decides each save: a new document gets
/// a file in the save folder once it has text, named from its first line, and is renamed while
/// that name still follows the first line; an opened file is written in place. Saves run 1 s
/// after the last keystroke, at once when the app goes to the background, and before another
/// file replaces this one. Writes and renames are coordinated with this document's own file
/// presenter, so they never come back as a reload.
///
/// When the open file is deleted elsewhere (Files, another device), or moved into a Trash folder,
/// the text stays on screen but the document lets go of that path: it becomes a new document
/// again, so the next change saves it under a new name from its first line, and nothing writes
/// the deleted file back. A rename or Trash from the Files section (`FilesStore`) reaches the same
/// rules at once, through `userRenamed(to:)` and `fileWasTrashed(at:)`.
///
/// Text is never thrown away to make room for something else. Opening a file or starting a new
/// document first saves the current one; if that save fails, the current document stays and the
/// screen shows `saveFailed`'s quiet notice. Every read of a file happens off the main thread, and
/// a file iCloud has not downloaded yet is downloaded first while the screen shows `downloadingName`.
@MainActor
@Observable
final class OpenDocument: ImageInsertionHost {
    enum OpenError: Error, Equatable {
        /// The file could not be read, or it is not valid UTF-8 text.
        case unreadable(URL)
        /// The current document could not be saved, so it stays open instead of being replaced.
        case currentDocumentNotSaved
        /// A later open or New Document took over before this open finished.
        case superseded
        /// iCloud could not download the file (offline, an iCloud error, or `downloadTimeout`
        /// passed). The current document stays; `openNotice` says so.
        case downloadFailed(URL)
    }

    /// The open file, or nil for a new document that has not been saved yet.
    private(set) var url: URL?
    /// The text the editor shows.
    private(set) var text = "" { didSet { textRevision &+= 1 } }
    /// Counts every change of `text`. Views that only need to know THAT it changed watch this:
    /// `.onChange(of: text)` compares the old and new text whole on every keystroke
    /// (`TextIdentity`).
    private(set) var textRevision = 0
    /// The text as of the last moment memory equalled disk: open, our own save, or a reload.
    private(set) var lastSyncedText = ""
    /// Markdown, or plain text: a `.txt` file opens as plain text, and Convert to Plain Text turns
    /// a Markdown document into it (`convertToPlainText`). New documents are Markdown.
    private(set) var textFormat: LineformTextFormat = .markdown
    /// What Convert to Plain Text replaced, so Convert to Markdown can put it back. Nil for a
    /// `.txt` opened from disk: there is nothing to restore.
    private(set) var plainTextConversion: MarkdownPlainTextConversion?
    /// True for a document whose flavour can change now: Markdown converts, and a conversion is
    /// restored. A `.txt` opened from disk has nothing to restore, so the Menu's row is off.
    var canConvertTextFormat: Bool { textFormat == .markdown || plainTextConversion != nil }
    /// True while the file name follows the document's first line. A new document starts named
    /// from its first line; an opened file never is.
    var isNamedFromFirstLine: Bool { planner.isNamedFromFirstLine }

    /// True after a save failed, until a save succeeds. The screen shows a small, calm notice;
    /// the text is still in memory and the next save tries again.
    private(set) var saveFailed = false
    /// The name of a file iCloud is downloading so it can be opened, or nil. While it is set the
    /// screen shows a quiet downloading state in place of the text.
    private(set) var downloadingName: String?
    /// The name of a file the writer chose to open while it is read, or nil. The screen covers
    /// the page meanwhile (`OpeningView`): showing the previous document there read as "it opened
    /// the old file" (owner, 2026-11-28; a 4 MB file takes over a second). The launch restore
    /// never sets it.
    private(set) var openingName: String?
    /// True for a few seconds after a pasted or dropped image could not be written beside the
    /// document (its folder is not writable, as for a file opened from another provider where
    /// only the file is in scope). The screen shows a short notice; nothing was inserted.
    private(set) var imageSaveFailed = false
    /// How long the image notice stays.
    static let imageNoticeDuration: Duration = .seconds(4)
    /// How long it stays while VoiceOver runs: the screen announces it as it appears, and a
    /// listener needs the time to hear it out and swipe to it.
    static let voiceOverNoticeDuration: Duration = .seconds(15)

    /// A short notice about an open that could not go ahead (a download that failed), shown like
    /// the image notice and gone after `noticeDuration()`. The current document stayed.
    private(set) var openNotice: String?

    /// How long a notice that goes away by itself (the image notice, a failed export) stays.
    static func noticeDuration(voiceOverRunning: Bool = UIAccessibility.isVoiceOverRunning) -> Duration {
        voiceOverRunning ? voiceOverNoticeDuration : imageNoticeDuration
    }

    /// How long after the last keystroke an autosave runs.
    static let autosaveDelay: Duration = .seconds(1)
    /// How often a file iCloud is downloading is checked again.
    static let downloadPollInterval: Duration = .milliseconds(250)
    /// The length (UTF-16) from which an open covers the page while the editor lays the text out.
    static let coveredOpenLength = 150_000
    /// How long the cover is on screen before the swap, so it is drawn before the layout freezes
    /// the main thread.
    static let coverLeadTime: Duration = .milliseconds(80)
    /// How long an open waits for iCloud to download a file before it gives up.
    static let defaultDownloadTimeout: Duration = .seconds(30)

    /// Where new documents save. Resolved off the main thread by `prepare`, because the live
    /// folder asks for the iCloud container.
    private(set) var saveFolder: URL?
    /// The folder THIS new document saves into instead of the save folder: Files ▸ New Document
    /// inside a folder (iCloud's or On My iPhone's). Nil for an ordinary new document; spent once
    /// the document has a file, and cleared by the next New Document or open.
    private(set) var newDocumentFolder: URL?

    @ObservationIgnored private let folderProvider: @Sendable () -> URL
    @ObservationIgnored private let reader: any DocumentDiskReading
    @ObservationIgnored private let writer: any DocumentFileWriting
    @ObservationIgnored private let ubiquitousItems: any UbiquitousItemAccessing
    /// How long an open waits for a download (`defaultDownloadTimeout`; tests pass less).
    @ObservationIgnored private let downloadTimeout: Duration
    /// The open (`openGeneration`) whose download `downloadingName` shows. Every exit of THAT open
    /// clears it, so the downloading state can never outlive the open that set it.
    @ObservationIgnored private var downloadOwner: Int?
    /// The open whose name `openingName` shows; only that open's exit clears it.
    @ObservationIgnored private var openingOwner: Int?
    @ObservationIgnored private var openNoticeTask: Task<Void, Never>?
    @ObservationIgnored private var identityObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let notificationCenter: NotificationCenter
    /// Bumped by every activation reconcile, so only the latest one waits for a download.
    @ObservationIgnored private var activationGeneration = 0
    /// The one resolution of the save folder that `prepare`, `flush` and the file list share.
    @ObservationIgnored private var folderTask: Task<URL, Never>?
    /// Bumped by `iCloudIdentityDidChange`: a folder resolved before the change is stale and never
    /// stored (signing out of iCloud mid-launch would otherwise send new notes to the old place).
    @ObservationIgnored private var folderGeneration = 0
    /// Bumped by every open and New Document, so an open still reading or downloading can tell
    /// that something newer took over.
    @ObservationIgnored private var openGeneration = 0
    /// Bumped whenever the document is put away for another (`closeCurrentDocument`): an image on
    /// its way to the old one must not land in the new one.
    @ObservationIgnored private var documentGeneration = 0
    @ObservationIgnored private var imageNoticeTask: Task<Void, Never>?
    /// How many opens are between their start and their end. The launch restore gives way to any.
    @ObservationIgnored private var opensInFlight = 0
    /// Bumped whenever `lastSyncedText` is set (open, our own save, a reload, a detach), so a
    /// reload read that was in flight meanwhile can tell its snapshot is stale.
    @ObservationIgnored private var syncGeneration = 0
    @ObservationIgnored private var watcher: DocumentFileWatcher?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    /// The URL whose security scope this document holds (a file from outside the app).
    @ObservationIgnored private var securityScopedURL: URL?
    /// Images picked with Read's Reconnect whose security scope this document holds while it is
    /// open, so the next render (and every one after) can load them.
    @ObservationIgnored private var reconnectedImageURLs: [URL] = []
    /// Where Read's edits (a checkbox toggle, a Reconnect) are applied: the editor, which stays
    /// mounted under Read and Preview. It applies each one as a ranged edit in its own text
    /// storage with its own undo registration, so a document has ONE undo history in every mode.
    /// Nil (no editor yet) applies the edit with `edit` alone.
    @ObservationIgnored weak var readEditor: (any ReadEditApplying)?
    /// Called as the current document is put away for another (New Document, an open from the
    /// list, Files or the launch restore), before its text goes: the screen stops read aloud here.
    @ObservationIgnored var onDocumentSwap: (() -> Void)?
    /// Called after each write of the document's text that reached disk (a new file, a save, a
    /// first-line rename's write); never for a save with nothing to write or a failed one. The
    /// screen counts these as use for the review prompt (`PhoneReviewPromptStore`).
    @ObservationIgnored var onConfirmedWrite: (() -> Void)?
    /// Called for each change the writer makes (`edit`): the screen's way back to the word menu
    /// goes as soon as the writer types.
    @ObservationIgnored var onWriterEdit: (() -> Void)?
    @ObservationIgnored private var isPrepared = false
    /// The document's History (`PhoneHistoryController`), told about every open, swap, save,
    /// rename, move, delete and reload. Nil in tests that do not exercise History.
    @ObservationIgnored let history: PhoneHistoryController?
    /// The open text's change marks (orange for what a reload changed, the lighter AI ink). Never
    /// in the text, never saved; cleared when the document is put away for another.
    let changeMarks = DocumentChangeMarks()
    /// The app's change-mark records (`PhoneChangeMarks.shared`), made on first use: every write
    /// records its fingerprint, and open, an applied reload, a save and close record what was
    /// seen. Nil in tests that do not exercise them.
    @ObservationIgnored let changeMarkRecords: LazyChangeMarkRecords?
    /// The diff of the latest reload, running off the main thread. A newer reload cancels it.
    @ObservationIgnored private var changeMarksTask: Task<Void, Never>?
    private var planner = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
    @ObservationIgnored private var autosaveTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "com.lineform.app", category: "autosave")

    /// - Parameters:
    ///   - folderProvider: returns the folder new documents save into. It is called off the main
    ///     thread (the live one asks for the iCloud container). Tests pass a temporary folder.
    ///   - reader: the coordinated disk reader that opening and live reload use, off the main thread.
    ///   - writer: writes the bytes inside the coordinated save. Tests inject failures.
    ///   - ubiquitousItems: tells whether iCloud still has to download a file, and starts that
    ///     download. Tests inject a fake; real iCloud is never touched in tests.
    ///   - history: the document's History. Tests inject one on a temporary store, or none.
    ///   - changeMarkRecords: the change-mark records. Tests inject in-memory ones, or none.
    init(
        folderProvider: @escaping @Sendable () -> URL,
        reader: any DocumentDiskReading = FileSystemDiskReader(),
        writer: any DocumentFileWriting = FileSystemDocumentWriter(),
        ubiquitousItems: any UbiquitousItemAccessing = LiveUbiquitousItems(),
        downloadTimeout: Duration = OpenDocument.defaultDownloadTimeout,
        history: PhoneHistoryController? = nil,
        changeMarkRecords: LazyChangeMarkRecords? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.folderProvider = folderProvider
        self.reader = reader
        self.writer = writer
        self.ubiquitousItems = ubiquitousItems
        self.downloadTimeout = downloadTimeout
        self.history = history
        self.changeMarkRecords = changeMarkRecords
        self.notificationCenter = notificationCenter
        // Signing in or out of iCloud (or the container arriving late) changes where new documents
        // save: forget the resolved folder, so the next save resolves it again. Observing looks
        // nothing up.
        identityObserver = notificationCenter.addObserver(
            forName: .NSUbiquityIdentityDidChange, object: nil, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.iCloudIdentityDidChange() }
        }
    }

    isolated deinit {
        if let identityObserver { notificationCenter.removeObserver(identityObserver) }
    }

    /// iCloud was signed into or out of, or the container became available: the save folder is
    /// resolved again by the next save (or `resolveSaveFolder`). The open file is untouched.
    func iCloudIdentityDidChange() {
        folderGeneration += 1
        folderTask = nil
        saveFolder = nil
    }

    /// The document the app uses: new documents save into iCloud Drive's Lineform folder when it
    /// is available, otherwise into the app's on-device Documents folder.
    /// Its History uses the app's one store (`PhoneHistoryController.sharedStore`), which is not
    /// even made until a document with a file opens (or Clear History runs): building this at
    /// launch runs nothing History-related. Tests pass their own lazy store.
    static func live(historyStore: PassageHistoryPersisting = PhoneHistoryController.sharedStore) -> OpenDocument {
        OpenDocument(
            folderProvider: { DocumentFolderResolver.live().saveFolder() },
            history: PhoneHistoryController(store: historyStore),
            changeMarkRecords: PhoneChangeMarks.shared
        )
    }

    // MARK: - Preparing

    /// Resolves the save folder off the main thread and makes sure it exists, then reopens the
    /// document the scene had open, if there was one and it can still be read. A stored file that
    /// is gone or unreadable leaves the blank document. Only the first call does anything.
    ///
    /// - Parameters:
    ///   - bookmark: `storedBookmark` as `@SceneStorage` kept it (base64 bookmark data).
    ///   - storedPath: the older path form (`storedPath`), read when there is no bookmark, for a
    ///     scene stored before bookmarks.
    func prepare(restoringBookmark bookmark: String = "", restoringStoredPath storedPath: String = "") async {
        guard !isPrepared else { return }
        isPrepared = true
        let folder = await resolveSaveFolder()

        // Restore only into an untouched document: never replace something already typed or opened.
        var stored: URL?
        if !bookmark.isEmpty {
            stored = await Task.detached { Self.resolveBookmark(bookmark) }.value
        } else if !storedPath.isEmpty {
            stored = storedPath.hasPrefix("/")
                ? URL(fileURLWithPath: storedPath)
                : folder.appendingPathComponent(storedPath)
        }
        if let stored, url == nil, text.isEmpty {
            try? await open(stored, onlyIntoUntouchedDocument: true)
        }
        // Text typed before the folder was known has been waiting for it.
        if !TextIdentity.same(text, lastSyncedText) { scheduleAutosave() }
    }

    /// The folder new documents save into. The first caller starts resolving it off the main
    /// thread (the live folder asks for the iCloud container) and creates it if needed; every
    /// caller, including ones that arrive while that is still running, gets the same folder.
    @discardableResult
    func resolveSaveFolder() async -> URL {
        if let saveFolder { return saveFolder }
        let task: Task<URL, Never>
        if let folderTask {
            task = folderTask
        } else {
            let provider = folderProvider
            task = Task.detached {
                let folder = provider()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return folder
            }
            folderTask = task
        }
        let generation = folderGeneration
        let folder = await task.value
        // The iCloud identity changed while this resolved: that folder may be the old one.
        guard generation == folderGeneration else { return await resolveSaveFolder() }
        if saveFolder == nil { saveFolder = folder }
        return folder
    }

    /// What `@SceneStorage` keeps to reopen this document: "" for a document with no file, the
    /// path relative to the save folder for a file in it (the app container's path can change
    /// between launches), and the absolute path otherwise.
    var storedPath: String {
        guard let url else { return "" }
        if let folder = saveFolder {
            let folderPath = folder.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            if path.hasPrefix(folderPath + "/") {
                return String(path.dropFirst(folderPath.count + 1))
            }
        }
        return url.path
    }

    /// What `@SceneStorage` keeps to reopen this document: "" for a document with no file,
    /// otherwise the file's bookmark data, base64-encoded. A bookmark, unlike a path, also reopens
    /// a file from outside the app (Files, "Open in Lineform") with its security scope, and follows
    /// the file if it was renamed meanwhile.
    var storedBookmark: String {
        guard let url,
              let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return "" }
        return data.base64EncodedString()
    }

    /// The file a `storedBookmark` points at, or nil when it no longer resolves.
    nonisolated private static func resolveBookmark(_ bookmark: String) -> URL? {
        guard let data = Data(base64Encoded: bookmark) else { return nil }
        var isStale = false
        // A stale bookmark still resolves; the screen stores a fresh one once the file is open.
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
    }

    // MARK: - Opening

    /// Opens `url`, replacing the current document. A file from outside the app (Files, "Open in
    /// Lineform") is opened through its security scope, which the document keeps while it is open.
    ///
    /// The file is read off the main thread. A file with no local copy yet (its `.Name.md.icloud`
    /// placeholder) is downloaded first: the current document is saved and put away,
    /// `downloadingName` is set while iCloud works, and the file opens once a local copy exists.
    /// A full local copy that is not current opens at once while the download runs; live reload
    /// applies the current version when it arrives.
    ///
    /// Throws `OpenError.unreadable` when the file cannot be read or is not valid UTF-8, and
    /// `OpenError.currentDocumentNotSaved` when the current document could not be saved; in both
    /// cases the current document stays as it was. Throws `OpenError.superseded` when a later
    /// open or New Document took over meanwhile.
    func open(_ requestedURL: URL) async throws {
        try await open(requestedURL, onlyIntoUntouchedDocument: false)
    }

    /// `open`; with `onlyIntoUntouchedDocument` (the launch restore), the file opens only if the
    /// writer has not typed or opened anything while it was being read.
    private func open(_ requestedURL: URL, onlyIntoUntouchedDocument: Bool) async throws {
        // The launch restore never takes over from an open the writer started: it gives up
        // without touching `openGeneration`.
        if onlyIntoUntouchedDocument, opensInFlight > 0 || downloadingName != nil {
            throw OpenError.superseded
        }
        let url = Self.realURL(for: requestedURL)
        openGeneration += 1
        let generation = openGeneration
        opensInFlight += 1
        defer { opensInFlight -= 1 }
        // Whatever way this open ends (opened, failed, superseded, cancelled), the downloading
        // state it showed goes with it — unless a newer open's download shows now.
        defer {
            if downloadOwner == generation {
                downloadOwner = nil
                downloadingName = nil
            }
            if openingOwner == generation {
                openingOwner = nil
                openingName = nil
            }
        }
        /// True when the restore must leave the document alone: the writer typed or opened something.
        func restoreMustYield() -> Bool {
            onlyIntoUntouchedDocument && (self.url != nil || !text.isEmpty)
        }
        var startsDownloadAfterWatching = false
        var checksCurrencyAfterWatching = false
        let didAccess = url.startAccessingSecurityScopedResource()
        var keepsScope = false
        defer { if didAccess, !keepsScope { url.stopAccessingSecurityScopedResource() } }

        let items = ubiquitousItems
        let reader = self.reader
        // Fast path, the usual case: a local copy is here (iCloud or not). Read it and show it at
        // once; whether iCloud has a newer version is asked AFTER the swap. Asking first put the
        // iCloud status lookup (about 0.3 s on a session's first open) in front of every switch.
        let localText: String? = await Task.detached(operation: {
            FileManager.default.fileExists(atPath: url.path) ? reader.readText(at: url) : nil
        }).value
        let diskText: String?
        if let localText {
            diskText = localText
            checksCurrencyAfterWatching = true
        } else {
            switch await Task.detached(operation: { items.downloadState(url) }).value {
            case .current:
                break
            case .localCopyNotCurrent:
                // A full local copy is here (offline, or a newer version is on its way): open it at
                // once. The download starts once the file is watched, so the current version is
                // brought in by the watcher and `DocumentReloadPolicy` like any external change.
                startsDownloadAfterWatching = true
            case .notDownloaded:
                guard generation == openGeneration else { throw OpenError.superseded }
                // A restore never puts away a document the writer has typed into.
                if restoreMustYield() { throw OpenError.superseded }
                // The current document stays open (and keeps saving) until the new one's text is
                // in hand: a download that fails, offline, then leaves it exactly as it was. The
                // downloading state covers it meanwhile.
                downloadingName = url.lastPathComponent
                downloadOwner = generation
                do {
                    try await Task.detached(operation: { try items.startDownloading(url) }).value
                } catch {
                    // A failure after a newer action took over is that action's business.
                    guard generation == openGeneration else { throw OpenError.superseded }
                    throw failDownload(url)
                }
                // Wait only until a local copy exists; a newer version then arrives as a reload.
                // iCloud's own download error, or the timeout, ends the wait.
                let deadline = ContinuousClock.now.advanced(by: downloadTimeout)
                while true {
                    let (state, failed) = await Task.detached(operation: {
                        (items.downloadState(url), items.downloadFailed(url))
                    }).value
                    guard generation == openGeneration else { throw OpenError.superseded }
                    if state != .notDownloaded { break }
                    // A cancelled open is not a failure to report: it simply ends.
                    if Task.isCancelled { throw OpenError.superseded }
                    if failed || ContinuousClock.now >= deadline { throw failDownload(url) }
                    try? await Task.sleep(for: Self.downloadPollInterval)
                    guard generation == openGeneration else { throw OpenError.superseded }
                }
            }
            diskText = await Task.detached(operation: { reader.readText(at: url) }).value
        }
        guard generation == openGeneration else { throw OpenError.superseded }
        guard let diskText else {
            downloadingName = nil
            throw OpenError.unreadable(url)
        }
        if restoreMustYield() { throw OpenError.superseded }

        // A long file freezes the main thread while the editor lays it out (about 1.5 s for 4 MB),
        // and the frozen frame was the PREVIOUS document: "it opened the old file" (owner,
        // 2026-11-28). The cover goes up first and gets a frame on screen; the swap happens
        // behind it. Short files swap at once, with no cover.
        if !onlyIntoUntouchedDocument, (diskText as NSString).length >= Self.coveredOpenLength {
            openingName = url.deletingPathExtension().lastPathComponent
            openingOwner = generation
            try? await Task.sleep(for: Self.coverLeadTime)
            guard generation == openGeneration else { throw OpenError.superseded }
        }

        // The document being replaced keeps what was typed into it, including while the read ran.
        guard await flush() else { throw OpenError.currentDocumentNotSaved }
        guard generation == openGeneration else { throw OpenError.superseded }
        if restoreMustYield() { throw OpenError.superseded }
        closeCurrentDocument()
        if didAccess {
            securityScopedURL = url
            keepsScope = true
        }

        self.url = url
        text = diskText
        setLastSyncedText(diskText)
        textFormat = Self.textFormat(for: url)
        plainTextConversion = nil
        planner = AutosavePlanner(existingFileName: url.lastPathComponent, isNamedFromFirstLine: false)
        history?.open(url: url, text: diskText)
        changeMarks.clear(textLength: (diskText as NSString).length)
        changeMarkRecords?.records.noteSeen(diskText, at: url)
        startWatching(url)
        if checksCurrencyAfterWatching {
            // The file is watched now, so a version that lands from here on is announced.
            let opened = documentGeneration
            Task { [weak self] in
                let state = await Task.detached(operation: { items.downloadState(url) }).value
                guard let self, self.documentGeneration == opened, state == .localCopyNotCurrent else { return }
                Task.detached { try? items.startDownloading(url) }
                self.scheduleReload()
            }
        }
        if startsDownloadAfterWatching {
            Task.detached { try? items.startDownloading(url) }
            // A version that landed between the read and the watch is not announced to the new
            // watcher: check disk once now that it is watched.
            scheduleReload()
        }
    }

    /// An open's download failed: the calm notice, and the error to throw. The current document
    /// was never put away.
    private func failDownload(_ url: URL) -> OpenError {
        log.error("iCloud did not download a file to open")
        showOpenNotice(Self.downloadFailedNotice(for: url.lastPathComponent))
        return .downloadFailed(url)
    }

    static func downloadFailedNotice(for name: String) -> String {
        String(localized: "Couldn’t download “\(name)”. Check your connection and try again.")
    }

    /// Shows `message` as the page's short notice (announced, gone after `noticeDuration()`):
    /// Scan's result.
    func showNotice(_ message: String) {
        showOpenNotice(message)
    }

    private func showOpenNotice(_ message: String) {
        openNotice = message
        openNoticeTask?.cancel()
        openNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration())
            guard !Task.isCancelled else { return }
            self?.openNotice = nil
        }
    }

    /// Starts a blank Untitled document, after saving whatever the current one has not saved yet.
    /// Like any new document, it creates no file until it has text. Returns false, and keeps the
    /// current document, when that save failed.
    @discardableResult
    func newDocument() async -> Bool {
        openGeneration += 1
        let generation = openGeneration
        guard await flush() else { return false }
        // An open the writer started after this, which finished during the save, stays.
        guard generation == openGeneration else { return false }
        closeCurrentDocument()
        return true
    }

    /// New Document inside `folder`: like `newDocument()`, but its file is created in `folder`
    /// (named from its first line, never replacing anything there). Nil `folder` is the save
    /// folder.
    @discardableResult
    func newDocument(in folder: URL?) async -> Bool {
        guard await newDocument() else { return false }
        newDocumentFolder = folder
        return true
    }

    /// Puts the current document away (after it was saved): stops watching, releases its scope,
    /// and leaves a blank, untouched new document.
    private func closeCurrentDocument() {
        onDocumentSwap?()
        // The marks belong to the document going away; what it showed counts as seen.
        changeMarksTask?.cancel()
        changeMarksTask = nil
        if let url { changeMarkRecords?.records.noteSeen(text, at: url) }
        changeMarkRecords?.existing?.flushNow()
        changeMarks.clear(textLength: 0)
        // While the editor still shows the outgoing text: History mode's collapse lands on it.
        history?.close(text: text)
        documentGeneration += 1
        autosaveTask?.cancel()
        autosaveTask = nil
        stopWatching()
        releaseSecurityScope()
        url = nil
        newDocumentFolder = nil
        text = ""
        setLastSyncedText("")
        textFormat = .markdown
        plainTextConversion = nil
        planner = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
        downloadingName = nil
    }

    /// A `.txt` file is plain text, as the Mac's `.plainText` content type is; anything else opens
    /// as Markdown.
    nonisolated static func textFormat(for url: URL) -> LineformTextFormat {
        url.pathExtension.lowercased() == "txt" ? .plainText : .markdown
    }

    /// The file a URL stands for: an iCloud placeholder `.Name.md.icloud` stands for `Name.md`
    /// next to it. Downloading and reading always use the real URL.
    nonisolated static func realURL(for url: URL) -> URL {
        let entry = url.lastPathComponent
        guard entry.hasPrefix("."), entry.hasSuffix(".icloud"),
              let name = OutlineFileScanner.realName(ofEntry: entry)
        else { return url }
        return url.deletingLastPathComponent().appendingPathComponent(name)
    }

    /// Set when `openReportingFailure` could not open a file; the screen shows an alert for it.
    var failedOpenURL: URL?

    /// `open`, for the UI: a file that cannot be opened sets `failedOpenURL` instead of throwing.
    /// A failed save of the current document already shows its own notice, and a superseded open
    /// is not a failure.
    func openReportingFailure(_ url: URL) async {
        do {
            try await open(url)
        } catch OpenError.currentDocumentNotSaved, OpenError.superseded {
            return
        } catch OpenError.downloadFailed {
            // `openNotice` already says so, calmly; the current document stayed.
            return
        } catch {
            failedOpenURL = url
        }
    }

    // MARK: - Editing

    /// The writer changed the text.
    func edit(_ newText: String) {
        // Unit for unit (`TextIdentity`): this runs on every keystroke.
        guard !TextIdentity.same(newText, text) else { return }
        text = newText
        // The editor's storage hook shifted the marks already; an edit it did not report (Read's
        // fallback with no editor) drops them rather than leave them on the wrong text.
        if !changeMarks.isEmpty, changeMarks.textLength != (newText as NSString).length {
            changeMarks.clear(textLength: (newText as NSString).length)
        }
        scheduleAutosave()
        onWriterEdit?()
    }

    /// The folder relative image links resolve against: the open file's. Nil for a document that
    /// has no file yet.
    var documentDirectory: URL? { url?.deletingLastPathComponent() }

    // MARK: - Text format

    /// Convert to Plain Text: the Mac's `LineformDocument.convertMarkdownToPlainText`, through
    /// `TextFormatConversion`. The new text goes through the editor as one edit with one undo
    /// step (as a Read edit does). Returns the converted range, or nil when nothing changed. A
    /// document that is plain text already returns its conversion's range and changes nothing.
    @discardableResult
    func convertToPlainText(selectedRange: NSRange? = nil) -> NSRange? {
        var conversion = TextFormatConversion(text: text, textFormat: textFormat, plainTextConversion: plainTextConversion)
        let range = conversion.convertMarkdownToPlainText(selectedRange: selectedRange)
        return adopt(conversion) ? range : nil
    }

    /// Convert to Markdown: the Mac's `LineformDocument.restoreConvertedMarkdown`. It puts the
    /// Markdown back only while the converted text is still unchanged; otherwise the document
    /// stays plain text and forgets the conversion (a `.txt` opened from disk never flips to
    /// Markdown). Returns the restored range, or nil.
    @discardableResult
    func restoreMarkdown() -> NSRange? {
        var conversion = TextFormatConversion(text: text, textFormat: textFormat, plainTextConversion: plainTextConversion)
        let range = conversion.restoreConvertedMarkdown()
        return adopt(conversion) ? range : nil
    }

    /// Takes a conversion's result: its text first (refused while an input method is composing,
    /// and then nothing changes), then its format and stored conversion.
    private func adopt(_ conversion: TextFormatConversion) -> Bool {
        if conversion.text != text, !applyReadEdit(conversion.text) { return false }
        textFormat = conversion.textFormat
        plainTextConversion = conversion.plainTextConversion
        return true
    }

    // MARK: - Edits from Read

    /// A rendered task checkbox was tapped: swaps `[ ]` and `[x]` at `range` as a normal edit
    /// (autosave, one undo step in the editor's history). Nothing happens when `range` no longer
    /// holds a marker (`CheckboxToggle` returns nil), or when `renderedFrom`, the source the Read
    /// view rendered the checkbox from, is no longer the text: a render that has not caught up
    /// with an edit (Preview's 0.12 s debounce) could otherwise aim at another line's marker.
    @discardableResult
    func toggleCheckbox(at range: NSRange, renderedFrom: String? = nil) -> Bool {
        if let renderedFrom, renderedFrom != text { return false }
        guard let newText = CheckboxToggle.toggledText(in: text, at: range) else { return false }
        return applyReadEdit(newText)
    }

    /// Read's Reconnect: points the image at `range` at `pickedURL` (from the image picker),
    /// relative to the document's folder when the file is inside it, otherwise absolute
    /// (`ImageLinkRewrite`), as a normal edit with one undo step. The picked file's security scope
    /// is kept while this document is open, so the next render loads it. A stale range (no longer
    /// one image), or a text that changed since `renderedFrom` (the source the Read view showed
    /// when the picker opened), changes nothing and keeps no scope.
    @discardableResult
    func reconnectImage(at range: NSRange, with pickedURL: URL, renderedFrom: String? = nil) -> Bool {
        if let renderedFrom, renderedFrom != text { return false }
        let didAccess = pickedURL.startAccessingSecurityScopedResource()
        let newPath = ImageLinkRewrite.linkPath(for: pickedURL, documentDirectory: documentDirectory)
        guard let newText = ImageLinkRewrite.rewritten(in: text, at: range, newPath: newPath),
              applyReadEdit(newText)
        else {
            if didAccess { pickedURL.stopAccessingSecurityScopedResource() }
            return false
        }
        if didAccess { reconnectedImageURLs.append(pickedURL) }
        return true
    }

    /// One Read edit: through the editor (one ranged edit and one undo step in its history, then
    /// `edit` through its binding), or straight through `edit` when no editor is mounted. False
    /// when nothing changed, or the editor refused it (an input method is composing).
    private func applyReadEdit(_ newText: String) -> Bool {
        guard !TextIdentity.same(newText, text) else { return false }
        if let readEditor {
            return readEditor.applyReadEdit(newText)
        }
        edit(newText)
        return true
    }

    // MARK: - Autosave

    /// Saves `autosaveDelay` after the last keystroke.
    private func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(for: Self.autosaveDelay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    /// Saves now whatever disk does not have yet: creates, writes or renames the file as
    /// `AutosavePlanner` decides. A new document typed before the save folder is known waits for
    /// it. Returns true when disk has the text (or there was nothing to save), false when the save
    /// failed; the text is then still in memory, and `saveFailed` is set.
    @discardableResult
    func flush() async -> Bool {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard !TextIdentity.same(text, lastSyncedText) else { return true }
        if url == nil, newDocumentFolder == nil, saveFolder == nil {
            await resolveSaveFolder()
        }
        return saveNow()
    }

    /// Saves now, on this turn, when the folder is already known: the ⋯ menu calls it before it
    /// opens, so the name, the save state and the rows are final before the menu shows (owner,
    /// 2026-11-29: the name and "Saved" changed after the menu had opened). A new note whose
    /// folder is not known yet keeps its normal autosave.
    @discardableResult
    func saveBeforeMenu() -> Bool {
        guard url != nil || newDocumentFolder != nil || saveFolder != nil else { return false }
        return saveNow()
    }

    /// The synchronous part of `flush`, once the folder is known.
    @discardableResult
    private func saveNow() -> Bool {
        autosaveTask?.cancel()
        autosaveTask = nil
        guard !TextIdentity.same(text, lastSyncedText) else { return true }
        guard let folder = url?.deletingLastPathComponent() ?? newDocumentFolder ?? saveFolder else { return false }
        let saved = save(text, in: folder)
        saveFailed = !saved
        if saved { history?.persist(text: text) }
        return saved
    }

    private func save(_ textToSave: String, in folder: URL) -> Bool {
        let previousPlanner = planner
        var takenNames: Set<String> = []
        // A name can be taken between planning and writing (another device, Files); then plan
        // again with that name counted as taken. A few tries is plenty.
        for _ in 0..<5 {
            // The folder is listed only if the planner has to choose a name (every autosave of a
            // large iCloud or provider folder listed it otherwise).
            switch planner.textChanged(textToSave, existingNames: { Self.existingNames(in: folder).union(takenNames) }) {
            case .none:
                return true
            case .create(let fileName):
                let newURL = folder.appendingPathComponent(fileName)
                switch coordinatedWrite(textToSave, to: newURL, replaceExisting: false) {
                case .written:
                    url = newURL
                    newDocumentFolder = nil
                    startWatching(newURL)
                    setLastSyncedText(textToSave)
                    history?.documentGotFile(newURL, text: textToSave)
                    onConfirmedWrite?()
                    return true
                case .fileExists:
                    planner = previousPlanner
                    takenNames.insert(fileName)
                    continue
                case .failed:
                    planner = previousPlanner
                    return false
                }
            case .write:
                guard let url, coordinatedWrite(textToSave, to: url, replaceExisting: true) == .written else { return false }
                setLastSyncedText(textToSave)
                onConfirmedWrite?()
                return true
            case .rename(let fileName):
                guard let oldURL = url else { return false }
                let newURL = folder.appendingPathComponent(fileName)
                if coordinatedMove(from: oldURL, to: newURL) {
                    stopWatching()
                    url = newURL
                    startWatching(newURL)
                    history?.fileMoved(from: oldURL, to: newURL)
                    changeMarkRecords?.records.lastSeen.moved(from: oldURL, to: newURL)
                } else {
                    // Keep the old name; the text still saves.
                    planner = previousPlanner
                }
                guard let url, coordinatedWrite(textToSave, to: url, replaceExisting: true) == .written else { return false }
                setLastSyncedText(textToSave)
                onConfirmedWrite?()
                return true
            }
        }
        planner = previousPlanner
        return false
    }

    /// Writes `text` as a new file in `folder` (nil: the save folder), named from its first line
    /// like any new document, without touching the open document. New Lineform Note's and Scan's
    /// fallback when the open document could not be replaced (its save failed, or another open
    /// took over): the note's text still reaches disk, in the folder the writer chose. Never
    /// overwrites a file; returns nil when nothing could be written.
    func saveNewNoteBeside(_ text: String, in chosenFolder: URL? = nil) async -> URL? {
        let folder: URL
        if let chosenFolder {
            folder = chosenFolder
        } else {
            folder = await resolveSaveFolder()
        }
        var takenNames: Set<String> = []
        for _ in 0..<5 {
            var planner = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
            guard case .create(let fileName) = planner.textChanged(text, existingNames: Self.existingNames(in: folder).union(takenNames))
            else { return nil }
            let newURL = folder.appendingPathComponent(fileName)
            switch coordinatedWrite(text, to: newURL, replaceExisting: false) {
            case .written: return newURL
            case .fileExists: takenNames.insert(fileName)
            case .failed: return nil
            }
        }
        return nil
    }

    // MARK: - Save As

    /// A copy of the document's text, written for Save As's export picker to place where the
    /// writer chooses.
    struct SaveAsCopy: Equatable {
        /// The staged file: the document's file name, in its own fresh folder.
        var url: URL
        /// The text the copy holds.
        var text: String
        /// `imageInsertionDocumentIdentity` when the copy was made: Save As retargets only the
        /// document the copy came from.
        var documentIdentity: Int
    }

    /// Whether Save As has something to save: the document has a file, or text that the next
    /// save gives one (an Untitled document with nothing typed, or only spaces and Returns, has
    /// none: `AutosavePlanner` makes no file until a line names it).
    var canSaveAs: Bool {
        url != nil || DocumentNaming.baseName(fromText: text) != nil
    }

    /// Save As, first half: saves the pending text (an Untitled document gets its file now, by
    /// the autosave rules), then writes the text's exact bytes (`MarkdownFileCodec`, so a BOM and
    /// CRLF survive) under the file's name into a fresh folder in `stagingFolder`, for the
    /// system's export picker to copy. Nil when there is nothing to save, the save failed (the
    /// screen's save notice shows), or the copy could not be written.
    func prepareSaveAs(stagingFolder: URL = SaveAsStaging.defaultFolder) async -> SaveAsCopy? {
        guard canSaveAs, await flush(), let url else { return nil }
        let textToCopy = text
        let directory = stagingFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let copyURL = directory.appendingPathComponent(url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try MarkdownFileCodec.encode(textToCopy).write(to: copyURL, options: .atomic)
        } catch {
            log.error("Save As could not stage a copy: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return SaveAsCopy(url: copyURL, text: textToCopy, documentIdentity: documentGeneration)
    }

    /// Save As, second half: the picker put `copy` at `destination`. The document moves there,
    /// as the Mac's Save As retargets its document: from now on it is watched and autosaved at
    /// `destination`, and the old file stays as it was. Its name is the writer's, so it never
    /// follows the first line. A destination outside the app is held through its security scope,
    /// as an opened file is. Text that changed while the picker was up (a reload) saves to the
    /// new file at once. False, and nothing changes, when another document took this one's place
    /// meanwhile.
    @discardableResult
    func adoptSaveAs(_ copy: SaveAsCopy, at destination: URL) -> Bool {
        guard copy.documentIdentity == documentGeneration else { return false }
        autosaveTask?.cancel()
        autosaveTask = nil
        if url?.standardizedFileURL.resolvingSymlinksInPath() != destination.standardizedFileURL.resolvingSymlinksInPath() {
            stopWatching()
            securityScopedURL?.stopAccessingSecurityScopedResource()
            securityScopedURL = nil
            if destination.startAccessingSecurityScopedResource() {
                securityScopedURL = destination
            }
            let oldURL = url
            url = destination
            startWatching(destination)
            // Save As retargets the document, as on the Mac: its History follows it.
            if let oldURL {
                history?.fileMoved(from: oldURL, to: destination)
            } else {
                history?.documentGotFile(destination, text: copy.text)
            }
        }
        // The picker copied the staged bytes: they are Lineform's own write at `destination`.
        changeMarkRecords?.records.noteWrite(MarkdownFileCodec.encode(copy.text), to: destination)
        planner = AutosavePlanner(existingFileName: destination.lastPathComponent, isNamedFromFirstLine: false)
        setLastSyncedText(copy.text)
        if !TextIdentity.same(text, lastSyncedText) { saveNow() }
        return true
    }

    // MARK: - Images

    /// The folder a pasted or dropped image goes in (its `images/` subfolder): the open file's own
    /// folder. A document that was never saved is saved first, through `flush` and so the normal
    /// autosave rules, which gives it a file beside that folder. If that save fails, the answer is
    /// nil, `saveFailed` shows the usual notice, and the editor inserts nothing. A document with
    /// nothing to be named from yet (blank: `AutosavePlanner` creates no file for it) gets the save
    /// folder, where `imageLinkInserted` creates its file from the link.
    func folderForInsertedImage() async -> URL? {
        if let url { return url.deletingLastPathComponent() }
        guard await flush() else { return nil }
        if let url { return url.deletingLastPathComponent() }
        if let newDocumentFolder { return newDocumentFolder }
        return await resolveSaveFolder()
    }

    /// The editor inserted an image link: save now rather than a second later, so a new document's
    /// file is on disk next to its `images/` folder.
    func imageLinkInserted() async {
        await flush()
    }

    /// Which document is open: it changes when another document (an opened file, New Document)
    /// takes this one's place, and stays the same while this one is first saved or renamed.
    var imageInsertionDocumentIdentity: Int { documentGeneration }

    /// Write's picture pill finds a linked file beside the document (`ImageInsertionHost`).
    var imageDocumentDirectory: URL? { documentDirectory }

    /// An image could not be written beside the document: show the short notice, which goes
    /// away by itself. Nothing is written anywhere else (an absolute path to the app's own
    /// container would not travel with the document).
    func imageCouldNotBeSaved() {
        imageSaveFailed = true
        imageNoticeTask?.cancel()
        imageNoticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration())
            guard !Task.isCancelled else { return }
            self?.imageSaveFailed = false
        }
    }

    private func setLastSyncedText(_ newValue: String) {
        lastSyncedText = newValue
        syncGeneration += 1
    }

    /// `flush`, inside a background-task assertion, for the scene going inactive or to the
    /// background: the text must be on disk before iOS may suspend the app. The save runs at once
    /// when the folder is known; at launch it finishes once the folder is.
    func flushForBackground(using tasks: any BackgroundTaskAsserting = UIApplication.shared) {
        let assertion = BackgroundAssertion()
        assertion.identifier = tasks.beginAssertion(name: "Save document") {
            assertion.end(using: tasks)
        }
        // The latest fingerprints go to the synced store now (only if anything made the records).
        defer { changeMarkRecords?.existing?.flushNow() }
        if TextIdentity.same(text, lastSyncedText) || url != nil || newDocumentFolder != nil || saveFolder != nil {
            saveNow()
            history?.persist(text: text)
            // Shared History is written on a queue: on disk before the assertion ends.
            history?.flushPendingWrites()
            assertion.end(using: tasks)
        } else {
            Task {
                await self.flush()
                self.history?.flushPendingWrites()
                assertion.end(using: tasks)
            }
        }
    }

    /// The scene phases that save at once: leaving the foreground starts at `.inactive` (the app
    /// switcher, a call, Control Center), and iOS may suspend the app soon after `.background`.
    static func savesImmediately(on phase: ScenePhase) -> Bool {
        phase == .inactive || phase == .background
    }

    // MARK: - Live reload

    /// Reads the file again and applies `DocumentReloadPolicy.decide`. Returns the outcome, or nil
    /// when there is no file or it could not be read.
    ///
    /// The read runs off the main thread. If the document changed while it was in flight (our own
    /// save landed, the writer typed, another file opened), the result is stale: deciding on it
    /// could put older disk text back over a save that just happened. The file is then read again,
    /// a few times at most, and a result that is still stale is dropped.
    @discardableResult
    func applyExternalChange() async -> ReloadOutcome? {
        for _ in 0..<3 {
            guard let url else { return nil }
            let snapshotText = text
            let snapshotSynced = lastSyncedText
            let snapshotGeneration = syncGeneration
            let reader = self.reader
            let diskText = await Task.detached(operation: { reader.readText(at: url) }).value
            guard self.url == url,
                  text == snapshotText,
                  lastSyncedText == snapshotSynced,
                  syncGeneration == snapshotGeneration
            else { continue }
            guard let diskText else { return nil }

            let outcome = DocumentReloadPolicy.decide(
                diskText: diskText, currentText: text, lastSyncedText: lastSyncedText
            )
            if outcome == .reload {
                // The editor treats the new text as an outside replacement and clears its undo.
                let oldText = text
                text = diskText
                setLastSyncedText(diskText)
                history?.documentReloaded(text: diskText)
                // The text is on screen first; the orange follows from a diff off the main thread.
                markChanges(from: oldText, to: diskText)
                changeMarkRecords?.records.noteSeen(diskText, at: url)
            }
            return outcome
        }
        return nil
    }

    /// Diffs `old` against `new` (just applied by a reload) OFF the main thread: what changed is
    /// orange, earlier orange and AI ink are carried through. The marks land only if the text is
    /// still exactly `new` (UTF-16) and nothing synced meanwhile; a newer reload cancels this one.
    /// Until then the document has no marks. VoiceOver hears "Updated, N changes" once.
    private func markChanges(from old: String, to new: String) {
        let oldLength = (old as NSString).length
        let earlier = changeMarks.marks(forTextLength: oldLength)
        let newLength = (new as NSString).length
        changeMarks.clear(textLength: newLength)
        changeMarksTask?.cancel()
        let generation = syncGeneration
        let opened = documentGeneration
        changeMarksTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (TextMarks, TextMarks, Int) in
                let fresh = ChangedRanges.marks(from: old, to: new)
                let changed = earlier.changed.isEmpty ? fresh : ChangedRanges.marks(from: old, to: new, carrying: earlier.changed)
                let ai = ChangedRanges.carry(earlier.ai, from: old, to: new)
                return (changed, ai, fresh.count)
            }.value
            guard let self, !Task.isCancelled, self.syncGeneration == generation, self.documentGeneration == opened,
                  self.text.utf16.elementsEqual(new.utf16) else { return }
            self.changeMarks.set(changed: result.0, ai: result.1, textLength: newLength)
            if result.2 > 0 { ChromeAnnouncer.announce(Self.updatedAnnouncement(changes: result.2)) }
        }
    }

    /// VoiceOver's one word after a reload that marked text (never the editor's value).
    static func updatedAnnouncement(changes: Int) -> String {
        String(localized: "Updated, \(changes) changes")
    }

    /// Tests: waits for the latest reload's marks.
    func waitForChangeMarks() async {
        await changeMarksTask?.value
    }

    /// The scene became active again (the writer may have edited this file on another device
    /// meanwhile): the Mac's "a clean tab reconciles with disk on activation". The file is read
    /// again off the main thread through `applyExternalChange`, so unsaved edits are never
    /// replaced (`DocumentReloadPolicy`). If iCloud says the local copy is not current, its
    /// download starts and the document is reloaded once it is current (or `downloadTimeout`
    /// passes; the watcher still applies a later arrival).
    func reconcileWithDisk() async {
        guard let url else { return }
        activationGeneration += 1
        let activation = activationGeneration
        let opened = documentGeneration
        await applyExternalChange()
        let items = ubiquitousItems
        guard documentGeneration == opened, self.url == url,
              await Task.detached(operation: { items.downloadState(url) }).value == .localCopyNotCurrent
        else { return }
        try? await Task.detached(operation: { try items.startDownloading(url) }).value
        let deadline = ContinuousClock.now.advanced(by: downloadTimeout)
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: Self.downloadPollInterval)
            guard activation == activationGeneration, documentGeneration == opened, self.url == url, !Task.isCancelled
            else { return }
            let (state, failed) = await Task.detached(operation: {
                (items.downloadState(url), items.downloadFailed(url))
            }).value
            if state == .current { break }
            if failed { return }
        }
        guard activation == activationGeneration, documentGeneration == opened, self.url == url else { return }
        await applyExternalChange()
    }

    /// Coalesces a burst of presenter callbacks into one reload, `debounceInterval` after the last.
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DocumentReloadPolicy.debounceInterval))
            guard !Task.isCancelled else { return }
            await self?.applyExternalChange()
        }
    }

    // MARK: - Watching

    private func startWatching(_ url: URL) {
        let watcher = DocumentFileWatcher(url: url)
        // @Sendable so the closures are not main-actor isolated: the presenter calls them on its
        // own queue, and they hop to the main actor.
        watcher.onChange = { @Sendable [weak self] in
            Task { @MainActor in self?.scheduleReload() }
        }
        let watcherID = ObjectIdentifier(watcher)
        watcher.onDelete = { @Sendable [weak self] in
            Task { @MainActor in
                guard let self, let current = self.watcher, ObjectIdentifier(current) == watcherID else { return }
                self.detachFromDeletedFile()
            }
        }
        watcher.onMove = { @Sendable [weak self] newURL in
            Task { @MainActor in
                guard let self, let current = self.watcher, ObjectIdentifier(current) == watcherID else { return }
                self.followMove(to: newURL)
            }
        }
        NSFileCoordinator.addFilePresenter(watcher)
        self.watcher = watcher
    }

    private func stopWatching() {
        reloadTask?.cancel()
        reloadTask = nil
        if let watcher {
            NSFileCoordinator.removeFilePresenter(watcher)
        }
        watcher = nil
    }

    /// The file was moved or renamed by someone else (Files, iCloud): keep editing it there. A move
    /// into a Trash folder (Files' Recently Deleted) is a delete, as on the Mac, where a trashed
    /// file's window keeps its text as unsaved content.
    private func followMove(to newURL: URL) {
        if Self.isTrashLocation(newURL) {
            detachFromDeletedFile()
            return
        }
        let oldURL = url
        stopWatching()
        url = newURL
        planner.fileWasRenamed(to: newURL.lastPathComponent)
        startWatching(newURL)
        if let oldURL {
            history?.fileMoved(from: oldURL, to: newURL)
            changeMarkRecords?.existing?.lastSeen.moved(from: oldURL, to: newURL)
        }
    }

    /// The writer renamed the open file in Files (or the folder holding it), and `FilesStore`
    /// moved it to `newURL` through a coordinated move. The document follows it at once, before
    /// any autosave can run, and its name never follows the first line again: the writer chose
    /// it. The presenter also hears the move; whichever arrives second finds nothing to do.
    func userRenamed(to newURL: URL) {
        guard let url else { return }
        if url.standardizedFileURL != newURL.standardizedFileURL {
            stopWatching()
            self.url = newURL
            planner.fileWasRenamed(to: newURL.lastPathComponent)
            startWatching(newURL)
            history?.fileMoved(from: url, to: newURL)
            // FilesStore moves the record with the file it renamed; a second move finds nothing.
            changeMarkRecords?.existing?.lastSeen.moved(from: url, to: newURL)
        } else {
            planner.markRenamedByUser()
        }
    }

    /// `FilesStore` moved `trashedURL` to the Trash. When it is the open file, the document lets
    /// go of it at once, by the same rule as a delete elsewhere: the text stays on screen and is
    /// never written back to that path.
    func fileWasTrashed(at trashedURL: URL) {
        guard let url, url.standardizedFileURL.resolvingSymlinksInPath() == trashedURL.standardizedFileURL.resolvingSymlinksInPath()
        else { return }
        detachFromDeletedFile()
    }

    /// The file was deleted by someone else. Keep the text on screen, but never write to that path
    /// again: the document becomes new. Text that had reached the file is not saved again until it
    /// changes. Keystrokes still waiting for their autosave stay unsaved work, so the next flush
    /// (the next keystroke's autosave, or leaving the foreground) gives them a new file named from
    /// the first line, as the Mac keeps a trashed file's text as unsaved work. Until 2026-12-11
    /// they were marked synced here and lost when iOS ended the app.
    private func detachFromDeletedFile() {
        // The text stays, but it is no longer that file: History lets go of it too.
        history?.close(text: text)
        autosaveTask?.cancel()
        autosaveTask = nil
        stopWatching()
        releaseSecurityScope()
        url = nil
        // A new generation either way, so a reload of the deleted file still in flight is dropped.
        setLastSyncedText(lastSyncedText)
        planner = AutosavePlanner(existingFileName: nil, isNamedFromFirstLine: true)
        // Text the deleted file never got is saved as a new note on the usual delay, not only
        // when the app goes to the background.
        if !TextIdentity.same(text, lastSyncedText) { scheduleAutosave() }
    }

    /// True for a URL inside a Trash folder: a path component `.Trash` or `Trash`, or a place the
    /// system's trash directory contains.
    nonisolated static func isTrashLocation(_ url: URL) -> Bool {
        if url.pathComponents.contains(where: { $0 == ".Trash" || $0 == "Trash" }) { return true }
        var relationship = FileManager.URLRelationship.other
        if (try? FileManager.default.getRelationship(
            &relationship, of: .trashDirectory, in: .allDomainsMask, toItemAt: url
        )) != nil, relationship == .contains {
            return true
        }
        return false
    }

    private func releaseSecurityScope() {
        securityScopedURL?.stopAccessingSecurityScopedResource()
        securityScopedURL = nil
        for imageURL in reconnectedImageURLs {
            imageURL.stopAccessingSecurityScopedResource()
        }
        reconnectedImageURLs = []
    }

    // MARK: - Disk

    enum WriteResult: Equatable {
        case written
        /// A new file's name was taken just before the write; nothing was overwritten.
        case fileExists
        case failed
    }

    /// A coordinated write of `text`'s exact bytes to `url`. This document's own presenter is
    /// passed to the coordinator, so the write is not reported back to it as an external change.
    /// With `replaceExisting` false (a new file), a file that appeared at that name meanwhile is
    /// never overwritten: the result is `.fileExists`.
    private func coordinatedWrite(_ text: String, to url: URL, replaceExisting: Bool) -> WriteResult {
        var coordinationError: NSError?
        var writeError: Error?
        let writer = self.writer
        // Encoded once: the fingerprint is of the exact bytes written.
        let data = MarkdownFileCodec.encode(text)
        NSFileCoordinator(filePresenter: watcher)
            .coordinate(writingItemAt: url, options: replaceExisting ? .forReplacing : [], error: &coordinationError) { writeURL in
                do {
                    try writer.write(data, to: writeURL, replaceExisting: replaceExisting)
                } catch {
                    writeError = error
                }
            }
        if !replaceExisting, let error = writeError as? CocoaError, error.code == .fileWriteFileExists {
            return .fileExists
        }
        if let error = coordinationError ?? writeError {
            log.error("Autosave could not write \(url.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .public)")
            return .failed
        }
        // Lineform's own bytes: never a dot, and seen.
        changeMarkRecords?.records.noteWrite(data, to: url)
        return .written
    }

    /// A coordinated rename, announced to other presenters with `item(at:willMoveTo:)` and
    /// `item(at:didMoveTo:)`.
    private func coordinatedMove(from source: URL, to destination: URL) -> Bool {
        let coordinator = NSFileCoordinator(filePresenter: watcher)
        var coordinationError: NSError?
        var moveError: Error?
        coordinator.coordinate(
            writingItemAt: source, options: .forMoving,
            writingItemAt: destination, options: .forReplacing,
            error: &coordinationError
        ) { from, to in
            coordinator.item(at: from, willMoveTo: to)
            do {
                try FileManager.default.moveItem(at: from, to: to)
                coordinator.item(at: from, didMoveTo: to)
            } catch {
                moveError = error
            }
        }
        if let error = coordinationError ?? moveError {
            log.error("Autosave could not rename \(source.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .public)")
            return false
        }
        return true
    }

    /// The file names in `folder`, with an iCloud placeholder counted under its real name.
    private static func existingNames(in folder: URL) -> Set<String> {
        let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(entries.compactMap(OutlineFileScanner.realName(ofEntry:)))
    }
}

/// Begins and ends the background-task assertion around the background flush. `UIApplication`
/// is the real one; tests record the calls instead.
@MainActor
protocol BackgroundTaskAsserting {
    func beginAssertion(name: String, expiration: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier
    func endAssertion(_ identifier: UIBackgroundTaskIdentifier)
}

extension UIApplication: BackgroundTaskAsserting {
    func beginAssertion(name: String, expiration: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier {
        beginBackgroundTask(withName: name) { MainActor.assumeIsolated { expiration() } }
    }

    func endAssertion(_ identifier: UIBackgroundTaskIdentifier) {
        endBackgroundTask(identifier)
    }
}

/// Ends a background-task assertion exactly once, whether the flush finishes or time runs out.
@MainActor
private final class BackgroundAssertion {
    var identifier = UIBackgroundTaskIdentifier.invalid

    func end(using tasks: any BackgroundTaskAsserting) {
        guard identifier != .invalid else { return }
        tasks.endAssertion(identifier)
        identifier = .invalid
    }
}

/// Writes a document's bytes inside the coordinated save. The real one writes to disk; tests
/// inject failures and last-moment collisions.
protocol DocumentFileWriting: Sendable {
    /// Writes `data` to `url`. With `replaceExisting` false, throws
    /// `CocoaError(.fileWriteFileExists)` instead of overwriting a file already there.
    func write(_ data: Data, to url: URL, replaceExisting: Bool) throws
}

struct FileSystemDocumentWriter: DocumentFileWriting {
    func write(_ data: Data, to url: URL, replaceExisting: Bool) throws {
        // `.withoutOverwriting` cannot be combined with `.atomic`; it creates the file
        // exclusively, so a file that appeared at the last moment is never replaced.
        try data.write(to: url, options: replaceExisting ? .atomic : .withoutOverwriting)
    }
}

/// Where an iCloud file stands locally.
enum UbiquitousDownloadState: Equatable, Sendable {
    /// Not an iCloud item, or downloaded and current: read it.
    case current
    /// A full local copy exists but a newer version is in iCloud (or iCloud can't be reached to
    /// tell): read the local copy; the download brings the current version as a reload.
    case localCopyNotCurrent
    /// No local copy yet (only a `.Name.md.icloud` placeholder): download before reading.
    case notDownloaded
}

/// Where an iCloud file stands, and starting its download. The real one asks the file system;
/// tests inject a fake.
protocol UbiquitousItemAccessing: Sendable {
    func downloadState(_ url: URL) -> UbiquitousDownloadState
    func startDownloading(_ url: URL) throws
    /// True when iCloud reports an error downloading the item
    /// (`ubiquitousItemDownloadingErrorKey`): an open waiting for it stops.
    func downloadFailed(_ url: URL) -> Bool
}

extension UbiquitousItemAccessing {
    func downloadFailed(_ url: URL) -> Bool { false }
}

struct LiveUbiquitousItems: UbiquitousItemAccessing {
    func downloadState(_ url: URL) -> UbiquitousDownloadState {
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent("." + url.lastPathComponent + ".icloud")
        if FileManager.default.fileExists(atPath: placeholder.path),
           !FileManager.default.fileExists(atPath: url.path) {
            return .notDownloaded
        }
        // A fresh URL value each time: `URL` caches resource values per instance.
        let fresh = URL(fileURLWithPath: url.path)
        guard let values = try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              values.isUbiquitousItem == true,
              let status = values.ubiquitousItemDownloadingStatus
        else { return .current }
        switch status {
        case .current: return .current
        case .downloaded: return .localCopyNotCurrent
        default:
            return FileManager.default.fileExists(atPath: url.path) ? .localCopyNotCurrent : .notDownloaded
        }
    }

    func startDownloading(_ url: URL) throws {
        let downloader: any UbiquitousItemDownloader = FileManager.default
        try downloader.startDownloadingUbiquitousItem(at: url)
    }

    func downloadFailed(_ url: URL) -> Bool {
        // A fresh URL value each time: `URL` caches resource values per instance.
        let fresh = URL(fileURLWithPath: url.path)
        let values = try? fresh.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey])
        return values?.ubiquitousItemDownloadingError != nil
    }
}

/// The Mac's Convert to Plain Text / Convert to Markdown state machine, verbatim from
/// `LineformDocument.convertMarkdownToPlainText` and `restoreConvertedMarkdown`
/// (`Lineform/Documents/LineformDocument.swift`), over a copy of the document's state. The
/// conversion itself is the package's `MarkdownPlainTextConverter`: it splits lines on "\n" only
/// (never `CharacterSet.newlines`, so CRLF survives) and keeps code and display math verbatim.
struct TextFormatConversion {
    var text: String
    var textFormat: LineformTextFormat
    var plainTextConversion: MarkdownPlainTextConversion?

    @discardableResult
    mutating func convertMarkdownToPlainText(selectedRange: NSRange? = nil) -> NSRange? {
        guard textFormat == .markdown else {
            return plainTextConversion?.range
        }

        let nsText = text as NSString
        let conversionRange: NSRange
        if let selectedRange, selectedRange.length > 0 {
            conversionRange = selectedRange
        } else {
            conversionRange = NSRange(location: 0, length: nsText.length)
        }

        guard conversionRange.length > 0, NSMaxRange(conversionRange) <= nsText.length else {
            return nil
        }

        let originalMarkdown = nsText.substring(with: conversionRange)
        let plainText = MarkdownPlainTextConverter.plainText(from: originalMarkdown)
        let replacementRange = NSRange(location: conversionRange.location, length: (plainText as NSString).length)

        guard let swiftRange = Range(conversionRange, in: text) else {
            return nil
        }

        text.replaceSubrange(swiftRange, with: plainText)
        plainTextConversion = MarkdownPlainTextConversion(
            originalMarkdown: originalMarkdown,
            plainText: plainText,
            range: replacementRange
        )
        textFormat = .plainText
        return replacementRange
    }

    @discardableResult
    mutating func restoreConvertedMarkdown() -> NSRange? {
        if
            let conversion = plainTextConversion,
            let edit = conversion.restoredMarkdown(in: text)
        {
            text = edit.text
            plainTextConversion = nil
            textFormat = .markdown
            return edit.selectedRange
        }

        // Only a document that actually holds a conversion goes back to `.markdown`. A `.txt`
        // file opened from disk has `textFormat == .plainText` and no conversion, and flipping it
        // here made the next write take the lossy `plainTextData()` branch — running the Markdown
        // stripper over the user's plain-text file and deleting its fenced-code lines, link URLs,
        // and every leading marker.
        plainTextConversion = nil
        return nil
    }
}
