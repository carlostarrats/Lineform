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
        if cursor < contentEnd, text.character(at: cursor) == 0xFEFF { cursor += 1 }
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
    static func protectedRanges(in text: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        if let frontMatter = MarkdownFrontMatter.range(in: text) { ranges.append(frontMatter) }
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
        guard !fenceLines.isEmpty else { return ranges }
        var open: (start: Int, character: unichar, length: Int)?
        var previous = -1
        for lineStart in fenceLines.sorted() where lineStart != previous {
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
        return ranges.sorted { $0.location < $1.location }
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
        var guardIndex = 0 // `protected` is sorted, and so are the starts: walk both once.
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

    /// What one line should be, code blocks considered (for the editor's instant per-edit check).
    public static func line(in text: NSString, at location: Int) -> (range: NSRange, line: Line?) {
        let start = lineStart(text, at: min(location, text.length))
        let bounds = lineBounds(text, lineStart: start)
        let range = NSRange(location: start, length: bounds.next - start)
        guard bounds.next > start, let line = classify(text, lineStart: start, contentEnd: bounds.contentEnd) else {
            return (range, nil)
        }
        if protectedRanges(in: text).contains(where: { NSLocationInRange(start, $0) }) { return (range, nil) }
        return (range, line)
    }

    /// The line's shape alone, without the code-block check: cheap enough for every keystroke.
    public static func shape(in text: NSString, at location: Int) -> (range: NSRange, line: Line?) {
        let start = lineStart(text, at: min(location, text.length))
        let bounds = lineBounds(text, lineStart: start)
        let range = NSRange(location: start, length: bounds.next - start)
        guard bounds.next > start else { return (range, nil) }
        return (range, classify(text, lineStart: start, contentEnd: bounds.contentEnd))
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
            return [.font: font, .paragraphStyle: style, .writeLine: line.rawValue]
        }
    }

    /// An empty line's height in Write: half a body line, so a blank line reads as a paragraph gap.
    public static func emptyLineHeight(profile: ReadingProfile) -> CGFloat {
        (bodyLineHeight(profile: profile) / 2).rounded()
    }

    /// One body line's height on screen: the font's natural height times the line-height setting.
    static func bodyLineHeight(profile: ReadingProfile) -> CGFloat {
        let font = FontOption.resolved(for: profile.fontID).resolvedFont(size: CGFloat(profile.fontSize))
        let natural = max(font.ascender - font.descender + font.leading, font.pointSize)
        return natural * max(1, CGFloat(profile.lineHeightMultiple))
    }
}
