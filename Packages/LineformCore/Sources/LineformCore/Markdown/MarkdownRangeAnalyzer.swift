import Foundation

public enum MarkdownTokenKind: String, Hashable, CaseIterable, Sendable {
    case headingMarker
    case listMarker
    case checkbox
    case blockquoteMarker
    case codeSpan
    case codeFence
    case linkText
    case linkDestination
    /// An image link's alt text / path (`![alt](path)`). Colored like a link so image references
    /// stand out from body text even when the alt is empty (`![](path)`) — the common case.
    case imageText
    case imageDestination
    /// A table row's pipes, and the whole delimiter row (`| --- | :-: |`): drawn in the marker ink
    /// so the cells' words stand out (owner, 2026-12-02). Line-local by design: only a line that
    /// STARTS with a pipe (after indent or a BOM) counts, so a pipe in prose is never dimmed.
    case tableSyntax
}

public struct MarkdownTokenRange: Equatable, Hashable {
    public var kind: MarkdownTokenKind
    public var range: NSRange

    public init(kind: MarkdownTokenKind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

public struct MarkdownRangeAnalyzer {
    public init() {}

    // `\u{FEFF}?` on every line-anchored pattern. `\s` does not match a byte-order mark, so on
    // line 1 of a Notepad-authored file the editor drew no heading, list, or blockquote styling at
    // all — a gap the BOM sweep WIDENED, because the outline and the renderer now do see that
    // heading while the editor's colouring still did not.
    private static let headingRegex = try? NSRegularExpression(pattern: #"^\uFEFF?#{1,6}(?=\s)"#)
    // NINE digits, matching `MarkdownBlockGrouping`'s `[0-9]{1,9}`, `LinePrefix.scanOrdered`, and
    // the plain-text converter.
    private static let listRegex = try? NSRegularExpression(pattern: #"^\uFEFF?\s*(?:[-+*]|[0-9]{1,9}[.)])\s"#)
    private static let checkboxRegex = try? NSRegularExpression(pattern: #"\[[ xX]\]"#)
    private static let blockquoteRegex = try? NSRegularExpression(pattern: #"^\uFEFF?\s*>\s?"#)
    // `(?<!\\)` on every opener, matching `MarkdownInlineSyntax`. Without it the editor coloured
    // an ESCAPED span — `` \`not code\` ``, `\[not a link\](x)` — as code or as a link, both of
    // which the renderer draws as plain prose. That also switched live spell checking OFF over
    // that text, because `MarkdownSpellCheckRegions` suppresses `.codeSpan` and the destination
    // kinds. This is the fourth implementation of these constructs in the app; it must agree.
    private static let codeSpanRegex = try? NSRegularExpression(pattern: #"(?<!\\)`[^`\n]+`"#)
    // Newline-excluded so links are strictly single-line: keeps the analyzer fully line-local,
    // which is what lets scoped (visible-window) highlighting stay byte-identical to a whole-doc
    // pass (see MarkdownSyntaxHighlighter.tokens(in:scope:)). The `(?<!!)` lookbehind makes this
    // match ordinary links only — an `![...]` image link is handled by `imageRegex` instead, so
    // the two never double-match the same span.
    private static let linkRegex = try? NSRegularExpression(pattern: #"(?<![!\\])\[([^\]\n]+)\]\(([^\)\n]+)\)"#)
    // Image links `![alt](path)`. Alt is `*` (may be empty — `![](path)` is common), so this
    // colors image references that `linkRegex` (which requires a non-empty label) never matched.
    // Also line-local (no `\n` in any class).
    private static let imageRegex = try? NSRegularExpression(pattern: #"(?<!\\)!\[([^\]\n]*)\]\(([^\)\n]+)\)"#)

    public func ranges(in text: String) -> [MarkdownTokenRange] {
        var tokens: [MarkdownTokenRange] = []
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        nsText.enumerateSubstrings(in: fullRange, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            tokens.append(contentsOf: lineTokens(in: nsText, lineRange: lineRange))
        }

        tokens.append(contentsOf: regexTokens(regex: Self.codeSpanRegex, kind: .codeSpan, text: text))
        tokens.append(contentsOf: linkTokens(in: text))
        tokens.append(contentsOf: imageTokens(in: text))

        return tokens.sorted { lhs, rhs in
            if lhs.range.location == rhs.range.location {
                return lhs.range.length < rhs.range.length
            }
            return lhs.range.location < rhs.range.location
        }
    }

    private func lineTokens(in text: NSString, lineRange: NSRange) -> [MarkdownTokenRange] {
        let line = text.substring(with: lineRange) as NSString
        var tokens: [MarkdownTokenRange] = []

        if line.hasPrefix("```") {
            tokens.append(MarkdownTokenRange(kind: .codeFence, range: NSRange(location: lineRange.location, length: 3)))
        }

        if let headingRange = firstMatch(regex: Self.headingRegex, in: line as String) {
            tokens.append(offsetToken(kind: .headingMarker, localRange: headingRange, lineRange: lineRange))
        }

        if let listRange = firstMatch(regex: Self.listRegex, in: line as String) {
            tokens.append(offsetToken(kind: .listMarker, localRange: listRange, lineRange: lineRange))
        }

        if let checkboxRange = firstMatch(regex: Self.checkboxRegex, in: line as String) {
            tokens.append(offsetToken(kind: .checkbox, localRange: checkboxRange, lineRange: lineRange))
        }

        if let quoteRange = firstMatch(regex: Self.blockquoteRegex, in: line as String) {
            tokens.append(offsetToken(kind: .blockquoteMarker, localRange: quoteRange, lineRange: lineRange))
        }

        tokens.append(contentsOf: tableTokens(in: line, lineRange: lineRange))

        // `[label]: destination` — the destination is a link destination like `(…)`'s: styled as
        // one and never spell-checked (a base64 picture would otherwise be one long misspelling).
        // Line-local: the definition is recognised from this line alone.
        if let definition = MarkdownReferenceDefinition.parse(line as String) {
            tokens.append(offsetToken(kind: .linkDestination, localRange: definition.destinationRange, lineRange: lineRange))
        }

        return tokens
    }

    /// A row that starts with `|`: each unescaped pipe; a delimiter row: the whole row from its
    /// first pipe. Nothing else on the line.
    private func tableTokens(in line: NSString, lineRange: NSRange) -> [MarkdownTokenRange] {
        let pipe = UInt16(UnicodeScalar("|").value)
        var start = 0
        while start < line.length {
            let character = line.character(at: start)
            guard character == 0x20 || character == 0x09 || character == 0xFEFF else { break }
            start += 1
        }
        guard start < line.length, line.character(at: start) == pipe else { return [] }
        var end = line.length
        while end > start, [0x20, 0x09, 0x0D, 0x0A].contains(line.character(at: end - 1)) { end -= 1 }
        if MarkdownTableParser.isDelimiterRow(line as String) {
            return [MarkdownTokenRange(kind: .tableSyntax, range: NSRange(location: lineRange.location + start, length: end - start))]
        }
        var tokens: [MarkdownTokenRange] = []
        for offset in start..<end where line.character(at: offset) == pipe {
            var backslashes = 0
            while offset - backslashes > 0,
                  line.character(at: offset - backslashes - 1) == UInt16(UnicodeScalar("\\").value) { backslashes += 1 }
            if backslashes % 2 == 1 { continue }
            tokens.append(MarkdownTokenRange(kind: .tableSyntax, range: NSRange(location: lineRange.location + offset, length: 1)))
        }
        return tokens
    }

    private func linkTokens(in text: String) -> [MarkdownTokenRange] {
        let nsText = text as NSString
        let matches = Self.linkRegex?.matches(in: text, range: NSRange(location: 0, length: nsText.length)) ?? []

        return matches.flatMap { match -> [MarkdownTokenRange] in
            [
                MarkdownTokenRange(kind: .linkText, range: match.range(at: 1)),
                MarkdownTokenRange(kind: .linkDestination, range: match.range(at: 2))
            ]
        }
    }

    private func imageTokens(in text: String) -> [MarkdownTokenRange] {
        let nsText = text as NSString
        let matches = Self.imageRegex?.matches(in: text, range: NSRange(location: 0, length: nsText.length)) ?? []

        return matches.flatMap { match -> [MarkdownTokenRange] in
            var tokens: [MarkdownTokenRange] = []
            let altRange = match.range(at: 1)
            if altRange.length > 0 {
                tokens.append(MarkdownTokenRange(kind: .imageText, range: altRange))
            }
            tokens.append(MarkdownTokenRange(kind: .imageDestination, range: match.range(at: 2)))
            return tokens
        }
    }

    private func regexTokens(regex: NSRegularExpression?, kind: MarkdownTokenKind, text: String) -> [MarkdownTokenRange] {
        let nsText = text as NSString
        let matches = regex?.matches(in: text, range: NSRange(location: 0, length: nsText.length)) ?? []
        return matches.map { MarkdownTokenRange(kind: kind, range: $0.range) }
    }

    private func firstMatch(regex: NSRegularExpression?, in text: String) -> NSRange? {
        let nsText = text as NSString
        return regex?.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length))?.range
    }

    private func offsetToken(kind: MarkdownTokenKind, localRange: NSRange, lineRange: NSRange) -> MarkdownTokenRange {
        MarkdownTokenRange(
            kind: kind,
            range: NSRange(location: lineRange.location + localRange.location, length: localRange.length)
        )
    }
}
