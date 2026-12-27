import Foundation

/// The tags across the searched notes, for the chips under the search field (most used first).
///
/// Built only while search is on screen (never at launch), off the main thread, latest wins.
/// Incremental: each file's tags are kept with its modification date and size, so a refresh reads
/// only files that changed since the last one. Files are read with the cross-file search's reader,
/// so the same rules hold: an iCloud file with no local copy is never downloaded, and anything over
/// 1 MB or not UTF-8 is skipped.
@MainActor
public final class MarkdownTagIndex: ObservableObject {
    @Published public private(set) var counts: [MarkdownTagCount] = []
    @Published public private(set) var isLoading = false

    struct Stamp: Equatable, Sendable {
        var modified: Date?
        var size: Int?
    }

    struct Cached: Sendable {
        var stamp: Stamp
        var tags: [String]
    }

    private let reader: CrossFileSearchFileReading
    private var cache: [String: Cached] = [:]
    private var generation = 0
    private var pendingTask: Task<Void, Never>?

    public init(reader: CrossFileSearchFileReading = CrossFileSearchFileReader()) {
        self.reader = reader
    }

    /// Reads the tags of `entries` (re-reading only changed files) and publishes their counts.
    /// Returns the task so tests can await it.
    @discardableResult
    public func refresh(entries: [QuickOpenEntry]) -> Task<Void, Never> {
        generation += 1
        let expected = generation
        pendingTask?.cancel()
        isLoading = true
        let reader = reader
        let snapshot = cache
        let task = Task { [weak self] in
            let (counts, cache) = await Self.scan(entries: entries, cache: snapshot, reader: reader)
            guard let self, !Task.isCancelled, self.generation == expected else { return }
            self.cache = cache
            if self.counts != counts { self.counts = counts }
            self.isLoading = false
        }
        pendingTask = task
        return task
    }

    /// Stops a refresh under way; the counts already shown stay.
    public func stop() {
        generation += 1
        pendingTask?.cancel()
        pendingTask = nil
        isLoading = false
    }


    private nonisolated static func scan(
        entries: [QuickOpenEntry],
        cache: [String: Cached],
        reader: CrossFileSearchFileReading
    ) async -> (counts: [MarkdownTagCount], cache: [String: Cached]) {
        var next: [String: Cached] = [:]
        var notesByKey: [String: (tag: String, count: Int)] = [:]
        for entry in entries {
            guard !Task.isCancelled else { return ([], cache) }
            let stamp = Self.stamp(of: entry.url)
            let tags: [String]
            if let cached = cache[entry.id], cached.stamp == stamp, stamp.modified != nil {
                tags = cached.tags
                next[entry.id] = cached
            } else if case let .text(text) = reader.searchableRead(at: entry.url) {
                tags = MarkdownTags.tags(in: text)
                next[entry.id] = Cached(stamp: stamp, tags: tags)
            } else {
                // Not downloaded yet, or unreadable: counted as no tags, never cached, since a
                // download keeps the file's date and size.
                tags = []
            }
            for tag in tags {
                let key = MarkdownTags.key(tag)
                if let existing = notesByKey[key] {
                    notesByKey[key] = (existing.tag, existing.count + 1)
                } else {
                    notesByKey[key] = (tag, 1)
                }
            }
        }
        let counts = notesByKey.values.map { MarkdownTagCount(tag: $0.tag, noteCount: $0.count) }
        return (MarkdownTagCount.ranked(counts), next)
    }

    /// A fresh stat (never a cached `URL` resource value): modification date and size.
    nonisolated static func stamp(of url: URL) -> Stamp {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return Stamp() }
        return Stamp(
            modified: attributes[.modificationDate] as? Date,
            size: (attributes[.size] as? NSNumber)?.intValue
        )
    }
}
