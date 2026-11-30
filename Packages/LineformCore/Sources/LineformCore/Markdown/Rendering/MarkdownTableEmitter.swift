import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// On every run of a tab-stop table row (on screen on both apps; iPhone paper): the row's
    /// index (`NSNumber`, header = 0).
    public static let markdownTableRow = NSAttributedString.Key("lineform.markdownTableRow")
    /// iPhone paper only, on a table too wide to scale onto the page (below the floor): each
    /// column's share of the page column its wrapping stops were placed for (`[NSNumber]`,
    /// fractions of 1, from `fitColumnPercentages`).
    public static let markdownTableColumnFractions = NSAttributedString.Key("lineform.markdownTableColumnFractions")
}

/// Emits a parsed GFM table as live, selectable, theme-colored text.
///
/// On screen (Read and Preview, both apps) every table is one paragraph per row, cells joined by
/// tabs and placed by `NSTextTab`s at each column's NATURAL width (its widest cell, measured from
/// laid-out glyphs, plus a gap). A row never wraps (clipping), so every row is one line, and the
/// rows carry one `MarkdownTableLayout` the Read views draw the rules and size the sideways
/// scroll box from. No rule is an attribute: the views draw them behind the text.
///
/// On paper (`fitToWidth`) a table wider than the page column is scaled down to fit, down to
/// `paperScaleFloor`; only below that floor do its cells wrap. macOS paper keeps a native
/// `NSTextTable` (its borders are the rules: a heavier one under the header, hairlines between
/// rows, none after the last); iPhone paper uses the same tab-stop rows (`PhonePageLayout`
/// draws the rules).
enum MarkdownTableEmitter {
    /// The space after each column, before the next one starts.
    static let columnGap: CGFloat = 24
    /// Space above and below each row's line (the mockup's 8 px cell padding, shared between
    /// neighbours).
    static let rowPadding: CGFloat = 6
    /// The smallest scale paper shrinks a wide table to before its cells wrap instead.
    /// iPhone's tab-stop rows can't wrap a cell inside its own column (an overflowing cell
    /// pushes the rest of the row to later stops), so iPhone paper and slides keep shrinking a
    /// wide table to this floor before falling back to wrapping.
    #if os(macOS)
    static let paperScaleFloor: CGFloat = 0.7
    #else
    static let paperScaleFloor: CGFloat = 0.5
    #endif

    @MainActor
    static func append(
        rows: [(cells: [String], isHeader: Bool)],
        alignments: [MarkdownTableAlignment],
        numberColumns: [Bool],
        columnPercentages: [CGFloat],
        columnWidth: CGFloat,
        fitToWidth: Bool,
        cellFont: PlatformFont,
        headerFont: PlatformFont,
        resize: (PlatformFont, CGFloat) -> PlatformFont,
        baseAttributes: [NSAttributedString.Key: Any],
        theme: Theme,
        to output: NSMutableAttributedString
    ) {
        let columns = alignments.count
        guard columns > 0 else { return }
        // A number column is right-aligned; a colon alignment was already excluded.
        let shownAlignments = (0..<columns).map { column in
            column < numberColumns.count && numberColumns[column] ? .right : alignments[column]
        }

        var scale: CGFloat = 1
        var wraps = false
        if fitToWidth {
            let natural = measure(rows: rows, columns: columns, numberColumns: numberColumns,
                                  cellFont: cellFont, headerFont: headerFont, baseAttributes: baseAttributes).naturalWidth
            if natural > columnWidth, natural > 0 {
                // The gaps between columns don't shrink with the font, so only the text part is
                // scaled. Scaling the whole width left a fitted row a little too wide, and its
                // last cell wrapped onto its own line, out of step with the header.
                let gaps = columnGap * CGFloat(columns - 1)
                let text = natural - gaps
                let room = columnWidth - gaps - 2
                let ratio = text > 0 && room > 0 ? room / text : 0
                scale = max(paperScaleFloor, min(1, ratio))
                wraps = ratio < paperScaleFloor
            }
        }
        let scaledCell = scale < 1 ? resize(cellFont, cellFont.pointSize * scale) : cellFont
        let scaledHeader = scale < 1 ? resize(headerFont, headerFont.pointSize * scale) : headerFont

        #if os(macOS)
        if fitToWidth {
            appendPaperTextTable(rows: rows, columns: columns, alignments: shownAlignments, numberColumns: numberColumns,
                                 columnPercentages: wraps ? columnPercentages : nil,
                                 cellFont: scaledCell, headerFont: scaledHeader,
                                 baseAttributes: baseAttributes, theme: theme, to: output)
            return
        }
        #else
        if fitToWidth, wraps {
            appendWrappingRows(rows: rows, columns: columns, alignments: shownAlignments, numberColumns: numberColumns,
                               columnPercentages: columnPercentages, columnWidth: columnWidth,
                               cellFont: scaledCell, headerFont: scaledHeader,
                               baseAttributes: baseAttributes, to: output)
            return
        }
        #endif
        appendNaturalRows(rows: rows, columns: columns, alignments: shownAlignments, numberColumns: numberColumns,
                          cellFont: scaledCell, headerFont: scaledHeader,
                          baseAttributes: baseAttributes, to: output)
    }

