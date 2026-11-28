import AppKit
import LineformCore

/// VoiceOver's Headings, Links and Lists rotors (system types, so VoiceOver names them) and the
/// "Changed text" rotor over the orange runs, on the Mac's Write editor and its Read / Split
/// preview (small-builds spec §2.2, change-marks spec §8). They go on the AppKit text views
/// themselves (`accessibilityCustomRotors()`), never as SwiftUI modifiers on the representable,
/// and the views' accessibility value stays their text.
///
/// The items are worked out only when VoiceOver searches a rotor, and kept until the view's text
/// (Write) or render (Read) changes; nothing runs while the writer types. Landing on an item
/// scrolls it into view and leaves the caret and the selection where they are.
@MainActor
final class TextNavigationRotors {
    /// What the rotors read from the view, each time VoiceOver searches.
    struct Source {
        /// The items for the view's text now (the cache decides whether to recompute).
        var items: @MainActor (NSTextView) -> MarkdownNavigationItems
        /// The orange runs shown now, in the view's coordinates.
        var changed: @MainActor (NSTextView) -> [NSRange]
        /// Where a search with no current item starts: the caret in Write; the top of the visible
        /// page in Read, whose selection is not a reading position.
        var start: @MainActor (NSTextView) -> Int = { $0.selectedRange().location }
    }

    /// The first character at the top of the visible page.
    static func visibleTop(of view: NSTextView) -> Int {
        let point = NSPoint(x: view.visibleRect.minX + view.textContainerOrigin.x, y: view.visibleRect.minY)
        let index = view.characterIndexForInsertion(at: view.convert(point, to: nil))
        return index == NSNotFound ? 0 : index
    }

    static var changedTextRotorName: String { String(localized: "Changed text") }

    private let delegates: [Delegate]
    private let rotors: [NSAccessibilityCustomRotor]
    private let changedIndex: Int

    init(view: NSTextView, source: Source) {
        let kinds: [(NSAccessibilityCustomRotor.RotorType?, @MainActor (NSTextView) -> [NSRange])] = [
            (.heading, { source.items($0).headings }),
            (.link, { source.items($0).links }),
            (.list, { source.items($0).lists }),
            (nil, { source.changed($0) }),
        ]
        var delegates: [Delegate] = []
        var rotors: [NSAccessibilityCustomRotor] = []
        for (type, ranges) in kinds {
            let delegate = Delegate(view: view, ranges: ranges, start: source.start)
            delegates.append(delegate)
            if let type {
                rotors.append(NSAccessibilityCustomRotor(rotorType: type, itemSearchDelegate: delegate))
            } else {
                rotors.append(NSAccessibilityCustomRotor(label: Self.changedTextRotorName, itemSearchDelegate: delegate))
            }
        }
        // The rotor holds its delegate weakly: these keep them alive with the view.
        self.delegates = delegates
        self.rotors = rotors
        changedIndex = rotors.count - 1
    }

    /// Headings, Links and Lists always; Changed text only while orange shows.
    func rotors(for view: NSTextView, showsChanged: Bool) -> [NSAccessibilityCustomRotor] {
        showsChanged ? rotors : Array(rotors.prefix(changedIndex))
    }

    /// The item a search lands on (test seam): `current` is the item VoiceOver is on, if any.
    func target(kind index: Int, from current: NSRange?, forward: Bool) -> NSRange? {
        delegates[index].target(from: current, forward: forward)
    }

    /// Used on the main thread only (AppKit asks there); `@unchecked` lets the search hop in.
    final class Delegate: NSObject, NSAccessibilityCustomRotorItemSearchDelegate, @unchecked Sendable {
        private weak var view: NSTextView?
        private let ranges: @MainActor (NSTextView) -> [NSRange]
        private let start: @MainActor (NSTextView) -> Int

        init(view: NSTextView, ranges: @escaping @MainActor (NSTextView) -> [NSRange],
             start: @escaping @MainActor (NSTextView) -> Int) {
            self.view = view
            self.ranges = ranges
            self.start = start
        }

        @MainActor
        func target(from current: NSRange?, forward: Bool) -> NSRange? {
            guard let view else { return nil }
            return MarkdownNavigationItems.rotorTarget(
                in: ranges(view), from: current, caret: start(view), forward: forward,
                textLength: (view.string as NSString).length
            )
        }

        /// AppKit asks on the main thread; the result is made there and handed back.
        func rotor(
            _ rotor: NSAccessibilityCustomRotor,
            resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
        ) -> NSAccessibilityCustomRotor.ItemResult? {
            nonisolated(unsafe) var result: NSAccessibilityCustomRotor.ItemResult?
            nonisolated(unsafe) let parameters = searchParameters
            MainActor.assumeIsolated {
                guard let view else { return }
                var current: NSRange?
                if let item = parameters.currentItem, item.targetElement === view,
                   item.targetRange.location != NSNotFound {
                    current = item.targetRange
                }
                guard let target = target(from: current, forward: parameters.searchDirection == .next) else { return }
                // Into view, as an outline click would; the caret and the selection stay.
                view.scrollRangeToVisible(target)
                let item = NSAccessibilityCustomRotor.ItemResult(targetElement: view)
                item.targetRange = target
                result = item
            }
            return result
        }
    }
}
