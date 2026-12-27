import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Write's one-line front matter (owner, 2026-12-27, mockup
/// `docs/mockups/2026-12-27-tags-and-front-matter` screen 3): the YAML block at the top folds to one
/// gray line ("Dec 20, 2026 · Sample Writer · harbour, survey"). A tap on it, or the caret moving
/// into it, opens the full lines to edit; they fold again when the caret leaves. Shared by the Mac
/// and iPhone editors so the two cannot drift.
///
/// Display only, like the picture chip: the block's characters get null glyphs, its first line
/// keeps its height and shows the summary, every later line of it is laid out zero tall. The text
/// storage, the file, undo, copy, Find and spell check keep every character.
///
/// Cheap per edit: the block is looked for again only when an edit lands inside it (or at the very
/// top), since nothing after a block can change it. A block that never closes is not front matter
/// (`MarkdownFrontMatter.range`), so typing a new block folds nothing until its `---` closes it;
/// an edit inside a block (typing its closing line among them) opens it. Only a block that ends in
/// a line break and is short enough to be metadata folds: anything else on its closing line, or a
/// `---` rule far down a note that opens with one, stays in plain sight.
public struct WriteFrontMatterFold: Equatable, Sendable {
    /// The front matter's range (`MarkdownFrontMatter.range`: from 0 through the closing line's
    /// line ending), or nil when the note has none.
    public private(set) var block: NSRange?
    /// The gray line's text.
    public private(set) var summary = ""
    /// Open: the full lines show. A new document starts folded. A block that cannot fold is open.
    public var isOpen: Bool { openState || !canFold }
    private var openState = false
    /// The block ends in a line break and is short (`maximumFoldedLength`).
    private var canFold = false
    /// Past this many characters a block is not folded (and its summary is not read per edit).
    public static let maximumFoldedLength = 4_096

    public init() {}

    /// The range shown as one line right now: nil while open or with no front matter.
    public var folded: NSRange? { isOpen ? nil : block }

    /// The line the block shows as. `fallback` is used when no key has a value to show.
    public static func summary(of blockText: String, fallback: String, locale: Locale = MarkdownFrontMatter.appLocale) -> String {
        let lines = markdownSourceLines(in: blockText).lines
        guard let closing = MarkdownFrontMatter.closingLineIndex(in: lines) else { return fallback }
        let keys = MarkdownFrontMatter.parse(lines: lines, closingIndex: closing)
        let tags = MarkdownTags.frontMatterTags(lines: lines, closingIndex: closing)
        var parts: [String] = []
        if let header = keys.headerLine(locale: locale) { parts.append(header) }
        if !tags.isEmpty { parts.append(tags.joined(separator: ", ")) }
        if parts.isEmpty, let title = keys.title { parts.append(title) }
        return parts.isEmpty ? fallback : parts.joined(separator: " · ")
    }

    /// The localized fallback: no date, author, tags or title to show.
    public static var fallbackSummary: String {
        String(localized: "Front matter", bundle: .module)
    }

    /// Reads the block from scratch (a new document). Folds it. Returns the range to lay out again.
    public mutating func reload(text: NSString) -> NSRange? {
        let old = block
        openState = false
        refreshBlock(in: text)
        return Self.union(old, block)
    }

    /// After an edit (`editedRange` in the new text): the block is read again only when the edit
    /// could have changed it. Returns the range to lay out again (new coordinates), if any.
    public mutating func textDidChange(editedRange: NSRange, changeInLength delta: Int, text: NSString) -> NSRange? {
        guard editedRange.location != NSNotFound else { return nil }
        let oldEnd = block.map { NSMaxRange($0) } ?? 0
        let startsLikeBlock = text.length >= 3 && (text.hasPrefix("---") || text.hasPrefix("\u{FEFF}---"))
        // Edits after the block never change it; with no block, only a text that opens with
        // `---` can gain one (its closing line may be typed anywhere below). A whole new text (a
        // reload, a whole-document command) keeps the block as open or folded as it was; a new
        // document calls `reload(text:)`.
        let isWholeText = editedRange.location == 0 && editedRange.length == text.length
        guard editedRange.location <= oldEnd || editedRange.location < 5
              || (block == nil && startsLikeBlock && Self.mayCloseBlock(editedRange, delta: delta, in: text)) else {
            return nil
        }
        let old = block
        let oldSummary = summary
        let wasFolded = folded != nil
        refreshBlock(in: text)
        // An edit inside the block (the writer typing in it, typing its closing `---`, a
        // Backspace at its end) shows it open, so nothing is typed out of sight.
        // Strictly inside: the body's first character (where a note's caret starts) is not.
        if !isWholeText, let block, editedRange.location < NSMaxRange(block) { openState = true }
        if old == block, oldSummary == summary, wasFolded == (folded != nil) { return nil }
        let shiftedOld = old.map { NSRange(location: 0, length: max(0, $0.length + (NSMaxRange($0) >= editedRange.location ? delta : 0))) }
        return Self.union(shiftedOld, block).map { NSIntersectionRange($0, NSRange(location: 0, length: text.length)) }
    }