    // MARK: - Natural rows (on screen; iPhone paper that fits or scales)

    @MainActor
    private static func appendNaturalRows(
        rows: [(cells: [String], isHeader: Bool)],
        columns: Int,
        alignments: [MarkdownTableAlignment],
        numberColumns: [Bool],
        cellFont: PlatformFont,
        headerFont: PlatformFont,
        baseAttributes: [NSAttributedString.Key: Any],
        to output: NSMutableAttributedString
    ) {
        let measured = measure(rows: rows, columns: columns, numberColumns: numberColumns,
                               cellFont: cellFont, headerFont: headerFont, baseAttributes: baseAttributes)
        let layout = MarkdownTableLayout(naturalWidth: measured.naturalWidth, columnStarts: measured.starts,
                                         contentWidths: measured.widths, rowCount: rows.count)
        // A left first column starts at the line's leading edge; any other first column needs a
        // leading tab to reach its own stop.
        let leading = alignments[0] == .left ? "" : "\t"
        var stops: [NSTextTab] = []
        var previous: CGFloat = -1
        for column in 0..<columns where column > 0 || !leading.isEmpty {
            let start = measured.starts[column]
            let width = measured.widths[column]
            let location: CGFloat
            switch alignments[column] {
            case .left: location = start
            case .center: location = start + width / 2
            case .right: location = start + width
            }
            let placed = max(location, previous + 1)
            stops.append(NSTextTab(textAlignment: nsAlignment(alignments[column]), location: placed))
            previous = placed
        }
        let base = (baseAttributes[.paragraphStyle] as? NSParagraphStyle) ?? NSParagraphStyle()

        for (rowIndex, row) in rows.enumerated() {
            let paragraph = mutableParagraphStyle(from: baseAttributes)
            paragraph.tabStops = stops
            paragraph.defaultTabInterval = 0
            paragraph.lineBreakMode = .byClipping
            paragraph.firstLineHeadIndent = 0
            paragraph.headIndent = 0
            paragraph.paragraphSpacingBefore = rowIndex == 0 ? base.paragraphSpacingBefore : rowPadding
            paragraph.paragraphSpacing = rowIndex == rows.count - 1 ? base.paragraphSpacing : rowPadding

            var attributes = baseAttributes
            attributes[.paragraphStyle] = paragraph
            attributes[.markdownTableRow] = NSNumber(value: rowIndex)
            attributes[.markdownTableLayout] = layout

            let line = NSMutableAttributedString(string: leading, attributes: font(attributes, row.isHeader ? headerFont : cellFont))
            for column in 0..<columns {
                if column > 0 { line.append(NSAttributedString(string: "\t", attributes: font(attributes, cellFont))) }
                let cell = column < row.cells.count ? row.cells[column] : ""
                let cellFontHere = cellFontFor(row: row, column: column, numberColumns: numberColumns,
                                               cellFont: cellFont, headerFont: headerFont)
                line.append(NSAttributedString(string: cell, attributes: font(attributes, cellFontHere)))
            }
            line.append(NSAttributedString(string: "\n", attributes: font(attributes, row.isHeader ? headerFont : cellFont)))
            output.append(line)
        }
    }

