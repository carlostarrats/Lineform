import Foundation

/// One base64 picture destination that Write draws folded into a chip ("image1 · PNG · 84 KB").
/// DISPLAY ONLY: the text storage, the file, undo, copy and Find keep every character; the editor
/// hides `foldRange`'s glyphs in layout and draws the chip in their place. Found LINE-LOCALLY
/// (one line's text, nothing else), so it never depends on other lines.
public struct EmbeddedImageFold: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `[label]: data:image/…` — Delete removes the whole definition line.
        case definition
        /// `![alt](data:image/…)` — Delete removes the whole `![…](…)`.
        case inline
        /// A long `data:image/…` run whose Markdown around it is broken (a deleted `(`, text typed
        /// after a definition): still folded, so one keystroke never shows a wall of base64 (or
        /// makes TextKit lay out megabytes of it). Delete removes the run.
        case loose
    }

    public let kind: Kind
    /// The destination (with Google Docs' angle brackets when present), in DOCUMENT coordinates.
    /// This is what is hidden; the chip is drawn over its first character.
    public let foldRange: NSRange
    /// What Backspace after the chip / Delete before it removes, in document coordinates.
    public let removalRange: NSRange
    /// The definition's label or the inline image's alt text (may be empty).
    public let name: String
    /// nil when the type is not one Lineform can show (still folded: never a wall of letters).
    public let format: EmbeddedImageData.Format?
    public let byteCount: Int
    /// The line's content range (no terminator), in document coordinates: lets the index shift a
    /// fold past an edit, and redo a definition's removal range, without re-reading its line.
    let lineRange: NSRange

    /// "image1 · PNG · 84 KB". `fallbackName` names an inline picture with no alt text.
    public func chipText(fallbackName: String) -> String {
        let shownName = name.trimmingCharacters(in: .whitespaces).isEmpty ? fallbackName : name
        let size = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .file)
        if let format {
            return "\(shownName) · \(format.displayName) · \(size)"
        }
        return "\(shownName) · \(size)"
    }

    /// The folds on one line. `line` is the line's text WITHOUT its terminator and `lineRange` its
    /// range in `text` (same length); `text` is only used to widen a definition's removal range
    /// over its line ending.
    public static func folds(inLine line: String, lineRange: NSRange, text: NSString) -> [EmbeddedImageFold] {
        // Cheap gate: almost every line has no data URI at all.
        guard (line as NSString).range(of: "data:image/", options: [.caseInsensitive, .literal]).location != NSNotFound else {
            return []
        }
        if let definition = MarkdownReferenceDefinition.parse(line),
           EmbeddedImageData.isDataImage(definition.destination) {
            let picture = EmbeddedImageData.summary(ofDestination: definition.destination)
            return [EmbeddedImageFold(
                kind: .definition,
                foldRange: NSRange(location: lineRange.location + definition.destinationRange.location, length: definition.destinationRange.length),
                removalRange: wholeLineRemoval(lineRange, in: text),
                name: definition.label,
                format: picture.format,
                byteCount: picture.byteCount,
                lineRange: lineRange
            )]
        }
        let ns = line as NSString
        var result: [EmbeddedImageFold] = []
        for match in MarkdownInlineSyntax.image.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let destinationRange = match.range(at: 2)
            let destination = ns.substring(with: destinationRange)
            guard EmbeddedImageData.isDataImage(destination) else { continue }
            let picture = EmbeddedImageData.summary(ofDestination: destination)
            result.append(EmbeddedImageFold(
                kind: .inline,
                foldRange: NSRange(location: lineRange.location + destinationRange.location, length: destinationRange.length),
                removalRange: NSRange(location: lineRange.location + match.range.location, length: match.range.length),
                name: ns.substring(with: match.range(at: 1)),
                format: picture.format,
                byteCount: picture.byteCount,
                lineRange: lineRange
            ))
        }
        result += looseFolds(inLine: ns, lineRange: lineRange, covered: result.map(\.foldRange))
        return result.sorted { $0.foldRange.location < $1.foldRange.location }
    }

    /// Base64 characters a bare `data:image/` run needs before it is folded loose — short enough
    /// that any real picture qualifies, long enough that prose MENTIONING `data:image/png` never does.
    static let looseFoldMinimumLength = 256

    private static func looseFolds(inLine ns: NSString, lineRange: NSRange, covered: [NSRange]) -> [EmbeddedImageFold] {
        var result: [EmbeddedImageFold] = []
        var searchStart = 0
        while searchStart < ns.length {
            let hit = ns.range(of: "data:image/", options: [.caseInsensitive, .literal], range: NSRange(location: searchStart, length: ns.length - searchStart))
            guard hit.location != NSNotFound else { break }
            var end = NSMaxRange(hit)
            while end < ns.length {
                let c = ns.character(at: end)
                if c == 0x20 || c == 0x09 || c == 0x29 || c == 0x3E || c == 0x3C { break } // space, tab, ) > <
                end += 1
            }
            searchStart = max(end, NSMaxRange(hit))
            let local = NSRange(location: hit.location, length: end - hit.location)
            let document = NSRange(location: lineRange.location + local.location, length: local.length)
            guard local.length >= looseFoldMinimumLength,
                  !covered.contains(where: { NSIntersectionRange($0, document).length > 0 }) else { continue }
            let destination = ns.substring(with: local)
            let picture = EmbeddedImageData.summary(ofDestination: destination)
            result.append(EmbeddedImageFold(
                kind: .loose,
                foldRange: document,
                removalRange: document,
                name: "",
                format: picture.format,
                byteCount: picture.byteCount,
                lineRange: lineRange
            ))
        }
        return result
    }

    /// The line plus its own `\n` / `\r\n`; for the last line, the PRECEDING line ending instead,
    /// so removing it never leaves a trailing blank line behind.
    static func wholeLineRemoval(_ lineRange: NSRange, in text: NSString) -> NSRange {
        let end = NSMaxRange(lineRange)
        if end < text.length {
            if text.character(at: end) == 0x0D, end + 1 < text.length, text.character(at: end + 1) == 0x0A {
                return NSRange(location: lineRange.location, length: lineRange.length + 2)
            }
            return NSRange(location: lineRange.location, length: lineRange.length + 1)
        }
        var start = lineRange.location
        if start > 0, text.character(at: start - 1) == 0x0A {
            start -= 1
            if start > 0, text.character(at: start - 1) == 0x0D { start -= 1 }
        }
        return NSRange(location: start, length: end - start)
    }
}

