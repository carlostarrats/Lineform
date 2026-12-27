import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension NSAttributedString.Key {
    /// What Write's line layout made of a line (its heading level, 1–6). Display only, never
    /// saved: it lets the editor tell
    /// at a glance whether a line's size is already right after an edit.
    public static let writeLine = NSAttributedString.Key("lineform.writeLine")
}

/// Styled Write's line layout (iPhone, 2026-12-26): heading lines at their Read size and weight.
/// Pure decisions plus the attributes; the styler and the editor apply them. Empty lines are drawn
/// at half height by the editor's layout, not here (`emptyLineHeight`): a paragraph style per
/// empty line made the system's font fallback over Japanese 100× slower. Searches use
/// `NSString.range(of:)` rather than walking every character, so a full pass
/// over 1 MB costs a few searches, not a million loop steps.
///
/// What counts as a heading: up to three spaces (and a leading BOM), one to six `#`, then a space
/// or tab — `MarkdownHeadingParser`'s shape, except that a bare `#` at the end of a line is left
/// alone so typing a `#hashtag` never flashes a heading. Lines inside a fenced code block or the
/// front matter are never headings or half-height lines. Setext headings (`Title` over `===`)
/// stay plain in Write.
public enum MarkdownWriteLayout {
    public enum Line: Equatable {
        case heading(Int)

        public var rawValue: Int {
            switch self {
            case .heading(let level): return level
            }
        }
    }

    public static func rawValue(of line: Line) -> Int { line.rawValue }

    // MARK: - Decisions

    /// The line starting at `lineStart` (its range without the line break): a heading, or nil
    /// (body). Ignores code blocks; see `lines(in:scope:)`.
    static func classify(_ text: NSString, lineStart: Int, contentEnd: Int) -> Line? {
        var cursor = lineStart
        // A byte-order mark counts only at the very start of the text, as in `lines(in:)`.
        if lineStart == 0, cursor < contentEnd, text.character(at: cursor) == 0xFEFF { cursor += 1 }
        var spaces = 0
        while cursor < contentEnd, text.character(at: cursor) == 0x20, spaces < 4 {
            spaces += 1
            cursor += 1
        }
        guard spaces < 4 else { return nil }
        var hashes = 0
        while cursor < contentEnd, text.character(at: cursor) == 0x23 {
            hashes += 1
            cursor += 1
        }
        guard (1...6).contains(hashes), cursor < contentEnd else { return nil }
        let after = text.character(at: cursor)
        return after == 0x20 || after == 0x09 ? .heading(hashes) : nil
    }

    /// The end of the line's content (before `\r\n` or `\n`) and the start of the next line.
    static func lineBounds(_ text: NSString, lineStart: Int) -> (contentEnd: Int, next: Int) {
        let length = text.length
        let newline = text.range(of: "\n", options: .literal, range: NSRange(location: lineStart, length: length - lineStart))
        guard newline.location != NSNotFound else { return (length, length) }
        var contentEnd = newline.location
        if contentEnd > lineStart, text.character(at: contentEnd - 1) == 0x0D { contentEnd -= 1 }
        return (contentEnd, newline.location + 1)
    }

    /// The fenced code blocks and the front matter, sorted: lines inside them are left alone.
    /// Fence lines are found by searching for "```" and "~~~", so a note without code costs two
    /// searches. Same open/close rule as `MarkdownWritingToolsProtection.fencedCodeRanges`
    /// (`MermaidFence`, closing checked before opening).
    public static func protectedRanges(in text: NSString) -> [NSRange] {
        protectedRangesAndOpenEnd(in: text).ranges
    }

    /// `protectedRanges`, and whether the last one is a code block never closed (it runs to the
    /// end of the text and so grows with text added at the end).
    public static func protectedRangesAndOpenEnd(in text: NSString) -> (ranges: [NSRange], endsOpen: Bool) {
        var ranges: [NSRange] = []
        // Fence lines inside the front matter are YAML, already protected whole. Skipping them
        // keeps the ranges sorted and apart, which `shift`, `lines` and `isProtected` rely on.
        var frontMatterEnd = 0
        if let frontMatter = MarkdownFrontMatter.range(in: text) {
            ranges.append(frontMatter)
            frontMatterEnd = NSMaxRange(frontMatter)
        }
        var fenceLines: [Int] = []
        for marker in ["```", "~~~"] {
            var from = 0
            while from < text.length {
                let found = text.range(of: marker, options: .literal, range: NSRange(location: from, length: text.length - from))
                guard found.location != NSNotFound else { break }
                let lineStart = Self.lineStart(text, at: found.location)
                if Self.isOnlyIndent(text, from: lineStart, to: found.location) { fenceLines.append(lineStart) }
                from = Self.lineBounds(text, lineStart: found.location).next
            }
        }
        guard !fenceLines.isEmpty else { return (ranges, false) }
        var open: (start: Int, character: unichar, length: Int)?
        var previous = -1
        for lineStart in fenceLines.sorted() where lineStart != previous && lineStart >= frontMatterEnd {
            previous = lineStart
            let bounds = lineBounds(text, lineStart: lineStart)
            guard let run = fenceRun(text, lineStart: lineStart, contentEnd: bounds.contentEnd) else { continue }
            if let current = open {
                // Closing: the same character, a run at least as long, then only spaces or tabs.
                if run.character == current.character, run.length >= current.length, run.restIsBlank {
                    ranges.append(NSRange(location: current.start, length: bounds.next - current.start))
                    open = nil
                }
            } else if run.length >= 3 {
                open = (lineStart, run.character, run.length)
            }
        }
        if let current = open { ranges.append(NSRange(location: current.start, length: text.length - current.start)) }
        return (ranges.sorted { $0.location < $1.location }, open != nil)
    }

