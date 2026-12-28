import XCTest
import Security
@testable import Lineform

final class ReleaseResourceTests: XCTestCase {
    func testAppEntitlementsStayLocalFirst() throws {
        var staticCode: SecStaticCode?
        XCTAssertEqual(
            SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &staticCode),
            errSecSuccess
        )
        let appCode = try XCTUnwrap(staticCode)

        var signingInformation: CFDictionary?
        XCTAssertEqual(
            SecCodeCopySigningInformation(
                appCode,
                SecCSFlags(rawValue: kSecCSSigningInformation),
                &signingInformation
            ),
            errSecSuccess
        )
        let signingInfo = try XCTUnwrap(signingInformation as? [String: Any])
        let entitlements = try XCTUnwrap(
            signingInfo[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        )

        XCTAssertEqual(entitlements["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(entitlements["com.apple.security.files.user-selected.read-write"] as? Bool, true)
        // WKWebView needs this for its helper processes even when rendering bundled intro files.
        XCTAssertEqual(entitlements["com.apple.security.network.client"] as? Bool, true)
    }

    func testReleaseEntitlementsDeclareLineformICloudDocumentsContainer() throws {
        let entitlements = try releaseEntitlements()

        XCTAssertEqual(entitlements["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(entitlements["com.apple.security.files.user-selected.read-write"] as? Bool, true)
        XCTAssertEqual(entitlements["com.apple.security.network.client"] as? Bool, true)
        // Sparkle is gone (App Store distribution): its two mach-lookup exceptions went with
        // it. A temporary-exception entitlement is a review flag on its own, so assert the
        // absence rather than remember it.
        XCTAssertNil(entitlements["com.apple.security.temporary-exception.mach-lookup.global-name"])
        XCTAssertEqual(entitlements["com.apple.application-identifier"] as? String, "TV4QZT7A7X.com.lineform.app")
        XCTAssertEqual(entitlements["com.apple.developer.team-identifier"] as? String, "TV4QZT7A7X")
        XCTAssertEqual(entitlements["com.apple.developer.icloud-container-environment"] as? String, "Production")
        XCTAssertEqual(entitlements["com.apple.developer.icloud-services"] as? [String], ["CloudDocuments"])
        XCTAssertEqual(
            entitlements["com.apple.developer.icloud-container-identifiers"] as? [String],
            ["iCloud.com.lineform.app"]
        )
        let ubiquityContainers = try XCTUnwrap(
            entitlements["com.apple.developer.ubiquity-container-identifiers"] as? [String]
        )
        XCTAssertEqual(ubiquityContainers, ["iCloud.com.lineform.app"])
        // Change marks (Build 4): the save and seen fingerprints sync through the user's iCloud
        // key-value store, shared with the iPhone app (same bundle id, so the same store).
        XCTAssertEqual(entitlements["com.apple.developer.ubiquity-kvstore-identifier"] as? String,
                       "$(TeamIdentifierPrefix)com.lineform.app")
        // Apple's age range at launch (AB 1043): without it the request fails in the shipped app.
        XCTAssertEqual(entitlements["com.apple.developer.declared-age-range"] as? Bool, true)
    }

    func testDebugEntitlementsOmitICloudSoUnprovisionedBuildsLaunch() throws {
        // Debug ships no iCloud entitlement on purpose: a restricted iCloud
        // container entitlement cannot be satisfied under ad-hoc ("Sign to Run
        // Locally") signing, which would stop the test host from launching on CI.
        // Absence of the entitlement is also what isolates dev/CI build churn from
        // the production container so macOS can never treat the app as uninstalled
        // and purge real users' files.
        let entitlements = try debugEntitlements()
        XCTAssertNil(entitlements["com.apple.developer.icloud-services"])
        XCTAssertNil(entitlements["com.apple.developer.icloud-container-identifiers"])
        XCTAssertNil(entitlements["com.apple.developer.ubiquity-container-identifiers"])
        XCTAssertNil(entitlements["com.apple.developer.ubiquity-kvstore-identifier"],
                     "Debug uses the in-memory fingerprint store; no iCloud entitlement in Debug")
    }

    func testReleaseMarkdownResourcesAreBundled() throws {
        for resource in ["MarkdownGuide", "Help", "Privacy", "AccessibilityNutritionLabel"] {
            XCTAssertNotNil(Bundle.main.url(forResource: resource, withExtension: "md"), "\(resource).md should be bundled.")
        }

        for resource in ["FontLicenseReview", "AppStoreMetadata", "ReleaseReadiness"] {
            XCTAssertNil(Bundle.main.url(forResource: resource, withExtension: "md"), "\(resource).md is an internal release artifact and should not be bundled.")
        }
    }

    func testAboutPanelMetadataUsesCarlosCopyrightAndAppIcon() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)

        XCTAssertEqual(info["CFBundleIconFile"] as? String, "AppIcon")
        XCTAssertEqual(info["CFBundleIconName"] as? String, "AppIcon")
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "2.0.2")
        // No SU* keys: App Store apps may not ship their own updater, and Sparkle's
        // unsandboxed helpers fail upload validation outright.
        for sparkleKey in [
            "SUFeedURL", "SUPublicEDKey", "SUEnableAutomaticChecks",
            "SUEnableInstallerLauncherService", "SUEnableInstallerConnectionService",
            "SUEnableInstallerStatusService"
        ] {
            XCTAssertNil(info[sparkleKey], "\(sparkleKey) must not survive into an App Store build.")
        }
        XCTAssertEqual(
            info["NSHumanReadableCopyright"] as? String,
            AppMenuConfiguration.aboutCopyright
        )
        XCTAssertNotNil(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
    }

    /// Both keys are App Store submission requirements and neither has any effect on a local
    /// build, so nothing else would notice if they went missing. Missing
    /// `LSApplicationCategoryType` is an outright rejection; missing
    /// `ITSAppUsesNonExemptEncryption` stops every submission to ask the export question by hand.
    func testInfoPlistCarriesAppStoreSubmissionKeys() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)

        XCTAssertEqual(info["LSApplicationCategoryType"] as? String, "public.app-category.productivity")
        XCTAssertEqual(info["ITSAppUsesNonExemptEncryption"] as? Bool, false)
    }

