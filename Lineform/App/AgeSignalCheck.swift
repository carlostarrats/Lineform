import DeclaredAgeRange
import Foundation
import LineformCore
import os

/// Asks Apple for the person's age range once per launch, when the law needs it here (California's
/// Digital Age Assurance Act, AB 1043, from 2027-01-01). One file in both apps: each passes the
/// call that presents Apple's sheet over its own window. `AgeSignal` (LineformCore) records the
/// answer on this device. Spec: `docs/architecture/app-integration.md` § Age range.
///
/// Called only once the first window is on screen and the first-run screens are gone, so Apple's
/// sheet never lands on top of onboarding. Never under XCTest (guarded at each call site).
@MainActor
enum AgeSignalCheck {
    private static var hasRunThisLaunch = false
    /// Which way the check went (never the age itself).
    private static let log = Logger(subsystem: "com.lineform.app", category: "AgeSignal")

    @available(iOS 26.0, macOS 26.0, *)
    typealias Request = @MainActor (_ gate1: Int, _ gate2: Int?, _ gate3: Int?) async throws
        -> AgeRangeService.Response

    /// Asks if the law needs it here and records what came back.
    @available(iOS 26.0, macOS 26.0, *)
    static func run(request: Request, defaults: UserDefaults = .standard) async {
        guard !hasRunThisLaunch else { return }
        hasRunThisLaunch = true
        log.notice("Age range check started")
        let outcome = await outcome(request: request)
        log.notice("Age range check finished: \(outcome.logName, privacy: .public)")
        AgeSignal.record(outcome, defaults: defaults)
    }

    /// A system without Apple's age range (macOS before 26): nothing to ask.
    static func recordUnavailable(defaults: UserDefaults = .standard) {
        guard !hasRunThisLaunch else { return }
        hasRunThisLaunch = true
        AgeSignal.record(.notRequired, defaults: defaults)
    }

    @available(iOS 26.0, macOS 26.0, *)
    static func outcome(request: Request) async -> AgeSignal.Outcome {
        do {
            let required = try await isRequiredWithTimeLimit()
            log.notice("Age range required here: \(required, privacy: .public)")
            guard required else { return .notRequired }
            let gates = AgeSignal.gates
            switch try await request(gates.first, gates.second, gates.third) {
            case .declinedSharing:
                return .declined
            case let .sharing(range):
                return .sharing(lowerBound: range.lowerBound, upperBound: range.upperBound)
            @unknown default:
                return .failed
            }
        } catch AgeRangeService.Error.notAvailable {
            // No age range on this system or account: nothing to know.
            return .notRequired
        } catch {
            log.error("Age range check failed: \(String(describing: error), privacy: .public)")
            return .failed
        }
    }

    /// Apple's answer, or a failure after `requiredTimeLimit`: without the entitlement (Debug) the
    /// call never returns, and a check that never finishes would hold What's New back for good.
    @available(iOS 26.0, macOS 26.0, *)
    private static func isRequiredWithTimeLimit() async throws -> Bool {
        let result: Result<Bool, Swift.Error> = await withCheckedContinuation { continuation in
            let once = ResumeOnce(continuation)
            Task { @MainActor in
                do { once.resume(.success(try await isRequired())) } catch { once.resume(.failure(error)) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: requiredTimeLimit)
                once.resume(.failure(TimedOut()))
            }
        }
        return try result.get()
    }

    private static let requiredTimeLimit: Duration = .seconds(10)

    private struct TimedOut: Swift.Error {}

    /// Hands back whichever answer comes first; both tasks run on the main actor.
    private final class ResumeOnce {
        private var continuation: CheckedContinuation<Result<Bool, Swift.Error>, Never>?
        init(_ continuation: CheckedContinuation<Result<Bool, Swift.Error>, Never>) {
            self.continuation = continuation
        }
        func resume(_ result: Result<Bool, Swift.Error>) {
            continuation?.resume(returning: result)
            continuation = nil
        }
    }

    /// Apple decides who the law reaches (California and the other places with age laws); Lineform
    /// never guesses from location. Before iOS/macOS 26.4 there is no per-law answer, so the
    /// request runs wherever Apple's age features are on (26.2+), and not at all before that.
    /// `nonisolated`: older SDKs (Xcode on GitHub's macos-26 runner) mark `AgeRangeService`
    /// non-Sendable, so the main actor may not read its properties; only the `Bool` comes back.
    @available(iOS 26.0, macOS 26.0, *)
    nonisolated private static func isRequired() async throws -> Bool {
        if #available(iOS 26.4, macOS 26.4, *) {
            return try await AgeRangeService.shared.requiredRegulatoryFeatures.contains(.declaredAgeRangeRequired)
        }
        if #available(iOS 26.2, macOS 26.2, *) {
            return try await AgeRangeService.shared.isEligibleForAgeFeatures
        }
        return false
    }
}

private extension AgeSignal.Outcome {
    var logName: String {
        switch self {
        case .notRequired: "not required"
        case .sharing: "shared"
        case .declined: "declined"
        case .failed: "failed"
        }
    }
}

#if os(iOS)
import SwiftUI

/// iPhone: runs the check once the launch has restored its document and first run is gone.
struct AgeSignalLaunchCheck: ViewModifier {
    let isReady: Bool
    @Environment(\.requestAgeRange) private var requestAgeRange

    func body(content: Content) -> some View {
        content.task(id: isReady) {
            guard isReady else { return }
            // `nonisolated(unsafe)`: older SDKs (Xcode 26.6 on GitHub's runner) mark the action
            // non-Sendable and refuse the call; it is made and answered on the main actor.
            nonisolated(unsafe) let requestAgeRange = requestAgeRange
            await AgeSignalCheck.run { gate1, gate2, gate3 in
                try await requestAgeRange(ageGates: gate1, gate2, gate3)
            }
        }
    }
}
#endif

#if os(macOS)
import AppKit

extension AgeSignalCheck {
    /// Mac: waits for a visible document window (the first-launch intro hides them until it
    /// closes), then asks over it. Checks twice a second; costs nothing once it has run.
    static func runWhenWindowAppears() {
        guard #available(macOS 26.0, *) else {
            recordUnavailable()
            return
        }
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.windowController?.document != nil }) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { runWhenWindowAppears() }
            return
        }
        // `nonisolated(unsafe)`: as on the iPhone, older SDKs mark the service non-Sendable.
        nonisolated(unsafe) let service = AgeRangeService.shared
        Task { @MainActor in
            await run { gate1, gate2, gate3 in
                try await service.requestAgeRange(ageGates: gate1, gate2, gate3, in: window)
            }
        }
    }
}
#endif
