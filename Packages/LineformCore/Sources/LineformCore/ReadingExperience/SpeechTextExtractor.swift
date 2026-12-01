import Foundation

/// Pure conversion from document markdown into a clean spoken string for `SpeechController`.
/// Reuses `markdownBlocks(in:)` and a focused inline-marker-stripping pass so bold/italic/
/// code/link/image punctuation is removed but the words remain, and code / math / mermaid /
/// thematic-rule blocks are skipped entirely (not readable long-form prose). No AV dependency.
public enum SpeechTextExtractor {
    // Uses `MarkdownInlineSyntax` — the one definition every emitter scans with — rather than a
    // private copy. These were copied constants until the intraword-underscore fix had to be made
    // in three places at once: spoken text said "maketestfile" for `make_test_file` long after
    // the screen was corrected. Reading from the shared source is what stops that drifting again.
    private static let boldRegex = MarkdownInlineSyntax.bold
    private static let italicRegex = MarkdownInlineSyntax.italic
    private static let italicAsteriskRegex = MarkdownInlineSyntax.italicAsterisk
    private static let codeRegex = MarkdownInlineSyntax.code
    private static let strikethroughRegex = MarkdownInlineSyntax.strikethrough
    private static let imageRegex = MarkdownInlineSyntax.image
    private static let linkRegex = MarkdownInlineSyntax.link

    /// The spoken text of a whole document (or of a passage that does not start at the document's
    /// beginning: its own front matter is never recognised, since only a document's first line
    /// can open one).
    public static func spokenText(from markdown: String) -> String {
        mapped(from: markdown).text
    }

    /// The spoken text of `range` of `document` (nil = the whole document) with its map back to
    /// the document. The spoken words are exactly `spokenText(from:)`'s for the same source.
    public static func mapped(from document: String, range: NSRange? = nil) -> SpokenTextMap {
        let ns = document as NSString
        let full = NSRange(location: 0, length: ns.length)
        let clamped = range.map { NSIntersectionRange($0, full) } ?? full
        let isWhole = clamped.location == 0 && clamped.length == ns.length
        let source = isWhole ? document : ns.substring(with: clamped)
        return mapped(source: source, baseOffset: clamped.location)
    }

    private static func mapped(source markdown: String, baseOffset: Int) -> SpokenTextMap {
        // CR-stripped: read-aloud must skip a CRLF file's code fences, and an unclosed fence
        // would otherwise swallow (and silence) the rest of the document.
        let split = markdownSourceLines(in: markdown)
        let lines = split.lines
        let lineRanges = split.ranges
        // Only a document's own first line opens front matter: a passage starting at the caret
        // is never read as one.
        let blocks = markdownBlocks(in: lines, lineRanges: lineRanges, recognizesFrontMatter: baseOffset == 0)
        var units = SpokenUnits(baseOffset: baseOffset)
        var cursor = 0
        // The front matter title shows once when the first heading repeats it (the renderer's
        // rule), so it is spoken once too.
        var skipHeadingMatching: MarkdownFrontMatter?

        func lineRange(_ index: Int) -> NSRange {
            lineRanges.indices.contains(index) ? lineRanges[index] : NSRange(location: 0, length: 0)
        }

        for block in blocks {
            let first = cursor
            let last = block.lastLineIndex(totalLines: lines.count)
            cursor = last + 1
            switch block {
            case .lines(let range):
                appendLineRun(lines, range, ranges: lineRanges, skipHeadingMatching: &skipHeadingMatching, into: &units)
            case .blockquote(let quoteLines, _):
                // Only recognized callouts become `.callout` blocks; a plain blockquote reaching here
                // has no callout token, and an UNRECOGNIZED `[!type]` renders literally, so speak the
                // text verbatim to match what's on screen.
                for (offset, quote) in quoteLines.enumerated() {
                    units.append(stripInlineMarkers(quote.text), source: lineRange(first + offset))
                }
            case .callout(_, let title, let body, _):
                if let title {
                    units.append(stripInlineMarkers(title), source: lineRange(first))
                }
                for (offset, quote) in body.enumerated() {
                    units.append(stripInlineMarkers(quote.text), source: lineRange(first + 1 + offset))
                }
            case .list(let items, _):
                for (offset, item) in items.enumerated() {
                    units.append(stripInlineMarkers(item.text), source: lineRange(first + offset))
                }
            case .table(let table, _):
                units.append(rowText(table.headers), source: lineRange(first))
                for (offset, row) in table.rows.enumerated() {
                    units.append(rowText(row), source: lineRange(first + 2 + offset))
                }
            case .image(let alt, let path, _, _):
                units.append(imageSpokenText(alt: alt, path: path), source: lineRange(first))
            case .frontMatter(let frontMatter, _):
                // The header as Read shows it: the title, then the date and the author. Never the
                // raw YAML, never a hidden key.
                let start = lineRange(first).location
                let span = NSRange(location: start, length: max(0, NSMaxRange(lineRange(last)) - start))
                if let title = frontMatter.title {
                    units.append(stripInlineMarkers(title), source: span)
                    skipHeadingMatching = frontMatter
                }
                if let header = frontMatter.headerLine() {
                    units.append(header, source: span)
                }
            case .singleLineMath, .fencedMath, .mermaid, .horizontalRule, .fencedCode, .imageDefinition:
                break // skipped: not readable long-form prose (or, for fencedCode, source code)
            }
        }

        return units.map
    }

