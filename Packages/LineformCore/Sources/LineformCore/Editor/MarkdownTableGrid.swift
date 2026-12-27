import Foundation

/// The iPhone's Edit Table sheet (owner, 2026-12-27, `docs/mockups/2026-12-27-table-grid`): the
/// table under the caret as a grid of cells, edited apart from the text and written back as one
/// Markdown replacement.
///
/// Pure over the text, so every decision that can touch the writer's file is testable without a
/// view. The grid reads the table that `MarkdownTableEditing.locate` finds (the renderer's own
/// definition of "a table"), but splits cells itself, on UNESCAPED pipes only, so a cell may hold
/// `|` (written back as `\|`) and a round trip never moves a cell boundary.
///
/// Safety rules, each about the writer's text:
/// - A table with a backtick anywhere is refused (`isEditable == false`), as Tidy refuses it:
///   GFM splits on a pipe inside a code span too, so rejoining would change the code.
/// - Nothing is written when no cell changed (`replacement(in:)` → `.unchanged`).
/// - Nothing is written when the table's source changed since the grid was read (a live reload
///   under the sheet): `.changedElsewhere`. The check is literal (UTF-16), never canonical
///   equivalence, so an NFC/NFD swap counts as a change.
/// - A leading BOM stays outside the replaced range; line endings follow
///   `MarkdownLineEnding.inForce`; the indent, the delimiter colons (column by column) and a
///   ragged row's extra cells are kept (the grid is as wide as the widest row).
public struct MarkdownTableGrid: Equatable, Sendable {
    /// The header row, one entry per column.
    public var headers: [String]
    /// The body rows, each exactly `columnCount` wide.
    public var rows: [[String]]
    /// One delimiter cell per column as written (`---`, `:--`, `--:`, `:-:`); new columns get
    /// `---`.
    public private(set) var delimiters: [String]

    /// The replaced range in the text the grid was read from: the whole table block, less a
    /// leading BOM, with no trailing terminator.
    public let range: NSRange
    /// The source at `range` when the grid was read.
    public let original: String
    /// `false` for a table Lineform can't write back without changing it (a backtick in it).
    public let isEditable: Bool

    private let indent: String
    private let lineEnding: String
    private let readHeaders: [String]
    private let readRows: [[String]]
    private let readDelimiters: [String]

    public var columnCount: Int { headers.count }

    /// Whether any cell, row or column differs from what was read.
    public var hasChanges: Bool {
        !Self.literallyEqual(headers, readHeaders) || rows.count != readRows.count
            || zip(rows, readRows).contains { !Self.literallyEqual($0, $1) }
            || !Self.literallyEqual(delimiters, readDelimiters)
    }

    // MARK: - Reading

    /// The table the caret at `location` is in, or `nil` outside a table (code blocks and front
    /// matter included).
    public static func read(in text: String, at location: Int) -> MarkdownTableGrid? {
        guard let region = MarkdownTableEditing.locate(in: text, at: location) else { return nil }
        let ns = text as NSString
        var range = region.range
        // A BOM at the very start stays where it is: it is not part of the table.
        while range.length > 0, ns.character(at: range.location) == 0xFEFF {
            range.location += 1
            range.length -= 1
        }
        let original = ns.substring(with: range)
        let lines = region.lineRanges.map { ns.substring(with: $0) }
        let header = cells(inLine: lines[0])
        let delimiter = cells(inLine: lines[1])
        let body = lines.dropFirst(2).map(cells(inLine:))
        let width = max(header.count, delimiter.count, body.map(\.count).max() ?? 0, 1)
        func padded(_ row: [String], with filler: String = "") -> [String] {
            row + Array(repeating: filler, count: max(0, width - row.count))
        }
        let headers = padded(header)
        let rows = body.map { padded($0) }
        let delimiters = padded(delimiter.map { $0.isEmpty ? "---" : $0 }, with: "---")
        return MarkdownTableGrid(
            headers: headers, rows: rows, delimiters: delimiters, range: range, original: original,
            isEditable: !original.contains("`"),
            indent: String(lines[0].drop(while: { $0 == "\u{FEFF}" }).prefix(while: { $0 == " " || $0 == "\t" })),
            lineEnding: MarkdownLineEnding.inForce(at: region.range.location, in: ns).text,
            readHeaders: headers, readRows: rows, readDelimiters: delimiters
        )
    }

    private init(
        headers: [String], rows: [[String]], delimiters: [String], range: NSRange, original: String,
        isEditable: Bool, indent: String, lineEnding: String,
        readHeaders: [String], readRows: [[String]], readDelimiters: [String]
    ) {
        self.headers = headers
        self.rows = rows
        self.delimiters = delimiters
        self.range = range
        self.original = original
        self.isEditable = isEditable
        self.indent = indent
        self.lineEnding = lineEnding
        self.readHeaders = readHeaders
        self.readRows = readRows
        self.readDelimiters = readDelimiters
    }

