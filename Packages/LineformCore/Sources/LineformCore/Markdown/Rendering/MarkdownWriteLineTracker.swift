import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The instant half of Write's line layout (`MarkdownWriteLayout`), shared by the Mac and iPhone
/// editors so they cannot drift. Right after each edit, every line the edit touched gets its
/// heading size (or loses it) NOW, so `## ` grows as it is typed and a join or split never shows
/// the old size until the typing pause. Each line is read within a few thousand characters of the
/// edit (a 6 MB picture line is never scanned) and against the remembered code blocks, so a
/// keystroke never searches the whole note.
///
/// A "whole check" compares the code blocks before and after an edit and re-checks only where they
/// differ. It runs when an edit touches a fence or `---` line (before or after), for a long paste,
/// undo, redo, History, the first edit after opening, and any edit the editor's replace hook did
/// not announce with its exact range (a drop, an AI accept): what left the text is then unknown.
///
/// The editor calls, in order: `noteReplacing` from its replace hook (before the edit),
/// `storageDidProcessEditing` from `NSTextStorage.didProcessEditingNotification`, and `fix` once
/// the edit is done (not while an input method is composing). `reset` after replacing the text.
public final class MarkdownWriteLineTracker {
    /// An edit longer than this (a paste, a restore) is checked over the whole note.
    public static let localLimit = 2_000
    /// How far the per-edit check reads to find a line's start or end (`MarkdownWriteLayout.line`).
    public static let lineLimit = 4_096

    /// The characters edited since the last `fix`, nil when there is nothing to do.
    public private(set) var pendingEdit: NSRange?
    private var needsWholeCheck = false
    /// Code blocks and front matter, moved along with each edit; nil means not known.
    private var protectedRanges: [NSRange]?
    private var protectedRangesEndOpen = false
    /// The edit the replace hook saw coming: where, how long before, how long after, and the
    /// lines around it the hook checked (`linesStart..<linesEnd`, before the edit). Only a
    /// storage edit holding it, inside those lines, with the same change in length, counts as
    /// seen.
    private var announcedEdit: (location: Int, oldLength: Int, newLength: Int, linesStart: Int, linesEnd: Int)?

    public init() {}

    /// After the editor replaced its whole text: nothing pending, code blocks unknown.
    public func reset() {
        pendingEdit = nil
        needsWholeCheck = false
        protectedRanges = nil
        protectedRangesEndOpen = false
        announcedEdit = nil
    }

    /// The writer is about to replace `range` of `text` (typing, Return, Delete, paste, a rule
    /// edit): text leaving that held a fence or `---` can change lines anywhere below, and a long
    /// replacement is checked whole.
    public func noteReplacing(_ range: NSRange, replacementLength: Int, in text: NSString) {
        announcedEdit = nil
        guard NSMaxRange(range) <= text.length else { return }
        if range.length > Self.localLimit || replacementLength > Self.localLimit
            || (range.length > 0 && MarkdownWriteLayout.mayChangeBlocks(text.substring(with: range) as NSString)) {
            needsWholeCheck = true
            return
        }
        // A line the edit touches that IS a fence or `---` line now: changing it (one backtick
        // deleted, a character typed before it, a join) can open or close a block. Only each
        // touched line's first characters matter, so a long line (a picture's data) is never
        // read: its start is looked for at most a few thousand characters back.
        var starts: [Int] = []
        let back = max(0, range.location - Self.lineLimit)
        if range.location == 0 {
            starts.append(0)
        } else {
            let newline = text.range(of: "\n", options: [.literal, .backwards],
                                     range: NSRange(location: back, length: range.location - back))
            if newline.location != NSNotFound {
                starts.append(newline.location + 1)
            } else if back == 0 {
                starts.append(0)
            } // else: the line starts too far back for this edit to reach its first characters.
        }
        var from = range.location
        while from < NSMaxRange(range) {
            let newline = text.range(of: "\n", options: .literal, range: NSRange(location: from, length: NSMaxRange(range) - from))
            guard newline.location != NSNotFound else { break }
            starts.append(newline.location + 1)
            from = newline.location + 1
        }
        for start in starts where start < text.length {
            let prefix = NSRange(location: start, length: min(64, text.length - start))
            if Self.changesBlocks(text, line: prefix) {
                needsWholeCheck = true
                return
            }
        }
        // The lines checked above, newline included: a storage edit may widen to them (the Mac
        // restyles a line that becomes a heading in the same transaction) and no further, so an
        // announced edit that never happened can't vouch for a different one elsewhere.
        let linesStart = starts.first ?? range.location
        let ahead = NSRange(location: NSMaxRange(range), length: min(Self.lineLimit, text.length - NSMaxRange(range)))
        let next = text.range(of: "\n", options: .literal, range: ahead)
        let linesEnd = next.location != NSNotFound ? next.location + 1
            : (NSMaxRange(ahead) == text.length ? text.length : NSMaxRange(range))
        announcedEdit = (range.location, range.length, replacementLength, linesStart, linesEnd)
    }

