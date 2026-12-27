import LineformCore
import SwiftUI

/// The Edit Table sheet (owner, 2026-12-27, `docs/mockups/2026-12-27-table-grid`, v2): the table
/// under the caret as a grid of cells. Write keeps the table as text; this is the other way to
/// edit it, opened from Edit Table on the writing bar.
///
/// Stock parts only: a navigation bar with Cancel and Done, cells in a two-way `ScrollView` (wide
/// tables scroll sideways, long ones down, with the system's scroll indicators), `contextMenu` for
/// the row and column actions on a long press, and the system sheet with medium and large
/// detents. A short table opens at medium, a long one at large; the writer can always drag it,
/// and typing in a cell goes to large so the keyboard never covers the rows. Nothing reaches the
/// text until Done (`SelectionController.commitTableEdit`); with changes, a swipe down is held
/// back so they can't be lost by accident.
///
/// Built for big tables (Fable round 1: a non-lazy `Grid` of 1,600 `TextField`s took 40 s to open
/// and hung on reopen). Rows are a `LazyVStack` of `LazyHStack`s, column widths are measured once from the cells
/// (and only grow while typing), and only the cell being edited is a `TextField`; every other cell
/// is a `Text` that becomes the field when tapped. The row and column menu is on those `Text`
/// cells only, so a long press in the field being typed in shows just the system's text menu.
struct EditTableSheet: View {
    @State private var grid: MarkdownTableGrid
    @State private var detent: PresentationDetent
    @State private var widths: [CGFloat]
    /// The cell shown as a `TextField`.
    @State private var editing: Cell?
    @State private var showsChangedAlert = false
    @FocusState private var focus: Cell?
    let onCancel: () -> Void
    /// `false`: nothing was written because the table changed under the sheet; the sheet stays.
    let onDone: (MarkdownTableGrid) -> Bool

    /// A cell: `row` -1 is the header.
    struct Cell: Hashable {
        var row: Int
        var column: Int
    }

    /// Up to this many body rows the sheet opens at half height.
    static let shortTableRows = 5
    static let cellMinWidth: CGFloat = 96
    static let cellMaxWidth: CGFloat = 280
    static let cellPadding: CGFloat = 10

    static func initialDetent(rowCount: Int) -> PresentationDetent {
        rowCount <= shortTableRows ? .medium : .large
    }

