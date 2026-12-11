import Foundation

/// A picture written INTO the Markdown file as a base64 `data:` URI — what Codex, Google Docs and
/// similar exports write (`[image1]: data:image/png;base64,iVBOR…`). Pure parsing: nothing here
/// decodes pixels, and nothing ever touches the network. Spec:
/// `docs/superpowers/specs/2026-11-30-embedded-images-design.md`.
public struct EmbeddedImageData: Equatable, Sendable {
    public enum Format: String, Sendable, CaseIterable {
        case png, jpeg, gif, webp, heic, svg

        /// The short type name the Write chip shows ("PNG"). Document-neutral, never localized.
        public var displayName: String {
            switch self {
            case .png: "PNG"
            case .jpeg: "JPEG"
            case .gif: "GIF"
            case .webp: "WebP"
            case .heic: "HEIC"
            case .svg: "SVG"
            }
        }

        /// The `image/…` subtype written in a data URI.
        public var mediaSubtype: String {
            switch self {
            case .png: "png"
            case .jpeg: "jpeg"
            case .gif: "gif"
            case .webp: "webp"
            case .heic: "heic"
            case .svg: "svg+xml"
            }
        }

        /// The file extension Save as File and Link writes.
        public var fileExtension: String {
            switch self {
            case .png: "png"
            case .jpeg: "jpg"
            case .gif: "gif"
            case .webp: "webp"
            case .heic: "heic"
            case .svg: "svg"
            }
        }

        init?(subtype: String) {
            switch subtype.lowercased() {
            case "png": self = .png
            case "jpeg", "jpg", "pjpeg": self = .jpeg
            case "gif": self = .gif
            case "webp": self = .webp
            case "heic", "heif": self = .heic
            case "svg+xml", "svg": self = .svg
            default: return nil
            }
        }
    }

    /// The largest picture Lineform decodes (decoded bytes). Over it, the placeholder shows.
    public static let maxDecodedBytes = 20 * 1024 * 1024

    public let format: Format
    /// The base64 text after the comma, exactly as written (may contain whitespace).
    public let base64: String

    /// True when `destination` starts like a `data:image/…` URI (case-insensitive), whether or not
    /// Lineform can show it. This is what Read hides and Write folds: even an unsupported picture's
    /// base64 is never a wall of letters on screen.
    public static func isDataImage(_ destination: some StringProtocol) -> Bool {
        guard destination.utf8.count >= 11 else { return false }
        return destination.prefix(11).lowercased() == "data:image/"
    }

    /// Parses `data:image/<type>[;param…];base64,<payload>`, or nil when it is not a base64 picture
    /// of a supported type.
    public init?(destination: String) {
        guard Self.isDataImage(destination), let comma = destination.firstIndex(of: ",") else { return nil }
        let header = destination[destination.index(destination.startIndex, offsetBy: 11)..<comma]
        let parts = header.split(separator: ";", omittingEmptySubsequences: false)
        guard let subtype = parts.first, let format = Format(subtype: String(subtype)) else { return nil }
        guard parts.dropFirst().contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "base64" }) else {
            return nil
        }
        self.format = format
        self.base64 = String(destination[destination.index(after: comma)...])
    }

    /// The fold chip's facts — the format `init?(destination:)` would give, and the payload's
    /// `estimatedByteCount` (also when the type is unsupported) — read through `NSString` without
    /// copying or walking a multi-MB payload in Swift. For an ASCII payload (any real base64) the
    /// answers are exactly those of `EmbeddedImageData(destination:)`.
    public static func summary(ofDestination destination: String) -> (format: Format?, byteCount: Int) {
        let ns = destination as NSString
        let comma = ns.range(of: ",", options: .literal)
        guard comma.location != NSNotFound else { return (nil, 0) }
        var format: Format?
        if isDataImage(destination), comma.location >= 11 {
            let header = ns.substring(with: NSRange(location: 11, length: comma.location - 11))
            let parts = header.split(separator: ";", omittingEmptySubsequences: false)
            if let subtype = parts.first, let parsed = Format(subtype: String(subtype)),
               parts.dropFirst().contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "base64" }) {
                format = parsed
            }
        }
        let payloadStart = NSMaxRange(comma)
        var skipped = 0
        var search = NSRange(location: payloadStart, length: ns.length - payloadStart)
        while search.length > 0 {
            let hit = ns.rangeOfCharacter(from: payloadSkippedCharacters, options: .literal, range: search)
            guard hit.location != NSNotFound else { break }
            skipped += hit.length
            let next = NSMaxRange(hit)
            search = NSRange(location: next, length: ns.length - next)
        }
        return (format, (ns.length - payloadStart - skipped) * 3 / 4)
    }

    /// What `estimatedByteCount` does not count.
    private static let payloadSkippedCharacters = CharacterSet(charactersIn: " \t\n\r=")

    public init(format: Format, base64: String) {
        self.format = format
        self.base64 = base64
    }

    /// The decoded size from the payload's length, without decoding (whitespace and padding not
    /// counted). Used for the chip's "84 KB" and the size cap.
    public var estimatedByteCount: Int {
        // Each base64 character carries 6 bits; padding and whitespace carry none.
        var count = 0
        for unit in base64.utf8 {
            switch unit {
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: "="): continue
            default: count += 1
            }
        }
        return count * 3 / 4
    }

    /// The raw bytes, or nil when the base64 is malformed or the picture is over
    /// `maxDecodedBytes`. Whitespace inside the payload is allowed (some tools wrap it); missing
    /// `=` padding is tolerated.
    public func decodedBytes(limit: Int = EmbeddedImageData.maxDecodedBytes) -> Data? {
        guard estimatedByteCount <= limit else { return nil }
        var cleaned = base64.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { return nil }
        let remainder = cleaned.utf8.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 { cleaned += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: cleaned), !data.isEmpty, data.count <= limit else { return nil }
        return data
    }

    /// A data URI for `bytes`, as Embed in Note writes it.
    public static func dataURI(format: Format, bytes: Data) -> String {
        "data:image/\(format.mediaSubtype);base64,\(bytes.base64EncodedString())"
    }
}

