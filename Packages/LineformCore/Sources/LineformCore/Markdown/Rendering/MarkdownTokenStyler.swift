import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Applies the editor's Markdown styling to a text storage: base attributes over the WHOLE
/// document (uniform font / paragraph style / kern / colour → stable layout everywhere), token
/// inks only within a scope. Moved from the Mac app's `MarkdownSyntaxHighlighter`
/// (`highlight`, `refreshTokens` and the token → attributes map), which now forwards here, so the
/// Mac writes the same attributes as before and the iPhone editor writes the same ones too.
public enum MarkdownTokenStyler {
    /// Full refresh: resets the whole document to base attributes and colours tokens only within
    /// `tokenScope`. `nil` colours the whole document. Takes any mutable attributed string, so
    /// a caller can style a plain one before handing it to a text view (`setDocumentText`).
    /// `writeLayout` (iPhone): heading lines at their sizes and half-height empty lines over the
    /// WHOLE document, like the base, so line heights off screen are right too. `protected`: the
    /// code blocks and front matter when the caller already knows them
    /// (`MarkdownWriteLineTracker.protectedRanges`); finding them costs ~8 ms per MB.
    public static func apply(to storage: NSMutableAttributedString, profile: ReadingProfile, tokenScope: NSRange?,
                             writeLayout: Bool = false, protected: [NSRange]? = nil) {
        let fullRange = NSRange(location: 0, length: storage.length)
        let scope = NSIntersectionRange(tokenScope ?? fullRange, fullRange)

        storage.beginEditing()
        storage.setAttributes(MarkdownTextStyle.baseAttributes(for: profile), range: fullRange)
        let sink = AttributeSink(direct: storage)
        let text = storage.string as NSString
        if writeLayout {
            addLineLayout(to: sink, text: text, profile: profile, scope: fullRange, protected: protected)
        }
        addTokenAttributes(to: sink, text: text, profile: profile, scope: scope)
        if profile.letterSpacing == 0 {
            for payload in largeEmbeddedPayloads(in: text, scope: fullRange) {
                storage.addAttributes(hiddenPayloadAttributes, range: payload)
            }
        }
        storage.endEditing()
    }

    /// Resets the whole document to base attributes, with no token inks.
    public static func applyBase(to storage: NSTextStorage, profile: ReadingProfile, writeLayout: Bool = false) {
        apply(to: storage, profile: profile, tokenScope: NSRange(location: 0, length: 0), writeLayout: writeLayout)
    }

    /// Incremental token pass: resets ONLY `scope` to base (clearing stale token colours there)
    /// and re-applies tokens within it. Does not touch the rest of the document — base is already
    /// whole-document from the last full pass, and edits preserve attributes. The per-pass cost is
    /// bounded to the scope.
    public static func applyTokens(to storage: NSTextStorage, profile: ReadingProfile, scope: NSRange,
                                   writeLayout: Bool = false, protected: [NSRange]? = nil) {
        let clamped = NSIntersectionRange(scope, NSRange(location: 0, length: storage.length))
        guard clamped.length > 0 else {
            return
        }

        let text = storage.string as NSString
        let skipped = largeEmbeddedPayloads(in: text, scope: clamped)
        // Pieces never cross a payload paragraph's edge: the stretches between those paragraphs,
        // plus each such paragraph minus its payloads.
        let paragraphs = payloadParagraphs(around: skipped, in: text, scope: clamped)
        var pieces = subtracting(paragraphs, from: clamped)
        for paragraph in paragraphs {
            pieces += subtracting(skipped.filter { NSIntersectionRange($0, paragraph).length > 0 }, from: paragraph)
        }
        let sink = AttributeSink(storage: storage, pieces: pieces.filter { $0.length > 0 }.sorted { $0.location < $1.location })
        let base = MarkdownTextStyle.baseAttributes(for: profile)
        for piece in subtracting(skipped, from: clamped) {
            sink.set(base, range: piece)
        }
        if writeLayout {
            addLineLayout(to: sink, text: text, profile: profile, scope: clamped, protected: protected)
        }
        addTokenAttributes(to: sink, text: text, profile: profile, scope: clamped, skipping: skipped)
        sink.commit()
    }

    /// Sets Write's heading lines (size and spacing, base included) over the whole of `storage`,
    /// nothing else. For a caller that has just reset the text to base attributes and runs a
    /// full pass right after: with the headings already right, that pass changes nothing the
    /// layout depends on (a Mac font-size change on 1 MB of Japanese laid the note out an extra
    /// time, 7.2 s against 4.6 s, measured 2026-12-27).
    public static func applyWriteLines(to storage: NSMutableAttributedString, profile: ReadingProfile, protected: [NSRange]? = nil) {
        let text = storage.string as NSString
        addLineLayout(to: AttributeSink(direct: storage), text: text, profile: profile,
                      scope: NSRange(location: 0, length: text.length), protected: protected)
    }

