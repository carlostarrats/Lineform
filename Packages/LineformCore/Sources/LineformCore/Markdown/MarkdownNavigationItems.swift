import Foundation

/// What VoiceOver's Headings, Links and Lists rotors step through, in both apps' Write and Read
/// views (small-builds spec §2.2, §3.2). One definition, so the Mac and the iPhone agree.
///
/// - **Source** (`init(text:)`, for Write): every range is in the ORIGINAL text, from
///   `markdownSourceLines(in:)` ranges (CRLF and a BOM keep their offsets).
///   - Headings come from `MarkdownOutlineParser`, so a `#` line inside a code fence, display math
///     or front matter is never a heading (the outline sidebar shows the same list). Each range is
///     the heading's line, markers included.
///   - Links are `[label](destination)` as the renderer draws them (`MarkdownInlineSyntax.link`):
///     never inside a code fence, math, Mermaid or front matter, never inside a code span, never an
///     image, never escaped (`\[x](y)`). Each range is the LABEL, the text a reader sees.
///   - Lists are `markdownBlocks`' `.list` blocks, one item per WHOLE list (as Safari's Lists
///     rotor steps), from its first line's start to its last line's end — the same span the
///     renderer gives the list's runs (`.sourceSpan`), which is how Read finds them.
/// - **Rendered** (`init(rendered:source:)`, for Read): the same items, in the render's own
///   coordinates. Headings are the runs carrying `.headingSourceRange`; links and lists are the
///   source items mapped through `.sourceSpan` (`ReadSourceMarkMapper`, the change marks' seam).
///
/// Pure and computed only when VoiceOver asks; the views keep the result until their text (Write)
/// or render (Read) changes. Never called while the writer types.
public struct MarkdownNavigationItems: Equatable, Sendable {
    public var headings: [NSRange]
    public var links: [NSRange]
    public var lists: [NSRange]

    public init(headings: [NSRange] = [], links: [NSRange] = [], lists: [NSRange] = []) {
        self.headings = headings
        self.links = links
        self.lists = lists
    }

    /// The items of a Markdown source text, in its own UTF-16 coordinates.
    public init(text: String) {
        headings = MarkdownOutlineParser().items(in: text).map(\.characterRange).filter { $0.length > 0 }
        var links: [NSRange] = []
        var lists: [NSRange] = []
        let source = markdownSourceLines(in: text)
        let blocks = markdownBlocks(in: source.lines, lineRanges: source.ranges, recognizesFrontMatter: true)
        var firstLine = 0
        for block in blocks {
            let lastLine = min(block.lastLineIndex(totalLines: source.lines.count), source.lines.count - 1)
            defer { firstLine = lastLine + 1 }
            guard firstLine <= lastLine else { continue }
            switch block {
            case .list:
                let start = source.ranges[firstLine].location
                lists.append(NSRange(location: start, length: max(0, NSMaxRange(source.ranges[lastLine]) - start)))
                fallthrough
            case .lines, .blockquote, .callout, .table:
                for index in firstLine...lastLine {
                    links.append(contentsOf: Self.linkLabels(in: source.lines[index], at: source.ranges[index].location))
                }
            case .singleLineMath, .fencedMath, .mermaid, .horizontalRule, .fencedCode, .image, .frontMatter, .imageDefinition:
                continue
            }
        }
        self.links = links
        self.lists = lists
    }

    /// The labels of the links on one source line (stripped of its `\r` and BOM), offset to
    /// `location`. Code spans and images come first, as the renderer reads them: a link inside
    /// either is not a link.
    static func linkLabels(in line: String, at location: Int) -> [NSRange] {
        let nsLine = line as NSString
        let whole = NSRange(location: 0, length: nsLine.length)
        let links = MarkdownInlineSyntax.link.matches(in: line, range: whole)
        guard !links.isEmpty else { return [] }
        let claimed = (MarkdownInlineSyntax.code.matches(in: line, range: whole)
            + MarkdownInlineSyntax.image.matches(in: line, range: whole)).map(\.range)
        return links.compactMap { match in
            guard !claimed.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { return nil }
            let label = match.range(at: 1)
            return NSRange(location: location + label.location, length: label.length)
        }
    }

