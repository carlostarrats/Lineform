import LineformCore
import Combine
import SwiftUI
import UIKit
import XCTest
@testable import LineformCore
@testable import LineformiOS

/// The iPhone selection row (spec §5.5) and its comment field: it rises once a non-empty selection
/// settles, in the spec's order, Ask AI only while connected and Another Word only for one word;
/// each formatting button is one undo step; the comment field never sends while an input method is
/// composing; and the row sits above the keyboard (or the home indicator), clear of the system
/// edit menu, which it never changes. No test touches the real network or Keychain.
@MainActor
final class SelectionRowTests: XCTestCase {
    private var folder: URL!
    private var window: UIWindow?
    private var suites: [String] = []
    /// The controllers' keyboard notifications: the test posts every frame, so the simulator's
    /// real keyboard never raises (or lowers) the caret's row behind a test's back.
    private var keyboardCenter = NotificationCenter()

    override func setUpWithError() throws {
        keyboardCenter = NotificationCenter()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("selection-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        window?.isHidden = true
        window = nil
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }
        try? FileManager.default.removeItem(at: folder)
    }

    func testRowAppearsAfterSelectionSettles() async throws {
        XCTAssertEqual(SelectionController.settleDelay, 0.35, "the spec's settle delay; the Mac has no delay value of its own")
        let (screen, editor, controller) = try await hostScreen(text: "Hello world, this is a test.\n")
        _ = screen
        select(NSRange(location: 0, length: 5), in: editor)
        XCTAssertEqual(controller.phase, .hidden, "nothing rises while the selection may still be changing")
        try await Task.sleep(for: .seconds(0.2))
        // Still changing: the handle moved again, so the wait starts over.
        select(NSRange(location: 0, length: 11), in: editor)
        try await Task.sleep(for: .seconds(0.25))
        XCTAssertEqual(controller.phase, .hidden, "0.45 s after the first change but only 0.25 s after the last")
        try await spin { controller.phase == .row }
        XCTAssertEqual(controller.anchorRange, NSRange(location: 0, length: 11))
        // The row rides on the keyboard as the editor's input accessory (mockup A, 2026-11-24):
        // 48 pt tall while it shows. ⋯ stays reachable: the keyboard's safe area (which holds
        // the accessory) lifts it above the row.
        XCTAssertTrue(editor.inputAccessoryView === controller.formatBar)
        try await spin { controller.formatBar.isShowing }
        // On the software keyboard (the simulator may report a hardware one, where the bar adds the
        // home indicator's band: `testFormatBarAddsTheHomeIndicatorOnlyWithAHardwareKeyboard`).
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        XCTAssertEqual(controller.formatBar.intrinsicContentSize.height, SelectionRow.accessoryHeight)
        try await spin { Self.element(MoreButton.accessibilityTitle, in: window!) != nil }
        XCTAssertEqual(controller.phase, .row)
    }