    /// The storage finished an edit of characters. `untracked`: undo, redo or History's own edit,
    /// whose departing text was never announced.
    public func storageDidProcessEditing(editedRange edited: NSRange, changeInLength delta: Int,
                                         textLength: Int, untracked: Bool) {
        guard edited.location != NSNotFound else { return }
        if let known = protectedRanges {
            protectedRanges = MarkdownWriteLayout.shifted(
                known, editedRange: edited, changeInLength: delta,
                endsOpen: protectedRangesEndOpen, textLength: textLength)
        }
        if let pending = pendingEdit {
            // An earlier edit not yet checked: cover both (its end moved with this edit's length).
            let movedEnd = NSMaxRange(pending) >= edited.location ? NSMaxRange(pending) + delta : NSMaxRange(pending)
            let start = min(pending.location, edited.location)
            pendingEdit = NSRange(location: start, length: max(movedEnd, NSMaxRange(edited)) - start)
        } else {
            pendingEdit = edited
        }
        let announcement = announcedEdit
        announcedEdit = nil
        // Seen when the storage's edit holds the announced one with the same change in length and
        // stays inside the lines the hook checked: an editor may restyle the rest of the line in
        // the same transaction (the Mac does when a line becomes a heading), which only widens
        // the edited range within that line.
        let announced = announcement.map {
            edited.location <= $0.location && NSMaxRange(edited) >= $0.location + $0.newLength
                && $0.newLength - $0.oldLength == delta
                && edited.location >= $0.linesStart && NSMaxRange(edited) <= $0.linesEnd + delta
        } ?? false
        if !announced || untracked || edited.length > Self.localLimit || -delta > Self.localLimit {
            needsWholeCheck = true
        }
    }

