import Foundation

/// The text side of "Linked ▾ / Embedded ▾" (spec 2026-11-30-embedded-images-design.md): which
/// picture a line holds, and the exact edits that embed it in the note or save it as a file and
/// link it. Pure — the pixels (shrink, encode, write the file) are `ImageEmbedEncoder`'s and the
/// app's; the edit is applied by the editor as ONE undo step.
public enum ImageEmbedding {
    /// One text replacement, in document coordinates.
    public struct Edit: Equatable, Sendable {
        public let range: NSRange
        public let replacement: String
        public init(range: NSRange, replacement: String) {
            self.range = range
            self.replacement = replacement
        }
    }

    public enum State: Equatable, Sendable {
        /// A local path (`images/ridge.jpg`): offers Embed in Note.
        case linked(path: String)
        /// A `data:image` picture: offers Save as File and Link.
        case embedded(EmbeddedImageData)
    }

    /// An own-line picture the pill acts on.
    public struct Picture: Equatable, Sendable {
        public let state: State
        public let alt: String
        /// The line's content range (no terminator) in the document.
        public let lineRange: NSRange
        /// The `![…](…)` / `![…][…]` itself, in the document.
        public let markupRange: NSRange
        /// For a reference-style picture: its normalized label and the definition line's removal
        /// range (line + ending), else nil.
        public let referenceLabel: String?
        public let definitionRemovalRange: NSRange?
        /// The exact line text this was read from — an edit is refused if the line changed.
        public let lineText: String
    }

    private static let inlinePattern = try! NSRegularExpression(pattern: #"^[ \t]*(!\[([^\]\n]*)\]\(([^\)\n]+)\))[ \t]*$"#)
    private static let referencePattern = try! NSRegularExpression(pattern: #"^[ \t]*(!\[([^\]\n]*)\](?:\[([^\]\n]*)\])?)[ \t]*$"#)

    /// The picture on the line containing `location`, when the line is ONLY that picture and it is
    /// local or embedded (remote `http(s)` pictures get no pill: nothing is ever fetched).
    /// Inline pictures are read from the line alone; a reference-style one looks up its definition.
    public static func picture(at location: Int, in text: NSString) -> Picture? {
        guard location >= 0, location <= text.length else { return nil }
        var line = EmbeddedImageFoldIndex.lineSpan(of: NSRange(location: location, length: 0), in: text)
        if line.length > 0, text.character(at: NSMaxRange(line) - 1) == 0x0D { line.length -= 1 }
        var lineText = text.substring(with: line)
        var lineOffset = line.location
        if lineText.hasPrefix("\u{FEFF}") {
            lineText.removeFirst()
            lineOffset += 1
        }
        let ns = lineText as NSString
        let whole = NSRange(location: 0, length: ns.length)
        // Cheap gate: the line must start (after spaces) with `![`.
        guard lineText.trimmingCharacters(in: .whitespaces).hasPrefix("![") else { return nil }

        if let match = inlinePattern.firstMatch(in: lineText, range: whole) {
            let path = ns.substring(with: match.range(at: 3))
            guard let state = state(for: path) else { return nil }
            return Picture(
                state: state,
                alt: ns.substring(with: match.range(at: 2)),
                lineRange: line,
                markupRange: NSRange(location: lineOffset + match.range(at: 1).location, length: match.range(at: 1).length),
                referenceLabel: nil,
                definitionRemovalRange: nil,
                lineText: text.substring(with: line)
            )
        }
        guard let match = referencePattern.firstMatch(in: lineText, range: whole) else { return nil }
        let alt = ns.substring(with: match.range(at: 2))
        let labelRange = match.range(at: 3)
        let rawLabel = (labelRange.location == NSNotFound || labelRange.length == 0) ? alt : ns.substring(with: labelRange)
        let label = MarkdownReferenceDefinition.normalizedLabel(rawLabel)
        guard !label.isEmpty, let definition = definitionLine(for: label, in: text),
              let state = state(for: definition.destination) else { return nil }
        return Picture(
            state: state,
            alt: alt,
            lineRange: line,
            markupRange: NSRange(location: lineOffset + match.range(at: 1).location, length: match.range(at: 1).length),
            referenceLabel: label,
            definitionRemovalRange: definition.removal,
            lineText: text.substring(with: line)
        )
    }

    private static func state(for destination: String) -> State? {
        let trimmed = destination.trimmingCharacters(in: .whitespaces)
        if EmbeddedImageData.isDataImage(trimmed) {
            guard let picture = EmbeddedImageData(destination: trimmed) else { return nil }
            return .embedded(picture)
        }
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") || lowered.hasPrefix("data:") { return nil }
        return .linked(path: trimmed)
    }

    /// The FIRST definition of `label` (CommonMark), outside code fences.
    private static func definitionLine(for label: String, in text: NSString) -> (destination: String, removal: NSRange)? {
        let source = markdownSourceLines(in: text as String)
        var fence: (character: Character, length: Int)?
        for (index, line) in source.lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if MermaidFence.isClosingFence(trimmed, matching: open) { fence = nil }
                continue
            }
            if let marker = MermaidFence.openingMarker(trimmed) { fence = marker; continue }
            guard let definition = MarkdownReferenceDefinition.parse(line),
                  MarkdownReferenceDefinition.normalizedLabel(definition.label) == label,
                  MarkdownReferenceDefinition.canStartDefinition(previousLine: index > 0 ? source.lines[index - 1] : nil)
            else { continue }
            var content = source.ranges[index]
            // `ranges` excludes the BOM and the `\r`; the removal covers the raw line.
            if index == 0, content.location > 0 { content = NSRange(location: 0, length: content.length + content.location) }
            if NSMaxRange(content) < text.length, text.character(at: NSMaxRange(content)) == 0x0D { content.length += 1 }
            if content.length > 0, text.character(at: NSMaxRange(content) - 1) == 0x0D { content.length -= 1 }
            return (definition.destination, EmbeddedImageFold.wholeLineRemoval(content, in: text))
        }
        return nil
    }

