import Foundation

/// A release that has a What's New card. Shown once to people who already used Lineform, never to
/// new users (onboarding covers the same ground). Spec:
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
    public static let current = WhatsNewRelease(id: "2.0", isEnabled: false)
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
        allowsForcing: Bool
    ) -> Bool {
        if isForced(environment: environment, allowsForcing: allowsForcing) { return true }
        guard release.isEnabled, finishedOnboardingBefore else { return false }
        guard AppVersionOrder.isAtLeast(appVersion, release.id) else { return false }
        return !seenIDs(defaults).contains(release.id)
    }

    /// The Debug override is on: the card, review step included, shows whatever the flags say.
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

/// When the review card (step 2 of What's New) may show, and whether Apple's automatic usage-based
/// review prompt should stay quiet. Never again once the person tapped Rate; otherwise no sooner
/// than `cooldown` after it last showed. Inside that window the automatic prompt stays quiet too,
/// so nobody is asked twice.
public enum ReviewAskPolicy {
    public static let ratedKey = "Lineform.reviewAsk.rated"
    public static let lastShownDateKey = "Lineform.reviewAsk.lastShownDate"
    /// About six months.
    public static let cooldown: TimeInterval = 182 * 24 * 60 * 60

    public static func canShowCard(defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        guard !defaults.bool(forKey: ratedKey) else { return false }
        guard let last = defaults.object(forKey: lastShownDateKey) as? Date else { return true }
        return now.timeIntervalSince(last) >= cooldown
    }

    public static func noteCardShown(defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set(now, forKey: lastShownDateKey)
    }

    public static func noteRateTapped(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: ratedKey)
    }

    /// True while Apple's automatic prompt should stay quiet: the card showed less than `cooldown`
    /// ago, or the person already tapped Rate on it.
    public static func suppressesAutomaticPrompt(defaults: UserDefaults = .standard, now: Date = Date()) -> Bool {
        if defaults.bool(forKey: ratedKey) { return true }
        guard let last = defaults.object(forKey: lastShownDateKey) as? Date else { return false }
        return now.timeIntervalSince(last) < cooldown
    }
}
