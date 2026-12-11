import AppKit

// Extracted from QuickLookPreviewProvider.swift so the renderer is a pure, AppKit-only type
// that compiles into LineformTests (PreviewViewController stays behind, importing QuickLookUI).

enum QuickLookMarkdownRenderer {
    // Matches the app's ReadingProfile.original defaults
    private static let bodyFontSize: CGFloat = 17
    private static let lineHeightMultiple: CGFloat = 1.5
    private static let paragraphSpacing: CGFloat = 12
    private static let letterSpacing: CGFloat = 0.5
    private static let listIndentStep: CGFloat = 24
    private static let listMarkerColumn: CGFloat = 22
    private static let blockquoteIndentStep: CGFloat = 22

    // Heading size boosts matching MarkdownPreviewRenderer
    private static let headingSizeBoosts: [Int: CGFloat] = [
        1: 11, 2: 3, 3: 2, 4: 1, 5: 0, 6: 0
    ]

    static func render(_ text: String) -> NSAttributedString {
        let output = NSMutableAttributedString(string: "")
        // CRLF endings are stripped here for the same reason the app strips them in
        // `markdownSourceLines(in:)` — this appex cannot import that file, so it mirrors it by
        // hand. Without it a Windows-authored file's closing ``` reads as "```\r", no fence ever
        // closes, and Finder previews the rest of the document as one code block. No source
        // offsets are kept here, so a plain strip is enough.
        var lines = text.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        // A leading UTF-8 BOM is stripped like the `\r`, mirroring `markdownSourceLines`. Without
        // it the first line of a Notepad-authored file has an invisible U+FEFF before its marker,
        // so its heading, front matter, list marker, and opening fence all fail to match — Finder
        // previewed the whole document differently from the app for every BOM'd file.
        if let first = lines.first, first.unicodeScalars.first == "\u{FEFF}" {
            lines[0] = String(first.unicodeScalars.dropFirst())
        }
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let themeTextColor = NSColor.labelColor

        var inCodeBlock = false
        /// The delimiter character of the open fence, so a `~~~` block is not closed by an inner
        /// ` ``` ` line (and vice versa) — the app matches fences per CommonMark and this file is a
        /// hand-copy of the app's rules, which is exactly why it has to be checked rather than
        /// assumed. `~~~` was previously not recognised as a fence at all, so a `~~~` code block
        /// rendered in the Finder preview as prose with its delimiters showing.
        var openFence: (character: Character, length: Int)?
        var codeBlockLines: [String] = []
        var listStack: [(type: String, indent: Int)] = []
        var listIndexCounters: [Int] = []
        var inBlockquote = false
        var inTable = false
        var tableRows: [[String]] = []
        var paragraphBuffer: [String] = []
        var openMathClosing: String?
        var mathBlockLines: [String] = []

        func appendVerbatimMath(_ source: [String]) {
            let attrs = bodyAttributes()
            output.append(NSAttributedString(string: source.joined(separator: "\n") + "\n", attributes: attrs))
        }

        func flushParagraph() {
            if !paragraphBuffer.isEmpty {
                // Inline formatting runs PER SOURCE LINE, then the lines are joined with a space:
                // the app's inline pass is line-local, so joining first let a `$…$`, `**…**`, or
                // link split across two source lines format in Finder while the app drew it
                // literally.
                let attrs = bodyAttributes()
                for (offset, bufferedLine) in paragraphBuffer.enumerated() {
                    if offset > 0 { output.append(NSAttributedString(string: " ", attributes: attrs)) }
                    output.append(applyInlineFormatting(to: bufferedLine, baseAttributes: attrs))
                }
                output.append(NSAttributedString(string: "\n", attributes: attrs))
                paragraphBuffer = []
            }
        }

        func closeAllLists() {
            while !listStack.isEmpty {
                listStack.removeLast()
                // List closure doesn't add visual text; spacing is handled by paragraph styles
            }
            // Reset ordered-list numbering so a later numbered list restarts at 1 rather than
            // continuing from the previous list's last index (e.g. 4, 5, 6…).
            listIndexCounters = []
        }

        func appendParagraph(text: String, attributes: [NSAttributedString.Key: Any] = [:]) {
            var attrs = bodyAttributes()
            attrs.merge(attributes) { _, new in new }
            output.append(applyInlineFormatting(to: text, baseAttributes: attrs))
            output.append(NSAttributedString(string: "\n", attributes: attrs))
        }

        func listIndex(at level: Int) -> Int {
            while listIndexCounters.count <= level {
                listIndexCounters.append(0)
            }
            listIndexCounters[level] += 1
            return listIndexCounters[level]
        }

        // A GFM table delimiter row: only dashes, colons, pipes and spaces, with ≥1 dash.
        func isTableDelimiterRow(_ line: String) -> Bool {
            let candidate = line.trimmingCharacters(in: .whitespaces)
            guard candidate.contains("-") else { return false }
            return candidate.allSatisfy { $0 == "-" || $0 == ":" || $0 == "|" || $0 == " " }
        }

        // Front matter as the app's Read shows it (`MarkdownFrontMatter`, mirrored by hand in
        // `QuickLookFrontMatter`): a small "date · author" line, then the title as the heading;
        // the YAML never shows. A first heading that repeats the title shows once.
        var firstBodyLine = 0
        var titleToSkip: String?
        if let header = QuickLookFrontMatter.header(lines: lines) {
            firstBodyLine = header.closingIndex + 1
            if let kicker = header.kicker {
                var attrs = bodyAttributes()
                attrs[.font] = NSFont.systemFont(ofSize: max(11, bodyFontSize * QuickLookFrontMatter.lineScale))
                attrs[.foregroundColor] = NSColor.secondaryLabelColor
                attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: header.title == nil ? paragraphSpacing : 2)
                output.append(NSAttributedString(string: kicker + "\n", attributes: attrs))
            }
            if let title = header.title {
                let font = NSFont.boldSystemFont(ofSize: bodyFontSize + (headingSizeBoosts[1] ?? 0))
                var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: themeTextColor]
                attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing + 4)
                attrs[.kern] = letterSpacing
                output.append(applyInlineFormatting(to: title, baseAttributes: attrs))
                output.append(NSAttributedString(string: "\n", attributes: attrs))
                titleToSkip = QuickLookFrontMatter.comparable(title)
            }
        }

        // Labels of every reference definition outside code fences, mirroring
        // `MarkdownReferenceDefinition.collect` (the appex cannot import it): an own-line
        // `![alt][label]` is a picture only when its label is defined, exactly as in the app.
        let definedLabels = referenceDefinitionLabels(in: lines)

        for (index, line) in lines.enumerated() {
            if index < firstBodyLine { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Code blocks, per CommonMark and mirroring `MermaidFence` in the app: a fence is 3+
            // of the same ` or ~, and a CLOSING fence must use the same character, a run at least
            // as long as the opener's, and nothing but whitespace after the run. Matching only the
            // character meant a ``` ` ``` inside a ```` ```` ```` block closed it early and the rest
            // of the block rendered as prose, and an info string on a closing line ("```swift")
            // was treated as a close.
            let fence: (character: Character, length: Int)? = {
                guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
                let length = trimmed.prefix { $0 == first }.count
                return length >= 3 ? (first, length) : nil
            }()
            let closesOpenFence: Bool = {
                guard let fence, inCodeBlock, let open = openFence else { return false }
                guard fence.character == open.character, fence.length >= open.length else { return false }
                return trimmed.dropFirst(fence.length).allSatisfy { $0 == " " || $0 == "\t" }
            }()

            // Display math, mirroring `markdownBlocks`, which checks math BEFORE code fences:
            // a fence-shaped line inside `$$`/`\[` is math body, not a code block. A block is
            // `$$ … $$` or `\[ … \]` on their own lines (a `\]` never closes `$$`, nor the reverse;
            // an unclosed opener runs to the end of the document), or one line that is exactly one
            // display span. The appex has no math typesetter, so it shows the LaTeX SOURCE
            // verbatim, delimiters included — never unescaped and never run through emphasis.
            if !inCodeBlock {
                if let closing = openMathClosing {
                    mathBlockLines.append(line)
                    if trimmed == closing {
                        appendVerbatimMath(mathBlockLines)
                        openMathClosing = nil
                        mathBlockLines = []
                    }
                    continue
                }
                if trimmed == "$$" || trimmed == "\\[" {
                    flushParagraph()
                    closeAllLists()
                    openMathClosing = trimmed == "$$" ? "$$" : "\\]"
                    mathBlockLines = [line]
                    continue
                }
                if isSingleLineMathBlock(trimmed) {
                    flushParagraph()
                    closeAllLists()
                    appendVerbatimMath([trimmed])
                    continue
                }
            }

            if let fence, !inCodeBlock || closesOpenFence {
                if inCodeBlock {
                    let codeText = codeBlockLines.joined(separator: "\n") + "\n"
                    let codeFont = NSFont.monospacedSystemFont(ofSize: bodyFontSize, weight: .regular)
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: codeFont,
                        .foregroundColor: themeTextColor
                    ]
                    attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
                    output.append(NSAttributedString(string: codeText, attributes: attrs))
                    inCodeBlock = false
                    openFence = nil
                    codeBlockLines = []
                } else {
                    flushParagraph()
                    closeAllLists()
                    inCodeBlock = true
                    openFence = fence
                }
                continue
            }

            if inCodeBlock {
                codeBlockLines.append(line)
                continue
            }

            // Empty line
            if trimmed.isEmpty {
                flushParagraph()
                if inBlockquote {
                    inBlockquote = false
                }
                if inTable {
                    output.append(renderTable(tableRows))
                    tableRows = []
                    inTable = false
                }
                continue
            }

            // A picture embedded as base64 (`[image1]: data:image/png;base64,…`, Codex / Google
            // Docs exports): its definition line is never shown — the app hides it too — and the
            // appex draws no pictures, so its use below reads as the 🖼 placeholder.
            if let definition = referenceDefinition(line),
               definition.destination.lowercased().hasPrefix("data:image/"),
               index == 0 || lines[index - 1].trimmingCharacters(in: .whitespaces).isEmpty || referenceDefinition(lines[index - 1]) != nil {
                continue
            }
            if let reference = ownLineReferenceImage(trimmed), definedLabels.contains(reference.label) {
                flushParagraph()
                closeAllLists()
                let label = reference.alt.isEmpty ? "Image" : reference.alt
                var attrs = bodyAttributes()
                attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
                output.append(NSAttributedString(string: "🖼 \(label)\n", attributes: attrs))
                continue
            }

            // Table detection (GFM): a row contains a pipe, and either we're already inside a
            // table or the NEXT line is a delimiter row (dashes/colons/pipes). The leading pipe
            // is optional per GFM, so we don't require hasPrefix("|"); the lookahead keeps a
            // stray "a | b" in prose from being mistaken for a table.
            if trimmed.contains("|"),
               inTable || (index + 1 < lines.count && isTableDelimiterRow(lines[index + 1])) {
                flushParagraph()
                closeAllLists()
                inTable = true

                // A delimiter row (---|:--:) sets alignment and carries no cell text — skip it.
                if isTableDelimiterRow(trimmed) {
                    continue
                }

                // Split on pipes and drop only the empty cells created by an optional
                // leading/trailing pipe — never a real first/last column.
                var cells = trimmed.split(separator: "|", omittingEmptySubsequences: false)
                    .map { String($0).trimmingCharacters(in: .whitespaces) }
                if cells.first == "" { cells.removeFirst() }
                if cells.last == "" { cells.removeLast() }
                tableRows.append(cells)
                continue
            }

            // Headings
            var handledAsHeading = false
            for level in 1...6 {
                let prefix = String(repeating: "#", count: level) + " "
                if trimmed.hasPrefix(prefix) {
                    flushParagraph()
                    closeAllLists()
                    let content = String(trimmed.dropFirst(prefix.count))
                    // Only the document's first heading can repeat the front matter title.
                    if let title = titleToSkip {
                        titleToSkip = nil
                        if QuickLookFrontMatter.comparable(content) == title {
                            handledAsHeading = true
                            break
                        }
                    }
                    let headingSize = bodyFontSize + (headingSizeBoosts[level] ?? 0)
                    let font = NSFont.boldSystemFont(ofSize: headingSize)
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: themeTextColor
                    ]
                    let spacing = paragraphSpacing + (level <= 2 ? 4 : 0)
                    attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: spacing)
                    attrs[.kern] = letterSpacing
                    output.append(applyInlineFormatting(to: content, baseAttributes: attrs))
                    output.append(NSAttributedString(string: "\n", attributes: attrs))
                    handledAsHeading = true
                    break
                }
            }
            if handledAsHeading { continue }

            // Horizontal rule
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                closeAllLists()
                let ruleColor = themeTextColor.withAlphaComponent(0.22)
                let ruleFont = NSFont.systemFont(ofSize: bodyFontSize)
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: ruleFont,
                    .foregroundColor: ruleColor
                ]
                attrs[.paragraphStyle] = paragraphStyle(lineHeight: 1.0, spacing: paragraphSpacing)
                output.append(NSAttributedString(string: "\n\u{2014}\u{2014}\u{2014}\u{2014}\u{2014}\u{2014}\u{2014}\u{2014}\n", attributes: attrs))
                continue
            }

            // Blockquote
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                closeAllLists()
                if !inBlockquote {
                    inBlockquote = true
                }
                let content = String(trimmed.dropFirst(2))
                let color = themeTextColor.withAlphaComponent(0.8)
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: bodyFont,
                    .foregroundColor: color
                ]
                let style = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
                style.headIndent = blockquoteIndentStep
                style.firstLineHeadIndent = blockquoteIndentStep
                attrs[.paragraphStyle] = style
                attrs[.kern] = letterSpacing
                output.append(applyInlineFormatting(to: content, baseAttributes: attrs))
                output.append(NSAttributedString(string: "\n", attributes: attrs))
                continue
            }

            // List items
            let listMatch = matchListItem(line)
            if let match = listMatch {
                flushParagraph()

                let currentIndent = match.indent
                let listType = match.type

                if listStack.isEmpty {
                    listStack.append((type: listType, indent: currentIndent))
                } else {
                    let lastList = listStack.last!
                    if currentIndent > lastList.indent {
                        listStack.append((type: listType, indent: currentIndent))
                    } else if currentIndent < lastList.indent {
                        while !listStack.isEmpty && listStack.last!.indent > currentIndent {
                            listStack.removeLast()
                        }
                        if listStack.isEmpty || listStack.last!.type != listType {
                            listStack.append((type: listType, indent: currentIndent))
                        }
                    } else if lastList.type != listType {
                        listStack.removeLast()
                        listStack.append((type: listType, indent: currentIndent))
                    }
                }

                let level = listStack.count - 1
                let marker = listType == "ul" ? "\u{2022}" : "\(listIndex(at: level))."
                let content = match.content

                let color = themeTextColor
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: bodyFont,
                    .foregroundColor: color
                ]
                let style = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing / 2)
                let baseIndent = CGFloat(level) * listIndentStep
                style.headIndent = baseIndent + listMarkerColumn
                style.firstLineHeadIndent = baseIndent
                style.tabStops = [NSTextTab(textAlignment: .left, location: baseIndent + listMarkerColumn, options: [:])]
                attrs[.paragraphStyle] = style
                attrs[.kern] = letterSpacing
                output.append(NSAttributedString(string: marker + "\t", attributes: attrs))
                output.append(applyInlineFormatting(to: content, baseAttributes: attrs))
                output.append(NSAttributedString(string: "\n", attributes: attrs))
                continue
            }

            // Regular paragraph text
            closeAllLists()
            if inBlockquote {
                inBlockquote = false
            }
            paragraphBuffer.append(trimmed)
        }

        // A document that ENDS inside a fence still has to render its body. The loop only emitted
        // `codeBlockLines` when a CLOSING fence arrived, so an unterminated block — a note that
        // ends with a code sample, or a file being written — showed everything after the opener as
        // nothing at all in Finder. The app renders it as code; so does this now.
        if inCodeBlock, !codeBlockLines.isEmpty {
            let codeFont = NSFont.monospacedSystemFont(ofSize: bodyFontSize, weight: .regular)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: codeFont,
                .foregroundColor: themeTextColor
            ]
            attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
            output.append(NSAttributedString(string: codeBlockLines.joined(separator: "\n") + "\n", attributes: attrs))
        }

        if openMathClosing != nil {
            appendVerbatimMath(mathBlockLines)
        }

        flushParagraph()
        closeAllLists()
        if inTable {
            output.append(renderTable(tableRows))
        }

        return output
    }

    // MARK: - Inline formatting

    private enum InlineStyle { case code, image, link, bold, italic, strikethrough, math }

    /// One math span: UTF-16 range (delimiters included) and whether it is display-style.
    struct MathRange: Equatable {
        let range: NSRange
        let isDisplay: Bool
    }

    /// Math spans in one line — `$…$`, `$$…$$`, `\(…\)`, `\[…\]`. A HAND-MIRROR of
    /// `MathDelimiters.inlineSpans` (pandoc `$` rules, escape-pair stepping, the backslash prose
    /// rule, and the "no closer remains" memoization that keeps a `$`-dense line linear) — this
    /// target cannot import the app's file, which links SwiftMath. Agreement on ranges AND style is
    /// asserted by `BackslashMathDelimiterTests` over a corpus and a seeded fuzz, not believed.
    static func mathRanges(in line: String) -> [MathRange] {
        let chars = Array(line)
        let n = chars.count
        var utf16At: [Int] = [0]
        for c in chars { utf16At.append(utf16At.last! + c.utf16.count) }
        func range(_ start: Int, _ endExclusive: Int) -> NSRange {
            NSRange(location: utf16At[start], length: utf16At[endExclusive] - utf16At[start])
        }

        var spans: [MathRange] = []
        var noInlineCloser = false, noDisplayCloser = false, noParenCloser = false, noBracketCloser = false
        var i = 0
        while i < n {
            let c = chars[i]
            if c == "\\", i + 1 < n {
                let next = chars[i + 1]
                if next == "(" || next == "[" {
                    let isParen = next == "("
                    if !(isParen ? noParenCloser : noBracketCloser) {
                        if let close = backslashClose(chars, from: i + 2, closing: isParen ? ")" : "]") {
                            if contentIsMath(chars[(i + 2)..<close]) {
                                spans.append(MathRange(range: range(i, close + 2), isDisplay: !isParen))
                                i = close + 2
                                continue
                            }
                        } else if isParen {
                            noParenCloser = true
                        } else {
                            noBracketCloser = true
                        }
                    }
                }
                i += 2
                continue
            }
            if c == "$" {
                if i + 1 < n, chars[i + 1] == "$" {
                    if !noDisplayCloser, let close = displayClose(chars, from: i + 2) {
                        spans.append(MathRange(range: range(i, close + 2), isDisplay: true))
                        i = close + 2
                        continue
                    }
                    noDisplayCloser = true
                    i += 2
                    continue
                } else if !noInlineCloser, let close = inlineClose(chars, openAt: i) {
                    spans.append(MathRange(range: range(i, close + 1), isDisplay: false))
                    i = close + 1
                    continue
                } else if !noInlineCloser, i + 1 < n, !chars[i + 1].isWhitespace {
                    noInlineCloser = true
                }
            }
            i += 1
        }
        return spans
    }

    private static func inlineClose(_ chars: [Character], openAt open: Int) -> Int? {
        let next = open + 1
        guard next < chars.count, !chars[next].isWhitespace else { return nil }
        var j = next
        while j < chars.count {
            if chars[j] == "\\", j + 1 < chars.count { j += 2; continue }
            if chars[j] == "$" {
                let followedByDigit = j + 1 < chars.count && chars[j + 1].isNumber
                if !chars[j - 1].isWhitespace && !followedByDigit { return j }
            }
            j += 1
        }
        return nil
    }

    private static func displayClose(_ chars: [Character], from start: Int) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "\\" { j += 2; continue }
            if chars[j] == "$", chars[j + 1] == "$" { return j > start ? j : nil }
            j += 1
        }
        return nil
    }

    private static func backslashClose(_ chars: [Character], from start: Int, closing: Character) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "\\" {
                if chars[j + 1] == closing { return j }
                j += 2
                continue
            }
            j += 1
        }
        return nil
    }

    /// Mirror of `MathBlockFence.singleLineBlock`: the trimmed line is exactly one display span.
    /// `$$a$$ and $$b$$`-style lines are excluded by the same "one span covering the line" test,
    /// which for `$$` agrees with the app's `!inner.contains("$$")` guard.
    static func isSingleLineMathBlock(_ trimmed: String) -> Bool {
        let spans = mathRanges(in: trimmed)
        return spans.count == 1 && spans[0].isDisplay
            && spans[0].range == NSRange(location: 0, length: (trimmed as NSString).length)
    }

    /// Mirror of `MathDelimiters.backslashContentIsMath`: math unless the content reads as prose.
    private static func contentIsMath(_ content: ArraySlice<Character>) -> Bool {
        let trimmed = String(content).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains(where: { "\\^_{}=".contains($0) }) { return true }
        var run = 0
        for c in trimmed {
            run = c.isLetter ? run + 1 : 0
            if run >= 3 { return false }
        }
        return true
    }

    private struct InlineMatch {
        let range: NSRange           // full token incl. markers, in the source string
        let style: InlineStyle
        let inner: String            // display text (link text / emphasized text / code body)
        let url: String?             // link destination, else nil
    }

    // Ordered by precedence: earlier patterns win a tie at the same start location, so a
    // `**` is claimed as bold, not italic, and a delimiter inside code stays literal.
    // `(?<!\\)` on each opener lets a backslash-escaped marker fall through to plain text.
    private static let inlinePatterns: [(InlineStyle, NSRegularExpression)] = {
        func rx(_ p: String) -> NSRegularExpression {
            // swiftlint:disable:next force_try
            try! NSRegularExpression(pattern: p)
        }
        return [
            (.code,          rx(#"(?<!\\)`([^`]+)`"#)),
            // Before `.link`, and mirroring `MarkdownInlineSyntax.image` for the same reason the
            // app considers images first: an image's `[alt](path)` is a link as far as the link
            // pattern can tell, so without this the pattern claimed it and left the `!` behind as
            // literal text — Finder showed "!a picture", underlined and accent-coloured as a link,
            // for a line the app draws as a picture.
            (.image,         rx(#"(?<!\\)!\[([^\]\n]*)\]\(([^)\n]+)\)"#)),
            // Link TEXT must be non-empty, mirroring `MarkdownInlineSyntax.link`. Allowing an
            // empty one made `[](url)` a link with nothing in it, so the appex CONSUMED the
            // whole construct and Finder showed a blank where the app shows the literal text.
            // Destination non-empty too, mirroring `MarkdownInlineSyntax`. Accepting an empty one
            // made `[text]()` a link in Finder and literal text in the app.
            (.link,          rx(#"(?<!\\)\[([^\]\n]+)\]\(([^)\n]+)\)"#)),
            (.bold,          rx(#"(?<!\\)\*\*([^*]+)\*\*"#)),
            // Deliberately no `__bold__`: the app does not render it, and reading it here made
            // Finder show a Python `__init__` as bold "init" while the app showed the real word.
            // Emphasis rules are mirrored from `MarkdownInlineSyntax` so the two surfaces agree.
            (.italic,        rx(#"(?<!\\)\*([^*\s][^*]*[^*\s]|[^*\s])\*"#)),
            (.italic,        rx(#"(?<![\w\\])_([^_]+)_(?![\w])"#)),
            (.strikethrough, rx(#"(?<!\\)~~([^~]+)~~"#)),
        ]
    }()

    /// Applies inline Markdown over `plain`, removing markers and layering inline attributes
    /// onto `baseAttributes` (which carry the block's font/color/paragraph style). Line-local:
    /// `plain` is a single already-block-classified line's text. Precedence: code, link, bold,
    /// italic, strikethrough (code/link contents recurse so bold-in-link works; code is literal).
    static func applyInlineFormatting(
        to plain: String,
        baseAttributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        let ns = plain as NSString
        let result = NSMutableAttributedString()
        var cursor = 0
        let mathRanges = Self.mathRanges(in: plain).map(\.range)

        while cursor < ns.length {
            var found = earliestInlineMatch(in: ns, from: cursor)
            // Math competes by position, as in the app's `inlineWithMath`: earlier wins.
            if let math = mathRanges.first(where: { $0.location >= cursor }),
               found.map({ math.location < $0.range.location }) ?? true {
                found = InlineMatch(range: math, style: .math, inner: ns.substring(with: math), url: nil)
            }
            guard let match = found else { break }
            if match.range.location > cursor {
                let pre = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(NSAttributedString(string: unescapeInline(pre), attributes: baseAttributes))
            }
            result.append(styledToken(match, baseAttributes: baseAttributes))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            let rest = ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
            result.append(NSAttributedString(string: unescapeInline(rest), attributes: baseAttributes))
        }
        return result
    }

    private static func earliestInlineMatch(in ns: NSString, from start: Int) -> InlineMatch? {
        let searchRange = NSRange(location: start, length: ns.length - start)
        var best: (match: NSTextCheckingResult, style: InlineStyle)?
        for (style, regex) in inlinePatterns {
            guard let m = regex.firstMatch(in: ns as String, options: [], range: searchRange) else { continue }
            if best == nil || m.range.location < best!.match.range.location {
                best = (m, style)
            }
            // An earliest-possible match (at `start`) from an earlier pattern can't be beaten.
            if best!.match.range.location == start { break }
        }
        guard let picked = best else { return nil }
        let inner = ns.substring(with: picked.match.range(at: 1))
        // Images carry their destination too — the placeholder label falls back to its filename.
        let hasDestination = picked.style == .link || picked.style == .image
        let url: String? = hasDestination && picked.match.numberOfRanges > 2
            ? ns.substring(with: picked.match.range(at: 2))
            : nil
        return InlineMatch(range: picked.match.range, style: picked.style, inner: inner, url: url)
    }

    /// The destination's filename, query and fragment removed. Mirrors
    /// `MarkdownPreviewRenderer.imageFilename` so the placeholder label matches the app's.
    private static func imageFilename(from url: String) -> String {
        // A base64 picture has no file name (mirrors the app).
        if url.lowercased().hasPrefix("data:image/") { return "" }
        let path = url.split(separator: "?", maxSplits: 1).first.map(String.init) ?? url
        let withoutFragment = path.split(separator: "#", maxSplits: 1).first.map(String.init) ?? path
        let last = withoutFragment.split(separator: "/").last.map(String.init) ?? withoutFragment
        return last.trimmingCharacters(in: .whitespaces)
    }

    private static func styledToken(
        _ match: InlineMatch,
        baseAttributes: [NSAttributedString.Key: Any]
    ) -> NSAttributedString {
        switch match.style {
        case .image:
            // The appex draws no pictures — it has no access to the document's folder and never
            // fetches a remote URL — so an image reads as a placeholder, with no link styling.
            // The LABEL mirrors `MarkdownPreviewRenderer.imageToken` exactly: alt text, else the
            // destination's filename, else "Image". Showing a bare alt (and nothing at all for an
            // empty one) meant Finder silently dropped a line the app draws as a picture.
            let filename = imageFilename(from: match.url ?? "")
            let label = match.inner.isEmpty ? (filename.isEmpty ? "Image" : filename) : match.inner
            return NSAttributedString(string: "🖼 \(label)", attributes: baseAttributes)
        case .math:
            return NSAttributedString(string: match.inner, attributes: baseAttributes)   // source, verbatim
        case .code:
            var attrs = baseAttributes
            let size = (baseAttributes[.font] as? NSFont)?.pointSize ?? bodyFontSize
            attrs[.font] = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            attrs[.backgroundColor] = NSColor.labelColor.withAlphaComponent(0.08)
            return NSAttributedString(string: match.inner, attributes: attrs)   // literal contents
        case .link:
            let inner = applyInlineFormatting(to: match.inner, baseAttributes: baseAttributes)
            let styled = NSMutableAttributedString(attributedString: inner)
            let full = NSRange(location: 0, length: styled.length)
            // Quick Look previews render in Finder/Spotlight, an unattended context, so only
            // make web/mail links clickable — never file:// or other schemes from doc content.
            if let urlString = match.url, let url = URL(string: urlString),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "mailto" {
                styled.addAttribute(.link, value: url, range: full)
            }
            styled.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: full)
            styled.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: full)
            return styled
        case .bold:
            return recursed(match.inner, baseAttributes: baseAttributes, adding: .bold)
        case .italic:
            return recursed(match.inner, baseAttributes: baseAttributes, adding: .italic)
        case .strikethrough:
            let inner = applyInlineFormatting(to: match.inner, baseAttributes: baseAttributes)
            let styled = NSMutableAttributedString(attributedString: inner)
            styled.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                                range: NSRange(location: 0, length: styled.length))
            return styled
        }
    }

    private static func recursed(
        _ inner: String,
        baseAttributes: [NSAttributedString.Key: Any],
        adding trait: NSFontDescriptor.SymbolicTraits
    ) -> NSAttributedString {
        var childBase = baseAttributes
        childBase[.font] = fontAdding(trait, to: baseAttributes[.font] as? NSFont)
        return applyInlineFormatting(to: inner, baseAttributes: childBase)
    }

    // MARK: Reference definitions (mirror of `MarkdownReferenceDefinition`)

    private static let definitionPattern = try! NSRegularExpression(
        pattern: #"^ {0,3}\[((?:[^\]\\\n]|\\.){1,999})\]:[ \t]*(?:<([^<>\n]*)>|([^\s<][^\s]*))(?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'|\([^)\n]*\)))?[ \t]*$"#
    )
    private static let referenceImagePattern = try! NSRegularExpression(pattern: #"^!\[([^\]\n]*)\](?:\[([^\]\n]*)\])?$"#)

    static func normalizedLabel(_ label: String) -> String {
        label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    static func referenceDefinition(_ line: String) -> (label: String, destination: String)? {
        guard line.trimmingCharacters(in: .whitespaces).hasPrefix("[") else { return nil }
        let ns = line as NSString
        guard let match = definitionPattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let label = ns.substring(with: match.range(at: 1))
        guard !label.hasPrefix("^"), !normalizedLabel(label).isEmpty else { return nil }
        let bracketed = match.range(at: 2)
        let destination = bracketed.location != NSNotFound ? ns.substring(with: bracketed) : ns.substring(with: match.range(at: 3))
        return (label, destination)
    }

    static func ownLineReferenceImage(_ trimmed: String) -> (alt: String, label: String)? {
        guard trimmed.hasPrefix("![") else { return nil }
        let ns = trimmed as NSString
        guard let match = referenceImagePattern.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let alt = ns.substring(with: match.range(at: 1))
        let labelRange = match.range(at: 2)
        let raw = (labelRange.location == NSNotFound || labelRange.length == 0) ? alt : ns.substring(with: labelRange)
        let label = normalizedLabel(raw)
        return label.isEmpty ? nil : (alt, label)
    }

    static func referenceDefinitionLabels(in lines: [String]) -> Set<String> {
        var labels: Set<String> = []
        var open: (character: Character, length: Int)?
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let first = trimmed.first, first == "`" || first == "~" {
                let run = trimmed.prefix { $0 == first }.count
                if run >= 3 {
                    if let fence = open {
                        if fence.character == first, run >= fence.length, trimmed.dropFirst(run).allSatisfy({ $0 == " " || $0 == "\t" }) { open = nil }
                    } else {
                        open = (first, run)
                    }
                    continue
                }
            }
            if open != nil { continue }
            guard let definition = referenceDefinition(line) else { continue }
            let previousOK = index == 0 || lines[index - 1].trimmingCharacters(in: .whitespaces).isEmpty || referenceDefinition(lines[index - 1]) != nil
            if previousOK { labels.insert(normalizedLabel(definition.label)) }
        }
        return labels
    }

    private static func fontAdding(_ trait: NSFontDescriptor.SymbolicTraits, to font: NSFont?) -> NSFont {
        let base = font ?? NSFont.systemFont(ofSize: bodyFontSize)
        let descriptor = base.fontDescriptor.withSymbolicTraits(
            base.fontDescriptor.symbolicTraits.union(trait)
        )
        return NSFont(descriptor: descriptor, size: base.pointSize) ?? base
    }

    /// Removes a single backslash that escapes a marker this renderer consumes.
    private static func unescapeInline(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        // swiftlint:disable:next force_try
        // MUST match `MarkdownInlineSyntax.escapedMarker` exactly, including `!` and `\\`. Without
        // them, `C:\\Users\\me` rendered as `C:\Users\me` in the app and `C:\\Users\\me` in Finder,
        // and `\!bang` kept its backslash here while the app dropped it.
        let regex = try! NSRegularExpression(pattern: #"\\([*_`~\[\]()!\\])"#)
        let ns = text as NSString
        return regex.stringByReplacingMatches(
            in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "$1"
        )
    }

    private static func bodyAttributes() -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bodyFontSize),
            .foregroundColor: NSColor.labelColor
        ]
        attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
        attrs[.kern] = letterSpacing
        return attrs
    }

    private static func paragraphStyle(lineHeight: CGFloat, spacing: CGFloat) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = lineHeight
        style.paragraphSpacing = spacing
        style.lineBreakMode = .byWordWrapping
        return style
    }

    private struct ListItemMatch {
        let type: String
        let indent: Int
        let content: String
    }

    private static func matchListItem(_ line: String) -> ListItemMatch? {
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if trimmed.hasPrefix("- ") {
            return ListItemMatch(type: "ul", indent: leadingSpaces, content: String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("* ") {
            return ListItemMatch(type: "ul", indent: leadingSpaces, content: String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("+ ") {
            return ListItemMatch(type: "ul", indent: leadingSpaces, content: String(trimmed.dropFirst(2)))
        }

        // NINE digits and `[ \t]`, matching `MarkdownBlockGrouping`'s `[0-9]{1,9}` and the editor's
        // `LinePrefix`. Unbounded, a 10-digit marker listed here while the app drew a paragraph.
        if let match = trimmed.range(of: #"^[0-9]{1,9}\.[ \t]"#, options: .regularExpression) {
            let content = String(trimmed[match.upperBound...])
            return ListItemMatch(type: "ol", indent: leadingSpaces, content: content)
        }

        return nil
    }

    private static func renderTable(_ rows: [[String]]) -> NSAttributedString {
        guard !rows.isEmpty else { return NSAttributedString(string: "") }

        let result = NSMutableAttributedString(string: "")
        // Monospaced: the columns are aligned by space-padding, which only lines up in a
        // fixed-width font. A proportional font made the padded columns ragged.
        let headerFont = NSFont.monospacedSystemFont(ofSize: bodyFontSize * 0.9, weight: .bold)
        let cellFont = NSFont.monospacedSystemFont(ofSize: bodyFontSize * 0.9, weight: .regular)
        let textColor = NSColor.labelColor
        let borderColor = textColor.withAlphaComponent(0.25)

        let cellPadding = "  "
        let columnCount = rows.map(\.count).max() ?? 0

        // Calculate column widths
        var widths = Array(repeating: 0, count: columnCount)
        for row in rows {
            for (i, cell) in row.enumerated() {
                widths[i] = max(widths[i], cell.count)
            }
        }

        func pad(_ text: String, to width: Int) -> String {
            if text.count >= width { return text }
            return text + String(repeating: " ", count: width - text.count)
        }

        // Header row
        if let headerRow = rows.first {
            var line = ""
            for (i, cell) in headerRow.enumerated() {
                line += cellPadding + pad(cell, to: widths[i]) + cellPadding + "|"
            }
            line += "\n"
            var attrs: [NSAttributedString.Key: Any] = [
                .font: headerFont,
                .foregroundColor: textColor
            ]
            attrs[.paragraphStyle] = paragraphStyle(lineHeight: 1.0, spacing: 0)
            result.append(NSAttributedString(string: line, attributes: attrs))
        }

        // Separator
        var separator = ""
        for i in 0..<columnCount {
            let width = widths[i] + 4
            separator += String(repeating: "-", count: width) + "|"
        }
        separator += "\n"
        var sepAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: bodyFontSize * 0.9, weight: .regular),
            .foregroundColor: borderColor
        ]
        sepAttrs[.paragraphStyle] = paragraphStyle(lineHeight: 1.0, spacing: 0)
        result.append(NSAttributedString(string: separator, attributes: sepAttrs))

        // Body rows
        if rows.count > 1 {
            for row in rows.dropFirst() {
                var line = ""
                for (i, cell) in row.enumerated() {
                    line += cellPadding + pad(cell, to: widths[i]) + cellPadding + "|"
                }
                line += "\n"
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: cellFont,
                    .foregroundColor: textColor
                ]
                attrs[.paragraphStyle] = paragraphStyle(lineHeight: 1.0, spacing: 0)
                result.append(NSAttributedString(string: line, attributes: attrs))
            }
        }

        // Add spacing after table
        var spaceAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: bodyFontSize)
        ]
        spaceAttrs[.paragraphStyle] = paragraphStyle(lineHeight: 1.0, spacing: paragraphSpacing)
        result.append(NSAttributedString(string: "\n", attributes: spaceAttrs))

        return result
    }
}

/// A hand mirror of the app's `MarkdownFrontMatter` (this appex cannot import the package): the
/// same range rule over CR- and BOM-stripped lines, the same single-line `key: value` reading of
/// `title`, `date` and `author`, and the same medium date. `MarkdownFrontMatterAgreementTests`
/// asserts the two agree.
enum QuickLookFrontMatter {
    static let lineScale: CGFloat = 0.82

    struct Header: Equatable {
        var closingIndex: Int
        var title: String?
        var kicker: String?
    }

    /// The header to show, or nil when the document has no front matter block. A block with no
    /// shown key returns a header with neither a title nor a kicker (nothing is drawn).
    static func header(lines: [String], locale: Locale = appLocale) -> Header? {
        guard lines.count > 1, lines[0] == "---",
              let closing = (1..<lines.count).first(where: { lines[$0].hasPrefix("---") })
        else { return nil }
        var title: String?, date: String?, author: String?
        for line in lines[1..<closing] {
            guard let (key, value) = scalar(in: line) else { continue }
            switch key {
            case "title" where title == nil: title = value
            case "date" where date == nil: date = value
            case "author" where author == nil: author = value
            default: break
            }
        }
        let parts = [date.map { displayDate($0, locale: locale) }, author].compactMap { $0 }
        return Header(closingIndex: closing, title: title, kicker: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    static func scalar(in line: String) -> (key: String, value: String)? {
        guard let first = line.first, !first.isWhitespace, first != "#", first != "-" else { return nil }
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        if let next = line[line.index(after: colon)...].first, !next.isWhitespace { return nil }
        var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, let opener = value.first, !"[{|>&*!#".contains(opener) else { return nil }
        if value.count >= 2, let last = value.last, opener == "\"" || opener == "'", last == opener {
            value = String(value.dropFirst().dropLast())
        }
        value = value.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : (key, value)
    }

    static func displayDate(_ raw: String, locale: Locale) -> String {
        let pattern = #"^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[T ][0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:?[0-9]{2})?)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return raw }
        let ns = raw as NSString
        guard let match = regex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
              let year = Int(ns.substring(with: match.range(at: 1))),
              let month = Int(ns.substring(with: match.range(at: 2))),
              let day = Int(ns.substring(with: match.range(at: 3)))
        else { return raw }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let components = DateComponents(year: year, month: month, day: day)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return raw }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static var appLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// A heading's or title's text with inline markers removed, as this preview draws it.
    static func comparable(_ text: String) -> String {
        QuickLookMarkdownRenderer.applyInlineFormatting(to: text, baseAttributes: [:]).string
            .trimmingCharacters(in: .whitespaces)
    }
}

/// What the preview reads from a file. Nothing caps a Markdown file's size, and the renderer runs
/// on the main actor, so a 50 MB log stalled the Finder preview: a file over
/// `maximumRenderedBytes` is read only up to the cap and shown as plain text (2026-12-11 audit).
enum QuickLookPreviewText {
    /// The same cap cross-file search reads up to.
    static let maximumRenderedBytes = 1_000_000

    struct File: Equatable {
        var text: String
        /// True when the file was longer than the cap: `text` is its beginning only.
        var isTruncated: Bool
    }

    /// Reads a Markdown/text file, tolerating non-UTF-8 encodings. UTF-8 is the app's canonical
    /// format and by far the common case, so it is tried first; a file saved in another editor
    /// with a legacy encoding falls back to a sniffed encoding, then Latin-1 (which never fails)
    /// so Quick Look shows a preview instead of an error.
    static func load(at url: URL, maximumBytes: Int = maximumRenderedBytes) throws -> File {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > maximumBytes else { return File(text: try readText(at: url), isTruncated: false) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes) ?? Data()
        return File(text: decodePrefix(data), isTruncated: true)
    }

    /// The beginning of a file: UTF-8 with a character cut at the end dropped, else Latin-1.
    static func decodePrefix(_ data: Data) -> String {
        for drop in 0...3 where data.count >= drop {
            if let text = String(data: data.dropLast(drop), encoding: .utf8) { return text }
        }
        return String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
    }

    private static func readText(at url: URL) throws -> String {
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
            return utf8
        }
        var sniffed: String.Encoding = .utf8
        if let detected = try? String(contentsOf: url, usedEncoding: &sniffed) {
            return detected
        }
        return try String(contentsOf: url, encoding: .isoLatin1)
    }

    /// The text as it is, in the body font: no Markdown pass.
    static func plain(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 17),
            .foregroundColor: NSColor.labelColor,
        ])
    }
}