    /// Spoken units joined by "\n", each recorded with its source range.
    private struct SpokenUnits {
        let baseOffset: Int
        private var text = ""
        private var length = 0
        private var segments: [SpokenTextMap.Segment] = []

        init(baseOffset: Int) { self.baseOffset = baseOffset }

        /// Appends `text` trimmed, when anything is left.
        mutating func append(_ raw: String, source: NSRange) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            if !segments.isEmpty {
                text += "\n"
                length += 1
            }
            let unitLength = (trimmed as NSString).length
            segments.append(SpokenTextMap.Segment(
                spokenRange: NSRange(location: length, length: unitLength),
                sourceRange: NSRange(location: source.location + baseOffset, length: source.length)
            ))
            text += trimmed
            length += unitLength
        }

        var map: SpokenTextMap { SpokenTextMap(text: text, segments: segments, baseOffset: baseOffset) }
    }

    static func stripInlineMarkers(_ line: String) -> String {
        let nsLine = line as NSString
        guard nsLine.length > 0 else { return "" }
        var result = ""
        var location = 0
        // Inline math (`$…$`, `\(…\)`, and their display forms) is skipped, like block math: it is
        // LaTeX source, not prose, and spoken it is "backslash frac…". It competes with the regex
        // tokens by position, as in `MarkdownPreviewRenderer.inlineWithMath`, and comes from the
        // renderer's own detector — so `see \(note\)`, which the screen draws as "see (note)",
        // is read as exactly that.
        let mathSpans = MathDelimiters.inlineSpans(in: line)
        while location < nsLine.length {
            var next = nextToken(in: line, nsLine: nsLine, from: location)
            if let span = mathSpans.first(where: { $0.range.location >= location }),
               next.map({ span.range.location < $0.range.location }) ?? true {
                next = Token(range: span.range, replacement: "")
            }
            guard let token = next else {
                // Plain runs are unescaped, as on screen — read-aloud must not say "backslash".
                result += MarkdownInlineSyntax.unescape(nsLine.substring(from: location))
                break
            }
            if token.range.location > location {
                result += MarkdownInlineSyntax.unescape(
                    nsLine.substring(with: NSRange(location: location, length: token.range.location - location))
                )
            }
            result += token.replacement
            location = token.range.location + token.range.length
        }
        return result
    }

    // MARK: - Block helpers

    private static func appendLineRun(
        _ lines: [String],
        _ range: Range<Int>,
        ranges: [NSRange],
        skipHeadingMatching: inout MarkdownFrontMatter?,
        into units: inout SpokenUnits
    ) {
        // A plain ``` / ~~~ code fence is now routed to its own `.fencedCode` block by
        // `markdownBlocks(in:)` before a `.lines` run is ever formed, so this should never see a
        // fence delimiter in practice. The guard is kept defensively (cheap, and matches the
        // brief's original design) in case a future grouping change reintroduces mixed content.
        var openFenceMarker: (character: Character, length: Int)?
        for index in range {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if MermaidFence.isFenceDelimiter(trimmed) {
                if let open = openFenceMarker {
                    if MermaidFence.isClosingFence(trimmed, matching: open) {
                        openFenceMarker = nil
                    }
                } else {
                    openFenceMarker = MermaidFence.openingMarker(trimmed)
                }
                continue // the ``` / ~~~ delimiter itself is never spoken
            }
            if openFenceMarker != nil { continue } // fenced code contents are skipped
            let source = ranges.indices.contains(index) ? ranges[index] : NSRange(location: 0, length: 0)
            if let heading = MarkdownHeadingParser.heading(in: line) {
                if let frontMatter = skipHeadingMatching {
                    // Only the document's FIRST heading can repeat the title.
                    skipHeadingMatching = nil
                    if frontMatter.titleMatches(heading: heading.title) { continue }
                }
                units.append(stripInlineMarkers(heading.title), source: source)
            } else {
                units.append(stripInlineMarkers(line), source: source)
            }
        }
    }

    private static func rowText(_ cells: [String]) -> String {
        cells
            .map { stripInlineMarkers($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// A standalone `.image` block's spoken text: the alt text, stripped of inline markers, or —
    /// when there is no alt — the URL's filename so a lone image still reads as something. Mirrors
    /// `imageToken`'s inline fallback. Never resolves or touches the file.
    private static func imageSpokenText(alt: String, path: String) -> String {
        let trimmedAlt = alt.trimmingCharacters(in: .whitespaces)
        if !trimmedAlt.isEmpty {
            return stripInlineMarkers(trimmedAlt)
        }
        // A base64 picture has no file name to speak.
        let filename = EmbeddedImageData.isDataImage(path) ? "" : imageFilename(from: path)
        return filename.isEmpty ? String(localized: "Image", bundle: .module) : filename
    }

    // MARK: - Inline token scan

    private struct Token {
        var range: NSRange
        var replacement: String
    }

    private static func nextToken(in line: String, nsLine: NSString, from location: Int) -> Token? {
        var earliest: Token?

        func consider(_ candidate: Token?) {
            guard let candidate else { return }
            if let current = earliest, current.range.location <= candidate.range.location { return }
            earliest = candidate
        }

        func captured(_ regex: NSRegularExpression) -> Token? {
            let searchRange = NSRange(location: location, length: nsLine.length - location)
            guard let match = regex.firstMatch(in: line, range: searchRange) else { return nil }
            let inner = nsLine.substring(with: match.range(at: 1))
            // A code span's contents are literal — never stripped, unescaped, or math-detected —
            // so `\(x\)` or `\*` inside backticks is spoken exactly as the screen draws it.
            if regex === codeRegex { return Token(range: match.range, replacement: inner) }
            return Token(range: match.range, replacement: stripInlineMarkers(inner))
        }

        consider(captured(boldRegex))
        consider(captured(italicRegex))
        consider(captured(italicAsteriskRegex))
        consider(captured(codeRegex))
        consider(captured(strikethroughRegex))
        consider(imageToken(in: line, nsLine: nsLine, from: location))
        consider(captured(linkRegex))
        return earliest
    }

    /// `![alt](url)` → the alt text, or the URL's filename when there is no alt (so a lone image
    /// still reads as something). Never resolves or touches the file — pure string work.
    private static func imageToken(in line: String, nsLine: NSString, from location: Int) -> Token? {
        let searchRange = NSRange(location: location, length: nsLine.length - location)
        guard let match = imageRegex.firstMatch(in: line, range: searchRange) else { return nil }
        let alt = nsLine.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
        let replacement: String
        if !alt.isEmpty {
            replacement = stripInlineMarkers(alt)
        } else {
            let filename = imageFilename(from: nsLine.substring(with: match.range(at: 2)))
            // App-synthesized, not lifted from the document: the same role as
            // MarkdownPreviewRenderer's placeholder, and read in the system voice's language
            // (SpeechController sets no `AVSpeechUtterance.voice`).
            replacement = filename.isEmpty ? String(localized: "Image", bundle: .module) : filename
        }
        return Token(range: match.range, replacement: replacement)
    }

    private static func imageFilename(from url: String) -> String {
        let path = url.split(separator: "?", maxSplits: 1).first.map(String.init) ?? url
        let withoutFragment = path.split(separator: "#", maxSplits: 1).first.map(String.init) ?? path
        let last = withoutFragment.split(separator: "/").last.map(String.init) ?? withoutFragment
        return last.trimmingCharacters(in: .whitespaces)
    }
}
