import AppKit
import XCTest
@testable import Lineform
@testable import LineformCore

final class OutlineSidebarViewTests: XCTestCase {
    @MainActor
    func testEmptyOutlineMessageExplainsHowToPopulateSidebar() {
        XCTAssertEqual(OutlineSidebarView.emptyStateInstruction, "Add # Title or ## Section to build an outline.")
        XCTAssertEqual(OutlineSidebarView.emptyStateFontSize, 12)
    }

    @MainActor
    func testOutlineDrawerAddsOutlineFilesAndMarkdownBasicsTabs() {
        XCTAssertEqual(OutlineSidebarView.tabTitles, ["Outline", "Files", "Markdown Basics"])
        XCTAssertTrue(OutlineSidebarView.tabsFillAvailableWidth)
        XCTAssertTrue(OutlineSidebarView.tabsUseNativeEqualWidthSegments)
        XCTAssertTrue(OutlineSidebarView.tabsUseExplicitThemeAppearance)
        XCTAssertEqual(OutlineSidebarView.tabAppearanceName(usesDarkChrome: false), .aqua)
        XCTAssertEqual(OutlineSidebarView.tabAppearanceName(usesDarkChrome: true), .darkAqua)
    }

    @MainActor
    func testFilesTabUsesICloudAndReplaceableWorkspaceRoots() {
        XCTAssertEqual(OutlineSidebarView.chooseWorkspaceButtonTitle, "Choose")
        XCTAssertEqual(OutlineSidebarView.changeWorkspaceButtonTitle, "Change")
        XCTAssertTrue(OutlineSidebarView.filesRowsFillAvailableWidth)
        XCTAssertEqual(OutlineSidebarView.filesContentHorizontalPadding, 6)
        XCTAssertEqual(OutlineSidebarView.filesRootRowHeight, 28)
        XCTAssertEqual(OutlineSidebarView.filesChildRowHeight, 26)
        XCTAssertEqual(OutlineSidebarView.filesRootCardCornerRadius, 14)
        XCTAssertEqual(OutlineSidebarView.filesRowBackgroundHorizontalInset, 6)
        XCTAssertEqual(OutlineSidebarView.filesRootCardTopOutset, 3)
        XCTAssertLessThan(OutlineSidebarView.filesUnavailableRootOpacity, 0.7)
        XCTAssertTrue(OutlineSidebarView.filesActionUsesPillStyle)
        XCTAssertTrue(OutlineSidebarView.filesActionButtonsUseHighContrastFill)
        XCTAssertTrue(OutlineSidebarView.filesActionButtonsReverseInDarkMode)
        XCTAssertTrue(OutlineSidebarView.filesActionButtonsShowHoverState)
        XCTAssertTrue(OutlineSidebarView.filesRootTextFollowsDisclosureDirectly)
        XCTAssertTrue(OutlineSidebarView.filesRootDisclosureIsVisualOnly)
        XCTAssertTrue(OutlineSidebarView.filesRootTextTogglesCollapse)
        XCTAssertTrue(OutlineSidebarView.fileSelectionReplacesCurrentWindow)
        XCTAssertTrue(OutlineSidebarView.fileSelectionUsesNativeSavePrompt)
        XCTAssertEqual(OutlineSidebarView.workspaceDisconnectedSystemImage, "exclamationmark.triangle.fill")
        XCTAssertTrue(OutlineSidebarView.filesRootRowsShowLeadingIcons)
    }

    @MainActor
    func testWorkspaceTitleDerivesFromFolderNameElseWorkspace() {
        XCTAssertEqual(OutlineFileBrowserStore.workspaceTitle(for: nil), "Workspace")
        let url = URL(fileURLWithPath: "/tmp/Raw Files", isDirectory: true)
        XCTAssertEqual(OutlineFileBrowserStore.workspaceTitle(for: url), "Raw Files")
    }

    @MainActor
    func testRootDisclosureShownOnlyWhenExpandableChildrenExist() {
        XCTAssertTrue(OutlineSidebarView.rootShowsDisclosure(state: .available, isEmpty: false))
        XCTAssertFalse(OutlineSidebarView.rootShowsDisclosure(state: .available, isEmpty: true))
        XCTAssertFalse(OutlineSidebarView.rootShowsDisclosure(state: .unavailable, isEmpty: false))
        XCTAssertFalse(OutlineSidebarView.rootShowsDisclosure(state: .unassigned, isEmpty: true))
        XCTAssertTrue(OutlineSidebarView.rootShowsDisclosure(state: .disconnected, isEmpty: false))
        // A disconnected root with an empty cached snapshot has nothing to expand → no chevron.
        XCTAssertFalse(OutlineSidebarView.rootShowsDisclosure(state: .disconnected, isEmpty: true))
    }

    @MainActor
    func testICloudRootDimmedWhenConnectedButEmpty() {
        XCTAssertTrue(OutlineSidebarView.iCloudRootIsDimmed(state: .available, isEmpty: true))
        XCTAssertFalse(OutlineSidebarView.iCloudRootIsDimmed(state: .available, isEmpty: false))
        // Non-available states are never "dimmed": unavailable is hidden entirely (rootIsVisible),
        // and unassigned/disconnected are not iCloud states. Pin it so the coupling can't regress.
        XCTAssertFalse(OutlineSidebarView.iCloudRootIsDimmed(state: .unavailable, isEmpty: true))
        XCTAssertFalse(OutlineSidebarView.iCloudRootIsDimmed(state: .unassigned, isEmpty: true))
        XCTAssertFalse(OutlineSidebarView.iCloudRootIsDimmed(state: .disconnected, isEmpty: true))
    }

    @MainActor
    func testRootCardFadesOnlyForAnExpandedVisibleTree() {
        XCTAssertTrue(OutlineSidebarView.rootCardIsExpanded(
            state: .available, isCollapsed: false, isDimmed: false
        ))
        XCTAssertTrue(OutlineSidebarView.rootCardIsExpanded(
            state: .disconnected, isCollapsed: false, isDimmed: false
        ))
        XCTAssertFalse(OutlineSidebarView.rootCardIsExpanded(
            state: .available, isCollapsed: true, isDimmed: false
        ))
        XCTAssertFalse(OutlineSidebarView.rootCardIsExpanded(
            state: .available, isCollapsed: false, isDimmed: true
        ))
        XCTAssertFalse(OutlineSidebarView.rootCardIsExpanded(
            state: .unavailable, isCollapsed: false, isDimmed: false
        ))
    }

    @MainActor
    func testICloudRootHiddenEntirelyWhenUnavailableButWorkspaceAlwaysShows() {
        XCTAssertFalse(OutlineSidebarView.rootIsVisible(id: "icloud", state: .unavailable))
        XCTAssertTrue(OutlineSidebarView.rootIsVisible(id: "icloud", state: .available))
        XCTAssertTrue(OutlineSidebarView.rootIsVisible(id: "workspace", state: .unassigned))
        XCTAssertTrue(OutlineSidebarView.rootIsVisible(id: "workspace", state: .unavailable))
    }

    @MainActor
    func testFileRowsGetRealAccessibilityLabels() {
        XCTAssertEqual(OutlineSidebarView.fileRowAccessibilityLabel(name: "Notes.md", isDirectory: false, isHidden: false), "Notes.md")
        XCTAssertEqual(OutlineSidebarView.fileRowAccessibilityLabel(name: "Drafts", isDirectory: true, isHidden: false), "Drafts, folder")
        XCTAssertEqual(OutlineSidebarView.fileRowAccessibilityLabel(name: ".claude", isDirectory: true, isHidden: true), ".claude, hidden folder")
        XCTAssertEqual(OutlineSidebarView.fileRowAccessibilityLabel(name: ".env.md", isDirectory: false, isHidden: true), ".env.md, hidden")
    }

    @MainActor
    func testFilesSectionsGetAMuseStyleSortRowWithoutManualOption() {
        XCTAssertTrue(OutlineSidebarView.filesSortRowShowsForAvailableRootsOnly)
        XCTAssertEqual(OutlineFileSortOrder.allCases.count, 3)
    }

    @MainActor
    func testFilesTreeIndentStepMatchesCompactFolderDisclosureDesign() {
        // Tree folders swap the shared-column folder glyph for their disclosure chevron, so a
        // compact 6pt step is enough to convey nesting without pulling the icon off that column.
        XCTAssertEqual(OutlineSidebarView.filesTreeIndentStep, 6)
    }

