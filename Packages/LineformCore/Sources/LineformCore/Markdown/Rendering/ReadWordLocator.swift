import Foundation

/// Spoken word → rendered range, for the read-aloud word highlight in Read (both apps).
///
/// Built once per render: one walk of the rendered string's `.sourceSpan` runs into an index
/// sorted by source location. For each word the voice reports: the spoken map's segment (binary
/// search) gives the source line it came from; the index gives that line's rendered range; the
/// word's own text is then found inside it with a forward cursor, so repeated words resolve in
/// order. A word not found is simply not highlighted, and the cursor never moves backwards
/// within a block, so a wrong word is never highlighted on purpose.
public final class ReadWordLocator {
    private struct Run {
        var rendered: NSRange
        var source: NSRange
    }

    private let runs: [Run]
    private let renderedString: NSString
    /// Write's editor: the text IS the source, so a source line is its own range.
    private let isSource: Bool
    /// The rendered block the cursor is in, and where the next search starts.
    private var cursorBlock: NSRange?
    private var cursor = 0
    /// The last word asked for and its answer: asking again (a re-layout, a late publisher
    /// delivery) gives the same range instead of searching on past it.
    private var last: (spoken: NSRange, found: NSRange?)?

    public init(rendered: NSAttributedString) {
        var runs: [Run] = []
        rendered.enumerateAttribute(.sourceSpan, in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            guard let span = (value as? NSValue)?.rangeValue else { return }
            if let last = runs.last, NSEqualRanges(last.source, span), NSMaxRange(last.rendered) == range.location {
                runs[runs.count - 1].rendered.length += range.length
            } else {
                runs.append(Run(rendered: range, source: span))
            }
        }
        self.runs = runs
        renderedString = rendered.string as NSString
        isSource = false
    }

    /// For Write's editor, whose text is the Markdown source itself: the spoken word is found
    /// inside its own source line, by the same forward cursor.
    public init(sourceText: String) {
        runs = []
        renderedString = sourceText as NSString
        isSource = true
    }

    /// Starts over (a new reading).
    public func reset() {
        cursorBlock = nil
        cursor = 0
        last = nil
    }

    /// The rendered range of the word at `spokenRange` in `map.text`, or nil.
    public func renderedRange(forSpokenRange spokenRange: NSRange, in map: SpokenTextMap) -> NSRange? {
        if let last, NSEqualRanges(last.spoken, spokenRange) { return last.found }
        let found = locate(spokenRange, in: map)
        last = (spokenRange, found)
        return found
    }

    private func locate(_ spokenRange: NSRange, in map: SpokenTextMap) -> NSRange? {
        guard let word = map.spokenWord(spokenRange)?.trimmingCharacters(in: .whitespacesAndNewlines), !word.isEmpty,
              let segment = map.segment(containing: spokenRange.location),
              let block = renderedRange(forSource: segment.sourceRange)
        else { return nil }
        if cursorBlock.map({ !NSEqualRanges($0, block) }) ?? true {
            cursorBlock = block
            cursor = block.location
        }
        let start = max(cursor, block.location)
        guard start < NSMaxRange(block) else { return nil }
        let found = renderedString.range(of: word, options: [], range: NSRange(location: start, length: NSMaxRange(block) - start))
        guard found.location != NSNotFound else { return nil }
        cursor = NSMaxRange(found)
        return found
    }

    /// The rendered text of every run whose source span meets `source`.
    func renderedRange(forSource source: NSRange) -> NSRange? {
        if isSource {
            let whole = NSRange(location: 0, length: renderedString.length)
            let clipped = NSIntersectionRange(source, whole)
            return clipped.length > 0 ? clipped : nil
        }
        // The first run that ends past the source's start (runs are in document order).
        var low = 0
        var high = runs.count
        while low < high {
            let mid = (low + high) / 2
            if NSMaxRange(runs[mid].source) <= source.location { low = mid + 1 } else { high = mid }
        }
        var union: NSRange?
        var index = low
        while index < runs.count, runs[index].source.location < max(NSMaxRange(source), source.location + 1) {
            let run = runs[index]
            if NSIntersectionRange(run.source, source).length > 0 || NSLocationInRange(source.location, run.source) {
                union = union.map { NSUnionRange($0, run.rendered) } ?? run.rendered
            }
            index += 1
        }
        return union
    }
}