/// A reference definition line: `[label]: destination "optional title"` (CommonMark), including
/// Google Docs' `[image1]: <data:image/png;base64,…>`. LINE-LOCAL: it reads one line and nothing
/// else, so the Write editor can use it per line (`MarkdownRangeAnalyzer` stays line-local).
public struct MarkdownReferenceDefinition: Equatable, Sendable {
    /// The label as written (between the brackets).
    public let label: String
    /// The destination, without angle brackets.
    public let destination: String
    /// UTF-16 range of the destination INCLUDING its angle brackets, relative to the line passed in.
    public let destinationRange: NSRange

    /// CommonMark label matching: case-insensitive, inner whitespace collapsed, trimmed.
    public static func normalizedLabel(_ label: some StringProtocol) -> String {
        label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"^ {0,3}\[((?:[^\]\\\n]|\\.){1,999})\]:[ \t]*(?:(<[^<>\n]*>)|([^\s<][^\s]*))(?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'|\([^)\n]*\)))?[ \t]*$"#
    )

    /// Parses `line` (a single line; a trailing `\n`/`\r\n` and a leading BOM are allowed and skipped).
    public static func parse(_ line: String) -> MarkdownReferenceDefinition? {
        let ns = line as NSString
        var start = 0
        var length = ns.length
        if length > 0, ns.character(at: 0) == 0xFEFF { start = 1; length -= 1 }
        if length > 0, ns.character(at: start + length - 1) == 0x0A { length -= 1 }
        if length > 0, ns.character(at: start + length - 1) == 0x0D { length -= 1 }
        // Cheap gate before the regex: the first non-space character must be `[`.
        var probe = start
        while probe < start + length, probe - start < 4, ns.character(at: probe) == 0x20 { probe += 1 }
        guard probe < start + length, ns.character(at: probe) == 0x5B else { return nil }
        let scope = NSRange(location: start, length: length)
        guard let match = pattern.firstMatch(in: line, range: scope) else { return nil }
        let label = ns.substring(with: match.range(at: 1))
        // `[^1]: note` is a footnote, not a link reference definition.
        guard !label.hasPrefix("^"), !normalizedLabel(label).isEmpty else { return nil }
        let bracketed = match.range(at: 2)
        if bracketed.location != NSNotFound {
            let inner = NSRange(location: bracketed.location + 1, length: bracketed.length - 2)
            return MarkdownReferenceDefinition(label: label, destination: ns.substring(with: inner), destinationRange: bracketed)
        }
        let bare = match.range(at: 3)
        return MarkdownReferenceDefinition(label: label, destination: ns.substring(with: bare), destinationRange: bare)
    }

    /// A definition may not continue a paragraph (CommonMark): the line before it must be blank,
    /// another definition, or there must be none.
    public static func canStartDefinition(previousLine: String?) -> Bool {
        guard let previousLine else { return true }
        if previousLine.allSatisfy({ $0.isWhitespace || $0 == "\u{FEFF}" }) { return true }
        return parse(previousLine) != nil
    }

    /// Every definition in the document (outside fenced code and front matter), keyed by the
    /// normalized label. The FIRST definition of a label wins (CommonMark).
    public static func collect(lines: [String]) -> [String: String] {
        var result: [String: String] = [:]
        var fence: (character: Character, length: Int)?
        var index = 0
        if let closing = MarkdownFrontMatter.closingLineIndex(in: lines) { index = closing + 1 }
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let open = fence {
                if MermaidFence.isClosingFence(trimmed, matching: open) { fence = nil }
                index += 1
                continue
            }
            if let marker = MermaidFence.openingMarker(trimmed) {
                fence = marker
                index += 1
                continue
            }
            if let definition = parse(line),
               canStartDefinition(previousLine: index > 0 ? lines[index - 1] : nil) {
                let key = normalizedLabel(definition.label)
                if result[key] == nil { result[key] = definition.destination }
            }
            index += 1
        }
        return result
    }
}

/// An own-line reference-style picture: `![alt][label]`, `![alt][]` (collapsed: the alt is the
/// label) or `![alt]` (shortcut). Resolution needs the document's definitions. Public for the Quick
/// Look appex.
public enum MarkdownReferenceImageLine {
    private static let pattern = try! NSRegularExpression(
        pattern: #"^!\[([^\]\n]*)\](?:\[([^\]\n]*)\])?$"#
    )

    /// `(alt, normalized label)` when the trimmed line is entirely one reference-style image.
    public static func parse(_ line: String) -> (alt: String, label: String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("![") else { return nil }
        let ns = trimmed as NSString
        guard let match = pattern.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let alt = ns.substring(with: match.range(at: 1))
        let labelRange = match.range(at: 2)
        let rawLabel = (labelRange.location == NSNotFound || labelRange.length == 0) ? alt : ns.substring(with: labelRange)
        let label = MarkdownReferenceDefinition.normalizedLabel(rawLabel)
        guard !label.isEmpty else { return nil }
        return (alt, label)
    }
}
