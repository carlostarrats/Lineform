import Foundation

/// A set of UTF-16 ranges in a document's text that move with edits (change-marks spec §2.2, §10):
/// the orange "changed outside Lineform" runs and the lighter AI ink share it. The ranges are
/// sorted, non-empty and never overlap; touching ranges merge. They are offsets in the document
/// text as it is (CRLF and BOM kept), never in a normalised copy.
///
/// Marks are display state only: they are never written into the text storage's string, never
/// saved, never in undo.
public struct TextMarks: Equatable, Sendable {
    public private(set) var ranges: [NSRange]

    public init(_ ranges: [NSRange] = []) {
        self.ranges = Self.normalized(ranges)
    }

    public var isEmpty: Bool { ranges.isEmpty }
    /// The number of separate marked runs.
    public var count: Int { ranges.count }

    /// These marks plus `other`'s.
    public func union(_ other: TextMarks) -> TextMarks {
        TextMarks(ranges + other.ranges)
    }

    /// The marks after the text in `editedRange` (in the CURRENT coordinates) was replaced by
    /// `replacementLength` UTF-16 units. Marks before the edit stay; marks after it shift; a mark
    /// the edit falls inside keeps only its untouched parts, so typing inside a run splits it and
    /// the typed text is never marked. An insertion at a run's edge does not extend the run.
    public func applyingEdit(in editedRange: NSRange, replacementLength: Int) -> TextMarks {
        let delta = replacementLength - editedRange.length
        let editEnd = NSMaxRange(editedRange)
        var result: [NSRange] = []
        result.reserveCapacity(ranges.count + 1)
        for range in ranges {
            let end = NSMaxRange(range)
            if end <= editedRange.location {
                result.append(range)
            } else if range.location >= editEnd {
                result.append(NSRange(location: range.location + delta, length: range.length))
            } else {
                if range.location < editedRange.location {
                    result.append(NSRange(location: range.location, length: editedRange.location - range.location))
                }
                if end > editEnd {
                    result.append(NSRange(location: editedRange.location + replacementLength, length: end - editEnd))
                }
            }
        }
        return TextMarks(result)
    }

    public mutating func applyEdit(in editedRange: NSRange, replacementLength: Int) {
        self = applyingEdit(in: editedRange, replacementLength: replacementLength)
    }

    /// The marks with `range` taken out.
    public func subtracting(_ range: NSRange) -> TextMarks {
        guard range.length > 0 else { return self }
        let end = NSMaxRange(range)
        var result: [NSRange] = []
        for mark in ranges {
            let markEnd = NSMaxRange(mark)
            if markEnd <= range.location || mark.location >= end {
                result.append(mark)
                continue
            }
            if mark.location < range.location {
                result.append(NSRange(location: mark.location, length: range.location - mark.location))
            }
            if markEnd > end {
                result.append(NSRange(location: end, length: markEnd - end))
            }
        }
        return TextMarks(result)
    }

    /// The marks with every range of `other` taken out.
    public func subtracting(_ other: TextMarks) -> TextMarks {
        other.ranges.reduce(self) { $0.subtracting($1) }
    }

    /// The marked parts inside `window` (the visible lines), clipped to it. Binary-searched, so
    /// drawing one screenful costs one screenful however many marks the document has.
    public func ranges(intersecting window: NSRange) -> [NSRange] {
        guard !ranges.isEmpty, window.length > 0 else { return [] }
        let windowEnd = NSMaxRange(window)
        // First range whose end is past the window's start.
        var low = 0, high = ranges.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(ranges[mid]) <= window.location { low = mid + 1 } else { high = mid }
        }
        var result: [NSRange] = []
        var index = low
        while index < ranges.count, ranges[index].location < windowEnd {
            let clipped = NSIntersectionRange(ranges[index], window)
            if clipped.length > 0 { result.append(clipped) }
            index += 1
        }
        return result
    }

    /// The marks that fit inside a text of `length` UTF-16 units (a defensive clamp before
    /// drawing; a mark is never drawn past the text's end).
    public func clamped(toLength length: Int) -> TextMarks {
        TextMarks(ranges.compactMap { range in
            guard range.location < length else { return nil }
            return NSRange(location: range.location, length: min(range.length, length - range.location))
        })
    }

    private static func normalized(_ input: [NSRange]) -> [NSRange] {
        let sorted = input.filter { $0.length > 0 && $0.location >= 0 && $0.location != NSNotFound }
            .sorted { $0.location < $1.location }
        var result: [NSRange] = []
        result.reserveCapacity(sorted.count)
        for range in sorted {
            if let last = result.last, range.location <= NSMaxRange(last) {
                let end = max(NSMaxRange(last), NSMaxRange(range))
                result[result.count - 1] = NSRange(location: last.location, length: end - last.location)
            } else {
                result.append(range)
            }
        }
        return result
    }
}
