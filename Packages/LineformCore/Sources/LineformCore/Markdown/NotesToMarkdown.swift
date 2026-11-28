import Foundation

/// Convert to Markdown: turns quick plain notes into clean, basic Markdown (owner, 2026-11-28).
///
/// It is offered only for notes with no Markdown of the writer's own (`isOffered(for:)`). Once a
/// writer adds Markdown they have chosen their structure, and the app never overrides it. The
/// decision is read from the text each time, so an old file gets the offer too.
///
/// The rules, line by line:
/// - **Title:** a short first line (no ending punctuation, more text after it) becomes `# Title`.
/// - **Labels:** a short line ending in `:` with text below it becomes `## Label`.
/// - **Bullets:** `•`, `◦`, `·`, `–`, `—`, `*`, `+` or `-` at the start of a line become `- `.
///   Indented ones (a tab or two spaces per level) nest.
/// - **Numbers:** `1)`, `1 -`, `1:` and `1.` become `1. `.
/// - **Tasks:** `[ ]` / `[x]` at the start become `- [ ]` / `- [x]`.
/// - **Lines stay lines:** each plain line becomes its own paragraph (Markdown would otherwise
///   join consecutive lines), and blank lines separate blocks. Runs of blank lines become one.
public enum NotesToMarkdown {
    /// The command's name, the same on iPhone (a pill in the menu) and the Mac (Format menu).
    public static let title = String(localized: "Convert to Markdown", bundle: .module)
    /// Spoken to VoiceOver after the conversion, and the Undo action's name.
    public static let doneAnnouncement = String(localized: "Converted to Markdown", bundle: .module)

    /// The longest first line that becomes the title.
    static let titleMaximumLength = 60
    /// The longest `Label:` line that becomes a section heading.
    static let labelMaximumLength = 40

    /// Whether to offer Convert to Markdown for `text`: it has words, none of the writer's own
    /// Markdown, and converting would change something.
    public static func isOffered(for text: String) -> Bool {
        guard text.contains(where: { !$0.isWhitespace }), !containsMarkdown(text) else { return false }
        return convert(text) != text
    }

    /// Whether `text` has Markdown the writer chose: headings, quotes, emphasis, code, links,
    /// images, tables, rules or task boxes. Plain list markers (`- `, `* `, `1. `) don't count:
    /// that is how anyone jots notes, in any app.
    public static func containsMarkdown(_ text: String) -> Bool {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return markdownPatterns.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    /// The notes as Markdown. Line endings come back as `\n`.
    public static func convert(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let firstContent = lines.firstIndex { !$0.allSatisfy(\.isWhitespace) }
        var blocks: [Block] = []
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { blocks.append(.blank); continue }
            let hasTextBelow = lines[(index + 1)...].first { !$0.allSatisfy(\.isWhitespace) } != nil
            if let item = listItem(raw) {
                blocks.append(.item(level: item.level, marker: item.marker, text: item.text))
            } else if index == firstContent, hasTextBelow, isTitle(line) {
                blocks.append(.heading(level: 1, text: line))
            } else if hasTextBelow, let label = label(line) {
                blocks.append(.heading(level: 2, text: label))
            } else {
                blocks.append(.paragraph(line))
            }
        }
        return render(blocks)
    }

    // MARK: - Blocks

    private enum Block {
        case blank
        case heading(level: Int, text: String)
        case item(level: Int, marker: String, text: String)
        case paragraph(String)
    }

    private static func render(_ blocks: [Block]) -> String {
        var out: [String] = []
        var previousWasItem = false
        var listLevel0Exists = false
        func separate() { if let last = out.last, !last.isEmpty { out.append("") } }
        for block in blocks {
            switch block {
            case .blank:
                separate()
                previousWasItem = false
                listLevel0Exists = false
            case .heading(let level, let text):
                separate()
                out.append(String(repeating: "#", count: level) + " " + text)
                out.append("")
                previousWasItem = false
                listLevel0Exists = false
            case .item(let level, let marker, let text):
                if !previousWasItem { separate() }
                // A nested item needs a list above it; otherwise it starts the list.
                let depth = listLevel0Exists ? level : 0
                out.append(String(repeating: "    ", count: depth) + marker + text)
                previousWasItem = true
                listLevel0Exists = true
            case .paragraph(let text):
                separate()
                out.append(text)
                previousWasItem = false
                listLevel0Exists = false
            }
        }
        while out.last?.isEmpty == true { out.removeLast() }
        while out.first?.isEmpty == true { out.removeFirst() }
        return out.joined(separator: "\n")
    }

