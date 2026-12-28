import AppIntents
import SwiftUI
import WidgetKit

// Lineform's widgets: the Recent documents home-screen widget and Control Center's "New Lineform
// Note". The widget only reads the list the app writes (`WidgetRecents`); it never reads
// documents. Look approved 2026-12-27 (`docs/mockups/2026-12-27-widgets/`, large option A): the
// app icon's L mark and "Recent" on top; small two notes, medium three rows across, large six rows
// with each note's folder; neutral hairlines, never green; the system content margins.

@main
struct LineformWidgets: WidgetBundle {
    var body: some Widget {
        RecentDocumentsWidget()
        NewNoteControl()
    }
}

struct RecentDocumentsEntry: TimelineEntry {
    let date: Date
    let documents: [WidgetRecentDocument]
}

struct RecentDocumentsProvider: TimelineProvider {
    func placeholder(in context: Context) -> RecentDocumentsEntry {
        RecentDocumentsEntry(date: .now, documents: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (RecentDocumentsEntry) -> Void) {
        let documents = WidgetRecents.load()
        completion(RecentDocumentsEntry(date: .now, documents: context.isPreview && documents.isEmpty ? Self.sample : documents))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RecentDocumentsEntry>) -> Void) {
        // The app reloads the widget whenever the list changes; the hourly refresh only keeps the
        // relative dates ("2 hr. ago") current.
        let entry = RecentDocumentsEntry(date: .now, documents: WidgetRecents.load())
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(60 * 60))))
    }

    /// The gallery preview: six notes, so every size shows what it will look like.
    static let sample: [WidgetRecentDocument] = {
        let cloud = String(localized: "iCloud")
        let device = String(localized: "On My iPhone")
        func note(_ title: String, _ minutes: Double, _ location: String, _ folder: String) -> WidgetRecentDocument {
            WidgetRecentDocument(title: title, path: "/sample/\(title)", location: location,
                                 modified: .now.addingTimeInterval(-minutes * 60), folder: folder)
        }
        return [
            note(String(localized: "Meeting notes"), 10, cloud, cloud),
            note(String(localized: "Draft"), 120, cloud, cloud),
            note(String(localized: "Ideas"), 1_440, device, device),
            note(String(localized: "Packing list"), 2_880, cloud, cloud),
            note(String(localized: "Reading list"), 10_080, device, device),
            note(String(localized: "Journal"), 20_160, cloud, cloud),
        ]
    }()
}

struct RecentDocumentsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetRecents.widgetKind, provider: RecentDocumentsProvider()) { entry in
            RecentDocumentsView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName(String(localized: "Recent Documents"))
        .description(String(localized: "Your newest Lineform documents. Tap one to open it."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct RecentDocumentsView: View {
    let entry: RecentDocumentsEntry
    @Environment(\.widgetFamily) private var family

    private var count: Int {
        switch family {
        case .systemSmall: 2
        case .systemMedium: 3
        default: WidgetRecents.limit
        }
    }

    var body: some View {
        let documents = Array(entry.documents.prefix(count))
        VStack(alignment: .leading, spacing: 0) {
            header
            if documents.isEmpty {
                Text(String(localized: "No recent documents"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // On the smallest phones or at large text the full count can overrun the bottom
                // margin: tighten the rows first, then show one row fewer rather than clip the last.
                ViewThatFits(in: .vertical) {
                    rows(documents, compact: false)
                    rows(documents, compact: true)
                    rows(Array(documents.dropLast()), compact: true)
                }
                // The rows get the leftover height (a full widget spreads it between them); a
                // Spacer here would take it first and leave it all under the last row.
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // The small widget can't hold separate links: a tap opens the newest document.
        .widgetURL(documents.isEmpty ? WidgetRecents.newNoteURL
                   : family == .systemSmall ? documents.first.map(WidgetRecents.openURL(for:)) : nil)
    }

    private func rows(_ documents: [WidgetRecentDocument], compact: Bool) -> some View {
        // A full widget (every size) shares its spare height among the rows, so the gaps are even
        // instead of all of it collecting under the last row. With fewer rows they stay at the top.
        let stretch = !compact && documents.count >= count
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(documents.enumerated()), id: \.element.path) { index, document in
                if index > 0 {
                    Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5)
                }
                row(document, compact: compact, stretch: stretch)
            }
        }
    }

    /// The app icon's L mark (a template vector, so it takes the text colour, the tint and the
    /// clear look), then "Recent".
    private var header: some View {
        HStack(spacing: 7) {
            Image("LineformMark")
                .resizable()
                .scaledToFit()
                .frame(width: 26)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(String(localized: "Recent"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private func row(_ document: WidgetRecentDocument, compact: Bool, stretch: Bool = false) -> some View {
        let content = rowContent(document)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, compact ? 3 : family == .systemLarge ? 6 : 7)
            .frame(maxHeight: stretch ? .infinity : nil)
            .contentShape(Rectangle())
        if family == .systemSmall {
            content
        } else {
            Link(destination: WidgetRecents.openURL(for: document)) { content }
        }
    }

    @ViewBuilder
    private func rowContent(_ document: WidgetRecentDocument) -> some View {
        let title = Text(verbatim: document.title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
        let time = document.modified.map { Text(Self.relative($0, now: entry.date)) }
        switch family {
        case .systemSmall:
            VStack(alignment: .leading, spacing: 1) {
                title
                time?.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        case .systemMedium:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                time?.font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    time?.font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
                }
                Text(verbatim: document.place)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    static func relative(_ date: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        // A file saved a moment after the timeline entry was made would otherwise read "in 0s".
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

struct NewNoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "LineformNewNoteControl") {
            ControlWidgetButton(action: NewLineformNoteControlIntent()) {
                Label(String(localized: "New Lineform Note"), systemImage: "square.and.pencil")
            }
        }
        .displayName(LocalizedStringResource("New Lineform Note"))
        .description(LocalizedStringResource("Opens a new note in Lineform."))
    }
}
