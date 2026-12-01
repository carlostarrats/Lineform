import AppKit
import LineformCore

/// A note whose embedded images add up to `LargeEmbeddedImages.threshold` (mockup
/// `Lineform-mobile/docs/mockups/large-pictures-notice.html`, owner-approved 2026-11-30; the Mac uses the system alert, owner 2026-11-30), the
/// iPhone's notice in the Mac's window:
///
/// - No "Loading images…" pill on the Mac (unlike the iPhone): the window is not on screen until
///   the text is laid out, so a pill inside it could never be seen (built, measured, removed
///   2026-11-30).
/// - Once it is open, the system alert as a sheet: "Load this note faster?", Convert to Linked
///   Images (Return) and Not Now (Esc). Not Now is remembered for that note (`LargeImagesDecline`);
///   an untitled note gets no alert (there is no folder to put the images in).
/// - Convert writes every embedded picture into `images/` beside the note and rewrites the note as
///   ONE edit (one layout, one undo step). Format ▸ Image ▸ Convert to Linked Images runs it too.
extension LineformTextView {
    /// Offers the alert once the note's window is on screen and its file is known (a newly opened
    /// note's text goes in before either), over the laid-out page. Gives up after about 5 s (an
    /// untitled note never gets one).
    func offerConvertingLargeImagesSoon(attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.1)) { [weak self] in
            guard let self else { return }
            guard let window = self.window, window.isVisible, self.largeImagesNoteKey != nil else {
                if attempt < 50 { self.offerConvertingLargeImagesSoon(attempt: attempt + 1) }
                return
            }
            self.refreshEmbeddedImagePill()
            self.offerConvertingLargeImages()
        }
    }

    // MARK: - The alert

    /// The note's "Not Now" key. Nil for an untitled note.
    var largeImagesNoteKey: String? {
        largeImagesNoteURL?.standardizedFileURL.path
    }

    /// The system alert, as a sheet on the note's window (owner, 2026-11-30: native, never a drawn
    /// card): Convert to Linked Images is the default button (Return), Not Now cancels (Esc).
    func offerConvertingLargeImages() {
        guard isEditable, largeImagesAlert == nil, hasEmbeddedImagesToLink, imageInsertionDocumentDirectory != nil,
              let key = largeImagesNoteKey, !LargeImagesDecline.contains(key),
              let parent = window, parent.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Load this note faster?")
        alert.informativeText = String(localized: "Its embedded images slow it down.")
        alert.addButton(withTitle: String(localized: "Convert to Linked Images"))
        alert.addButton(withTitle: String(localized: "Not Now")).keyEquivalent = "\u{1b}"
        largeImagesAlert = alert
        alert.beginSheetModal(for: parent) { [weak self] response in
            self?.largeImagesAlert = nil
            switch response {
            case .alertFirstButtonReturn: self?.convertAllEmbeddedImagesToLinked()
            case .alertSecondButtonReturn: LargeImagesDecline.insert(key)
            default: break // closed because another note replaced this one: ask again next time
            }
        }
    }

    /// Takes the alert down without an answer (another text is going in).
    func withdrawLargeImagesAlert() {
        guard let alert = largeImagesAlert, let parent = window else { return }
        parent.endSheet(alert.window, returnCode: .abort)
    }

    // MARK: - Convert

    /// True when the note holds an embedded picture Convert would write (the live fold index: no
    /// scan of the text).
    var hasEmbeddedImagesToLink: Bool {
        guard let manager = layoutManager as? LineformEditorLayoutManager else { return false }
        return manager.foldLayout.index.folds.contains { $0.kind != .loose }
    }

    /// Format ▸ Image ▸ Convert to Linked Images.
    @objc func convertImagesToLinked(_ sender: Any?) {
        convertAllEmbeddedImagesToLinked()
    }

    /// Writes every embedded picture into `images/` beside the note and links it, as one undo
    /// step. A picture that cannot be written leaves the note exactly as it was, and no files.
    func convertAllEmbeddedImagesToLinked() {
        guard isEditable, offersImagePill, !hasMarkedText(), let directory = imageInsertionDocumentDirectory else {
            NSSound.beep()
            return
        }
        // A note opened on its own from Finder gives the sandbox that one file, not its folder:
        // ask once for the folder (remembered), then write.
        ImagesFolderAccess.withWriteAccess(to: directory, presentingOn: window) { [weak self] granted in
            guard granted else { return }
            self?.writeAndLinkEmbeddedImages(in: directory)
        }
    }

    private func writeAndLinkEmbeddedImages(in directory: URL) {
        guard isEditable, offersImagePill, !hasMarkedText() else { return }
        let snapshot = string
        let imagesFolder = directory.appendingPathComponent("images", isDirectory: true)
        let createdFolder = FileManager.default.fileExists(atPath: imagesFolder.path) ? nil : imagesFolder
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> LargeImagesConversion in
                let pictures = ImageEmbedding.embeddedPicturesToLink(in: snapshot as NSString)
                guard !pictures.isEmpty else { return .nothingToConvert }
                var paths: [Int: String] = [:]
                var written: [URL] = []
                for picture in pictures {
                    let trimmed = picture.name.trimmingCharacters(in: .whitespaces)
                    guard let bytes = ImageEmbedEncoder.fileBytes(for: picture.data),
                          let file = LineformTextView.writeNeverOverwritingFile(
                              bytes, preferredName: trimmed.isEmpty ? "image" : trimmed, ext: picture.data.format.fileExtension,
                              documentDirectory: directory, imagesFolderOnly: true
                          ) else {
                        LinkedImageFiles(files: written, createdFolder: createdFolder).discard()
                        return .failed
                    }
                    written.append(file.url)
                    paths[picture.destinationRange.location] = ImageLinkRewrite.markdownDestination(for: file.link)
                }
                return .written(pictures, paths, written)
            }.value
            guard case .written(let pictures, let paths, let written) = outcome else {
                if case .failed = outcome { NSSound.beep() }
                return
            }
            guard let self, self.applyLinkAll(pictures: pictures, paths: paths, snapshot: snapshot, written: LinkedImageFiles(files: written, createdFolder: createdFolder)) else {
                // Nothing changed in the note: no orphan files are left behind.
                LinkedImageFiles(files: written, createdFolder: createdFolder).discard()
                return
            }
        }
    }

    /// The rewrite as ONE edit, when the note is still exactly `snapshot`. Its undo step also takes
    /// the `written` files away (and Redo puts them back), so Undo leaves no files behind.
    private func applyLinkAll(
        pictures: [ImageEmbedding.EmbeddedPictureToLink], paths: [Int: String], snapshot: String, written: LinkedImageFiles
    ) -> Bool {
        guard isEditable, offersImagePill, !hasMarkedText(), string == snapshot else { return false }
        let text = snapshot as NSString
        guard let edit = ImageEmbedding.mergedEdit(ImageEmbedding.linkAllEdits(for: pictures, paths: paths, in: text), in: text)
        else { return false }
        let selection = selectedRange().location
        let manager = undoManager
        manager?.beginUndoGrouping()
        defer { manager?.endUndoGrouping() }
        guard applyEmbeddedImageEdits([edit], caret: selection <= edit.range.location ? selection : edit.range.location)
        else { return false }
        if let manager { written.registerUndo(with: manager) }
        return true
    }
}

