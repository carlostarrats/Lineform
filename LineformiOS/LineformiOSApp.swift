import LineformCore
import SwiftUI

/// Lineform on iPhone: one window holding one full-screen document.
@main
struct LineformiOSApp: App {
    /// Only for the orientation question: iOS asks the delegate, which answers with
    /// `OrientationGate`'s mask (Read and slides may turn; everything else stays upright).
    @UIApplicationDelegateAdaptor(LineformiOSAppDelegate.self) private var appDelegate
    /// The app has a single scene, so the open document lives here, where "Open in Lineform"
    /// from the Files app (`onOpenURL`) can reach it.
    @State private var document = OpenDocument.live()
    /// The reading profile, per device (`UserDefaults.standard`, never synced).
    @StateObject private var profileStore = ReadingProfileStore()
    /// Whether this launch shows first run, decided once. Never under XCTest: the test host IS the
    /// app, and the hosted tests expect the document on screen. Guarded here, at the launch call
    /// site, never inside the gate, whose own tests drive it directly.
    private let showsFirstRun = !Self.isRunningUnderTests && FirstRunGate.shouldShowAtLaunch()
    /// Whether this launch shows What's New, decided once, before first run can mark anything
    /// (`WhatsNewGate`: switched off until the owner says go; `LINEFORM_SHOW_WHATS_NEW=1` in Debug).
    private let showsWhatsNew = !Self.isRunningUnderTests && WhatsNewGate.shouldShow(
        appVersion: PhoneUpdateCommand.bundleShortVersion(),
        finishedOnboardingBefore: FirstRunGate.hasCompleted(),
        allowsForcing: Self.allowsDebugForcing
    )

    /// Debug builds honour the QA overrides; Release never does.
    static var allowsDebugForcing: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// True when this process is a test host rather than a real launch: the same check as the
    /// Mac's `AnnouncementStore.isRunningUnderTests`, which lives in the Mac app, not the package.
    static var isRunningUnderTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init() {
        // Atkinson Hyperlegible and OpenDyslexic ship in `Fonts/` (shared with the Mac app, by
        // reference, with their licences); register them before the first editor resolves a font.
        BundledFontRegistrar.registerFonts()
    }

    @Environment(\.scenePhase) private var scenePhase

    /// A file from Files or another app opens as is; a widget's `lineform://` link opens that
    /// document or starts a new note.
    @MainActor
    static func handleOpen(_ url: URL, document: OpenDocument) async {
        switch WidgetRecents.link(from: url) {
        case .newNote:
            try? await PhoneIntentRouter.shared.handle(.newNote(""))
        case .open(let file):
            await document.openReportingFailure(file)
        case nil:
            await document.openReportingFailure(url)
        }
    }

    /// Writes the newest documents for the home-screen widget (titles, locations and folder names only).
    static func refreshWidgetRecents() {
        Task.detached(priority: .utility) {
            let resolver = DocumentFolderResolver.live()
            var roots: [(url: URL, location: String)] = []
            if let cloud = resolver.iCloudFolder() { roots.append((cloud, String(localized: "iCloud"))) }
            roots.append((resolver.deviceFolder, String(localized: "On My iPhone")))
            WidgetRecents.save(WidgetRecents.newestDocuments(in: roots))
        }
    }

    var body: some Scene {
        WindowGroup {
            DocumentScreen(document: document, profileStore: profileStore, showsFirstRun: showsFirstRun,
                           showsWhatsNew: showsWhatsNew,
                           opensKeyboardAtLaunch: LaunchKeyboard.isOwed(
                               isRunningUnderTests: Self.isRunningUnderTests, showsFirstRun: showsFirstRun))
                .onOpenURL { url in Task { await Self.handleOpen(url, document: document) } }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // The announcement check (once a day at most, gated by the setting) when the app
            // comes to the foreground: launch included. Never in the test host, at this call site.
            if PhoneAnnouncementStore.checksOnSceneChange(to: phase, isRunningUnderTests: Self.isRunningUnderTests) {
                Task { await PhoneAnnouncementStore.shared.checkIfNeeded(isEnabled: AppSettings.shared.checksForAnnouncements) }
            }
            // The widget's list: on launch and whenever the app leaves (after the save).
            if !Self.isRunningUnderTests, phase != .inactive { Self.refreshWidgetRecents() }
            // Spotlight's note titles catch up with files changed while the app was away (titles
            // and locations only, on the device). Never in the test host, at this call site.
            if phase == .active, !Self.isRunningUnderTests { PhoneSpotlightIndex.shared.scheduleRefresh() }
            // Notes the Share extension left in the app group move into On My iPhone (new files
            // only, off main: the open document is never touched). Never in the test host.
            if phase == .active, !Self.isRunningUnderTests { PhoneSharedNotePickup.run() }
        }
    }
}