/// Every fold in a document, kept current through edits WITHOUT rescanning the document: an edit
/// rescans only the lines it touches and shifts the folds after it. A huge base64 line is parsed
/// once, not per keystroke.
public struct EmbeddedImageFoldIndex: Equatable, Sendable {
    public private(set) var folds: [EmbeddedImageFold] = []

    public init() {}

    public init(text: NSString) {
        rebuild(text: text)
    }

    public mutating func rebuild(text: NSString) {
        folds = Self.scan(text: text, in: NSRange(location: 0, length: text.length))
    }

    /// After `text` changed: `editedRange` is the replacement's range in the NEW text and
    /// `changeInLength` its length delta (TextKit's `processEditing` values).
    ///
    /// Only the edited LINES are re-read. A fold on any other line is unchanged text, so it is kept
    /// (shifted by the delta when it lies after the edit) and only a definition's removal range is
    /// redone from its stored line range — O(1), so typing beside a 10 MB base64 line never re-reads
    /// it. (A definition's removal reaches over a neighbouring line ending, and whether it is the
    /// last line can change with an edit after it.)
    public mutating func apply(editedRange: NSRange, changeInLength: Int, text: NSString) {
        let edited = Self.lineSpan(of: editedRange, in: text)
        // `edited` ends after the edit, so its end maps back to the old text by the delta.
        let oldEditedEnd = NSMaxRange(edited) - changeInLength
        var kept: [EmbeddedImageFold] = []
        for fold in folds {
            let shift: Int
            if NSMaxRange(fold.lineRange) < edited.location {
                shift = 0
            } else if fold.lineRange.location > oldEditedEnd {
                shift = changeInLength
            } else {
                continue // on an edited line: re-read below
            }
            let line = NSRange(location: fold.lineRange.location + shift, length: fold.lineRange.length)
            let removal = fold.kind == .definition
                ? EmbeddedImageFold.wholeLineRemoval(line, in: text)
                : NSRange(location: fold.removalRange.location + shift, length: fold.removalRange.length)
            kept.append(EmbeddedImageFold(
                kind: fold.kind,
                foldRange: NSRange(location: fold.foldRange.location + shift, length: fold.foldRange.length),
                removalRange: removal,
                name: fold.name,
                format: fold.format,
                byteCount: fold.byteCount,
                lineRange: line
            ))
        }
        folds = Self.deduplicated((kept + Self.scan(text: text, in: edited)).sorted { $0.foldRange.location < $1.foldRange.location })
    }

