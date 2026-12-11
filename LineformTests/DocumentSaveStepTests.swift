import AppKit
import XCTest
@testable import Lineform

/// The save step the three save coordinators share, and the one-flow-per-window gate
/// (2026-12-11 audit). No window: the coordinator flows that close or activate windows are in
/// `EditorDrawerMotionHostedTests` (LineformHosted plan).
@MainActor
final class DocumentSaveStepTests: XCTestCase {
    /// Answers `save(withDelegate:…)` later, on the main queue, as a real titled save does.
    private final class LaterSaveDocument: NSDocument {
        var saveSucceeded = true

        override func save(withDelegate delegate: Any?, didSave didSaveSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
            guard let delegate = delegate as? NSObject, let didSaveSelector else { return }
            let succeeded = saveSucceeded
            DispatchQueue.main.async { [weak delegate] in
                // AppKit does not promise to retain the delegate: if the step did not keep itself
                // alive, it is gone here and the save is never reported.
                guard let delegate else { return }
                typealias Callback = @convention(c) (AnyObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
                let callback = unsafeBitCast(delegate.method(for: didSaveSelector), to: Callback.self)
                callback(delegate, didSaveSelector, self, succeeded, contextInfo)
            }
        }
    }

    func testANativeSaveIsReportedOnceEvenWhenNobodyHoldsTheStep() async {
        let document = LaterSaveDocument()
        let reported = expectation(description: "save reported")
        var results: [Bool] = []
        DocumentSaveStep.start(document, saveOverride: nil) { saved, didSave in
            XCTAssertTrue(saved === document)
            results.append(didSave)
            reported.fulfill()
        }
        await fulfillment(of: [reported], timeout: 2)
        XCTAssertEqual(results, [true])
    }

    func testTheOverrideTakesTheSaveAndAReportedTwiceSaveCountsOnce() {
        let document = LaterSaveDocument()
        var results: [Bool] = []
        DocumentSaveStep.start(document, saveOverride: { _, completion in
            completion(false)
            completion(true)
            return true
        }) { _, didSave in results.append(didSave) }
        XCTAssertEqual(results, [false])
    }

    func testSaveThenContinueRunsOnlyAfterASuccessfulSave() async {
        let document = LaterSaveDocument()
        let finished = expectation(description: "flow finished")
        var continued = false
        let coordinator = SaveThenContinueCoordinator(
            document: document,
            onSaved: { continued = true },
            onFinish: { finished.fulfill() }
        )
        coordinator.start()
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertTrue(continued)

        let failing = LaterSaveDocument()
        failing.saveSucceeded = false
        let ended = expectation(description: "failed flow finished")
        SaveThenContinueCoordinator(
            document: failing,
            onSaved: { XCTFail("A failed save must not continue") },
            onFinish: { ended.fulfill() }
        ).start()
        await fulfillment(of: [ended], timeout: 2)
    }

    func testAnOverrideThatOutlivesItsDocumentStillReports() {
        var completion: ((Bool) -> Void)?
        var results: [Bool] = []
        do {
            let document = LaterSaveDocument()
            DocumentSaveStep.start(document, saveOverride: { _, done in
                completion = done
                return true
            }) { _, didSave in results.append(didSave) }
        }
        completion?(true)
        XCTAssertEqual(results, [true], "a flow that never reports leaves the window's save flow stuck")
    }

    /// A titled save is async with no sheet: a tab click can repoint the shared document before
    /// the callback. The saved tab keeps the URL it had.
    func testSaveAndCloseRecordsTheURLTheTabHadBeforeTheSave() async throws {
        let original = URL(fileURLWithPath: "/tmp/Original.md")
        let store = EditorTabStore(initialDocument: LineformDocument(text: "Text"), fileURL: original)
        let tabID = try XCTUnwrap(store.selectedTabID)
        let document = LaterSaveDocument()
        document.fileURL = original
        let finished = expectation(description: "flow finished")
        SaveAndCloseCoordinator(
            targetID: tabID,
            tabStore: store,
            document: document,
            closeSavedTab: { _ in },
            onFinish: { finished.fulfill() }
        ).start()
        document.fileURL = URL(fileURLWithPath: "/tmp/Another tab.md")
        await fulfillment(of: [finished], timeout: 2)
        XCTAssertEqual(store.tabs.first?.fileURL, original)
    }

    // MARK: One flow per window (`SaveFlowGate`, which every EditorContainerView entry point uses)

    func testASecondSaveFlowIsRefusedUntilTheFirstFinishes() async {
        var beeps = 0
        let gate = SaveFlowGate(beep: { beeps += 1 })
        let finished = expectation(description: "first flow finished")
        XCTAssertTrue(gate.start { onFinish in
            .switching(SaveThenContinueCoordinator(document: LaterSaveDocument(), onSaved: {}, onFinish: {
                onFinish()
                finished.fulfill()
            }))
        })
        XCTAssertTrue(gate.isRunning)

        var secondMade = false
        XCTAssertFalse(gate.start { _ in secondMade = true; return nil })
        XCTAssertFalse(secondMade, "a refused flow does nothing, not even switch tabs")
        XCTAssertEqual(beeps, 1)

        await fulfillment(of: [finished], timeout: 2)
        XCTAssertFalse(gate.isRunning, "a finished flow frees the window")
        XCTAssertTrue(gate.start { _ in nil })
        XCTAssertFalse(gate.isRunning, "nothing to save holds nothing")
        XCTAssertEqual(beeps, 1)
    }

    func testAFlowThatEndsAtOnceDoesNotHoldTheWindow() {
        let gate = SaveFlowGate(beep: { XCTFail("nothing should be refused") })
        XCTAssertTrue(gate.start { onFinish in
            .savingAll(SaveTabsBeforeCloseCoordinator(
                tabIDs: [UUID()], activateTab: { _ in nil }, didSaveTab: { _, _ in },
                window: nil, onFinish: onFinish
            ))
        })
        XCTAssertFalse(gate.isRunning)
    }
}