    /// True when `label` is used by more than one reference in the document (`![a][label]`,
    /// `[text][label]`, `![label]`), so its definition must stay.
    static func labelIsShared(_ label: String, in text: NSString) -> Bool {
        referenceCount(label, in: text) > 1
    }

    /// How many references use `label` (`![a][label]`, `[text][label]`, `![label]`); a malformed
    /// label counts as used (never removes a definition something might need).
    static func referenceCount(_ label: String, in text: NSString) -> Int {
        let escaped = NSRegularExpression.escapedPattern(for: label).replacingOccurrences(of: " ", with: #"\s+"#)
        guard let regex = try? NSRegularExpression(
            pattern: #"\]\[\s*"# + escaped + #"\s*\]|!\[\s*"# + escaped + #"\s*\](?:\[\s*\])?(?![\[(:])"#,
            options: [.caseInsensitive]
        ) else { return Int.max }
        return regex.numberOfMatches(in: text as String, range: NSRange(location: 0, length: text.length))
    }

    /// Embed in Note: the picture becomes `![alt](data:…)` on its own line. A reference-style
    /// picture's definition line goes too when nothing else uses it. Edits are sorted last-first,
    /// ready to apply in order.
    public static func embedEdits(for picture: Picture, dataURI: String, in text: NSString) -> [Edit] {
        rewriteEdits(for: picture, newDestination: dataURI, in: text)
    }

    /// Save as File and Link: the picture becomes `![alt](path)` (path already Markdown-safe —
    /// `ImageLinkRewrite.markdownDestination(for:)`).
    public static func linkEdits(for picture: Picture, path: String, in text: NSString) -> [Edit] {
        rewriteEdits(for: picture, newDestination: path, in: text)
    }

    private static func rewriteEdits(for picture: Picture, newDestination: String, in text: NSString) -> [Edit] {
        var edits = [Edit(range: picture.markupRange, replacement: "![\(picture.alt)](\(newDestination))")]
        if let label = picture.referenceLabel, let removal = picture.definitionRemovalRange,
           !labelIsShared(label, in: text) {
            edits.append(Edit(range: removal, replacement: ""))
        }
        return edits.sorted { $0.range.location > $1.range.location }
    }

    /// True when `picture` still describes `text` (its line is unchanged), so a slow embed that
    /// finished after the writer typed never lands on the wrong text.
    public static func isCurrent(_ picture: Picture, in text: NSString) -> Bool {
        NSMaxRange(picture.lineRange) <= text.length && text.substring(with: picture.lineRange) == picture.lineText
    }

    // MARK: - Convert every embedded picture (the large-images alert, ⋯ / Format ▸ Image)

    /// One embedded picture "Convert to Linked Images" writes to a file.
    public struct EmbeddedPictureToLink: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case inline
            /// A `[label]: data:…` definition; `removal` is its whole line.
            case definition(label: String, removal: NSRange)
        }
        public let kind: Kind
        /// The destination (with any `<…>`), in document coordinates. Its `location` is the key
        /// for the written file's path in `linkAllEdits`.
        public let destinationRange: NSRange
        /// The alt text or label, a file-name hint (may be empty).
        public let name: String
        public let data: EmbeddedImageData
    }

    /// Every embedded picture in `text` that can be written to a file: inline `![alt](data:…)`
    /// and `[label]: data:…` definitions (first definition of a label only), outside code fences.
    /// Broken ("loose") runs and unsupported types are left as they are.
    public static func embeddedPicturesToLink(in text: NSString) -> [EmbeddedPictureToLink] {
        let folds = EmbeddedImageFoldIndex(text: text).folds.filter { $0.kind != .loose }
        guard !folds.isEmpty else { return [] }
        let fenced = fencedLineStarts(in: text)
        var seenLabels: Set<String> = []
        return folds.compactMap { fold in
            guard !fenced.contains(fold.lineRange.location) else { return nil }
            var destination = text.substring(with: fold.foldRange)
            if destination.hasPrefix("<"), destination.hasSuffix(">") { destination = String(destination.dropFirst().dropLast()) }
            guard let data = EmbeddedImageData(destination: destination) else { return nil }
            switch fold.kind {
            case .inline:
                return EmbeddedPictureToLink(kind: .inline, destinationRange: fold.foldRange, name: fold.name, data: data)
            case .definition:
                let label = MarkdownReferenceDefinition.normalizedLabel(fold.name)
                guard !label.isEmpty, seenLabels.insert(label).inserted else { return nil }
                return EmbeddedPictureToLink(kind: .definition(label: label, removal: fold.removalRange),
                                             destinationRange: fold.foldRange, name: fold.name, data: data)
            case .loose:
                return nil
            }
        }
    }

    /// The edits (last-first, ONE undo step) that point each picture in `pictures` at its file.
    /// `paths` maps a picture's `destinationRange.location` to its Markdown-safe path; a picture
    /// with no path is left embedded. Inline pictures keep their alt text. A reference picture on
    /// its own line becomes `![alt](path)`; its definition line goes when every reference to the
    /// label was converted, else the definition itself points at the file.
    public static func linkAllEdits(for pictures: [EmbeddedPictureToLink], paths: [Int: String], in text: NSString) -> [Edit] {
        var edits: [Edit] = []
        var definitions: [String: (picture: EmbeddedPictureToLink, path: String, removal: NSRange)] = [:]
        for picture in pictures {
            guard let path = paths[picture.destinationRange.location] else { continue }
            switch picture.kind {
            case .inline:
                edits.append(Edit(range: picture.destinationRange, replacement: path))
            case .definition(let label, let removal):
                definitions[label] = (picture, path, removal)
            }
        }
        guard !definitions.isEmpty else { return edits.sorted { $0.range.location > $1.range.location } }

        var converted: [String: Int] = [:]
        let source = markdownSourceLines(in: text as String)
        var fence: (character: Character, length: Int)?
        for (index, line) in source.lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if MermaidFence.isClosingFence(trimmed, matching: open) { fence = nil }
                continue
            }
            if let marker = MermaidFence.openingMarker(trimmed) { fence = marker; continue }
            guard trimmed.hasPrefix("![") else { continue }
            let ns = line as NSString
            let whole = NSRange(location: 0, length: ns.length)
            guard inlinePattern.firstMatch(in: line, range: whole) == nil,
                  let match = referencePattern.firstMatch(in: line, range: whole) else { continue }
            let alt = ns.substring(with: match.range(at: 2))
            let labelRange = match.range(at: 3)
            let raw = (labelRange.location == NSNotFound || labelRange.length == 0) ? alt : ns.substring(with: labelRange)
            let label = MarkdownReferenceDefinition.normalizedLabel(raw)
            guard let entry = definitions[label] else { continue }
            let markup = NSRange(location: source.ranges[index].location + match.range(at: 1).location, length: match.range(at: 1).length)
            edits.append(Edit(range: markup, replacement: "![\(alt)](\(entry.path))"))
            converted[label, default: 0] += 1
        }
        for (label, entry) in definitions {
            let uses = referenceCount(label, in: text)
            if uses > 0, converted[label, default: 0] >= uses {
                edits.append(Edit(range: entry.removal, replacement: ""))
            } else {
                edits.append(Edit(range: entry.picture.destinationRange, replacement: entry.path))
            }
        }
        return edits.sorted { $0.range.location > $1.range.location }
    }

    /// `edits` (any order, non-overlapping) as ONE replacement over the span they cover. Applied
    /// through the editor this is one text change: the view lays the note out once, not once per
    /// picture (each re-layout of a multi-MB note costs seconds on iPhone), and Undo is one step.
    public static func mergedEdit(_ edits: [Edit], in text: NSString) -> Edit? {
        guard let first = edits.min(by: { $0.range.location < $1.range.location }),
              let last = edits.max(by: { NSMaxRange($0.range) < NSMaxRange($1.range) }) else { return nil }
        let span = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
        let piece = NSMutableString(string: text.substring(with: span))
        for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
            piece.replaceCharacters(in: NSRange(location: edit.range.location - span.location, length: edit.range.length),
                                    with: edit.replacement)
        }
        return Edit(range: span, replacement: piece as String)
    }

    /// The start of every line inside a fenced code block (fence lines included).
    private static func fencedLineStarts(in text: NSString) -> Set<Int> {
        let source = markdownSourceLines(in: text as String)
        var result: Set<Int> = []
        var fence: (character: Character, length: Int)?
        for (index, line) in source.lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                result.insert(source.ranges[index].location)
                if MermaidFence.isClosingFence(trimmed, matching: open) { fence = nil }
                continue
            }
            if let marker = MermaidFence.openingMarker(trimmed) {
                fence = marker
                result.insert(source.ranges[index].location)
            }
        }
        return result
    }
}

