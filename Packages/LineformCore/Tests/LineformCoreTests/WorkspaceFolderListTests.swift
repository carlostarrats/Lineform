import XCTest
@testable import LineformCore

/// The Workspace Folders list: what may be added (a folder twice, one inside another, Lineform's
/// own folders), the order, removal, persistence and the one-time move from the single workspace.
/// Each of these decides which folders the writer can reach, so a wrong answer is lost access.
final class WorkspaceFolderListTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkspaceFolderListTests-\(UUID().uuidString)", isDirectory: true)
        for path in ["a/Notes/Sub", "a/Notes 2", "b/Writing", "Container/Lineform/Inner", "Device"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        suiteName = "WorkspaceFolderListTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    private func url(_ path: String) -> URL { root.appendingPathComponent(path, isDirectory: true) }

    private var existing: [WorkspaceFolderList.ShownFolder] {
        [.init(name: "Notes", url: url("a/Notes"))]
    }

    private var own: [WorkspaceFolderList.ShownFolder] {
        [.init(name: "Lineform", url: url("Container/Lineform")), .init(name: "On My iPhone", url: url("Device"))]
    }

    func testSameFolderTwiceIsRefusedThroughFileIdentity() {
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("a/Notes"), existing: existing, own: own),
            .alreadyInside("Notes")
        )
        // Another spelling of the same folder (a trailing `.` component) is the same folder.
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("a/Notes/Sub/.."), existing: existing, own: own),
            .alreadyInside("Notes")
        )
    }

    func testFolderInsideOrHoldingAWorkspaceIsRefused() {
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("a/Notes/Sub"), existing: existing, own: own),
            .alreadyInside("Notes")
        )
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("a"), existing: existing, own: own),
            .alreadyInside("Notes"),
            "a folder holding a workspace names that workspace"
        )
    }

    func testOverlapIsDecidedOnAComponentBoundary() {
        XCTAssertNil(WorkspaceFolderList.refusal(adding: url("a/Notes 2"), existing: existing, own: own))
        XCTAssertNil(WorkspaceFolderList.refusal(adding: url("b/Writing"), existing: existing, own: own))
        XCTAssertFalse(WorkspaceFolderList.isInside("/a/Notes 2", "/a/Notes"))
        XCTAssertTrue(WorkspaceFolderList.isInside("/a/Notes/x", "/a/Notes"))
        XCTAssertFalse(WorkspaceFolderList.isInside("/a/Notes", "/a/Notes"))
    }

    func testLineformsOwnFoldersAndFoldersInsideThemAreRefused() {
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("Container/Lineform"), existing: [], own: own),
            .alreadyShown("Lineform")
        )
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("Container/Lineform/Inner"), existing: [], own: own),
            .alreadyInside("Lineform")
        )
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("Device"), existing: [], own: own),
            .alreadyShown("On My iPhone")
        )
        XCTAssertEqual(
            WorkspaceFolderList.refusal(adding: url("Container"), existing: [], own: own),
            .alreadyShown("Lineform"),
            "a folder holding Lineform's own folder already shows"
        )
    }

    func testOrderIsTheOrderAddedAndRemoveTakesOnlyThatFolder() {
        var list = WorkspaceFolderList()
        let first = WorkspaceFolder(bookmark: Data([1]), name: "Notes", location: "Dropbox")
        let second = WorkspaceFolder(bookmark: Data([2]), name: "Writing")
        let third = WorkspaceFolder(bookmark: Data([3]), name: "Docs")
        list.append(first)
        list.append(second)
        list.append(third)
        list.append(second)
        XCTAssertEqual(list.folders.map(\.name), ["Notes", "Writing", "Docs"])
        XCTAssertEqual(list.remove(id: second.id)?.name, "Writing")
        XCTAssertEqual(list.folders.map(\.id), [first.id, third.id])
        XCTAssertNil(list.remove(id: second.id))
    }

    func testRoundTripThroughDefaultsKeepsIdsBookmarksAndOrder() {
        var list = WorkspaceFolderList()
        list.append(WorkspaceFolder(bookmark: Data([9, 8, 7]), name: "Notes", location: "Dropbox"))
        list.append(WorkspaceFolder(bookmark: Data([1]), name: "Writing", location: nil))
        list.save(to: defaults)
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults), list)

        var refreshed = list.folders[0]
        refreshed.bookmark = Data([4, 4])
        refreshed.name = "Renamed"
        list.update(refreshed)
        list.save(to: defaults)
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders.first, refreshed)
    }

    func testUndecodableListReadsEmptyAndIsLeftInPlace() {
        defaults.set(Data("not json".utf8), forKey: LineformSettingKeys.workspaceFolders)
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders, [])
        XCTAssertEqual(defaults.data(forKey: LineformSettingKeys.workspaceFolders), Data("not json".utf8))
    }

    func testMigrationCarriesTheSingleWorkspaceAndTurnsTheSwitchOn() {
        let bookmark = Data([5, 6, 7])
        let snapshot = Data("[]".utf8)
        defaults.set(bookmark, forKey: LineformSettingKeys.workspaceBookmark)
        defaults.set(snapshot, forKey: LineformSettingKeys.workspaceSnapshot)
        XCTAssertFalse(WorkspaceFolderList.isEnabled(in: defaults), "off by default")

        let migrated = WorkspaceFolderList.migrateIfNeeded(in: defaults) { _ in "Notes" }

        let list = WorkspaceFolderList.load(from: defaults)
        XCTAssertEqual(list.folders.count, 1)
        XCTAssertEqual(list.folders.first?.bookmark, bookmark)
        XCTAssertEqual(list.folders.first?.name, "Notes")
        XCTAssertEqual(list.folders.first?.id, migrated?.id)
        XCTAssertTrue(WorkspaceFolderList.isEnabled(in: defaults))
        XCTAssertEqual(defaults.data(forKey: WorkspaceFolderList.snapshotKey(for: migrated!.id)), snapshot)
        // The old keys stay readable, so an older build still finds its folder.
        XCTAssertEqual(defaults.data(forKey: LineformSettingKeys.workspaceBookmark), bookmark)
        XCTAssertEqual(defaults.data(forKey: LineformSettingKeys.workspaceSnapshot), snapshot)

        // Once only: removing the folder later never brings it back.
        var emptied = list
        emptied.remove(id: list.folders[0].id)
        emptied.save(to: defaults)
        XCTAssertNil(WorkspaceFolderList.migrateIfNeeded(in: defaults))
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders, [])
    }

    func testMigrationWithoutABookmarkLeavesTheSwitchOff() {
        XCTAssertNil(WorkspaceFolderList.migrateIfNeeded(in: defaults))
        XCTAssertFalse(WorkspaceFolderList.isEnabled(in: defaults))
        XCTAssertNil(defaults.object(forKey: LineformSettingKeys.showWorkspaceFolders))
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders, [])
    }

    func testRefusalMessagesNameTheFolder() {
        XCTAssertTrue(WorkspaceFolderList.Refusal.alreadyInside("Notes").message.contains("Notes"))
        XCTAssertTrue(WorkspaceFolderList.Refusal.alreadyShown("Lineform").message.contains("Lineform"))
    }
}

