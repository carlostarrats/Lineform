import AppKit
import SwiftUI
import XCTest
@testable import Lineform
@testable import LineformCore

/// Hosted-window drawer/inspector motion tests, quarantined into the opt-in
/// `LineformHosted` test plan (run with `-testPlan LineformHosted`).
///
/// These tests build a real `NSWindow` + `NSHostingView` editor inside the unit-test
/// process and sample sub-second animations. That is powerful — it protects real UI
/// motion regressions — but it is also outside what XCTest unit bundles support well:
/// the tests are load-sensitive (they fail spuriously with Xcode open or the machine
/// busy) and SwiftUI/AppKit window lifecycles inside the test host intermittently
/// over-release during autorelease-pool drains, crashing the *test host* (never the
/// app) either per-test (XCTMemoryChecker) or at process exit
/// (`_NSWindowTransformAnimation` dealloc). Two spot-fix attempts (closing the window
/// in teardown; `animationBehavior = .none`) each surfaced a new over-release
/// elsewhere, so the durable fix is placement, not patching: the default test plan
/// skips this class (and `LiveReloadScrollTests`), keeping everyday `xcodebuild test`
/// fast, deterministic, and crash-free, while these tests remain fully runnable on
/// demand — run them on a quiet machine before releases that touch editor motion.
///
/// Do not weaken or delete these tests; see CLAUDE.md ("Verification Commands").
final class EditorDrawerMotionHostedTests: XCTestCase {
    @MainActor
    private final class SaveCompletionDocument: NSDocument {
        var saveSucceeded = true
        var isDeliveringSaveCompletion = false
        var nativeSaveCallCount = 0

        override func save(withDelegate delegate: Any?, didSave didSaveSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
            nativeSaveCallCount += 1
            guard let delegate = delegate as? NSObject, let didSaveSelector else { return }
            typealias Callback = @convention(c) (AnyObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
            let callback = unsafeBitCast(delegate.method(for: didSaveSelector), to: Callback.self)
            isDeliveringSaveCompletion = true
            callback(delegate, didSaveSelector, self, saveSucceeded, contextInfo)
            isDeliveringSaveCompletion = false
        }
    }

    @MainActor
    private final class CloseProbeWindow: NSWindow {
        var onClose: (() -> Void)?

        override func performClose(_ sender: Any?) {
            onClose?()
        }
    }

    @MainActor
    func testSaveAndCloseDoesNotRemoveTheFinalTabOrCloseInsideTheSaveCallback() async throws {
        let store = EditorTabStore(initialDocument: LineformDocument(text: "Unsaved QA text"))
        let tabID = try XCTUnwrap(store.selectedTabID)
        let document = SaveCompletionDocument()
        let window = CloseProbeWindow()
        window.isReleasedWhenClosed = false
        var closedInsideSaveCallback = false
        var confirmedWrites = 0
        let closed = expectation(description: "The saved tab reaches the scene close path")
        window.onClose = { closedInsideSaveCallback = document.isDeliveringSaveCompletion }
        let coordinator = SaveAndCloseCoordinator(
            targetID: tabID,
            tabStore: store,
            document: document,
            closeSavedTab: { id in
                XCTAssertEqual(id, tabID)
                XCTAssertEqual(store.selectedTabID, tabID)
                window.performClose(nil)
                closed.fulfill()
            },
            didSaveSource: { confirmedWrites += 1 }
        )

        coordinator.start()

        XCTAssertFalse(closedInsideSaveCallback, "Closing here waits on NSDocument's still-active save serialization semaphore.")
        XCTAssertEqual(store.selectedTabID, tabID, "The final tab must stay alive until DocumentGroup dismisses its scene.")
        XCTAssertEqual(store.tabs.count, 1)
        XCTAssertEqual(confirmedWrites, 1)
        await fulfillment(of: [closed], timeout: 2)
        XCTAssertFalse(closedInsideSaveCallback)
    }

    @MainActor
    func testCancelledSaveDoesNotCloseOrRetargetTheTab() {
        let store = EditorTabStore(initialDocument: LineformDocument(text: "Keep this draft"))
        let tabID = store.selectedTabID!
        let document = SaveCompletionDocument()
        document.saveSucceeded = false
        var finished = false
        let coordinator = SaveAndCloseCoordinator(
            targetID: tabID,
            tabStore: store,
            document: document,
            closeSavedTab: { _ in XCTFail("Cancelled saves must not close a tab") },
            didSaveSource: { XCTFail("A cancelled save must not count as review engagement") },
            onFinish: { finished = true }
        )
        coordinator.start()
        XCTAssertTrue(finished)
        XCTAssertEqual(store.selectedTabID, tabID)
        XCTAssertNil(store.selectedTab?.fileURL)
        XCTAssertEqual(store.selectedTab?.document.text, "Keep this draft")
    }