    /// One source line's cells: outer pipes dropped, split on pipes not escaped by an odd run of
    /// backslashes, each trimmed and with `\|` turned back into `|`.
    static func cells(inLine line: String) -> [String] {
        let characters = Array(line.drop(while: { $0 == "\u{FEFF}" }))
        var start = 0
        var end = characters.count
        while start < end, characters[start] == " " || characters[start] == "\t" { start += 1 }
        while end > start, characters[end - 1] == " " || characters[end - 1] == "\t" { end -= 1 }
        guard start < end else { return [] }
        func escaped(_ index: Int) -> Bool {
            var count = 0
            var cursor = index - 1
            while cursor >= 0, characters[cursor] == "\\" { count += 1; cursor -= 1 }
            return count % 2 == 1
        }
        if characters[start] == "|" { start += 1 }
        if end - 1 >= start, characters[end - 1] == "|", !escaped(end - 1) { end -= 1 }
        var cells: [String] = []
        var cellStart = start
        var index = start
        while index < end {
            if characters[index] == "|", !escaped(index) {
                cells.append(String(characters[cellStart..<index]))
                cellStart = index + 1
            }
            index += 1
        }
        cells.append(String(characters[cellStart..<max(cellStart, end)]))
        return cells.map { unescape($0.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))) }
    }

    private static func unescape(_ cell: String) -> String {
        var result = ""
        var backslashes = 0
        for character in cell {
            if character == "|", backslashes % 2 == 1 {
                result.removeLast()
            }
            result.append(character)
            backslashes = character == "\\" ? backslashes + 1 : 0
        }
        return result
    }

    /// A cell's text as written back: one line (any line break becomes a space), trimmed, every
    /// pipe escaped, so a typed `|` never splits the cell. The one text that doesn't survive
    /// exactly is a pipe typed right after a backslash (`a\|b`): it gains a backslash (`a\\|b`
    /// in the cell), still one cell and nothing lost.
    static func escape(_ cell: String) -> String {
        let oneLine = cell.components(separatedBy: CharacterSet(charactersIn: "\r\n\u{2028}\u{2029}\u{85}"))
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        var result = ""
        var backslashes = 0
        for character in oneLine {
            if character == "|" {
                // An even run (zero included) needs one backslash; an odd run needs one more to
                // stay even plus the escaping one.
                result += backslashes % 2 == 0 ? "\\" : "\\\\"
            }
            result.append(character)
            backslashes = character == "\\" ? backslashes + 1 : 0
        }
        return result
    }

    // MARK: - Editing

    public mutating func insertRow(at index: Int) {
        rows.insert(Array(repeating: "", count: columnCount), at: min(max(0, index), rows.count))
    }

    public mutating func deleteRow(at index: Int) {
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
    }

    public mutating func insertColumn(at index: Int) {
        let at = min(max(0, index), columnCount)
        headers.insert("", at: at)
        delimiters.insert("---", at: at)
        for row in rows.indices { rows[row].insert("", at: at) }
    }

    /// The last column can't go: a table needs one.
    public mutating func deleteColumn(at index: Int) {
        guard columnCount > 1, headers.indices.contains(index) else { return }
        headers.remove(at: index)
        delimiters.remove(at: index)
        for row in rows.indices where rows[row].indices.contains(index) { rows[row].remove(at: index) }
    }

    // MARK: - Writing back

    public enum WriteBack: Equatable, Sendable {
        /// No cell changed: write nothing.
        case unchanged
        /// The table's source is no longer what was read: write nothing.
        case changedElsewhere
        /// A backtick table: never written from the grid.
        case refused
        /// Replace `range` with `text`: one localized edit.
        case replace(range: NSRange, text: String)
    }

    /// What Done does to `text` (the document as it is now).
    public func writeBack(in text: String) -> WriteBack {
        guard isEditable else { return .refused }
        guard hasChanges else { return .unchanged }
        let ns = text as NSString
        guard NSMaxRange(range) <= ns.length,
              (ns.substring(with: range) as NSString).isEqual(to: original) else { return .changedElsewhere }
        return .replace(range: range, text: markdown)
    }

    /// The table as aligned Markdown, as Tidy writes it.
    public var markdown: String {
        let headerCells = headers.map(Self.escape)
        let bodyCells = rows.map { $0.map(Self.escape) }
        let widths = (0..<columnCount).map { column in
            ([headerCells] + bodyCells).reduce(3) { widest, row in
                row.indices.contains(column) ? max(widest, row[column].count) : widest
            }
        }
        var lines = [MarkdownTableEditing.row(cells: headerCells, widths: widths, indent: indent)]
        lines.append(MarkdownTableEditing.row(
            cells: widths.enumerated().map { Self.delimiterCell(original: delimiters[$0.offset], width: $0.element) },
            widths: widths, indent: indent
        ))
        lines += bodyCells.map { MarkdownTableEditing.row(cells: $0, widths: widths, indent: indent) }
        return lines.joined(separator: lineEnding)
    }

    private static func delimiterCell(original: String, width: Int) -> String {
        let leading = original.hasPrefix(":")
        let trailing = original.count > 1 && original.hasSuffix(":")
        switch (leading, trailing) {
        case (true, true): return ":" + String(repeating: "-", count: max(1, width - 2)) + ":"
        case (true, false): return ":" + String(repeating: "-", count: max(1, width - 1))
        case (false, true): return String(repeating: "-", count: max(1, width - 1)) + ":"
        case (false, false): return String(repeating: "-", count: width)
        }
    }

    /// Element-by-element UTF-16 comparison: Swift's `==` on `String` is canonical equivalence,
    /// which would call an NFD cell "unchanged" after it was retyped in NFC.
    private static func literallyEqual(_ a: [String], _ b: [String]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { ($0 as NSString).isEqual(to: $1) }
    }
}
