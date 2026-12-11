import AppKit
import XCTest
@testable import Lineform

/// The save step the three save coordinators share, and the one-flow-per-window guard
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

    func testASecondSaveFlowIsRefusedWhileOneRuns() {
        var beeps = 0
        XCTAssertTrue(ActiveSaveFlow.mayStart(nil, beep: { beeps += 1 }))
        let running = ActiveSaveFlow.switching(SaveThenContinueCoordinator(document: LaterSaveDocument(), onSaved: {}))
        XCTAssertFalse(ActiveSaveFlow.mayStart(running, beep: { beeps += 1 }))
        XCTAssertEqual(beeps, 1)
    }
}
