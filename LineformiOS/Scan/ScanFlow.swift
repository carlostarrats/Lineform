import AVFoundation
import Foundation
import LineformCore
import Observation
import SwiftUI
import UIKit

/// Scan a printed page (scan spec §3): Files' + ▸ Scan → Apple's document camera → every page read
/// on the phone, one at a time, off the main thread → one basic Markdown note in the folder whose +
/// was tapped, opened in Read, with "Scanned N pages into “Title”".
///
/// The photos are never written anywhere: each is made when its page is read and released after.
/// The note is made the way New Lineform Note makes one (`newDocument(in:)`, `edit`, `flush`), so
/// it is named from its first line, created with a non-replacing write (which records its save
/// fingerprint, `ChangeMarkRecords.noteWrite`) and autosaved from then on. When the open document
/// cannot be put away, the note is written beside it in the same folder instead; the scanned text
/// is never dropped.
@MainActor
@Observable
final class ScanFlow {
    /// How a scan ended, for tests and the screen.
    enum Outcome: Equatable {
        /// The note is the open document, saved at this URL.
        case saved(URL)
        /// The open document could not be put away; the note was written beside it at this URL.
        case savedBeside(URL)
        /// The note is the open document, but its save failed: the save notice shows, the text
        /// stays on screen and the next save retries.
        case notSaved
        /// Neither the document nor the side write could be saved: the text is held and written
        /// again when a save next succeeds (`retryHeldNote`).
        case held
        case noText
        case cancelled
        /// The system ended the reading (its background time ran out): nothing saved, nothing shown.
        case endedBySystem
    }

    /// While pages are read: how many.
    private(set) var readingPageCount: Int?
    /// Apple's camera is on screen for this folder.
    var isShowingCamera = false
    /// Camera access is off: the screen asks to open Settings.
    var isShowingCameraOff = false
    /// The folder whose + was tapped.
    private(set) var folder: URL?
    /// A scanned note that could not be written anywhere yet, with its page count.
    private(set) var heldNote: (text: String, folder: URL, pages: Int)?

    /// Called once the camera saved its pages, before reading starts: the word menu closes to the
    /// page, where the progress shows.
    @ObservationIgnored var onWillRead: (() -> Void)?
    /// Called when the scanned text is in the open document: the screen switches to Read.
    @ObservationIgnored var onShowInRead: (() -> Void)?

    @ObservationIgnored private let document: OpenDocument
    @ObservationIgnored private let recognizer: any ScanTextRecognizing
    @ObservationIgnored private let tasks: any BackgroundTaskAsserting
    @ObservationIgnored private let cameraAuthorization: () -> AVAuthorizationStatus
    @ObservationIgnored private var readingTask: Task<Outcome, Never>?
    @ObservationIgnored private var cancelRequested = false
    @ObservationIgnored private var endedBySystem = false

