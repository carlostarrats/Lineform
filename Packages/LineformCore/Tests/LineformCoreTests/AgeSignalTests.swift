import Foundation
import LineformCore
import XCTest

/// The age range Apple shares at launch (AB 1043): kept on this device, and Apple's sheet counts as
/// one of Lineform's asks so What's New and the review sheet never land right after it.
final class AgeSignalTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        suiteName = "AgeSignalTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testWhatsNewWaitsUntilTheCheckHasRun() {
        let on = WhatsNewRelease(id: "2.0", isEnabled: true)
        func shows() -> Bool {
            WhatsNewGate.shouldShow(release: on, appVersion: "2.0", finishedOnboardingBefore: true,
                                    defaults: defaults, environment: [:], allowsForcing: false, now: now)
        }
        XCTAssertFalse(shows())
        AgeSignal.record(.failed, defaults: defaults, now: now)
        XCTAssertTrue(shows())
    }

    func testSharedRangeIsKnownAndTheFirstAnswerSpacesOtherAsks() {
        AgeSignal.record(.sharing(lowerBound: 18, upperBound: nil), defaults: defaults, now: now)
        XCTAssertEqual(AgeSignal.known(defaults: defaults), AgeSignal.Known(lowerBound: 18, upperBound: nil))
        XCTAssertFalse(PromptSpacing.allowsShowing(defaults: defaults, now: now.addingTimeInterval(60)))

        // Later launches get Apple's remembered answer without a sheet: no new spacing.
        let later = now.addingTimeInterval(PromptSpacing.minimumGap + 1)
        AgeSignal.record(.sharing(lowerBound: 18, upperBound: nil), defaults: defaults, now: later)
        XCTAssertTrue(PromptSpacing.allowsShowing(defaults: defaults, now: later))
    }

    func testDeclinedForgetsAnEarlierRange() {
        AgeSignal.record(.sharing(lowerBound: 13, upperBound: 15), defaults: defaults, now: now)
        AgeSignal.record(.declined, defaults: defaults, now: now)
        XCTAssertNil(AgeSignal.known(defaults: defaults))
    }

    func testNotRequiredOrFailedAsksNothingAndKnowsNothing() {
        AgeSignal.record(.notRequired, defaults: defaults, now: now)
        AgeSignal.record(.failed, defaults: defaults, now: now)
        XCTAssertNil(AgeSignal.known(defaults: defaults))
        XCTAssertTrue(PromptSpacing.allowsShowing(defaults: defaults, now: now))
        XCTAssertTrue(AgeSignal.hasChecked(defaults: defaults))
    }
}
