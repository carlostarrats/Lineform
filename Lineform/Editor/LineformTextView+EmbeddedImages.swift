import AppKit
import LineformCore

// Embedded pictures in Write (spec `docs/superpowers/specs/2026-11-30-embedded-images-design.md`).
//
// - **The chip.** A base64 `data:image` destination is FOLDED: its glyphs are hidden in layout
//   (TextKit 1 glyph generation, `EmbeddedImageFoldLayout`) and one control glyph takes the chip's
//   width, so a definition line is one line tall. The chip is drawn in `drawBackground`. Display
//   only, like the change marks: the text storage, the file, undo, copy and Find keep every
//   character.
// - **The caret** never lands inside a fold (`foldSnappedSelection`), Backspace after / Delete
//   before a chip removes the fold's `removalRange` as ONE undo step through the normal edit path,
//   and an edit that would cut a fold is refused.
// - **The state pill** ("Linked ▾" / "Embedded ▾") floats at the end of an own-line picture's line
//   while the caret is on it or the pointer hovers it. Its one-item menu (also on right-click,
//   Format ▸ Image and an accessibility action) embeds the picture in the note or saves it as a
//   file and links it, each ONE undo step.

// MARK: - Layout

/// The Write editor's layout manager. It keeps the fold index current from `processEditing` (the
/// text storage's own edit values, so an edit rescans only the lines it touches) and re-generates
/// glyphs only for folds that changed.
final class LineformEditorLayoutManager: NSLayoutManager {
    let foldLayout = EmbeddedImageFoldLayout()

    override init() {
        super.init()
        delegate = foldLayout
        typesetter = EmbeddedImageFoldTypesetter(foldLayout: foldLayout)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        delegate = foldLayout
        typesetter = EmbeddedImageFoldTypesetter(foldLayout: foldLayout)
    }

