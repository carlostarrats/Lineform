import LineformCore
import XCTest
@testable import LineformiOS

/// The Recent documents widget's data (2026-12-11 audit): the app group the widget reads is the
/// one the app, the widget and the Share extension carry, and the list counts iCloud placeholders
/// by the Files list's rule. Temp folders only.
final class WidgetRecentsTests: XCTestCase {
    /// The widget extension cannot link `LineformCore`, so it spells the app group itself. If the
    /// two drift, the widget shows "No recent documents" or shared notes stop reaching pickup.
    func testTheWidgetsAppGroupIsTheOneEveryIPhoneTargetCarries() throws {
        XCTAssertEqual(WidgetRecents.appGroup, SharedNoteLocations.appGroupIdentifier)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for file in [
            "LineformiOS/LineformiOS.entitlements",
            "LineformiOS/LineformiOSDebug.entitlements",
            "LineformWidgets/LineformWidgets.entitlements",
            "LineformShareiOS/LineformShareiOS.entitlements",
            "LineformShareiOS/LineformShareiOSDebug.entitlements",
        ] {
            let data = try Data(contentsOf: root.appendingPathComponent(file))
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
            let groups = plist["com.apple.security.application-groups"] as? [String] ?? []
            XCTAssertTrue(groups.contains(WidgetRecents.appGroup), "\(file) lacks \(WidgetRecents.appGroup)")
        }
    }

    func testPlaceholdersCountUnderTheirRealNamesAndHiddenEntriesAreSkipped() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("WidgetRecentsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["Here.md", ".Cloud.md.icloud", ".secret.md", ".hidden/Inside.md", "Picture.png"] {
            try Data("x".utf8).write(to: folder.appendingPathComponent(name))
        }

        let titles = WidgetRecents.newestDocuments(in: [(url: folder, location: "On My iPhone")]).map(\.title)

        XCTAssertEqual(Set(titles), ["Here", "Cloud"])
        let cloud = try XCTUnwrap(WidgetRecents.newestDocuments(in: [(url: folder, location: "iCloud")])
            .first { $0.title == "Cloud" })
        XCTAssertEqual(cloud.path, folder.appendingPathComponent("Cloud.md").standardizedFileURL.path)
    }
}