    /// Write's line layout (`MarkdownWriteLayout`) for the lines starting in `scope`.
    private static func addLineLayout(to sink: AttributeSink, text: NSString, profile: ReadingProfile, scope: NSRange,
                                      protected known: [NSRange]?) {
        let protected = known ?? MarkdownWriteLayout.protectedRanges(in: text)
        // Built once per kind, base included, and SET (not added) over the line, which runs
        // before the tokens: a 1 MB note has thousands of empty lines.
        let base = MarkdownTextStyle.baseAttributes(for: profile)
        var attributes: [Int: [NSAttributedString.Key: Any]] = [:]
        for (range, line) in MarkdownWriteLayout.lines(in: text, scope: scope, protected: protected) {
            let key = line.rawValue
            if attributes[key] == nil {
                attributes[key] = base.merging(MarkdownWriteLayout.attributes(for: line, profile: profile)) { $1 }
            }
            sink.set(attributes[key]!, range: NSIntersectionRange(range, scope))
        }
    }

    /// The paragraphs (clipped to `scope`) that hold a skipped payload, sorted and disjoint.
    static func payloadParagraphs(around skipped: [NSRange], in text: NSString, scope: NSRange) -> [NSRange] {
        var result: [NSRange] = []
        for payload in skipped {
            let paragraph = NSIntersectionRange(text.paragraphRange(for: NSRange(location: payload.location, length: 0)), scope)
            if let last = result.last, NSIntersectionRange(last, paragraph).length > 0 || NSMaxRange(last) == paragraph.location {
                result[result.count - 1] = NSUnionRange(last, paragraph)
            } else if paragraph.length > 0 {
                result.append(paragraph)
            }
        }
        return result
    }

    /// Where a pass's attribute writes go. Direct: straight to the storage, inside the caller's
    /// transaction (the full pass). Diffing (the typing / scroll pass): each piece is styled on a
    /// copy and written back only when it changed, in its own transaction. Two reasons:
    /// - any attribute write makes UIKit re-measure the text view up to its END, which re-lays a
    ///   big picture's hidden payload (about 1 s a pause for a 1 MB picture on the iPhone), and
    ///   ordinary typing almost never changes a styled run, so it now writes nothing;
    /// - NSTextStorage reports ONE edited range per transaction (the union of every write in it)
    ///   and regenerates glyphs over that whole paragraph-extended range, so a transaction must
    ///   never span a paragraph holding a big payload.
    final class AttributeSink {
        private let storage: NSMutableAttributedString
        private let diffing: Bool
        private var copies: [(range: NSRange, copy: NSMutableAttributedString)]

        init(direct storage: NSMutableAttributedString) {
            self.storage = storage
            diffing = false
            copies = []
        }

        /// `pieces`: sorted, disjoint; writes outside them are dropped (the skipped payloads).
        init(storage: NSTextStorage, pieces: [NSRange]) {
            self.storage = storage
            diffing = true
            copies = pieces.filter { $0.length > 0 }.map {
                ($0, NSMutableAttributedString(attributedString: storage.attributedSubstring(from: $0)))
            }
        }

        func set(_ attributes: [NSAttributedString.Key: Any], range: NSRange) {
            guard diffing else { storage.setAttributes(attributes, range: range); return }
            for (piece, copy) in copies {
                let overlap = NSIntersectionRange(piece, range)
                guard overlap.length > 0 else { continue }
                copy.setAttributes(attributes, range: NSRange(location: overlap.location - piece.location, length: overlap.length))
            }
        }

        func add(_ attributes: [NSAttributedString.Key: Any], range: NSRange) {
            guard diffing else { storage.addAttributes(attributes, range: range); return }
            for (piece, copy) in copies {
                let overlap = NSIntersectionRange(piece, range)
                guard overlap.length > 0 else { continue }
                copy.addAttributes(attributes, range: NSRange(location: overlap.location - piece.location, length: overlap.length))
            }
        }

