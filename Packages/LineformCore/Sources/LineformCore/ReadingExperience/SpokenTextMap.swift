import Foundation

/// The spoken text of a read-aloud, with a map back to the document: which source line (or
/// block) each spoken run came from. Built in the same single pass as the spoken text
/// (`SpeechTextExtractor.mapped`), so the words spoken never change — only where they came from
/// is recorded.
///
/// `baseOffset` is where in the document the spoken source starts: 0 for a whole-document read,
/// the selection or caret offset for a start in Write. Every `sourceRange` here is already in
/// DOCUMENT coordinates (the base added), taken from `markdownSourceLines` ranges, never
/// recomputed, so CRLF and a BOM keep every offset exact.
public struct SpokenTextMap: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        /// The run in `text` (UTF-16).
        public var spokenRange: NSRange
        /// The source line or block it was read from, in document coordinates.
        public var sourceRange: NSRange

        public init(spokenRange: NSRange, sourceRange: NSRange) {
            self.spokenRange = spokenRange
            self.sourceRange = sourceRange
        }
    }

    public var text: String
    /// Sorted by `spokenRange.location`, non-overlapping.
    public var segments: [Segment]
    public var baseOffset: Int

    public init(text: String, segments: [Segment], baseOffset: Int) {
        self.text = text
        self.segments = segments
        self.baseOffset = baseOffset
    }

    /// The segment a spoken location falls in (binary search), or nil for the line breaks
    /// between segments and anything past the end.
    public func segment(containing spokenLocation: Int) -> Segment? {
        var low = 0
        var high = segments.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = segments[mid].spokenRange
            if spokenLocation < range.location {
                high = mid - 1
            } else if spokenLocation >= NSMaxRange(range) {
                low = mid + 1
            } else {
                return segments[mid]
            }
        }
        return nil
    }

    /// The spoken substring for a range the voice reported, or nil when it is out of bounds.
    public func spokenWord(_ range: NSRange) -> String? {
        let ns = text as NSString
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= ns.length else { return nil }
        return ns.substring(with: range)
    }
}
