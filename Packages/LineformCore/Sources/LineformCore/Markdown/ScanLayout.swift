import Foundation

// Scan a printed page (iPhone, scan spec §3.4), step one: what text recognition returned for ONE
// page, as plain values, turned into the few blocks a basic note has — a title, headings, list
// items and paragraphs. Nothing here knows Vision: the iPhone's recognizer fills `ScanPage`, and
// tests feed made-up pages. Text is kept exactly as recognized (never normalised); only a list's
// bullet glyph is dropped.

/// A box on the page, in any normalised unit (Vision's 0–1). Only sizes are compared, so the
/// origin does not matter.
public struct ScanBox: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// One recognized line of text and where it sits.
public struct ScanLine: Equatable, Sendable {
    public var text: String
    public var box: ScanBox

    public init(text: String, box: ScanBox) {
        self.text = text
        self.box = box
    }
}

/// A group of lines the recognizer saw as one block (a paragraph, a list item, a title), in
/// reading order.
public struct ScanTextBlock: Equatable, Sendable {
    public var lines: [ScanLine]
    /// The recognizer called this block the page's title.
    public var isTitle: Bool
    /// The list marker the recognizer found at the start of the block's text ("• ", "3. "), when
    /// it saw the block as a list item. Nil leaves it to the layout's own marker check.
    public var listMarker: String?

    public init(lines: [ScanLine], isTitle: Bool = false, listMarker: String? = nil) {
        self.lines = lines
        self.isTitle = isTitle
        self.listMarker = listMarker
    }
}

/// One page as recognized: its blocks in reading order.
public struct ScanPage: Equatable, Sendable {
    public var blocks: [ScanTextBlock]

    public init(blocks: [ScanTextBlock]) {
        self.blocks = blocks
    }
}

/// How a list item starts.
public enum ScanListMarker: Equatable, Sendable {
    /// A bullet of any glyph (•, ◦, ▪, –): written `- `. A marker that is neither a glyph nor a
    /// plain number ("a.", "(1)") is kept at the start of the item's text.
    case bullet
    /// A number, kept as the page has it, with its delimiter ("." or ")").
    case number(Int, delimiter: Character)
}

/// One block of the note, its wrapped lines not yet joined.
public enum ScanBlock: Equatable, Sendable {
    case title([String])
    case heading(String)
    case paragraph([String])
    case listItem(ScanListMarker, [String])

    /// The block's lines as recognized (a heading is one line).
    public var lines: [String] {
        switch self {
        case .title(let lines), .paragraph(let lines), .listItem(_, let lines): lines
        case .heading(let line): [line]
        }
    }
}

public enum ScanLayout {
    /// How much larger than the body text a block's letters must be to be the title when the
    /// recognizer named none (the first block only), or a heading. Tuned on real pages, never
    /// pinned by a test (scan spec §3.4).
    static let titleScale = 1.35
    static let headingScale = 1.2
    /// A heading is a short line.
    static let headingMaximumLength = 80

    /// The page's blocks: the recognizer's title (or a first block clearly larger than the body
    /// text), headings (a short single line, larger than the body, not ending like a sentence),
    /// list items (where the page has bullets or numbers) and paragraphs (everything else).
    /// Blocks with no text are left out.
    public static func blocks(for page: ScanPage) -> [ScanBlock] {
        let textBlocks = page.blocks
            .map { block in
                var block = block
                block.lines = block.lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                return block
            }
            .filter { !$0.lines.isEmpty }
        guard !textBlocks.isEmpty else { return [] }
        let body = bodyLetterSize(of: textBlocks)
        var result: [ScanBlock] = []
        for (index, block) in textBlocks.enumerated() {
            let texts = block.lines.map(\.text)
            if block.isTitle {
                result.append(.title(texts))
                continue
            }
            if let items = listItems(in: block) {
                result.append(contentsOf: items)
                continue
            }
            let size = letterSize(of: block)
            if index == 0, !textBlocks.contains(where: \.isTitle), textBlocks.count > 1, let body,
               size >= body * titleScale, block.lines.count <= 3 {
                result.append(.title(texts))
            } else if block.lines.count == 1, let body, size >= body * headingScale,
                      texts[0].count <= headingMaximumLength, !endsLikeASentence(texts[0]) {
                result.append(.heading(texts[0]))
            } else {
                result.append(.paragraph(texts))
            }
        }
        return result
    }

