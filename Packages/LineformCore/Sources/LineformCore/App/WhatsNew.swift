import Foundation

/// A release that has a What's New card. Shown once to people who already used Lineform, never to
/// new users (onboarding covers the same ground). It says what is new and nothing else. Spec:
/// `docs/superpowers/specs/2026-11-30-whats-new-and-reviews-design.md`.
public struct WhatsNewRelease: Equatable, Sendable {
    /// The release's id, also the lowest app version that shows it ("2.0" shows on 2.0, 2.0.1, …).
    public let id: String
    /// Built in, switched off until the owner says go.
    public let isEnabled: Bool

    public init(id: String, isEnabled: Bool) {
        self.id = id
        self.isEnabled = isEnabled
    }

    /// The release the apps ship with. Flip `isEnabled` to show it.
    public static let current = WhatsNewRelease(id: "2.0", isEnabled: true)
}

/// When the What's New card shows. Pure: defaults, version and environment are injected.
public enum WhatsNewGate {
    public static let seenReleaseIDsKey = "Lineform.whatsNew.seenReleaseIDs"
    /// `"1"` in a Debug build shows the card on every launch, whatever the flag says (QA, owner
    /// review). Release builds ignore it (`allowsForcing` is false there).
    public static let forceEnvironmentKey = "LINEFORM_SHOW_WHATS_NEW"

    /// Whether to show `release` at this launch.
    /// - Parameters:
    ///   - finishedOnboardingBefore: onboarding was completed on an EARLIER launch. A new user who
    ///     is in (or just finished) onboarding gets false here and never sees the card.
    ///   - allowsForcing: true only in Debug builds.
    public static func shouldShow(
        release: WhatsNewRelease = .current,
        appVersion: String,
        finishedOnboardingBefore: Bool,
        defaults: UserDefaults = .standard,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        allowsForcing: Bool,
        now: Date = Date()
    ) -> Bool {
        if isForced(environment: environment, allowsForcing: allowsForcing) { return true }
        guard release.isEnabled, finishedOnboardingBefore else { return false }
        guard AppVersionOrder.isAtLeast(appVersion, release.id) else { return false }
        guard !seenIDs(defaults).contains(release.id) else { return false }
        // Apple's age-range sheet comes first (`AgeSignal`): the card waits until that check has
        // run on an earlier launch, so the two never show in the same launch.
        guard AgeSignal.hasChecked(defaults: defaults) else { return false }
        // Something else showed lately: the card waits for a later launch.
        return PromptSpacing.allowsShowing(defaults: defaults, now: now)
    }

    /// The Debug override is on: the card shows whatever the flags say.
    public static func isForced(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        allowsForcing: Bool
    ) -> Bool {
        allowsForcing && environment[forceEnvironmentKey] == "1"
    }

    /// The card was shown (or onboarding covered it): never show this release again.
    public static func markSeen(_ release: WhatsNewRelease = .current, defaults: UserDefaults = .standard) {
        var ids = seenIDs(defaults)
        guard !ids.contains(release.id) else { return }
        ids.append(release.id)
        defaults.set(ids, forKey: seenReleaseIDsKey)
    }

    static func seenIDs(_ defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: seenReleaseIDsKey) ?? []
    }
}

/// Compares dotted version strings numerically ("2.0.1" ≥ "2.0", "10.0" > "9.9"). A part that is
/// not a number counts as 0, so a malformed version never shows a card early.
public enum AppVersionOrder {
    public static func isAtLeast(_ version: String, _ minimum: String) -> Bool {
        let a = parts(version), b = parts(minimum)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return true
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }
}