    // MARK: - Lines

    private static let bulletMarkers: Set<Character> = ["•", "◦", "·", "–", "—", "*", "+", "-", "‣", "▪"]

    /// A list item: its nesting level (a tab, or two spaces, per level), its Markdown marker and
    /// its text.
    private static func listItem(_ raw: String) -> (level: Int, marker: String, text: String)? {
        let indent = raw.prefix { $0 == " " || $0 == "\t" }
        let level = indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
        let line = raw.dropFirst(indent.count).trimmingCharacters(in: .whitespaces)
        if let box = taskBox(line) { return (level, "- " + box.box + " ", box.text) }
        if let first = line.first, bulletMarkers.contains(first) {
            let rest = line.dropFirst()
            // "-5°" and "*important*" aren't bullets; a typographic bullet needs no space.
            guard rest.first?.isWhitespace == true || (!"*+-".contains(first) && !rest.isEmpty) else { return nil }
            let text = rest.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { return nil }
            if let box = taskBox(text) { return (level, "- " + box.box + " ", box.text) }
            return (level, "- ", text)
        }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        var rest = line.dropFirst(digits.count)
        if rest.first == " " { rest = rest.dropFirst() }
        guard let separator = rest.first, [".", ")", "-", ":"].contains(separator),
              rest.dropFirst().first?.isWhitespace == true else { return nil }
        let text = rest.dropFirst().trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (level, "\(digits). ", text)
    }

    private static func taskBox(_ line: String) -> (box: String, text: String)? {
        for (prefix, box) in [("[ ]", "[ ]"), ("[]", "[ ]"), ("[x]", "[x]"), ("[X]", "[x]")] where line.hasPrefix(prefix) {
            let text = line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return text.isEmpty ? nil : (box, text)
        }
        return nil
    }

    private static func isTitle(_ line: String) -> Bool {
        guard line.count <= titleMaximumLength, let last = line.last else { return false }
        return !".,;:!?".contains(last)
    }

    private static func label(_ line: String) -> String? {
        guard line.count <= labelMaximumLength, line.hasSuffix(":"), !line.hasSuffix("::") else { return nil }
        let text = line.dropLast().trimmingCharacters(in: .whitespaces)
        // "Note: call Sam" is a sentence; a label is the whole line.
        return text.isEmpty || text.contains(":") ? nil : text
    }

    // MARK: - Markdown the writer chose

    private static let markdownPatterns: [NSRegularExpression] = [
        #"(?m)^\s{0,3}#{1,6}\s+\S"#,                 // heading
        #"(?m)^\s{0,3}>\s?\S"#,                       // quote
        #"(?m)^\s{0,3}(```|~~~)"#,                    // code fence
        #"(?m)^\s{0,3}([-*_])(\s*\1){2,}\s*$"#,       // rule
        #"(?m)^\s*[-*+]\s+\[[ xX]\]\s"#,              // task box
        #"(?m)^\s*\|.*\|\s*$\n^\s*\|?\s*:?-{3,}"#,    // table
        #"\*\*[^*\n]+\*\*|__[^_\n]+__"#,              // bold
        #"(?<![\w*])\*[^*\s][^*\n]*\*(?![\w*])"#,     // italic *x*
        #"(?<![\w_])_[^_\s][^_\n]*_(?![\w_])"#,       // italic _x_
        #"`[^`\n]+`"#,                                // code
        #"!?\[[^\]\n]+\]\([^)\n]+\)"#,                // link or image
        #"~~[^~\n]+~~"#,                              // strikethrough
    ].map { try! NSRegularExpression(pattern: $0) }
}