    // MARK: - Lists

    /// The bullets a page uses, removed from the item's text.
    static let bulletGlyphs: Set<Character> = ["•", "◦", "▪", "▫", "●", "○", "■", "□", "‣", "⁃", "∙", "·", "–", "—", "-", "*", "+", "➢", "►", "▸", "✓", "✔"]

    /// A block that starts with a list marker as list items: each line that starts with a marker
    /// starts an item, and the lines after it continue that item. Nil for a block that does not
    /// start with one.
    static func listItems(in block: ScanTextBlock) -> [ScanBlock]? {
        var lines = block.lines.map(\.text)
        let first: (ScanListMarker, String)
        if let hint = block.listMarker, let start = lines.first, start.hasPrefix(hint),
           let parsed = marker(fromHint: hint, rest: String(start.dropFirst(hint.count))) {
            first = parsed
        } else if let parsed = marker(in: lines[0]) {
            first = parsed
        } else {
            return nil
        }
        lines[0] = first.1
        var items: [ScanBlock] = []
        var current = (marker: first.0, lines: [lines[0]])
        for line in lines.dropFirst() {
            if let next = marker(in: line) {
                items.append(.listItem(current.marker, current.lines))
                current = (next.0, [next.1])
            } else {
                current.lines.append(line)
            }
        }
        items.append(.listItem(current.marker, current.lines))
        return items
    }

    /// The marker at the start of `line` and the text after it: a bullet glyph or a number
    /// (1–3 digits, then "." or ")"), followed by a space.
    static func marker(in line: String) -> (ScanListMarker, String)? {
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        guard let head = trimmed.first else { return nil }
        if bulletGlyphs.contains(head) {
            let rest = trimmed.dropFirst()
            guard let space = rest.first, space == " " || space == "\t" || space == "\u{00A0}" else { return nil }
            let text = rest.drop { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }
            guard !text.isEmpty else { return nil }
            return (.bullet, String(text))
        }
        let digits = trimmed.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")" else { return nil }
        let rest = afterDigits.dropFirst()
        guard let space = rest.first, space == " " || space == "\t" || space == "\u{00A0}" else { return nil }
        let text = rest.drop { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }
        guard !text.isEmpty, let number = Int(digits) else { return nil }
        return (.number(number, delimiter: delimiter), String(text))
    }

