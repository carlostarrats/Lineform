import AppKit
import LineformCore

// Extracted from QuickLookPreviewProvider.swift so the renderer is a pure, AppKit-only type
// that compiles into LineformTests (PreviewViewController stays behind, importing QuickLookUI).
//
// The appex links `LineformCore` (since 2026-12-11; until then it hand-mirrored ~400 lines of
// it): lines come from `markdownSourceLines`, fences from `MermaidFence`, math from
// `MathDelimiters`/`MathBlockFence`, inline syntax from `MarkdownInlineSyntax`, front matter from
// `MarkdownFrontMatter` and reference definitions from `MarkdownReferenceDefinition`, so Finder
// reads a document by the app's rules. What stays here is Quick Look's own: its styling, the
// verbatim math and picture placeholders (no typesetter, no file access), and the link-scheme
// restriction.

enum QuickLookMarkdownRenderer {
    // Matches the app's ReadingProfile.original defaults
    private static let bodyFontSize: CGFloat = 17
    private static let lineHeightMultiple: CGFloat = 1.5
    private static let paragraphSpacing: CGFloat = 12
    private static let letterSpacing: CGFloat = 0.5
    private static let listIndentStep: CGFloat = 24
    private static let listMarkerColumn: CGFloat = 22
    private static let blockquoteIndentStep: CGFloat = 22
    /// The front matter "date · author" line, relative to the body size.
    private static let frontMatterLineScale: CGFloat = 0.82

    // Heading size boosts matching MarkdownPreviewRenderer
    private static let headingSizeBoosts: [Int: CGFloat] = [
        1: 11, 2: 3, 3: 2, 4: 1, 5: 0, 6: 0
    ]