    @MainActor
    func testSidebarFileOpenerFallsBackToOpeningWhenNoCurrentWindowIsAvailable() {
        let controller = RecordingDocumentController()
        let url = URL(fileURLWithPath: "/tmp/LineformTests/Fallback.md")

        LineformSidebarFileOpener.open(url, replacing: nil, documentController: controller)

        XCTAssertEqual(controller.openedURLs, [url])
    }

    @MainActor
    func testSidebarFileOpenerDoesNotPromptOrReloadCurrentDocument() throws {
        let controller = RecordingDocumentController()
        let url = URL(fileURLWithPath: "/tmp/LineformTests/Current.md")
        let document = TestDocument()
        document.setValue(url, forKey: "fileURL")
        let windowController = NSWindowController(window: NSWindow())
        document.addWindowController(windowController)
        var replacement: LineformDocument?

        LineformSidebarFileOpener.open(
            url,
            replacing: try XCTUnwrap(windowController.window),
            updateEditorDocument: { loadedDocument in
                replacement = loadedDocument
                return loadedDocument.id
            },
            documentController: controller
        )

        XCTAssertEqual(controller.openedURLs, [])
        XCTAssertNil(replacement)
        XCTAssertEqual(document.canCloseCallCount, 0)
    }

    @MainActor
    func testSidebarFileReplacementLoadsSelectedFileIntoCurrentDocumentSession() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let url = folder.appendingPathComponent("Next.md")
        try "# Next\n\nSame window.".write(to: url, atomically: true, encoding: .utf8)

        let controller = RecordingDocumentController()
        let backingDocument = TestDocument()
        let previousURL = folder.appendingPathComponent("Previous.md")
        backingDocument.setValue(previousURL, forKey: "fileURL")
        backingDocument.updateChangeCount(.changeDone)
        var replacement: LineformDocument?
        let activeDocumentID = UUID()

        try LineformSidebarFileOpener.replaceCurrentDocument(
            with: url,
            backingDocument: backingDocument,
            updateEditorDocument: { loadedDocument in
                replacement = loadedDocument
                return activeDocumentID
            },
            documentController: controller
        )

