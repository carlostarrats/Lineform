import Foundation
import LineformCore
import XCTest

final class WhatsNewTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "WhatsNewTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        // The age-range check ran on an earlier launch (What's New waits for it; see AgeSignalTests).
        AgeSignal.record(.notRequired, defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private let on = WhatsNewRelease(id: "2.0", isEnabled: true)

    private func shows(_ release: WhatsNewRelease, version: String = "2.0", existing: Bool = true,
                       env: [String: String] = [:], forcing: Bool = false) -> Bool {
        WhatsNewGate.shouldShow(release: release, appVersion: version, finishedOnboardingBefore: existing,
                                defaults: defaults, environment: env, allowsForcing: forcing)
    }

    func testShowsOnceToExistingUsers() {
        XCTAssertTrue(shows(on))
        WhatsNewGate.markSeen(on, defaults: defaults)
        XCTAssertFalse(shows(on))
    }

    func testNewUsersNeverSeeIt() {
        XCTAssertFalse(shows(on, existing: false))
    }

    func testSwitchedOffShowsNothing() {
        XCTAssertFalse(shows(WhatsNewRelease(id: "2.0", isEnabled: false)))
    }

    func testOlderAppVersionShowsNothing() {
        XCTAssertFalse(shows(on, version: "1.9.0"))
        XCTAssertTrue(shows(on, version: "2.0.1"))
        XCTAssertTrue(shows(on, version: "10.0"))
    }

    func testForcingWorksOnlyWhereAllowed() {
        let env = [WhatsNewGate.forceEnvironmentKey: "1"]
        let off = WhatsNewRelease(id: "2.0", isEnabled: false)
        XCTAssertFalse(shows(off, existing: false, env: env, forcing: false))
        XCTAssertTrue(shows(off, existing: false, env: env, forcing: true))
    }

    func testVersionOrder() {
        XCTAssertTrue(AppVersionOrder.isAtLeast("2.0", "2.0"))
        XCTAssertTrue(AppVersionOrder.isAtLeast("2.0.0", "2.0"))
        XCTAssertFalse(AppVersionOrder.isAtLeast("1.10", "2.0"))
        XCTAssertTrue(AppVersionOrder.isAtLeast("2.10", "2.9"))
        XCTAssertFalse(AppVersionOrder.isAtLeast("abc", "2.0"))
    }

    func testNothingAsksAgainAfterRate() {
        let now = Date()
        XCTAssertFalse(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: now))
        ReviewAskPolicy.noteRateTapped(defaults: defaults)
        let later = now.addingTimeInterval(1000 * 86_400)
        XCTAssertTrue(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: later))
    }

    /// Owner, 2026-12-01: never one thing right after another.
    func testAskDaysApartAndTheReviewSheetAWeekAfterAnything() {
        let now = Date()
        XCTAssertTrue(PromptSpacing.allowsShowing(defaults: defaults, now: now))
        PromptSpacing.noteShown(defaults: defaults, now: now)
        XCTAssertFalse(PromptSpacing.allowsShowing(defaults: defaults, now: now.addingTimeInterval(60)))
        XCTAssertTrue(PromptSpacing.allowsShowing(defaults: defaults, now: now.addingTimeInterval(PromptSpacing.minimumGap + 1)))
        // The review sheet waits a week after What's New or an announcement.
        let soon = now.addingTimeInterval(3 * 86_400)
        XCTAssertTrue(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: soon))
        let afterQuiet = now.addingTimeInterval(PromptSpacing.quietBeforeReview + 1)
        XCTAssertFalse(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: afterQuiet))
    }

    func testWhatsNewWaitsForALaterLaunchAfterAnotherAsk() {
        let now = Date()
        PromptSpacing.noteShown(defaults: defaults, now: now)
        XCTAssertFalse(WhatsNewGate.shouldShow(
            release: on, appVersion: "2.0", finishedOnboardingBefore: true, defaults: defaults,
            environment: [:], allowsForcing: false, now: now.addingTimeInterval(3600)
        ))
        XCTAssertTrue(WhatsNewGate.shouldShow(
            release: on, appVersion: "2.0", finishedOnboardingBefore: true, defaults: defaults,
            environment: [:], allowsForcing: false, now: now.addingTimeInterval(PromptSpacing.minimumGap + 1)
        ))
    }

    func testAnAnnouncementStillUpKeepsShowingButANewOneWaits() {
        let now = Date()
        PromptSpacing.noteAnnouncementShown(id: "a", defaults: defaults, now: now)
        let soon = now.addingTimeInterval(3600)
        XCTAssertTrue(PromptSpacing.allowsAnnouncement(id: "a", defaults: defaults, now: soon))
        XCTAssertFalse(PromptSpacing.allowsAnnouncement(id: "b", defaults: defaults, now: soon))
        // Seeing it again on a later launch does not push other asks back.
        PromptSpacing.noteAnnouncementShown(id: "a", defaults: defaults, now: now.addingTimeInterval(2 * 86_400))
        XCTAssertTrue(PromptSpacing.allowsShowing(defaults: defaults, now: now.addingTimeInterval(2 * 86_400)))
        // What's New (or the review sheet) after it: the waiting announcement takes its turn later.
        PromptSpacing.noteShown(defaults: defaults, now: now.addingTimeInterval(2 * 86_400))
        XCTAssertFalse(PromptSpacing.allowsAnnouncement(id: "a", defaults: defaults, now: now.addingTimeInterval(2 * 86_400 + 60)))
    }

    func testAutomaticCadenceNeverMoreThanOnceAWeek() {
        let now = Date()
        XCTAssertTrue(AutomaticReviewCadence.isDue(lastPromptedVersion: nil, lastPromptedDate: nil, appVersion: "2.0", now: now))
        // A new version asks again, but not within a week of the last ask.
        XCTAssertFalse(AutomaticReviewCadence.isDue(lastPromptedVersion: "1.9", lastPromptedDate: now, appVersion: "2.0",
                                                    now: now.addingTimeInterval(2 * 86_400)))
        XCTAssertTrue(AutomaticReviewCadence.isDue(lastPromptedVersion: "1.9", lastPromptedDate: now, appVersion: "2.0",
                                                   now: now.addingTimeInterval(AutomaticReviewCadence.minimumGap + 1)))
        // The same version asks again after the re-ask interval.
        XCTAssertFalse(AutomaticReviewCadence.isDue(lastPromptedVersion: "2.0", lastPromptedDate: now, appVersion: "2.0",
                                                    now: now.addingTimeInterval(20 * 86_400)))
        XCTAssertTrue(AutomaticReviewCadence.isDue(lastPromptedVersion: "2.0", lastPromptedDate: now, appVersion: "2.0",
                                                   now: now.addingTimeInterval(AutomaticReviewCadence.reaskInterval + 1)))
        XCTAssertFalse(AutomaticReviewCadence.isDue(lastPromptedVersion: "2.0", lastPromptedDate: nil, appVersion: "2.0", now: now))
    }

    func testFeedbackMailCarriesOnlyVersionAndSystem() throws {
        let url = try XCTUnwrap(LineformLinks.feedbackMailURL(appVersion: "2.0", system: "iOS 26.1"))
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertTrue(url.absoluteString.hasPrefix("mailto:support@lineform.app?"))
        let body = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "body" }?.value
        XCTAssertEqual(body, "\n\n—\nLineform 2.0 · iOS 26.1")
    }
}