    static func render(_ text: String) -> NSAttributedString {
        let output = NSMutableAttributedString(string: "")
        // The app's one splitter: CRLF `\r` and a leading BOM removed, so a Windows- or
        // Notepad-authored file's fences, headings and front matter match as in the app.
        let lines = markdownSourceLines(in: text).lines
        let bodyFont = NSFont.systemFont(ofSize: bodyFontSize)
        let themeTextColor = NSColor.labelColor

        /// The open fence's marker (`MermaidFence`): only the same character, at least as long, with
        /// nothing after it, closes it.
        var openFence: (character: Character, length: Int)?
        var codeBlockLines: [String] = []
        var listStack: [(type: String, indent: Int)] = []
        var listIndexCounters: [Int] = []
        var inBlockquote = false
        var inTable = false
        var tableRows: [[String]] = []
        var paragraphBuffer: [String] = []
        var openMath: MathBlockFence.Delimiter?
        var mathBlockLines: [String] = []

        func appendCodeBlock(_ source: [String]) {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: bodyFontSize, weight: .regular),
                .foregroundColor: themeTextColor
            ]
            attrs[.paragraphStyle] = paragraphStyle(lineHeight: lineHeightMultiple, spacing: paragraphSpacing)
            output.append(NSAttributedString(string: source.joined(separator: "\n") + "\n", attributes: attrs))
        }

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

        // Front matter as the app's Read shows it (`MarkdownFrontMatter`): a small "date · author"
        // line, then the title as the heading; the YAML never shows. A first heading that repeats
        // the title shows once.
        var firstBodyLine = 0
        var titleToSkip: MarkdownFrontMatter?
        if let closing = MarkdownFrontMatter.closingLineIndex(in: lines) {
            let header = MarkdownFrontMatter.parse(lines: lines, closingIndex: closing)
            firstBodyLine = closing + 1
            if let kicker = header.headerLine() {
                var attrs = bodyAttributes()
                attrs[.font] = NSFont.systemFont(ofSize: max(11, bodyFontSize * frontMatterLineScale))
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
                titleToSkip = header
            }
        }

        // An own-line `![alt][label]` is a picture only when its label is defined, as in the app.
        let definedLabels = Set(MarkdownReferenceDefinition.collect(lines: lines).keys)

        for (index, line) in lines.enumerated() {
            if index < firstBodyLine { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Display math, as `markdownBlocks` checks it, BEFORE code fences: a fence-shaped line
            // inside `$$`/`\[` is math body. A `\]` never closes `$$`, nor the reverse; an
            // unclosed opener runs to the end of the document. The appex has no typesetter, so it
            // shows the LaTeX SOURCE verbatim, delimiters included, never unescaped or emphasised.
            if openFence == nil {
                if let open = openMath {
                    mathBlockLines.append(line)
                    if MathBlockFence.isClosing(trimmed, of: open) {
                        appendVerbatimMath(mathBlockLines)
                        openMath = nil
                        mathBlockLines = []
                    }
                    continue
                }
                if let delimiter = MathBlockFence.opening(trimmed) {
                    flushParagraph()
                    closeAllLists()
                    openMath = delimiter
                    mathBlockLines = [line]
                    continue
                }
                if MathBlockFence.singleLineBlock(trimmed) != nil {
                    flushParagraph()
                    closeAllLists()
                    appendVerbatimMath([trimmed])
                    continue
                }
            }

            // Code blocks (`MermaidFence`, CommonMark): a ``` ` ``` inside a ```` ```` ```` block
            // or a closing line with an info string does not close it.
            if let open = openFence {
                if MermaidFence.isClosingFence(trimmed, matching: open) {
                    appendCodeBlock(codeBlockLines)
                    openFence = nil
                    codeBlockLines = []
                } else {
                    codeBlockLines.append(line)
                }
                continue
            }
            if let marker = MermaidFence.openingMarker(trimmed) {
                flushParagraph()
                closeAllLists()
                openFence = marker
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
            if let definition = MarkdownReferenceDefinition.parse(line),
               definition.destination.lowercased().hasPrefix("data:image/"),
               MarkdownReferenceDefinition.canStartDefinition(previousLine: index > 0 ? lines[index - 1] : nil) {
                continue
            }
            if let reference = MarkdownReferenceImageLine.parse(trimmed), definedLabels.contains(reference.label) {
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
                    if let frontMatter = titleToSkip {
                        titleToSkip = nil
                        if frontMatter.titleMatches(heading: content) {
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
        if openFence != nil, !codeBlockLines.isEmpty {
            appendCodeBlock(codeBlockLines)
        }

        if openMath != nil {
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

    private struct InlineMatch {
        let range: NSRange           // full token incl. markers, in the source string
        let style: InlineStyle
        let inner: String            // display text (link text / emphasized text / code body)
        let url: String?             // link destination, else nil
    }

    // Ordered by precedence: earlier patterns win a tie at the same start location, so a
    // `**` is claimed as bold, not italic, and a delimiter inside code stays literal. The patterns
    // are the app's (`MarkdownInlineSyntax`), with `.image` before `.link`: an image's
    // `[alt](path)` is also a link, and without that order Finder showed "!alt" as a link.
    private static let inlinePatterns: [(InlineStyle, NSRegularExpression)] = [
        (.code, MarkdownInlineSyntax.code),
        (.image, MarkdownInlineSyntax.image),
        (.link, MarkdownInlineSyntax.link),
        (.bold, MarkdownInlineSyntax.bold),
        (.italic, MarkdownInlineSyntax.italicAsterisk),
        (.italic, MarkdownInlineSyntax.italic),
        (.strikethrough, MarkdownInlineSyntax.strikethrough),
    ]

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
        let mathRanges = MathDelimiters.inlineSpans(in: plain).map(\.range)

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
                result.append(NSAttributedString(string: MarkdownInlineSyntax.unescape(pre), attributes: baseAttributes))
            }
            result.append(styledToken(match, baseAttributes: baseAttributes))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            let rest = ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
            result.append(NSAttributedString(string: MarkdownInlineSyntax.unescape(rest), attributes: baseAttributes))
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

    private static func fontAdding(_ trait: NSFontDescriptor.SymbolicTraits, to font: NSFont?) -> NSFont {
        let base = font ?? NSFont.systemFont(ofSize: bodyFontSize)
        let descriptor = base.fontDescriptor.withSymbolicTraits(
            base.fontDescriptor.symbolicTraits.union(trait)
        )
        return NSFont(descriptor: descriptor, size: base.pointSize) ?? base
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

/// What the preview reads from a file. Nothing caps a Markdown file's size, and the renderer runs
/// on the main actor, so a 50 MB log stalled the Finder preview: a file over
/// `maximumRenderedBytes` is read only up to the cap and shown as plain text (2026-12-11 audit).
enum QuickLookPreviewText {
    /// The most text rendered, in UTF-8 bytes, after picture payloads are elided (the cap
    /// cross-file search reads up to). Over it, the beginning is rendered with a note.
    static let maximumRenderedBytes = 1_000_000

    /// The most read from disk: room for a picture as large as the app decodes
    /// (`EmbeddedImageData.maxDecodedBytes`, base64 is 4/3 of that) plus the rendered text. A
    /// document exported with a base64 screenshot is routinely over 1 MB and must still render
    /// formatted, with its picture placeholder.
    static let maximumReadBytes = EmbeddedImageData.maxDecodedBytes / 3 * 4 + maximumRenderedBytes

    struct File: Equatable {
        var text: String
        /// True when the file was longer than the read cap: `text` is its beginning only.
        var isTruncated: Bool
    }

    /// Reads a Markdown/text file, tolerating non-UTF-8 encodings. UTF-8 is the app's canonical
    /// format and by far the common case, so it is tried first; a file saved in another editor
    /// with a legacy encoding falls back to a sniffed encoding, then Latin-1 (which never fails)
    /// so Quick Look shows a preview instead of an error.
    static func load(at url: URL, maximumBytes: Int = maximumReadBytes) throws -> File {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > maximumBytes else { return File(text: try readText(at: url), isTruncated: false) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes) ?? Data()
        return File(text: decodePrefix(data), isTruncated: true)
    }

    /// The beginning of a file: UTF-16 when it starts with a UTF-16 byte-order mark (an odd last
    /// byte dropped), else UTF-8 with a character cut at the end dropped, else Latin-1.
    static func decodePrefix(_ data: Data) -> String {
        let bytes = [UInt8](data.prefix(2))
        if bytes == [0xFF, 0xFE] || bytes == [0xFE, 0xFF] {
            let body = data.dropFirst(2)
            let even = body.prefix(body.count - body.count % 2)
            let encoding: String.Encoding = bytes[0] == 0xFF ? .utf16LittleEndian : .utf16BigEndian
            // A surrogate pair cut at the end: drop its first half.
            if let text = String(data: even, encoding: encoding) ?? String(data: even.dropLast(2), encoding: encoding) {
                return text
            }
        }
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

    /// `data:image/…;base64,PAYLOAD` with the payload removed. The renderer never shows a
    /// payload (a base64 picture is a placeholder, its definition line is hidden), so this changes
    /// nothing on screen; it only keeps a picture from counting against the rendered-text cap.
    static func elidingPicturePayloads(_ text: String) -> String {
        guard text.range(of: "data:image/", options: .caseInsensitive) != nil else { return text }
        return picturePayload.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1"
        )
    }

    private static let picturePayload = try! NSRegularExpression(
        pattern: #"((?i:data:image/)[A-Za-z0-9.+-]+(?:;[A-Za-z0-9=._+-]+)*,)[A-Za-z0-9+/=%_-]+"#
    )

    struct Prepared: Equatable {
        var text: String
        var isTruncated: Bool
    }

    /// What is rendered: picture payloads elided, then cut at the last line break within
    /// `maximumBytes` when still too long.
    static func prepare(_ file: File, maximumBytes: Int = maximumRenderedBytes) -> Prepared {
        let elided = elidingPicturePayloads(file.text)
        let utf8 = elided.utf8
        guard utf8.count > maximumBytes else { return Prepared(text: elided, isTruncated: file.isTruncated) }
        let cap = utf8.index(utf8.startIndex, offsetBy: maximumBytes)
        var end: String.Index
        if let newline = utf8[..<cap].lastIndex(of: UInt8(ascii: "\n")) {
            end = utf8.index(after: newline)
        } else {
            // One enormous line: cut at the cap, on a Unicode scalar boundary.
            end = cap
            while end > utf8.startIndex, end.samePosition(in: elided.unicodeScalars) == nil {
                end = utf8.index(before: end)
            }
        }
        return Prepared(text: String(elided[..<end]), isTruncated: true)
    }

    /// The preview: the (prepared) text through the Markdown renderer, plus a closing note when
    /// only its beginning is shown. Pure: runs off the main actor.
    static func render(_ file: File) -> NSAttributedString {
        let prepared = prepare(file)
        let output = NSMutableAttributedString(attributedString: QuickLookMarkdownRenderer.render(prepared.text))
        if prepared.isTruncated {
            output.append(NSAttributedString(string: "\n" + truncationNote, attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        return output
    }

    /// Shown under a preview that stops early.
    static let truncationNote = String(
        localized: "Preview truncated: open the document in Lineform to see all of it.",
        comment: "Quick Look: shown at the end of a preview of a very long document"
    )
}
