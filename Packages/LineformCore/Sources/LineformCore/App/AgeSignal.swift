import Foundation

/// The age range Apple shares at launch (California's Digital Age Assurance Act, AB 1043, from
/// 2027-01-01: every app asks the system for the person's age range when it is downloaded and
/// launched, and what comes back counts as known). Shared by both apps; each app supplies only the
/// call that presents Apple's sheet over its window (`AgeSignalCheck`, in the app: the package
/// never imports DeclaredAgeRange, which brings in SwiftUI). Spec:
/// `docs/architecture/app-integration.md` § Age range.
///
/// Lineform collects nothing about the person, so the answer changes nothing in the app. It stays
/// on this device (`UserDefaults.standard`, never synced, never sent anywhere).
public enum AgeSignal {
    /// Apple's age bands: under 13, 13–15, 16–17, 18 and over.
    public static let gates = (first: 13, second: 16, third: 18)

    static let checkedKey = "Lineform.ageSignal.checked"
    static let lowerBoundKey = "Lineform.ageSignal.lowerBound"
    static let upperBoundKey = "Lineform.ageSignal.upperBound"
    static let declinedKey = "Lineform.ageSignal.declined"
    static let answeredKey = "Lineform.ageSignal.answered"
    static let dateKey = "Lineform.ageSignal.date"

    /// What one launch's check found.
    public enum Outcome: Equatable, Sendable {
        /// The law does not reach this person or this system (Apple says no age range is needed
        /// here, or the system has no age range to give).
        case notRequired
        /// Apple shared the band; a bound is nil when the band is open on that side.
        case sharing(lowerBound: Int?, upperBound: Int?)
        /// The person chose not to share.
        case declined
        /// The request failed; it runs again next launch.
        case failed
    }

    /// The age range Lineform knows, if any.
    public struct Known: Equatable, Sendable {
        public let lowerBound: Int?
        public let upperBound: Int?

        public init(lowerBound: Int?, upperBound: Int?) {
            self.lowerBound = lowerBound
            self.upperBound = upperBound
        }
    }

    /// Notes what the launch's check found. The first answer the person gives (share or decline)
    /// counts as one of Lineform's asks for `PromptSpacing`: that is when Apple's sheet shows.
    public static func record(_ outcome: Outcome, defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set(true, forKey: checkedKey)
        switch outcome {
        case .notRequired, .failed:
            return
        case let .sharing(lower, upper):
            noteFirstAnswer(defaults: defaults, now: now)
            set(lower, forKey: lowerBoundKey, defaults: defaults)
            set(upper, forKey: upperBoundKey, defaults: defaults)
            defaults.set(false, forKey: declinedKey)
        case .declined:
            noteFirstAnswer(defaults: defaults, now: now)
            defaults.removeObject(forKey: lowerBoundKey)
            defaults.removeObject(forKey: upperBoundKey)
            defaults.set(true, forKey: declinedKey)
        }
        defaults.set(now, forKey: dateKey)
    }

    /// The check has finished on an earlier launch. What's New waits for this, so Apple's sheet
    /// and the card never show in the same launch.
    public static func hasChecked(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: checkedKey)
    }

    /// The band Apple last shared, or nil (never shared, or declined).
    public static func known(defaults: UserDefaults = .standard) -> Known? {
        guard defaults.object(forKey: answeredKey) != nil, !defaults.bool(forKey: declinedKey) else { return nil }
        return Known(
            lowerBound: defaults.object(forKey: lowerBoundKey) as? Int,
            upperBound: defaults.object(forKey: upperBoundKey) as? Int
        )
    }

    private static func noteFirstAnswer(defaults: UserDefaults, now: Date) {
        guard defaults.object(forKey: answeredKey) == nil else { return }
        defaults.set(true, forKey: answeredKey)
        PromptSpacing.noteShown(defaults: defaults, now: now)
    }

    private static func set(_ value: Int?, forKey key: String, defaults: UserDefaults) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}