    /// Each column's widest cell and leading x, and the table's natural width.
    @MainActor
    static func measure(
        rows: [(cells: [String], isHeader: Bool)],
        columns: Int,
        numberColumns: [Bool],
        cellFont: PlatformFont,
        headerFont: PlatformFont,
        baseAttributes: [NSAttributedString.Key: Any]
    ) -> (widths: [CGFloat], starts: [CGFloat], naturalWidth: CGFloat) {
        var widths = [CGFloat](repeating: 0, count: columns)
        for row in rows {
            for column in 0..<columns {
                let cell = column < row.cells.count ? row.cells[column] : ""
                guard !cell.isEmpty else { continue }
                let fontHere = cellFontFor(row: row, column: column, numberColumns: numberColumns,
                                           cellFont: cellFont, headerFont: headerFont)
                let width = NSAttributedString(string: cell, attributes: font(baseAttributes, fontHere)).size().width
                widths[column] = max(widths[column], ceil(width))
            }
        }
        var starts: [CGFloat] = []
        var x: CGFloat = 0
        for column in 0..<columns {
            starts.append(x)
            x += widths[column] + (column < columns - 1 ? columnGap : 0)
        }
        return (widths, starts, x)
    }

    /// The header's font, or a body cell's: even-width digits in a number column.
    private static func cellFontFor(
        row: (cells: [String], isHeader: Bool),
        column: Int,
        numberColumns: [Bool],
        cellFont: PlatformFont,
        headerFont: PlatformFont
    ) -> PlatformFont {
        if row.isHeader { return headerFont }
        return column < numberColumns.count && numberColumns[column] ? tabularDigits(cellFont) : cellFont
    }

    private static func font(_ attributes: [NSAttributedString.Key: Any], _ font: PlatformFont) -> [NSAttributedString.Key: Any] {
        var copy = attributes
        copy[.font] = font
        return copy
    }

