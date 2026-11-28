import Foundation

// Scan a printed page (iPhone, scan spec §3.4), step two: the blocks of every page, in order,
// as ONE basic Markdown note. A `# Title`, `## Heading`s, `- ` and `N. ` list items, and
// paragraphs whose wrapped lines are joined. The page's characters stay the page's: anything
// Lineform would read as inline Markdown is escaped with a backslash that Read removes again, and
// nothing Lineform-specific (no date, no metadata) is ever written.

public enum ScanMarkdownBuilder {
    /// The note for `pages` (each page's blocks from `ScanLayout`), or nil when no page has any
    /// text. Line endings are `\n`; the note never starts with `---` (front matter).
    public static func markdown(pages: [[ScanBlock]]) -> String? {
        var blocks = joinedAcrossPages(pages)
        blocks.removeAll { $0.lines.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
        guard !blocks.isEmpty else { return nil }

        var written: [String] = []
        var hasTitle = false
        for (index, block) in blocks.enumerated() {
            switch block {
            case .title(let lines):
                // One `#` per note: a later page's title is a section.
                let prefix = hasTitle ? "## " : "# "
                hasTitle = true
                written.append(prefix + escape(join(lines)))
            case .heading(let line):
                written.append("## " + escape(line))
            case .paragraph(let lines):
                let text = escape(join(lines))
                // A first line of `---` would open front matter: that line becomes the title.
                if index == 0, text.hasPrefix("---") {
                    hasTitle = true
                    written.append("# " + text)
                } else {
                    written.append(text)
                }
            case .listItem(let marker, let lines):
                let text = escape(join(lines))
                switch marker {
                case .bullet: written.append("- " + text)
                case .number(let number, let delimiter): written.append("\(number)\(delimiter) " + text)
                }
            }
        }
        // List items of one list sit on consecutive lines; every other block gets a blank line.
        var note = ""
        for (index, line) in written.enumerated() {
            if index > 0 {
                let bothItems = isListItem(blocks[index - 1]) && isListItem(blocks[index])
                note += bothItems ? "\n" : "\n\n"
            }
            note += line
        }
        return note + "\n"
    }

    private static func isListItem(_ block: ScanBlock) -> Bool {
        if case .listItem = block { return true }
        return false
    }

    // MARK: - Pages

    /// The pages' blocks in order. A paragraph that ends a page without ending punctuation
    /// continues into the next page's first paragraph; otherwise the next page starts anew.
    static func joinedAcrossPages(_ pages: [[ScanBlock]]) -> [ScanBlock] {
        var result: [ScanBlock] = []
        for page in pages {
            var blocks = page
            if case .paragraph(let previous)? = result.last, let lastLine = previous.last,
               !ScanText.endsWithClosingPunctuation(lastLine),
               case .paragraph(let next)? = blocks.first {
                result[result.count - 1] = .paragraph(previous + next)
                blocks.removeFirst()
            }
            result.append(contentsOf: blocks)
        }
        return result
    }

    // MARK: - Joining lines

    /// The wrapped lines of one block as one line: a space between Latin-script lines, none where
    /// either side is Chinese or Japanese, and none after a line-end hyphen (which is
    /// kept, so no character of the page is dropped).
    public static func join(_ lines: [String]) -> String {
        var result = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            guard let last = result.unicodeScalars.last, let first = line.unicodeScalars.first else {
                result = line
                continue
            }
            if last == "-" || ScanText.joinsWithoutSpace(last) || ScanText.joinsWithoutSpace(first) {
                result += line
            } else {
                result += " " + line
            }
        }
        return result
    }

    // MARK: - Escaping

    /// The characters escaped with a backslash: each one Lineform could read as inline Markdown
    /// (emphasis, code, strikethrough, a link or image's `[`), and the backslash itself. Read
    /// removes every one of these backslashes again (`MarkdownInlineSyntax.escapedMarker`), which
    /// `ScanMarkdownBuilderTests` checks through the renderer. Left as the page has them, because
    /// an escape would show or change meaning in Read: `]`, `(` and `)` (`\[a\]` and `\(x\)` read
    /// as math), `!` (harmless once `[` is escaped) and `$` (Read shows `\$` with its backslash;
    /// a price such as "$5 and $10" is not math there anyway).
    static let escaped: Set<Character> = ["\\", "*", "_", "`", "~"]

    /// `text` with every Markdown-significant character escaped. A `[` is escaped only when a `]`
    /// follows it on the line (only then can it open a link), so a lone `[` never becomes `\[`,
    /// the opening of a math block.
    public static func escape(_ text: String) -> String {
        guard text.contains(where: { escaped.contains($0) || $0 == "[" }) else { return text }
        var result = ""
        result.reserveCapacity(text.utf8.count + 8)
        var rest = Substring(text)
        while let character = rest.first {
            rest = rest.dropFirst()
            if escaped.contains(character) || (character == "[" && rest.contains("]")) { result.append("\\") }
            result.append(character)
        }
        return result
    }
}