        XCTAssertEqual(replacement?.text, "# Next\n\nSame window.")
        XCTAssertEqual(replacement?.textFormat, .markdown)
        XCTAssertEqual(backingDocument.fileURL?.standardizedFileURL, url.standardizedFileURL)
        XCTAssertEqual(backingDocument.fileType, LineformDocument.contentType(for: url).identifier)
        XCTAssertFalse(backingDocument.isDocumentEdited)
        XCTAssertEqual(controller.recentDocumentURLs, [url])
        XCTAssertEqual(controller.openedURLs, [])
        XCTAssertNotNil(DocumentSaveStatus.shared.savedAt(for: activeDocumentID))
    }

    @MainActor
    func testSidebarFileReplacementOnlyRetargetsChosenWindowWhenMultipleDocumentsAreOpen() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let firstOriginalURL = folder.appendingPathComponent("First.md")
        let firstReplacementURL = folder.appendingPathComponent("First Replacement.md")
        let secondURL = folder.appendingPathComponent("Second.md")
        try "# First".write(to: firstOriginalURL, atomically: true, encoding: .utf8)
        try "# First Replacement".write(to: firstReplacementURL, atomically: true, encoding: .utf8)
        try "# Second".write(to: secondURL, atomically: true, encoding: .utf8)

        let controller = RecordingDocumentController()
        let firstDocument = TestDocument()
        let secondDocument = TestDocument()
        firstDocument.setValue(firstOriginalURL, forKey: "fileURL")
        secondDocument.setValue(secondURL, forKey: "fileURL")
        secondDocument.updateChangeCount(.changeDone)

        let firstWindowController = NSWindowController(window: NSWindow())
        let secondWindowController = NSWindowController(window: NSWindow())
        firstDocument.addWindowController(firstWindowController)
        secondDocument.addWindowController(secondWindowController)
        var firstReplacement: LineformDocument?
        let firstDocumentID = UUID()
        let secondReplacement: LineformDocument? = nil

        try LineformSidebarFileOpener.replaceCurrentDocument(
            with: firstReplacementURL,
            backingDocument: firstDocument,
            window: try XCTUnwrap(firstWindowController.window),
            updateEditorDocument: { loadedDocument in
                firstReplacement = loadedDocument
                return firstDocumentID
            },
            documentController: controller
        )

        XCTAssertEqual(firstReplacement?.text, "# First Replacement")
        XCTAssertNil(secondReplacement)
        XCTAssertEqual(firstDocument.fileURL?.standardizedFileURL, firstReplacementURL.standardizedFileURL)
        XCTAssertFalse(firstDocument.isDocumentEdited)
        XCTAssertEqual(firstWindowController.window?.representedURL?.standardizedFileURL, firstReplacementURL.standardizedFileURL)
        XCTAssertEqual(secondDocument.fileURL?.standardizedFileURL, secondURL.standardizedFileURL)
        XCTAssertTrue(secondDocument.isDocumentEdited)
        XCTAssertEqual(secondWindowController.window?.representedURL?.standardizedFileURL, secondURL.standardizedFileURL)
        XCTAssertEqual(controller.recentDocumentURLs, [firstReplacementURL])
        XCTAssertEqual(controller.openedURLs, [])
    }

    @MainActor
    func testFilesTabReportsLineformICloudUnavailableWhenContainerCannotResolve() {
        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            TestDefaults.destroy(defaults, suiteName: suiteName)
        }

        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in nil }
        )
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.title, "Lineform")
        XCTAssertEqual(store.iCloudRoot.state, .unavailable)
        XCTAssertEqual(store.iCloudRoot.items, [])
    }

    @MainActor
    func testICloudScanFlagFlipsOnFirstRefreshOnly() {
        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            TestDefaults.destroy(defaults, suiteName: suiteName)
        }

        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in nil }
        )
        // Init scans the workspace and loads snapshots but must NOT count as an
        // iCloud scan (the deferred-scan invariant).
        XCTAssertFalse(store.hasPerformedICloudScan)

        store.refreshICloud()
        XCTAssertTrue(store.hasPerformedICloudScan)
    }

    @MainActor
    func testFilesTabListsLineformICloudContainerWhenAccessible() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        try "# Draft".write(to: folder.appendingPathComponent("Draft.md"), atomically: true, encoding: .utf8)
        try "not shown".write(to: folder.appendingPathComponent("Image.png"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            TestDefaults.destroy(defaults, suiteName: suiteName)
        }

        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder }
        )
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.title, "Lineform")
        XCTAssertEqual(store.iCloudRoot.state, .available)
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["Draft.md"])
    }

    @MainActor
    func testFilesTabOmitsFoldersWithoutSupportedDocuments() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let emptyFolder = folder.appendingPathComponent("Empty", isDirectory: true)
        let imagesFolder = folder.appendingPathComponent("images", isDirectory: true)
        let draftsFolder = folder.appendingPathComponent("Drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: draftsFolder, withIntermediateDirectories: true)
        try Data().write(to: imagesFolder.appendingPathComponent("cover.png"))
        try "# Draft".write(
            to: draftsFolder.appendingPathComponent("chapter.md"), atomically: true, encoding: .utf8
        )

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["Drafts"])
        XCTAssertEqual(store.iCloudRoot.items.first?.children.map(\.name), ["chapter.md"])
    }

    @MainActor
    func testFilesTabListsMoreThanEightyDocuments() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        for index in 0..<120 {
            try "# Note".write(
                to: folder.appendingPathComponent("Note \(index).md"), atomically: true, encoding: .utf8
            )
        }

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.items.count, 120)
    }

    @MainActor
    func testFilesTabScansFiveThousandDocumentsWithoutTruncation() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        for index in 0..<5_000 {
            FileManager.default.createFile(
                atPath: folder.appendingPathComponent("Note \(index).md").path,
                contents: Data(),
                attributes: nil
            )
        }

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.items.count, 5_000)
    }

    @MainActor
    func testFilesTabCreatesLineformICloudDocumentsFolderWhenContainerIsMaterialized() {
        let missingFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: missingFolder)
        }
        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer {
            TestDefaults.destroy(defaults, suiteName: suiteName)
        }

        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in missingFolder }
        )
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.state, .available)
        XCTAssertEqual(store.iCloudRoot.items, [])
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: missingFolder.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    @MainActor
    func testOutlineDrawerUsesFlatSidebarBackground() {
        XCTAssertFalse(OutlineSidebarView.usesSubtleGradientBackground)
        XCTAssertLessThan(OutlineSidebarView.backgroundOpacity, 1)
        XCTAssertGreaterThan(OutlineSidebarView.backgroundOpacity, 0.9)
    }

    @MainActor
    func testOutlineDrawerAdaptsChromeToEditorTheme() {
        XCTAssertFalse(OutlineSidebarView.usesThemeIndependentLightChrome)
        XCTAssertGreaterThan(OutlineSidebarView.lightBackgroundWhiteComponent, 0.95)
        XCTAssertLessThan(
            OutlineSidebarView.darkBackgroundNSColor.usingColorSpace(.sRGB)!.redComponent, 0.25
        )
        XCTAssertLessThan(OutlineSidebarView.primaryTextWhiteComponent, 0.25)
        XCTAssertGreaterThan(OutlineSidebarView.secondaryTextWhiteComponent, OutlineSidebarView.primaryTextWhiteComponent)
        XCTAssertLessThan(OutlineSidebarView.secondaryTextWhiteComponent, 0.55)
        XCTAssertGreaterThan(OutlineSidebarView.darkPrimaryTextWhiteComponent, 0.85)
        XCTAssertGreaterThan(OutlineSidebarView.darkSecondaryTextWhiteComponent, 0.60)
        XCTAssertLessThan(OutlineSidebarView.darkSecondaryTextWhiteComponent, OutlineSidebarView.darkPrimaryTextWhiteComponent)
    }

    @MainActor
    func testOutlineRowsExposeVisibleHoverFeedback() {
        XCTAssertTrue(OutlineSidebarView.rowsShowHoverFeedback)
        XCTAssertGreaterThan(OutlineSidebarView.rowHoverFillOpacity, 0)
        XCTAssertLessThan(OutlineSidebarView.rowHoverFillOpacity, 0.2)
    }

    @MainActor
    func testQuickOpenSelectionTintStaysSofterThanASolidFill() {
        // This constant no longer drives the Files tree (that takes the system grey) — it is the
        // ⌘K palette's accent tint. Still a translucent tint, never a solid fill, and clearly
        // stronger than the hover feedback so the selected row reads as selected.
        XCTAssertGreaterThan(OutlineSidebarView.rowSelectionFillOpacity, OutlineSidebarView.rowHoverFillOpacity)
        XCTAssertLessThan(OutlineSidebarView.rowSelectionFillOpacity, 0.4)
    }

    @MainActor
    func testSelectedFileRowFillIsThemeThreadedNotAmbient() {
        // The light-chrome fill derives from `unemphasizedSelectedContentBackgroundColor`, a
        // DYNAMIC color: read outside an explicit appearance it follows the system light/dark, so
        // a light-chrome sidebar under a dark system would paint the dark-mode grey. Resolving per
        // `usesDarkChrome` is what keeps the sidebar's own theme authoritative — the same rule
        // every other ink here obeys.
        let dark = OutlineSidebarView.rowSelectionFillNSColor(usesDarkChrome: true)
        let light = OutlineSidebarView.rowSelectionFillNSColor(usesDarkChrome: false)
        XCTAssertNotEqual(dark, light)
        // The dark chrome's selection must be the DARKER of the two, whatever the system is doing.
        XCTAssertLessThan(
            dark.usingColorSpace(.sRGB)!.brightnessComponent,
            light.usingColorSpace(.sRGB)!.brightnessComponent
        )
    }

    @MainActor
    func testDarkChromeSelectionRecessesBelowBothTheNavAndItsHover() {
        // On dark chrome the selection is a WELL, not a highlight: AppKit's grey is lighter than
        // this nav, so a selected row glowed. It must sit below the nav itself, and below the
        // hover fill — otherwise hovering a neighbour reads as the stronger state.
        let fill = OutlineSidebarView.rowSelectionFillNSColor(usesDarkChrome: true)
            .usingColorSpace(.sRGB)!
        let page = OutlineSidebarView.darkBackgroundNSColor.usingColorSpace(.sRGB)!.redComponent
        XCTAssertLessThan(fill.redComponent, page)
        let hover = OutlineSidebarView.darkPrimaryTextWhiteComponent * OutlineSidebarView.filesRowHoverFillOpacity
            + page * (1 - OutlineSidebarView.filesRowHoverFillOpacity)
        XCTAssertLessThan(fill.redComponent, hover)
    }

    func testCommandClickOpensInANewTabButControlAndOptionDoNot() {
        // Command-click is the browser/Finder convention for "open elsewhere". Control-click IS
        // the context menu — if it also counted, a right-click would open a tab BEHIND the menu
        // it just posted — and Option is the system's drag-copy modifier.
        XCTAssertTrue(OutlineSidebarView.opensInNewTab(modifiers: .command))
        XCTAssertTrue(OutlineSidebarView.opensInNewTab(modifiers: [.command, .shift]))
        XCTAssertFalse(OutlineSidebarView.opensInNewTab(modifiers: []))
        XCTAssertFalse(OutlineSidebarView.opensInNewTab(modifiers: [.command, .control]))
        XCTAssertFalse(OutlineSidebarView.opensInNewTab(modifiers: [.command, .option]))
        XCTAssertFalse(OutlineSidebarView.opensInNewTab(modifiers: .control))
    }

    @MainActor
    func testDarkSidebarChromeSitsBelowTheQuietPage() {
        // The nav is a recessed edge beside the reader page, not a second sheet of it.
        // Compare in sRGB, in BOTH operands: `Theme.quiet` is `calibratedWhite: 0.19` and that
        // space is not sRGB — the page actually renders ≈#3F3F3F (0.249), so a comparison
        // against the raw 0.19 grades the nav against a colour that never reaches the screen.
        let nav = OutlineSidebarView.darkBackgroundNSColor.usingColorSpace(.sRGB)!.redComponent
        let quiet = Theme.quiet.backgroundColor.usingColorSpace(.sRGB)!.redComponent
        XCTAssertLessThan(nav, quiet)
    }

    @MainActor
    func testLightChromeSelectionFillIsLiftedButStillOutweighsHover() {
        // The light-chrome fill is deliberately lighter than AppKit's raw grey (that swatch reads
        // heavy on this sidebar's near-white page), but it must stay DARKER than the hover fill —
        // otherwise a merely-hovered row draws stronger than the selected one.
        let fill = OutlineSidebarView.rowSelectionFillNSColor(usesDarkChrome: false)
            .usingColorSpace(.sRGB)!
        var rawGrey = NSColor.unemphasizedSelectedContentBackgroundColor
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            rawGrey = NSColor.unemphasizedSelectedContentBackgroundColor.usingColorSpace(.sRGB)!
        }
        XCTAssertGreaterThan(fill.redComponent, rawGrey.redComponent)

        // Hover is the primary ink at `filesRowHoverFillOpacity` over the sidebar page.
        let page = OutlineSidebarView.lightBackgroundWhiteComponent
        let hover = OutlineSidebarView.primaryTextWhiteComponent * OutlineSidebarView.filesRowHoverFillOpacity
            + page * (1 - OutlineSidebarView.filesRowHoverFillOpacity)
        XCTAssertLessThan(fill.redComponent, hover)
        // Hover must stay visible in its own right — fainter than the selection, not absent.
        XCTAssertGreaterThan(OutlineSidebarView.filesRowHoverFillOpacity, 0.02)
        XCTAssertLessThan(
            OutlineSidebarView.filesRowHoverFillOpacity,
            OutlineSidebarView.rowHoverFillOpacity
        )
    }

    @MainActor
    func testSelectedFileRowLabelIsBlueAndThemeThreadedNotAmbient() {
        // The selected row is Finder's source-list pairing: system blue over the unemphasized
        // grey. `systemBlue` is dynamic, so — like the fill — it must be resolved against the
        // sidebar's own chrome appearance, not the ambient system one.
        let dark = OutlineSidebarView.rowSelectionLabelNSColor(usesDarkChrome: true)
        let light = OutlineSidebarView.rowSelectionLabelNSColor(usesDarkChrome: false)
        XCTAssertNotEqual(dark, light)
        // The dark chrome's blue must be the LIGHTER of the two, whatever the system is doing.
        // Compared by luminance, not `brightnessComponent` — that is HSB value, which is 1.0 for
        // both system blues and so silently passes any pairing.
        XCTAssertGreaterThan(
            Theme.contrastRatio(dark, .black),
            Theme.contrastRatio(light, .black)
        )
        // Blue, not the accent setting: a pink or graphite accent must not reach this row.
        for ink in [dark, light] {
            let srgb = ink.usingColorSpace(.sRGB)!
            XCTAssertGreaterThan(srgb.blueComponent, srgb.greenComponent)
            XCTAssertGreaterThan(srgb.greenComponent, srgb.redComponent)
        }
    }

    @MainActor
    func testSelectedFileRowContrastIsBelowAAByDesignAndFillCarriesSelection() {
        // Documented, deliberate exception: Finder's blue-on-grey selection is ~2.9:1 light and
        // ~2.8:1 dark. It is acceptable ONLY because the grey fill carries the selection state on
        // its own, so nothing depends on reading the blue. This test exists so the number is
        // recorded rather than rediscovered — if it starts passing 4.5 the pairing changed.
        // The general AA rule still holds for document ink (`Theme.readableInk`).
        for usesDarkChrome in [true, false] {
            let fill = OutlineSidebarView.rowSelectionFillNSColor(usesDarkChrome: usesDarkChrome)
            let ink = OutlineSidebarView.rowSelectionLabelNSColor(usesDarkChrome: usesDarkChrome)
            let ratio = Theme.contrastRatio(ink, fill)
            XCTAssertGreaterThan(
                ratio, 2.5,
                "Selected file label is \(ratio):1 on its fill (usesDarkChrome: \(usesDarkChrome))"
            )
        }
    }

    func testWorkspacePathAbbreviationOnlyMatchesHomeOnAComponentBoundary() {
        // A bare `hasPrefix` turns /Users/carlostarrats/x under a home of /Users/carlos into
        // "~tarrats/x" — a path that never existed, in the one line whose job is to name the
        // real folder unambiguously.
        XCTAssertEqual(
            OutlineSidebarView.abbreviatedWorkspacePath("/Users/carlostarrats/Desktop/a", homeDirectory: "/Users/carlos"),
            "/Users/carlostarrats/Desktop/a"
        )
        XCTAssertEqual(
            OutlineSidebarView.abbreviatedWorkspacePath("/Users/carlos/Desktop/a", homeDirectory: "/Users/carlos"),
            "~/Desktop/a"
        )
        XCTAssertEqual(
            OutlineSidebarView.abbreviatedWorkspacePath("/Users/carlos", homeDirectory: "/Users/carlos"),
            "~"
        )
        XCTAssertEqual(
            OutlineSidebarView.abbreviatedWorkspacePath("/Volumes/Drafts", homeDirectory: "/Users/carlos"),
            "/Volumes/Drafts"
        )
    }

    func testWorkspacePathAbbreviationClipsFromTheLeftSoTheTailSurvives() {
        // The tail is the whole point: `Test Folder` vs `Test Folder/Test Folder` differ only at
        // the end, so a right-side truncation would hide exactly the distinguishing part.
        let path = "/Users/carlos/" + String(repeating: "deep/", count: 20) + "Test Folder/Test Folder"
        let shown = OutlineSidebarView.abbreviatedWorkspacePath(path, homeDirectory: "/Users/carlos", limit: 30)
        XCTAssertTrue(shown.hasSuffix("Test Folder/Test Folder"), shown)
        XCTAssertTrue(shown.hasPrefix("…"), shown)
        XCTAssertEqual(shown.count, 31)
    }

    @MainActor
    func testFileRowIsSelectedOnlyForTheCurrentlyShownFile() {
        let current = URL(fileURLWithPath: "/Users/writer/Documents/notes/today.md")

        // The shown file matches; a different file does not.
        XCTAssertTrue(OutlineSidebarView.fileRowIsSelected(itemURL: current, isDirectory: false, currentFileURL: current))
        XCTAssertFalse(OutlineSidebarView.fileRowIsSelected(
            itemURL: URL(fileURLWithPath: "/Users/writer/Documents/notes/other.md"),
            isDirectory: false,
            currentFileURL: current
        ))
    }

    @MainActor
    func testFileRowIsSelectedNeverMatchesFoldersOrUntitledDocuments() {
        let current = URL(fileURLWithPath: "/Users/writer/Documents/notes/today.md")

        // A folder whose URL equals the current file's is still never selectable.
        XCTAssertFalse(OutlineSidebarView.fileRowIsSelected(itemURL: current, isDirectory: true, currentFileURL: current))
        // An untitled document (no on-disk URL) selects nothing.
        XCTAssertFalse(OutlineSidebarView.fileRowIsSelected(itemURL: current, isDirectory: false, currentFileURL: nil))
    }

    @MainActor
    func testFileRowIsSelectedStandardizesRelativePathComponents() {
        // The match survives non-canonical `.`/`..` components — the same standardization the
        // sidebar file opener uses (OutlineSidebarView line ~1356) so a file opened from the
        // sidebar reliably matches its own row.
        XCTAssertTrue(OutlineSidebarView.fileRowIsSelected(
            itemURL: URL(fileURLWithPath: "/Users/writer/Documents/notes/today.md"),
            isDirectory: false,
            currentFileURL: URL(fileURLWithPath: "/Users/writer/Documents/drafts/../notes/today.md")
        ))
    }

    @MainActor
    func testHeadingLevelsUseDistinctSidebarIcons() {
        XCTAssertEqual(OutlineSidebarView.iconName(forHeadingLevel: 1), "textformat.size")
        XCTAssertEqual(OutlineSidebarView.iconName(forHeadingLevel: 2), "list.bullet.indent")
        XCTAssertEqual(OutlineSidebarView.iconName(forHeadingLevel: 3), "text.alignleft")
        XCTAssertEqual(OutlineSidebarView.iconName(forHeadingLevel: 6), "text.alignleft")
    }

    @MainActor
    func testEnsureDownloadedRequestsEveryICloudFileRecursivelyButNotFolders() {
        let downloader = RecordingUbiquitousDownloader()
        let items = [
            OutlineFileTreeItem(
                url: URL(fileURLWithPath: "/c/Documents/a.md"),
                name: "a.md",
                isDirectory: false,
                children: []
            ),
            OutlineFileTreeItem(
                url: URL(fileURLWithPath: "/c/Documents/Sub"),
                name: "Sub",
                isDirectory: true,
                children: [
                    OutlineFileTreeItem(
                        url: URL(fileURLWithPath: "/c/Documents/Sub/b.md"),
                        name: "b.md",
                        isDirectory: false,
                        children: []
                    ),
                    OutlineFileTreeItem(
                        url: URL(fileURLWithPath: "/c/Documents/Sub/c.txt"),
                        name: "c.txt",
                        isDirectory: false,
                        children: []
                    ),
                ]
            ),
        ]

        let requested = OutlineFileBrowserStore.ensureDownloaded(items, using: downloader)

        // Every file (including nested) is asked to download; folders are not.
        XCTAssertEqual(Set(downloader.requestedURLs.map(\.lastPathComponent)), ["a.md", "b.md", "c.txt"])
        XCTAssertEqual(Set(requested.map(\.lastPathComponent)), ["a.md", "b.md", "c.txt"])
    }

    @MainActor
    func testEnsureDownloadedSkipsItemsThatCannotBeMaterialized() {
        let downloader = ThrowingUbiquitousDownloader()
        let items = [
            OutlineFileTreeItem(
                url: URL(fileURLWithPath: "/c/Documents/a.md"),
                name: "a.md",
                isDirectory: false,
                children: []
            ),
        ]

        let requested = OutlineFileBrowserStore.ensureDownloaded(items, using: downloader)

        // A throwing (non-ubiquitous/transient) item must be skipped, not crash.
        XCTAssertTrue(requested.isEmpty)
    }

    @MainActor
    func testFilesTabKeepsLineformICloudFilesDownloaded() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try "# Draft".write(to: folder.appendingPathComponent("Draft.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let downloader = RecordingUbiquitousDownloader()
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            iCloudDownloader: downloader
        )
        store.refreshICloud()

        // Listing the iCloud container must proactively keep its files downloaded.
        XCTAssertEqual(downloader.requestedURLs.map(\.lastPathComponent), ["Draft.md"])
    }

    // MARK: - Hidden folders
    // The user-facing "Show Hidden Folders" control now lives in the View menu; its title
    // and shortcut are asserted in AppCommandNotificationTests. The store behavior below is
    // unchanged.

    func testLegacyTreeItemSnapshotDecodesWithHiddenFalse() throws {
        let legacyJSON = """
        [{"url":"file:///tmp/Draft.md","name":"Draft.md","isDirectory":false,"children":[]}]
        """.data(using: .utf8)!
        let items = try JSONDecoder().decode([OutlineFileTreeItem].self, from: legacyJSON)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.name, "Draft.md")
        XCTAssertEqual(items.first?.isHidden, false)
    }

    func testTreeItemRoundTripsHiddenFlag() throws {
        let item = OutlineFileTreeItem(url: URL(fileURLWithPath: "/tmp/.claude"), name: ".claude", isDirectory: true, children: [], isHidden: true)
        let data = try JSONEncoder().encode([item])
        let decoded = try JSONDecoder().decode([OutlineFileTreeItem].self, from: data)
        XCTAssertEqual(decoded.first?.isHidden, true)
    }

    @MainActor
    func testHiddenFoldersExcludedByDefault() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try "# Draft".write(to: folder.appendingPathComponent("Draft.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try "# Notes".write(to: folder.appendingPathComponent(".claude/notes.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try "# Readme".write(to: folder.appendingPathComponent("node_modules/readme.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.refreshICloud()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["Draft.md"])
    }

    @MainActor
    func testShowHiddenFoldersRevealsDotFoldersButNotBlocklist() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try "# Draft".write(to: folder.appendingPathComponent("Draft.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try "# Notes".write(to: folder.appendingPathComponent(".claude/notes.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try "# Readme".write(to: folder.appendingPathComponent("node_modules/readme.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try "# Git".write(to: folder.appendingPathComponent(".git/config.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.showsHiddenFolders = true
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.items.map(\.name), [".claude", "Draft.md"])
        let claude = try XCTUnwrap(store.iCloudRoot.items.first { $0.name == ".claude" })
        XCTAssertTrue(claude.isHidden)
        XCTAssertEqual(claude.children.map(\.name), ["notes.md"])
        XCTAssertEqual(claude.children.first?.isHidden, true)
        let draft = try XCTUnwrap(store.iCloudRoot.items.first { $0.name == "Draft.md" })
        XCTAssertFalse(draft.isHidden)
    }

    @MainActor
    func testTogglingHiddenFoldersOffFiltersInMemory() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try "# Draft".write(to: folder.appendingPathComponent("Draft.md"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try "# Notes".write(to: folder.appendingPathComponent(".claude/notes.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in folder })
        store.showsHiddenFolders = true
        store.refreshICloud()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), [".claude", "Draft.md"])

        // Toggling OFF filters the already-scanned tree; hidden rows disappear even though
        // no fresh scan ran (the fast path republishes the cached superset, filtered).
        store.showsHiddenFolders = false
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["Draft.md"])
    }

    @MainActor
    func testShowHiddenFoldersPreferencePersists() throws {
        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let first = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in nil })
        first.showsHiddenFolders = true

        let second = OutlineFileBrowserStore(defaults: defaults, iCloudDocumentsURLProvider: { _ in nil })
        XCTAssertTrue(second.showsHiddenFolders)
    }

}