    /// The items of a render (`MarkdownPreviewRenderer`'s output) of `source`, in rendered
    /// coordinates. Each range is clamped to the render; one that maps to nothing is dropped.
    public init(rendered: NSAttributedString, source: String) {
        let full = NSRange(location: 0, length: rendered.length)
        let renderedString = rendered.string as NSString
        var headings: [NSRange] = []
        var last: NSRange?
        rendered.enumerateAttribute(.headingSourceRange, in: full, options: []) { value, range, _ in
            guard let span = (value as? NSValue)?.rangeValue else { return }
            if let previous = last, previous == span, let open = headings.last, NSMaxRange(open) == range.location {
                headings[headings.count - 1].length += range.length
            } else {
                headings.append(range)
            }
            last = span
        }
        self.headings = headings.compactMap { Self.trimmingTrailingNewlines($0, in: renderedString) }
        let items = MarkdownNavigationItems(text: source)
        let nsSource = source as NSString
        func mapped(_ ranges: [NSRange]) -> [NSRange] {
            ranges.compactMap { range in
                let pieces = ReadSourceMarkMapper.renderedRanges(for: TextMarks([range]), source: nsSource, rendered: rendered).ranges
                guard let first = pieces.first, let end = pieces.map(NSMaxRange).max() else { return nil }
                return Self.trimmingTrailingNewlines(NSRange(location: first.location, length: end - first.location), in: renderedString)
            }
        }
        links = mapped(items.links)
        lists = mapped(items.lists)
    }

    private static func trimmingTrailingNewlines(_ range: NSRange, in text: NSString) -> NSRange? {
        var range = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        while range.length > 0, let scalar = UnicodeScalar(text.character(at: NSMaxRange(range) - 1)),
              CharacterSet.newlines.contains(scalar) {
            range.length -= 1
        }
        return range.length > 0 ? range : nil
    }

    // MARK: - Stepping

    /// The range a rotor lands on from `current` (nil: the rotor starts at `caret`): the first of
    /// `ranges` after it going forward, the last before it going back; nil at either end. Ranges
    /// past `textLength` (a stale item after an edit) are never landed on.
    public static func rotorTarget(
        in ranges: [NSRange],
        from current: NSRange?,
        caret: Int,
        forward: Bool,
        textLength: Int = .max
    ) -> NSRange? {
        let sorted = ranges.filter { $0.location != NSNotFound && $0.length > 0 && NSMaxRange($0) <= textLength }
            .sorted { ($0.location, $1.length) < ($1.location, $0.length) }
        if let current {
            return forward
                ? sorted.first { $0.location > current.location || ($0.location == current.location && $0.length < current.length) }
                : sorted.last { $0.location < current.location || ($0.location == current.location && $0.length > current.length) }
        }
        return forward ? sorted.first { $0.location >= caret } : sorted.last { $0.location < caret }
    }
}

/// The last items worked out, and the text they came from. A different text (or render) makes
/// them again; the same one returns them as they are. Used on the main thread only.
public final class NavigationItemsCache {
    public init() {}

    private var text: String?
    private var renderedLength = -1
    private var items = MarkdownNavigationItems()

    /// Write: the items of the editor's source text.
    public func items(forSource text: String) -> MarkdownNavigationItems {
        if let cached = self.text, renderedLength == -1, cached.utf16.elementsEqual(text.utf16) { return items }
        items = MarkdownNavigationItems(text: text)
        self.text = text
        renderedLength = -1
        return items
    }

    /// Read: the items of a render of `source`. Invalidate on every new render (`invalidate()`).
    public func items(forRendered rendered: NSAttributedString, source: String) -> MarkdownNavigationItems {
        if let cached = text, renderedLength == rendered.length, cached.utf16.elementsEqual(source.utf16) { return items }
        items = MarkdownNavigationItems(rendered: rendered, source: source)
        text = source
        renderedLength = rendered.length
        return items
    }

    public func invalidate() {
        text = nil
        renderedLength = -1
    }
}
