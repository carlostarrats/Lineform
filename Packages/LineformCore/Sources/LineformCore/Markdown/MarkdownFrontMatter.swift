import Foundation

/// A leading YAML front matter block, the ONE definition every consumer reads: Writing Tools
/// protection and spell check (`range(in:)`, over raw text), the Read renderer, read aloud, the
/// outline and the AI structure map (`closingLineIndex(in:)`, over `markdownSourceLines` lines),
/// and Slides. The Quick Look appex cannot import this file and mirrors it by hand
/// (`QuickLookFrontMatter`); `MarkdownFrontMatterTests` asserts they agree.
///
/// The shape: `---` alone on line 1 (after an optional BOM), LF or CRLF, closed by the first
/// later line that begins with `---`. A block that never closes is not front matter.
///
/// In Read only `title`, `date` and `author` are shown (a small "date · author" line above the
/// title); every other key is hidden. Values are single-line scalars, `key: value`, with matching
/// outer quotes removed; anything else (a list, a nested map, a block scalar) is treated as
/// absent. Nothing here ever changes the document.
public struct MarkdownFrontMatter: Equatable, Sendable {
    public var title: String?
    /// The date exactly as written; `displayDate` formats it.
    public var date: String?
    public var author: String?

    public init(title: String? = nil, date: String? = nil, author: String? = nil) {
        self.title = title
        self.date = date
        self.author = author
    }

    /// No shown key: the block renders nothing in Read.
    public var isEmpty: Bool { title == nil && date == nil && author == nil }

    // MARK: - The range rule

    /// The block's UTF-16 range in RAW document text, from 0 (a BOM belongs to the block it
    /// precedes) through the closing `---` and its line ending; nil when there is none.
    public static func range(in text: String) -> NSRange? {
        range(in: text as NSString)
    }

    /// The `String` overload's work, without bridging the whole document for a prefix test.
    public static func range(in nsText: NSString) -> NSRange? {
        // A UTF-8 byte-order mark sits before the opening `---`, so testing the raw prefix left
        // a BOM'd file's front matter completely unprotected: Writing Tools could rewrite the
        // YAML, the spell checker flagged every key, and ⌘1 inside it prepended a heading marker.
        // The returned range still starts at 0 — the mark belongs to the block it precedes.
        let bom = nsText.length > 0 && nsText.character(at: 0) == markdownByteOrderMark ? 1 : 0
        let prefix = String(repeating: "\u{FEFF}", count: bom)
        let opensWithCRLF = nsText.hasPrefix(prefix + "---\r\n")
        guard opensWithCRLF || nsText.hasPrefix(prefix + "---\n") else {
            return nil
        }

        // Search from the opening delimiter's own trailing newline so a closing "\n---" that
        // immediately follows the opening — i.e. empty front matter ("---\n---") — is detected.
        let newlineOffset = bom + (opensWithCRLF ? 4 : 3)
        let searchRange = NSRange(location: newlineOffset, length: max(0, nsText.length - newlineOffset))
        let closingRange = nsText.range(of: "\n---", options: [], range: searchRange)
        guard closingRange.location != NSNotFound else {
            return nil
        }

        // Consume the closing "---" and its line ending, which is "\r\n", "\n", or absent at EOF.
        var end = NSMaxRange(closingRange)
        if end < nsText.length, nsText.character(at: end) == UInt16(UnicodeScalar("\r").value) {
            end += 1
        }
        if end < nsText.length, nsText.character(at: end) == UInt16(UnicodeScalar("\n").value) {
            end += 1
        }
        return NSRange(location: 0, length: min(nsText.length, end))
    }

    /// The same rule over `markdownSourceLines(in:)` lines (CR and line-0 BOM already stripped):
    /// the index of the closing line, or nil when line 0 does not open a closed block.
    public static func closingLineIndex(in lines: [String]) -> Int? {
        guard lines.count > 1, lines[0] == "---" else { return nil }
        for index in 1..<lines.count where lines[index].hasPrefix("---") {
            return index
        }
        return nil
    }