    /// Gives every line the pending edits touched (or, on a whole check, every line whose code
    /// block changed) its Write size, inside one begin/endEditing. Returns the caret's line when
    /// it changed size (`.some(nil)`: it became body text), so the editor can set its typing
    /// attributes AFTER this returns: doing so mid-edit can make the view lay out.
    @discardableResult
    public func fix(_ storage: NSMutableAttributedString, profile: ReadingProfile,
                    caret: Int) -> MarkdownWriteLayout.Line?? {
        guard let edit = pendingEdit else { return nil }
        pendingEdit = nil
        let text = storage.string as NSString
        guard text.length > 0 else { return nil }
        var whole = needsWholeCheck
        needsWholeCheck = false
        // Where code blocks were before this edit (moved along with it); nil: not known.
        let before = protectedRanges
        var lines: [(range: NSRange, line: MarkdownWriteLayout.Line?)] = []
        var location = min(edit.location, text.length)
        let end = min(NSMaxRange(edit), text.length)
        if !whole {
            let protected = protectedLineRanges(in: text)
            while lines.count <= 64 {
                guard let found = MarkdownWriteLayout.line(in: text, at: location, protected: protected) else { break }
                if found.range.length > 0, Self.changesBlocks(text, line: found.range) { whole = true; break }
                lines.append(found)
                location = NSMaxRange(found.range)
                guard location <= end, location < text.length, found.range.length > 0 else { break }
            }
            if lines.count > 64 { whole = true }
        }
        if whole {
            // Code blocks before this edit (moved along with it) and after: only where they
            // disagree can a heading have turned into code or back. Unknown before: everywhere.
            protectedRanges = nil
            let protected = protectedLineRanges(in: text)
            let spans = before.map { MarkdownWriteLayout.changedSpans($0, protected) }
                ?? [NSRange(location: 0, length: text.length)]
            lines = spans.flatMap { span in
                MarkdownWriteLayout.headingShapedLines(in: text, scope: span).map {
                    ($0.range, MarkdownWriteLayout.isProtected($0.range.location, in: protected) ? nil : $0.line)
                }
            }
            // And every line of the edit itself (a paste brings its own headings). A line longer
            // than the per-line limit is a paragraph, never a heading to find here: skip it.
            var location = min(edit.location, text.length)
            while location < text.length, location <= end {
                if let found = MarkdownWriteLayout.line(in: text, at: location, protected: protected) {
                    guard found.range.length > 0 else { break }
                    lines.append(found)
                    location = NSMaxRange(found.range)
                } else {
                    let newline = text.range(of: "\n", options: .literal, range: NSRange(location: location, length: text.length - location))
                    guard newline.location != NSNotFound else { break }
                    location = newline.location + 1
                }
            }
        }
        var changed = false
        var caretLine: MarkdownWriteLayout.Line??
        for (range, line) in lines where range.length > 0 {
            let wanted = line.map { MarkdownWriteLayout.rawValue(of: $0) }
            // The whole line must show one kind: a join leaves a heading's end body-sized.
            var shown = NSRange()
            let current = storage.attribute(.writeLine, at: range.location, longestEffectiveRange: &shown, in: range) as? Int
            if current == wanted, NSEqualRanges(shown, range) { continue }
            if !changed { storage.beginEditing(); changed = true }
            storage.removeAttribute(.writeLine, range: range)
            storage.addAttributes(MarkdownWriteLayout.attributes(for: nil, profile: profile), range: range)
            if let line {
                storage.addAttributes(MarkdownWriteLayout.attributes(for: line, profile: profile), range: range)
            }
            if NSLocationInRange(caret, range) || caret == NSMaxRange(range) { caretLine = .some(line) }
        }
        guard changed else { return nil }
        storage.endEditing()
        return caretLine
    }

    /// The typing attributes for a caret whose line `fix` changed.
    public static func typingAttributes(for line: MarkdownWriteLayout.Line?, profile: ReadingProfile) -> [NSAttributedString.Key: Any] {
        MarkdownTextStyle.baseAttributes(for: profile)
            .merging(line.map { MarkdownWriteLayout.attributes(for: $0, profile: profile) } ?? [:]) { $1 }
    }

    /// The code blocks and front matter of `text` as it is now, for the styling passes
    /// (`MarkdownTokenStyler`'s `protected:`), so a typing pause doesn't search the whole note.
    /// The remembered ones once every edit has been checked; with an edit still pending they may
    /// be out of date, so they are found afresh and NOT remembered (the next `fix` must compare
    /// against the ones from before its edit).
    public func protectedRanges(in text: NSString) -> [NSRange] {
        guard pendingEdit == nil, !needsWholeCheck else { return MarkdownWriteLayout.protectedRanges(in: text) }
        return protectedLineRanges(in: text)
    }

    /// The remembered code blocks and front matter, found again when unknown.
    private func protectedLineRanges(in text: NSString) -> [NSRange] {
        if let known = protectedRanges { return known }
        let found = MarkdownWriteLayout.protectedRangesAndOpenEnd(in: text)
        protectedRanges = found.ranges
        protectedRangesEndOpen = found.endsOpen
        return found.ranges
    }