    @MainActor
    func testSaveThenContinueCountsOnlyACompletedWrite() async {
        let successfulDocument = SaveCompletionDocument()
        var successfulConfirmations = 0
        var continued = false
        var continuedInsideSaveCallback = false
        let completion = expectation(description: "Continue after AppKit save callback unwinds")
        SaveThenContinueCoordinator(
            document: successfulDocument,
            onSaved: {
                continued = true
                continuedInsideSaveCallback = successfulDocument.isDeliveringSaveCompletion
                completion.fulfill()
            },
            didSaveSource: { successfulConfirmations += 1 }
        ).start()
        XCTAssertFalse(continued)
        XCTAssertEqual(successfulConfirmations, 1)
        await fulfillment(of: [completion], timeout: 2)
        XCTAssertTrue(continued)
        XCTAssertFalse(continuedInsideSaveCallback, "Switching files inside didSave can re-enter NSDocument serialization.")

        let failedDocument = SaveCompletionDocument()
        failedDocument.saveSucceeded = false
        SaveThenContinueCoordinator(
            document: failedDocument,
            onSaved: { XCTFail("A failed save must not continue") },
            didSaveSource: { XCTFail("A failed save must not count as review engagement") }
        ).start()
    }

    @MainActor
    func testSaveAllUnwindsEachSaveBeforeActivatingAnotherTabOrClosing() async {
        let firstID = UUID()
        let secondID = UUID()
        let document = SaveCompletionDocument()
        let window = CloseProbeWindow()
        window.isReleasedWhenClosed = false
        let finished = expectation(description: "Save All finishes")
        var savedIDs: [UUID] = []
        var activatedInsideSave = false
        var closedInsideSave = false
        var confirmedWrites = 0
        window.onClose = { closedInsideSave = document.isDeliveringSaveCompletion }
        let coordinator = SaveTabsBeforeCloseCoordinator(
            tabIDs: [firstID, secondID],
            activateTab: { id in
                activatedInsideSave = activatedInsideSave || document.isDeliveringSaveCompletion
                if id == secondID { XCTAssertEqual(savedIDs, [firstID]) }
                return document
            },
            didSaveTab: { id, _ in savedIDs.append(id) },
            didSaveSource: { confirmedWrites += 1 },
            window: window,
            onFinish: { finished.fulfill() }
        )
        coordinator.start()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(savedIDs, [firstID, secondID])
        XCTAssertEqual(confirmedWrites, 2)
        XCTAssertFalse(activatedInsideSave, "The next tab must not repoint the NSDocument inside its previous save callback.")
        XCTAssertFalse(closedInsideSave, "Window closing must not re-enter NSDocument's save serialization activity.")
    }

    @MainActor
    func testSaveAllUsesTheTabAwareOverrideForAnUntitledTab() async {
        let untitledID = UUID()
        let document = SaveCompletionDocument()
        let window = CloseProbeWindow()
        window.isReleasedWhenClosed = false
        let savedURL = URL(fileURLWithPath: "/tmp/Untitled.md")
        let finished = expectation(description: "Save All finishes through the explicit untitled save panel")
        var overrideIDs: [UUID] = []
        var recordedURLs: [URL?] = []
        let coordinator = SaveTabsBeforeCloseCoordinator(
            tabIDs: [untitledID],
            activateTab: { _ in document },
            didSaveTab: { _, url in recordedURLs.append(url) },
            saveOverride: { id, overriddenDocument, completion in
                overrideIDs.append(id)
                XCTAssertTrue(overriddenDocument === document)
                document.fileURL = savedURL
                completion(true)
                return true
            },
            window: window,
            onFinish: { finished.fulfill() }
        )

        coordinator.start()
        await fulfillment(of: [finished], timeout: 2)

        XCTAssertEqual(overrideIDs, [untitledID])
        XCTAssertEqual(recordedURLs, [savedURL])
        XCTAssertEqual(document.nativeSaveCallCount, 0, "The inherited NSDocument panel could carry the outgoing tab's filename.")
    }

