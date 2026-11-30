import Foundation

/// The words a writer accepted from an AI suggestion (change-marks spec §2, record item 10): drawn
/// in lighter ink until the writer edits them or the file closes. Display state only: never in the
/// text storage's string, never saved, never in undo.
///
/// The ranges shift with every edit (`TextMarks`). An edit that touches a marked word drops that
/// whole word from the set, and only that word: typing a letter into "colour" turns "colour" back
/// to normal ink while the rest of the accepted sentence stays light. Undoing an accept replaces
/// the accepted text, so its marks go with it. Redo does not bring them back (spec §11).
public struct AIAuthorshipMarks: Equatable, Sendable {
    public private(set) var marks: TextMarks

    public init(_ marks: TextMarks = TextMarks()) {
        self.marks = marks
    }

    public var isEmpty: Bool { marks.isEmpty }

    /// Record text just accepted from an AI suggestion (`range` in the text after the accept).
    public mutating func add(_ range: NSRange) {
        marks = marks.union(TextMarks([range]))
    }

    /// Follow an edit the writer made: `editedRange` in the text before the edit, replaced by
    /// `replacementLength` units; `newText` is the text after it.
    public mutating func applyEdit(in editedRange: NSRange, replacementLength: Int, newText: NSString) {
        guard !marks.isEmpty else { return }
        let touched = marks.ranges.contains { mark in
            editedRange.location <= NSMaxRange(mark) && NSMaxRange(editedRange) >= mark.location
        }
        marks.applyEdit(in: editedRange, replacementLength: replacementLength)
        guard touched else { return }
        let inserted = NSRange(location: editedRange.location, length: replacementLength)
        // Typing only spaces or punctuation next to a word is not editing that word.
        if replacementLength > 0, !Self.containsWordUnit(inserted, in: newText) { return }
        marks = marks.subtracting(Self.word(around: inserted, in: newText))
    }

    /// The word run containing `range` in `text`: grown over word units on a side only where the
    /// edit itself meets the word there (a deletion, or inserted text that starts or ends with a
    /// word unit), so "Intro. " typed before an AI word leaves that word alone. CJK ideographs are
    /// words of one character (`AIWordDiff`'s rule), so the run never grows across one.
    static func word(around range: NSRange, in text: NSString) -> NSRange {
        var start = min(range.location, text.length)
        var end = min(NSMaxRange(range), text.length)
        let growsBack = range.length == 0 || isWordUnit(text.character(at: start))
        let growsForward = range.length == 0 || (end > 0 && isWordUnit(text.character(at: end - 1)))
        if growsBack { while start > 0, isWordUnit(text.character(at: start - 1)) { start -= 1 } }
        if growsForward { while end < text.length, isWordUnit(text.character(at: end)) { end += 1 } }
        return NSRange(location: start, length: end - start)
    }

    private static func containsWordUnit(_ range: NSRange, in text: NSString) -> Bool {
        let end = min(NSMaxRange(range), text.length)
        var index = range.location
        while index < end {
            if isWordUnit(text.character(at: index)) || isIdeographicUnit(text.character(at: index)) { return true }
            index += 1
        }
        return false
    }

    private static func isWordUnit(_ unit: unichar) -> Bool {
        // A surrogate half belongs to a supplementary-plane letter or symbol: keep it with its word.
        if UTF16.isLeadSurrogate(unit) || UTF16.isTrailSurrogate(unit) { return true }
        if unit == 0x27 || unit == 0x2019 { return true }  // don't, don’t
        guard let scalar = Unicode.Scalar(unit), !PassageHistoryText.isIdeographic(scalar) else { return false }
        return CharacterSet.alphanumerics.contains(scalar) || CharacterSet.nonBaseCharacters.contains(scalar)
    }

    private static func isIdeographicUnit(_ unit: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return PassageHistoryText.isIdeographic(scalar)
    }
}
