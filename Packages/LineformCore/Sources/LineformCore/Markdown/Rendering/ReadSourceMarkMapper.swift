import Foundation

/// Source ranges → rendered ranges, through the `.sourceSpan` the renderer puts on every run
/// (the cross-mode restore seam). Exact for plain prose, where a run's rendered text is its source
/// text; inside a run whose inline markup was stripped (bold, links) or whose block was redrawn
/// (a table, a code block), the marked source text is looked for in the run near where it sits,
/// and failing that the offsets are scaled into the run: approximate, as the scroll restore is.
public enum ReadSourceMarkMapper {
    private struct Run {
        var source: NSRange
        var rendered: NSRange
    }

    public static func renderedRanges(for marks: TextMarks, source: NSString, rendered: NSAttributedString) -> TextMarks {
        guard !marks.isEmpty, rendered.length > 0 else { return TextMarks() }
        let runs = spanRuns(in: rendered)
        guard !runs.isEmpty else { return TextMarks() }
        let renderedString = rendered.string as NSString
        var result: [NSRange] = []
        for mark in marks.clamped(toLength: source.length).ranges {
            // The first run that could reach the mark (runs are in source order).
            var low = 0, high = runs.count
            while low < high {
                let mid = (low + high) / 2
                if NSMaxRange(runs[mid].source) <= mark.location { low = mid + 1 } else { high = mid }
            }
            var index = low
            while index < runs.count, runs[index].source.location < NSMaxRange(mark) {
                let run = runs[index]
                index += 1
                let piece = NSIntersectionRange(mark, run.source)
                guard piece.length > 0, run.rendered.length > 0 else { continue }
                if let mapped = map(piece, in: run, source: source, rendered: renderedString) { result.append(mapped) }
            }
        }
        return TextMarks(result)
    }

    /// The runs carrying a span, consecutive runs of one span merged, sorted by source.
    private static func spanRuns(in rendered: NSAttributedString) -> [Run] {
        var runs: [Run] = []
        rendered.enumerateAttribute(.sourceSpan,
                                    in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            guard let span = (value as? NSValue)?.rangeValue, span.location != NSNotFound else { return }
            if let last = runs.last, last.source == span, NSMaxRange(last.rendered) == range.location {
                runs[runs.count - 1].rendered.length += range.length
            } else {
                runs.append(Run(source: span, rendered: range))
            }
        }
        runs.sort { $0.source.location < $1.source.location }
        return runs
    }

    private static func map(_ piece: NSRange, in run: Run, source: NSString, rendered: NSString) -> NSRange? {
        let offset = piece.location - run.source.location
        // Plain prose: the rendered run is its source text, offset for offset.
        let exact = NSRange(location: run.rendered.location + offset, length: piece.length)
        if NSMaxRange(exact) <= NSMaxRange(run.rendered),
           rendered.substring(with: exact) == source.substring(with: piece) {
            return exact
        }
        // Look for the marked text in the run, nearest where it should sit.
        let needle = source.substring(with: piece)
        let slack = abs(run.source.length - run.rendered.length) + needle.utf16.count
        let estimate = run.rendered.location + min(offset, run.rendered.length)
        let nearStart = max(run.rendered.location, estimate - slack)
        let near = NSRange(location: nearStart, length: NSMaxRange(run.rendered) - nearStart)
        var found = rendered.range(of: needle, options: [], range: near)
        if found.location == NSNotFound { found = rendered.range(of: needle, options: [], range: run.rendered) }
        if found.location != NSNotFound { return found }
        // Scaled into the run.
        let scale = Double(run.rendered.length) / Double(max(1, run.source.length))
        let start = run.rendered.location + min(run.rendered.length, Int((Double(offset) * scale).rounded(.down)))
        let end = run.rendered.location
            + min(run.rendered.length, Int((Double(offset + piece.length) * scale).rounded(.up)))
        return end > start ? NSRange(location: start, length: end - start) : nil
    }
}