    @MainActor
    func testWindowSaveAllStartsOnlyAfterTheNativeCloseAttemptReturns() async {
        let store = EditorTabStore(initialDocument: LineformDocument(text: "Unsaved draft"))
        let window = CloseProbeWindow()
        window.isReleasedWhenClosed = false
        let controller = WindowCloseController()
        controller.tabStore = store
        controller.documentSaveStatus = DocumentSaveStatus.shared
        controller.presentCloseAlert = { _ in .alertFirstButtonReturn }
        let started = expectation(description: "Save All starts after close unwinds")
        var closeAttemptReturned = false
        controller.saveTabsAndClose = { ids in
            XCTAssertTrue(closeAttemptReturned)
            XCTAssertEqual(ids, store.tabs.map(\.id))
            started.fulfill()
        }
        XCTAssertFalse(controller.windowShouldClose(window))
        closeAttemptReturned = true
        await fulfillment(of: [started], timeout: 2)
    }

    @MainActor
    func testSaveAllCancellationKeepsRemainingTabsOpen() async {
        let firstID = UUID()
        let secondID = UUID()
        let document = SaveCompletionDocument()
        document.saveSucceeded = false
        let window = CloseProbeWindow()
        window.isReleasedWhenClosed = false
        window.onClose = { XCTFail("Cancel must keep the window open") }
        var activated: [UUID] = []
        var didFinish = false
        let coordinator = SaveTabsBeforeCloseCoordinator(
            tabIDs: [firstID, secondID],
            activateTab: { id in activated.append(id); return document },
            didSaveTab: { _, _ in XCTFail("A cancelled save must not retarget a tab") },
            didSaveSource: { XCTFail("A cancelled save must not count as review engagement") },
            window: window,
            onFinish: { didFinish = true }
        )
        coordinator.start()
        XCTAssertTrue(didFinish)
        XCTAssertEqual(activated, [firstID])
    }

