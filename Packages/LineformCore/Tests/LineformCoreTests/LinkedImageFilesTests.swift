import XCTest
@testable import LineformCore

/// Undo of Convert to Linked Images takes the written picture files away with the text, and Redo
/// puts them back, without ever replacing another file.
final class LinkedImageFilesTests: XCTestCase {
    private final class Box: @unchecked Sendable {
        var value: String
        init(_ value: String) { self.value = value }
    }

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("LinkedImageFilesTests-\(UUID().uuidString)/images")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    private func write(_ name: String, _ bytes: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(bytes.utf8).write(to: url)
        return url
    }

    func testUndoTakesTheFilesAwayAndRedoPutsThemBack() throws {
        let a = try write("a.png", "A"), b = try write("b.png", "B")
        let undo = UndoManager()
        undo.groupsByEvent = false
        let text = Box("embedded")
        undo.beginUndoGrouping()
        text.value = "linked"
        undo.registerUndo(withTarget: text) { $0.value = "embedded" }
        LinkedImageFiles(files: [a, b]).registerUndo(with: undo)
        undo.endUndoGrouping()

        undo.undo() // one step: text and files together
        XCTAssertEqual(text.value, "embedded")
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.path))

        undo.redo()
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "A")
        XCTAssertEqual(try String(contentsOf: b, encoding: .utf8), "B")

        undo.undo()
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    }

    func testRedoNeverReplacesAFileThatTookThePlace() throws {
        let a = try write("a.png", "A")
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        LinkedImageFiles(files: [a]).registerUndo(with: undo)
        undo.endUndoGrouping()
        undo.undo()
        _ = try write("a.png", "someone else's")
        undo.redo()
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "someone else's")
    }

    func testAFileAlreadyGoneIsSkipped() throws {
        let a = try write("a.png", "A")
        try FileManager.default.removeItem(at: a)
        let files = LinkedImageFiles(files: [a])
        files.takeAway()
        files.putBack()
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    }

    func testUndoRemovesTheImagesFolderConvertCreatedOnlyWhenEmpty() throws {
        let a = try write("a.png", "A")
        let files = LinkedImageFiles(files: [a], createdFolder: folder)
        files.takeAway()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        files.putBack()
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "A")

        // Something else put in the folder keeps it.
        _ = try write("mine.png", "M")
        files.takeAway()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mine.png").path))
    }

    func testAFolderThatWasAlreadyThereIsKept() throws {
        let a = try write("a.png", "A")
        LinkedImageFiles(files: [a]).takeAway()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }
}