    // MARK: - Reading the keys

    /// The shown keys of the block whose closing line is `closingIndex`.
    public static func parse(lines: [String], closingIndex: Int) -> MarkdownFrontMatter {
        guard closingIndex > 1, closingIndex <= lines.count else { return MarkdownFrontMatter() }
        var result = MarkdownFrontMatter()
        for line in lines[1..<closingIndex] {
            guard let (key, value) = scalar(in: line) else { continue }
            switch key {
            case "title" where result.title == nil: result.title = value
            case "date" where result.date == nil: result.date = value
            case "author" where result.author == nil: result.author = value
            default: break
            }
        }
        return result
    }

    /// The front matter of `text`, or nil when it has none.
    public static func read(_ text: String) -> MarkdownFrontMatter? {
        let lines = markdownSourceLines(in: text).lines
        guard let closing = closingLineIndex(in: lines) else { return nil }
        return parse(lines: lines, closingIndex: closing)
    }

    /// `key: value` on one line, top level only (an indented line belongs to a nested map). The
    /// key is lowercased; the value is trimmed and its matching outer quotes removed. A value that
    /// opens a list, a map, a block scalar or a comment is absent, and so is an empty one.
    static func scalar(in line: String) -> (key: String, value: String)? {
        guard let first = line.first, !first.isWhitespace, first != "#", first != "-" else { return nil }
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        // `key:value` with no space is not a YAML mapping (`http://…` would split).
        if let next = line[line.index(after: colon)...].first, !next.isWhitespace { return nil }
        guard !value.isEmpty, let opener = value.first, !"[{|>&*!#".contains(opener) else { return nil }
        if value.count >= 2, let last = value.last, (opener == "\"" || opener == "'"), last == opener {
            value = String(value.dropFirst().dropLast())
        }
        value = value.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : (key, value)
    }

    // MARK: - Showing it

    /// The small line above the title: the date, then the author, joined by " · "; nil when
    /// neither is present.
    public func headerLine(locale: Locale = MarkdownFrontMatter.appLocale) -> String? {
        let parts = [date.map { Self.displayDate($0, locale: locale) }, author].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A date that parses (`2026-11-20`, optionally followed by a time) as the medium date in
    /// `locale` ("Nov 20, 2026"); anything else exactly as written. The date is the one written:
    /// a time or a zone after it never moves it to another day.
    public static func displayDate(_ raw: String, locale: Locale = MarkdownFrontMatter.appLocale) -> String {
        guard let components = dateComponents(raw) else { return raw }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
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

    static func dateComponents(_ raw: String) -> DateComponents? {
        let ns = raw as NSString
        guard let match = dateRegex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
              let year = Int(ns.substring(with: match.range(at: 1))),
              let month = Int(ns.substring(with: match.range(at: 2))),
              let day = Int(ns.substring(with: match.range(at: 3)))
        else { return nil }
        return DateComponents(year: year, month: month, day: day)
    }

    private static let dateRegex = try! NSRegularExpression(
        pattern: #"^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[T ][0-9]{2}:[0-9]{2}(?::[0-9]{2}(?:\.[0-9]+)?)?(?:Z|[+-][0-9]{2}:?[0-9]{2})?)?$"#
    )

    /// The app's interface language (the medium date follows it, as the rest of the chrome does).
    public static var appLocale: Locale {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// Whether a heading's text is the title: surrounding whitespace and inline markers ignored.
    public func titleMatches(heading: String) -> Bool {
        guard let title else { return false }
        return Self.comparable(title) == Self.comparable(heading)
    }

    static func comparable(_ text: String) -> String {
        SpeechTextExtractor.stripInlineMarkers(text).trimmingCharacters(in: .whitespaces)
    }
}
