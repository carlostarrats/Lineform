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
/// - **Sections:** a heading's words say what its lines are (`sectionKind`): to do, shopping,
///   packing… get checkboxes; things to know, tips, ideas… get bullets; top 10, steps,
///   instructions… get 1, 2, 3; code, a script or a language name gets one code block (only
///   when the lines have code in them); quotes get blockquotes; math gets display math. A heading
///   without a colon counts when it names one of these and has lines below. A plain `Label:`
///   over two or more short lines makes bullets.
/// - **Code** anywhere: a line that is clearly code (`CodeGuess`) starts a fenced block that
///   runs while the lines still read as code, with the language guessed.
/// - **Quotes** anywhere: a whole line in quotation marks becomes `> …`, with a `— Name` line
///   after it kept as the quote's attribution.
/// - **Math** anywhere: an equation line (`E = mc²`) becomes `$$…$$`, with ×, ÷, √, π, ², ≤…
///   written as LaTeX.
/// - **Links** stay as written; Read and Preview make every web address tappable.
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
        let firstContent = lines.firstIndex { !isBlank($0) }
        var blocks: [Block] = []
        // The section the lines belong to: set by a heading, ended by a blank line after its body.
        var context: Context?
        var codeLanguage: String?
        var bodyStarted = false
        var number = 0
        var index = 0
        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if bodyStarted { context = nil }
                blocks.append(.blank)
                index += 1
                continue
            }
            let hasTextBelow = lines[(index + 1)...].contains { !isBlank($0) }

            // Code: a code section's body, or lines that read as code anywhere.
            if let end = codeRunEnd(lines, from: index, inCodeSection: context == .code) {
                let body = dedented(Array(lines[index..<end]))
                blocks.append(.code(language: codeLanguage ?? CodeGuess.language(of: body), lines: body))
                context = nil
                codeLanguage = nil
                bodyStarted = false
                index = end
                continue
            }

            // A whole quoted line, or an equation, is that wherever it is (even a first line).
            let quoted = wholeQuote(line)
            let isListItem = listItem(raw) != nil
            if quoted == nil, context != .quote, context != .math, !isListItem, MathGuess.isEquation(line) {
                blocks.append(.math(MathGuess.latex(line)))
                bodyStarted = true
                index += 1
                continue
            }

            if quoted == nil, !isListItem, hasTextBelow, let heading = heading(line, isFirst: index == firstContent, lines: lines, at: index) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                context = heading.context
                codeLanguage = heading.language
                bodyStarted = false
                number = 0
                index += 1
                continue
            }
            bodyStarted = true

            // Quotes: a line in quotation marks, or every line of a quotes section.
            if context == .quote || quoted != nil {
                var quote = quoted ?? (text: line, attribution: nil)
                if quote.attribution == nil, index + 1 < lines.count,
                   let name = attribution(lines[index + 1].trimmingCharacters(in: .whitespaces)) {
                    quote.attribution = name
                    index += 1
                }
                blocks.append(.quote(text: quote.text, attribution: quote.attribution))
                index += 1
                continue
            }

            // Math: an equation, or any formula-like line of a math section.
            if context == .math, MathGuess.looksMathy(line) {
                blocks.append(.math(MathGuess.latex(line)))
                index += 1
                continue
            }

            let item = listItem(raw)
            switch context {
            case .checklist?:
                let level = item?.level ?? 0
                let text = item?.text ?? line
                let box = item?.marker.hasPrefix("- [x]") == true ? "[x]" : "[ ]"
                blocks.append(.item(level: level, marker: "- \(box) ", text: text))
            case .numbered?:
                let level = item?.level ?? 0
                if level == 0 {
                    number += 1
                    blocks.append(.item(level: 0, marker: "\(number). ", text: item?.text ?? line))
                } else {
                    blocks.append(.item(level: level, marker: item?.marker ?? "- ", text: item?.text ?? line))
                }
            case .bullets?:
                if let item {
                    blocks.append(.item(level: item.level, marker: item.marker, text: item.text))
                } else {
                    blocks.append(.item(level: 0, marker: "- ", text: line))
                }
            default:
                if let item {
                    blocks.append(.item(level: item.level, marker: item.marker, text: item.text))
                } else {
                    blocks.append(.paragraph(line))
                }
            }
            index += 1
        }
        return render(blocks)
    }

    private static func isBlank(_ line: String) -> Bool { line.allSatisfy(\.isWhitespace) }

    // MARK: - Sections

    /// What a heading says its lines are.
    enum Context: Equatable {
        /// To do, shopping, packing, errands…: each line gets a checkbox.
        case checklist
        /// Things to know, tips, ideas, notes…: bullets.
        case bullets
        /// Top 10, steps, instructions…: 1, 2, 3.
        case numbered
        /// Code, a script, a command: one code block.
        case code
        /// Quotes: each line a blockquote.
        case quote
        /// Math, equations, formulas: each formula as display math.
        case math
    }

    /// A heading line: the first-line title (`#`), a `Label:` (`##`), or a short line that names
    /// a kind of list (`Shopping list`, `Top 10 films`), with what it says about the lines below.
    private static func heading(
        _ line: String, isFirst: Bool, lines: [String], at index: Int
    ) -> (level: Int, text: String, context: Context?, language: String?)? {
        let named = sectionKind(line)
        if let label = label(line) {
            let context = named?.context ?? (bodyIsShortLines(lines, after: index) ? .bullets : nil)
            return (2, label, context, named?.language)
        }
        if isFirst, isTitle(line) {
            return (1, line, named?.context, named?.language)
        }
        if let named, isTitle(line), line.split(separator: " ").count <= 6, !startsLikeASentence(line) {
            return (2, line, named.context, named.language)
        }
        return nil
    }

    /// Two or more short lines with no sentence endings under a label read as a list.
    private static func bodyIsShortLines(_ lines: [String], after index: Int) -> Bool {
        var body: [String] = []
        for raw in lines[(index + 1)...] {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { if body.isEmpty { continue } else { break } }
            if label(line) != nil { break }
            body.append(line)
        }
        guard body.count >= 2 else { return false }
        return body.allSatisfy { $0.count <= 60 && !".?!".contains($0.last ?? " ") }
    }

    private static func startsLikeASentence(_ line: String) -> Bool {
        let first = line.split(separator: " ").first.map { $0.lowercased() } ?? ""
        return ["i", "i'm", "i’m", "we", "you", "he", "she", "they", "it", "it's", "it’s", "need", "remember"].contains(first)
    }

    /// The kind of section a heading names, read from its words (case-insensitive, whole words).
    static func sectionKind(_ heading: String) -> (context: Context, language: String?)? {
        let words = heading.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            .replacingOccurrences(of: "-", with: " ")
        let padded = " " + words.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "+#")).inverted)
            .filter { !$0.isEmpty }.joined(separator: " ") + " "
        func has(_ phrases: [String]) -> Bool { phrases.contains { padded.contains(" \($0) ") } }

        if padded.range(of: #" (top|best|worst) (\d{1,2}|three|four|five|six|seven|eight|nine|ten|twelve|fifteen|twenty) "#,
                        options: .regularExpression) != nil
            || padded.range(of: #"^ (\d{1,2}|three|four|five|six|seven|eight|nine|ten) (best|things|ways|reasons|tips|steps|places|books|films|movies|songs|albums|ideas|rules|lessons|habits|goals|favorite|favourite) "#,
                            options: .regularExpression) != nil
            || has(["steps", "step by step", "instructions", "directions", "how to", "method", "procedure",
                    "process", "ranking", "rankings", "ranked", "priorities", "in order"]) {
            return (.numbered, nil)
        }
        if let language = CodeGuess.languageNamed(in: padded) { return (.code, language) }
        if has(["code", "snippet", "snippets", "script", "scripts", "command", "commands", "terminal", "shell", "cli"]) {
            return (.code, nil)
        }
        if has(["math", "maths", "equation", "equations", "formula", "formulas", "formulae", "calculation", "calculations",
                "algebra", "geometry", "calculus", "physics"]) {
            return (.math, nil)
        }
        if has(["quote", "quotes", "quotation", "quotations", "sayings", "quote of the day"]) { return (.quote, nil) }
        if has(["things to know", "tips", "ideas", "notes", "key points", "takeaways", "take aways", "facts", "highlights",
                "pros", "cons", "pros and cons", "features", "summary", "keep in mind", "good to know", "lessons", "learnings",
                "links", "resources", "references", "sources", "ingredients", "thoughts", "questions", "goals"]) {
            return (.bullets, nil)
        }
        if has(["to do", "todo", "todos", "tasks", "task list", "checklist", "check list", "shopping", "groceries",
                "grocery", "packing", "pack", "errands", "chores", "to buy", "buy", "to get", "pick up", "reminders",
                "things to do", "action items", "bucket list", "wishlist", "wish list"]) {
            return (.checklist, nil)
        }
        return nil
    }

    // MARK: - Quotes

    private static let quotePairs: [(open: Character, close: Character)] = [("\"", "\""), ("“", "”"), ("«", "»"), ("„", "“")]

    /// A whole line in quotation marks (three or more words), with an optional `— Name` after it.
    private static func wholeQuote(_ line: String) -> (text: String, attribution: String?)? {
        guard let first = line.first, let pair = quotePairs.first(where: { $0.open == first }) else { return nil }
        let afterOpen = line.dropFirst()
        guard let close = afterOpen.lastIndex(of: pair.close) else { return nil }
        let inner = afterOpen[..<close]
        guard inner.split(separator: " ").count >= 3, !inner.contains(pair.close) || pair.open == pair.close else { return nil }
        let tail = afterOpen[afterOpen.index(after: close)...].trimmingCharacters(in: .whitespaces)
        if tail.isEmpty { return (line, nil) }
        guard let name = attribution(tail) else { return nil }
        return (String(line[...close]), name)
    }

    /// `— Name`, `– Name`, `- Name` or `~ Name` (six words at most) on the line after a quote.
    private static func attribution(_ line: String) -> String? {
        guard let first = line.first, "—–-~".contains(first) else { return nil }
        let name = line.drop { "—–-~ ".contains($0) }.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.split(separator: " ").count <= 6, !".?!".contains(name.last!) else { return nil }
        return name
    }

    // MARK: - Code

    /// Where a run of code starting at `index` ends, or nil when the line is not code. Outside a
    /// code section the run must start with a line that is clearly code.
    private static func codeRunEnd(_ lines: [String], from index: Int, inCodeSection: Bool) -> Int? {
        let first = lines[index]
        if inCodeSection {
            // Only a body that has code in it becomes a block; prose under "Code review" stays prose.
            var probe = index
            var sawCode = false
            while probe < lines.count, !isBlank(lines[probe]) {
                if CodeGuess.strength(of: lines[probe]) != .none { sawCode = true; break }
                probe += 1
            }
            guard sawCode else { return nil }
        } else {
            guard CodeGuess.strength(of: first) == .strong else { return nil }
        }
        var end = index + 1
        while end < lines.count {
            let line = lines[end]
            if isBlank(line) {
                // A single blank line inside code, when more code follows.
                guard end + 1 < lines.count, !isBlank(lines[end + 1]),
                      CodeGuess.strength(of: lines[end + 1]) != .none || startsIndented(lines[end + 1]) else { break }
                end += 1
                continue
            }
            if inCodeSection || CodeGuess.strength(of: line) != .none || startsIndented(line) {
                end += 1
            } else {
                break
            }
        }
        return end
    }

    private static func startsIndented(_ line: String) -> Bool {
        (line.hasPrefix("  ") || line.hasPrefix("\t")) && !isBlank(line)
    }

    /// The lines with their shared indent removed and trailing blank lines dropped.
    private static func dedented(_ lines: [String]) -> [String] {
        var lines = lines
        while let last = lines.last, last.allSatisfy(\.isWhitespace) { lines.removeLast() }
        let indent = lines.filter { !$0.allSatisfy(\.isWhitespace) }
            .map { $0.prefix { $0 == " " || $0 == "\t" }.count }.min() ?? 0
        return lines.map { $0.allSatisfy(\.isWhitespace) ? "" : String($0.dropFirst(indent)) }
    }

    // MARK: - Blocks

    private enum Block {
        case blank
        case heading(level: Int, text: String)
        case item(level: Int, marker: String, text: String)
        case paragraph(String)
        case quote(text: String, attribution: String?)
        case code(language: String?, lines: [String])
        case math(String)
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
            case .quote(let text, let attribution):
                separate()
                out.append("> " + text)
                if let attribution { out.append("> — " + attribution) }
                out.append("")
                previousWasItem = false
                listLevel0Exists = false
            case .code(let language, let lines):
                separate()
                // A fence longer than any backtick run inside the code.
                let longest = lines.map { line in
                    line.split(separator: "`", omittingEmptySubsequences: false).count > 1
                        ? (line.components(separatedBy: CharacterSet(charactersIn: "`").inverted).map(\.count).max() ?? 0) : 0
                }.max() ?? 0
                let fence = String(repeating: "`", count: max(3, longest + 1))
                out.append(fence + (language ?? ""))
                out.append(contentsOf: lines)
                out.append(fence)
                out.append("")
                previousWasItem = false
                listLevel0Exists = false
            case .math(let latex):
                separate()
                out.append("$$" + latex + "$$")
                out.append("")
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
        #"\$\$"#,                                      // display math
    ].map { try! NSRegularExpression(pattern: $0) }
}