/// Room between Lineform's own asks (owner, 2026-12-01: "you should never show one thing then one
/// thing right afterwards ... it should always be some time spaced out"). What's New, an
/// announcement and Apple's review sheet each note when they showed; the next one waits
/// `minimumGap` (a day), and the review sheet waits `quietBeforeReview` (a week). Shared by both apps.
public enum PromptSpacing {
    /// Persisted identity: the key the What's New review card used, so a card shown before this
    /// change still counts.
    public static let lastShownDateKey = "Lineform.reviewAsk.lastShownDate"
    /// The announcement that last showed: it stays on screen until dismissed, so seeing it again
    /// is not a new ask.
    public static let lastShownAnnouncementKey = "Lineform.prompts.lastShownAnnouncementID"
    public static let minimumGap: TimeInterval = 24 * 60 * 60
    public static let quietBeforeReview: TimeInterval = AutomaticReviewCadence.minimumGap

    /// Whether a new ask may show now: nothing showed within `gap`.
    public static func allowsShowing(
        gap: TimeInterval = minimumGap, defaults: UserDefaults = .standard, now: Date = Date()
    ) -> Bool {
        guard let last = defaults.object(forKey: lastShownDateKey) as? Date else { return true }
        return now.timeIntervalSince(last) >= gap
    }

    /// Something showed now (What's New, an announcement, or the review sheet was requested).
    /// Anything but an announcement clears the announcement id: one still waiting to be dismissed
    /// then waits its turn like a new one.
    public static func noteShown(announcementID: String? = nil, defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set(now, forKey: lastShownDateKey)
        if let announcementID {
            defaults.set(announcementID, forKey: lastShownAnnouncementKey)
        } else {
            defaults.removeObject(forKey: lastShownAnnouncementKey)
        }
    }

    /// An announcement came on screen: noted once per announcement, so one left up across launches
    /// does not keep pushing everything else back.
    public static func noteAnnouncementShown(id: String, defaults: UserDefaults = .standard, now: Date = Date()) {
        guard defaults.string(forKey: lastShownAnnouncementKey) != id else { return }
        noteShown(announcementID: id, defaults: defaults, now: now)
    }

    /// An announcement may show: it was the last thing shown (still up, not dismissed), or nothing
    /// showed lately.
    public static func allowsAnnouncement(id: String, defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        defaults.string(forKey: lastShownAnnouncementKey) == id || allowsShowing(defaults: defaults, now: now)
    }
}

/// Apple's automatic review prompt holds back once the person tapped Rate (About, Help), and for
/// `PromptSpacing.quietBeforeReview` after anything else Lineform showed. What's New never asks for
/// a rating (owner, 2026-12-01: "it should be two separate things").
public enum ReviewAskPolicy {
    public static let ratedKey = "Lineform.reviewAsk.rated"

    public static func hasRated(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: ratedKey)
    }

    public static func noteRateTapped(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: ratedKey)
    }

    public static func suppressesAutomaticPrompt(defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        hasRated(defaults: defaults)
            || !PromptSpacing.allowsShowing(gap: PromptSpacing.quietBeforeReview, defaults: defaults, now: now)
    }
}

/// How often Apple's automatic review prompt may be requested (both apps): after a little real use
/// (`requiredEngagedSessions` sessions with a saved write, spanning `minimumEngagementAge`), then
/// again with each new app version or `reaskInterval` after the last request, whichever comes
/// first, and never sooner than `minimumGap` after the last request. StoreKit still decides whether
/// the sheet shows: at most three times a year, so asks are spread out rather than weekly, which
/// would spend all three in the first weeks.
public enum AutomaticReviewCadence {
    public static let requiredEngagedSessions = 3
    public static let minimumEngagementAge: TimeInterval = 3 * 24 * 60 * 60
    public static let minimumGap: TimeInterval = 7 * 24 * 60 * 60
    public static let reaskInterval: TimeInterval = 30 * 24 * 60 * 60

    /// Whether a request is due, given the last one (version and date, either may be missing).
    public static func isDue(lastPromptedVersion: String?, lastPromptedDate: Date?, appVersion: String, now: Date) -> Bool {
        if let lastPromptedDate, now.timeIntervalSince(lastPromptedDate) < minimumGap { return false }
        guard lastPromptedVersion == appVersion else { return true }
        // Asked in this version before dates were kept: wait for the next version.
        guard let lastPromptedDate else { return false }
        return now.timeIntervalSince(lastPromptedDate) >= reaskInterval
    }
}