    init(grid: MarkdownTableGrid, onCancel: @escaping () -> Void, onDone: @escaping (MarkdownTableGrid) -> Bool) {
        _grid = State(initialValue: grid)
        _detent = State(initialValue: Self.initialDetent(rowCount: grid.rows.count))
        _widths = State(initialValue: Self.columnWidths(for: grid))
        self.onCancel = onCancel
        self.onDone = onDone
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ScrollView([.horizontal, .vertical]) {
                    table
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                }
                .scrollIndicators(.visible)
                .defaultScrollAnchor(.topLeading)
                HStack(spacing: 10) {
                    addButton(String(localized: "+ Row"), label: String(localized: "Add Row")) {
                        grid.insertRow(at: grid.rows.count)
                    }
                    addButton(String(localized: "+ Column"), label: String(localized: "Add Column")) {
                        grid.insertColumn(at: grid.columnCount)
                        widths = Self.columnWidths(for: grid)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(String(localized: "Edit Table"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) {
                        if !onDone(grid) { showsChangedAlert = true }
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert(String(localized: "The table changed while you were editing"), isPresented: $showsChangedAlert) {
                Button(String(localized: "Copy Table")) { UIPasteboard.general.string = grid.markdown }
                Button(String(localized: "Discard Edits"), role: .destructive, action: onCancel)
                Button(String(localized: "Keep Editing"), role: .cancel) {}
            } message: {
                Text(String(localized: "Nothing was written. Copy the table to keep your edits."))
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(grid.hasChanges)
        .onChange(of: focus) { _, cell in
            if cell != nil {
                if detent != .large { detent = .large }
                return
            }
            // The keyboard went (or the field scrolled away): the cell turns back into text, with
            // its menu. On the next turn, so moving from cell to cell never passes through here.
            DispatchQueue.main.async {
                if focus == nil { editing = nil }
            }
        }
    }

    // MARK: - Grid

    /// Hairline rules between the cells: the separator colour showing through one-point gaps.
    private var table: some View {
        LazyVStack(alignment: .leading, spacing: 1) {
            row(-1)
            ForEach(grid.rows.indices, id: \.self) { index in
                row(index)
            }
        }
        .background(Color(uiColor: .separator))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Lazy both ways: a 20-column row builds only the cells on screen.
    private func row(_ row: Int) -> some View {
        LazyHStack(spacing: 1) {
            ForEach(0..<grid.columnCount, id: \.self) { column in
                cell(Cell(row: row, column: column))
            }
        }
    }

    @ViewBuilder
    private func cell(_ cell: Cell) -> some View {
        let width = widths.indices.contains(cell.column) ? widths[cell.column] : Self.cellMinWidth
        let font: Font = cell.row < 0 ? .body.weight(.semibold) : .body
        if editing == cell {
            TextField("", text: text(for: cell))
                .font(font)
                .focused($focus, equals: cell)
                .submitLabel(.next)
                .onSubmit { edit(next(after: cell)) }
                .onAppear { if focus != cell { focus = cell } }
                .modifier(CellFrame(width: width))
                .accessibilityLabel(accessibilityName(for: cell))
                .accessibilityAddTraits(cell.row < 0 ? .isHeader : [])
        } else {
            let value = self.value(at: cell)
            // A space keeps an empty cell one line tall.
            Text(value.isEmpty ? " " : value)
                .font(font)
                .lineLimit(1)
                .truncationMode(.tail)
                .modifier(CellFrame(width: width))
                .contentShape(Rectangle())
                .onTapGesture { edit(cell) }
                .contextMenu { actions(for: cell) }
                .accessibilityLabel(accessibilityName(for: cell))
                .accessibilityValue(value)
                .accessibilityAddTraits(cell.row < 0 ? [.isHeader, .isButton] : .isButton)
        }
    }

    private struct CellFrame: ViewModifier {
        let width: CGFloat
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, EditTableSheet.cellPadding)
                .padding(.vertical, 10)
                .frame(width: width, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
        }
    }

    private func edit(_ cell: Cell?) {
        editing = cell
        focus = cell
    }

    @ViewBuilder
    private func actions(for cell: Cell) -> some View {
        Button(String(localized: "Insert Row Above"), systemImage: "arrow.up") {
            grid.insertRow(at: cell.row)
        }
        .disabled(cell.row < 0)
        Button(String(localized: "Insert Row Below"), systemImage: "arrow.down") {
            grid.insertRow(at: cell.row + 1)
        }
        Button(String(localized: "Insert Column Left"), systemImage: "arrow.left") {
            grid.insertColumn(at: cell.column)
            widths = Self.columnWidths(for: grid)
        }
        Button(String(localized: "Insert Column Right"), systemImage: "arrow.right") {
            grid.insertColumn(at: cell.column + 1)
            widths = Self.columnWidths(for: grid)
        }
        Divider()
        if cell.row >= 0 {
            Button(String(localized: "Delete Row"), systemImage: "trash", role: .destructive) {
                edit(nil)
                grid.deleteRow(at: cell.row)
            }
        }
        if grid.columnCount > 1 {
            Button(String(localized: "Delete Column"), systemImage: "trash", role: .destructive) {
                edit(nil)
                grid.deleteColumn(at: cell.column)
                widths = Self.columnWidths(for: grid)
            }
        }
    }

    private func addButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 10))
        .accessibilityLabel(label)
    }

    // MARK: - Cells

    private func value(at cell: Cell) -> String {
        if cell.row < 0 { return grid.headers.indices.contains(cell.column) ? grid.headers[cell.column] : "" }
        guard grid.rows.indices.contains(cell.row), grid.rows[cell.row].indices.contains(cell.column) else { return "" }
        return grid.rows[cell.row][cell.column]
    }

    private func text(for cell: Cell) -> Binding<String> {
        Binding(
            get: { value(at: cell) },
            set: { value in
                if cell.row < 0 {
                    guard grid.headers.indices.contains(cell.column) else { return }
                    grid.headers[cell.column] = value
                } else {
                    guard grid.rows.indices.contains(cell.row), grid.rows[cell.row].indices.contains(cell.column) else { return }
                    grid.rows[cell.row][cell.column] = value
                }
                // A column only widens while typing (one measurement a keystroke), never jumps narrower.
                if widths.indices.contains(cell.column) {
                    let needed = Self.width(of: value, header: cell.row < 0)
                    if needed > widths[cell.column] { widths[cell.column] = needed }
                }
            }
        )
    }

    // MARK: - Column widths

    /// Each column as wide as its widest cell, between `cellMinWidth` and `cellMaxWidth` (longer
    /// text truncates in the grid and shows whole in the field). Measured once when the sheet
    /// opens and when columns change: one string measurement per cell.
    static func columnWidths(for grid: MarkdownTableGrid) -> [CGFloat] {
        (0..<grid.columnCount).map { column in
            var widest = width(of: grid.headers[column], header: true)
            for row in grid.rows where row.indices.contains(column) {
                widest = max(widest, width(of: row[column], header: false))
                if widest >= cellMaxWidth { break }
            }
            return widest
        }
    }

    static func width(of text: String, header: Bool) -> CGFloat {
        guard !text.isEmpty else { return cellMinWidth }
        let body = UIFont.preferredFont(forTextStyle: .body)
        let font = header ? UIFont.systemFont(ofSize: body.pointSize, weight: .semibold) : body
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width) + cellPadding * 2 + 2
        return min(max(measured, cellMinWidth), cellMaxWidth)
    }

    /// Return moves along the row, then to the next row's first cell; off the last cell it stops.
    private func next(after cell: Cell) -> Cell? {
        if cell.column + 1 < grid.columnCount { return Cell(row: cell.row, column: cell.column + 1) }
        return cell.row + 1 < grid.rows.count ? Cell(row: cell.row + 1, column: 0) : nil
    }

    /// VoiceOver hears the column's heading with each cell ("Who, row 2").
    private func accessibilityName(for cell: Cell) -> String {
        let heading = grid.headers.indices.contains(cell.column) ? grid.headers[cell.column] : ""
        let column = heading.isEmpty ? String(localized: "Column \(cell.column + 1)") : heading
        guard cell.row >= 0 else { return column }
        return String(localized: "\(column), row \(cell.row + 1)")
    }
}