    /// Every heading line starting inside `scope` (line-snapped by the caller), with
    /// its whole range including the line break, skipping `protected` ranges.
    static func lines(in text: NSString, scope: NSRange, protected: [NSRange]) -> [(range: NSRange, line: Line)] {
        var starts: [Int] = []
        let end = NSMaxRange(scope)
        // One search for `#`: a heading's first `#` sits at a line start after at most three
        // spaces (and a BOM on the first line). Each hit skips the rest of its line.
        var from = scope.location
        while from < end {
            let found = text.range(of: "#", options: .literal, range: NSRange(location: from, length: end - from))
            guard found.location != NSNotFound else { break }
            var cursor = found.location
            var spaces = 0
            while cursor > 0, text.character(at: cursor - 1) == 0x20, spaces < 4 { cursor -= 1; spaces += 1 }
            if cursor > 0, text.character(at: cursor - 1) == 0xFEFF, cursor - 1 == 0 { cursor -= 1 }
            if spaces < 4, cursor == 0 || text.character(at: cursor - 1) == 0x0A, cursor >= scope.location {
                starts.append(cursor)
            }
            from = lineBounds(text, lineStart: found.location).next
        }
        var result: [(NSRange, Line)] = []
        // `protected` is sorted, and so are the starts: walk both once, from the first block that
        // reaches the scope (a binary search: a 1 MB note holds thousands of blocks, and the
        // typing pause runs this over one window).
        var guardIndex = 0
        var high = protected.count
        while guardIndex < high {
            let middle = (guardIndex + high) / 2
            if NSMaxRange(protected[middle]) <= scope.location { guardIndex = middle + 1 } else { high = middle }
        }
        var previous = -1
        for lineStart in starts.sorted() where lineStart != previous {
            previous = lineStart
            while guardIndex < protected.count, NSMaxRange(protected[guardIndex]) <= lineStart { guardIndex += 1 }
            if guardIndex < protected.count, NSLocationInRange(lineStart, protected[guardIndex]) { continue }
            let bounds = lineBounds(text, lineStart: lineStart)
            // The final empty "line" after a closing line break is drawn from typing attributes.
            guard bounds.next > lineStart else { continue }
            if let line = classify(text, lineStart: lineStart, contentEnd: bounds.contentEnd) {
                result.append((NSRange(location: lineStart, length: bounds.next - lineStart), line))
            }
        }
        return result
    }

    // MARK: - The editor's per-edit check

    /// The line holding `location` (its whole range, line break included) and what it should be,
    /// with `protected` (sorted, as from `protectedRanges`) standing for the code blocks. Looks at
    /// most `limit` characters back for the line's start and forward for its end, so a keystroke
    /// next to a 6 MB picture line never scans it: nil when the line is longer than that (the
    /// typing pause's pass sizes it).
    public static func line(in text: NSString, at location: Int, protected: [NSRange], limit: Int = 4096) -> (range: NSRange, line: Line?)? {
        let location = min(location, text.length)
        let back = max(0, location - limit)
        let start: Int
        if location == 0 {
            start = 0
        } else {
            let newline = text.range(of: "\n", options: [.literal, .backwards], range: NSRange(location: back, length: location - back))
            if newline.location != NSNotFound {
                start = newline.location + 1
            } else if back == 0 {
                start = 0
            } else {
                return nil
            }
        }
        let forward = min(text.length, location + limit) - location
        let newline = text.range(of: "\n", options: .literal, range: NSRange(location: location, length: forward))
        let next: Int
        if newline.location != NSNotFound {
            next = newline.location + 1
        } else if location + forward == text.length {
            next = text.length
        } else {
            return nil
        }
        var contentEnd = next
        if contentEnd > start, text.character(at: contentEnd - 1) == 0x0A { contentEnd -= 1 }
        if contentEnd > start, text.character(at: contentEnd - 1) == 0x0D { contentEnd -= 1 }
        let range = NSRange(location: start, length: next - start)
        guard next > start, let line = classify(text, lineStart: start, contentEnd: contentEnd),
              !isProtected(start, in: protected) else { return (range, nil) }
        return (range, line)
    }