    /// `font` with even-width (tabular) digits.
    static func tabularDigits(_ font: PlatformFont) -> PlatformFont {
        #if os(macOS)
        let descriptor = font.fontDescriptor.addingAttributes([
            .featureSettings: [[
                NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
            ]],
        ])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
        #else
        let descriptor = font.fontDescriptor.addingAttributes([
            .featureSettings: [[
                UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
            ]],
        ])
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    #if os(macOS)
    // MARK: - macOS paper

    /// A native text table for paper: rules as bottom borders (the header's heavier, none under
    /// the last row), no fill, no column lines. Columns are content-sized at `cellFont`'s scale,
    /// or percentage widths that wrap when `columnPercentages` is given (below the floor).
    @MainActor
    private static func appendPaperTextTable(
        rows: [(cells: [String], isHeader: Bool)],
        columns: Int,
        alignments: [MarkdownTableAlignment],
        numberColumns: [Bool],
        columnPercentages: [CGFloat]?,
        cellFont: PlatformFont,
        headerFont: PlatformFont,
        baseAttributes: [NSAttributedString.Key: Any],
        theme: Theme,
        to output: NSMutableAttributedString
    ) {
        let textTable = NSTextTable()
        textTable.numberOfColumns = columns
        textTable.layoutAlgorithm = .automaticLayoutAlgorithm
        textTable.collapsesBorders = true
        textTable.hidesEmptyCells = false
        let measured = measure(rows: rows, columns: columns, numberColumns: numberColumns,
                               cellFont: cellFont, headerFont: headerFont, baseAttributes: baseAttributes)

        for (rowIndex, row) in rows.enumerated() {
            for column in 0..<columns {
                let block = NSTextTableBlock(table: textTable, startingRow: rowIndex, rowSpan: 1,
                                             startingColumn: column, columnSpan: 1)
                block.setWidth(0, type: .absoluteValueType, for: .border)
                let isLast = rowIndex == rows.count - 1
                if !isLast {
                    block.setWidth(row.isHeader ? ReadTableGeometry.headerRuleWidth : ReadTableGeometry.rowRuleWidth,
                                   type: .absoluteValueType, for: .border, edge: .maxY)
                    block.setBorderColor(row.isHeader ? ReadTableGeometry.headerRuleColor(theme: theme)
                                                      : ReadTableGeometry.rowRuleColor(theme: theme), for: .maxY)
                }
                block.setWidth(rowPadding, type: .absoluteValueType, for: .padding, edge: .minY)
                block.setWidth(rowPadding, type: .absoluteValueType, for: .padding, edge: .maxY)
                block.setWidth(0, type: .absoluteValueType, for: .padding, edge: .minX)
                block.setWidth(column < columns - 1 ? columnGap : 0, type: .absoluteValueType, for: .padding, edge: .maxX)
                if let columnPercentages {
                    block.setContentWidth(columnPercentages[column], type: .percentageValueType)
                } else {
                    block.setContentWidth(measured.widths[column] + 1, type: .absoluteValueType)
                }

                let paragraph = mutableParagraphStyle(from: baseAttributes)
                paragraph.textBlocks = [block]
                paragraph.alignment = nsAlignment(alignments[column])

                var attributes = baseAttributes
                attributes[.paragraphStyle] = paragraph
                attributes[.font] = cellFontFor(row: row, column: column, numberColumns: numberColumns,
                                                cellFont: cellFont, headerFont: headerFont)

                let cellText = column < row.cells.count ? row.cells[column] : ""
                output.append(NSAttributedString(string: cellText + "\n", attributes: attributes))
            }
        }
    }
    #else
    // MARK: - iPhone paper below the floor

    /// Rows whose stops sit at each column's share of the page column, so long cells wrap there.
    private static func appendWrappingRows(
        rows: [(cells: [String], isHeader: Bool)],
        columns: Int,
        alignments: [MarkdownTableAlignment],
        numberColumns: [Bool],
        columnPercentages: [CGFloat],
        columnWidth: CGFloat,
        cellFont: PlatformFont,
        headerFont: PlatformFont,
        baseAttributes: [NSAttributedString.Key: Any],
        to output: NSMutableAttributedString
    ) {
        let paragraph = mutableParagraphStyle(from: baseAttributes)
        paragraph.tabStops = percentageTabStops(alignments: alignments, columnPercentages: columnPercentages, columnWidth: columnWidth)
        let leading = alignments[0] == .left ? "" : "\t"
        let fractions = (0..<columns).map { column in
            NSNumber(value: Double(column < columnPercentages.count ? columnPercentages[column] / 100 : 0))
        }
        for (rowIndex, row) in rows.enumerated() {
            var attributes = baseAttributes
            attributes[.paragraphStyle] = paragraph
            attributes[.font] = row.isHeader ? headerFont : cellFont
            attributes[.markdownTableRow] = NSNumber(value: rowIndex)
            attributes[.markdownTableColumnFractions] = fractions
            let cells = (0..<columns).map { column in column < row.cells.count ? row.cells[column] : "" }
            output.append(NSAttributedString(string: leading + cells.joined(separator: "\t") + "\n", attributes: attributes))
        }
    }
    #endif

    /// A mutable copy of the base paragraph style (or a fresh one).
    private static func mutableParagraphStyle(from attributes: [NSAttributedString.Key: Any]) -> NSMutableParagraphStyle {
        if let base = attributes[.paragraphStyle] as? NSParagraphStyle,
           let mutable = base.mutableCopy() as? NSMutableParagraphStyle {
            return mutable
        }
        return NSMutableParagraphStyle()
    }

    private static func nsAlignment(_ alignment: MarkdownTableAlignment) -> NSTextAlignment {
        switch alignment {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }

    #if os(iOS)
    /// The old export rows' stops: one per column at the cumulative `columnPercentages ×
    /// columnWidth` (left at the column's start, center at its middle, right at its end), each past
    /// the previous one. Only paper's below-the-floor wrap uses them.
    private static func percentageTabStops(
        alignments: [MarkdownTableAlignment],
        columnPercentages: [CGFloat],
        columnWidth: CGFloat
    ) -> [NSTextTab] {
        var stops: [NSTextTab] = []
        var start: CGFloat = 0
        var previous: CGFloat = -1
        for (column, alignment) in alignments.enumerated() {
            let percentage = column < columnPercentages.count ? columnPercentages[column] : 0
            let width = max(0, percentage / 100 * columnWidth)
            let location: CGFloat
            switch alignment {
            case .left: location = start
            case .center: location = start + width / 2
            case .right: location = start + width
            }
            let placed = max(location, previous + 1)
            stops.append(NSTextTab(textAlignment: nsAlignment(alignment), location: placed))
            previous = placed
            start += width
        }
        return stops
    }
    #endif
}
