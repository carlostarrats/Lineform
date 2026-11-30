import LineformCore
import UIKit

/// The sideways scroll box over a table wider than the reading column (Read and Preview's lower
/// pane), the Mac's `ReadTableScrollBox`. The rows stay in the Read view's text (offsets, Copy,
/// Find, VoiceOver and speech see them where they are); this box sits over their exact rect with
/// an opaque page-colour background and shows the same rows at their natural width in its own
/// non-editable, selectable text view, with the rules. It scrolls only sideways, so a vertical
/// swipe on it scrolls the page. Hidden from accessibility: the table is read once.
final class ReadTableScrollBox: UIScrollView {
    let tableView: UITextView = {
        let view = UITextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.textContainer.widthTracksTextView = false
        view.textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.dataDetectorTypes = []
        view.accessibilityElementsHidden = true
        return view
    }()
    private let headerRule = CAShapeLayer()
    private let rowRules = CAShapeLayer()
    /// The table's first rendered character in the Read view's text: what the box is reused for.
    var tableLocation = NSNotFound

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = true
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        isDirectionalLockEnabled = true
        scrollsToTop = false
        accessibilityElementsHidden = true
        isAccessibilityElement = false
        addSubview(tableView)
        for layer in [headerRule, rowRules] {
            layer.fillColor = nil
            tableView.layer.insertSublayer(layer, at: 0)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ReadTableScrollBox is made in code")
    }

    /// Shows `rows` (the table's rows as rendered, without the last newline) on `theme`'s page,
    /// with the first row's glyphs `glyphOffsetY` below the box's top, as in the Read view.
    func show(rows: NSAttributedString, theme: Theme, glyphOffsetY: CGFloat) {
        backgroundColor = theme.backgroundColor
        tableView.backgroundColor = theme.backgroundColor
        if !tableView.attributedText.isEqual(to: rows) {
            tableView.attributedText = rows
        }
        let layoutManager = tableView.layoutManager
        let container = tableView.textContainer
        layoutManager.ensureLayout(for: container)
        var ownOffset: CGFloat = 0
        if layoutManager.numberOfGlyphs > 0 {
            ownOffset = layoutManager.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil).minY
        }
        let inset = max(0, glyphOffsetY - ownOffset)
        if abs(tableView.textContainerInset.top - inset) > 0.25 {
            tableView.textContainerInset = UIEdgeInsets(top: inset, left: 0, bottom: 0, right: 0)
        }
        let used = layoutManager.usedRect(for: container)
        let width = max(bounds.width, ceil(used.width))
        tableView.frame = CGRect(x: 0, y: 0, width: width, height: max(bounds.height, used.maxY + inset))
        contentSize = CGSize(width: width, height: bounds.height)

        // The rules, from the same geometry as the Read view's.
        let header = UIBezierPath()
        let hairlines = UIBezierPath()
        for table in ReadTableGeometry.tables(in: nil, textStorage: tableView.textStorage,
                                              layoutManager: layoutManager, textContainer: container) {
            ReadTableRulePaths.add(table, header: header, rows: hairlines, originX: 0, originY: inset)
        }
        headerRule.strokeColor = ReadTableGeometry.headerRuleColor(theme: theme).cgColor
        headerRule.lineWidth = ReadTableGeometry.headerRuleWidth
        headerRule.path = header.cgPath
        rowRules.strokeColor = ReadTableGeometry.rowRuleColor(theme: theme).cgColor
        rowRules.lineWidth = ReadTableGeometry.rowRuleWidth
        rowRules.path = hairlines.cgPath
    }

    /// The horizontal offset, kept across a re-render of unchanged text.
    var horizontalOffset: CGFloat {
        get { contentOffset.x }
        set {
            let maximum = max(0, contentSize.width - bounds.width)
            contentOffset = CGPoint(x: min(max(0, newValue), maximum), y: 0)
        }
    }
}

/// The rule paths, shared by the Read view (tables that fit) and the scroll box.
enum ReadTableRulePaths {
    static func add(_ table: ReadTableGeometry.Table, header: UIBezierPath, rows: UIBezierPath, originX: CGFloat, originY: CGFloat) {
        let width = table.layout.naturalWidth
        if let y = table.headerRuleY {
            header.move(to: CGPoint(x: originX, y: originY + y))
            header.addLine(to: CGPoint(x: originX + width, y: originY + y))
        }
        for y in table.rowRuleYs {
            rows.move(to: CGPoint(x: originX, y: originY + y))
            rows.addLine(to: CGPoint(x: originX + width, y: originY + y))
        }
    }
}