        /// Writes back each piece whose styling changed. The comparison uses a twin of the copy
        /// with the storage's font substitution applied (`fixAttributes`), and both sides
        /// without the private `NSOriginalFont`, which UIKit and AppKit text views both add to
        /// substituted runs (a bare storage with a layout manager may not). The strip is needed
        /// on BOTH platforms. An unfixed copy never compared equal: Japanese
        /// falls back to three fonts (kanji, kana, `、。`), about 1,900 runs a screen, so every
        /// pause rewrote the window and the text was re-fixed and re-laid (267 ms a keystroke on
        /// the iPhone, 230 ms on the Mac, 1 MB, measured 2026-12-26). The UNFIXED copy is what
        /// gets written, so the storage does its own single substitution, as after a full pass:
        /// writing already-substituted fonts made text-style symbols (`☺︎`, `↩︎`) substitute a
        /// second time to a different font, and the window never settled.
        func commit() {
            for (piece, copy) in copies {
                let fixed = NSMutableAttributedString(attributedString: copy)
                let whole = NSRange(location: 0, length: fixed.length)
                fixed.fixAttributes(in: whole)
                fixed.removeAttribute(Self.originalFont, range: whole)
                let current = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: piece))
                current.removeAttribute(Self.originalFont, range: NSRange(location: 0, length: current.length))
                guard !current.isEqual(to: fixed), !Self.asksForTheSame(storage.attributedSubstring(from: piece), copy) else { continue }
                storage.beginEditing()
                copy.enumerateAttributes(in: NSRange(location: 0, length: copy.length)) { attributes, range, _ in
                    storage.setAttributes(attributes, range: NSRange(location: piece.location + range.location, length: range.length))
                }
                storage.endEditing()
            }
        }

        /// The stored text, with each substituted run's font put back to the one it asked for
        /// (`NSOriginalFont`), equals the unfixed copy: the requested styling is unchanged, only
        /// the fallback differs. macOS 26 fixes `☺︎` in a bold heading to Helvetica-Bold in the
        /// storage but Menlo-Bold in `fixAttributes`, so the fixed comparison alone rewrote such a
        /// piece on every typing pass (`testLaidOutPassWithLineLayoutSettles`, CI 2026-12-27).
        /// Only a second chance: where a storage records no `NSOriginalFont` this is false and
        /// the fixed comparison decides, as before.
        static func asksForTheSame(_ stored: NSAttributedString, _ copy: NSAttributedString) -> Bool {
            let requested = NSMutableAttributedString(attributedString: stored)
            let whole = NSRange(location: 0, length: requested.length)
            requested.enumerateAttribute(originalFont, in: whole) { value, range, _ in
                if let value { requested.addAttribute(.font, value: value, range: range) }
            }
            requested.removeAttribute(originalFont, range: whole)
            let wanted = NSMutableAttributedString(attributedString: copy)
            wanted.removeAttribute(originalFont, range: whole)
            return requested.isEqual(to: wanted)
        }

        /// The font a substituted run asked for, recorded by UIKit and AppKit text views alike.
        static let originalFont = NSAttributedString.Key("NSOriginalFont")
    }

    /// Base64 picture payloads longer than this are left alone by the incremental pass: Write
    /// hides them (`EmbeddedImageFoldIndex`), so their ink is never seen, and rewriting their
    /// attributes makes TextKit re-lay a multi-megabyte line after every typing pause. The full
    /// pass (`apply`) still styles them.
    static let skippedPayloadLength = 2_048

    /// Set on every large picture payload by the full pass when the page has no letter spacing
    /// (Write hides the payload). Letter spacing
    /// keeps CoreText on its cheap path for that one huge line: with none (the iPhone's tighter
    /// page, or the Code preset) a 6 MB payload took 16 s to open instead of 3, and each
    /// keystroke elsewhere 1.3 s instead of 0.01 (`EmbeddedImagesTests`, measured 2026-12-26;
    /// turning ligatures off did not help). The text is folded into a chip, so the spacing is
    /// never seen. The typing pass skips payloads, so it stays.
    static var hiddenPayloadAttributes: [NSAttributedString.Key: Any] { [.kern: 0.5] }

    /// The `data:image/…` runs in `scope` longer than `skippedPayloadLength`, in document order.
    static func largeEmbeddedPayloads(in text: NSString, scope: NSRange) -> [NSRange] {
        embeddedPayloads(in: text, scope: scope, longerThan: skippedPayloadLength)
    }

    /// The `data:image/…` runs in `scope` longer than `minimum`, in document order.
    static func embeddedPayloads(in text: NSString, scope: NSRange, longerThan minimum: Int) -> [NSRange] {
        var result: [NSRange] = []
        var searchStart = scope.location
        let end = NSMaxRange(scope)
        while searchStart < end {
            let hit = text.range(of: "data:image/", options: [.caseInsensitive, .literal], range: NSRange(location: searchStart, length: end - searchStart))
            guard hit.location != NSNotFound else { break }
            var stop = NSMaxRange(hit)
            while stop < end {
                let c = text.character(at: stop)
                // Whitespace, `)`, `>` end a destination (matches `DocumentStatistics`).
                if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x29 || c == 0x3E { break }
                stop += 1
            }
            if stop - hit.location > minimum {
                result.append(NSRange(location: hit.location, length: stop - hit.location))
            }
            searchStart = max(stop, NSMaxRange(hit))
        }
        return result
    }

    /// `range` minus the sorted, disjoint `holes`.
    static func subtracting(_ holes: [NSRange], from range: NSRange) -> [NSRange] {
        guard !holes.isEmpty else { return [range] }
        var pieces: [NSRange] = []
        var cursor = range.location
        for hole in holes {
            if hole.location > cursor { pieces.append(NSRange(location: cursor, length: hole.location - cursor)) }
            cursor = max(cursor, NSMaxRange(hole))
        }
        if cursor < NSMaxRange(range) { pieces.append(NSRange(location: cursor, length: NSMaxRange(range) - cursor)) }
        return pieces
    }

    private static func addTokenAttributes(to sink: AttributeSink, text: NSString, profile: ReadingProfile, scope: NSRange, skipping skipped: [NSRange] = []) {
        guard scope.length > 0 else { return }
        for token in MarkdownTokenScope.tokens(in: text, scope: scope) where NSMaxRange(token.range) <= text.length {
            for piece in subtracting(skipped.filter { NSIntersectionRange($0, token.range).length > 0 }, from: token.range) where piece.length > 0 {
                sink.add(attributes(for: token.kind, profile: profile), range: piece)
            }
            // The quote bar beside the line (`QuoteBarLayout`): one per `>` in the marker run.
            if token.kind == .blockquoteMarker {
                let depth = text.substring(with: token.range).filter { $0 == ">" }.count
                if depth > 0 {
                    sink.add([.quoteDepth: depth], range: token.range)
                    #if os(macOS)
                    // Room for the bars (Mac only): the whole quoted paragraph is indented, so the
                    // bar sits where a list's `-` sits and the `>` starts after it.
                    let paragraph = NSIntersectionRange(text.paragraphRange(for: NSRange(location: token.range.location, length: 0)), scope)
                    if paragraph.length > 0 {
                        sink.add([.paragraphStyle: quoteParagraphStyle(depth: depth, profile: profile)], range: paragraph)
                    }
                    #endif
                }
            }
        }
    }

    /// The base paragraph style, indented for a quote `depth` levels deep.
    static func quoteParagraphStyle(depth: Int, profile: ReadingProfile) -> NSParagraphStyle {
        let base = MarkdownTextStyle.baseAttributes(for: profile)[.paragraphStyle] as? NSParagraphStyle ?? NSParagraphStyle.default
        let style = (base.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        let indent = CGFloat(depth) * QuoteBarLayout.writeIndent
        style.firstLineHeadIndent = base.firstLineHeadIndent + indent
        style.headIndent = base.headIndent + indent
        return style
    }

    /// The attributes a token of `kind` adds over the base attributes.
    public static func attributes(for kind: MarkdownTokenKind, profile: ReadingProfile) -> [NSAttributedString.Key: Any] {
        let markerColor = MarkdownTextStyle.markdownMarkerColor(for: profile)
        let mutedColor = markerColor

        switch kind {
        case .headingMarker:
            return [.foregroundColor: markerColor]
        case .listMarker, .checkbox, .blockquoteMarker, .tableSyntax:
            return [.foregroundColor: mutedColor]
        case .codeSpan, .codeFence:
            return [
                .font: PlatformFont.monospacedSystemFont(ofSize: CGFloat(profile.fontSize), weight: .regular),
                .foregroundColor: MarkdownTextStyle.inlineCodeColor(for: profile)
            ]
        case .linkText:
            // Through the theme's contrast floor: the system link colour was the one reader ink
            // not derived from the theme, so nothing put it under the contrast gate — it reads
            // 3.70:1 on Quiet, below AA.
            return [.foregroundColor: Theme.theme(for: profile).readableInk(PlatformColor.lineformLink)]
        case .linkDestination:
            return [.foregroundColor: markerColor]
        case .imageText, .imageDestination:
            // Image links read in link blue (both alt and path) so they're easy to spot as
            // references — unlike ordinary links, the path is colored too, since image links
            // often have an empty alt (`![](path)`) and the path is the only visible content.
            return [.foregroundColor: Theme.theme(for: profile).readableInk(PlatformColor.lineformLink)]
        }
    }
}