    /// Opens or folds the block (the caret entered or left it). Returns the range to lay out again.
    public mutating func setOpen(_ open: Bool) -> NSRange? {
        guard canFold, open != openState else { return nil }
        openState = open
        return block
    }

    /// Where the writer's caret goes when a tap or a key opens the folded block: the end of its
    /// last line before the closing `---` (the mockup's caret), never the hidden spot the tap hit.
    public func caretOnOpening(in text: NSString) -> Int? {
        guard let block, NSMaxRange(block) <= text.length else { return nil }
        let closing = text.range(of: "\n---", options: .backwards, range: block)
        guard closing.location != NSNotFound else { return nil }
        var caret = closing.location
        if caret > 0, text.character(at: caret - 1) == 0x0D { caret -= 1 }
        return caret
    }

    /// Whether `selection` is in the block: the caret anywhere from the block's start up to (not
    /// at) its end, which is the start of the line after it.
    public func contains(selection: NSRange) -> Bool {
        guard let block else { return false }
        return selection.location < NSMaxRange(block)
    }

    private mutating func refreshBlock(in text: NSString) {
        block = MarkdownFrontMatter.range(in: text)
        if let block, block.length > 0, block.length <= Self.maximumFoldedLength {
            let last = text.character(at: NSMaxRange(block) - 1)
            canFold = last == 0x0A || last == 0x0D
            summary = canFold ? Self.summary(of: text.substring(with: block), fallback: Self.fallbackSummary) : ""
        } else {
            canFold = false
            summary = ""
        }
        if block == nil { openState = false }
    }

    /// With no block yet, only an edit that could form a closing `---` line looks again: one that
    /// deleted text (joining lines) or typed a dash or a line break. Letters typed into a long
    /// note that opens with a lone `---` never rescan it.
    private static func mayCloseBlock(_ edited: NSRange, delta: Int, in text: NSString) -> Bool {
        if delta < 0 || edited.length > 64 { return true }
        let range = NSIntersectionRange(edited, NSRange(location: 0, length: text.length))
        let inserted = text.substring(with: range)
        return inserted.contains("-") || inserted.contains("\n") || inserted.contains("\r")
    }

    private static func union(_ a: NSRange?, _ b: NSRange?) -> NSRange? {
        switch (a, b) {
        case let (a?, b?): NSUnionRange(a, b)
        case let (a?, nil): a
        case let (nil, b?): b
        case (nil, nil): nil
        }
    }

    // MARK: - Layout (both editors' layout delegates call these)

    /// A folded line's height after the first.
    public static let collapsedHeight: CGFloat = 0.01

    /// Whether the character at `index` is hidden (the block is folded and holds it). Line endings
    /// keep their glyphs, so each of the block's lines still ends where it did.
    public func hides(characterAt index: Int, in text: NSString) -> Bool {
        guard let folded, NSLocationInRange(index, folded) else { return false }
        let unit = text.character(at: index)
        return unit != 0x0A && unit != 0x0D
    }

    /// The glyph rule: in a folded block every character but a line ending becomes a null glyph.
    /// Returns false (nothing to change) when none of `characterIndexes` is in it.
    public func nullGlyphProperties(
        _ properties: UnsafeMutablePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes: UnsafePointer<Int>,
        count: Int,
        text: NSString
    ) -> Bool {
        guard let folded, count > 0, characterIndexes[0] < NSMaxRange(folded) else { return false }
        var changed = false
        for i in 0..<count {
            let character = characterIndexes[i]
            guard character < NSMaxRange(folded) else { break }
            if hides(characterAt: character, in: text) {
                properties[i] = .null
                changed = true
            }
        }
        return changed
    }

    /// The line rule: the block's first line keeps its height (it shows the summary); every
    /// fragment after it inside the block is laid out zero tall. Returns true when it set the rect.
    public func collapse(
        _ layoutManager: NSLayoutManager, glyphRange: NSRange, bodyLineHeight: CGFloat,
        rect: UnsafeMutablePointer<CGRect>, used: UnsafeMutablePointer<CGRect>, baseline: UnsafeMutablePointer<CGFloat>
    ) -> Bool {
        guard let folded, glyphRange.length > 0 else { return false }
        let first = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        guard NSLocationInRange(first, folded) else { return false }
        if first == folded.location {
            // The summary's line: one body line, whatever the hidden `---` would have measured.
            let height = max(1, bodyLineHeight)
            let scale = rect.pointee.height > 0 ? height / rect.pointee.height : 1
            rect.pointee.size.height = height
            used.pointee.size.height = height
            used.pointee.size.width = 0
            baseline.pointee *= scale
            return true
        }
        // Not 0: TextKit lays a zero-height fragment out at its natural height again. A hundredth
        // of a point is nothing on screen, even for a block of a hundred lines.
        rect.pointee.size.height = Self.collapsedHeight
        used.pointee.size.height = Self.collapsedHeight
        used.pointee.size.width = 0
        baseline.pointee = 0
        return true
    }
}
