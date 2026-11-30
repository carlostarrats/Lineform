import LineformCore
import UIKit
import XCTest
@testable import LineformiOS

/// The orientation rule (slides spec §5.2): Read and slides may turn sideways; Write, Preview, the
/// word menu (any page, from any mode), first run and other sheets stay upright. The Themes sheet
/// over Read keeps landscape. Leaving a sideways Read for Write asks for portrait at once.
@MainActor
final class OrientationGateTests: XCTestCase {
    private typealias Context = OrientationGate.Context

    private func allowsLandscape(_ context: Context) -> Bool {
        OrientationGate.mask(for: context).contains(.landscapeLeft)
    }

    func testWriteAndPreviewStayUpright() {
        XCTAssertEqual(OrientationGate.mask(for: Context(displayMode: .write)), .portrait)
        XCTAssertEqual(OrientationGate.mask(for: Context(displayMode: .split)), .portrait)
    }

    func testReadTurnsAlsoUnderTheThemesSheet() {
        XCTAssertTrue(allowsLandscape(Context(displayMode: .read)))
        XCTAssertTrue(allowsLandscape(Context(displayMode: .read, isShowingStyling: true)))
        XCTAssertFalse(OrientationGate.mask(for: Context(displayMode: .read)).contains(.portraitUpsideDown))
    }

    func testTheWordMenuStaysUprightFromEveryMode() {
        for mode in EditorDisplayMode.allCases {
            XCTAssertEqual(OrientationGate.mask(for: Context(displayMode: mode, isShowingMenu: true)), .portrait, "\(mode)")
        }
    }

    func testFirstRunAndOtherSheetsOverReadStayUpright() {
        XCTAssertEqual(OrientationGate.mask(for: Context(displayMode: .read, isShowingFirstRun: true)), .portrait)
        XCTAssertEqual(OrientationGate.mask(for: Context(displayMode: .read, isShowingOtherSheet: true)), .portrait)
    }

    func testSlidesTurnFromAnyMode() {
        for mode in EditorDisplayMode.allCases {
            XCTAssertTrue(allowsLandscape(Context(displayMode: mode, isShowingSlides: true)), "\(mode)")
        }
    }

    func testLeavingSidewaysReadForWriteAsksForPortrait() {
        let gate = OrientationGate()
        var invalidations = 0
        var portraitRequests = 0
        gate.isLandscape = { true }
        gate.invalidate = { invalidations += 1 }
        gate.requestPortrait = { portraitRequests += 1 }

        gate.update(Context(displayMode: .read))
        XCTAssertEqual(invalidations, 1)
        XCTAssertEqual(portraitRequests, 0, "Read may stay sideways")

        gate.update(Context(displayMode: .write))
        XCTAssertEqual(gate.mask, .portrait)
        XCTAssertEqual(invalidations, 2)
        XCTAssertEqual(portraitRequests, 1, "a sideways screen turns upright at once")

        // Opening ⋯ from a sideways Read turns it upright too; the same mask asks nothing again.
        gate.update(Context(displayMode: .read))
        gate.update(Context(displayMode: .read, isShowingMenu: true))
        XCTAssertEqual(portraitRequests, 2)
        gate.update(Context(displayMode: .write))
        XCTAssertEqual(portraitRequests, 2, "no change of mask, no request")
    }

    func testUprightScreenIsNotAskedToTurn() {
        let gate = OrientationGate()
        var portraitRequests = 0
        gate.isLandscape = { false }
        gate.invalidate = {}
        gate.requestPortrait = { portraitRequests += 1 }
        gate.heldLandscape = { nil }
        gate.requestLandscape = { _ in XCTFail("an upright phone is never turned sideways") }
        gate.update(Context(displayMode: .read))
        gate.update(Context(displayMode: .write))
        XCTAssertEqual(portraitRequests, 0)
    }

    func testReadOpenedWhileHeldSidewaysTurnsToMatch() {
        let gate = OrientationGate()
        var sideways = false
        var landscapeRequests: [UIInterfaceOrientationMask] = []
        gate.isLandscape = { sideways }
        gate.invalidate = {}
        gate.requestPortrait = { sideways = false }
        gate.heldLandscape = { .landscapeRight }
        gate.requestLandscape = { landscapeRequests.append($0); sideways = true }

        // Write is upright although the phone is held sideways; switching to Read turns it.
        gate.update(Context(displayMode: .write))
        XCTAssertTrue(landscapeRequests.isEmpty)
        gate.update(Context(displayMode: .read))
        XCTAssertEqual(landscapeRequests, [.landscapeRight])

        // Already sideways: opening slides from Read asks nothing more.
        gate.update(Context(displayMode: .read, isShowingSlides: true))
        XCTAssertEqual(landscapeRequests.count, 1)
    }
}