private enum LargeImagesConversion: Sendable {
    case nothingToConvert
    case failed
    case written([ImageEmbedding.EmbeddedPictureToLink], [Int: String], [URL])
}

// MARK: - Folder access

/// Write access to the folder beside a note, for its `images/`. A note opened on its own (Finder,
/// File ▸ Open) gives the sandbox that one file and not its folder. The first Convert there asks
/// for the folder with the system open panel, already on that folder; the grant is kept as a
/// security-scoped bookmark, so the folder (and every note in it or below it) never asks again,
/// and its access is held for the rest of the session so Undo and Redo can move the files.
@MainActor
enum ImagesFolderAccess {
    static let defaultsKey = "LineformImagesFolderGrants"
    /// Grants kept (oldest dropped first).
    static let limit = 100
    private static var held: [String: URL] = [:]

    /// Whether `images/` can be written in `directory` right now.
    static func isWritable(_ directory: URL) -> Bool {
        let images = directory.appendingPathComponent("images", isDirectory: true)
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        if manager.fileExists(atPath: images.path, isDirectory: &isDirectory) {
            return isDirectory.boolValue && manager.isWritableFile(atPath: images.path)
        }
        return manager.isWritableFile(atPath: directory.path)
    }

    /// Calls `completion(true)` once `images/` in `directory` can be written: at once, from a
    /// remembered grant, or after the writer grants the folder. False (and nothing written) on
    /// Cancel, or when the folder cannot be written even then.
    static func withWriteAccess(to directory: URL, presentingOn window: NSWindow?, _ completion: @escaping @MainActor (Bool) -> Void) {
        if isWritable(directory) || (restoreGrant(covering: directory) && isWritable(directory)) {
            completion(true)
            return
        }
        guard let window else {
            NSSound.beep()
            completion(false)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = directory
        panel.prompt = String(localized: "Grant Access")
        panel.message = String(localized: "Choose this note’s folder so Lineform can save its images there.")
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let folder = panel.url, contains(folder, directory) else {
                if response == .OK { NSSound.beep() }
                completion(false)
                return
            }
            hold(folder)
            remember(folder)
            let writable = isWritable(directory)
            if !writable { NSSound.beep() }
            completion(writable)
        }
    }

    /// `folder` is `directory` or one of its parents.
    static func contains(_ folder: URL, _ directory: URL) -> Bool {
        let parent = folder.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let child = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        return child.count >= parent.count && Array(child.prefix(parent.count)) == parent
    }

    private static func hold(_ folder: URL) {
        let key = folder.standardizedFileURL.path
        guard held[key] == nil, folder.startAccessingSecurityScopedResource() else { return }
        held[key] = folder
    }

    private static func grants() -> [[String: Any]] {
        UserDefaults.standard.array(forKey: defaultsKey) as? [[String: Any]] ?? []
    }

    private static func remember(_ folder: URL) {
        guard let bookmark = try? folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return }
        let path = folder.standardizedFileURL.path
        var list = grants().filter { ($0["path"] as? String) != path }
        list.append(["path": path, "bookmark": bookmark])
        UserDefaults.standard.set(Array(list.suffix(limit)), forKey: defaultsKey)
    }

    /// Re-opens a remembered grant for `directory` or a folder above it. True when one was held.
    private static func restoreGrant(covering directory: URL) -> Bool {
        for entry in grants().reversed() {
            guard let path = entry["path"] as? String, let data = entry["bookmark"] as? Data,
                  contains(URL(fileURLWithPath: path, isDirectory: true), directory) else { continue }
            var stale = false
            guard let folder = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
            else { continue }
            hold(folder)
            if stale { remember(folder) }
            return true
        }
        return false
    }
}

