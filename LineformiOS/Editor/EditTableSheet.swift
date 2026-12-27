import LineformCore
import SwiftUI

/// The Edit Table sheet (owner, 2026-12-27, `docs/mockups/2026-12-27-table-grid`, v2): the table
/// under the caret as a grid of cells. Write keeps the table as text; this is the other way to
/// edit it, opened from Edit Table on the writing bar.
///
/// Stock parts only: a navigation bar with Cancel and Done, `TextField` cells in a `Grid` inside a
/// two-way `ScrollView` (wide tables scroll sideways, long ones down, with the system's scroll
/// indicators), `contextMenu` for the row and column actions on a long press, and the system
/// sheet with medium and large detents. A short table opens at medium, a long one at large; the
/// writer can always drag it, and typing in a cell goes to large so the keyboard never covers the
/// rows. Nothing reaches the text until Done (`SelectionController.commitTableEdit`); with
/// changes, a swipe down is held back so they can't be lost by accident.
struct EditTableSheet: View {
    @State private var grid: MarkdownTableGrid
    @State private var detent: PresentationDetent
    @FocusState private var focus: Cell?
    let onCancel: () -> Void
    let onDone: (MarkdownTableGrid) -> Void

    /// A cell: `row` -1 is the header.
    struct Cell: Hashable {
        var row: Int
        var column: Int
    }

    /// Up to this many body rows the sheet opens at half height.
    static let shortTableRows = 5
    static let cellMinWidth: CGFloat = 96

    static func initialDetent(rowCount: Int) -> PresentationDetent {
        rowCount <= shortTableRows ? .medium : .large
    }

    init(grid: MarkdownTableGrid, onCancel: @escaping () -> Void, onDone: @escaping (MarkdownTableGrid) -> Void) {
        _grid = State(initialValue: grid)
        _detent = State(initialValue: Self.initialDetent(rowCount: grid.rows.count))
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
                    Button(String(localized: "Done")) { onDone(grid) }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(grid.hasChanges)
        .onChange(of: focus) { _, cell in
            if cell != nil, detent != .large { detent = .large }
        }
    }

    // MARK: - Grid

    /// Hairline rules between the cells: the separator colour showing through one-point gaps.
    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 1, verticalSpacing: 1) {
            GridRow {
                ForEach(0..<grid.columnCount, id: \.self) { column in
                    cell(Cell(row: -1, column: column))
                }
            }
            ForEach(grid.rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(0..<grid.columnCount, id: \.self) { column in
                        cell(Cell(row: row, column: column))
                    }
                }
            }
        }
        .background(Color(uiColor: .separator))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func cell(_ cell: Cell) -> some View {
        TextField("", text: text(for: cell))
            .font(cell.row < 0 ? .body.weight(.semibold) : .body)
            .focused($focus, equals: cell)
            .submitLabel(.next)
            .onSubmit { focus = next(after: cell) }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(minWidth: Self.cellMinWidth, maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .accessibilityLabel(accessibilityName(for: cell))
            .accessibilityAddTraits(cell.row < 0 ? .isHeader : [])
            .contextMenu { actions(for: cell) }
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
        }
        Button(String(localized: "Insert Column Right"), systemImage: "arrow.right") {
            grid.insertColumn(at: cell.column + 1)
        }
        Divider()
        if cell.row >= 0 {
            Button(String(localized: "Delete Row"), systemImage: "trash", role: .destructive) {
                focus = nil
                grid.deleteRow(at: cell.row)
            }
        }
        if grid.columnCount > 1 {
            Button(String(localized: "Delete Column"), systemImage: "trash", role: .destructive) {
                focus = nil
                grid.deleteColumn(at: cell.column)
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

    private func text(for cell: Cell) -> Binding<String> {
        Binding(
            get: {
                if cell.row < 0 { return grid.headers.indices.contains(cell.column) ? grid.headers[cell.column] : "" }
                guard grid.rows.indices.contains(cell.row), grid.rows[cell.row].indices.contains(cell.column) else { return "" }
                return grid.rows[cell.row][cell.column]
            },
            set: { value in
                if cell.row < 0 {
                    guard grid.headers.indices.contains(cell.column) else { return }
                    grid.headers[cell.column] = value
                } else {
                    guard grid.rows.indices.contains(cell.row), grid.rows[cell.row].indices.contains(cell.column) else { return }
                    grid.rows[cell.row][cell.column] = value
                }
            }
        )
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