    @MainActor
    func testZEditorVisibleTextDoesNotJumpVerticallyWhenOutlineDrawerOpens() throws {
        let harness = try makeEditorDrawerHarness()
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let trackedRange = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        var didOpenOutline = false
        defer {
            if didOpenOutline {
                LineformAppNotification.toggleOutline.post(
                    object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
                )
                runMainLoop(for: 0.45)
            }
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let trackedYBefore = try trackedCharacterY(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            relativeTo: harness.window
        )
        let scrollFrameBefore = scrollView.convert(scrollView.bounds, to: nil)
        let textFrameBefore = textView.convert(textView.bounds, to: nil)
        let scrollOriginBefore = scrollView.contentView.bounds.origin

        LineformAppNotification.toggleOutline.post(
            object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
        )
        didOpenOutline = true
        let maximumAnimatedDelta = try maximumTrackedYDelta(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            baselineY: trackedYBefore,
            duration: 0.45
        )

        let trackedYAfter = try trackedCharacterY(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            relativeTo: harness.window
        )
        let scrollFrameAfter = scrollView.convert(scrollView.bounds, to: nil)
        let textFrameAfter = textView.convert(textView.bounds, to: nil)
        let scrollOriginAfter = scrollView.contentView.bounds.origin
        XCTAssertEqual(
            trackedYAfter,
            trackedYBefore,
            accuracy: 1.0,
            """
            scrollFrame: \(scrollFrameBefore) -> \(scrollFrameAfter)
            textFrame: \(textFrameBefore) -> \(textFrameAfter)
            scrollOrigin: \(scrollOriginBefore) -> \(scrollOriginAfter)
            """
        )
        XCTAssertLessThanOrEqual(maximumAnimatedDelta, 1.0)
    }

    @MainActor
    func testEditorVisibleTextDoesNotJumpVerticallyWhenReadingInspectorOpens() throws {
        let harness = try makeEditorDrawerHarness()
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let trackedRange = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        let trackedYBefore = try trackedCharacterY(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            relativeTo: harness.window
        )
        let scrollFrameBefore = scrollView.convert(scrollView.bounds, to: nil)
        let textFrameBefore = textView.convert(textView.bounds, to: nil)
        let scrollOriginBefore = scrollView.contentView.bounds.origin

        LineformAppNotification.showReadingExperience.post(
            object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
        )
        let maximumAnimatedDelta = try maximumTrackedYDelta(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            baselineY: trackedYBefore,
            duration: 0.45
        )

        let trackedYAfter = try trackedCharacterY(
            NSRange(location: trackedRange.location, length: 1),
            in: textView,
            relativeTo: harness.window
        )
        let scrollFrameAfter = scrollView.convert(scrollView.bounds, to: nil)
        let textFrameAfter = textView.convert(textView.bounds, to: nil)
        let scrollOriginAfter = scrollView.contentView.bounds.origin
        XCTAssertEqual(
            trackedYAfter,
            trackedYBefore,
            accuracy: 1.0,
            """
            scrollFrame: \(scrollFrameBefore) -> \(scrollFrameAfter)
            textFrame: \(textFrameBefore) -> \(textFrameAfter)
            scrollOrigin: \(scrollOriginBefore) -> \(scrollOriginAfter)
            """
        )
        XCTAssertLessThanOrEqual(maximumAnimatedDelta, 1.0)
    }

    @MainActor
    func testZScrolledEditorVisibleTextDoesNotJumpVerticallyWhenOutlineDrawerOpens() throws {
        try assertScrolledEditorVisibleTextDoesNotJumpVerticallyWhenDrawerOpens(.outline)
    }

    @MainActor
    func testScrolledEditorVisibleTextDoesNotJumpVerticallyWhenReadingInspectorOpens() throws {
        try assertScrolledEditorVisibleTextDoesNotJumpVerticallyWhenDrawerOpens(.readingInspector)
    }

    @MainActor
    func testZReflowingEditorDoesNotScrollUpWhenOutlineDrawerOpens() throws {
        try assertScrolledEditorDoesNotScrollUpWhenDrawerOpens(.outline, text: Self.reflowingDrawerTestDocument)
    }

    @MainActor
    func testReflowingEditorDoesNotScrollUpWhenReadingInspectorOpens() throws {
        try assertScrolledEditorDoesNotScrollUpWhenDrawerOpens(.readingInspector, text: Self.reflowingDrawerTestDocument)
    }

    @MainActor
    func testReadingInspectorOpeningDoesNotSnapTextColumnToFinalPosition() throws {
        let samples = try horizontalTextColumnMotionSamples(whenOpening: .readingInspector)
        let totalDistance = Self.horizontalMotionTotalDistance(samples)
        let distinctIntermediatePositions = Self.distinctIntermediateMotionPositions(samples)

        XCTAssertGreaterThan(totalDistance, 40, "The fixture must exercise visible horizontal text movement.")
        XCTAssertGreaterThanOrEqual(
            distinctIntermediatePositions,
            2,
            "Reading inspector text motion did not expose enough intermediate positions: \(samples)"
        )
    }

    @MainActor
    private func assertScrolledEditorVisibleTextDoesNotJumpVerticallyWhenDrawerOpens(_ drawer: EditorDrawerKind) throws {
        let harness = try makeEditorDrawerHarness(text: Self.longDrawerTestDocument)
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        let startingOrigin = NSPoint(x: 0, y: 520)
        scrollView.contentView.setBoundsOrigin(startingOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        runMainLoop(for: 0.1)

        let trackedRange = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let trackedCharacter = NSRange(location: trackedRange.location, length: 1)
        let trackedYBefore = try trackedCharacterY(trackedCharacter, in: textView, relativeTo: harness.window)
        let scrollOriginBefore = scrollView.contentView.bounds.origin

        switch drawer {
        case .outline:
            LineformAppNotification.toggleOutline.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        case .readingInspector:
            LineformAppNotification.showReadingExperience.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        }

        let maximumAnimatedTrackedYDelta = try maximumTrackedYDelta(
            trackedCharacter,
            in: textView,
            baselineY: trackedYBefore,
            duration: 0.45
        )
        let trackedYAfter = try trackedCharacterY(trackedCharacter, in: textView, relativeTo: harness.window)
        let scrollOriginAfter = scrollView.contentView.bounds.origin

        XCTAssertEqual(
            trackedYAfter,
            trackedYBefore,
            accuracy: 1.0,
            "scrollOrigin: \(scrollOriginBefore) -> \(scrollOriginAfter)"
        )
        XCTAssertLessThanOrEqual(maximumAnimatedTrackedYDelta, 1.0)
    }

    /// "Does not scroll up" means the CONTENT the user is reading stays put: the character at
    /// the top of the viewport keeps its window Y while the narrowing column rewraps the text.
    /// The raw scroll origin is deliberately NOT asserted here — when lines above the viewport
    /// rewrap, the origin MUST move by the reflow delta to keep the visible text stationary
    /// (asserting a fixed origin would enshrine the text-shifts-under-a-fixed-viewport bug).
    @MainActor
    private func assertScrolledEditorDoesNotScrollUpWhenDrawerOpens(_ drawer: EditorDrawerKind, text: String) throws {
        let harness = try makeEditorDrawerHarness(text: text)
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        let startingOrigin = NSPoint(x: 0, y: 520)
        scrollView.contentView.setBoundsOrigin(startingOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        runMainLoop(for: 0.1)

        let trackedRange = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let trackedCharacter = NSRange(location: trackedRange.location, length: 1)
        let trackedYBefore = try trackedCharacterY(trackedCharacter, in: textView, relativeTo: harness.window)
        let scrollOriginBefore = scrollView.contentView.bounds.origin

        switch drawer {
        case .outline:
            LineformAppNotification.toggleOutline.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        case .readingInspector:
            LineformAppNotification.showReadingExperience.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        }

        let maximumAnimatedTrackedYDelta = try maximumTrackedYDelta(
            trackedCharacter,
            in: textView,
            baselineY: trackedYBefore,
            duration: 0.45
        )
        let trackedYAfter = try trackedCharacterY(trackedCharacter, in: textView, relativeTo: harness.window)
        let scrollOriginAfter = scrollView.contentView.bounds.origin

        XCTAssertEqual(
            trackedYAfter,
            trackedYBefore,
            accuracy: 1.0,
            "scrollOrigin: \(scrollOriginBefore) -> \(scrollOriginAfter)"
        )
        XCTAssertLessThanOrEqual(maximumAnimatedTrackedYDelta, 1.0)
    }

    /// The manual-window-resize path the offscreen unit tests cannot reach: the FULL SwiftUI
    /// editor in a real window, width stepped down and back up like a drag. The character at the
    /// top of the viewport must keep its position relative to the viewport while the column
    /// rewraps under it.
    @MainActor
    func testZWindowResizeKeepsTopVisibleTextAnchoredWhileRewrapping() throws {
        let harness = try makeEditorDrawerHarness(text: Self.reflowingDrawerTestDocument)
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 520))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        runMainLoop(for: 0.15)

        let trackedRange = try XCTUnwrap(textView.visibleCharacterRangeForLayoutPreservation())
        let trackedCharacter = NSRange(location: trackedRange.location, length: 1)
        let offsetBefore = try viewportOffset(of: trackedCharacter, in: textView)

        // Step the window narrower then back, pumping the run loop between steps like a drag.
        let originalFrame = harness.window.frame
        var maximumDelta: CGFloat = 0
        let widths: [CGFloat] = [1_000, 920, 840, 760, 680, 760, 840, 920, 1_000, 1_080]
        for width in widths {
            var frame = originalFrame
            frame.size.width = width
            harness.window.setFrame(frame, display: true)
            runMainLoop(for: 0.05)
            let offset = try viewportOffset(of: trackedCharacter, in: textView)
            maximumDelta = max(maximumDelta, abs(offset - offsetBefore))
        }
        runMainLoop(for: 0.2)
        let offsetAfter = try viewportOffset(of: trackedCharacter, in: textView)

        XCTAssertEqual(
            offsetAfter,
            offsetBefore,
            accuracy: 1.5,
            "The top visible text must return to its place after a window resize."
        )
        XCTAssertLessThanOrEqual(
            maximumDelta,
            2.0,
            "The top visible text must not drift while the window is being resized."
        )
    }

    /// The user-reported case none of the pointer-driven repros covered: the editor is FOCUSED
    /// with the caret placed (as when typing), the view sits at the TOP of the document, and the
    /// window is resized. A focused NSTextView can auto-scroll to reveal its insertion point on
    /// layout changes, yanking the view away from the top.
    @MainActor
    func testZWindowResizeWithFocusedCaretKeepsTopOfDocumentInPlace() throws {
        let harness = try makeEditorDrawerHarness(text: Self.reflowingDrawerTestDocument)
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        let scrollView = try XCTUnwrap(textView.enclosingScrollView)

        // Focus the editor and put the caret at the very END of the document (typing position),
        // while the VIEW shows the very top.
        harness.window.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        scrollView.contentView.setBoundsOrigin(.zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        runMainLoop(for: 0.15)
        scrollView.contentView.setBoundsOrigin(.zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        runMainLoop(for: 0.1)

        let originBefore = scrollView.contentView.bounds.origin.y
        XCTAssertEqual(originBefore, 0, accuracy: 1.0, "Fixture: the view must start at the top.")

        let originalFrame = harness.window.frame
        var maximumOrigin: CGFloat = 0
        for width in [1_000, 920, 840, 760, 840, 920, 1_000, 1_080] as [CGFloat] {
            var frame = originalFrame
            frame.size.width = width
            harness.window.setFrame(frame, display: true)
            runMainLoop(for: 0.05)
            maximumOrigin = max(maximumOrigin, scrollView.contentView.bounds.origin.y)
        }
        runMainLoop(for: 0.2)

        XCTAssertLessThanOrEqual(
            scrollView.contentView.bounds.origin.y,
            1.0,
            "A resize must not scroll a top-anchored view away from the top just because the caret is elsewhere."
        )
        XCTAssertLessThanOrEqual(
            maximumOrigin,
            1.0,
            "The view must not visit a scrolled-down position mid-resize (caret auto-scroll)."
        )
    }

    /// Release-blocking regression for 1.7.2's macOS 27 appearance feedback loop.
    ///
    /// This must stay in the hosted plan: the defect existed only when SwiftUI's root
    /// color-scheme override and a real AppKit window were attached. The ordinary chrome
    /// unit tests all passed while the shipping app pegged a core and grew to gigabytes.
    @MainActor
    func testThemeSwitchStressAcrossEditorSurfacesStaysResponsiveAndResourceBoundedOnMacOS27() throws {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 else {
            throw XCTSkip("The NSHostingView appearance-authority regression exists on macOS 27+.")
        }

        let harness = try makeEditorDrawerHarness()
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let payload = LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)

        // Exercise the hierarchy shapes implicated by the incident: the tab bar, Files sidebar,
        // and Reading inspector all rebuild or extend the editor's root hierarchy.
        LineformAppNotification.newTab.post(object: payload)
        LineformAppNotification.toggleOutline.post(object: payload)
        LineformAppNotification.showReadingExperience.post(object: payload)
        runMainLoop(for: 0.35)

        // Prime each display mode and theme before taking the memory baseline so one-time TextKit,
        // renderer, and SwiftUI caches cannot masquerade as a leak during the measured pass.
        for mode in EditorDisplayMode.allCases {
            LineformAppNotification.setDisplayMode.post(
                object: LineformAppNotification.Payload(
                    windowNumber: harness.window.windowNumber,
                    value: mode.rawValue
                )
            )
            for theme in Theme.builtIn {
                harness.readingProfileStore.update { $0.themeID = theme.id }
                runMainLoop(for: 0.025)
            }
        }

        let memoryBefore = try currentResidentMemoryBytes()
        let startedAt = ProcessInfo.processInfo.systemUptime
        var completedSwitches = 0

        // Twenty full passes across every built-in theme in every editor mode. This includes
        // sixty light -> Quiet and Quiet -> light boundaries, not merely repeated assignments
        // within one appearance. The 1.7.2 loop never returned from the first such boundary.
        for mode in EditorDisplayMode.allCases {
            LineformAppNotification.setDisplayMode.post(
                object: LineformAppNotification.Payload(
                    windowNumber: harness.window.windowNumber,
                    value: mode.rawValue
                )
            )
            runMainLoop(for: 0.05)

            for _ in 0..<20 {
                for theme in Theme.builtIn {
                    harness.readingProfileStore.update { $0.themeID = theme.id }
                    runMainLoop(for: 0.015)
                    completedSwitches += 1

                    XCTAssertEqual(harness.window.backgroundColor, theme.backgroundColor)
                    XCTAssertTrue(harness.window.isVisible)
                }
            }
        }

        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        let memoryAfter = try currentResidentMemoryBytes()
        let memoryGrowth = memoryAfter > memoryBefore ? memoryAfter - memoryBefore : 0

        XCTAssertEqual(completedSwitches, EditorDisplayMode.allCases.count * 20 * Theme.builtIn.count)
        // A hang guard, not a speed budget: the 1.7.2 loop never returned. A Debug build on
        // macOS 27 measures 55–63 ms per switch (300 switches, 16.8–19 s, on main as well), past
        // the old flat 15 s; the limit is 100 ms per switch and follows the number of themes.
        XCTAssertLessThan(
            elapsed,
            Double(completedSwitches) * 0.1,
            "Theme switching stopped making forward progress; the 1.7.2 feedback loop hung here."
        )
        XCTAssertLessThan(
            memoryGrowth,
            192 * 1_024 * 1_024,
            "Repeated theme switches grew resident memory by \(memoryGrowth) bytes; the 1.7.2 loop grew without bound."
        )

        // A completed switch is not enough: the released defect continued consuming a full core.
        // Give pending animations time to settle, then require the hosted process to return near
        // idle. This plan already runs serially on a quiet machine because its UI timing tests have
        // the same requirement.
        runMainLoop(for: 0.25)
        let cpuBeforeIdleWindow = try processCPUSeconds()
        runMainLoop(for: 0.5)
        let idleCPUSeconds = try processCPUSeconds() - cpuBeforeIdleWindow
        let metrics = String(
            format: "switches=%d elapsed=%.3fs memoryBefore=%llu memoryAfter=%llu growth=%llu idleCPU=%.3fs/0.5s macOS=%d",
            completedSwitches,
            elapsed,
            memoryBefore,
            memoryAfter,
            memoryGrowth,
            idleCPUSeconds,
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        )
        let metricsAttachment = XCTAttachment(string: metrics)
        metricsAttachment.name = "Theme switch stress metrics"
        metricsAttachment.lifetime = .keepAlways
        add(metricsAttachment)
        XCTAssertLessThan(
            idleCPUSeconds,
            0.20,
            "The editor did not return to idle after theme switching (\(idleCPUSeconds)s CPU in a 0.5s idle window)."
        )
    }

    /// The tracked character's vertical offset from the viewport top — window-size independent,
    /// unlike window coordinates, so it is stable across width AND height changes.
    @MainActor
    private func viewportOffset(of characterRange: NSRange, in textView: LineformTextView) throws -> CGFloat {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        let clipView = try XCTUnwrap(textView.enclosingScrollView?.contentView)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        return rect.minY + textView.textContainerOrigin.y - clipView.bounds.origin.y
    }

    @MainActor
    private func horizontalTextColumnMotionSamples(
        whenOpening drawer: EditorDrawerKind,
        duration: TimeInterval = 0.45,
        interval: TimeInterval = 0.015
    ) throws -> [CGFloat] {
        let harness = try makeEditorDrawerHarness()
        defer {
            harness.tearDown()
            runMainLoop(for: 0.2)
        }
        let textView = try XCTUnwrap(harness.hostingView.descendants(ofType: LineformTextView.self).first)
        var samples = [try textColumnMinX(in: textView)]

        switch drawer {
        case .outline:
            LineformAppNotification.toggleOutline.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        case .readingInspector:
            LineformAppNotification.showReadingExperience.post(
                object: LineformAppNotification.Payload(windowNumber: harness.window.windowNumber)
            )
        }

        let deadline = Date(timeIntervalSinceNow: duration)
        while Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
            samples.append(try textColumnMinX(in: textView))
        }

        return samples
    }

    @MainActor
    private func makeEditorDrawerHarness(
        text: String? = nil,
        profile: ReadingProfile = .original
    ) throws -> EditorDrawerHarness {
        runMainLoop(for: 0.3)
        var document = LineformDocument(
            text: text ?? Self.shortDrawerTestDocument
        )
        let defaultsName = "LineformEditorDrawerHarness-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        TestDefaults.destroy(defaults, suiteName: defaultsName)
        let readingProfileStore = ReadingProfileStore(defaults: defaults)
        readingProfileStore.apply(profile)
        // Inject a file-browser store on the same isolated defaults suite with no iCloud, so the
        // hosted editor never resolves the user's real workspace bookmark (which would touch
        // ~/Documents and trigger a TCC prompt during headless test runs).
        let fileBrowserStore = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in nil })
        // Pin the outline drawer closed at construction so these sub-second motion tests
        // measure the open transition they post below — independent of the app-wide
        // "Show sidebar on launch" default (which is on).
        let settings = LineformSettingsStore(defaults: defaults)
        settings.showSidebarOnLaunch = false
        // Automatic Dark Mode (on by default) draws every light theme with Quiet's page while the
        // Mac is in Dark Mode: on a dark Mac the theme stress test then never crossed the
        // light <-> Quiet boundary it exists for, and asserted light pages that were never drawn.
        // Pinned off so these tests behave the same whatever the machine's appearance.
        settings.automaticDarkMode = false
        let editor = EditorContainerView(
            document: Binding(
                get: { document },
                set: { document = $0 }
            ),
            readingProfileStore: readingProfileStore,
            fileBrowserStore: fileBrowserStore,
            settings: settings
        )
        let hostingView = NSHostingView(rootView: AnyView(editor.id(UUID())))
        hostingView.frame = NSRect(x: 0, y: 0, width: 1_080, height: 720)

