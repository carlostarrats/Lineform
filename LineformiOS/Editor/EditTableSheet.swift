import LineformCore
import SwiftUI
import UIKit

/// The Edit Table sheet (owner, 2026-12-27, `docs/mockups/2026-12-27-table-grid`, v2): the table
/// under the caret as a grid of cells. Write keeps the table as text; this is the other way to
/// edit it, opened from Edit Table on the writing bar.
///
/// Stock parts only: a navigation bar with Cancel and Done, cells in a two-way `ScrollView` (wide
/// tables scroll sideways, long ones down, with the system's scroll indicators), `contextMenu` for
/// the row and column actions on a long press (the same actions are VoiceOver custom actions), and
/// the system sheet with medium and large detents. A short table opens at medium, a long one at
/// large; the writer can always drag it, and typing in a cell goes to large so the keyboard never
/// covers the rows. Nothing reaches the text until Done (`SelectionController.commitTableEdit`);
/// with changes, a swipe down is held back so they can't be lost by accident.
///
/// Built for big tables (Fable round 1: a non-lazy `Grid` of 1,600 `TextField`s took 40 s to open
/// and hung on reopen). Rows are a `LazyVStack` of `LazyHStack`s, column widths are measured once
/// from the cells (and only grow while typing), and every cell is a `Text`. ONE text field — a
/// stock `UITextField` (`CellTextField`) laid over the cell being edited — does all the typing.
/// It moves from cell to cell without ever giving up the keyboard: Return swaps its text for the
/// next cell's inside the same key press, so a letter typed straight after Return lands in the
/// next cell (Fable round 2: two `TextField`s handing focus over dropped it). The row and column
/// menu is on the `Text` cells; the field covers the cell being typed in, so a long press there
/// shows just the system's text menu.
struct EditTableSheet: View {
    @State private var grid: MarkdownTableGrid
    @State private var detent: PresentationDetent
    @State private var widths: [CGFloat]
    /// The cell the text field is over.
    @State private var editing: Cell?
    /// Bumped each time the writer picks a cell (a tap, VoiceOver's activate). Return moves the
    /// field itself; SwiftUI can still hand it an older `editing` afterwards, so the field only
    /// takes a cell from SwiftUI when this changes.
    @State private var pickCount = 0
    @State private var showsChangedAlert = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    static let cellPadding: CGFloat = 10
    /// Column widths in points at the default text size. They grow with Dynamic Type, but never
    /// past most of a phone's width, so a column at the largest sizes still leaves its neighbour
    /// in view.
    static var cellMinWidth: CGFloat { min(96 * textScale, 200) }
    static var cellMaxWidth: CGFloat { max(280, min(280 * textScale, 320)) }
    private static var textScale: CGFloat { max(1, UIFont.preferredFont(forTextStyle: .body).pointSize / 17) }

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
                ScrollViewReader { scroller in
                    ScrollView([.horizontal, .vertical]) {
                        table
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                    }
                    .scrollIndicators(.visible)
                    .defaultScrollAnchor(.topLeading)
                    .onChange(of: editing) { _, cell in
                        guard let cell else { return }
                        if detent != .large { detent = .large }
                        // Return can move to a cell that isn't built yet (off screen in the lazy
                        // stacks); the field stays alive meanwhile, so nothing typed is lost.
                        withAnimation(.easeOut(duration: 0.2)) { scroller.scrollTo(cell) }
                    }
                }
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
                // At the accessibility sizes the two buttons wrapped to four lines and took the
                // rows' room; capped like a toolbar, a long press shows them large.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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
        // Widths are measured in the text size of the moment; a size change re-measures.
        .onChange(of: dynamicTypeSize) { widths = Self.columnWidths(for: grid) }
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
        .overlayPreferenceValue(EditingCellBounds.self) { anchor in
            GeometryReader { proxy in
                // One field for the whole sheet: its identity never changes while a cell is being
                // edited, whichever cell that is. Off screen it stays (invisible) and keeps the
                // keyboard until its cell scrolls back in.
                if let cell = editing {
                    let rect = anchor.map { proxy[$0] }
                    CellTextField(
                        cell: cell,
                        pickCount: pickCount,
                        text: value(at: cell),
                        isHeader: cell.row < 0,
                        accessibilityName: accessibilityName(for: cell),
                        onChange: { setValue($0, at: $1) },
                        onReturn: { from in
                            guard let next = next(after: from) else { return nil }
                            editing = next
                            return (next, value(at: next))
                        },
                        onEnd: { ended in
                            if editing == ended { editing = nil }
                        }
                    )
                    .padding(.horizontal, Self.cellPadding)
                    .frame(width: rect?.width ?? 1, height: rect?.height ?? 1)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .offset(x: rect?.minX ?? 0, y: rect?.minY ?? 0)
                    .opacity(rect == nil ? 0 : 1)
                }
            }
        }
    }

    /// Lazy both ways: a 20-column row builds only the cells on screen.
    private func row(_ row: Int) -> some View {
        LazyHStack(spacing: 1) {
            ForEach(0..<grid.columnCount, id: \.self) { column in
                cell(Cell(row: row, column: column))
            }
        }
        // The cell under the field has no accessibility element (the field stands for it), but a
        // lazy stack keeps the elements it first built and only updates their label and value: a
        // cell that switched to no element stayed listed as a button, so the edited cell was
        // listed twice (XCUITest, AXe). The row the field is in is built again whenever the field
        // moves in or out of it, or to another cell in it.
        .id(RowIdentity(row: row, editingColumn: editing?.row == row ? editing?.column : nil))
    }

    private struct RowIdentity: Hashable {
        let row: Int
        let editingColumn: Int?
    }

    private func cell(_ cell: Cell) -> some View {
        let width = widths.indices.contains(cell.column) ? widths[cell.column] : Self.cellMinWidth
        let value = self.value(at: cell)
        let actions = cellActions(for: cell)
        // A space keeps an empty cell one line tall.
        return Text(value.isEmpty ? " " : value)
            .font(cell.row < 0 ? .body.weight(.semibold) : .body)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, Self.cellPadding)
            .padding(.vertical, 10)
            .frame(width: width, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .contentShape(Rectangle())
            .onTapGesture { pick(cell) }
            .contextMenu {
                ForEach(actions) { action in
                    if action.isFirstDestructive { Divider() }
                    Button(action.title, systemImage: action.symbol, role: action.isDestructive ? .destructive : nil, action: action.run)
                        .disabled(!action.isEnabled)
                }
            }
            .anchorPreference(key: EditingCellBounds.self, value: .bounds) { editing == cell ? $0 : nil }
            .id(cell)
            .modifier(CellAccessibility(
                isUnderField: editing == cell,
                name: accessibilityName(for: cell),
                value: value,
                isHeader: cell.row < 0,
                actions: actions.filter(\.isEnabled),
                activate: { pick(cell) }
            ))
    }

    /// One accessibility element per cell, with the row and column actions; the cell under the
    /// text field has none at all, so VoiceOver finds that cell once, as the field.
    private struct CellAccessibility: ViewModifier {
        let isUnderField: Bool
        let name: String
        let value: String
        let isHeader: Bool
        let actions: [CellAction]
        let activate: () -> Void

        func body(content: Content) -> some View {
            if isUnderField {
                // Not `.accessibilityHidden(true)`: that only marks the element hidden, and it
                // stays in the tree (XCUITest and AXe still list it next to the field).
                content.accessibilityRepresentation { EmptyView() }
            } else {
                content
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(name)
                    .accessibilityValue(value)
                    .accessibilityAddTraits(isHeader ? [.isHeader, .isButton] : .isButton)
                    .accessibilityAction(.default, activate)
                    .accessibilityActions {
                        ForEach(actions) { action in
                            Button(action.title, action: action.run)
                        }
                    }
            }
        }
    }

    private func pick(_ cell: Cell) {
        editing = cell
        pickCount += 1
    }

    /// The row and column actions of one cell: the long-press menu and VoiceOver's actions.
    private struct CellAction: Identifiable {
        let title: String
        let symbol: String
        var isEnabled = true
        var isDestructive = false
        var isFirstDestructive = false
        let run: () -> Void
        var id: String { title }
    }

    private func cellActions(for cell: Cell) -> [CellAction] {
        var actions = [
            CellAction(title: String(localized: "Insert Row Above"), symbol: "arrow.up", isEnabled: cell.row >= 0) {
                editing = nil
                grid.insertRow(at: cell.row)
            },
            CellAction(title: String(localized: "Insert Row Below"), symbol: "arrow.down") {
                editing = nil
                grid.insertRow(at: cell.row + 1)
            },
            CellAction(title: String(localized: "Insert Column Left"), symbol: "arrow.left") {
                editing = nil
                grid.insertColumn(at: cell.column)
                widths = Self.columnWidths(for: grid)
            },
            CellAction(title: String(localized: "Insert Column Right"), symbol: "arrow.right") {
                editing = nil
                grid.insertColumn(at: cell.column + 1)
                widths = Self.columnWidths(for: grid)
            },
        ]
        var destructive: [CellAction] = []
        if cell.row >= 0 {
            destructive.append(CellAction(title: String(localized: "Delete Row"), symbol: "trash", isDestructive: true) {
                editing = nil
                grid.deleteRow(at: cell.row)
            })
        }
        if grid.columnCount > 1 {
            destructive.append(CellAction(title: String(localized: "Delete Column"), symbol: "trash", isDestructive: true) {
                editing = nil
                grid.deleteColumn(at: cell.column)
                widths = Self.columnWidths(for: grid)
            })
        }
        if !destructive.isEmpty {
            destructive[0] = CellAction(
                title: destructive[0].title, symbol: destructive[0].symbol, isDestructive: true,
                isFirstDestructive: true, run: destructive[0].run
            )
        }
        actions += destructive
        return actions
    }

    private func addButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 10))
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(label)
    }

    // MARK: - Cells

    private func value(at cell: Cell) -> String {
        if cell.row < 0 { return grid.headers.indices.contains(cell.column) ? grid.headers[cell.column] : "" }
        guard grid.rows.indices.contains(cell.row), grid.rows[cell.row].indices.contains(cell.column) else { return "" }
        return grid.rows[cell.row][cell.column]
    }

    private func setValue(_ value: String, at cell: Cell) {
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

    // MARK: - Column widths

    /// Each column as wide as its widest cell, between `cellMinWidth` and `cellMaxWidth` (longer
    /// text truncates in the grid and shows whole in the field). Measured once when the sheet
    /// opens and when columns change: one string measurement per cell.
    static func columnWidths(for grid: MarkdownTableGrid) -> [CGFloat] {
        let maximum = cellMaxWidth
        return (0..<grid.columnCount).map { column in
            var widest = width(of: grid.headers[column], header: true)
            for row in grid.rows where row.indices.contains(column) {
                widest = max(widest, width(of: row[column], header: false))
                if widest >= maximum { break }
            }
            return widest
        }
    }

    static func width(of text: String, header: Bool) -> CGFloat {
        guard !text.isEmpty else { return cellMinWidth }
        let measured = ceil((text as NSString).size(withAttributes: [.font: CellTextField.font(header: header)]).width)
            + cellPadding * 2 + 2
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

/// The bounds of the cell being edited, for the one text field laid over it.
private struct EditingCellBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// The Edit Table sheet's one text field: a stock `UITextField`, so Return can be handled inside
/// the key press itself. `textFieldShouldReturn` swaps in the next cell's text and keeps the
/// keyboard (returning `false`), all before the next key is delivered: nothing typed straight
/// after Return can land nowhere. A Return that confirms marked text (Japanese, Chinese input)
/// never reaches `textFieldShouldReturn`, so it never moves the cell.
///
/// The field, not SwiftUI, owns which cell it is typing into and what it shows. During a fast run
/// of Returns SwiftUI can call `updateUIView` with an `editing` from a few keys back (seen on the
/// 20-column table as the grid scrolled back to column 1); taking that cell sent the next letters
/// to the wrong place. So SwiftUI moves the field only when the writer picks a cell
/// (`pickCount` changes), and never pushes text into it: the field is the only thing that edits a
/// cell while it is up (row and column changes close it first).
struct CellTextField: UIViewRepresentable {
    let cell: EditTableSheet.Cell
    let pickCount: Int
    let text: String
    let isHeader: Bool
    let accessibilityName: String
    /// Every edit, with the cell it belongs to.
    let onChange: (String, EditTableSheet.Cell) -> Void
    /// Return in `cell`: the next cell and its text, or `nil` at the end (the keyboard goes).
    let onReturn: (EditTableSheet.Cell) -> (EditTableSheet.Cell, String)?
    /// The field lost the keyboard while on this cell.
    let onEnd: (EditTableSheet.Cell) -> Void

    static func font(header: Bool) -> UIFont {
        let body = UIFont.preferredFont(forTextStyle: .body)
        return header ? UIFont.systemFont(ofSize: body.pointSize, weight: .semibold) : body
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.returnKeyType = .next
        // As in Write (`configureForMarkdownEditing`): no silent rewrites of the writer's Markdown.
        // Autocorrect on Return swapped a cell's word for one learned earlier ("r2c1a" became
        // "r2c1u"), and smart quotes and dashes would change the characters written to the file.
        field.autocapitalizationType = .sentences
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.borderStyle = .none
        field.adjustsFontForContentSizeCategory = false
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.edited(_:)), for: .editingChanged)
        context.coordinator.cell = cell
        context.coordinator.pickCount = pickCount
        apply(to: field)
        field.text = text
        DispatchQueue.main.async { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        guard context.coordinator.update(field, from: self) else { return }
        apply(to: field)
        if !field.isFirstResponder { DispatchQueue.main.async { field.becomeFirstResponder() } }
    }

    private func apply(to field: UITextField) {
        let font = Self.font(header: isHeader)
        if field.font != font { field.font = font }
        field.textColor = .label
        field.accessibilityLabel = accessibilityName
        field.accessibilityTraits = isHeader ? [.header] : []
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: CellTextField
        var cell: EditTableSheet.Cell?
        var pickCount = 0

        init(_ parent: CellTextField) {
            self.parent = parent
        }

        /// Takes SwiftUI's latest view; `false` when that view names an older cell than the one
        /// the field is on (left behind by a run of Returns), which is then ignored.
        func update(_ field: UITextField, from view: CellTextField) -> Bool {
            parent = view
            if pickCount != view.pickCount {
                // The writer picked a cell (Return moves the field inside the key press instead).
                pickCount = view.pickCount
                cell = view.cell
                field.text = view.text
            }
            return cell == view.cell
        }

        @objc func edited(_ field: UITextField) {
            guard let cell else { return }
            parent.onChange(field.text ?? "", cell)
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            guard let cell else { return false }
            if let (next, text) = parent.onReturn(cell) {
                self.cell = next
                field.text = text
            } else {
                field.resignFirstResponder()
            }
            return false
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            guard let cell else { return }
            parent.onEnd(cell)
        }
    }
}
