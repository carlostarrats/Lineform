import AppKit
import LineformCore

/// The sideways scroll box over a table wider than the reading column (Read and Split's
/// preview). The table's rows stay in the main text (offsets, Select All, Copy, Find, VoiceOver
/// and speech all see them where they are); this box sits over their exact rect with an opaque
/// page-colour background, so the main text's copy of the rows is covered, and shows the same
/// rows at their natural width in its own non-editable, selectable text view, with the rules.
///
/// Vertical scroll gestures pass through to the page; horizontal ones (and the system
/// scroller, shown on scroll) move the table. Hidden from accessibility: the table is read once,
/// from the main text.
final class ReadTableScrollBox: NSScrollView {
    let tableView = ReadTableBoxTextView()
    /// The table's first rendered character in the main text: what the box is reused for.
    var tableLocation = NSNotFound

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hasHorizontalScroller = true
        hasVerticalScroller = false
        autohidesScrollers = true
        scrollerStyle = .overlay
        horizontalScrollElasticity = .allowed
        verticalScrollElasticity = .none
        borderType = .noBorder
        drawsBackground = true
        documentView = tableView
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("ReadTableScrollBox is made in code")
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    /// A mostly vertical gesture scrolls the page, never the box.
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    /// Shows `rows` (the table's rows as rendered, without the last newline) on `theme`'s page,
    /// with the first row's glyphs `glyphOffsetY` below the box's top, as in the main text.
    func show(rows: NSAttributedString, theme: Theme, lineFragmentPadding: CGFloat, glyphOffsetY: CGFloat) {
        backgroundColor = theme.backgroundColor
        tableView.theme = theme
        tableView.backgroundColor = theme.backgroundColor
        tableView.textContainer?.lineFragmentPadding = lineFragmentPadding
        if tableView.textStorage?.isEqual(to: rows) != true {
            tableView.textStorage?.setAttributedString(rows)
        }
        guard let layoutManager = tableView.layoutManager, let container = tableView.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        // Line the rows up with the main text's: the same fonts and paragraph styles give the
        // same line heights; only where the first glyph sits can differ (spacing before it).
        var ownOffset: CGFloat = 0
        if layoutManager.numberOfGlyphs > 0 {
            ownOffset = layoutManager.lineFragmentUsedRect(forGlyphAt: 0, effectiveRange: nil).minY
        }
        let inset = max(0, glyphOffsetY - ownOffset)
        if abs(tableView.textContainerInset.height - inset) > 0.25 {
            tableView.textContainerInset = NSSize(width: 0, height: inset)
        }
        let used = layoutManager.usedRect(for: container)
        let width = max(contentView.bounds.width, ceil(used.width) + 2 * lineFragmentPadding)
        tableView.frame = NSRect(x: 0, y: 0, width: width, height: max(bounds.height, used.maxY + inset))
        tableView.needsDisplay = true
    }

    /// The horizontal offset, kept across a re-render of unchanged text.
    var horizontalOffset: CGFloat {
        get { contentView.bounds.minX }
        set {
            let maximum = max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
            contentView.scroll(to: NSPoint(x: min(max(0, newValue), maximum), y: 0))
            reflectScrolledClipView(contentView)
        }
    }
}

/// The box's text: the table's rows at natural width, selectable, with the rules drawn behind
/// them from the same `ReadTableGeometry` the main view uses.
final class ReadTableBoxTextView: NSTextView {
    var theme = Theme.theme(for: .original)

    convenience init() {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
        isEditable = false
        isSelectable = true
        isRichText = false
        drawsBackground = true
        isHorizontallyResizable = false
        isVerticallyResizable = false
        textContainerInset = .zero
        setAccessibilityElement(false)
    }

    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let layoutManager, let textContainer, let textStorage else { return }
        for table in ReadTableGeometry.tables(in: nil, textStorage: textStorage, layoutManager: layoutManager, textContainer: textContainer) {
            ReadTableRules.draw(table, theme: theme, originX: textContainerOrigin.x + textContainer.lineFragmentPadding,
                                originY: textContainerOrigin.y)
        }
    }

    /// Vertical gestures go to the page, through the box.
    override func scrollWheel(with event: NSEvent) {
        enclosingScrollView?.scrollWheel(with: event)
    }
}

/// The Mac's rule drawing, shared by the main Read view and the scroll box.
enum ReadTableRules {
    static func draw(_ table: ReadTableGeometry.Table, theme: Theme, originX: CGFloat, originY: CGFloat) {
        let width = table.layout.naturalWidth
        if let y = table.headerRuleY {
            ReadTableGeometry.headerRuleColor(theme: theme).setFill()
            NSRect(x: originX, y: originY + y - ReadTableGeometry.headerRuleWidth / 2,
                   width: width, height: ReadTableGeometry.headerRuleWidth).fill(using: .sourceOver)
        }
        ReadTableGeometry.rowRuleColor(theme: theme).setFill()
        for y in table.rowRuleYs {
            NSRect(x: originX, y: originY + y - ReadTableGeometry.rowRuleWidth / 2,
                   width: width, height: ReadTableGeometry.rowRuleWidth).fill(using: .sourceOver)
        }
    }
}