    override func processEditing(
        for textStorage: NSTextStorage,
        edited editMask: NSTextStorageEditActions,
        range newCharRange: NSRange,
        changeInLength delta: Int,
        invalidatedRange invalidatedCharRange: NSRange
    ) {
        var changed: [NSRange] = []
        if editMask.contains(.editedCharacters) {
            let text = textStorage.string as NSString
            changed = foldLayout.textDidChange(editedRange: newCharRange, changeInLength: delta, text: text)
            // The front matter's one-line fold: re-read only for an edit near the top.
            if let block = foldLayout.frontMatter.textDidChange(editedRange: newCharRange, changeInLength: delta, text: text) {
                changed.append(block)
            }
        }
        super.processEditing(
            for: textStorage, edited: editMask, range: newCharRange,
            changeInLength: delta, invalidatedRange: invalidatedCharRange
        )
        for range in changed {
            invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
            invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        for part in visibleParts(of: glyphsToShow) { super.drawGlyphs(forGlyphRange: part, at: origin) }
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        for part in visibleParts(of: glyphsToShow) { super.drawBackground(forGlyphRange: part, at: origin) }
    }

    /// `range` minus the hidden glyphs (all but the chip's) of every big fold in it: they sit on the
    /// chip's row between the chip and the rest of the document in glyph order, so every redraw of
    /// that row would otherwise walk them all.
    func visibleParts(of range: NSRange) -> [NSRange] {
        guard range.length > 0, !foldLayout.index.folds.isEmpty else { return [range] }
        let characters = characterRange(forGlyphRange: range, actualGlyphRange: nil)
        var parts: [NSRange] = []
        var start = range.location
        for fold in foldLayout.folds(intersecting: characters) where fold.foldRange.length > EmbeddedImageFoldLayout.payloadChunk {
            let hidden = NSRange(location: fold.foldRange.location + 1, length: fold.foldRange.length - 1)
            let glyphs = glyphRange(forCharacterRange: hidden, actualCharacterRange: nil)
            let cut = NSIntersectionRange(glyphs, NSRange(location: start, length: NSMaxRange(range) - start))
            guard cut.length > 0 else { continue }
            if cut.location > start { parts.append(NSRange(location: start, length: cut.location - start)) }
            start = NSMaxRange(cut)
        }
        if start < NSMaxRange(range) { parts.append(NSRange(location: start, length: NSMaxRange(range) - start)) }
        return parts
    }

    /// The chip's size changed (a typography change): lay every fold out again.
    func invalidateAllFolds() {
        let length = textStorage?.length ?? 0
        for fold in foldLayout.index.folds {
            let range = NSIntersectionRange(fold.foldRange, NSRange(location: 0, length: length))
            guard range.length > 0 else { continue }
            invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
    }
}

/// Answers a fold's hidden characters itself. The system typesetter asks the layout manager's
/// delegate once per control glyph, behind a weak load and a lock, which on a multi-megabyte
/// payload is a large share of the note's layout. Other characters go to the system rules.
final class EmbeddedImageFoldTypesetter: NSATSTypesetter {
    /// Strong: the layout manager owns both and the fold layout holds neither, so there is no
    /// cycle, and a weak load per control glyph is what this class exists to avoid.
    private let foldLayout: EmbeddedImageFoldLayout?

    init(foldLayout: EmbeddedImageFoldLayout) {
        self.foldLayout = foldLayout
        super.init()
    }

    /// A layout started inside another (a frame change mid-layout re-enters layout) finds the
    /// typesetter busy, and AppKit makes a fresh one of the same class with `init()`. That one
    /// has no fold layout and answers through the system rules, which ask the layout manager's
    /// delegate (`EmbeddedImageFoldLayout`) instead: the same answers, more slowly. Without this
    /// initializer the app crashed (2026-12-27, a font-size change on a 1 MB note).
    override init() {
        foldLayout = nil
        super.init()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func actionForControlCharacter(at charIndex: Int) -> NSTypesetterControlCharacterAction {
        guard let fold = foldLayout?.cachedFoldRange(containing: charIndex) else {
            return super.actionForControlCharacter(at: charIndex)
        }
        if fold.location == charIndex { return .whitespaceAction }
        return EmbeddedImageFoldLayout.isPayloadBreak(charIndex, in: fold) ? .lineBreakAction : .whitespaceAction
    }
}

/// The fold index plus the glyph rules that hide each fold: its first character becomes a control
/// glyph laid out as whitespace the chip's width. A small payload's other glyphs are null; a big
/// one's (see `payloadChunk`) are zero-width whitespace control glyphs cut by hidden line breaks.
final class EmbeddedImageFoldLayout: NSObject, NSLayoutManagerDelegate {
    private(set) var index = EmbeddedImageFoldIndex()
    /// The editor's body size; the chip is drawn a little smaller.
    var bodyFontSize: CGFloat = 16 {
        didSet { if bodyFontSize != oldValue { chipWidths.removeAll() } }
    }
    /// Styled Write's empty lines (`MarkdownWriteLayout.emptyLineHeight`), set at layout time,
    /// never as a paragraph style (see `WriteEmptyLineLayout`). nil leaves empty lines alone.
    var emptyLineHeight: CGFloat?
    /// The front matter's one-line fold (`WriteFrontMatterFold`) and its line's height.
    var frontMatter = WriteFrontMatterFold()
    var bodyLineHeight: CGFloat = 22
    /// A selection the app is setting (`LineformTextView.performAsAppSelection`).
    var isSettingAppSelection = false
    /// The caret a click opening the front matter put in place, kept until the click's mouse up.
    var caretOpenedByClick: Int?
    private var chipWidths: [String: CGFloat] = [:]
    /// Where each BIG fold's chip row was laid out (keyed by the fold's start), so the payload's
    /// later line fragments can sit on that same row. Written while laying out the chip's
    /// fragment, which always comes before them.
    private var chipRows: [Int: (row: NSRect, chipEnd: CGFloat)] = [:]

    /// A payload's null glyphs all on ONE line fragment cost the typesetter quadratic time (a 6 MB
    /// picture: 1.3 s a keystroke on the Mac). A payload longer than this is made of zero-width
    /// control glyphs cut into fragments by hidden line breaks (TextKit also cuts them at about
    /// 1,000 glyphs on its own), all laid on the chip's row; `LineformEditorLayoutManager` never
    /// draws them. Null glyphs with only the breaks as control glyphs were measured too: 1.15 s
    /// for 10 keystrokes, so the hidden glyphs stay control glyphs, as on the iPhone.
    static let payloadChunk = 2048

    /// Whether the fold's character at `character` (not its start) is a hidden line break.
    static func isPayloadBreak(_ character: Int, in fold: NSRange) -> Bool {
        guard fold.length > payloadChunk, character > fold.location else { return false }
        return (character - fold.location) % payloadChunk == 0 || character == NSMaxRange(fold) - 1
    }

    // MARK: Index

    /// Applies one storage edit to the index; returns the ranges (new text) whose glyphs must be
    /// generated again because a fold appeared, went, or changed there.
    /// The last fold range a layout callback hit: TextKit asks about a payload's glyphs in order,
    /// millions of times for a big picture, so most asks land in the same fold.
    private var lastFoldRange: NSRange?

    func cachedFoldRange(containing location: Int) -> NSRange? {
        if let last = lastFoldRange, NSLocationInRange(location, last) { return last }
        let range = index.foldRange(containing: location)
        if range != nil { lastFoldRange = range }
        return range
    }

    func textDidChange(editedRange: NSRange, changeInLength delta: Int, text: NSString) -> [NSRange] {
        lastFoldRange = nil
        let old = index.folds
        index.apply(editedRange: editedRange, changeInLength: delta, text: text)
        if !chipRows.isEmpty {
            // Keep the recorded rows on their folds' new starts; a fold the edit touched is laid
            // out again (its chip fragment first) before anything reads it.
            let oldEditEnd = NSMaxRange(editedRange) - delta
            var shifted: [Int: (row: NSRect, chipEnd: CGFloat)] = [:]
            for (start, row) in chipRows {
                if start < editedRange.location { shifted[start] = row }
                else if start >= oldEditEnd { shifted[start + delta] = row }
            }
            chipRows = shifted
        }
        guard !old.isEmpty || !index.folds.isEmpty else { return [] }
        return Self.changedFoldRanges(
            old: old.map(FoldKey.init), new: index.folds.map(FoldKey.init),
            editedRange: editedRange, changeInLength: delta, textLength: text.length
        )
    }

    struct FoldKey: Hashable {
        var range: NSRange
        var chip: String
        init(range: NSRange, chip: String) {
            self.range = range
            self.chip = chip
        }
        init(_ fold: EmbeddedImageFold) {
            range = fold.foldRange
            chip = fold.chipText(fallbackName: "")
        }
        static func == (a: FoldKey, b: FoldKey) -> Bool { NSEqualRanges(a.range, b.range) && a.chip == b.chip }
        func hash(into hasher: inout Hasher) {
            hasher.combine(range.location)
            hasher.combine(range.length)
            hasher.combine(chip)
        }
    }

    /// Folds present on one side of an edit but not the other, in NEW-text coordinates. Old folds
    /// after the edit are shifted by the delta; one the edit overlapped maps to the edited span.
    static func changedFoldRanges(
        old: [FoldKey], new: [FoldKey], editedRange: NSRange, changeInLength delta: Int, textLength: Int
    ) -> [NSRange] {
        let oldEditEnd = NSMaxRange(editedRange) - delta
        var mapped = Set<FoldKey>()
        var overlapped: [NSRange] = []
        for fold in old {
            if NSMaxRange(fold.range) <= editedRange.location {
                mapped.insert(fold)
            } else if fold.range.location >= oldEditEnd {
                mapped.insert(FoldKey(range: NSRange(location: fold.range.location + delta, length: fold.range.length), chip: fold.chip))
            } else {
                let start = min(fold.range.location, editedRange.location)
                let end = max(NSMaxRange(editedRange), NSMaxRange(fold.range) + delta)
                overlapped.append(NSRange(location: start, length: max(0, end - start)))
            }
        }
        let newSet = Set(new)
        var result = overlapped
        for fold in new where !mapped.contains(fold) { result.append(fold.range) }
        for fold in mapped where !newSet.contains(fold) { result.append(fold.range) }
        let whole = NSRange(location: 0, length: textLength)
        return result.compactMap { range in
            let clamped = NSIntersectionRange(range, whole)
            return clamped.length > 0 ? clamped : nil
        }
    }

    /// Index of the first fold whose hidden range ends after `location`.
    private func firstFold(endingAfter location: Int) -> Int {
        let folds = index.folds
        var low = 0
        var high = folds.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(folds[mid].foldRange) <= location { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// The fold whose hidden range strictly contains `location` (its start is outside: the caret
    /// may sit just before a chip).
    func fold(strictlyContaining location: Int) -> EmbeddedImageFold? {
        guard let fold = index.fold(containing: location), location > fold.foldRange.location else { return nil }
        return fold
    }

    /// The fold whose hidden range ends exactly at `location`.
    func fold(endingAt location: Int) -> EmbeddedImageFold? {
        guard location > 0, let fold = index.fold(containing: location - 1),
              NSMaxRange(fold.foldRange) == location else { return nil }
        return fold
    }

    /// The fold whose hidden range starts exactly at `location`.
    func fold(startingAt location: Int) -> EmbeddedImageFold? {
        // Range first: this runs for every hidden glyph, and only the chip's needs the fold.
        guard cachedFoldRange(containing: location)?.location == location,
              let fold = index.fold(containing: location) else { return nil }
        return fold
    }

    func folds(intersecting range: NSRange) -> ArraySlice<EmbeddedImageFold> {
        let folds = index.folds
        var start = firstFold(endingAfter: range.location)
        var end = start
        while end < folds.count, folds[end].foldRange.location < NSMaxRange(range) { end += 1 }
        start = min(start, end)
        return folds[start..<end]
    }

    // MARK: Chip metrics

    static var fallbackName: String { String(localized: "Image") }

    var chipFont: NSFont {
        NSFont.systemFont(ofSize: max(10, (bodyFontSize * 0.78).rounded()), weight: .medium)
    }

    static let chipLeading: CGFloat = 7
    static let chipTrailing: CGFloat = 9
    static let chipGap: CGFloat = 5
    /// Space kept between the chip and the source characters either side.
    static let chipMargin: CGFloat = 3

    func chipText(for fold: EmbeddedImageFold) -> String {
        fold.chipText(fallbackName: Self.fallbackName)
    }

    /// The width the fold's control glyph takes: the capsule plus a margin either side.
    func boxWidth(for fold: EmbeddedImageFold) -> CGFloat {
        let text = chipText(for: fold)
        if let cached = chipWidths[text] { return cached }
        let font = chipFont
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let width = Self.chipMargin * 2 + Self.chipLeading + iconSize + Self.chipGap + textWidth + Self.chipTrailing
        chipWidths[text] = width
        return width
    }

    var iconSize: CGFloat { chipFont.pointSize + 1 }

    var chipHeight: CGFloat {
        let font = chipFont
        return ceil(font.ascender - font.descender) + 6
    }

    // MARK: NSLayoutManagerDelegate

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        let count = glyphRange.length
        guard count > 0 else { return 0 }
        let first = charIndexes[0]
        let last = charIndexes[count - 1]
        let frontMatterBatch = frontMatter.folded.map { first < NSMaxRange($0) } ?? false
        let hits = index.folds.isEmpty ? [] : folds(intersecting: NSRange(location: first, length: last - first + 1))
        guard frontMatterBatch || !hits.isEmpty else { return 0 }
        let properties = UnsafeMutablePointer<NSLayoutManager.GlyphProperty>.allocate(capacity: count)
        defer { properties.deallocate() }
        properties.initialize(from: props, count: count)
        // The folded front matter first: null glyphs for all but its line endings (layout only);
        // a batch reaching past it goes on through the picture rules.
        var changed = false
        if frontMatterBatch, let storage = layoutManager.textStorage {
            changed = frontMatter.nullGlyphProperties(properties, characterIndexes: charIndexes, count: count, text: storage.string as NSString)
        }
        var cursor = hits.startIndex
        for i in 0..<count where !hits.isEmpty {
            let character = charIndexes[i]
            var property = properties[i]
            while cursor < hits.endIndex, character >= NSMaxRange(hits[cursor].foldRange) { cursor += 1 }
            if cursor < hits.endIndex, character >= hits[cursor].foldRange.location {
                let fold = hits[cursor].foldRange
                property = character == fold.location || fold.length > Self.payloadChunk ? .controlCharacter : .null
            }
            properties[i] = property
        }
        guard changed || !hits.isEmpty else { return 0 }
        layoutManager.setGlyphs(glyphs, properties: properties, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        return count
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt charIndex: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        guard let fold = cachedFoldRange(containing: charIndex) else { return action }
        if fold.location == charIndex { return .whitespace }
        // A big payload's other glyphs are whitespace with a ZERO-width box (below), not
        // `.zeroAdvancement`: on the Mac that action still advances ~0.5 pt a glyph, which wrapped
        // the payload over hundreds of fragments and pushed the text and caret after the chip
        // ~500 pt right (TextKit keeps the last hidden chunk in the same fragment as the line
        // terminator after the fold).
        return Self.isPayloadBreak(charIndex, in: fold) ? .lineBreak : .whitespace
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        boundingBoxForControlGlyphAt glyphIndex: Int,
        for textContainer: NSTextContainer,
        proposedLineFragment proposedRect: NSRect,
        glyphPosition: NSPoint,
        characterIndex charIndex: Int
    ) -> NSRect {
        guard let fold = fold(startingAt: charIndex) else {
            return NSRect(x: glyphPosition.x, y: 0, width: 0, height: proposedRect.height)
        }
        // Never wider than the line: a long label on a narrow column still fits one line.
        let available = max(0, proposedRect.maxX - glyphPosition.x)
        let width = available > 0 ? min(boxWidth(for: fold), max(available, 40)) : boxWidth(for: fold)
        if fold.foldRange.length > Self.payloadChunk {
            chipRows[charIndex] = (proposedRect, proposedRect.minX + glyphPosition.x + width)
        }
        return NSRect(x: glyphPosition.x, y: 0, width: width, height: proposedRect.height)
    }

    /// A big payload's later fragments (see `payloadChunk`) go on the chip's row with nothing
    /// used, and the fragment after the payload continues right after the chip, so the line stays
    /// one line tall and the caret after the fold sits beside the chip.
    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        if frontMatter.collapse(layoutManager, glyphRange: glyphRange, bodyLineHeight: bodyLineHeight,
                                rect: lineFragmentRect, used: lineFragmentUsedRect, baseline: baselineOffset) {
            return true
        }
        if let height = emptyLineHeight, WriteEmptyLineLayout.shrink(layoutManager, glyphRange: glyphRange, to: height,
                                                                     rect: lineFragmentRect, used: lineFragmentUsedRect, baseline: baselineOffset) {
            return true
        }
        guard glyphRange.length > 0, !chipRows.isEmpty else { return false }
        let character = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        // The chip's own fragment: remember its final row.
        let lastCharacter = layoutManager.characterIndexForGlyph(at: NSMaxRange(glyphRange) - 1)
        for start in chipRows.keys where start >= character && start <= lastCharacter {
            chipRows[start]?.row = lineFragmentRect.pointee
        }
        // The fold this fragment continues: one containing its first character (not at its
        // start), or one ending right before it.
        let fold: NSRange
        if let containing = index.fold(containing: character)?.foldRange, containing.location < character {
            fold = containing
        } else if character > 0, let before = index.fold(containing: character - 1)?.foldRange, NSMaxRange(before) == character {
            fold = before
        } else {
            return false
        }
        guard fold.length > Self.payloadChunk, let chip = chipRows[fold.location] else { return false }
        // A fragment that reaches past the fold (TextKit keeps a line terminator right after the
        // last hidden break in the same fragment) is the continuation: its hidden glyphs have no
        // advance, so its text and the caret start right after the chip.
        if lastCharacter < NSMaxRange(fold) {
            lineFragmentRect.pointee = chip.row
            lineFragmentUsedRect.pointee = NSRect(x: chip.chipEnd, y: chip.row.minY, width: 0, height: chip.row.height)
        } else {
            let used = lineFragmentUsedRect.pointee
            lineFragmentRect.pointee = NSRect(x: chip.chipEnd, y: chip.row.minY,
                                              width: max(1, chip.row.maxX - chip.chipEnd), height: chip.row.height)
            lineFragmentUsedRect.pointee = NSRect(x: chip.chipEnd, y: chip.row.minY, width: used.width, height: chip.row.height)
        }
        return true
    }
}

// MARK: - Chip and pill look

/// Theme-derived inks for the chip and the pill: a faint fill of the theme ink, a hairline, and a
/// secondary ink that reaches AA on the fill (`Theme.readableInk`).
struct EmbeddedImageChipPalette {
    let fill: NSColor
    let line: NSColor
    let ink: NSColor

    init(theme: Theme) {
        let dark = theme.usesDarkChrome
        fill = theme.textColor.withAlphaComponent(dark ? 0.10 : 0.06)
        line = theme.hairline(alpha: dark ? 0.18 : 0.14)
        let page = theme.backgroundColor.usingColorSpace(.sRGB) ?? theme.backgroundColor
        let tint = theme.textColor.usingColorSpace(.sRGB) ?? theme.textColor
        let a = dark ? 0.10 : 0.06
        let surface = NSColor(
            srgbRed: page.redComponent + (tint.redComponent - page.redComponent) * a,
            green: page.greenComponent + (tint.greenComponent - page.greenComponent) * a,
            blue: page.blueComponent + (tint.blueComponent - page.blueComponent) * a,
            alpha: 1
        )
        let alpha = Theme.increasedContrastAlpha(0.66, increased: theme.increasesContrast)
        ink = theme.readableInk(theme.textColor.withAlphaComponent(alpha), on: surface)
    }

    static func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }

    /// One capsule: fill, hairline, symbol, title (and an optional small disclosure triangle).
    func drawCapsule(in rect: NSRect, symbolName: String, title: String, font: NSFont, leading: CGFloat, iconSize: CGFloat, gap: CGFloat, disclosure: Bool) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: rect.height / 2, yRadius: rect.height / 2)
        fill.setFill()
        path.fill()
        line.setStroke()
        path.lineWidth = 1
        path.stroke()
        var x = rect.minX + leading
        if let image = Self.symbol(symbolName, size: iconSize - 1, color: ink) {
            let size = image.size
            image.draw(in: NSRect(x: x + (iconSize - size.width) / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
        x += iconSize + gap
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        let textSize = (title as NSString).size(withAttributes: attributes)
        (title as NSString).draw(at: NSPoint(x: x, y: rect.midY - textSize.height / 2), withAttributes: attributes)
        if disclosure, let triangle = Self.symbol("arrowtriangle.down.fill", size: max(5, font.pointSize * 0.45), color: ink) {
            let size = triangle.size
            triangle.draw(in: NSRect(x: x + textSize.width + 4, y: rect.midY - size.height / 2 + 0.5, width: size.width, height: size.height))
        }
    }
}

/// The "Linked ▾" / "Embedded ▾" pill: an overlay, never part of the text.
final class EmbeddedImagePillView: NSView {
    var title = "" { didSet { needsDisplay = true; setAccessibilityLabel(title) } }
    var symbolName = "photo" { didSet { needsDisplay = true } }
    var palette: EmbeddedImageChipPalette? { didSet { needsDisplay = true } }
    var font = NSFont.systemFont(ofSize: 11.5, weight: .medium) { didSet { needsDisplay = true } }
    var onPress: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    static let leading: CGFloat = 8
    static let trailing: CGFloat = 9
    static let gap: CGFloat = 4

    var iconSize: CGFloat { font.pointSize + 0.5 }

    var preferredSize: NSSize {
        let textWidth = ceil((title as NSString).size(withAttributes: [.font: font]).width)
        let triangle = max(5, font.pointSize * 0.45) + 4
        return NSSize(
            width: Self.leading + iconSize + Self.gap + textWidth + triangle + Self.trailing,
            height: ceil(font.ascender - font.descender) + 8
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        palette?.drawCapsule(
            in: bounds, symbolName: symbolName, title: title, font: font,
            leading: Self.leading, iconSize: iconSize, gap: Self.gap, disclosure: true
        )
    }

    override func mouseDown(with event: NSEvent) {
        onPress?()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// Per-editor state for the pill (extensions cannot hold stored properties).
@MainActor
final class EmbeddedImagePillState {
    let pill = EmbeddedImagePillView(frame: .zero)
    var trackingArea: NSTrackingArea?
    /// The character the pointer is over, while it is over text.
    var hoveredLocation: Int?
    /// The first character of the line fragment last hovered: the pointer moving along one line
    /// does no work.
    var hoveredFragmentStart: Int?
    /// The picture the pill describes now.
    var shownPicture: ImageEmbedding.Picture?
    /// Note growth (data-URI characters) of embedding a linked file, keyed by path + modification
    /// date. Filled in the background.
    var embedSizes: [String: Int] = [:]
    var pendingSizeKeys: Set<String> = []
}

/// Which one choice the caret's picture offers (Format ▸ Image).
enum ImageEmbedMenuChoice: Equatable {
    case embedInNote
    case saveAsFileAndLink
}

// MARK: - Text view glue

extension LineformTextView {
    var embeddedImageFoldLayout: EmbeddedImageFoldLayout? {
        (layoutManager as? LineformEditorLayoutManager)?.foldLayout
    }

    var embeddedImagePillState: EmbeddedImagePillState {
        if let state = embeddedImagePillStorage { return state }
        let state = EmbeddedImagePillState()
        state.pill.isHidden = true
        state.pill.onPress = { [weak self] in self?.showEmbeddedImagePillMenu() }
        addSubview(state.pill)
        embeddedImagePillStorage = state
        return state
    }

    /// Called from `applyTypography`: the chip follows the body size.
    func embeddedImageTypographyDidChange(fontSize: CGFloat) {
        guard let manager = layoutManager as? LineformEditorLayoutManager else { return }
        guard manager.foldLayout.bodyFontSize != fontSize else { return }
        manager.foldLayout.bodyFontSize = fontSize
        manager.invalidateAllFolds()
        refreshEmbeddedImagePill()
    }

    // MARK: Front matter

    /// The front matter's fold (`WriteFrontMatterFold`).
    var frontMatterFold: WriteFrontMatterFold { embeddedImageFoldLayout?.frontMatter ?? WriteFrontMatterFold() }

    /// Runs a selection the APP sets (a note opening, a reload, a position restore, a jump): a
    /// caret it puts inside the folded front matter moves past it. Every other selection change
    /// (a click, a key, VoiceOver, Voice Control) is the writer's and opens the block.
    func performAsAppSelection(_ body: () -> Void) {
        guard let foldLayout = embeddedImageFoldLayout else { return body() }
        let outer = foldLayout.isSettingAppSelection
        foldLayout.isSettingAppSelection = true
        defer { foldLayout.isSettingAppSelection = outer }
        body()
    }

    /// A new note's front matter starts folded (a reload keeps it as it was).
    func reloadFrontMatterFold() {
        guard let manager = layoutManager as? LineformEditorLayoutManager else { return }
        let text = string as NSString
        guard let changed = manager.foldLayout.frontMatter.reload(text: text) else { return }
        let range = NSIntersectionRange(changed, NSRange(location: 0, length: text.length))
        guard range.length > 0 else { return }
        manager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
        manager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        needsDisplay = true
    }

    /// The selection moved: a caret or selection entering the folded front matter opens it, one
    /// leaving folds it again. A caret the app sets inside a folded block moves past it instead,
    /// so a note opens with the block folded.
    func frontMatterSelection(_ ranges: [NSValue], stillSelecting: Bool) -> [NSValue] {
        guard let manager = layoutManager as? LineformEditorLayoutManager,
              let block = manager.foldLayout.frontMatter.block, let first = ranges.first?.rangeValue else { return ranges }
        let foldLayout = manager.foldLayout
        let fold = foldLayout.frontMatter
        let inside = fold.contains(selection: first)
        if inside, !fold.isOpen, first.length == 0, foldLayout.isSettingAppSelection {
            return [NSValue(range: NSRange(location: NSMaxRange(block), length: 0))]
        }
        let opening = inside && !fold.isOpen
        if let changed = foldLayout.frontMatter.setOpen(inside) {
            let range = NSIntersectionRange(changed, NSRange(location: 0, length: textStorage?.length ?? 0))
            if range.length > 0 {
                manager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
                manager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
                needsDisplay = true
            }
        }
        // A click or key that opens the block puts the caret where the writer will write: the
        // end of its last key line, not the hidden spot the click hit. A click reports its caret
        // twice (mouse down, then mouse up from its own tracking), so the mouse up keeps it too.
        if opening, first.length == 0, let caret = foldLayout.frontMatter.caretOnOpening(in: string as NSString) {
            foldLayout.caretOpenedByClick = stillSelecting ? caret : nil
            return [NSValue(range: NSRange(location: caret, length: 0))]
        }
        if let caret = foldLayout.caretOpenedByClick {
            // The rest of that click (a pixel of drift included) keeps the caret; its mouse up ends it.
            if !stillSelecting { foldLayout.caretOpenedByClick = nil }
            if caret <= (textStorage?.length ?? 0) {
                return [NSValue(range: NSRange(location: caret, length: 0))]
            }
        }
        return ranges
    }

    /// The folded front matter's gray line (`drawBackground`): date · author · tags.
    func drawFrontMatterSummary(in rect: NSRect) {
        guard let foldLayout = embeddedImageFoldLayout, let folded = foldLayout.frontMatter.folded,
              let layoutManager, let textContainer, NSMaxRange(folded) <= (textStorage?.length ?? 0) else { return }
        let glyph = layoutManager.glyphIndexForCharacter(at: folded.location)
        guard glyph < layoutManager.numberOfGlyphs else { return }
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let padding = textContainer.lineFragmentPadding
        guard let bodyFont = font else { return }
        let height = ceil(bodyFont.ascender - bodyFont.descender + bodyFont.leading)
        let box = NSRect(
            x: line.minX + padding + textContainerOrigin.x,
            y: line.minY + max(0, (line.height - height) / 2) + textContainerOrigin.y,
            width: max(0, line.width - padding * 2), height: height
        )
        guard box.intersects(rect) else { return }
        let theme = Theme.theme(for: appliedReadingProfile)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: theme.readableInk(theme.textColor.withAlphaComponent(0.6)),
            .paragraphStyle: paragraph,
        ]
        (foldLayout.frontMatter.summary as NSString).draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                                         attributes: attributes)
    }

    // MARK: Chip drawing

    /// The chips on screen (`drawBackground`): over each fold's control glyph box.
    func drawEmbeddedImageChips(in rect: NSRect) {
        guard let foldLayout = embeddedImageFoldLayout, !foldLayout.index.folds.isEmpty,
              let layoutManager, let textContainer else { return }
        let visible = visibleRect.offsetBy(dx: -textContainerOrigin.x, dy: -textContainerOrigin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let folds = foldLayout.folds(intersecting: NSRange(location: characters.location, length: max(1, characters.length)))
        guard !folds.isEmpty else { return }
        let palette = EmbeddedImageChipPalette(theme: Theme.theme(for: appliedReadingProfile))
        for fold in folds {
            guard let chip = chipRect(for: fold), chip.intersects(rect) else { continue }
            palette.drawCapsule(
                in: chip, symbolName: "photo", title: foldLayout.chipText(for: fold), font: foldLayout.chipFont,
                leading: EmbeddedImageFoldLayout.chipLeading, iconSize: foldLayout.iconSize,
                gap: EmbeddedImageFoldLayout.chipGap, disclosure: false
            )
        }
    }

    /// The chip's capsule in view coordinates, vertically centred on the text's x-height.
    func chipRect(for fold: EmbeddedImageFold) -> NSRect? {
        guard let foldLayout = embeddedImageFoldLayout, let layoutManager, let textContainer,
              fold.foldRange.location < (string as NSString).length else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: fold.foldRange.location)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let box = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let baseline = line.minY + layoutManager.location(forGlyphAt: glyph).y
        let bodyFont = (textStorage?.attribute(.font, at: fold.foldRange.location, effectiveRange: nil) as? NSFont) ?? font
        let centre = baseline - (bodyFont?.xHeight ?? 8) / 2
        let height = foldLayout.chipHeight
        let margin = EmbeddedImageFoldLayout.chipMargin
        let width = max(0, box.width - margin * 2)
        guard width > 0 else { return nil }
        return NSRect(
            x: box.minX + margin + textContainerOrigin.x,
            y: centre - height / 2 + textContainerOrigin.y,
            width: width, height: height
        ).integral
    }

    // MARK: Caret

    /// The fold is one unit: a caret strictly inside one moves to the edge it was heading for (a
    /// click: the nearer edge of the chip), and a selection end inside one is pushed out over it.
    func foldSnappedSelection(_ ranges: [NSValue]) -> [NSValue] {
        guard let foldLayout = embeddedImageFoldLayout, !foldLayout.index.folds.isEmpty else { return ranges }
        let previous = selectedRange()
        var changed = false
        let snapped = ranges.map { value -> NSValue in
            let range = value.rangeValue
            if range.length == 0 {
                guard let fold = foldLayout.fold(strictlyContaining: range.location) else { return value }
                changed = true
                let start = fold.foldRange.location
                let end = NSMaxRange(fold.foldRange)
                let location: Int
                if let towardEnd = clickIsTowardChipEnd(fold) {
                    location = towardEnd ? end : start
                } else {
                    // The keyboard: the edge it was heading for.
                    location = range.location > previous.location ? end : start
                }
                return NSValue(range: NSRange(location: location, length: 0))
            }
            var start = range.location
            var end = NSMaxRange(range)
            if let fold = foldLayout.fold(strictlyContaining: start) { start = fold.foldRange.location }
            if let fold = foldLayout.fold(strictlyContaining: end) { end = NSMaxRange(fold.foldRange) }
            guard start != range.location || end != NSMaxRange(range) else { return value }
            changed = true
            return NSValue(range: NSRange(location: start, length: end - start))
        }
        return changed ? snapped : ranges
    }

    /// For a mouse-driven selection: whether the pointer is on the chip's right half (nil when the
    /// current event is not a click or drag in this window).
    private func clickIsTowardChipEnd(_ fold: EmbeddedImageFold) -> Bool? {
        guard let event = NSApp.currentEvent, event.window === window,
              [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown].contains(event.type),
              let chip = chipRect(for: fold) else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        return point.x >= chip.midX
    }

    /// True when an edit of `range` would cut a fold (start or end strictly inside its hidden
    /// range): typing can never land inside the payload.
    func editCutsEmbeddedImageFold(_ range: NSRange) -> Bool {
        guard let foldLayout = embeddedImageFoldLayout, !foldLayout.index.folds.isEmpty else { return false }
        return foldLayout.fold(strictlyContaining: range.location) != nil
            || foldLayout.fold(strictlyContaining: NSMaxRange(range)) != nil
    }

    // MARK: Delete

    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let fold = embeddedImageFoldLayout?.fold(endingAt: selection.location) {
            removeEmbeddedImageFold(fold)
            return
        }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, let fold = embeddedImageFoldLayout?.fold(startingAt: selection.location) {
            removeEmbeddedImageFold(fold)
            return
        }
        super.deleteForward(sender)
    }

    /// The whole definition line (or the whole inline `![…](…)`), as ONE undo step through the
    /// normal edit path.
    func removeEmbeddedImageFold(_ fold: EmbeddedImageFold) {
        let length = (string as NSString).length
        let range = NSIntersectionRange(fold.removalRange, NSRange(location: 0, length: length))
        guard range.length > 0 else { return }
        applyEmbeddedImageEdits([ImageEmbedding.Edit(range: range, replacement: "")], caret: range.location)
    }

    /// Applies `edits` (sorted last-first, pre-edit coordinates each valid after the previous) as
    /// ONE undo group through `shouldChangeText → replaceCharacters → didChangeText`, so History,
    /// change marks and autosave see ordinary edits. Returns false when the editor refused.
    @discardableResult
    func applyEmbeddedImageEdits(_ edits: [ImageEmbedding.Edit], caret: Int?) -> Bool {
        guard !edits.isEmpty, let textStorage else { return false }
        let manager = undoManager
        manager?.beginUndoGrouping()
        breakUndoCoalescing()
        var applied = true
        for edit in edits {
            guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else {
                applied = false
                break
            }
            textStorage.replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
        }
        breakUndoCoalescing()
        manager?.endUndoGrouping()
        if applied, let caret {
            setSelectedRange(NSRange(location: min(max(0, caret), (string as NSString).length), length: 0))
        }
        return applied
    }

    // MARK: Pill

    /// The picture on the line holding `location` that gets a pill: own-line, local and present
    /// (`ImageResolver` checks the file exists) or embedded. Cheap for every other line.
    func pillPicture(at location: Int) -> ImageEmbedding.Picture? {
        let text = string as NSString
        guard location >= 0, location <= text.length, lineStartsWithImageMarkup(at: location, in: text),
              let picture = ImageEmbedding.picture(at: location, in: text) else { return nil }
        switch picture.state {
        case .embedded:
            return picture
        case .linked(let path):
            guard case .localFile = ImageResolver.resolve(path: path, documentDirectory: imageInsertionDocumentDirectory) else { return nil }
            return picture
        }
    }

    /// Line-local gate before `ImageEmbedding.picture`: walks back to the line start (jumping over
    /// any fold, so a huge base64 line costs nothing) and checks for `![`.
    private func lineStartsWithImageMarkup(at location: Int, in text: NSString) -> Bool {
        var index = location
        var walked = 0
        let foldLayout = embeddedImageFoldLayout
        while index > 0 {
            if let fold = foldLayout?.index.fold(containing: index - 1) {
                index = fold.foldRange.location
                continue
            }
            if text.character(at: index - 1) == 0x0A { break }
            index -= 1
            walked += 1
            if walked > 4096 { return false }
        }
        var cursor = index
        while cursor < text.length {
            let character = text.character(at: cursor)
            guard character == 0x20 || character == 0x09 || character == 0xFEFF else { break }
            cursor += 1
        }
        return cursor + 1 < text.length && text.character(at: cursor) == 0x21 && text.character(at: cursor + 1) == 0x5B
    }

    /// Whether pills (and the Format ▸ Image choice) are offered at all now.
    var offersImagePill: Bool {
        textFormat == .markdown && historyDisplay == nil && !isAIReviewActive && !isAIRequestRunning
    }

    /// The picture the caret is on (a caret, or a selection inside one line).
    func caretPicture() -> ImageEmbedding.Picture? {
        guard offersImagePill else { return nil }
        let selection = selectedRange()
        guard let picture = pillPicture(at: selection.location) else { return nil }
        guard NSMaxRange(selection) <= NSMaxRange(picture.lineRange) else { return nil }
        return picture
    }

    /// Shows, moves or hides the pill. Runs on selection change, edits, hover and layout changes.
    func refreshEmbeddedImagePill() {
        let caret = caretPicture()
        if window?.isKeyWindow == true, window?.firstResponder === self {
            LineformTextFormatMenuState.shared.setImageEmbedChoice(caret.map(Self.menuChoice(for:)))
            LineformTextFormatMenuState.shared.setCanConvertImagesToLinked(offersImagePill && hasEmbeddedImagesToLink && imageInsertionDocumentDirectory != nil)
        }
        guard embeddedImagePillStorage != nil || caret != nil || embeddedImagePillStorage?.hoveredLocation != nil else { return }
        let state = embeddedImagePillState
        var picture = caret
        if picture == nil, offersImagePill, let hovered = state.hoveredLocation {
            picture = pillPicture(at: hovered)
        }
        state.shownPicture = picture
        guard let picture, let frame = pillFrame(for: picture, pill: state.pill) else {
            state.pill.isHidden = true
            return
        }
        switch picture.state {
        case .linked(let path):
            state.pill.title = String(localized: "Linked")
            state.pill.symbolName = "link"
            requestEmbedSizeIfNeeded(path: path)
        case .embedded:
            state.pill.title = String(localized: "Embedded")
            state.pill.symbolName = "photo"
        }
        state.pill.palette = EmbeddedImageChipPalette(theme: Theme.theme(for: appliedReadingProfile))
        state.pill.font = embeddedImageFoldLayout.map { NSFont.systemFont(ofSize: max(10, $0.chipFont.pointSize - 0.5), weight: .medium) }
            ?? NSFont.systemFont(ofSize: 11.5, weight: .medium)
        state.pill.frame = pillFrame(for: picture, pill: state.pill) ?? frame
        state.pill.isHidden = false
    }

    static func menuChoice(for picture: ImageEmbedding.Picture) -> ImageEmbedMenuChoice {
        if case .linked = picture.state { return .embedInNote }
        return .saveAsFileAndLink
    }

    /// At the end of the line's last fragment; just under that end, right-aligned in the text
    /// column, when the fragment has no room left. Never moves text: it is an overlay.
    private func pillFrame(for picture: ImageEmbedding.Picture, pill: EmbeddedImagePillView) -> NSRect? {
        guard let layoutManager, let textContainer, picture.lineRange.length > 0 else { return nil }
        let size = pill.preferredSize
        let lastCharacter = NSMaxRange(picture.lineRange) - 1
        let glyph = layoutManager.glyphIndexForCharacter(at: lastCharacter)
        guard glyph < layoutManager.numberOfGlyphs else { return nil }
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        let box = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        let baseline = line.minY + layoutManager.location(forGlyphAt: glyph).y
        let bodyFont = (textStorage?.attribute(.font, at: lastCharacter, effectiveRange: nil) as? NSFont) ?? font
        let centre = baseline - (bodyFont?.xHeight ?? 8) / 2
        let columnRight = textContainer.size.width - textContainer.lineFragmentPadding
        let gap: CGFloat = 10
        var origin = NSPoint(x: box.maxX + gap, y: centre - size.height / 2)
        if origin.x + size.width > columnRight {
            origin = NSPoint(x: columnRight - size.width, y: used.maxY + 2)
        }
        return NSRect(
            x: origin.x + textContainerOrigin.x, y: origin.y + textContainerOrigin.y,
            width: size.width, height: size.height
        ).integral
    }

    // MARK: Hover

    func installEmbeddedImageTrackingAreaIfNeeded() {
        guard embeddedImagePillStorage?.trackingArea == nil, window != nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        embeddedImagePillState.trackingArea = area
    }

    /// From `mouseMoved`: the pill follows the line under the pointer (only when it changes).
    func embeddedImageMouseMoved(_ event: NSEvent) {
        guard let layoutManager, let textContainer, offersImagePill else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let state = embeddedImagePillStorage, !state.pill.isHidden, state.pill.frame.insetBy(dx: -4, dy: -4).contains(point) {
            return
        }
        let containerPoint = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        var location: Int?
        var fragmentStart: Int?
        if layoutManager.numberOfGlyphs > 0 {
            var fraction: CGFloat = 0
            let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
            var fragmentGlyphs = NSRange()
            let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &fragmentGlyphs)
            if containerPoint.y >= line.minY, containerPoint.y <= line.maxY {
                location = layoutManager.characterIndexForGlyph(at: glyph)
                fragmentStart = layoutManager.characterIndexForGlyph(at: fragmentGlyphs.location)
            }
        }
        if let state = embeddedImagePillStorage, state.hoveredFragmentStart == fragmentStart, fragmentStart != nil || state.hoveredLocation == nil {
            return
        }
        embeddedImagePillStorage?.hoveredFragmentStart = fragmentStart
        let previousPicture = embeddedImagePillStorage?.shownPicture?.lineRange
        let hoveredPicture = location.flatMap { pillPicture(at: $0)?.lineRange }
        if embeddedImagePillStorage == nil, hoveredPicture == nil { return }
        embeddedImagePillState.hoveredLocation = location
        embeddedImagePillState.hoveredFragmentStart = fragmentStart
        if hoveredPicture != previousPicture || (hoveredPicture == nil) != (embeddedImagePillState.pill.isHidden) {
            refreshEmbeddedImagePill()
        }
    }

    func embeddedImageMouseExited() {
        guard let state = embeddedImagePillStorage, state.hoveredLocation != nil else { return }
        state.hoveredLocation = nil
        state.hoveredFragmentStart = nil
        refreshEmbeddedImagePill()
    }

    // MARK: Menu

    /// The one choice for `picture` (pill, right-click, Format ▸ Image all say the same).
    func embeddedImageMenuItem(for picture: ImageEmbedding.Picture) -> NSMenuItem {
        let item: NSMenuItem
        switch picture.state {
        case .linked(let path):
            let title: String
            if let size = embedSize(forPath: path) {
                let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
                title = String(localized: "Embed in Note (≈ \(formatted))")
            } else {
                title = String(localized: "Embed in Note")
            }
            item = NSMenuItem(title: title, action: #selector(embedImageFromMenuItem(_:)), keyEquivalent: "")
        case .embedded:
            item = NSMenuItem(title: String(localized: "Save as File and Link"), action: #selector(saveImageAsFileFromMenuItem(_:)), keyEquivalent: "")
        }
        item.target = self
        item.representedObject = NSNumber(value: picture.lineRange.location)
        return item
    }

    func showEmbeddedImagePillMenu() {
        guard let state = embeddedImagePillStorage, let picture = state.shownPicture else { return }
        let menu = NSMenu()
        menu.identifier = MainMenuIconDecorator.excludedMenuIdentifier
        menu.autoenablesItems = false
        menu.addItem(embeddedImageMenuItem(for: picture))
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: state.pill.bounds.maxY + 4), in: state.pill)
    }

    /// The context-menu item for the picture line under the click, or nil.
    func embeddedImageContextMenuItem(for event: NSEvent) -> NSMenuItem? {
        guard offersImagePill else { return nil }
        let location = characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
        guard let picture = pillPicture(at: location) ?? caretPicture() else { return nil }
        return embeddedImageMenuItem(for: picture)
    }

    @objc private func embedImageFromMenuItem(_ sender: NSMenuItem) {
        embedPictureInNote(at: (sender.representedObject as? NSNumber)?.intValue ?? selectedRange().location)
    }

    @objc private func saveImageAsFileFromMenuItem(_ sender: NSMenuItem) {
        savePictureAsFileAndLink(at: (sender.representedObject as? NSNumber)?.intValue ?? selectedRange().location)
    }

    /// Format ▸ Image ▸ Embed in Note.
    @objc func embedImageInNote(_ sender: Any?) {
        guard let picture = caretPicture(), case .linked = picture.state else { NSSound.beep(); return }
        embedPictureInNote(at: picture.lineRange.location)
    }

    /// Format ▸ Image ▸ Save as File and Link.
    @objc func saveImageAsFileAndLink(_ sender: Any?) {
        guard let picture = caretPicture(), case .embedded = picture.state else { NSSound.beep(); return }
        savePictureAsFileAndLink(at: picture.lineRange.location)
    }

    /// The editor's accessibility action while the caret is on a picture line.
    func embeddedImageAccessibilityActions() -> [NSAccessibilityCustomAction] {
        guard let picture = caretPicture() else { return [] }
        let location = picture.lineRange.location
        switch picture.state {
        case .linked:
            return [NSAccessibilityCustomAction(name: String(localized: "Embed in Note")) { [weak self] in
                self?.embedPictureInNote(at: location)
                return true
            }]
        case .embedded:
            return [NSAccessibilityCustomAction(name: String(localized: "Save as File and Link")) { [weak self] in
                self?.savePictureAsFileAndLink(at: location)
                return true
            }]
        }
    }

    // MARK: Embed size estimate

    private func embedSizeKey(for url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attributes[.modificationDate] as? Date else { return nil }
        return "\(url.path)|\(date.timeIntervalSinceReferenceDate)"
    }

    private func linkedURL(forPath path: String) -> URL? {
        guard case .localFile(let url) = ImageResolver.resolve(path: path, documentDirectory: imageInsertionDocumentDirectory) else { return nil }
        return url
    }

    func embedSize(forPath path: String) -> Int? {
        guard let url = linkedURL(forPath: path), let key = embedSizeKey(for: url) else { return nil }
        return embeddedImagePillStorage?.embedSizes[key]
    }

    /// Works out "≈ 340 KB" in the background (cached by file + modification date).
    private func requestEmbedSizeIfNeeded(path: String) {
        guard let url = linkedURL(forPath: path), let key = embedSizeKey(for: url) else { return }
        let state = embeddedImagePillState
        guard state.embedSizes[key] == nil, !state.pendingSizeKeys.contains(key) else { return }
        state.pendingSizeKeys.insert(key)
        Task { @MainActor [weak self] in
            let size = await Task.detached(priority: .utility) {
                ImageEmbedEncoder.encodeForEmbedding(fileAt: url).map { $0.dataURI.utf8.count }
            }.value
            guard let self, let state = self.embeddedImagePillStorage else { return }
            state.pendingSizeKeys.remove(key)
            if let size { state.embedSizes[key] = size }
        }
    }

    // MARK: Embed / Save as File

    /// Embed in Note: shrink and encode the linked file off the main thread, then (only if the line
    /// is unchanged) rewrite the picture as `![alt](data:…)` in ONE undo step. The file stays.
    func embedPictureInNote(at location: Int) {
        guard let picture = pillPicture(at: location), case .linked(let path) = picture.state,
              let url = linkedURL(forPath: path) else {
            NSSound.beep()
            return
        }
        Task { @MainActor [weak self] in
            let encoded = await Task.detached(priority: .userInitiated) {
                ImageEmbedEncoder.encodeForEmbedding(fileAt: url)
            }.value
            guard let self else { return }
            guard let encoded else { NSSound.beep(); return }
            self.applyPictureRewrite(picture) { text in
                ImageEmbedding.embedEdits(for: picture, dataURI: encoded.dataURI, in: text)
            }
        }
    }

    /// Save as File and Link: the decoded bytes go into `images/` beside the note (the paste path's
    /// naming and folder rule, a coordinated write that never overwrites), then the picture links to
    /// that file in ONE undo step. A write that fails changes nothing.
    func savePictureAsFileAndLink(at location: Int) {
        guard let picture = pillPicture(at: location), case .embedded(let data) = picture.state else {
            NSSound.beep()
            return
        }
        let base = picture.referenceLabel ?? (picture.alt.trimmingCharacters(in: .whitespaces).isEmpty ? "image" : picture.alt)
        guard let directory = imageInsertionDocumentDirectory else {
            writeAndLinkPicture(picture, data: data, base: base, directory: nil)
            return
        }
        // A note opened on its own from Finder: ask once for its folder (remembered), as Convert does.
        ImagesFolderAccess.withWriteAccess(to: directory, presentingOn: window) { [weak self] granted in
            guard granted else { return }
            self?.writeAndLinkPicture(picture, data: data, base: base, directory: directory)
        }
    }

    private func writeAndLinkPicture(_ picture: ImageEmbedding.Picture, data: EmbeddedImageData, base: String, directory: URL?) {
        let imagesFolder = directory?.appendingPathComponent("images", isDirectory: true)
        let createdFolder = imagesFolder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? nil : $0 }
        Task { @MainActor [weak self] in
            let file = await Task.detached(priority: .userInitiated) { () -> (url: URL, link: String)? in
                guard let bytes = ImageEmbedEncoder.fileBytes(for: data) else { return nil }
                return LineformTextView.writeNeverOverwritingFile(bytes, preferredName: base, ext: data.format.fileExtension, documentDirectory: directory)
            }.value
            guard let file else { NSSound.beep(); return }
            // Only a file in `images/` beside the note goes with Undo; the app-container fallback
            // (no folder) is left alone, as before.
            let inImagesFolder = imagesFolder.map { file.url.deletingLastPathComponent().standardizedFileURL == $0.standardizedFileURL } ?? false
            let written = LinkedImageFiles(files: [file.url], createdFolder: inImagesFolder ? createdFolder : nil)
            guard let self, self.applyPictureRewrite(picture, writing: inImagesFolder ? written : nil, edits: { text in
                ImageEmbedding.linkEdits(for: picture, path: file.link, in: text)
            }) else {
                // Nothing changed in the note: no orphan file is left behind.
                written.discard()
                return
            }
        }
    }

    /// Writes `bytes` with `ImageFileNaming` (the paste path's rule) through a coordinated,
    /// never-overwriting write. Returns the link text, or nil when nothing was written.
    nonisolated static func writeNeverOverwriting(_ bytes: Data, preferredName: String, ext: String, documentDirectory: URL?) -> String? {
        writeNeverOverwritingFile(bytes, preferredName: preferredName, ext: ext, documentDirectory: documentDirectory)?.link
    }

    /// `writeNeverOverwriting`, returning the file too. `imagesFolderOnly`: only `images/` beside
    /// the note, never the app-container fallback (Convert to Linked Images).
    nonisolated static func writeNeverOverwritingFile(
        _ bytes: Data, preferredName: String, ext: String, documentDirectory: URL?, imagesFolderOnly: Bool = false
    ) -> (url: URL, link: String)? {
        let manager = FileManager.default
        for _ in 0..<3 {
            let named: (url: URL, link: String)? = if imagesFolderOnly {
                documentDirectory.flatMap {
                    ImageFileNaming.imagesFolderDestination(nextTo: $0, preferredName: preferredName, ext: ext, fileManager: manager)
                }
            } else {
                ImageFileNaming.destination(documentDirectory: documentDirectory, preferredName: preferredName, ext: ext, fileManager: manager)
            }
            guard let destination = named else { return nil }
            var coordinationError: NSError?
            var written = false
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination.url, options: [], error: &coordinationError) { url in
                written = (try? bytes.write(to: url, options: .withoutOverwriting)) != nil
            }
            if written { return destination }
            // A file appeared under that name between naming and writing: name it again.
            if coordinationError != nil || !manager.fileExists(atPath: destination.url.path) { return nil }
        }
        return nil
    }

    /// Applies a picture rewrite only if the picture's line is exactly as it was; the caret ends at
    /// the end of the rewritten picture.
    @discardableResult
    private func applyPictureRewrite(
        _ picture: ImageEmbedding.Picture, writing files: LinkedImageFiles? = nil,
        edits makeEdits: (NSString) -> [ImageEmbedding.Edit]
    ) -> Bool {
        let text = string as NSString
        guard ImageEmbedding.isCurrent(picture, in: text) else { return false }
        let edits = makeEdits(text)
        guard !edits.isEmpty else { return false }
        var caret = picture.markupRange.location
        for edit in edits {
            if NSEqualRanges(edit.range, picture.markupRange) {
                caret += (edit.replacement as NSString).length
            } else if NSMaxRange(edit.range) <= picture.markupRange.location {
                caret -= edit.range.length - (edit.replacement as NSString).length
            }
        }
        // The written file goes with the text edit: one Undo takes both away.
        let manager = undoManager
        manager?.beginUndoGrouping()
        defer { manager?.endUndoGrouping() }
        guard applyEmbeddedImageEdits(edits, caret: caret) else { return false }
        if let files, let manager { files.registerUndo(with: manager) }
        return true
    }
}