private final class RecordingUbiquitousDownloader: UbiquitousItemDownloader {
    private(set) var requestedURLs: [URL] = []

    func startDownloadingUbiquitousItem(at url: URL) throws {
        requestedURLs.append(url)
    }
}

private struct ThrowingDownloadError: Error {}

private final class ThrowingUbiquitousDownloader: UbiquitousItemDownloader {
    func startDownloadingUbiquitousItem(at url: URL) throws {
        throw ThrowingDownloadError()
    }
}

@MainActor
private final class RecordingDocumentController: LineformDocumentOpening {
    private(set) var openedURLs: [URL] = []
    private(set) var recentDocumentURLs: [URL] = []

    func openDocument(
        withContentsOf url: URL,
        display displayDocument: Bool,
        completionHandler: @escaping (NSDocument?, Bool, Error?) -> Void
    ) {
        openedURLs.append(url)
        completionHandler(nil, false, nil)
    }

    func noteNewRecentDocumentURL(_ url: URL) {
        recentDocumentURLs.append(url)
    }
}

@MainActor
private final class TestDocument: NSDocument {
    private(set) var canCloseCallCount = 0

    override func canClose(
        withDelegate delegate: Any,
        shouldClose shouldCloseSelector: Selector?,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        canCloseCallCount += 1
    }
}

