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

    func testReviewCardNeverAgainAfterRate() {
        let now = Date()
        XCTAssertTrue(ReviewAskPolicy.canShowCard(defaults: defaults, now: now))
        ReviewAskPolicy.noteCardShown(defaults: defaults, now: now)
        ReviewAskPolicy.noteRateTapped(defaults: defaults)
        XCTAssertFalse(ReviewAskPolicy.canShowCard(defaults: defaults, now: now.addingTimeInterval(1000 * 86_400)))
        XCTAssertTrue(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: now.addingTimeInterval(1000 * 86_400)))
    }

    func testReviewCardCooldownAndAutomaticPromptQuiet() {
        let now = Date()
        ReviewAskPolicy.noteCardShown(defaults: defaults, now: now)
        let soon = now.addingTimeInterval(30 * 86_400)
        XCTAssertFalse(ReviewAskPolicy.canShowCard(defaults: defaults, now: soon))
        XCTAssertTrue(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: soon))
        let later = now.addingTimeInterval(ReviewAskPolicy.cooldown + 1)
        XCTAssertTrue(ReviewAskPolicy.canShowCard(defaults: defaults, now: later))
        XCTAssertFalse(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults, now: later))
    }

    func testAutomaticPromptUntouchedWhenCardNeverShown() {
        XCTAssertFalse(ReviewAskPolicy.suppressesAutomaticPrompt(defaults: defaults))
    }

    func testFeedbackMailCarriesOnlyVersionAndSystem() throws {
        let url = try XCTUnwrap(LineformLinks.feedbackMailURL(appVersion: "2.0", system: "iOS 26.1"))
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertTrue(url.absoluteString.hasPrefix("mailto:support@lineform.app?"))
        let body = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "body" }?.value
        XCTAssertEqual(body, "\n\n—\nLineform 2.0 · iOS 26.1")
    }
}