    /// Whether any line `range` touches in `text` starts like a fence or a `---` line
    /// (`changesBlocks`): for callers that compare two texts (the AI review overlays), each side
    /// tested in its own string. Only each line's first characters are read, so a table's
    /// `|---|` row or a dash in prose doesn't count.
    public static func touchedLinesChangeBlocks(_ text: NSString, in range: NSRange) -> Bool {
        var lines = text.lineRange(for: range)
        // A range ending in a line break (a join) also touches the line after it.
        if range.length > 0, NSMaxRange(range) == NSMaxRange(lines), NSMaxRange(lines) < text.length {
            lines = NSUnionRange(lines, text.lineRange(for: NSRange(location: NSMaxRange(lines), length: 0)))
        }
        var start = lines.location
        while start < NSMaxRange(lines) {
            if changesBlocks(text, line: NSRange(location: start, length: min(64, NSMaxRange(lines) - start))) { return true }
            let next = text.range(of: "\n", options: .literal, range: NSRange(location: start, length: NSMaxRange(lines) - start))
            guard next.location != NSNotFound else { break }
            start = next.location + 1
        }
        return false
    }

    /// A line that is (or now looks like) a fence or a `---` delimiter: lines below may have
    /// moved into or out of a code block or the front matter.
    static func changesBlocks(_ text: NSString, line: NSRange) -> Bool {
        var cursor = line.location
        let end = NSMaxRange(line)
        while cursor < end, [0x20, 0x09, 0xFEFF].contains(text.character(at: cursor)) { cursor += 1 }
        guard cursor + 3 <= end else { return false }
        let first = text.character(at: cursor)
        guard first == 0x60 || first == 0x7E || first == 0x2D else { return false }
        return text.character(at: cursor + 1) == first && text.character(at: cursor + 2) == first
    }
}

/// Styled Write's half-height empty lines, set as each line is laid out, never a text attribute:
/// a paragraph style per empty line split 1 MB of Japanese into thousands of pieces and made the
/// system's font fallback 100× slower (Read → Write 13 ms → 1.3 s, measured 2026-12-26). An
/// editor whose layout manager already has a delegate calls `shrink` first from its own
/// `shouldSetLineFragmentRect`; an AI review overlay, which must lay out line for line like the
/// editor, uses this delegate.
public final class WriteEmptyLineLayout: NSObject, NSLayoutManagerDelegate, @unchecked Sendable {
    public var height: CGFloat?

    public override init() {}

    public func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<CGRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<CGRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        guard let height else { return false }
        return Self.shrink(layoutManager, glyphRange: glyphRange, to: height,
                           rect: lineFragmentRect, used: lineFragmentUsedRect, baseline: baselineOffset)
    }

    /// An empty line (only `\n` or `\r\n`, starting a line) is drawn `height` tall, its caret
    /// included. Blank lines inside a code block shrink too: telling them apart would need the
    /// code blocks on every line laid out.
    public static func shrink(_ layoutManager: NSLayoutManager, glyphRange: NSRange, to height: CGFloat,
                              rect: UnsafeMutablePointer<CGRect>, used: UnsafeMutablePointer<CGRect>,
                              baseline: UnsafeMutablePointer<CGFloat>) -> Bool {
        guard glyphRange.length > 0, glyphRange.length <= 2, let storage = layoutManager.textStorage,
              rect.pointee.height > height else { return false }
        let first = layoutManager.characterIndexForGlyph(at: glyphRange.location)
        let text = storage.string as NSString
        let last = layoutManager.characterIndexForGlyph(at: NSMaxRange(glyphRange) - 1)
        guard last < text.length, text.character(at: last) == 0x0A,
              first == last || (first == last - 1 && text.character(at: first) == 0x0D),
              first == 0 || text.character(at: first - 1) == 0x0A else { return false }
        let scale = height / rect.pointee.height
        rect.pointee.size.height = height
        used.pointee.size.height = min(used.pointee.height, height)
        baseline.pointee *= scale
        return true
    }
}