/// A note whose embedded pictures are big enough that opening it takes seconds (the editors lay
/// out every hidden base64 character). Measured 2026-11-30 on the iPhone simulator: ~0.7 s per MB
/// of base64, ~1.6 s at 2 MB. At `threshold` the apps show "Loading images…" while the note opens
/// and then offer Convert to Linked Images (mockup `large-pictures-notice.html`).
public enum LargeEmbeddedImages {
    /// Base64 characters of embedded pictures in the whole note (the TOTAL: twenty small pictures
    /// count the same as one big one).
    public static let threshold = 3_000_000

    public static func embeddedCharacterCount(in text: NSString) -> Int {
        MarkdownTokenStyler.embeddedPayloads(in: text, scope: NSRange(location: 0, length: text.length), longerThan: 0)
            .reduce(0) { $0 + $1.length }
    }

    public static func isLarge(_ text: NSString) -> Bool {
        // Cheap gate: a note shorter than the threshold cannot hold that much base64.
        text.length >= threshold && embeddedCharacterCount(in: text) >= threshold
    }
}

/// The notes whose large-images notice got "Not Now": never asked again (both apps). Their paths,
/// newest last, capped so the list never grows without end.
public enum LargeImagesDecline {
    public static let defaultsKey = "LargeEmbeddedImagesDeclinedNotes"
    public static let limit = 300

    public static func contains(_ key: String, defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: defaultsKey) ?? []).contains(key)
    }

    public static func insert(_ key: String, defaults: UserDefaults = .standard) {
        var keys = (defaults.stringArray(forKey: defaultsKey) ?? []).filter { $0 != key }
        keys.append(key)
        defaults.set(Array(keys.suffix(limit)), forKey: defaultsKey)
    }
}