final class WorkspaceLocationLabelTests: XCTestCase {
    func testFileProviderFoldersAreNamedForTheirProvider() {
        let label = { (path: String) in
            WorkspaceLocationLabel.label(
                path: path, containerDisplayName: nil, volumeName: "Macintosh HD", isRootVolume: true, localName: "This Mac"
            )
        }
        XCTAssertEqual(label("/Users/me/Library/CloudStorage/Dropbox/Notes"), "Dropbox")
        XCTAssertEqual(label("/Users/me/Library/CloudStorage/Dropbox-Personal/Notes"), "Dropbox")
        XCTAssertEqual(label("/Users/me/Library/CloudStorage/GoogleDrive-me@example.com/My Drive/Notes"), "Google Drive")
        XCTAssertEqual(label("/Users/me/Library/CloudStorage/OneDrive-Personal/Notes"), "OneDrive")
    }

    func testICloudDriveServersAndTheLocalDisk() {
        XCTAssertEqual(
            WorkspaceLocationLabel.label(
                path: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Notes",
                containerDisplayName: "iCloud Drive", volumeName: "Macintosh HD", isRootVolume: true, localName: "This Mac"
            ),
            "iCloud Drive"
        )
        XCTAssertEqual(
            WorkspaceLocationLabel.label(
                path: "/Volumes/home-server/writing", containerDisplayName: nil, volumeName: "home-server",
                isRootVolume: false, localName: "This Mac"
            ),
            "home-server"
        )
        XCTAssertEqual(
            WorkspaceLocationLabel.label(
                path: "/Users/me/Documents/Notes", containerDisplayName: nil, volumeName: "Macintosh HD",
                isRootVolume: true, localName: "This Mac"
            ),
            "This Mac"
        )
    }

    func testUnknownIsNilNeverAPath() {
        XCTAssertNil(WorkspaceLocationLabel.label(
            path: "/private/var/mobile/Containers/Shared/AppGroup/ABC/File Provider Storage/Notes",
            containerDisplayName: nil, volumeName: nil, isRootVolume: false, localName: nil
        ))
        XCTAssertNil(WorkspaceLocationLabel.label(
            path: "/Users/me/Notes", containerDisplayName: nil, volumeName: nil, isRootVolume: true, localName: nil
        ))
    }
}
