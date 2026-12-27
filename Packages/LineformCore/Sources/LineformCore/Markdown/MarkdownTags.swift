import Foundation

/// A note's tags, the ONE definition search reads (owner, 2026-12-27: tags are a filter inside
/// search, never a screen of their own; mockup `docs/mockups/2026-12-27-tags-and-front-matter`).
///
/// A tag comes from either place:
/// - the front matter's `tags:` (or `tag:`) key: `tags: [harbour, survey]`, `tags: harbour, survey`,
///   or a block list (`tags:` then `  - harbour` lines). A leading `#` is dropped.
/// - `#tag` in the text: `#` at the start of a line or after whitespace, then letters, digits,
///   `_`, `-` or `/`, with at least one character that is not a digit (`#1` is a number, not a
///   tag). Never inside fenced code (`MermaidFence`, the one fence rule), indented code, a code
///   span, the front matter itself, or after a backslash. A heading's `# ` has a space after the
///   `#`, so it is never a tag; `#tag` at the start of a line is (CommonMark reads it as text).
///
/// Tags compare case-insensitively (`key`); the form shown is the first one met. Nothing here ever
/// changes the document.
public enum MarkdownTags {
    /// The longest tag kept, in UTF-16 units: a runaway guard, not a style rule.
    static let maximumLength = 80

    /// The tags of `text`, each once, in the order first met (front matter first).
    public static func tags(in text: String) -> [String] {
        var collector = Collector()
        let lines = markdownSourceLines(in: text)
        var start = 0
        if let closing = MarkdownFrontMatter.closingLineIndex(in: lines.lines) {
            for tag in frontMatterTags(lines: lines.lines, closingIndex: closing) { collector.add(tag) }
            start = closing + 1
        }
        var fence: (character: Character, length: Int)?
        var previousBlank = true
        var inIndentedCode = false
        for index in start..<lines.lines.count {
            let line = lines.lines[index]
            let trimmed = line.trimmingCharacters(in: markdownLineTrimCharacters)
            // A fence may sit in a list item (indented) or a quote (`> `): code all the same.
            let fenceLine = Self.droppingQuoteMarkers(trimmed)
            if let open = fence {
                if MermaidFence.isClosingFence(fenceLine, matching: open) { fence = nil }
                previousBlank = false
                continue
            }
            if trimmed.isEmpty {
                previousBlank = true
                continue
            }
            let indent = leadingIndent(line)
            if let marker = MermaidFence.openingMarker(fenceLine) {
                fence = marker
                inIndentedCode = false
                previousBlank = false
                continue
            }
            // Indented code starts only after a blank line (it cannot interrupt a paragraph) and
            // runs while its lines stay indented.
            if indent >= 4, previousBlank || inIndentedCode {
                inIndentedCode = true
                previousBlank = false
                continue
            }
            inIndentedCode = false
            previousBlank = false
            inlineTags(in: line, into: &collector)
        }
        return collector.ordered
    }

    /// `> > ```swift` → "```swift": a quote's markers before a fence.
    private static func droppingQuoteMarkers(_ trimmed: String) -> String {
        guard trimmed.hasPrefix(">") else { return trimmed }
        var rest = Substring(trimmed)
        while rest.first == ">" { rest = rest.dropFirst().drop(while: { $0 == " " || $0 == "\t" }) }
        return String(rest)
    }

    /// The comparison form of a tag: lowercased, a leading `#` dropped.
    public static func key(_ tag: String) -> String {
        var trimmed = tag.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") { trimmed.removeFirst() }
        return trimmed.lowercased()
    }

    /// True when `noteTags` holds every one of `required` (compared by `key`).
    public static func contains(_ noteTags: [String], all required: [String]) -> Bool {
        guard !required.isEmpty else { return true }
        let keys = Set(noteTags.map(key))
        return required.allSatisfy { keys.contains(key($0)) }
    }

    // MARK: - Front matter

    /// The `tags:` / `tag:` values of the block whose closing line is `closingIndex`.
    public static func frontMatterTags(lines: [String], closingIndex: Int) -> [String] {
        guard closingIndex > 1, closingIndex <= lines.count else { return [] }
        var found: [String] = []
        var index = 1
        while index < closingIndex {
            let line = lines[index]
            index += 1
            guard let first = line.first, !first.isWhitespace, let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard key == "tags" || key == "tag" else { continue }
            var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value.isEmpty {
                // A block list: the indented `- item` lines that follow.
                while index < closingIndex {
                    let item = lines[index].trimmingCharacters(in: .whitespaces)
                    guard item.hasPrefix("-"), lines[index].first?.isWhitespace == true || item.hasPrefix("- ") else { break }
                    found += cleaned(String(item.dropFirst()))
                    index += 1
                }
                continue
            }
            // A YAML comment after the value (`tags: [a, b] # old`) is not a tag; `tags: a, #b`
            // (a hash right before a word) is the tag `b`, as notes apps write it.
            if value.hasPrefix("["), let close = value.firstIndex(of: "]") {
                value = String(value[value.index(after: value.startIndex)..<close])
            } else if let comment = value.range(of: #"\s#(\s|$)"#, options: .regularExpression) {
                value = String(value[..<comment.lowerBound])
            }
            for part in value.split(separator: ",") { found += cleaned(String(part)) }
        }
        return found
    }

