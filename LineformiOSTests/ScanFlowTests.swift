import AVFoundation
import LineformCore
import XCTest
@testable import LineformiOS

/// Scan (scan spec §9): a fake recognizer and a temporary folder stand in for the camera and
/// Vision. The note lands as exactly one `.md` in the folder whose + was tapped, named from its
/// title; nothing is created on any cancel, a system end or an empty scan; the open document's
/// text is never lost; the screen goes to Read; the notice names the real file.
@MainActor
final class ScanFlowTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("scan-flow-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: - Fakes

    private struct Pages: ScanPageSource {
        var pageCount: Int
        func image(at index: Int) -> CGImage? { nil }
    }

    private struct Recognizer: ScanTextRecognizing {
        var pages: [ScanPage]
        var onPage: (@Sendable @MainActor (Int) async -> Void)?

        func recognizePage(_ index: Int, of source: any ScanPageSource) async throws -> ScanPage? {
            await onPage?(index)
            return pages[index]
        }
    }

    @MainActor
    private final class Tasks: BackgroundTaskAsserting {
        var expiration: (@MainActor () -> Void)?
        var begun = 0
        var ended = 0
        func beginAssertion(name: String, expiration: @escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier {
            begun += 1
            self.expiration = expiration
            return UIBackgroundTaskIdentifier(rawValue: begun)
        }
        func endAssertion(_ identifier: UIBackgroundTaskIdentifier) { ended += 1 }
    }

    @MainActor
    private final class FlowBox {
        var flow: ScanFlow?
    }

    private func block(_ lines: [String], size: Double = 0.01, isTitle: Bool = false) -> ScanTextBlock {
        ScanTextBlock(lines: lines.map {
            ScanLine(text: $0, box: ScanBox(x: 0.1, y: 0, width: size * Double($0.count), height: size * 1.8))
        }, isTitle: isTitle)
    }

    private var birds: [ScanPage] {
        [
            ScanPage(blocks: [
                block(["Birds of the Estuary"], size: 0.023, isTitle: true),
                block(["Common terns arrive in late April and nest on the", "shingle spit"]),
            ]),
            ScanPage(blocks: [block(["at the mouth of the river."]), block(["• Reed beds by the sluice"])]),
        ]
    }

    private func makeDocument(writer: any DocumentFileWriting = FileSystemDocumentWriter()) -> OpenDocument {
        let saveFolder = folder!
        return OpenDocument(folderProvider: { saveFolder }, writer: writer)
    }

    private func files(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: - Saving

    func testScanFromARootSavesOneMarkdownFileNamedFromItsTitle() async throws {
        let document = makeDocument()
        var showedRead = false
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks())
        flow.onShowInRead = { showedRead = true }

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        let url = folder.appendingPathComponent("Birds of the Estuary.md")
        XCTAssertEqual(outcome, .saved(url))
        XCTAssertEqual(try files(in: folder), ["Birds of the Estuary.md"], "one .md and no image anywhere")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), """
        # Birds of the Estuary

        Common terns arrive in late April and nest on the shingle spit at the mouth of the river.

        - Reed beds by the sluice

        """)
        XCTAssertEqual(document.url, url)
        XCTAssertTrue(showedRead, "the note opens in Read")
        XCTAssertEqual(document.openNotice, ScanFlow.scannedNotice(pages: 2, name: "Birds of the Estuary"))
        XCTAssertNil(flow.readingMessage)
    }

    func testScanFromAFolderSavesThereAndNeverReplacesAnExistingFile() async throws {
        let sub = folder.appendingPathComponent("Field trips", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let existing = sub.appendingPathComponent("Birds of the Estuary.md")
        try "Mine. Do not touch.".write(to: existing, atomically: true, encoding: .utf8)
        let document = makeDocument()
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: [birds[0]]), tasks: Tasks())

        let outcome = await flow.read(Pages(pageCount: 1), into: sub)

        let url = sub.appendingPathComponent("Birds of the Estuary 2.md")
        XCTAssertEqual(outcome, .saved(url))
        XCTAssertEqual(try files(in: sub), ["Birds of the Estuary 2.md", "Birds of the Estuary.md"])
        XCTAssertEqual(try files(in: folder), ["Field trips"], "nothing in the root")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "Mine. Do not touch.")
        XCTAssertEqual(document.openNotice, ScanFlow.scannedNotice(pages: 1, name: "Birds of the Estuary 2"))
        XCTAssertTrue(ScanFlow.scannedNotice(pages: 1, name: "X").contains("1 page into"), "the one-page form")
    }

    func testTheCameraPathReadsAndSavesToo() async throws {
        let document = makeDocument()
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks(),
                            cameraAuthorization: { .authorized })
        var menuClosed = false
        flow.onWillRead = { menuClosed = true }

        flow.begin(in: folder)
        XCTAssertTrue(flow.isShowingCamera)
        flow.cameraFinished(.saved(Pages(pageCount: 2)))
        XCTAssertFalse(flow.isShowingCamera)
        XCTAssertTrue(menuClosed)
        let outcome = await flow.waitForReading()

        XCTAssertEqual(outcome, .saved(folder.appendingPathComponent("Birds of the Estuary.md")))
    }

    // MARK: - Nothing created

    func testCameraCancelCreatesNothing() async throws {
        let document = makeDocument()
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks(),
                            cameraAuthorization: { .notDetermined })
        flow.begin(in: folder)
        XCTAssertTrue(flow.isShowingCamera, "not yet asked: the camera comes up and iOS asks")
        flow.cameraFinished(.cancelled)

        XCTAssertFalse(flow.isShowingCamera)
        let outcome = await flow.waitForReading()
        XCTAssertNil(outcome)
        XCTAssertEqual(try files(in: folder), [])
        XCTAssertNil(document.openNotice)
    }

    func testCameraAccessOffShowsTheSettingsPromptAndNoCamera() throws {
        for status in [AVAuthorizationStatus.denied, .restricted] {
            let flow = ScanFlow(document: makeDocument(), recognizer: Recognizer(pages: birds), tasks: Tasks(),
                                cameraAuthorization: { status })
            flow.begin(in: folder)
            XCTAssertFalse(flow.isShowingCamera)
            XCTAssertTrue(flow.isShowingCameraOff)
        }
        XCTAssertEqual(try files(in: folder), [])
    }

    func testCancelWhileReadingCreatesNothing() async throws {
        let document = makeDocument()
        let box = FlowBox()
        let recognizer = Recognizer(pages: birds) { index in
            if index == 1 { box.flow?.cancelReading() }
        }
        let flow = ScanFlow(document: document, recognizer: recognizer, tasks: Tasks())
        box.flow = flow

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        XCTAssertEqual(outcome, .cancelled)
        XCTAssertEqual(try files(in: folder), [])
        XCTAssertNil(document.openNotice)
        XCTAssertNil(flow.readingMessage)
    }

    func testWhenTheSystemEndsTheScanNothingIsCreatedOrShown() async throws {
        let document = makeDocument()
        let tasks = Tasks()
        let recognizer = Recognizer(pages: birds) { _ in tasks.expiration?() }
        let flow = ScanFlow(document: document, recognizer: recognizer, tasks: tasks)

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        XCTAssertEqual(outcome, .endedBySystem)
        XCTAssertEqual(try files(in: folder), [])
        XCTAssertNil(document.openNotice)
        XCTAssertEqual(tasks.begun, tasks.ended, "the assertion is ended exactly once")
    }

    func testNoTextFoundCreatesNothingAndSaysSo() async throws {
        let document = makeDocument()
        document.edit("My open draft")
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: [ScanPage(blocks: [block(["   "])])]), tasks: Tasks())

        let outcome = await flow.read(Pages(pageCount: 1), into: folder)

        XCTAssertEqual(outcome, .noText)
        XCTAssertEqual(document.openNotice, ScanFlow.noTextNotice)
        XCTAssertEqual(document.text, "My open draft", "the current document stays")
        XCTAssertNil(document.url)
    }

    // MARK: - The text is never lost

    func testWhenTheOpenDocumentCannotBeSavedTheScanGoesBesideIt() async throws {
        // The open draft's save fails once; the side write then succeeds.
        let document = makeDocument(writer: FailingWriter(failures: 1))
        document.edit("My unsaved draft")
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks())

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        let url = folder.appendingPathComponent("Birds of the Estuary.md")
        XCTAssertEqual(outcome, .savedBeside(url))
        XCTAssertEqual(document.text, "My unsaved draft", "the open document's text is kept")
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).hasPrefix("# Birds of the Estuary\n"))
    }

    func testAnUnwritableFolderKeepsTheTextOnScreenWithTheSaveNotice() async throws {
        let document = makeDocument(writer: FailingWriter())
        var showedRead = false
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks())
        flow.onShowInRead = { showedRead = true }

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        XCTAssertEqual(outcome, .notSaved)
        XCTAssertTrue(document.text.hasPrefix("# Birds of the Estuary"), "the scanned text is in the document")
        XCTAssertTrue(document.saveFailed, "the save notice shows; the next save retries")
        XCTAssertNil(document.openNotice, "no Scanned… notice before a write is confirmed")
        XCTAssertTrue(showedRead)
        XCTAssertEqual(try files(in: folder), [])
    }

    func testWhenNothingCanBeWrittenTheScanIsHeldNotDropped() async throws {
        let document = makeDocument(writer: FailingWriter())
        document.edit("My unsaved draft")
        let flow = ScanFlow(document: document, recognizer: Recognizer(pages: birds), tasks: Tasks())

        let outcome = await flow.read(Pages(pageCount: 2), into: folder)

        XCTAssertEqual(outcome, .held)
        XCTAssertEqual(document.text, "My unsaved draft")
        XCTAssertTrue(try XCTUnwrap(flow.heldNote).text.hasPrefix("# Birds of the Estuary"))
        let retried = await flow.retryHeldNote()
        XCTAssertNil(retried, "still unwritable: still held")
        XCTAssertNotNil(flow.heldNote)
    }
}
