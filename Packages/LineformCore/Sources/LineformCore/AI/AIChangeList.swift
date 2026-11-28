import Foundation

/// The AI changes a writer can step through (owner, 2026-11-28: "no way to get back to a change"):
/// the accepted-AI runs (`AIAuthorshipMarks`), with runs split only by white space joined, so one
/// accept over two paragraphs is one change. In text order. Shared by both apps.
public enum AIChangeList {
    public static func changes(_ marks: TextMarks, in text: NSString) -> [NSRange] {
        var result: [NSRange] = []
        for range in marks.ranges where NSMaxRange(range) <= text.length && range.length > 0 {
            if let last = result.last {
                let gap = NSRange(location: NSMaxRange(last), length: range.location - NSMaxRange(last))
                if gap.length >= 0,
                   text.substring(with: gap).unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                    result[result.count - 1] = NSRange(location: last.location, length: NSMaxRange(range) - last.location)
                    continue
                }
            }
            result.append(range)
        }
        return result
    }

    /// The next (or previous) change from `current` (nil: none shown yet), wrapping round.
    public static func step(from current: Int?, by delta: Int, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, current < count else { return delta >= 0 ? 0 : count - 1 }
        return ((current + delta) % count + count) % count
    }
}
