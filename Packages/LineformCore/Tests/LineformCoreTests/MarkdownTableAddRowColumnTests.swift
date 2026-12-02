import XCTest
@testable import LineformCore

/// Add Row / Add Column (owner, 2026-12-02) and the dimmed table marks.
final class MarkdownTableAddRowColumnTests: XCTestCase {
    private let table = "| A   | B   |\n| --- | :-: |\n| 1   | 2   |"

    func testAddRowGoesBelowTheCaretRow() throws {
        let caret = (table as NSString).range(of: "1").location
        let edit = try XCTUnwrap(MarkdownTableEditing.addRow(in: table, selectedRange: NSRange(location: caret, length: 0)))
        XCTAssertEqual(edit.text, table + "\n|     |     |")
        XCTAssertEqual(edit.selectedRange.location, (table as NSString).length + 3)
    }

    func testAddRowFromTheHeaderGoesBelowTheDelimiter() throws {
        let edit = try XCTUnwrap(MarkdownTableEditing.addRow(in: table, selectedRange: NSRange(location: 2, length: 0)))
        XCTAssertEqual(edit.text, "| A   | B   |\n| --- | :-: |\n|     |     |\n| 1   | 2   |")
        XCTAssertEqual(edit.selectedRange.location, 28 + 2)
    }

    func testAddRowKeepsCRLF() throws {
        let crlf = table.replacingOccurrences(of: "\n", with: "\r\n")
        let edit = try XCTUnwrap(MarkdownTableEditing.addRow(in: crlf, selectedRange: NSRange(location: 2, length: 0)))
        XCTAssertFalse(edit.text.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }

    func testAddRowOutsideATableDoesNothing() {
        XCTAssertNil(MarkdownTableEditing.addRow(in: "Just prose", selectedRange: NSRange(location: 2, length: 0)))
    }

    func testAddColumnGoesRightOfTheCaretColumnAndKeepsColons() throws {
        let caret = (table as NSString).range(of: "A").location
        let edit = try XCTUnwrap(MarkdownTableEditing.addColumn(in: table, selectedRange: NSRange(location: caret, length: 0)))
        XCTAssertEqual(edit.text, "| A   |     | B   |\n| --- | --- | :-: |\n| 1   |     | 2   |")
        XCTAssertEqual(edit.selectedRange.location, 8)
    }

    func testAddColumnFromTheLastColumnAppends() throws {
        let caret = (table as NSString).range(of: "2").location
        let edit = try XCTUnwrap(MarkdownTableEditing.addColumn(in: table, selectedRange: NSRange(location: caret, length: 0)))
        XCTAssertEqual(edit.text, "| A   | B   |     |\n| --- | :-: | --- |\n| 1   | 2   |     |")
        let body = (edit.text as NSString).range(of: "| 1").location
        XCTAssertEqual(edit.selectedRange.location, body + 14)
    }

    func testAddColumnRefusesUnsafeTables() {
        let escaped = "| A | B |\n| - | - |\n| a \\| b | 2 |"
        XCTAssertNil(MarkdownTableEditing.addColumn(in: escaped, selectedRange: NSRange(location: 2, length: 0)))
        let code = "| A | B |\n| - | - |\n| `x` | 2 |"
        XCTAssertNil(MarkdownTableEditing.addColumn(in: code, selectedRange: NSRange(location: 2, length: 0)))
    }

    func testTableMarksAreDimmedOnlyOnTableLines() {
        let text = "a | b in prose\n" + table
        let marks = MarkdownRangeAnalyzer().ranges(in: text).filter { $0.kind == .tableSyntax }
        let ns = text as NSString
        let texts = marks.map { ns.substring(with: $0.range) }
        XCTAssertEqual(texts, ["|", "|", "|", "| --- | :-: |", "|", "|", "|"])
        XCTAssertTrue(marks.allSatisfy { $0.range.location >= 15 })
    }

    func testEscapedPipeIsNotDimmed() {
        let marks = MarkdownRangeAnalyzer().ranges(in: "| a \\| b |").filter { $0.kind == .tableSyntax }
        XCTAssertEqual(marks.map(\.range.location), [0, 9])
    }
}