// MARK: - Workspace security scope lifecycle

/// Records scope begin/end calls so tests can assert the workspace grant is HELD while the
/// workspace is set — the regression behind "you don't have permission to view it" on every
/// file open after a relaunch (the scope used to be flashed on only around the directory scan).
private final class ScopeAccessorSpy: SecurityScopedResourceAccessing {
    private(set) var beganURLs: [URL] = []
    private(set) var endedURLs: [URL] = []

    func beginAccess(to url: URL) -> Bool {
        beganURLs.append(url)
        return true
    }

    func endAccess(to url: URL) {
        endedURLs.append(url)
    }
}

extension OutlineSidebarViewTests {
    private func makeWorkspaceBookmarkDefaults(
        suiteName: String,
        workspaceDirectory: URL
    ) throws -> UserDefaults {
        let bookmark = try workspaceDirectory.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let defaults = UserDefaults(suiteName: suiteName)!
        TestDefaults.destroy(defaults, suiteName: suiteName)
        defaults.set(bookmark, forKey: OutlineFileBrowserStore.workspaceBookmarkDefaultsKey)
        return defaults
    }

    @MainActor
    func testWorkspaceBookmarkScopeIsHeldAfterInitNotStoppedAfterScan() throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformScopeHeldTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let suiteName = "LineformScopeHeldTest-\(UUID().uuidString)"
        let defaults = try makeWorkspaceBookmarkDefaults(suiteName: suiteName, workspaceDirectory: workspace)
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let spy = ScopeAccessorSpy()
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            iCloudDocumentsURLProvider: { _ in nil },
            scopeAccessor: spy
        )

        // The resolved workspace's scope must be begun exactly once and still be active
        // after init (which includes the initial directory scan). If it has been ended,
        // opening any file from the sidebar fails with a permission error.
        XCTAssertEqual(spy.beganURLs.map(\.standardizedFileURL), [workspace.standardizedFileURL])
        XCTAssertTrue(spy.endedURLs.isEmpty, "workspace scope must be held, not stopped after the scan")

        // Subsequent re-scans must not re-begin or end the held scope.
        store.refreshWorkspace()
        XCTAssertEqual(spy.beganURLs.count, 1)
        XCTAssertTrue(spy.endedURLs.isEmpty)
    }

    @MainActor
    func testWorkspaceScopeIsReleasedOnDeinit() throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformScopeDeinitTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let suiteName = "LineformScopeDeinitTest-\(UUID().uuidString)"
        let defaults = try makeWorkspaceBookmarkDefaults(suiteName: suiteName, workspaceDirectory: workspace)
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let spy = ScopeAccessorSpy()
        var store: OutlineFileBrowserStore? = OutlineFileBrowserStore(
            defaults: defaults,
            iCloudDocumentsURLProvider: { _ in nil },
            scopeAccessor: spy
        )
        XCTAssertEqual(spy.beganURLs.count, 1)

        _ = store
        store = nil

        XCTAssertEqual(
            spy.endedURLs.map(\.standardizedFileURL),
            spy.beganURLs.map(\.standardizedFileURL),
            "every begun scope must be balanced by an end when the store goes away"
        )
    }
}