    /// Whether `location` lies in one of `ranges` (sorted, disjoint): a binary search.
    public static func isProtected(_ location: Int, in ranges: [NSRange]) -> Bool {
        var low = 0
        var high = ranges.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let range = ranges[middle]
            if location < range.location {
                high = middle - 1
            } else if location >= NSMaxRange(range) {
                low = middle + 1
            } else {
                return true
            }
        }
        return false
    }

    /// `ranges` after an edit that changed no fence or front matter line: ranges after the edit
    /// move by `changeInLength`, one holding it grows or shrinks with it.
    /// `endsOpen`: the last range is an unclosed code block, which runs to the end of the text, so
    /// it still does after the edit (`textLength`: the text's length after it).
    public static func shifted(_ ranges: [NSRange], editedRange: NSRange, changeInLength: Int,
                               endsOpen: Bool = false, textLength: Int? = nil) -> [NSRange] {
        var result = ranges
        shift(&result, editedRange: editedRange, changeInLength: changeInLength, endsOpen: endsOpen, textLength: textLength)
        return result
    }

    /// `shifted` in place, from the first range the edit reaches (a binary search): it runs on
    /// every keystroke, and a 1 MB note holds a thousand blocks. Rebuilding the whole list cost
    /// 0.07 ms a key (measured 2026-12-27).
    public static func shift(_ ranges: inout [NSRange], editedRange: NSRange, changeInLength: Int,
                             endsOpen: Bool = false, textLength: Int? = nil) {
        let before = NSRange(location: editedRange.location, length: max(0, editedRange.length - changeInLength))
        var low = 0
        var high = ranges.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(ranges[middle]) <= before.location { low = middle + 1 } else { high = middle }
        }
        var removed = false
        ranges.withUnsafeMutableBufferPointer { buffer in
            for index in low..<buffer.count {
                let range = buffer[index]
                if range.location >= NSMaxRange(before) {
                    buffer[index].location = range.location + changeInLength
                } else {
                    let length = range.length + changeInLength
                    buffer[index].length = length
                    if length <= 0 { removed = true }
                }
            }
        }
        if removed { ranges.removeAll { $0.length <= 0 } }
        if endsOpen, let textLength, let last = ranges.last, last.location < textLength {
            ranges[ranges.count - 1] = NSRange(location: last.location, length: textLength - last.location)
        }
    }

    /// Whether text holds something that opens or closes a code block or the front matter
    /// (```` ``` ````, `~~~`, `---`): an edit that adds or removes one can change which lines are
    /// headings anywhere below it.
    public static func mayChangeBlocks(_ string: NSString) -> Bool {
        ["```", "~~~", "---"].contains { string.range(of: $0, options: .literal).location != NSNotFound }
    }

    /// Every line starting in `scope` shaped like a heading, code blocks NOT considered: what a
    /// check compares against what the text shows.
    public static func headingShapedLines(in text: NSString, scope: NSRange) -> [(range: NSRange, line: Line)] {
        let clamped = NSIntersectionRange(scope, NSRange(location: 0, length: text.length))
        guard clamped.length > 0 else { return [] }
        let start = lineStart(text, at: clamped.location)
        return lines(in: text, scope: NSRange(location: start, length: NSMaxRange(clamped) - start), protected: [])
    }

    /// Where two sets of protected ranges (each sorted, disjoint) disagree: the only places a
    /// moved fence can change which lines are headings.
    public static func changedSpans(_ old: [NSRange], _ new: [NSRange]) -> [NSRange] {
        var edges = Set<Int>()
        for range in old + new { edges.insert(range.location); edges.insert(NSMaxRange(range)) }
        let sorted = edges.sorted()
        var spans: [NSRange] = []
        for (from, to) in zip(sorted, sorted.dropFirst()) where to > from {
            guard isProtected(from, in: old) != isProtected(from, in: new) else { continue }
            if let last = spans.last, NSMaxRange(last) == from {
                spans[spans.count - 1].length += to - from
            } else {
                spans.append(NSRange(location: from, length: to - from))
            }
        }
        return spans
    }

    static func lineStart(_ text: NSString, at location: Int) -> Int {
        guard location > 0 else { return 0 }
        let newline = text.range(of: "\n", options: [.literal, .backwards], range: NSRange(location: 0, length: location))
        return newline.location == NSNotFound ? 0 : newline.location + 1
    }

    /// The fence run a line starts with (after its indent): `MermaidFence.openingMarker` and
    /// `isClosingFence` read on the characters, without building a trimmed string per line.
    private static func fenceRun(_ text: NSString, lineStart: Int, contentEnd: Int) -> (character: unichar, length: Int, restIsBlank: Bool)? {
        var cursor = lineStart
        while cursor < contentEnd, [0x20, 0x09, 0xFEFF].contains(text.character(at: cursor)) { cursor += 1 }
        guard cursor < contentEnd else { return nil }
        let first = text.character(at: cursor)
        guard first == 0x60 || first == 0x7E else { return nil }
        var length = 0
        while cursor < contentEnd, text.character(at: cursor) == first { length += 1; cursor += 1 }
        guard length >= 3 else { return nil }
        var restIsBlank = true
        while cursor < contentEnd {
            let c = text.character(at: cursor)
            if c != 0x20, c != 0x09 { restIsBlank = false; break }
            cursor += 1
        }
        return (first, length, restIsBlank)
    }

    private static func isOnlyIndent(_ text: NSString, from start: Int, to end: Int) -> Bool {
        var cursor = start
        while cursor < end {
            let c = text.character(at: cursor)
            guard c == 0x20 || c == 0x09 || c == 0xFEFF else { return false }
            cursor += 1
        }
        return true
    }

    // MARK: - Attributes

    /// The attributes a line adds over the base ones (font, paragraph style, the marker).
    public static func attributes(for line: Line?, profile: ReadingProfile) -> [NSAttributedString.Key: Any] {
        attributeCache.attributes(for: line.map(\.rawValue) ?? -1, profile: profile) {
            makeAttributes(for: line, profile: profile)
        }
    }

    /// The fonts and paragraph styles for the profile in use, built once: every typing pause and
    /// keystroke asks for them, and building six heading fonts cost 0.13 ms a pause (2026-12-27).
    private static let attributeCache = LineAttributeCache()

    private final class LineAttributeCache: @unchecked Sendable {
        private let lock = NSLock()
        private var profile: ReadingProfile?
        private var entries: [Int: [NSAttributedString.Key: Any]] = [:]

        func attributes(for key: Int, profile: ReadingProfile,
                        make: () -> [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
            lock.lock()
            defer { lock.unlock() }
            if self.profile != profile {
                self.profile = profile
                entries.removeAll()
            }
            if let known = entries[key] { return known }
            let made = make()
            entries[key] = made
            return made
        }
    }

    private static func makeAttributes(for line: Line?, profile: ReadingProfile) -> [NSAttributedString.Key: Any] {
        guard let line else {
            let base = MarkdownTextStyle.baseAttributes(for: profile)
            return [.font: base[.font] as Any, .paragraphStyle: base[.paragraphStyle] as Any]
        }
        switch line {
        case .heading(let level):
            let font = MarkdownTextStyle.headingFont(level: level, profile: profile)
            let style = MarkdownTextStyle.headingParagraphStyle(for: profile, font: font)
            // More room above a heading than below: half a body line above, nothing below.
            style.paragraphSpacingBefore = bodyLineHeight(profile: profile) / 2
            // A copy, so no caller can change the cached style.
            return [.font: font, .paragraphStyle: style.copy(), .writeLine: line.rawValue]
        }
    }

    /// An empty line's height in Write, which Block Spacing moves (owner, 2026-12-27: the slider
    /// did nothing in Write). The slider spreads evenly over the room the layout has: a third of a
    /// body line at 0 (a caret you can still see), exactly the approved half line at the page
    /// default, a full body line at the top. Never taller than a body line: the layout only shrinks
    /// empty lines, so anything more would leave the top of the slider dead.
    public static func emptyLineHeight(profile: ReadingProfile) -> CGFloat {
        let body = bodyLineHeight(profile: profile)
        let range = ReadingExperienceControls.blockSpacingRange
        let standard = PageDefaults.paragraphSpacing
        let spacing = min(max(profile.paragraphSpacing, range.lowerBound), range.upperBound)
        let fraction: Double = spacing <= standard
            ? 1.0 / 3.0 + (0.5 - 1.0 / 3.0) * (spacing - range.lowerBound) / (standard - range.lowerBound)
            : 0.5 + 0.5 * (spacing - standard) / (range.upperBound - standard)
        // Not rounded: one notch is under a point at small sizes, and rounding left notches dead.
        return min(body, max(2, body * CGFloat(fraction)))
    }

    /// One body line's height on screen: the font's natural height times the line-height setting.
    public static func bodyLineHeight(profile: ReadingProfile) -> CGFloat {
        let font = FontOption.resolved(for: profile.fontID).resolvedFont(size: CGFloat(profile.fontSize))
        let natural = max(font.ascender - font.descender + font.leading, font.pointSize)
        return natural * max(1, CGFloat(profile.lineHeightMultiple))
    }
}