    /// The "Other" AI provider may use plain `http` on the local machine only. If ATS ever needs
    /// loosening for that, the ONLY permitted key is `NSAllowsLocalNetworking`; arbitrary loads
    /// (in any form) would let every remote http address through and are a review flag.
    func testATSAllowsAtMostLocalNetworking() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        guard let ats = info["NSAppTransportSecurity"] else { return }
        let dictionary = try XCTUnwrap(ats as? [String: Any], "NSAppTransportSecurity must be a dictionary")
        XCTAssertEqual(Set(dictionary.keys), ["NSAllowsLocalNetworking"])
        XCTAssertEqual(dictionary["NSAllowsLocalNetworking"] as? Bool, true)
        for key in dictionary.keys {
            XCTAssertFalse(key.hasPrefix("NSAllowsArbitraryLoads"), key)
        }
    }

    func testInfoPlistDeclaresLineformICloudDocumentsContainer() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        let containers = try XCTUnwrap(info["NSUbiquitousContainers"] as? [String: [String: Any]])
        let lineformContainer = try XCTUnwrap(containers["iCloud.com.lineform.app"])

        XCTAssertEqual(lineformContainer["NSUbiquitousContainerName"] as? String, "Lineform")
        XCTAssertEqual(lineformContainer["NSUbiquitousContainerIsDocumentScopePublic"] as? Bool, true)
        XCTAssertEqual(lineformContainer["NSUbiquitousContainerSupportedFolderLevels"] as? String, "Any")
    }

    func testMarkdownGuideDocumentsRealMarkdownEditing() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "MarkdownGuide", withExtension: "md"))
        let guide = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(guide.contains("real Markdown files"))
        XCTAssertTrue(guide.contains("# Heading"))
    }

    func testPrivacyDocDescribesAIConnection() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "Privacy", withExtension: "md"))
        let privacy = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(privacy.contains("Connect Your AI"), "Privacy.md must say how the AI connection works.")
        XCTAssertTrue(privacy.contains("Keychain"), "Privacy.md must say where the API key is kept.")
    }

    func testBundledFontLicensesShipWithBundledFonts() {
        for resource in ["OFL-AtkinsonHyperlegibleNext", "OFL-OpenDyslexic"] {
            XCTAssertNotNil(
                Bundle.main.url(forResource: resource, withExtension: "txt", subdirectory: "Fonts"),
                "\(resource).txt should ship with bundled fonts."
            )
        }
        // The 2020 Atkinson Hyperlegible files were replaced by Next.
        XCTAssertNil(Bundle.main.url(forResource: "OFL-AtkinsonHyperlegible", withExtension: "txt", subdirectory: "Fonts"))
        XCTAssertNil(Bundle.main.url(forResource: "AtkinsonHyperlegible-Regular", withExtension: "ttf", subdirectory: "Fonts"))

        XCTAssertNil(Bundle.main.url(forResource: "OFL-Lexend", withExtension: "txt", subdirectory: "Fonts"))
    }

    @MainActor
    func testFirstPublicReleaseMigrationClearsLegacyTestingState() {
        let defaults = TestDefaults.makeSuite("LineformFirstPublicReleaseMigrationTests")
        defaults.set(true, forKey: LineformLaunchDefaults.legacyFirstLaunchIntroCompletedKey)
        defaults.set(Data([0x01]), forKey: "Lineform.outline.workspaceBookmark")
        defaults.set(Data([0x02]), forKey: "Lineform.outline.workspaceSnapshot")
        var recentDocumentsClearCount = 0

        let didMigrate = LineformLaunchDefaults.migrateFirstPublicReleaseDefaultsIfNeeded(defaults: defaults) {
            recentDocumentsClearCount += 1
        }

        XCTAssertTrue(didMigrate)
        XCTAssertNil(defaults.object(forKey: LineformLaunchDefaults.legacyFirstLaunchIntroCompletedKey))
        XCTAssertNil(defaults.object(forKey: "Lineform.outline.workspaceBookmark"))
        XCTAssertNil(defaults.object(forKey: "Lineform.outline.workspaceSnapshot"))
        XCTAssertTrue(defaults.bool(forKey: LineformLaunchDefaults.firstPublicReleaseDefaultsInitializedKey))
        XCTAssertEqual(recentDocumentsClearCount, 1)
    }

    @MainActor
    func testFirstPublicReleaseMigrationIsIdempotentAfterMarkerIsSet() {
        let defaults = TestDefaults.makeSuite("LineformFirstPublicReleaseMigrationIdempotentTests")
        defaults.set(true, forKey: LineformLaunchDefaults.firstPublicReleaseDefaultsInitializedKey)
        defaults.set(Data([0x01]), forKey: "Lineform.outline.workspaceBookmark")
        var recentDocumentsClearCount = 0

        let didMigrate = LineformLaunchDefaults.migrateFirstPublicReleaseDefaultsIfNeeded(defaults: defaults) {
            recentDocumentsClearCount += 1
        }

        XCTAssertFalse(didMigrate)
        XCTAssertNotNil(defaults.object(forKey: "Lineform.outline.workspaceBookmark"))
        XCTAssertEqual(recentDocumentsClearCount, 0)
    }

    @MainActor
    func testFirstLaunchIntroCompletionIgnoresLegacyDebugKey() {
        // Single-use suite, NOT a fixed name: this test writes the versioned key at the end and
        // asserts it reads `false` at the start, so a reused name hands the next run its own
        // leftovers and the failure looks like a regression in `hasCompletedFirstLaunchIntro`.
        let defaults = TestDefaults.makeSuite("LineformFirstLaunchIntroCompletionTests")
        XCTAssertNil(
            defaults.object(forKey: LineformLaunchDefaults.firstLaunchIntroCompletedKey),
            "Suite is not isolated — the assertion below would be testing leftover state, not behaviour."
        )
        defaults.set(true, forKey: LineformLaunchDefaults.legacyFirstLaunchIntroCompletedKey)

        // The regression guard: completing the OLD intro must not suppress the new one.
        XCTAssertFalse(LineformLaunchDefaults.hasCompletedFirstLaunchIntro(defaults: defaults))

        LineformLaunchDefaults.markFirstLaunchIntroCompleted(defaults: defaults)

        XCTAssertTrue(LineformLaunchDefaults.hasCompletedFirstLaunchIntro(defaults: defaults))
    }

    func testDebugAndReleaseBuildsUseSeparateDefaultsDomains() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Lineform.xcodeproj/project.pbxproj")
        let project = try String(contentsOf: projectURL, encoding: .utf8)

        XCTAssertTrue(project.contains("PRODUCT_BUNDLE_IDENTIFIER = com.lineform.app.debug;"))
        XCTAssertTrue(project.contains("PRODUCT_BUNDLE_IDENTIFIER = com.lineform.app;"))
        XCTAssertTrue(project.contains("CODE_SIGN_ENTITLEMENTS = Lineform/LineformDebug.entitlements;"))
        XCTAssertTrue(project.contains("CODE_SIGN_ENTITLEMENTS = Lineform/Lineform.entitlements;"))
        XCTAssertTrue(project.contains("com.apple.iCloud = {"))
        XCTAssertTrue(project.contains("enabled = 1;"))
    }

    /// `com.apple.security.print` must be in BOTH entitlement files or printing fails outright —
    /// a sandbox denial, not a degraded path, and one that only shows up when a user hits ⌘P.
    func testPrintEntitlementIsPresentInBothConfigurations() throws {
        XCTAssertEqual(
            try releaseEntitlements()["com.apple.security.print"] as? Bool,
            true,
            "Release must keep com.apple.security.print or ⌘P fails outright"
        )
        XCTAssertEqual(
            try debugEntitlements()["com.apple.security.print"] as? Bool,
            true,
            "Debug must keep com.apple.security.print or ⌘P fails outright"
        )
    }

    /// `AppIntents.framework` must stay LINKED in the app target's Frameworks phase. `import
    /// AppIntents` alone is not enough: without the link no `Metadata.appintents` is emitted and
    /// the Shortcuts/Spotlight/Siri actions silently never register. That shipped broken once —
    /// nothing else in the build fails, so only the artifact's presence catches it.
    func testAppIntentsMetadataIsEmittedIntoTheBundle() throws {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Metadata.appintents")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: url.path),
            "Metadata.appintents is missing — AppIntents.framework is no longer linked, so the "
                + "Shortcuts/Spotlight/Siri actions will not register."
        )
    }

    private func releaseEntitlements() throws -> [String: Any] {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let entitlementsURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Lineform/Lineform.entitlements")
        let data = try Data(contentsOf: entitlementsURL)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    private func debugEntitlements() throws -> [String: Any] {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let entitlementsURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Lineform/LineformDebug.entitlements")
        let data = try Data(contentsOf: entitlementsURL)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }
}