    /// Without the software keyboard (keyboard down, or a hardware keyboard alone) a caret raises
    /// no row, and collapsing a selection hides it at once.
    func testRowHiddenForEmptySelection() async throws {
        let (_, editor, controller) = try await hostScreen(text: "Hello world\n")
        select(NSRange(location: 3, length: 0), in: editor)
        try await Task.sleep(for: .seconds(SelectionController.settleDelay + 0.2))
        XCTAssertEqual(controller.phase, .hidden, "a caret without the software keyboard raises no row")

        // A hardware keyboard leaves at most the shortcuts bar: still no row.
        postKeyboard(height: 72, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 72 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(controller.phase, .hidden, "a hardware keyboard alone raises no row")

        select(NSRange(location: 0, length: 5), in: editor)
        try await spin { controller.phase == .row }
        // Collapsing hides it at once, with no settle wait.
        select(NSRange(location: 5, length: 0), in: editor)
        XCTAssertEqual(controller.phase, .hidden)
        XCTAssertNil(controller.anchorRange)
        try await spin { Self.element(MoreButton.accessibilityTitle, in: window!) != nil }
    }

    func testOrderMatchesSpec() throws {
        try skipUnlessEnglishInterface()
        // Typing: Ask · Aa · List · Table · paperclip (owner, 2026-12-02).
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "", offersReplaceWith: false,
                                                    hasSelection: false),
                       [.askAI, .format, .list, .insertTable, .attach])
        // A selection: Ask · Aa · Bold · Link · Replace (when Replace has a choice).
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "word", offersReplaceWith: true),
                       [.askAI, .format, .bold, .italic, .link, .replace])
        XCTAssertEqual(SelectionController.rowItems(aiConnected: false, selectedText: "two words", offersReplaceWith: false),
                       [.format, .bold, .italic, .link], "no Replace with nothing in it")
        // The caret on a table row: Ask · Aa · Edit Table · Tidy (2026-12-27: + Row and + Column
        // moved into the Edit Table sheet).
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "", offersReplaceWith: false,
                                                    startsOnTableRow: true, hasSelection: false),
                       [.askAI, .format, .editTable, .reformatTable])
        // Replace's menu: Replace With… where History can keep the selection, Another Word for one word.
        XCTAssertEqual(SelectionController.replaceChoices(aiConnected: true, selectedText: "word", offersReplaceWith: true),
                       [.replaceWith, .anotherWord])
        XCTAssertEqual(SelectionController.replaceChoices(aiConnected: true, selectedText: "two words", offersReplaceWith: true),
                       [.replaceWith])
        // pinned-en: the titles each button carries (its VoiceOver label).
        XCTAssertEqual(
            [SelectionRowItem.format, .list, .insertTable, .attach, .bold, .link, .replace, .addRow, .addColumn,
             .reformatTable, .replaceWith, .anotherWord, .checkSpelling].map(\.title),
            ["Format", "List", "Insert Table", "Attach", "Bold", "Link", "Replace", "Add Row", "Add Column",
             "Tidy Table", "Replace With…", "Another Word", "Check Spelling"]
        )
        // pinned-en: the words on the keys.
        XCTAssertEqual(
            [SelectionRowItem.askAI, .format, .bold, .replace, .addRow, .addColumn, .reformatTable, .checkSpelling]
                .map(\.keyText),
            ["Ask", "Aa", "B", "Replace", "+ Row", "+ Column", "Tidy", "Spelling"]
        )
        // Ask shows the short word beside the sparkle; VoiceOver still hears the AI's name.
        XCTAssertEqual(SelectionRowItem.askShortTitle, "Ask")
        XCTAssertEqual(SelectionRowItem.askAI.systemImage, "sparkles")
        // The panel's levels: all six and Body, the Mac's names.
        XCTAssertEqual(SelectionController.headingLevels.map(\.title),
                       ["Heading 1", "Heading 2", "Heading 3", "Heading 4", "Heading 5", "Heading 6", "Body"])

        // An editor without History offers no Replace With… (it opens History: `PhoneAIHistoryTests`).
        let (editor, controller, _) = try makeEditor("Find this phrase here\n", connected: false)
        editor.selectedRange = NSRange(location: 5, length: 11)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
        XCTAssertFalse(controller.items.contains(.replaceWith))
    }

    func testAskAIOnlyWhenConnected() throws {
        try skipUnlessEnglishInterface()
        XCTAssertFalse(SelectionController.rowItems(aiConnected: false, selectedText: "two words", offersReplaceWith: true).contains(.askAI))
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "two words", offersReplaceWith: true).first, .askAI)

        let (editor, controller, store) = try makeEditor("Hello there world\n", connected: false)
        editor.selectedRange = NSRange(location: 0, length: 11)
        controller.showRowNow()
        XCTAssertFalse(controller.items.contains(.askAI), "no AI UI without a connection")
        XCTAssertNil(controller.model.aiName)

        XCTAssertNil(store.connect(.claude, key: "sk-test"))
        controller.showRowNow()
        XCTAssertEqual(controller.items.first, .askAI)
        XCTAssertEqual(controller.model.aiName, "Claude")
        XCTAssertEqual(SelectionRowItem.askAI.title(aiName: "Claude"), "Ask Claude")

        // Ask AI opens the AI sheet (2026-11-24); the row goes, the selection stays.
        let selected = editor.selectedRange
        controller.perform(.askAI)
        XCTAssertTrue(controller.isShowingAISheet)
        XCTAssertEqual(controller.phase, .hidden)
        XCTAssertEqual(editor.selectedRange, selected, "the sheet's requests go to the selection")
    }

    func testAnotherWordOnlyForSingleWord() throws {
        // Another Word is Replace's second choice, for one word, while connected.
        XCTAssertEqual(SelectionController.replaceChoices(aiConnected: true, selectedText: "word", offersReplaceWith: true).last,
                       .anotherWord)
        XCTAssertEqual(SelectionController.replaceChoices(aiConnected: true, selectedText: "don't", offersReplaceWith: true).last,
                       .anotherWord)
        XCTAssertFalse(SelectionController.replaceChoices(aiConnected: true, selectedText: "two words", offersReplaceWith: true).contains(.anotherWord))
        XCTAssertFalse(SelectionController.replaceChoices(aiConnected: true, selectedText: "42", offersReplaceWith: true).contains(.anotherWord))
        XCTAssertFalse(SelectionController.replaceChoices(aiConnected: false, selectedText: "word", offersReplaceWith: true).contains(.anotherWord),
                       "an AI action: only while connected")
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "word", offersReplaceWith: false).last, .replace)
    }

    func testBoldButtonIsOneUndo() throws {
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)

        controller.perform(.bold)
        XCTAssertEqual(editor.text, "**Hello** world\n")
        XCTAssertEqual(controller.phase, .row, "the row stays for the formatted selection")
        XCTAssertEqual(controller.anchorRange, editor.selectedRange)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo, "one button, one undo step")

        // The menus' commands go the same way: one step each.
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        controller.setHeading(2)
        XCTAssertEqual(editor.text, "## Hello world\n")
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo)
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        controller.perform(.blockquote)
        XCTAssertEqual(editor.text, "> Hello world\n")
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo)
    }

    /// Aa opens the Format sheet, Notes' treatment: the keyboard and the bar go while the caret
    /// stays; a level applies as one undo step and the sheet stays, showing the new level; closing
    /// it gives the editor its keyboard and bar back.
    func testAaOpensTheFormatPanel() throws {
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.becomeFirstResponder()
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        XCTAssertFalse(controller.isFormatPanelOpen)
        XCTAssertNil(controller.headingLevelAtSelection)

        controller.perform(.format)
        XCTAssertTrue(controller.isFormatPanelOpen)
        XCTAssertTrue(editor.isFirstResponder, "the caret stays in the page")
        XCTAssertNotNil(editor.inputView, "an empty keyboard: the keyboard goes")
        XCTAssertNil(editor.inputAccessoryView, "the bar goes")
        XCTAssertEqual(editor.text, "Hello world\n", "opening the sheet changes nothing")
        XCTAssertFalse(undo.canUndo)

        controller.setHeading(3)
        XCTAssertEqual(editor.text, "### Hello world\n")
        XCTAssertTrue(controller.isFormatPanelOpen, "the sheet stays")
        XCTAssertEqual(controller.headingLevelAtSelection, 3)
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo, "one level, one undo step")

        let closed = expectation(description: "the sheet closes")
        let watch = controller.$isFormatPanelOpen.dropFirst().filter { !$0 }.sink { _ in closed.fulfill() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        controller.closeFormatPanel()
        wait(for: [closed], timeout: 3)
        watch.cancel()
        XCTAssertTrue(editor.isFirstResponder, "the keyboard comes back")
        XCTAssertNil(editor.inputView)
        XCTAssertTrue(editor.inputAccessoryView === controller.formatBar, "the bar comes back")
    }

    /// + Row on a table row (still a command, now in the sheet), one undo step.
    func testTableRowCommands() throws {
        let (editor, controller, _) = try makeEditor("| A | B |\n| - | - |\n| 1 | 2 |\n", connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.showRowNow()
        guard controller.phase == .row else { throw XCTSkip("the caret's row needs a software keyboard") }
        XCTAssertEqual(Array(controller.items.suffix(2)), [.editTable, .reformatTable])
        controller.perform(.addRow)
        XCTAssertEqual(editor.text, "| A | B |\n| - | - |\n|     |     |\n| 1 | 2 |\n")
        undo.undo()
        XCTAssertEqual(editor.text, "| A | B |\n| - | - |\n| 1 | 2 |\n")
    }

    /// Edit Table's one text field (Fable round 2: a letter typed straight after Return was lost):
    /// Return moves the field to the next cell inside the key press, so the very next edit belongs
    /// to that cell, across a row end too; a late SwiftUI update naming an older cell doesn't take
    /// the field back, and a cell the writer picks does.
    func testEditTableReturnMovesTheFieldBeforeTheNextKey() {
        typealias Cell = EditTableSheet.Cell
        let order = [Cell(row: -1, column: 1), Cell(row: 0, column: 0), Cell(row: 0, column: 1)]
        var cells: [Cell: String] = [order[0]: "B", order[1]: "1", order[2]: "2"]
        func view(_ cell: Cell, pickCount: Int) -> CellTextField {
            CellTextField(
                cell: cell, pickCount: pickCount, text: cells[cell] ?? "", isHeader: cell.row < 0,
                accessibilityName: "",
                onChange: { cells[$1] = $0 },
                onReturn: { from in
                    guard let index = order.firstIndex(of: from), index + 1 < order.count else { return nil }
                    let next = order[index + 1]
                    return (next, cells[next] ?? "")
                },
                onEnd: { _ in }
            )
        }
        let first = view(order[0], pickCount: 1)
        let coordinator = first.makeCoordinator()
        let field = UITextField()
        XCTAssertTrue(coordinator.update(field, from: first))
        XCTAssertEqual(field.text, "B")

        // "x", Return, "y", Return, "z" with nothing from SwiftUI in between.
        func type(_ letter: String) {
            field.text = (field.text ?? "") + letter
            coordinator.edited(field)
        }
        type("x")
        XCTAssertFalse(coordinator.textFieldShouldReturn(field), "Return never inserts or ends editing")
        type("y")
        XCTAssertFalse(coordinator.textFieldShouldReturn(field))
        type("z")
        XCTAssertEqual(cells, [order[0]: "Bx", order[1]: "1y", order[2]: "2z"])

        // SwiftUI catching up late with the header cell is ignored: the next letter stays put.
        XCTAssertFalse(coordinator.update(field, from: view(order[0], pickCount: 1)))
        type("!")
        XCTAssertEqual(cells[order[2]], "2z!")
        XCTAssertEqual(cells[order[0]], "Bx")

        // A tap on a cell moves the field there with that cell's text.
        XCTAssertTrue(coordinator.update(field, from: view(order[1], pickCount: 2)))
        XCTAssertEqual(field.text, "1y")
        type("?")
        XCTAssertEqual(cells[order[1]], "1y?")
    }

    /// Edit Table: Done writes the edited grid back as one undo step; the text around the table
    /// is untouched; undo puts the table back exactly.
    func testEditTableDoneIsOneUndoStep() throws {
        let text = "Intro\r\n| A | B |\r\n| - | - |\r\n| 1 | 2 |\r\nEnd"
        let (editor, controller, _) = try makeEditor(text, connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 33, length: 0)
        controller.perform(.editTable)
        var grid = try XCTUnwrap(controller.editingTable?.grid, "the sheet opens on the table")
        XCTAssertEqual(grid.rows, [["1", "2"]])
        grid.rows[0][1] = "two"
        grid.insertRow(at: 1)
        controller.commitTableEdit(grid)
        XCTAssertNil(controller.editingTable)
        XCTAssertEqual(editor.text, "Intro\r\n| A   | B   |\r\n| --- | --- |\r\n| 1   | two |\r\n|     |     |\r\nEnd")
        // The caret was in the body row "| 1 | 2 |"; it stays on that row, at its first cell.
        XCTAssertEqual(editor.selectedRange, NSRange(location: 7 + 15 + 15 + 2, length: 0), "the caret stays on its row")
        undo.undo()
        XCTAssertEqual(editor.text, text, "one undo puts the table back")
        XCTAssertFalse(undo.canUndo, "exactly one step")
    }

    /// Cancel, and Done with nothing changed, write nothing and add no undo step.
    func testEditTableCancelAndUnchangedDoneWriteNothing() throws {
        let text = "| A | B |\n| - | - |\n| 1 | 2 |\n"
        let (editor, controller, _) = try makeEditor(text, connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.perform(.editTable)
        XCTAssertNotNil(controller.editingTable)
        controller.editingTable = nil
        controller.tableSheetDidClose()
        XCTAssertEqual(editor.text, text)
        controller.perform(.editTable)
        controller.commitTableEdit(try XCTUnwrap(controller.editingTable?.grid))
        XCTAssertEqual(editor.text, text, "an untidy table is not tidied by an unchanged Done")
        XCTAssertFalse(undo.canUndo)
    }

    /// The table changed under the sheet (a reload): Done writes nothing and the sheet stays up
    /// with its edits (it says so itself). A table with code in it, or too big for the grid, never
    /// opens in it.
    func testEditTableRefusesChangedCodeAndHugeTables() throws {
        let (editor, controller, _) = try makeEditor("| A | B |\n| - | - |\n| 1 | 2 |\n", connected: false)
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.perform(.editTable)
        var grid = try XCTUnwrap(controller.editingTable?.grid)
        grid.rows[0][0] = "9"
        editor.setDocumentText("| A | B |\n| - | - |\n| 1 | 5 |\n")
        XCTAssertFalse(controller.commitTableEdit(grid), "refused")
        XCTAssertEqual(editor.text, "| A | B |\n| - | - |\n| 1 | 5 |\n")
        XCTAssertNotNil(controller.editingTable, "the sheet stays up, so nothing typed is lost")
        XCTAssertNil(controller.tableNotice)
        controller.editingTable = nil
        controller.tableSheetDidClose()

        editor.setDocumentText("| A | B |\n| - | - |\n| `x` | 2 |\n")
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.perform(.editTable)
        XCTAssertNil(controller.editingTable)
        XCTAssertEqual(controller.tableNotice, .hasCode)
        controller.tableNotice = nil

        let columns = 8
        let rows = SelectionController.tableEditorCellLimit / columns
        func table(bodyRows: Int) -> String {
            let line = "|" + String(repeating: " x |", count: columns) + "\n"
            return line + "|" + String(repeating: " - |", count: columns) + "\n" + String(repeating: line, count: bodyRows)
        }
        editor.setDocumentText(table(bodyRows: rows - 1))
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.perform(.editTable)
        XCTAssertNotNil(controller.editingTable, "at the limit it opens")
        controller.editingTable = nil
        controller.tableSheetDidClose()
        editor.setDocumentText(table(bodyRows: rows))
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.perform(.editTable)
        XCTAssertNil(controller.editingTable)
        XCTAssertEqual(controller.tableNotice, .tooBig)
    }

    /// Insert Table and Reformat Table moved to the row: one undo step each, through the editor.
    func testTableButtonsAreOneUndoEach() throws {
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: false)
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        XCTAssertFalse(controller.items.contains(.reformatTable), "not on a table row")
        controller.perform(.insertTable)
        XCTAssertTrue(editor.text.contains("| --- |"), editor.text)
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo)

        editor.setDocumentText("| a | bb |\n|---|---|\n| ccc | d |\n")
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 2, length: 1)
        controller.showRowNow()
        // A selection wins over the table state: the bar shows B, I, Link; Tidy (also ⌃⌘R)
        // still tidies the table under the selection.
        XCTAssertFalse(controller.items.contains(.reformatTable))
        controller.perform(.reformatTable)
        XCTAssertNotEqual(editor.text, "| a | bb |\n|---|---|\n| ccc | d |\n")
        undo.undo()
        XCTAssertEqual(editor.text, "| a | bb |\n|---|---|\n| ccc | d |\n")
        XCTAssertFalse(undo.canUndo)
    }

    func testCommentReturnDuringMarkedTextDoesNotSend() async throws {
        let client = FakeAIClient(.suspend)
        let (editor, controller, store) = try makeEditor("Hello there world\n", connected: true, client: client)
        _ = store
        editor.selectedRange = NSRange(location: 0, length: 11)
        controller.showRowNow()
        controller.openComment()
        XCTAssertEqual(controller.phase, .comment)

        let field = CommentField(controller: controller, profile: .original)
        let host = UIHostingController(rootView: field)
        host.view.frame = CGRect(x: 0, y: 400, width: 393, height: 220)
        window?.rootViewController?.view.addSubview(host.view)
        host.view.layoutIfNeeded()
        try await spin { Self.find(UITextView.self, in: host.view, excluding: LineformTextView.self) != nil }
        let note = try XCTUnwrap(Self.find(UITextView.self, in: host.view, excluding: LineformTextView.self))
        XCTAssertTrue(note.becomeFirstResponder())

        // Composing: Return confirms the candidate; nothing is sent, and Send is refused.
        note.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        XCTAssertNotNil(note.markedTextRange)
        XCTAssertTrue(controller.isNoteComposing)
        XCTAssertFalse(controller.canSendNow, "Send is off while an input method is composing")
        XCTAssertFalse(controller.send())
        note.unmarkText()
        try await spin { controller.model.note == "にほん" }
        XCTAssertEqual(controller.phase, .comment)
        XCTAssertEqual(client.prompts.count, 0)

        // Return inserts a newline; it never sends.
        note.insertText("\n")
        try await spin { controller.model.note == "にほん\n" }
        XCTAssertEqual(controller.phase, .comment)
        XCTAssertEqual(client.prompts.count, 0)
        XCTAssertEqual(controller.aiController.state, .idle)

        // Send is a button: it runs the shared controller on the selection.
        XCTAssertTrue(controller.canSendNow)
        XCTAssertTrue(controller.send())
        XCTAssertEqual(controller.phase, .hidden)
        XCTAssertEqual(controller.aiController.state, .running(.custom, .claude))
        try await spin { client.prompts.count == 1 }
        XCTAssertTrue(client.prompts[0].user.contains("Hello there"))
        XCTAssertEqual(controller.aiStatus, AIAction.custom.progressVerb, "the controller's status shows while it runs")
        controller.aiController.cancel()
    }

    /// The row is docked on the keyboard (format-row option 1, 2026-11-24): the editor's input accessory,
    /// 50 pt tall while it shows and 0 otherwise, never a card floating over the page. It never
    /// changes the system edit menu.
    func testRowIsTheKeyboardsAccessory() async throws {
        try skipUnlessEnglishInterface("needs prose the keyboard language’s dictionary accepts, so no spelling items join the edit menu")
        let (_, editor, controller) = try await hostScreen(text: "Hello world, a short line.\n\nMore text below.\n")
        XCTAssertTrue(editor.inputAccessoryView === controller.formatBar, "the row rides on the keyboard")
        XCTAssertFalse(controller.formatBar.isShowing)
        XCTAssertEqual(controller.formatBar.intrinsicContentSize.height, 0, "nothing on the keyboard without the row")

        let selection = NSRange(location: 0, length: 5)
        select(selection, in: editor)
        try await spin { controller.phase == .row }
        try await spin { controller.formatBar.isShowing }
        // On the software keyboard (the simulator may report a hardware one, where the bar adds the
        // home indicator's band: `testFormatBarAddsTheHomeIndicatorOnlyWithAHardwareKeyboard`).
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        XCTAssertEqual(controller.formatBar.intrinsicContentSize.height, SelectionRow.accessoryHeight)
        XCTAssertEqual(SelectionRow.height, 52, "the mockup's pill (`.bar`)")
        XCTAssertEqual(SelectionRow.accessoryHeight, 60, "the pill and the 8 pt gap above the keyboard")

        // The edit menu is the system's (spelling items only on a misspelling).
        let coordinator = try XCTUnwrap(editor.delegate as? MarkdownEditor.Coordinator)
        XCTAssertNil(coordinator.textView(editor, editMenuForTextIn: selection, suggestedActions: []))

        // The row goes (the keyboard went down, then a caret): the accessory folds away.
        postKeyboardHidden()
        select(NSRange(location: 5, length: 0), in: editor)
        try await spin { !controller.formatBar.isShowing }
        XCTAssertEqual(controller.formatBar.intrinsicContentSize.height, 0)
        // The comment field still places itself above the keyboard.
        XCTAssertEqual(SelectionRowPlacement.bottomPadding(keyboardOverlap: 0, safeAreaBottom: 34), SelectionRowPlacement.gap)
        XCTAssertEqual(SelectionRowPlacement.bottomPadding(keyboardOverlap: 336, safeAreaBottom: 34), 302 + SelectionRowPlacement.gap)
    }

    /// Spelling, in the Aa panel: the Check Document Now pass (it left Settings). The first
    /// misspelling after the caret is selected and the row stays, now for that selection; no edit.
    func testCheckSpellingSelectsTheFirstMisspelling() async throws {
        guard SpellCheckPass.language(primary: "en-US") != nil else { throw XCTSkip("no English dictionary") }
        let (editor, controller, _) = try makeEditor("The weathr was kind.\n", connected: false)
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        editor.selectedRange = NSRange(location: 0, length: 0)
        controller.showRowNow()
        // The pass checks in the keyboard's language: the English sentence needs an English one.
        guard editor.spellCheckLanguage?.hasPrefix("en") == true else { throw XCTSkip("the keyboard's language is not English") }
        let undo = try XCTUnwrap(editor.undoManager)
        undo.removeAllActions()
        controller.perform(.checkSpelling)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 4, length: 6), "“weathr” is selected")
        XCTAssertEqual(controller.phase, .row, "the row stays, for the misspelling")
        XCTAssertEqual(controller.anchorRange, NSRange(location: 4, length: 6))
        XCTAssertFalse(undo.canUndo, "no edit, so no undo step")
        XCTAssertEqual(editor.text, "The weathr was kind.\n")
    }

    // MARK: - The comment field closes on any change (fix after the step 8 review)

    /// What UIKit does when the writer types: the storage changes, then the delegate hears it.
    private func type(_ text: String, at location: Int, in editor: LineformTextView) {
        editor.textStorage.replaceCharacters(in: NSRange(location: location, length: 0), with: text)
        editor.delegate?.textViewDidChange?(editor)
    }

    /// Opens the comment field on the hosted screen for `range`, with a note, and checks it stays
    /// open while the note takes the focus (the editor resigning moves no selection).
    private func openHostedComment(_ range: NSRange, editor: LineformTextView, controller: SelectionController) async throws {
        select(range, in: editor)
        try await spin { controller.phase == .row }
        controller.openComment()
        controller.model.note = "warmer"
        XCTAssertEqual(controller.phase, .comment)
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(20))
            window?.layoutIfNeeded()
        }
        XCTAssertEqual(controller.phase, .comment, "opening the field (the note taking the focus) does not close it")
    }

    func testTypingElsewhereClosesCommentAndSendsNothing() async throws {
        let client = FakeAIClient(.suspend)
        let (_, editor, controller, _) = try await hostScreen(text: "Hello there world, and more.\n", connected: true, client: client)
        try await openHostedComment(NSRange(location: 0, length: 5), editor: editor, controller: controller)

        // Typing elsewhere: the range the field holds no longer names the same text.
        type("big ", at: 12, in: editor)
        XCTAssertEqual(controller.phase, .hidden, "any edit closes the field, as the Mac's card closes on any click")
        XCTAssertFalse(controller.send(), "nothing is left to send")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(client.prompts.isEmpty, "nothing is sent")
        XCTAssertEqual(controller.aiController.state, .idle)
        XCTAssertEqual(editor.textStorage.string, "Hello there big world, and more.\n")
    }

    func testSelectingOtherTextClosesComment() async throws {
        let client = FakeAIClient(.suspend)
        let (_, editor, controller, _) = try await hostScreen(text: "Hello there world, and more.\n", connected: true, client: client)
        try await openHostedComment(NSRange(location: 0, length: 5), editor: editor, controller: controller)

        select(NSRange(location: 6, length: 5), in: editor)
        XCTAssertNotEqual(controller.phase, .comment, "a new selection closes the field")
        XCTAssertFalse(controller.send())
        // The new selection is the writer's: its own row rises once it settles.
        try await spin { controller.phase == .row }
        XCTAssertEqual(controller.anchorRange, NSRange(location: 6, length: 5))
        XCTAssertTrue(client.prompts.isEmpty)
    }

    func testLiveReloadClosesComment() async throws {
        let client = FakeAIClient(.suspend)
        let (_, editor, controller, document) = try await hostScreen(text: "Hello there world, and more.\n",
                                                                    connected: true, client: client)
        try await openHostedComment(NSRange(location: 0, length: 5), editor: editor, controller: controller)

        // The text replaced from outside (a live reload, Open, Save As, Convert) through the binding.
        document.edit("Replaced from outside.\n")
        try await spin { editor.textStorage.string == "Replaced from outside.\n" }
        XCTAssertEqual(controller.phase, .hidden, "an outside replacement closes the field")
        XCTAssertFalse(controller.send())

        // Also without an AI controller made yet: the field still closes.
        let (bare, bareController, _) = try makeEditor("Hello there world\n", connected: true)
        bare.selectedRange = NSRange(location: 0, length: 5)
        bareController.showRowNow()
        bareController.openComment()
        XCTAssertEqual(bareController.phase, .comment)
        bareController.editorTextWillBeReplaced()
        XCTAssertEqual(bareController.phase, .hidden)
        XCTAssertTrue(client.prompts.isEmpty)
    }

    /// The backstop: a change that reached no hook still never sends a stale range.
    func testSnapshotMismatchRefusesSend() async throws {
        let client = FakeAIClient(.suspend)
        let (editor, controller, _) = try makeEditor("Hello there world\n", connected: true, client: client)
        editor.selectedRange = NSRange(location: 6, length: 5)
        controller.showRowNow()
        controller.openComment()
        controller.model.note = "warmer"
        XCTAssertTrue(controller.canSendNow)

        // The storage changes with no delegate call: the hooks never hear it.
        editor.textStorage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "Oh, ")
        XCTAssertFalse(controller.send(), "the text differs from the one the field opened on")
        XCTAssertEqual(controller.phase, .hidden, "the field closes")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(client.prompts.isEmpty)
        XCTAssertEqual(controller.aiController.state, .idle)
    }

    // MARK: - The writer's gesture on the app's selection (fix after the step 8 review)

    /// A Search jump selects a match: the row stays down. The writer's own next touch on that
    /// selection, or a key, makes it theirs, and the row can rise for it.
    func testWriterGestureOnAppSelectionRaisesRow() async throws {
        let (_, editor, controller) = try await hostScreen(text: "Hello world, this is a test.\n")
        let match = NSRange(location: 6, length: 5)
        editor.selectProgrammatically(match)
        editor.delegate?.textViewDidChangeSelection?(editor)
        try await Task.sleep(for: .seconds(SelectionController.settleDelay + 0.2))
        XCTAssertEqual(controller.phase, .hidden, "the app's own selection raises no row")

        // A touch away from the selection changes nothing. (`hitTest` calls `writerTouched(at:)`
        // for every real touch; a test cannot make a touch event, so it calls it directly.)
        let far = CGPoint(x: editor.bounds.midX, y: editor.bounds.maxY - 10)
        editor.writerTouched(at: far)
        try await Task.sleep(for: .seconds(SelectionController.settleDelay + 0.2))
        XCTAssertEqual(controller.phase, .hidden)
        XCTAssertTrue(editor.isSelectionProgrammatic)

        // A touch on the selection: the writer's now.
        let rect = try XCTUnwrap(editor.selectedTextRange.flatMap { editor.selectionRects(for: $0).first?.rect })
        editor.writerTouched(at: CGPoint(x: rect.midX, y: rect.midY))
        XCTAssertFalse(editor.isSelectionProgrammatic)
        try await spin { controller.phase == .row }
        XCTAssertEqual(controller.anchorRange, match)

        // A key does the same.
        controller.hide()
        editor.selectProgrammatically(match)
        editor.delegate?.textViewDidChangeSelection?(editor)
        XCTAssertEqual(controller.phase, .hidden)
        editor.pressesBegan([], with: nil)
        XCTAssertFalse(editor.isSelectionProgrammatic)
        try await spin { controller.phase == .row }
    }

    // MARK: - Menu and Aa beside a message card (fix after the step 8 review)

    func testMenuButtonsReachableWhileMessageCardShows() async throws {
        let (_, _, controller, _) = try await hostScreen(text: "Hello world.\n", connected: true, client: FakeAIClient(.suspend))
        let window = try XCTUnwrap(self.window)
        controller.aiController.refuseWholeDocument()
        XCTAssertEqual(controller.aiState, .message(WholeDocumentAIPolicy.refusalMessage))
        // The message is the AI sheet's now (2026-11-24): the ⋯ button stays reachable.
        try await spin { Self.element(MoreButton.accessibilityTitle, in: window) != nil }
        XCTAssertTrue(SelectionController.showsBottomButtons(phase: .hidden, aiState: .message("x")))
        XCTAssertTrue(SelectionController.showsBottomButtons(phase: .hidden, aiState: .marking([])))
        XCTAssertTrue(SelectionController.showsBottomButtons(phase: .hidden, aiState: .idle))
        XCTAssertFalse(SelectionController.showsBottomButtons(phase: .hidden, aiState: .running(.rephrase, .claude)))
        let session = AIReviewSession(action: .rephrase, changes: [], selectionRange: NSRange(location: 0, length: 1),
                                      originalSelection: "a")
        XCTAssertFalse(SelectionController.showsBottomButtons(phase: .hidden, aiState: .reviewing(session)))
        XCTAssertTrue(SelectionController.showsBottomButtons(phase: .row, aiState: .idle), "⋯ floats above the row")
        XCTAssertFalse(SelectionController.showsBottomButtons(phase: .comment, aiState: .idle))
    }

    // MARK: - The caret's row (2026-11-24: whenever the software keyboard is up)

    /// A caret with the software keyboard up raises the row (no settle wait); it goes with the
    /// keyboard. ⋯ floats above it. A selection then gets its own row once it settles, and
    /// collapsing it returns to the caret's row, not to nothing.
    func testCaretRowFollowsSoftwareKeyboard() async throws {
        try skipUnlessEnglishInterface()
        let (_, editor, controller) = try await hostScreen(text: "Hello world, this is a test.\n")
        let window = try XCTUnwrap(self.window)
        select(NSRange(location: 3, length: 0), in: editor)
        XCTAssertEqual(controller.phase, .hidden)

        postKeyboard(height: 336, in: window)
        try await spin { controller.phase == .row }
        XCTAssertEqual(controller.anchorRange, NSRange(location: 3, length: 0))
        XCTAssertTrue(controller.items.contains(.attach), "the paperclip works at a caret")
        XCTAssertFalse(controller.items.contains(.replaceWith), "Replace With… needs a selection")
        XCTAssertFalse(controller.items.contains(.anotherWord))
        // The row is the keyboard's accessory: it shows on the keyboard. ⋯ stays reachable.
        try await spin { controller.formatBar.isShowing }
        try await spin { Self.element(MoreButton.accessibilityTitle, in: window) != nil }

        // Moving the caret keeps the row; a selection gets its own row after the settle.
        select(NSRange(location: 8, length: 0), in: editor)
        try await spin { controller.anchorRange == NSRange(location: 8, length: 0) }
        XCTAssertEqual(controller.phase, .row)
        select(NSRange(location: 6, length: 5), in: editor)
        try await spin { controller.anchorRange == NSRange(location: 6, length: 5) }
        select(NSRange(location: 11, length: 0), in: editor)
        XCTAssertEqual(controller.phase, .row, "collapsing turns it into the caret's row at once")
        XCTAssertEqual(controller.anchorRange, NSRange(location: 11, length: 0))

        // The keyboard goes: so does the caret's row.
        postKeyboardHidden()
        try await spin { controller.phase == .hidden }
        try await spin { Self.element(MoreButton.accessibilityTitle, in: window) != nil }

        // Back up, then the editor resigns: no row (it is the editor's keyboard only).
        postKeyboard(height: 336, in: window)
        try await spin { controller.phase == .row }
        editor.resignFirstResponder()
        controller.editorFocusDidChange()
        try await spin { controller.phase == .hidden }
    }

    /// The caret's commands: each is ONE undo step and the row stays for the caret.
    func testCaretCommandsAreOneUndoEach() async throws {
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: false)
        let window = try XCTUnwrap(self.window)
        postKeyboard(height: 336, in: window)
        try await spin { controller.keyboardOverlap == 336 }
        let undo = try XCTUnwrap(editor.undoManager)

        func check(_ caret: Int, _ command: () -> Void, _ expected: String, caretAfter: Int,
                   file: StaticString = #filePath, line: UInt = #line) {
            editor.setDocumentText("Hello world\n")
            undo.removeAllActions()
            editor.selectedRange = NSRange(location: caret, length: 0)
            controller.showRowNow()
            XCTAssertEqual(controller.phase, .row, file: file, line: line)
            command()
            XCTAssertEqual(editor.text, expected, file: file, line: line)
            XCTAssertEqual(editor.selectedRange, NSRange(location: caretAfter, length: 0), file: file, line: line)
            XCTAssertEqual(controller.phase, .row, "the row stays for the caret", file: file, line: line)
            undo.undo()
            XCTAssertEqual(editor.text, "Hello world\n", file: file, line: line)
            XCTAssertFalse(undo.canUndo, "one button, one undo step", file: file, line: line)
        }

        // In a word: the word, the caret kept in it.
        check(8, { controller.perform(.bold) }, "Hello **world**\n", caretAfter: 10)
        check(2, { controller.perform(.italic) }, "_Hello_ world\n", caretAfter: 3)
        check(11, { controller.perform(.strikethrough) }, "Hello ~~world~~\n", caretAfter: 13)
        check(6, { controller.perform(.code) }, "Hello `world`\n", caretAfter: 7)
        // Not in a word: the Mac's paired markers, the caret between.
        check(12, { controller.perform(.bold) }, "Hello world\n****", caretAfter: 14)
        // The line: List, Blockquote, Heading.
        check(8, { controller.applyList(ordered: false) }, "- Hello world\n", caretAfter: 10)
        check(8, { controller.applyList(ordered: true) }, "1. Hello world\n", caretAfter: 11)
        check(8, { controller.perform(.blockquote) }, "> Hello world\n", caretAfter: 10)
        check(0, { controller.perform(.blockquote) }, "> Hello world\n", caretAfter: 2)

        // A second Bold in the same word removes the markers again.
        editor.setDocumentText("Hello **world**\n")
        editor.selectedRange = NSRange(location: 10, length: 0)
        controller.showRowNow()
        controller.perform(.bold)
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertEqual(editor.selectedRange, NSRange(location: 8, length: 0))

        // Heading applies to the caret's line.
        editor.setDocumentText("Hello world\n")
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 8, length: 0)
        controller.showRowNow()
        controller.setHeading(2)
        XCTAssertEqual(editor.text, "## Hello world\n")
        XCTAssertEqual(controller.phase, .row)
        undo.undo()
        XCTAssertFalse(undo.canUndo)

        // Insert Table at the caret.
        editor.setDocumentText("Hello world\n")
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 12, length: 0)
        controller.showRowNow()
        controller.perform(.insertTable)
        XCTAssertTrue(editor.text.contains("| --- |"), editor.text)
        undo.undo()
        XCTAssertEqual(editor.text, "Hello world\n")
        XCTAssertFalse(undo.canUndo)

        // Link is the Mac's: `[](https://example.com)` at the caret, the address selected.
        editor.setDocumentText("Hello world\n")
        undo.removeAllActions()
        editor.selectedRange = NSRange(location: 12, length: 0)
        controller.showRowNow()
        controller.perform(.link)
        XCTAssertEqual(editor.text, "Hello world\n[](https://example.com)")
        XCTAssertEqual(editor.selectedRange, NSRange(location: 15, length: 19))
        undo.undo()
        XCTAssertFalse(undo.canUndo)

        // Reformat Table only on a table row.
        editor.setDocumentText("| a | bb |\n|---|---|\n| ccc | d |\n")
        editor.selectedRange = NSRange(location: 2, length: 0)
        controller.showRowNow()
        XCTAssertTrue(controller.items.contains(.reformatTable))
        editor.selectedRange = NSRange(location: (editor.text as NSString).length, length: 0)
        controller.showRowNow()
        XCTAssertFalse(controller.items.contains(.reformatTable))
    }

    func testWordAndLineRanges() {
        let text = "Don't stop\r\nnow, 日本語です\n" as NSString
        XCTAssertEqual(SelectionController.wordRange(at: 2, in: text), NSRange(location: 0, length: 5), "an apostrophe stays in the word")
        XCTAssertEqual(SelectionController.wordRange(at: 5, in: text), NSRange(location: 0, length: 5), "the caret at a word's end")
        XCTAssertEqual(SelectionController.wordRange(at: 6, in: text), NSRange(location: 6, length: 4))
        XCTAssertNil(SelectionController.wordRange(at: 16, in: text), "between words")
        XCTAssertEqual(SelectionController.lineContentRange(at: 3, in: text), NSRange(location: 0, length: 10), "without its CRLF")
        XCTAssertEqual(SelectionController.lineContentRange(at: 12, in: text), NSRange(location: 12, length: 10))
        XCTAssertEqual(SelectionController.lineContentRange(at: text.length, in: text), NSRange(location: text.length, length: 0))
    }

    /// Ask with a caret opens the AI sheet for the whole document, through the shared policy;
    /// with no text there is no Ask. Replace With… and Another Word never show for a caret.
    func testCaretAskIsForTheWholeDocument() async throws {
        XCTAssertEqual(SelectionController.rowItems(aiConnected: true, selectedText: "", offersReplaceWith: true,
                                                    hasSelection: false),
                       [.askAI, .format, .list, .insertTable, .attach])
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: true)
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        editor.selectedRange = NSRange(location: 3, length: 0)
        controller.showRowNow()
        XCTAssertEqual(controller.items.first, .askAI)
        controller.perform(.askAI)
        XCTAssertTrue(controller.isShowingAISheet)
        XCTAssertEqual(controller.phase, .hidden)
        XCTAssertEqual(editor.selectedRange.length, 0, "the sheet's requests go to the whole text")

        controller.isShowingAISheet = false
        editor.setDocumentText("   \n")
        editor.selectedRange = NSRange(location: 1, length: 0)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
        XCTAssertFalse(controller.items.contains(.askAI), "nothing to send")
    }

    /// While an input method composes, the caret's row is left exactly as it is: a keyboard frame
    /// change (the candidate bar) or a selection change moves nothing, and its buttons do nothing.
    func testCaretRowStillWhileComposing() async throws {
        let (editor, controller, _) = try makeEditor("Hello world\n", connected: false)
        let window = try XCTUnwrap(self.window)
        postKeyboard(height: 336, in: window)
        try await spin { controller.keyboardOverlap == 336 }
        editor.selectedRange = NSRange(location: 12, length: 0)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
        let items = controller.items

        editor.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
        XCTAssertNotNil(editor.markedTextRange)
        controller.editorSelectionDidChange()
        controller.editorTextDidChange()
        postKeyboard(height: 380, in: window)
        try await spin { controller.keyboardOverlap == 380 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(controller.phase, .row, "the row stays as it was")
        XCTAssertEqual(controller.items, items)
        let composing = editor.text
        controller.perform(.bold)
        XCTAssertEqual(editor.text, composing, "no command runs mid-composition")
        XCTAssertNotNil(editor.markedTextRange, "the composition is not disturbed")
        editor.unmarkText()
    }

    // MARK: - Review 4 (editing flows)

    /// Another Word's Accept and Reject live in the AI sheet: it opens the sheet before it runs.
    func testAnotherWordOpensTheAISheet() throws {
        let (editor, controller, _) = try makeEditor("Hello there world\n", connected: true)
        editor.selectedRange = NSRange(location: 6, length: 5)
        controller.showRowNow()
        XCTAssertTrue(controller.replaceChoices.contains(.anotherWord), "in the Replace menu")
        controller.perform(.anotherWord)
        XCTAssertTrue(controller.isShowingAISheet, "the sheet holds the decisions")
        XCTAssertEqual(controller.phase, .hidden)
        guard case .running(.anotherWord, _) = controller.aiController.state else {
            return XCTFail("Another Word runs")
        }
        XCTAssertTrue(controller.conversation.isWorking, "the request is in the sheet's conversation")
        controller.aiController.cancel()
    }

    /// A selection made behind the AI sheet raises no row (and so no keyboard over the sheet).
    func testNoRowBehindTheAISheet() async throws {
        let (editor, controller, _) = try makeEditor("Hello there world\n", connected: true)
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        controller.isShowingAISheet = true
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .hidden, "no selection row under the sheet")
        editor.selectedRange = NSRange(location: 3, length: 0)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .hidden, "no caret row either")
        controller.isShowingAISheet = false
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
    }

    /// A selection's row goes with the keyboard, and when the editor stops being first responder.
    /// The buttons' lift and the page's keyboard room follow only the editor's own keyboard.
    func testSelectionRowGoesWithTheKeyboard() async throws {
        let (editor, controller, _) = try makeEditor("Hello there world\n", connected: false)
        let window = try XCTUnwrap(self.window)
        postKeyboard(height: 336, in: window)
        try await spin { controller.keyboardOverlap == 336 }
        XCTAssertEqual(controller.keyboard.pageOverlap, 336, "the editor's keyboard: the page makes room")
        editor.selectedRange = NSRange(location: 0, length: 5)
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
        postKeyboardHidden()
        try await spin { controller.phase == .hidden }
        XCTAssertEqual(controller.keyboard.pageOverlap, 0)

        postKeyboard(height: 336, in: window)
        try await spin { controller.keyboardOverlap == 336 }
        controller.showRowNow()
        XCTAssertEqual(controller.phase, .row)
        // Another field takes the keyboard (the AI sheet's, Files' search, History's).
        let field = UITextField(frame: CGRect(x: 0, y: 420, width: 200, height: 30))
        window.rootViewController?.view.addSubview(field)
        XCTAssertTrue(field.becomeFirstResponder())
        controller.editorFocusDidChange()
        try await spin { controller.phase == .hidden }
        XCTAssertEqual(controller.keyboard.pageOverlap, 0, "another field's keyboard never resizes the page")
        postKeyboard(height: 300, in: window)
        try await spin { controller.keyboardOverlap == 300 }
        XCTAssertEqual(controller.keyboard.pageOverlap, 0)
        XCTAssertTrue(editor.becomeFirstResponder())
        controller.editorFocusDidChange()
        // The page makes room again: at least the keyboard's frame, or the format row's measured
        // top when the row sits higher (the simulator's own keyboard carries it here).
        try await spin { controller.keyboard.pageOverlap >= 300 && controller.keyboard.pageOverlap == controller.keyboard.overlap }
        field.removeFromSuperview()
    }

    /// The bar adds the home indicator's band only with a hardware keyboard, never while the
    /// software keyboard is up (an interactive swipe-down would make it jump by 34 pt).
    func testFormatBarAddsTheHomeIndicatorOnlyWithAHardwareKeyboard() async throws {
        let (_, controller, _) = try makeEditor("Hello world\n", connected: false)
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        XCTAssertEqual(controller.formatBar.hardwareKeyboardInset, 0)
        postKeyboard(height: 84, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 84 }
        XCTAssertEqual(controller.formatBar.hardwareKeyboardInset, controller.formatBar.safeAreaInsets.bottom)
    }

    /// Check Spelling with nothing to find says so; a hit keeps the row where it is (no fresh
    /// start), so the next tap lands on the same button. A caret ↔ selection switch by the writer
    /// starts the row afresh.
    func testCheckSpellingFeedbackAndRowStaysInPlace() async throws {
        guard SpellCheckPass.language(primary: "en-US") != nil else { throw XCTSkip("no English dictionary") }
        let (editor, controller, _) = try makeEditor("The weathr was kind. The weathr again.\n", connected: false)
        postKeyboard(height: 336, in: try XCTUnwrap(window))
        try await spin { controller.keyboardOverlap == 336 }
        guard editor.spellCheckLanguage?.hasPrefix("en") == true else { throw XCTSkip("the keyboard's language is not English") }
        editor.selectedRange = NSRange(location: 0, length: 0)
        controller.showRowNow()
        let fresh = controller.rowGeneration
        controller.perform(.checkSpelling)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 4, length: 6))
        XCTAssertEqual(controller.rowGeneration, fresh, "a command's own selection keeps the row in place")
        controller.perform(.checkSpelling)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 25, length: 6))
        XCTAssertEqual(controller.rowGeneration, fresh)
        XCTAssertNil(controller.spellingNotice)

        // The writer's own switch to a caret: a fresh row.
        select(NSRange(location: 2, length: 0), in: editor)
        try await spin { controller.anchorRange == NSRange(location: 2, length: 0) }
        XCTAssertGreaterThan(controller.rowGeneration, fresh)

        editor.setDocumentText("The weather was kind.\n")
        editor.selectedRange = NSRange(location: 0, length: 0)
        controller.showRowNow()
        controller.perform(.checkSpelling)
        XCTAssertEqual(controller.spellingNotice, SelectionController.noSpellingMistakesMessage)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 0, length: 0), "nothing moved")
    }

    func testNoSpellingMistakesMessageIsLocalized() throws {
        let key = "No spelling mistakes found."
        for language in ["de", "fr", "es", "ja", "zh-Hans"] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            let value = bundle.localizedString(forKey: key, value: nil, table: nil)
            XCTAssertNotEqual(value, key, "\(language) has a translation")
        }
    }

    /// The editor's keyboard is the theme's light or dark, never the phone's (`.default`).
    func testKeyboardAppearanceFollowsTheTheme() {
        let light = LineformTextView.make(profile: .original)
        XCTAssertEqual(light.keyboardAppearance, .light)
        var quiet = ReadingProfile.original
        quiet.themeID = .quiet
        let dark = LineformTextView.make(profile: quiet)
        XCTAssertEqual(dark.keyboardAppearance, .dark)
    }

    // MARK: - Helpers

    /// A keyboard `height` pt tall at the bottom of `window`, posted where the controllers listen.
    @discardableResult
    private func postKeyboard(height: CGFloat, in window: UIWindow) -> CGRect {
        let keyboard = CGRect(x: 0, y: window.bounds.maxY - height, width: window.bounds.width, height: height)
        keyboardCenter.post(name: UIResponder.keyboardWillChangeFrameNotification, object: nil, userInfo: [
            UIResponder.keyboardFrameEndUserInfoKey: NSValue(cgRect: window.convert(keyboard, to: window.screen.coordinateSpace)),
            UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
        ])
        return keyboard
    }

    private func postKeyboardHidden() {
        keyboardCenter.post(name: UIResponder.keyboardWillHideNotification, object: nil, userInfo: [
            UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
        ])
    }

    /// What UIKit does for a writer's selection: set it, then tell the delegate.
    private func select(_ range: NSRange, in editor: LineformTextView) {
        editor.selectedRange = range
        editor.delegate?.textViewDidChangeSelection?(editor)
    }

    private func makeStore(connected: Bool) throws -> AIConnectionStore {
        let suite = "SelectionRowTests-\(UUID().uuidString)"
        suites.append(suite)
        let store = AIConnectionStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)), keychain: InMemoryAIKeychain())
        if connected { XCTAssertNil(store.connect(.claude, key: "sk-test")) }
        return store
    }

    /// An editor in a window, first responder, with a selection controller attached.
    private func makeEditor(_ text: String, connected: Bool, client: FakeAIClient = FakeAIClient(.suspend)) throws
        -> (LineformTextView, SelectionController, AIConnectionStore) {
        let store = try makeStore(connected: connected)
        let ai = AIActionController(connectionStore: store, clientFactory: { _ in client })
        let controller = SelectionController(connectionStore: { store }, aiController: ai, keyboardNotifications: keyboardCenter)
        let editor = LineformTextView.make(profile: .original)
        editor.setDocumentText(text)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        editor.frame = CGRect(x: 0, y: 0, width: 393, height: 400)
        host.view.addSubview(editor)
        window.makeKeyAndVisible()
        self.window = window
        editor.becomeFirstResponder()
        controller.attach(editor)
        return (editor, controller, store)
    }

    private func hostScreen(text: String) async throws -> (DocumentScreen, LineformTextView, SelectionController) {
        let (screen, editor, controller, _) = try await hostScreen(text: text, connected: false, client: FakeAIClient(.suspend))
        return (screen, editor, controller)
    }

    private func hostScreen(text: String, connected: Bool, client: FakeAIClient) async throws
        -> (DocumentScreen, LineformTextView, SelectionController, OpenDocument) {
        let folder = self.folder!
        let document = OpenDocument(folderProvider: { folder }, ubiquitousItems: SelectionRowTestUbiquitousItems())
        await document.prepare()
        document.edit(text)
        let suite = "SelectionRowTests-profile-\(UUID().uuidString)"
        suites.append(suite)
        let profiles = ReadingProfileStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        let settingsSuite = "SelectionRowTests-settings-\(UUID().uuidString)"
        suites.append(settingsSuite)
        let settings = AppSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: settingsSuite)))
        let store = try makeStore(connected: connected)
        let controller = SelectionController(
            connectionStore: { store },
            aiController: AIActionController(connectionStore: store, clientFactory: { _ in client }),
            keyboardNotifications: keyboardCenter
        )
        let screen = DocumentScreen(document: document, profileStore: profiles, settings: settings, selection: controller)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: screen)
        window.makeKeyAndVisible()
        self.window = window
        for _ in 0..<5 {
            try? await Task.sleep(for: .milliseconds(20))
            window.layoutIfNeeded()
        }
        let editor = try XCTUnwrap(Self.find(LineformTextView.self, in: window))
        XCTAssertTrue(editor.becomeFirstResponder())
        return (screen, editor, controller, document)
    }

    private func spin(timeout: TimeInterval = 3, until condition: () -> Bool,
                      file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("timed out", file: file, line: line)
                return
            }
            try await Task.sleep(for: .milliseconds(20))
            window?.layoutIfNeeded()
        }
    }

    static func find<T: UIView>(_ type: T.Type, in view: UIView, excluding excluded: UIView.Type? = nil) -> T? {
        if let match = view as? T, excluded.map({ !view.isKind(of: $0) }) ?? true { return match }
        for subview in view.subviews {
            if let match = find(type, in: subview, excluding: excluded) { return match }
        }
        return nil
    }

    /// The accessibility element labelled exactly `label`.
    static func element(_ label: String, in root: NSObject, depth: Int = 0) -> NSObject? {
        guard depth < 60 else { return nil }
        if root.accessibilityLabel == label, !(root is UIWindow) { return root }
        var children: [NSObject] = []
        if let view = root as? UIView { children += view.subviews }
        if let elements = root.accessibilityElements as? [NSObject] { children += elements }
        let count = root.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            for index in 0..<count {
                if let element = root.accessibilityElement(at: index) as? NSObject { children.append(element) }
            }
        }
        for child in children where child !== root {
            if let found = element(label, in: child, depth: depth + 1) { return found }
        }
        return nil
    }
}

/// Every file is local: nothing downloads, and real iCloud is never asked.
private struct SelectionRowTestUbiquitousItems: UbiquitousItemAccessing {
    func downloadState(_ url: URL) -> UbiquitousDownloadState { .current }
    func startDownloading(_ url: URL) throws {}
}