        let window = NSWindow(
            contentRect: hostingView.frame,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        window.makeKeyAndOrderFront(nil)
        runMainLoop(for: 0.3)
        _ = try XCTUnwrap(hostingView.descendants(ofType: LineformTextView.self).first)
        return EditorDrawerHarness(
            window: window,
            hostingView: hostingView,
            readingProfileStore: readingProfileStore
        )
    }

    private func currentResidentMemoryBytes() throws -> UInt64 {
        var info = mach_task_basic_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &count)
            }
        }
        guard status == KERN_SUCCESS else {
            XCTFail("task_info failed with status \(status)")
            throw CocoaError(.coderReadCorrupt)
        }
        return UInt64(info.resident_size)
    }

    private func processCPUSeconds() throws -> TimeInterval {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else {
            XCTFail("getrusage failed with errno \(errno)")
            throw CocoaError(.coderReadCorrupt)
        }
        func seconds(_ value: timeval) -> TimeInterval {
            TimeInterval(value.tv_sec) + TimeInterval(value.tv_usec) / 1_000_000
        }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private static let shortDrawerTestDocument = """
            # Features

            Native macOS document with AppKit and TextKit.

            Real Markdown files that remain portable.

            Write, Read, and Preview modes for drafting.

            Markdown outline navigation from document headings.

            Reading controls for type size, line height, block spacing, margins, column width, themes, focus, and ruler.

            Apple Books-style reader themes, with accessibility adjustments layered on top.

            Native Writing Tools and Apple Intelligence selected-text editing.

            ## Requirements

            - Xcode with macOS SDK support
            - Swift 6
            - Plain UTF-8 Markdown and text file handling
            """

    private static let longDrawerTestDocument = (0..<72)
        .map { index in
            """
            ## Section \(index + 1)

            This is a stable paragraph for testing drawer layout in a longer writing session. It has enough words to wrap at ordinary editor widths without being so long that one line dominates the viewport.

            The editor should slide sideways when a drawer opens. The visible text should not jump upward while the outline or reading controls appear.
            """
        }
        .joined(separator: "\n\n")

    private static let reflowingDrawerTestDocument = (0..<48)
        .map { index in
            """
            ## Reflow Section \(index + 1)

            This deliberately long editor line sits above or inside the viewport and will rewrap when a side drawer narrows the writing canvas, which is the case that can make the visible text appear to jump upward during drawer presentation.
            """
        }
        .joined(separator: "\n\n")

    @MainActor
    private func trackedCharacterY(
        _ characterRange: NSRange,
        in textView: LineformTextView,
        relativeTo window: NSWindow
    ) throws -> CGFloat {
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: characterRange,
            actualCharacterRange: nil
        )
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textView.textContainerOrigin.x
        rect.origin.y += textView.textContainerOrigin.y
        return textView.convert(rect, to: nil).midY
    }

    @MainActor
    private func textColumnMinX(in textView: LineformTextView) throws -> CGFloat {
        _ = try XCTUnwrap(textView.window)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)

        let rect = NSRect(
            x: textView.textContainerOrigin.x,
            y: textView.textContainerOrigin.y,
            width: 1,
            height: 1
        )
        return textView.convert(rect, to: nil).minX
    }

    private static func horizontalMotionTotalDistance(_ samples: [CGFloat]) -> CGFloat {
        guard let first = samples.first, let last = samples.last else {
            return 0
        }

        return abs(last - first)
    }

    private static func distinctIntermediateMotionPositions(_ samples: [CGFloat]) -> Int {
        guard
            let first = samples.first,
            let last = samples.last,
            abs(first - last) > 1
        else {
            return 0
        }

        let lowerBound = min(first, last) + 1
        let upperBound = max(first, last) - 1
        return Set(
            samples
                .dropFirst()
                .dropLast()
                .filter { $0 > lowerBound && $0 < upperBound }
                .map { Int($0.rounded()) }
        ).count
    }

    @MainActor
    private func maximumTrackedYDelta(
        _ characterRange: NSRange,
        in textView: LineformTextView,
        baselineY: CGFloat,
        duration: TimeInterval,
        interval: TimeInterval = 0.03
    ) throws -> CGFloat {
        let window = try XCTUnwrap(textView.window)
        var maximumDelta: CGFloat = 0
        let deadline = Date(timeIntervalSinceNow: duration)

        while Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: interval))
            let currentY = try trackedCharacterY(characterRange, in: textView, relativeTo: window)
            maximumDelta = max(maximumDelta, abs(currentY - baselineY))
        }

        return maximumDelta
    }

    private func runMainLoop(for duration: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
    }
}

@MainActor
private final class EditorDrawerHarness {
    let window: NSWindow
    let hostingView: NSHostingView<AnyView>
    let readingProfileStore: ReadingProfileStore
    private var didTearDown = false

    init(
        window: NSWindow,
        hostingView: NSHostingView<AnyView>,
        readingProfileStore: ReadingProfileStore
    ) {
        self.window = window
        self.hostingView = hostingView
        self.readingProfileStore = readingProfileStore
    }

    func tearDown() {
        guard !didTearDown else { return }
        didTearDown = true
        window.orderOut(nil)
        window.contentView = nil
    }
}

private enum EditorDrawerKind {
    case outline
    case readingInspector
}

private extension NSView {
    func descendants<T: NSView>(ofType type: T.Type) -> [T] {
        var matches = subviews.compactMap { $0 as? T }
        for subview in subviews {
            matches.append(contentsOf: subview.descendants(ofType: type))
        }
        return matches
    }
}