extension OutlineSidebarViewTests {
    @MainActor
    func testScanCapturesDatesAndAppliesPerRootSortOrder() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        try "# Old".write(to: folder.appendingPathComponent("Old.md"), atomically: true, encoding: .utf8)
        try "# New".write(to: folder.appendingPathComponent("New.md"), atomically: true, encoding: .utf8)
        // Push Old.md's dates well into the past so the order is deterministic.
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -3_600), .creationDate: Date(timeIntervalSinceNow: -3_600)],
            ofItemAtPath: folder.appendingPathComponent("Old.md").path
        )

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(defaults: defaults, fileManager: .default, iCloudDocumentsURLProvider: { _ in folder })
        store.refreshICloud()

        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["New.md", "Old.md"])
        XCTAssertNotNil(store.iCloudRoot.items.first?.modifiedAt)

        store.iCloudSortOrder = .dateModified
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["New.md", "Old.md"])
        XCTAssertEqual(defaults.string(forKey: OutlineFileBrowserStore.iCloudSortOrderDefaultsKey), OutlineFileSortOrder.dateModified.rawValue)
    }

    @MainActor
    func testSortPreferenceIsPersistedPerRootAndAppliedToLoadedSnapshots() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# B".write(to: folder.appendingPathComponent("B.md"), atomically: true, encoding: .utf8)
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -3_600)],
            ofItemAtPath: folder.appendingPathComponent("A.md").path
        )

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let first = OutlineFileBrowserStore(defaults: defaults, fileManager: .default, iCloudDocumentsURLProvider: { _ in folder })
        first.refreshICloud()
        first.iCloudSortOrder = .dateModified
        XCTAssertEqual(first.iCloudRoot.items.map(\.name), ["B.md", "A.md"])

        // A second store on the same defaults must come up with the persisted order,
        // and apply it to the cached snapshot at init.
        let second = OutlineFileBrowserStore(defaults: defaults, fileManager: .default, iCloudDocumentsURLProvider: { _ in folder })
        XCTAssertEqual(second.iCloudSortOrder, .dateModified)
        second.refreshICloud()
        XCTAssertEqual(second.iCloudRoot.items.map(\.name), ["B.md", "A.md"])
    }
}

private final class FakeDirectoryMonitor: DirectoryChangeMonitoring {
    let url: URL
    let onChange: () -> Void
    private(set) var stopped = false

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    func stop() { stopped = true }
}

extension OutlineSidebarViewTests {
    @MainActor
    func testWatcherRescansRootsWhenDirectoryEventsFireAndStopsOnEnd() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        var monitors: [FakeDirectoryMonitor] = []
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            directoryMonitorFactory: { url, onChange in
                let monitor = FakeDirectoryMonitor(url: url, onChange: onChange)
                monitors.append(monitor)
                return monitor
            },
            // Interval 0 → the monitor rescan runs synchronously (the debounce fast-path),
            // so this test asserts the rescan behavior inline as before the debounce landed.
            directoryRescanDebounce: 0
        )
        store.refreshICloud()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["A.md"])
        XCTAssertTrue(monitors.isEmpty, "watching must not start before beginWatchingForExternalChanges()")

        store.beginWatchingForExternalChanges()
        XCTAssertEqual(monitors.map(\.url), [folder])

        // A file appears externally; the event callback must re-scan and publish it.
        try "# B".write(to: folder.appendingPathComponent("B.md"), atomically: true, encoding: .utf8)
        monitors[0].onChange()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["A.md", "B.md"])

        // Re-begin is idempotent (no duplicate monitors for the same root).
        store.beginWatchingForExternalChanges()
        XCTAssertEqual(monitors.count, 1)

        store.endWatchingForExternalChanges()
        XCTAssertTrue(monitors[0].stopped)

        // After ending, a new begin creates a fresh monitor.
        store.beginWatchingForExternalChanges()
        XCTAssertEqual(monitors.count, 2)
    }

    @MainActor
    func testWatcherCoversWorkspaceRootViaHeldBookmark() throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }
        try "# W".write(to: workspace.appendingPathComponent("W.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = try makeWorkspaceBookmarkDefaults(suiteName: suiteName, workspaceDirectory: workspace)
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        var monitors: [FakeDirectoryMonitor] = []
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            iCloudDocumentsURLProvider: { _ in nil },
            directoryMonitorFactory: { url, onChange in
                let monitor = FakeDirectoryMonitor(url: url, onChange: onChange)
                monitors.append(monitor)
                return monitor
            },
            directoryRescanDebounce: 0
        )
        store.beginWatchingForExternalChanges()
        XCTAssertEqual(monitors.map(\.url.standardizedFileURL), [workspace.standardizedFileURL])

        try "# X".write(to: workspace.appendingPathComponent("X.md"), atomically: true, encoding: .utf8)
        monitors[0].onChange()
        XCTAssertEqual(store.workspaceRoot.items.map(\.name), ["W.md", "X.md"])
    }

    /// Poll until `condition` holds (or fail at `timeout`). A one-shot assert at a fixed
    /// deadline flakes on loaded machines; this mirrors DocumentReloadControllerTests.
    @MainActor
    private func waitUntil(
        timeout: TimeInterval = 2,
        _ description: String,
        _ condition: @escaping @MainActor () -> Bool
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        let expectation = expectation(description: description)
        func poll() {
            if condition() {
                expectation.fulfill()
            } else if Date() < deadline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() }
            }
        }
        poll()
        wait(for: [expectation], timeout: timeout + 0.5)
    }

    @MainActor
    func testWatcherDebouncesMonitorDrivenRescans() throws {
        // A monitor event (e.g. autosave-while-typing churn) must NOT run the recursive
        // directory walk synchronously on the main thread — that inline walk every ~0.5s
        // was the large-workspace typing hitch (Task 5). With a non-zero debounce the
        // rescan defers to a trailing timer and the single walk runs after the burst.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        var monitors: [FakeDirectoryMonitor] = []
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            directoryMonitorFactory: { url, onChange in
                let monitor = FakeDirectoryMonitor(url: url, onChange: onChange)
                monitors.append(monitor)
                return monitor
            },
            directoryRescanDebounce: 0.1
        )
        store.refreshICloud()
        store.beginWatchingForExternalChanges()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["A.md"])

        try "# B".write(to: folder.appendingPathComponent("B.md"), atomically: true, encoding: .utf8)
        monitors[0].onChange()
        // Deferral: the published tree still shows the pre-event state right after onChange.
        XCTAssertEqual(
            store.iCloudRoot.items.map(\.name), ["A.md"],
            "a debounced monitor event must not rescan synchronously"
        )

        // Eventual correctness: after the interval the single trailing rescan publishes B.
        waitUntil("debounced rescan publishes the new file") {
            store.iCloudRoot.items.map(\.name) == ["A.md", "B.md"]
        }
    }

    @MainActor
    func testEndWatchingCancelsPendingDebouncedRescan() throws {
        // Ending watching (Files tab hidden) must cancel a pending debounced rescan: the
        // tree is a view convenience and a late walk after the tab is gone is wasted work.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        var monitors: [FakeDirectoryMonitor] = []
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            directoryMonitorFactory: { url, onChange in
                let monitor = FakeDirectoryMonitor(url: url, onChange: onChange)
                monitors.append(monitor)
                return monitor
            },
            directoryRescanDebounce: 0.1
        )
        store.refreshICloud()
        store.beginWatchingForExternalChanges()

        try "# B".write(to: folder.appendingPathComponent("B.md"), atomically: true, encoding: .utf8)
        monitors[0].onChange()                    // schedules a debounced rescan
        store.endWatchingForExternalChanges()     // must cancel it

        // Pump the runloop well past the interval; the cancelled rescan must never fire.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(
            store.iCloudRoot.items.map(\.name), ["A.md"],
            "a pending debounced rescan must be cancelled when watching ends"
        )
    }

    // MARK: - Off-main scan (Task 5 escalation: the recursive walk must not block the main thread)

    @MainActor
    func testBackgroundScanDefersTheWalkOffTheMainThreadThenPublishes() throws {
        // With background scanning, the recursive walk is dispatched off the main thread, so the
        // published root does NOT update synchronously on the calling (main) thread — it fills in
        // after the scan settles. This is what keeps the ~35ms+ walk from blocking typing.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            directoryRescanDebounce: 0,
            runsScanInBackground: true
        )

        store.refreshICloud()
        XCTAssertTrue(
            store.iCloudRoot.items.isEmpty,
            "the directory walk must run off the main thread, not block the caller synchronously"
        )
        waitUntil("background scan publishes the tree") {
            store.iCloudRoot.items.map(\.name) == ["A.md"]
        }
    }

    @MainActor
    func testStaleScanApplyIsDroppedByGenerationGuard() throws {
        // A background scan whose apply lands after a newer refresh started (older generation)
        // must be discarded — otherwise a stale tree could clobber a fresher one.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "# A".write(to: folder.appendingPathComponent("A.md"), atomically: true, encoding: .utf8)

        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }

        // Synchronous default: refreshICloud() applies inline and advances the generation.
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in folder },
            directoryRescanDebounce: 0
        )
        store.refreshICloud()
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["A.md"])

        // A stale apply (an older generation than the current one) must be a no-op.
        let staleItem = OutlineFileTreeItem(
            url: folder.appendingPathComponent("STALE.md"), name: "STALE.md",
            isDirectory: false, children: [], isHidden: false, createdAt: nil, modifiedAt: nil
        )
        store.applyICloudScan([staleItem], generation: store.iCloudScanGeneration - 1)
        XCTAssertEqual(
            store.iCloudRoot.items.map(\.name), ["A.md"],
            "a stale (older-generation) scan apply must be dropped"
        )

        // A current-generation apply is honored (sanity: the guard isn't blocking everything).
        store.applyICloudScan([staleItem], generation: store.iCloudScanGeneration)
        XCTAssertEqual(store.iCloudRoot.items.map(\.name), ["STALE.md"])
    }

    // MARK: - Tree virtualization (flatten visible rows so a large tree renders lazily)

    @MainActor
    func testVisibleFileRowsFlattensTreeDepthFirstRespectingCollapse() throws {
        func file(_ path: String) -> OutlineFileTreeItem {
            OutlineFileTreeItem(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent,
                                isDirectory: false, children: [])
        }
        func folder(_ path: String, _ kids: [OutlineFileTreeItem]) -> OutlineFileTreeItem {
            OutlineFileTreeItem(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent,
                                isDirectory: true, children: kids)
        }
        let folderA = folder("/w/A", [file("/w/A/a1.md"), file("/w/A/a2.md")])
        let fileB = file("/w/B.md")
        let items = [folderA, fileB]

        // Fully expanded: parent before children, depths 1/2/2/1, order preserved.
        let expanded = OutlineSidebarView.visibleFileRows(items, collapsedIDs: [])
        XCTAssertEqual(expanded.map(\.item.name), ["A", "a1.md", "a2.md", "B.md"])
        XCTAssertEqual(expanded.map(\.depth), [1, 2, 2, 1])

        // Each flat row carries a children-STRIPPED item (the row view never reads children;
        // keeping the subtree would make SwiftUI's per-row diff O(subtree)). Folder A's own
        // children were still emitted as their own rows above.
        let folderRow = try XCTUnwrap(expanded.first { $0.item.name == "A" })
        XCTAssertTrue(folderRow.item.children.isEmpty)

        // Collapsing A drops its children from the flat list; A and B stay at depth 1.
        let collapsed = OutlineSidebarView.visibleFileRows(items, collapsedIDs: [folderA.id])
        XCTAssertEqual(collapsed.map(\.item.name), ["A", "B.md"])
        XCTAssertEqual(collapsed.map(\.depth), [1, 1])
    }

    @MainActor
    func testLargeFileTreeProducesFlatRowsWithoutRetainingSubtrees() {
        let items = (0..<5_000).map { index in
            OutlineFileTreeItem(
                url: URL(fileURLWithPath: "/workspace/Note \(index).md"),
                name: "Note \(index).md",
                isDirectory: false,
                children: []
            )
        }

        let rows = OutlineSidebarView.visibleFileRows(items, collapsedIDs: [])

        XCTAssertEqual(rows.count, 5_000)
        XCTAssertTrue(rows.allSatisfy { $0.item.children.isEmpty })
        XCTAssertTrue(rows.allSatisfy { $0.depth == 1 })
    }

    @MainActor
    func testInitNeverRunsTheICloudScanEvenWithPersistedPreferences() {
        // @Published didSet observers DO fire for assignments made in init (they go
        // through the wrapper's setter), so persisted prefs must be loaded via direct
        // backing-storage initialization. With showsHiddenFolders=true persisted, a
        // setter-based load would run the init-forbidden main-thread iCloud scan.
        let suiteName = "LineformTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { TestDefaults.destroy(defaults, suiteName: suiteName) }
        defaults.set(true, forKey: OutlineFileBrowserStore.showsHiddenFoldersDefaultsKey)
        defaults.set(OutlineFileSortOrder.dateModified.rawValue, forKey: OutlineFileBrowserStore.iCloudSortOrderDefaultsKey)

        var providerCalls = 0
        let store = OutlineFileBrowserStore(
            defaults: defaults,
            fileManager: .default,
            iCloudDocumentsURLProvider: { _ in
                providerCalls += 1
                return nil
            }
        )

        XCTAssertEqual(providerCalls, 0, "init must never resolve the iCloud container")
        XCTAssertTrue(store.showsHiddenFolders)
        XCTAssertEqual(store.iCloudSortOrder, .dateModified)
    }

    @MainActor
    func testSidebarSwapClearsDeferredSpuriousChangeCount() throws {
        // SwiftUI's DocumentGroup registers @Binding document writes with the host
        // NSDocument's change machinery asynchronously — after replaceCurrentDocument has
        // already cleared the change count synchronously. Simulate that deferred dirtying
        // and assert the swap's own deferred clear wins; otherwise the NEXT sidebar click
        // shows a spurious unsaved-changes sheet for a file the user never touched.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("LineformTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let url = folder.appendingPathComponent("Next.md")
        try "# Next".write(to: url, atomically: true, encoding: .utf8)

        let controller = RecordingDocumentController()
        let backingDocument = TestDocument()
        backingDocument.setValue(folder.appendingPathComponent("Previous.md"), forKey: "fileURL")

        try LineformSidebarFileOpener.replaceCurrentDocument(
            with: url,
            backingDocument: backingDocument,
            updateEditorDocument: { _ in
                // SwiftUI enqueues its change registration during the binding writes,
                // i.e. before the swap finishes; model that exact ordering.
                DispatchQueue.main.async { backingDocument.updateChangeCount(.changeDone) }
                return UUID()
            },
            documentController: controller
        )

        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertFalse(
            backingDocument.isDocumentEdited,
            "a sidebar swap must never leave the freshly loaded document marked edited"
        )
    }
}

