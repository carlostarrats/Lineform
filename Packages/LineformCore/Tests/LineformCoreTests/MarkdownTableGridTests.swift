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

    /// Fable round 1: a `|` typed into a HEADER cell used to leave a header the renderer split
    /// into one column too many — no longer a table, and Edit Table and Tidy vanished.
    func testPipeTypedInAHeaderKeepsTheTable() throws {
        let text = "| A | B |\n| - | - |\n| 1 | 2 |"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        grid.headers[0] = "a|b"
        let result = try XCTUnwrap(apply(grid, to: text))
        XCTAssertEqual(result, "| a\\|b | B   |\n| ---- | --- |\n| 1    | 2   |")
        let reread = try XCTUnwrap(MarkdownTableGrid.read(in: result, at: 2), "still a table")
        XCTAssertEqual(reread.headers, ["a|b", "B"])
        XCTAssertNotNil(MarkdownTableEditing.locate(in: result, at: 2))
        let lines = result.components(separatedBy: "\n")
        guard case .table(let table, _) = try XCTUnwrap(markdownBlocks(in: lines).first) else {
            return XCTFail("renders as a table")
        }
        XCTAssertEqual(table.headers, ["a|b", "B"])
    }

    func testEscapedPipeInAnExistingHeaderIsOneCell() throws {
        for (text, headers) in [
            ("| a \\| b | c |\n| - | - |\n| 1 | 2 |\n", ["a | b", "c"]),
            ("| a \\| b | c | d |\n| - | - | - |\n| 1 | 2 | 3 |\n", ["a | b", "c", "d"]),
        ] {
            var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
            XCTAssertEqual(grid.headers, headers, "no phantom column")
            XCTAssertEqual(grid.rows[0].count, headers.count)
            grid.rows[0][0] = "one"
            let result = try XCTUnwrap(apply(grid, to: text))
            XCTAssertTrue(result.hasPrefix("| a \\| b |"), result)
            let reread = try XCTUnwrap(MarkdownTableGrid.read(in: result, at: 2))
            XCTAssertEqual(reread.headers, headers)
            XCTAssertEqual(reread.rows[0][0], "one")
        }
    }

    func testEscapedPipeInABodyRowRendersAsOneCell() throws {
        let table = MarkdownTableParser.parse(header: "| A | B |", delimiter: "| - | - |", body: ["| a \\| b | `c\\|d` |"])
        XCTAssertEqual(table.rows, [["a | b", "`c|d`"]], "one cell each, backslash dropped (GFM)")
        XCTAssertEqual(MarkdownTableParser.cells(in: "| x \\\\| y |"), ["x \\\\", "y"], "an escaped backslash leaves the pipe a boundary")
        XCTAssertEqual(MarkdownTableParser.cells(in: "| x \\| y \\|"), ["x \\| y \\|"], "an escaped last pipe is not the outer pipe")
        let html = MarkdownHTMLRenderer.body(for: "| A | B |\n| - | - |\n| a \\| b | 2 |", generatedImage: { _ in nil })
        XCTAssertTrue(html.contains(">a | b</td>"), html)
    }

    /// Fable round 2: a cell that begins with a combining mark, ZWJ or variation selector is
    /// written with no space after its pipe, so the mark stays on the cell's text instead of
    /// joining a new space; it reads back exactly and the rows keep the same UTF-16 shape.
    func testCellStartingWithAJoiningMarkIsWrittenWithoutASpaceBeforeIt() throws {
        let text = "| A | B |\n| - | - |\n| 1 | 2 |\n"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        grid.rows[0][0] = "\u{301}x"
        grid.rows[0][1] = "\u{200D}y"
        grid.headers[1] = "\u{FE0F}z"
        let result = try XCTUnwrap(apply(grid, to: text))
        for mark in ["\u{301}", "\u{200D}", "\u{FE0F}"] {
            XCTAssertFalse((result as NSString).contains(" " + mark), "no space put before \(mark.unicodeScalars.first!.value)")
        }
        let reread = try XCTUnwrap(MarkdownTableGrid.read(in: result, at: 2))
        XCTAssertEqual(reread.headers.map { Array($0.unicodeScalars) }, [Array("A".unicodeScalars), Array("\u{FE0F}z".unicodeScalars)])
        XCTAssertEqual(reread.rows.map { $0.map { Array($0.unicodeScalars) } },
                       [[Array("\u{301}x".unicodeScalars), Array("\u{200D}y".unicodeScalars)]])
        let lengths = result.split(separator: "\n").map { ($0 as Substring).utf16.count }
        XCTAssertEqual(Set(lengths).count, 1, "every line as long as the others: \(lengths)")
        XCTAssertNotNil(MarkdownTableEditing.locate(in: result, at: 2), "still a table")
    }

    /// Fable round 2: + Row and Tab off the last cell padded a `\|` table one short per escaped
    /// pipe (widths were measured on the cells as read, without their backslashes).
    func testNewRowOnAnEscapedPipeTableIsPaddedToTheWrittenWidth() throws {
        let text = "| a \\| b \\| c | d   |\n| ----------- | --- |\n| x           | y   |"
        let edit = try XCTUnwrap(MarkdownTableEditing.addRow(in: text, selectedRange: NSRange(location: 2, length: 0)))
        let lines = edit.text.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines.map { ($0 as NSString).length }, Array(repeating: (lines[0] as NSString).length, count: 4),
                       "the new row lines up with the written rows: \(lines)")

        let atEnd = (text as NSString).length - 2
        guard case let .appendRow(insertion, at, _)? = MarkdownTableEditing.tabTarget(
            in: text, selectedRange: NSRange(location: atEnd, length: 0), forward: true
        ) else { return XCTFail("Tab off the last cell appends a row") }
        XCTAssertEqual(at, (text as NSString).length)
        XCTAssertEqual((insertion as NSString).length - 1, (lines[0] as NSString).length)
    }

    /// Fable round 3: `escape` walked Characters, so `|` + U+0301 got no backslash while the
    /// splitter (scalars) still cut there: Done turned a 2-cell row into 3 and Tidy then dropped
    /// a cell. The exact case, then a property run: random cells drawn from pipes, backslashes,
    /// combining marks, ZWJ, VS16, CJK and emoji survive write → read, and Tidy on the written
    /// table changes nothing.
    func testPipeBeforeACombiningMarkStaysInItsCell() throws {
        let text = "| A | B |\n| - | - |\n| 1 | 2 |"
        var grid = try XCTUnwrap(MarkdownTableGrid.read(in: text, at: 2))
        grid.rows[0][0] = "|\u{301}a"
        let result = try XCTUnwrap(apply(grid, to: text))
        let reread = try XCTUnwrap(MarkdownTableGrid.read(in: result, at: 2))
        XCTAssertEqual(reread.rows.map { $0.map { Array($0.unicodeScalars) } },
                       [[Array("|\u{301}a".unicodeScalars), Array("2".unicodeScalars)]])
        XCTAssertNil(MarkdownTableEditing.reformat(in: result, selectedRange: NSRange(location: 2, length: 0)),
                     "Tidy refuses a table holding \\| (even with a mark after the pipe)")
    }

    func testRandomCellsSurviveWriteReadAndTidy() throws {
        let alphabet: [String] = ["|", "|", "\\", "\\", "\u{301}", "\u{200D}", "\u{FE0F}", "中", "表",
                                  "😀", "👩", "a", "b", "-", ":"]
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) % UInt64(bound))
        }
        func randomCell() -> String { (0..<next(7)).map { _ in alphabet[next(alphabet.count)] }.joined() }
        /// What a cell reads back as: a pipe after an ODD backslash run can't be written exactly
        /// (`escape` keeps it in the cell by adding one backslash); everything else is exact.
        func expected(_ cell: String) -> [Unicode.Scalar] {
            var out: [Unicode.Scalar] = []
            var run = 0
            for scalar in cell.unicodeScalars {
                if scalar == "|", run % 2 == 1 { out.append("\\") }
                out.append(scalar)
                run = scalar == "\\" ? run + 1 : 0
            }
            return out
        }
        for trial in 0..<400 {
            let columns = 1 + next(3)
            let bodyRows = 1 + next(3)
            let base = "| " + Array(repeating: "H", count: columns).joined(separator: " | ") + " |\n|"
                + String(repeating: " - |", count: columns) + "\n"
                + Array(repeating: "| " + Array(repeating: "x", count: columns).joined(separator: " | ") + " |",
                        count: bodyRows).joined(separator: "\n")
            var grid = try XCTUnwrap(MarkdownTableGrid.read(in: base, at: 2))
            grid.headers = (0..<columns).map { _ in "H" + randomCell() }
            grid.rows = (0..<bodyRows).map { _ in (0..<columns).map { _ in randomCell() } }
            let written = try XCTUnwrap(apply(grid, to: base), "trial \(trial)")
            let reread = try XCTUnwrap(MarkdownTableGrid.read(in: written, at: 2), "trial \(trial): \(written)")
            XCTAssertEqual(reread.headers.map { Array($0.unicodeScalars) }, grid.headers.map(expected),
                           "trial \(trial): \(written)")
            XCTAssertEqual(reread.rows.map { $0.map { Array($0.unicodeScalars) } }, grid.rows.map { $0.map(expected) },
                           "trial \(trial): \(written)")
            if let tidied = MarkdownTableEditing.reformat(in: written, selectedRange: NSRange(location: 2, length: 0)) {
                XCTAssertTrue((tidied.text as NSString).isEqual(to: written), "trial \(trial): Tidy changed\n\(written)\n\(tidied.text)")
            }
        }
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
