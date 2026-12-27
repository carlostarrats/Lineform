import XCTest
@testable import LineformCore

/// The Edit Table sheet's grid: what it reads, and exactly what Done writes into the writer's
/// text (or that it writes nothing).
final class MarkdownTableGridTests: XCTestCase {
    private func apply(_ grid: MarkdownTableGrid, to text: String) -> String? {
        guard case let .replace(range, replacement) = grid.writeBack(in: text) else { return nil }
        return (text as NSString).replacingCharacters(in: range, with: replacement)
    }

    func testReadsCellsAndWritesOneEditBack() throws {
        let text = "Intro\n\n| Item | Who |\n|------|:---:|\n| Tent | Ana |\n| Stove | Carlos |\n\nAfter\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 30))
        XCTAssertEqual(grid.headers, ["Item", "Who"])
        XCTAssertEqual(grid.rows, [["Tent", "Ana"], ["Stove", "Carlos"]])
        XCTAssertEqual(grid.writeBack(in: text), .unchanged, "no change writes nothing")
        grid.rows[1][1] = "Ana"
        let result = try XCTUnwrap(apply(grid, to: text))
        XCTAssertEqual(result, "Intro\n\n| Item  | Who |\n| ----- | :-: |\n| Tent  | Ana |\n| Stove | Ana |\n\nAfter\n",
                       "aligned, colons kept, text around untouched")
    }

    func testNotATableOrInsideCode() {
        XCTAssertNil(MarkdownTableGrid.read(in: "Just | a pipe\n", at: 2))
        XCTAssertNil(MarkdownTableGrid.read(in: "```\n| a | b |\n| - | - |\n```\n", at: 6))
    }

    func testCRLFAndTableAtEndWithoutNewline() throws {
        let text = "Top\r\n| A | B |\r\n| - | - |\r\n| 1 | 2 |"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 8))
        grid.rows[0][0] = "one"
        XCTAssertEqual(apply(grid, to: text), "Top\r\n| A   | B   |\r\n| --- | --- |\r\n| one | 2   |")
    }

    func testLeadingBOMStaysOutside() throws {
        let text = "\u{FEFF}| A | B |\n| - | - |\n| 1 | 2 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 3))
        XCTAssertEqual(grid.headers, ["A", "B"], "the BOM is not in a cell")
        XCTAssertEqual(grid.range.location, 1)
        grid.headers[0] = "X"
        XCTAssertEqual(apply(grid, to: text), "\u{FEFF}| X   | B   |\n| --- | --- |\n| 1   | 2   |\n")
    }

    func testEscapedPipesRoundTripAndTypedPipesAreEscaped() throws {
        let text = "| Cmd | Use |\n| --- | --- |\n| a \\| b | or |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        XCTAssertEqual(grid.rows, [["a | b", "or"]], "an escaped pipe is inside the cell")
        XCTAssertEqual(grid.writeBack(in: text), .unchanged)
        grid.rows[0][1] = "x|y"
        let result = try XCTUnwrap(apply(grid, to: text))
        let reread = try XCTUnwrap(MarkdownTableGrid.read(in: result, at: 2))
        XCTAssertEqual(reread.rows, [["a | b", "x|y"]], "pipes typed in a cell stay in it")
    }

    func testBacktickTablesAreRefused() throws {
        let text = "| Code | Note |\n| --- | --- |\n| `a|b` | x |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        XCTAssertFalse(grid.isEditable)
        grid.rows[0][1] = "y"
        XCTAssertEqual(grid.writeBack(in: text), .refused)
    }

    func testRaggedRowsKeepEveryCell() throws {
        let text = "| A | B |\n| - | - |\n| 1 |\n| 2 | 3 | 4 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        XCTAssertEqual(grid.columnCount, 3, "as wide as the widest row")
        XCTAssertEqual(grid.rows, [["1", "", ""], ["2", "3", "4"]])
        grid.rows[0][1] = "x"
        XCTAssertEqual(apply(grid, to: text), "| A   | B   |     |\n| --- | --- | --- |\n| 1   | x   |     |\n| 2   | 3   | 4   |\n")
    }

    func testCJKAndNFDCellsAreKeptExactly() throws {
        let nfd = "Cafe\u{301}"
        let text = "| 名前 | Où |\n| --- | --- |\n| 東京 | \(nfd) |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        XCTAssertTrue((grid.rows[0][1] as NSString).isEqual(to: nfd), "NFD kept as written")
        grid.rows[0][0] = "大阪"
        let result = try XCTUnwrap(apply(grid, to: text))
        XCTAssertTrue(result.utf16.elementsEqual("| 名前  | Où   |\n| --- | ---- |\n| 大阪  | \(nfd) |\n".utf16), result)
        // Retyping the NFD cell as NFC is a change (literal comparison), and it is written.
        var swapped = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        swapped.rows[0][1] = "Café"
        XCTAssertTrue(swapped.hasChanges)
    }

    func testChangedUnderTheSheetWritesNothing() throws {
        let text = "| A | B |\n| - | - |\n| 1 | 2 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        grid.rows[0][0] = "9"
        XCTAssertEqual(grid.writeBack(in: "| A | B |\n| - | - |\n| 1 | 5 |\n"), .changedElsewhere)
        XCTAssertEqual(grid.writeBack(in: "| A |"), .changedElsewhere, "shorter text")
    }

    func testRowAndColumnEditsKeepColonsPerColumn() throws {
        let text = "| A | B |\n| :-- | --: |\n| 1 | 2 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        grid.insertColumn(at: 1)
        grid.headers[1] = "M"
        grid.insertRow(at: 0)
        grid.deleteRow(at: 1)
        XCTAssertEqual(apply(grid, to: text), "| A   | M   | B   |\n| :-- | --- | --: |\n|     |     |     |\n")
        grid.deleteColumn(at: 0)
        grid.deleteColumn(at: 0)
        grid.deleteColumn(at: 0)
        XCTAssertEqual(grid.columnCount, 1, "the last column stays")
    }

    func testIndentAndLineBreaksInCells() throws {
        let text = "  | A | B |\n  | - | - |\n  | 1 | 2 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 4))
        grid.rows[0][0] = "two\nlines"
        XCTAssertEqual(apply(grid, to: text), "  | A         | B   |\n  | --------- | --- |\n  | two lines | 2   |\n")
    }
}