extension OutlineSidebarViewTests {
    /// The rescan debounce must EXCEED the FSEvents coalescing latency. Under continuous churn —
    /// which is what autosave produces while the user types — FSEvents delivers a callback roughly
    /// every `coalescingLatency`, so a debounce at or below it never coalesces and the synchronous
    /// directory walk lands on the main thread mid-keystroke.
    func testRescanDebounceExceedsFSEventsCoalescingLatency() {
        XCTAssertGreaterThan(
            OutlineFileBrowserStore.directoryRescanDebounceInterval,
            DirectoryEventMonitor.coalescingLatency,
            "a debounce at or below the coalescing latency never coalesces, so autosave churn "
                + "hitches typing"
        )
    }
}

// MARK: - Workspace Folders (several workspaces)

/// Each workspace keeps every rule the single workspace had: its own held scope, watcher,
/// generation and root; a removed workspace's scope stays held while a tab in the window reads
/// under it. A wrong answer here is lost access to the writer's files (the 1.1.1 bug).
@MainActor
final class WorkspaceFoldersStoreTests: XCTestCase {
    private var root: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkspaceFoldersStoreTests-\(UUID().uuidString)", isDirectory: true)
        for name in ["Notes", "Writing"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
            try "# \(name)".write(to: root.appendingPathComponent("\(name)/\(name).md"), atomically: true, encoding: .utf8)
        }
        suiteName = "WorkspaceFoldersStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        TestDefaults.destroy(defaults, suiteName: suiteName)
    }

    override func tearDownWithError() throws {
        TestDefaults.destroy(defaults, suiteName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }

    private func folder(_ name: String) -> URL { root.appendingPathComponent(name, isDirectory: true) }

    private func add(_ name: String) throws -> WorkspaceFolder {
        try OutlineFileBrowserStore.addWorkspaceFolder(folder(name), defaults: defaults, ownFolders: []).get()
    }

    private func makeStore(
        spy: SecurityScopedResourceAccessing,
        monitors: @escaping DirectoryChangeMonitorFactory = { url, onChange in
            FakeWorkspaceMonitor(url: url, onChange: onChange)
        }
    ) -> OutlineFileBrowserStore {
        OutlineFileBrowserStore(
            defaults: defaults,
            iCloudDocumentsURLProvider: { _ in nil },
            scopeAccessor: spy,
            directoryMonitorFactory: monitors,
            directoryRescanDebounce: 0
        )
    }

    func testEachWorkspaceHoldsItsOwnScopeAndRemovalWaitsForTheWindowsTabs() throws {
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        let notes = try add("Notes")
        _ = try add("Writing")
        let spy = WorkspaceScopeSpy()
        let store = makeStore(spy: spy)
        XCTAssertEqual(store.workspaceRoots.map(\.title), ["Notes", "Writing"], "in the order added")
        XCTAssertEqual(store.workspaceRoots.map { $0.items.map(\.name) }, [["Notes.md"], ["Writing.md"]])
        XCTAssertEqual(Set(spy.began.map(\.standardizedFileURL)), Set([folder("Notes"), folder("Writing")].map(\.standardizedFileURL)))
        XCTAssertEqual(spy.ended, [], "every workspace's scope is held, not flashed around its scan")
        XCTAssertEqual(store.workspaceURL?.standardizedFileURL, folder("Notes").standardizedFileURL,
                       "the save panel proposes the first workspace")

        let openFile = folder("Notes").appendingPathComponent("Notes.md")
        store.openFileURLs = { [openFile] }
        OutlineFileBrowserStore.removeWorkspaceFolder(id: notes.id, defaults: defaults)
        store.reloadWorkspaceFolders()
        XCTAssertEqual(store.workspaceRoots.map(\.title), ["Writing"])
        XCTAssertEqual(spy.ended, [], "a tab in this window still reads under the removed folder")
        XCTAssertTrue(FileManager.default.fileExists(atPath: openFile.path), "removing touches nothing on disk")
        XCTAssertNil(defaults.data(forKey: WorkspaceFolderList.snapshotKey(for: notes.id)))

        store.releaseUnusedWorkspaceScopes()
        XCTAssertEqual(spy.ended, [], "still open")
        store.openFileURLs = { [] }
        store.releaseUnusedWorkspaceScopes()
        XCTAssertEqual(spy.ended.map(\.standardizedFileURL), [folder("Notes").standardizedFileURL])
    }

    func testSwitchOffStopsShowingAndReleasesWithNoTabOpen() throws {
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        _ = try add("Notes")
        let spy = WorkspaceScopeSpy()
        let store = makeStore(spy: spy)
        XCTAssertEqual(store.workspaceRoots.count, 1)

        defaults.set(false, forKey: LineformSettingKeys.showWorkspaceFolders)
        store.reloadWorkspaceFolders()
        XCTAssertEqual(store.workspaceRoots, [])
        XCTAssertEqual(spy.ended.count, 1, "no tab reads there, so the scope is given back")
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders.count, 1, "the list is kept while off")

        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        store.reloadWorkspaceFolders()
        XCTAssertEqual(store.workspaceRoots.map(\.title), ["Notes"])
        XCTAssertEqual(spy.began.count, 2, "turning it back on resolves and holds the scope again")
    }

    func testAddRefusesTheSameFolderAndOverlapsAndKeepsNothing() throws {
        _ = try add("Notes")
        let twice = OutlineFileBrowserStore.addWorkspaceFolder(folder("Notes"), defaults: defaults, ownFolders: [])
        XCTAssertEqual(twice.failure, .alreadyInside("Notes"))
        let holding = OutlineFileBrowserStore.addWorkspaceFolder(root, defaults: defaults, ownFolders: [])
        XCTAssertEqual(holding.failure, .alreadyInside("Notes"))
        let own = OutlineFileBrowserStore.addWorkspaceFolder(
            folder("Writing"), defaults: defaults, ownFolders: [.init(name: "Lineform", url: folder("Writing"))]
        )
        XCTAssertEqual(own.failure, .alreadyShown("Lineform"))
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders.map(\.name), ["Notes"])
    }

    func testInitScansNoWorkspaceWhileTheSwitchIsOff() throws {
        _ = try add("Notes")
        let spy = WorkspaceScopeSpy()
        let store = makeStore(spy: spy)
        XCTAssertEqual(store.workspaceRoots, [], "a fresh install keeps the switch off")
        XCTAssertEqual(spy.began, [], "nothing is resolved or held while off")
    }

    func testMigratedWorkspaceShowsWithTheSwitchOn() throws {
        let bookmark = try folder("Notes").bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: OutlineFileBrowserStore.workspaceBookmarkDefaultsKey)
        let spy = WorkspaceScopeSpy()
        let store = makeStore(spy: spy)
        XCTAssertEqual(store.workspaceRoots.map(\.title), ["Notes"])
        XCTAssertTrue(store.workspaceFoldersEnabled)
        XCTAssertEqual(spy.began.count, 1)
        XCTAssertEqual(defaults.data(forKey: OutlineFileBrowserStore.workspaceBookmarkDefaultsKey), bookmark, "old key left readable")
    }

    func testRefreshRootsRescansOnlyTheContainingWorkspace() throws {
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        _ = try add("Notes")
        _ = try add("Writing")
        let store = makeStore(spy: WorkspaceScopeSpy())
        let ids = store.workspaceRoots.map(\.id)
        let before = ids.map { store.workspaceScanGeneration(forRootID: $0) }
        store.refreshRoots(affecting: folder("Notes").appendingPathComponent("Notes.md"))
        let after = ids.map { store.workspaceScanGeneration(forRootID: $0) }
        XCTAssertNotEqual(after[0], before[0], "the containing workspace re-scans")
        XCTAssertEqual(after[1], before[1], "another workspace is left alone")
    }

    func testAStaleScanNeverLandsInAnotherWorkspace() throws {
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        _ = try add("Notes")
        _ = try add("Writing")
        let store = makeStore(spy: WorkspaceScopeSpy())
        let notesID = store.workspaceRoots[0].id
        let writingID = store.workspaceRoots[1].id
        let generation = try XCTUnwrap(store.workspaceScanGeneration(forRootID: notesID))
        let foreign = [OutlineFileTreeItem(url: folder("Writing").appendingPathComponent("X.md"), name: "X.md", isDirectory: false, children: [])]
        // Notes' generation, but Writing's folder: refused (the url guard).
        store.applyWorkspaceScan(foreign, url: folder("Writing"), generation: generation, rootID: notesID)
        XCTAssertEqual(store.workspaceRoots[0].items.map(\.name), ["Notes.md"])
        // An older generation for Writing: refused (latest wins).
        let old = try XCTUnwrap(store.workspaceScanGeneration(forRootID: writingID)) &- 1
        store.applyWorkspaceScan(foreign, url: folder("Writing"), generation: old, rootID: writingID)
        XCTAssertEqual(store.workspaceRoots[1].items.map(\.name), ["Writing.md"])
    }

    func testRenamingOneWorkspaceInFinderRetargetsOnlyItsWatcher() throws {
        defaults.set(true, forKey: LineformSettingKeys.showWorkspaceFolders)
        _ = try add("Notes")
        _ = try add("Writing")
        var monitors: [FakeWorkspaceMonitor] = []
        let store = makeStore(spy: WorkspaceScopeSpy()) { url, onChange in
            let monitor = FakeWorkspaceMonitor(url: url, onChange: onChange)
            monitors.append(monitor)
            return monitor
        }
        store.beginWatchingForExternalChanges()
        XCTAssertEqual(monitors.count, 2)
        let writingMonitor = try XCTUnwrap(monitors.first { $0.url.lastPathComponent == "Writing" })

        let renamed = root.appendingPathComponent("Notes Renamed", isDirectory: true)
        try FileManager.default.moveItem(at: folder("Notes"), to: renamed)
        store.refreshWorkspace()

        XCTAssertEqual(store.workspaceURL(forRootID: store.workspaceRoots[0].id)?.standardizedFileURL, renamed.standardizedFileURL,
                       "the bookmark followed the folder")
        let live = monitors.filter { !$0.stopped }
        XCTAssertTrue(live.contains { $0.url.standardizedFileURL == renamed.standardizedFileURL }, "a watcher on the new path")
        XCTAssertFalse(writingMonitor.stopped, "the other workspace keeps its watcher")
        XCTAssertEqual(store.workspaceRoots[0].title, "Notes Renamed")
        XCTAssertEqual(WorkspaceFolderList.load(from: defaults).folders.first?.name, "Notes Renamed")
    }
}

private final class WorkspaceScopeSpy: SecurityScopedResourceAccessing {
    private(set) var began: [URL] = []
    private(set) var ended: [URL] = []
    func beginAccess(to url: URL) -> Bool { began.append(url); return true }
    func endAccess(to url: URL) { ended.append(url) }
}

private final class FakeWorkspaceMonitor: DirectoryChangeMonitoring {
    let url: URL
    let onChange: () -> Void
    private(set) var stopped = false
    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
    }
    func stop() { stopped = true }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