    /// The recognizer's own marker: a glyph or a number becomes the list's, anything else
    /// ("a.", "(1)", "1.2") is a bullet that keeps the marker in its text, so no character of the
    /// page is lost.
    static func marker(fromHint hint: String, rest: String) -> (ScanListMarker, String)? {
        let text = String(rest.drop { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
        guard !text.isEmpty else { return nil }
        let core = hint.trimmingCharacters(in: .whitespaces)
        guard !core.isEmpty else { return nil }
        if core.count == 1, let glyph = core.first, bulletGlyphs.contains(glyph) { return (.bullet, text) }
        if let parsed = marker(in: core + " " + text) { return parsed }
        return (.bullet, core + " " + text)
    }

    // MARK: - Sizes

    /// How large a block's letters are: the mean width of a character across its lines, a wide
    /// (CJK) character counted as two. Line height alone varies with ascenders and descenders
    /// ("are" is shorter than "Terns"); a line of one or two characters falls back to it.
    static func letterSize(of block: ScanTextBlock) -> Double {
        var width = 0.0
        var units = 0.0
        var heights: [Double] = []
        for line in block.lines {
            let count = characterUnits(line.text)
            heights.append(line.box.height)
            guard count >= 3 else { continue }
            width += line.box.width
            units += count
        }
        if units > 0 { return width / units }
        // Width per character and height are different measures; scale height to the usual
        // ratio of a Latin character's width to its line's height.
        return (heights.max() ?? 0) * 0.5
    }

    /// The page's body text size: the size most of its characters are set in (the median, each
    /// line weighted by its length). Nil for a page with no measurable text.
    static func bodyLetterSize(of blocks: [ScanTextBlock]) -> Double? {
        var samples: [(size: Double, weight: Double)] = []
        for block in blocks {
            let size = letterSize(of: block)
            guard size > 0 else { continue }
            let weight = block.lines.reduce(0) { $0 + characterUnits($1.text) }
            samples.append((size, weight))
        }
        guard !samples.isEmpty else { return nil }
        samples.sort { $0.size < $1.size }
        let half = samples.reduce(0) { $0 + $1.weight } / 2
        var running = 0.0
        for sample in samples {
            running += sample.weight
            if running >= half { return sample.size }
        }
        return samples.last?.size
    }

    /// The characters of `text` that take room, a wide (CJK) one counted as two.
    static func characterUnits(_ text: String) -> Double {
        var units = 0.0
        for scalar in text.unicodeScalars where !scalar.properties.isWhitespace {
            units += ScanText.isWide(scalar) ? 2 : 1
        }
        return units
    }

    /// A line that ends with sentence punctuation (a heading does not).
    static func endsLikeASentence(_ line: String) -> Bool {
        ScanText.endsWithClosingPunctuation(line)
    }
}

/// The character rules the layout and the builder share.
enum ScanText {
    /// Chinese, Japanese and Korean characters (and their punctuation). Wrapped lines join with no
    /// space beside a Chinese or Japanese one (`joinsWithoutSpace`, scan spec §3.4).
    static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF,   // Hangul Jamo
             0x2E80...0x2FDF,   // CJK radicals, Kangxi
             0x3000...0x303F,   // CJK symbols and punctuation
             0x3040...0x309F,   // Hiragana
             0x30A0...0x30FF,   // Katakana
             0x3100...0x312F,   // Bopomofo
             0x3130...0x318F,   // Hangul compatibility Jamo
             0x31F0...0x31FF,   // Katakana phonetic extensions
             0x3400...0x4DBF,   // CJK extension A
             0x4E00...0x9FFF,   // CJK unified ideographs
             0xA960...0xA97F,   // Hangul Jamo extended A
             0xAC00...0xD7AF,   // Hangul syllables
             0xF900...0xFAFF,   // CJK compatibility ideographs
             0xFE30...0xFE4F,   // CJK compatibility forms
             0xFF00...0xFFEF,   // Half- and fullwidth forms
             0x20000...0x2FA1F: // CJK extensions B–F, compatibility supplement
            true
        default:
            false
        }
    }

    /// Hangul: Korean is wide like Chinese and Japanese but puts spaces between words.
    static func isHangul(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7AF, 0xD7B0...0xD7FF,
             0xFFA0...0xFFDC:
            true
        default:
            false
        }
    }

    /// Chinese and Japanese (not Korean, which spaces its words): a wrapped line joins the next
    /// with no space beside one of these.
    static func joinsWithoutSpace(_ scalar: Unicode.Scalar) -> Bool {
        isCJK(scalar) && !isHangul(scalar)
    }

    /// A character set wide (two Latin characters' room).
    static func isWide(_ scalar: Unicode.Scalar) -> Bool {
        isCJK(scalar) && !(0xFF61...0xFFDC).contains(scalar.value)
    }

    /// The punctuation that ends a sentence, and the closing quotes and brackets that may follow it.
    static let endingPunctuation: Set<Character> = [".", "!", "?", ":", ";", "。", "！", "？", "：", "；"]
    static let closers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "」", "』", "）", "》", "】", "〉", "»"]

    /// `line` ends with ending punctuation, optionally followed by closing quotes or brackets.
    static func endsWithClosingPunctuation(_ line: String) -> Bool {
        var trimmed = Substring(line.trimmingCharacters(in: .whitespaces))
        while let last = trimmed.last, closers.contains(last) { trimmed = trimmed.dropLast() }
        guard let last = trimmed.last else { return false }
        return endingPunctuation.contains(last)
    }
}