    init(
        document: OpenDocument,
        recognizer: (any ScanTextRecognizing)? = nil,
        tasks: (any BackgroundTaskAsserting)? = nil,
        cameraAuthorization: @escaping () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .video) }
    ) {
        self.document = document
        self.recognizer = recognizer ?? Self.defaultRecognizer
        self.tasks = tasks ?? UIApplication.shared
        self.cameraAuthorization = cameraAuthorization
    }

    /// Whether the + offers Scan: only where Apple's document camera works (never the Simulator).
    static var isAvailable: Bool {
        #if DEBUG
        if isDebugPreview { return true }
        #endif
        return DocumentCamera.isSupported
    }

    private static var defaultRecognizer: any ScanTextRecognizing {
        #if DEBUG
        if isDebugPreview { return DebugScanSample() }
        #endif
        return VisionScanTextRecognizer()
    }

    // MARK: - Strings

    static func readingNotice(pages: Int) -> String { String(localized: "Reading \(pages) pages…") }
    static func scannedNotice(pages: Int, name: String) -> String { String(localized: "Scanned \(pages) pages into “\(name)”") }
    static var noTextNotice: String { String(localized: "No text found on these pages.") }
    static var cameraOffNotice: String { String(localized: "Camera access is off. Turn it on in Settings › Lineform.") }
    static var documentChoice: String { String(localized: "Document") }
    static var scanChoice: String { String(localized: "Scan") }
    static var cancelTitle: String { String(localized: "Cancel") }
    static var settingsTitle: String { String(localized: "Settings") }

    /// The progress line while pages are read, else nil.
    var readingMessage: String? { readingPageCount.map(Self.readingNotice(pages:)) }

    // MARK: - The camera

    /// Scan from the + of `folder`. With camera access off, the screen says so (and offers
    /// Settings) instead; not yet asked, the camera comes up and iOS asks with the purpose string.
    func begin(in folder: URL) {
        guard readingTask == nil else { return }
        self.folder = folder
        #if DEBUG
        if Self.isDebugPreview {
            cameraFinished(.saved(DebugScanSample()))
            return
        }
        #endif
        switch cameraAuthorization() {
        case .denied, .restricted:
            isShowingCameraOff = true
        default:
            isShowingCamera = true
        }
    }

    /// The camera closed. Save reads its pages; Cancel (or a camera error) leaves everything as
    /// it was.
    func cameraFinished(_ outcome: DocumentCamera.Outcome) {
        isShowingCamera = false
        guard case .saved(let source) = outcome, let folder else {
            folder = nil
            return
        }
        onWillRead?()
        readingTask = Task { [weak self] in
            guard let self else { return .cancelled }
            return await self.read(source, into: folder)
        }
    }

    /// Cancel on the progress line: reading stops; nothing is created and nothing more is shown.
    func cancelReading() {
        cancelRequested = true
        readingTask?.cancel()
    }

    /// Waits for the reading in flight, if any (tests).
    func waitForReading() async -> Outcome? {
        await readingTask?.value
    }

    // MARK: - Reading

    /// Reads every page of `source` in order, one at a time, inside a background-task assertion,
    /// then saves the note into `folder`.
    @discardableResult
    func read(_ source: any ScanPageSource, into folder: URL) async -> Outcome {
        cancelRequested = false
        endedBySystem = false
        let pageCount = source.pageCount
        readingPageCount = pageCount
        var assertion = UIBackgroundTaskIdentifier.invalid
        assertion = tasks.beginAssertion(name: "Read scanned pages") { [weak self] in
            self?.endedBySystem = true
            self?.readingTask?.cancel()
            if assertion != .invalid { self?.tasks.endAssertion(assertion) }
            assertion = .invalid
        }
        defer {
            if assertion != .invalid { tasks.endAssertion(assertion) }
            readingPageCount = nil
            readingTask = nil
            self.folder = nil
        }

        var pages: [[ScanBlock]] = []
        for index in 0..<pageCount {
            if let stop = stopped() { return stop }
            do {
                if let page = try await recognizer.recognizePage(index, of: source) {
                    pages.append(ScanLayout.blocks(for: page))
                }
            } catch {
                // A page Vision could not read is left out; a cancel ends the scan.
                if let stop = stopped() { return stop }
            }
        }
        if let stop = stopped() { return stop }
        readingPageCount = nil

        guard let markdown = ScanMarkdownBuilder.markdown(pages: pages) else {
            document.showNotice(Self.noTextNotice)
            return .noText
        }
        return await save(markdown, pages: pageCount, into: folder)
    }

    private func stopped() -> Outcome? {
        if endedBySystem { return .endedBySystem }
        if cancelRequested || Task.isCancelled { return .cancelled }
        return nil
    }

    // MARK: - Saving

    private func save(_ markdown: String, pages: Int, into folder: URL) async -> Outcome {
        if await document.newDocument(in: folder) {
            document.edit(markdown)
            onShowInRead?()
            guard await document.flush(), let url = document.url else {
                // `saveFailed`'s notice shows; the text is on screen and the next save retries.
                return .notSaved
            }
            document.showNotice(Self.scannedNotice(pages: pages, name: Self.baseName(of: url)))
            return .saved(url)
        }
        // The open document could not be put away (its save failed, or another open took over):
        // the note goes beside it, in the folder the writer chose.
        if let url = await document.saveNewNoteBeside(markdown, in: folder) {
            document.showNotice(Self.scannedNotice(pages: pages, name: Self.baseName(of: url)))
            return .savedBeside(url)
        }
        heldNote = (markdown, folder, pages)
        return .held
    }

    /// A held note is written again once saving works (the screen calls this when a save
    /// succeeds again or the app becomes active).
    @discardableResult
    func retryHeldNote() async -> URL? {
        guard let held = heldNote else { return nil }
        guard let url = await document.saveNewNoteBeside(held.text, in: held.folder) else { return nil }
        heldNote = nil
        document.showNotice(Self.scannedNotice(pages: held.pages, name: Self.baseName(of: url)))
        return url
    }

    static func baseName(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }
}

extension EnvironmentValues {
    /// The screen's Scan, for Files' + pop-up. Nil: the + makes a document straight away.
    @Entry var scanFlow: ScanFlow? = nil
}

#if DEBUG
extension ScanFlow {
    /// `-LineformScanPreview` (Debug only): the Simulator has no document camera, so for a review
    /// of the + pop-up and everything after the camera, Scan skips the camera and reads two sample
    /// pages (the mockup's) through the real layout, builder and save.
    static var isDebugPreview: Bool {
        ProcessInfo.processInfo.arguments.contains("-LineformScanPreview")
    }
}

/// The mockup's two pages, as a recognizer would return them. Debug preview only.
struct DebugScanSample: ScanPageSource, ScanTextRecognizing {
    var pageCount: Int { 2 }

    func image(at index: Int) -> CGImage? { nil }

    func recognizePage(_ index: Int, of source: any ScanPageSource) async throws -> ScanPage? {
        try await Task.sleep(for: .milliseconds(600))
        func block(_ lines: [String], size: Double = 0.01, isTitle: Bool = false) -> ScanTextBlock {
            ScanTextBlock(lines: lines.map {
                ScanLine(text: $0, box: ScanBox(x: 0.1, y: 0, width: size * Double($0.count), height: size * 1.8))
            }, isTitle: isTitle)
        }
        if index == 0 {
            return ScanPage(blocks: [
                block(["Birds of the Estuary"], size: 0.023, isTitle: true),
                block(["Terns"], size: 0.017),
                block(["Common terns arrive in late April and nest on the", "shingle spit."]),
                block(["Where to look"], size: 0.016),
                block(["• The north end of the spit"]),
                block(["• The old jetty at low tide"]),
                block(["• Reed beds by the sluice"]),
            ])
        }
        return ScanPage(blocks: [
            block(["Waders"], size: 0.017),
            block(["Redshank and curlew feed on the mud as the tide", "drops."]),
        ])
    }
}
#endif
