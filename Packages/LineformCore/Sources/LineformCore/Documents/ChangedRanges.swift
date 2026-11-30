import Foundation

/// Old text + new text → the orange runs in the new text (change-marks spec §2.2, §11): what an
/// agent, another app, another device or another person changed while the file was open.
///
/// Built on the AI review's word diff (`AIWordDiff`): each correction's replacement, placed in the
/// new text, is one run. Before tokenizing, the shared prefix and suffix are trimmed at UTF-16
/// level and snapped back to line starts (a line break always ends a `Character`, so a CRLF pair,
/// an emoji or an NFD accent is never cut), so a typical agent edit tokenizes only the changed
/// lines. A middle past `AIWordDiff.maximumCells` falls back to one run: the whole changed middle.
///
/// Runs are trimmed of surrounding whitespace and U+FEFF, and a run of only those draws nothing:
/// a change of line endings (CRLF ↔ LF) or of a BOM draws no orange. Deletions have no range in the
/// new text and draw nothing. Canonically equal text (NFC vs NFD) is no change (`String ==`).
///
/// Pure and `Sendable`-safe: callers run it OFF the main thread and drop the result if the text
/// moved on before it arrived.
public enum ChangedRanges {
    /// The marks for the new text: runs `old` → `new` changed, plus `earlier` marks (ranges in
    /// `old`) carried through: unchanged text keeps them, text the change replaced takes the new
    /// mark instead.
    public static func marks(from old: String, to new: String, carrying earlier: TextMarks = TextMarks()) -> TextMarks {
        let a = old as NSString, b = new as NSString
        if old.utf16.elementsEqual(new.utf16) { return earlier.clamped(toLength: b.length) }
        // Canonically equal but different units: nothing readable changed, and earlier offsets
        // may no longer line up. Drop them rather than risk a mark on the wrong text.
        if old == new { return TextMarks() }

        let la = a.length, lb = b.length
        var prefix = 0
        let shorter = min(la, lb)
        while prefix < shorter, a.character(at: prefix) == b.character(at: prefix) { prefix += 1 }
        var suffix = 0
        let maxSuffix = shorter - prefix
        while suffix < maxSuffix, a.character(at: la - 1 - suffix) == b.character(at: lb - 1 - suffix) { suffix += 1 }
        // Snap both cuts to line starts: the prefix back to just after a "\n", the suffix so it
        // begins just after one. The prefix and suffix are identical on both sides, so the same
        // snap holds for both texts.
        while prefix > 0, a.character(at: prefix - 1) != newline { prefix -= 1 }
        func startsALine(_ text: NSString, _ length: Int) -> Bool {
            let start = length - suffix
            return start == prefix || text.character(at: start - 1) == newline
        }
        while suffix > 0, !(startsALine(a, la) && startsALine(b, lb)) { suffix -= 1 }

        let oldMiddle = a.substring(with: NSRange(location: prefix, length: la - suffix - prefix))
        let newMiddle = b.substring(with: NSRange(location: prefix, length: lb - suffix - prefix))
        let corrections = AIWordDiff.alignedCorrections(original: oldMiddle, revised: newMiddle)

        var runs: [NSRange] = []
        var oldEdits: [(range: NSRange, replacementLength: Int)] = []
        for correction in corrections {
            let oldRange = NSRange(location: prefix + correction.range.location, length: correction.range.length)
            let newRange = NSRange(location: prefix + correction.revisedRange.location, length: correction.revisedRange.length)
            oldEdits.append((oldRange, newRange.length))
            guard let trimmed = trimmedRun(newRange, in: b) else { continue }
            // Runs on one line separated only by spaces or tabs draw as one stroke.
            if let last = runs.last, isInlineGap(NSRange(location: NSMaxRange(last), length: trimmed.location - NSMaxRange(last)), in: b) {
                runs[runs.count - 1] = NSRange(location: last.location, length: NSMaxRange(trimmed) - last.location)
            } else {
                runs.append(trimmed)
            }
        }
        // Carry earlier marks through the same edits, last first so each range is still in the
        // coordinates it was measured in.
        var carried = earlier.clamped(toLength: la)
        for edit in oldEdits.reversed() {
            carried.applyEdit(in: edit.range, replacementLength: edit.replacementLength)
        }
        return carried.union(TextMarks(runs)).clamped(toLength: lb)
    }

    /// `marks` (ranges in `old`) carried through the change to `new` WITHOUT marking what changed:
    /// the lighter AI ink across a reload (spec §11). AI text the change replaced loses its mark.
    public static func carry(_ marks: TextMarks, from old: String, to new: String) -> TextMarks {
        guard !marks.isEmpty else { return marks }
        let changed = Self.marks(from: old, to: new)
        return Self.marks(from: old, to: new, carrying: marks).subtracting(changed)
    }

    private static let newline: unichar = 0x0A

    /// `range` without leading and trailing whitespace, line breaks or U+FEFF; nil when nothing
    /// else is left. A unit followed by a combining mark is never trimmed off its base.
    static func trimmedRun(_ range: NSRange, in text: NSString) -> NSRange? {
        var start = range.location, end = NSMaxRange(range)
        while start < end, isBlank(text.character(at: start)) {
            if start + 1 < text.length, isCombining(text.character(at: start + 1)) { break }
            start += 1
        }
        while end > start, isBlank(text.character(at: end - 1)) {
            if end < text.length, isCombining(text.character(at: end)) { break }
            end -= 1
        }
        guard end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    private static func isInlineGap(_ gap: NSRange, in text: NSString) -> Bool {
        guard gap.length >= 0 else { return false }
        var index = gap.location
        while index < NSMaxRange(gap) {
            let unit = text.character(at: index)
            guard unit == 0x20 || unit == 0x09 else { return false }
            index += 1
        }
        return true
    }

    private static func isBlank(_ unit: unichar) -> Bool {
        if unit == 0xFEFF { return true }
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    private static func isCombining(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.nonBaseCharacters.contains(scalar)
    }
}