    private static func cleaned(_ raw: String) -> [String] {
        var value = raw.trimmingCharacters(in: .whitespaces)
        if value.count >= 2, let first = value.first, let last = value.last,
           (first == "\"" || first == "'"), last == first {
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if value.hasPrefix("#") { value.removeFirst() }
        guard !value.isEmpty, (value as NSString).length <= maximumLength,
              !value.contains(where: { $0.isNewline }) else { return [] }
        return [value]
    }

    // MARK: - Inline `#tag`

    private static func leadingIndent(_ line: String) -> Int {
        var width = 0
        for character in line {
            if character == " " { width += 1 } else if character == "\t" { width += 4 - width % 4 } else { break }
            if width >= 4 { return width }
        }
        return width
    }

    private static let hash: unichar = 0x23
    private static let backtick: unichar = 0x60
    private static let backslash: unichar = 0x5C

    private static func inlineTags(in line: String, into collector: inout Collector) {
        let ns = line as NSString
        let length = ns.length
        guard length > 1 else { return }
        // Cheap test first: most lines carry no `#` at all.
        guard ns.range(of: "#").location != NSNotFound else { return }
        let code = codeSpans(in: ns)
        var codeIndex = 0
        var index = 0
        while index < length {
            while codeIndex < code.count, NSMaxRange(code[codeIndex]) <= index { codeIndex += 1 }
            if codeIndex < code.count, NSLocationInRange(index, code[codeIndex]) {
                index = NSMaxRange(code[codeIndex])
                continue
            }
            let character = ns.character(at: index)
            guard character == hash else {
                index += 1
                continue
            }
            let startsWord = index == 0 || isSpace(ns.character(at: index - 1))
            guard startsWord else {
                index += 1
                continue
            }
            var end = index + 1
            var hasNonDigit = false
            while end < length {
                let unit = ns.character(at: end)
                let range = ns.rangeOfComposedCharacterSequence(at: end)
                let piece = ns.substring(with: range)
                guard let scalar = piece.unicodeScalars.first, isTagScalar(scalar) else { break }
                if !(unit >= 0x30 && unit <= 0x39) { hasNonDigit = true }
                end = NSMaxRange(range)
            }
            // A trailing `/` or `-` belongs to the sentence ("#draft-"), not the tag.
            while end > index + 1, [0x2F, 0x2D].contains(ns.character(at: end - 1)) { end -= 1 }
            let tagLength = end - index - 1
            if hasNonDigit, tagLength > 0, tagLength <= maximumLength {
                let tag = ns.substring(with: NSRange(location: index + 1, length: tagLength))
                if tag.contains(where: { !$0.isNumber && $0 != "/" && $0 != "-" && $0 != "_" }) {
                    collector.add(tag)
                }
            }
            index = max(end, index + 1)
        }
    }

    private static func isSpace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x3000 || unit == 0xA0
    }

    private static func isTagScalar(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "_" || scalar == "-" || scalar == "/" { return true }
        let properties = scalar.properties
        return properties.isAlphabetic || properties.numericType != nil || properties.generalCategory == .nonspacingMark
            || properties.generalCategory == .spacingMark
    }

    /// The line's code spans (backtick runs of equal length paired, CommonMark), with a backslash
    /// before a `#` also covered as a one-character span so `\#tag` is skipped.
    private static func codeSpans(in ns: NSString) -> [NSRange] {
        var spans: [NSRange] = []
        var openRuns: [(start: Int, length: Int)] = []
        let length = ns.length
        var index = 0
        while index < length {
            let unit = ns.character(at: index)
            if unit == backslash, index + 1 < length {
                if ns.character(at: index + 1) == hash { spans.append(NSRange(location: index, length: 2)) }
                index += 2
                continue
            }
            guard unit == backtick else {
                index += 1
                continue
            }
            var run = 0
            while index + run < length, ns.character(at: index + run) == backtick { run += 1 }
            if let open = openRuns.firstIndex(where: { $0.length == run }) {
                let start = openRuns[open].start
                spans.append(NSRange(location: start, length: index + run - start))
                openRuns.removeAll()
            } else {
                openRuns.append((index, run))
            }
            index += run
        }
        return spans.sorted { $0.location < $1.location }
    }

    private struct Collector {
        var ordered: [String] = []
        var seen: Set<String> = []

        mutating func add(_ tag: String) {
            let key = MarkdownTags.key(tag)
            guard !key.isEmpty, seen.insert(key).inserted else { return }
            ordered.append(tag)
        }
    }
}

/// One tag across the searched notes: its first-met form and how many notes carry it.
public struct MarkdownTagCount: Identifiable, Equatable, Sendable {
    public var id: String { MarkdownTags.key(tag) }
    public let tag: String
    public let noteCount: Int

    public init(tag: String, noteCount: Int) {
        self.tag = tag
        self.noteCount = noteCount
    }

    /// Most used first, then alphabetical (case-insensitive), the chips' order.
    public static func ranked(_ counts: [MarkdownTagCount]) -> [MarkdownTagCount] {
        counts.sorted { lhs, rhs in
            if lhs.noteCount != rhs.noteCount { return lhs.noteCount > rhs.noteCount }
            return lhs.id < rhs.id
        }
    }
}