    /// The hidden range containing `location`, if any — without copying the fold. The layout
    /// delegates ask this once per hidden glyph (millions for a big picture), so it skips
    /// `fold(containing:)`'s struct copy.
    public func foldRange(containing location: Int) -> NSRange? {
        folds.withUnsafeBufferPointer { buffer in
            var low = 0
            var high = buffer.count - 1
            while low <= high {
                let mid = (low + high) / 2
                let range = buffer[mid].foldRange
                if location < range.location { high = mid - 1 }
                else if location >= NSMaxRange(range) { low = mid + 1 }
                else { return range }
            }
            return nil
        }
    }

    /// The fold whose hidden range contains `location`, if any.
    public func fold(containing location: Int) -> EmbeddedImageFold? {
        var low = 0
        var high = folds.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = folds[mid].foldRange
            if location < range.location { high = mid - 1 }
            else if location >= NSMaxRange(range) { low = mid + 1 }
            else { return folds[mid] }
        }
        return nil
    }

    /// Folds intersecting `range`.
    public func folds(intersecting range: NSRange) -> [EmbeddedImageFold] {
        folds.filter { NSIntersectionRange($0.foldRange, range).length > 0 || ($0.foldRange.location >= range.location && $0.foldRange.location < NSMaxRange(range)) }
    }

    private static func deduplicated(_ sorted: [EmbeddedImageFold]) -> [EmbeddedImageFold] {
        var out: [EmbeddedImageFold] = []
        for fold in sorted where out.last?.foldRange != fold.foldRange { out.append(fold) }
        return out
    }

    /// Whole lines (split on `\n` only, `\r` trimmed from the content) covering `range`.
    static func lineSpan(of range: NSRange, in text: NSString) -> NSRange {
        let length = text.length
        let from = min(max(range.location, 0), length)
        let to = min(NSMaxRange(range), length)
        // Searched, not walked one character at a time: a picture's line can be megabytes long.
        let before = text.range(of: "\n", options: [.literal, .backwards], range: NSRange(location: 0, length: from))
        let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        let after = text.range(of: "\n", options: .literal, range: NSRange(location: to, length: length - to))
        let end = after.location == NSNotFound ? length : after.location
        return NSRange(location: start, length: end - start)
    }

    static func scan(text: NSString, in span: NSRange) -> [EmbeddedImageFold] {
        var result: [EmbeddedImageFold] = []
        var searchStart = span.location
        let spanEnd = NSMaxRange(span)
        var lastLineStart = -1
        while searchStart < spanEnd {
            let hit = text.range(of: "data:image/", options: [.caseInsensitive, .literal], range: NSRange(location: searchStart, length: spanEnd - searchStart))
            guard hit.location != NSNotFound else { break }
            let line = lineSpan(of: NSRange(location: hit.location, length: 0), in: text)
            if line.location != lastLineStart {
                lastLineStart = line.location
                var content = line
                if content.length > 0, text.character(at: NSMaxRange(content) - 1) == 0x0D { content.length -= 1 }
                result += EmbeddedImageFold.folds(inLine: text.substring(with: content), lineRange: content, text: text)
            }
            searchStart = NSMaxRange(line) + 1
        }
        return result
    }
}
