import Foundation

/// One slide of a note: the source between two `---` breaks.
public struct MarkdownSlide: Equatable, Sendable {
    /// The slide's own source in the ORIGINAL text, blank lines at either end trimmed: from the
    /// start of its first non-blank line to the end of its last one (a CRLF line's `\r` left out).
    /// Both ends come from `markdownSourceLines(in:)` ranges, never recomputed.
    public let range: NSRange
    /// What the slide is rendered from: `range`, except that the FIRST slide of a note with front
    /// matter starts at 0, so the front-matter header ("date · author" and the title) shows at its
    /// top exactly as Read draws it.
    public let renderRange: NSRange
    /// Where this slide's part of the note begins, for "which slide is the writer reading": the
    /// break line in front of it (0 for the first slide). A location on a break line, in the blank
    /// lines after one, or in front matter belongs to the slide that follows.
    public let sectionStart: Int

    public init(range: NSRange, renderRange: NSRange, sectionStart: Int) {
        self.range = range
        self.renderRange = renderRange
        self.sectionStart = sectionStart
    }

    /// The text this slide is rendered from.
    public func renderText(in text: String) -> String {
        (text as NSString).substring(with: renderRange)
    }
}

/// The ONE definition of a slide, used by the Mac presentation and the iPhone slides.
///
/// A slide break is a `.horizontalRule` block (the line Read draws as a divider) whose marker is
/// `-` (`---`, `----`, `- - -`). `***` and `___` stay dividers inside a slide. Breaks are found in
/// `markdownBlocks(in:lineRanges:recognizesFrontMatter:)`, so a `---` inside a code fence, a math
/// or mermaid block, a setext underline or the front matter is never one. Slides holding only
/// white space are dropped. Pure: the text is only read.
public enum MarkdownSlides {
    /// Every non-empty slide of `text`, in order. A note with no break gives one slide (or none
    /// when it is empty); Present is offered only for two or more (`isPresentable`).
    public static func split(_ text: String) -> [MarkdownSlide] {
        let source = markdownSourceLines(in: text)
        let lines = source.lines
        let ranges = source.ranges
        guard !lines.isEmpty else { return [] }
        let blocks = markdownBlocks(in: lines, lineRanges: ranges, recognizesFrontMatter: true)

        var frontMatterEnd: Int?
        var frontMatterShows = false
        var breaks: [Int] = []
        for block in blocks {
            switch block {
            case .frontMatter(let frontMatter, let lastLineIndex):
                frontMatterEnd = lastLineIndex
                frontMatterShows = !frontMatter.isEmpty
            case .horizontalRule(let lineIndex):
                let trimmed = lines[lineIndex].trimmingCharacters(in: .whitespaces)
                if MarkdownHorizontalRule.candidate(trimmed) == "-" { breaks.append(lineIndex) }
            default:
                break
            }
        }

        // Sections of line indexes between breaks (break lines themselves excluded).
        let firstContentLine = (frontMatterEnd ?? -1) + 1
        var sections: [(lines: Range<Int>, breakBefore: Int?)] = []
        var start = firstContentLine
        var breakBefore: Int?
        for breakLine in breaks {
            sections.append((start..<breakLine, breakBefore))
            start = breakLine + 1
            breakBefore = breakLine
        }
        sections.append((start..<lines.count, breakBefore))

        var slides: [MarkdownSlide] = []
        // The first break since the last kept slide: a dropped empty slide's place belongs to the
        // next slide that is kept.
        var pendingSectionStart: Int?
        for (offset, section) in sections.enumerated() {
            if pendingSectionStart == nil, let breakLine = section.breakBefore {
                pendingSectionStart = ranges[breakLine].location
            }
            let nonBlank = section.lines.filter { !lines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
            let isFirst = offset == 0
            let carriesHeader = isFirst && frontMatterShows
            guard let first = nonBlank.first, let last = nonBlank.last else {
                if carriesHeader {
                    // Only the front-matter header: a title slide of its own.
                    let end = NSMaxRange(ranges[frontMatterEnd ?? 0])
                    slides.append(MarkdownSlide(
                        range: NSRange(location: end, length: 0),
                        renderRange: NSRange(location: 0, length: end),
                        sectionStart: 0
                    ))
                    pendingSectionStart = nil
                }
                continue
            }
            let location = ranges[first].location
            let end = ranges[last].location + (lines[last] as NSString).length
            let range = NSRange(location: location, length: end - location)
            let renderRange = (isFirst && frontMatterEnd != nil) ? NSRange(location: 0, length: end) : range
            let sectionStart = slides.isEmpty ? 0 : (pendingSectionStart ?? location)
            slides.append(MarkdownSlide(range: range, renderRange: renderRange, sectionStart: sectionStart))
            pendingSectionStart = nil
        }
        return slides
    }

    /// Present is offered: the note splits into at least two non-empty slides.
    public static func isPresentable(_ text: String) -> Bool {
        split(text).count >= 2
    }

    /// The slide holding source `location` (the top visible line, or the caret's): the last slide
    /// whose part of the note begins at or before it. Past the end, the last slide; 0 when there
    /// are no slides.
    public static func slideIndex(containing location: Int, in slides: [MarkdownSlide]) -> Int {
        guard !slides.isEmpty else { return 0 }
        var index = 0
        for (candidate, slide) in slides.enumerated() where slide.sectionStart <= location {
            index = candidate
        }
        return index
    }
}

/// A presentation's position over its slides, shared by both apps: the slides of the current text
/// and the one on screen. A change to the note splits again and keeps the slide number, clamped to
/// the new count. Pure; presenting never edits the text.
public struct SlideDeck: Equatable, Sendable {
    public private(set) var slides: [MarkdownSlide]
    public private(set) var index: Int

    public init(text: String, startingAt location: Int = 0) {
        let slides = MarkdownSlides.split(text)
        self.slides = slides
        self.index = MarkdownSlides.slideIndex(containing: location, in: slides)
    }

    public var count: Int { slides.count }
    public var current: MarkdownSlide? { slides.indices.contains(index) ? slides[index] : nil }
    public var isAtStart: Bool { index == 0 }
    public var isAtEnd: Bool { index >= count - 1 }

    /// Moves by `delta` slides, stopping at either end. True when the slide changed.
    @discardableResult
    public mutating func move(by delta: Int) -> Bool {
        go(to: index + delta)
    }

    /// Goes to slide `target`, clamped. True when the slide changed.
    @discardableResult
    public mutating func go(to target: Int) -> Bool {
        let clamped = Self.clamp(target, count: count)
        guard clamped != index else { return false }
        index = clamped
        return true
    }

    /// The note changed while presenting: split again, same slide number, clamped.
    public mutating func update(text: String) {
        slides = MarkdownSlides.split(text)
        index = Self.clamp(index, count: count)
    }

    static func clamp(_ index: Int, count: Int) -> Int {
        max(0, min(index, count - 1))
    }
}
