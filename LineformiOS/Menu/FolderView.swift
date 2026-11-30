import LineformCore
import SwiftUI

/// One folder's page: its subfolders as rows, its documents as cards (newest first), and New
/// Document as the full-width blue pill. A subfolder is its own page, never a nested tree.
struct FolderView: View {
    var store: FilesStore
    var document: OpenDocument
    var route: FilesFolderRoute
    var actions: FilesItemActions
    var onOpenFolder: (FilesFolderRoute) -> Void
    var onDismiss: () -> Void

    @Environment(\.wordMenuSession) private var session

    var body: some View {
        WordMenuPageScaffold(title: route.title) {
            // An empty folder shows no empty-state text (as the roots): just New Document.
            let items = store.children(of: route.url) ?? []
            FilesFolderRows(items: items, store: store, actions: actions, onOpenFolder: onOpenFolder)
            let documents = FilesSection.recentDocuments(in: items)
            if !documents.isEmpty {
                WordMenuCardGrid(items: documents) { item in
                    DocumentCard(item: item, document: document, store: store, actions: actions) {
                        session?.noteOpenedDocument()
                        let document = document
                        WordMenuOpenHold.open({ await document.openReportingFailure(item.url) }, then: { onDismiss() })
                    }
                }
                .padding(.top, 4)
            }
            // A document (or a scan, where the camera can scan) made here saves in this folder.
            NewDocumentChoices(folder: route.url, accessibilityLabel: FilesSection.newDocumentTitle, onDocument: {
                let document = document
                WordMenuOpenHold.open({ await document.newDocument(in: route.url) }, then: { onDismiss() })
            }) {
                WordMenuPrimaryButtonLabel(title: FilesSection.newDocumentTitle, systemImage: "plus")
            }
            .padding(.top, 4)
        }
    }
}

/// A document card: the name, where it is and when it changed, and the start of its text, clipped
/// to the card's fixed height. White with a soft shadow on light; a lighter grey with no shadow on
/// dark. The open document gets no ring. Its ⋯ offers Rename… and Move to Trash. A file changed
/// since it was last opened here has the amber dot before its name (`FilesStore.unreadState`),
/// and "Edited by Sam" on its meta line when the sync service names who; the open one never.
struct DocumentCard: View {
    var item: OutlineFileTreeItem
    var document: OpenDocument
    var store: FilesStore
    var actions: FilesItemActions
    var open: () -> Void

    @State private var preview: String?
    @Environment(\.wordMenuPalette) private var palette

    private var isOpenDocument: Bool {
        guard let url = document.url else { return false }
        return url.resolvingSymlinksInPath().path == item.url.resolvingSymlinksInPath().path
    }

    static func title(for item: OutlineFileTreeItem) -> String {
        (item.name as NSString).deletingPathExtension
    }

    /// The folder it is in (the root's name at the top of iCloud or On My iPhone), then when it
    /// changed ("2 min. ago").
    /// The dot state shown: none for the open document.
    private var unread: UnreadState? {
        isOpenDocument ? nil : store.unreadState(for: item.url)
    }

    @MainActor
    static func detail(for item: OutlineFileTreeItem, store: FilesStore? = nil, now: Date = Date()) -> String {
        let parent = item.url.deletingLastPathComponent()
        var folder = parent.lastPathComponent
        if let store, let id = store.rootID(containing: item.url), let root = store.root(id),
           let rootFolder = root.folderURL, FilesStore.key(rootFolder) == FilesStore.key(parent) {
            folder = FilesSection.heading(for: root).title
        }
        guard let date = item.modifiedAt else { return folder }
        let when = date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
        return String(localized: "\(folder) · \(when)")
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: WordMenuMetrics.rowRadius, style: .continuous)
        ZStack(alignment: .topTrailing) {
            // The document opens at once: the menu closes straight to the page, with no motion.
            Button(action: open) {
                VStack(alignment: .leading, spacing: 2) {
                    DocumentCardTitle(title: Self.title(for: item), showsDot: unread?.isUnread == true)
                        .padding(.trailing, 28)
                    Text(verbatim: DocumentCardTitle.meta(Self.detail(for: item, store: store), unread: unread))
                        .font(.caption)
                        .foregroundStyle(palette.color(palette.secondary))
                        .lineLimit(1)
                    if let preview, !preview.isEmpty {
                        Text(verbatim: preview)
                            .font(.caption)
                            .foregroundStyle(palette.color(palette.secondary))
                            .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
                .background(shape.fill(palette.color(palette.card)))
                .shadow(color: .black.opacity(palette.cardHasShadow ? 0.07 : 0), radius: 7, x: 0, y: 3)
                .contentShape(shape)
            }
            .buttonStyle(WordMenuPressStyle())
            .accessibilityLabel(Text(verbatim: Self.title(for: item)))
            .accessibilityValue(Text(verbatim: ([DocumentCardTitle.spokenUnread(unread)]
                + [Self.detail(for: item, store: store), FilesRow.accessibilityValue(for: item)])
                .compactMap { $0 }.joined(separator: ", ")))
            .filesSwipeAccessibilityActions(FilesSwipeAction.actions(for: item, store: store))
            let menuActions = FilesRowAction.menuActions(for: item)
            if !menuActions.isEmpty {
                Menu {
                    ForEach(menuActions, id: \.self) { action in
                        Button(role: action == .delete ? .destructive : nil) {
                            actions.perform(action, on: item)
                        } label: {
                            Label(action.title, systemImage: action.systemImage)
                        }
                        .menuIconMatchesText(isDestructive: action == .delete)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.color(palette.icon))
                        .frame(width: WordMenuMetrics.minimumTarget, height: WordMenuMetrics.minimumTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "More actions for \(Self.title(for: item))"))
            }
        }
        .filesSwipeActions(FilesSwipeAction.actions(for: item, store: store))
        .task(id: PreviewKey(url: item.url, modified: item.modifiedAt, isOpen: isOpenDocument)) {
            if isOpenDocument {
                preview = DocumentCardPreview.excerpt(from: document.text)
            } else if !item.isICloudPlaceholder {
                preview = await DocumentCardPreview.load(item.url)
            }
        }
    }

    private struct PreviewKey: Hashable {
        var url: URL
        var modified: Date?
        var isOpen: Bool
    }
}

/// A document card's name, after the amber dot when the file changed since it was last opened
/// here (the mockup's 8 pt dot, growing with the name under Dynamic Type). The dot is drawn only;
/// VoiceOver hears it in the card's value (`spokenUnread`).
struct DocumentCardTitle: View {
    var title: String
    var showsDot: Bool

    @Environment(\.wordMenuPalette) private var palette
    @ScaledMetric(relativeTo: .subheadline) private var dotSize: CGFloat = 8

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if showsDot {
                Circle()
                    .fill(palette.color(ChangeMarkPalette.dot(for: Theme.theme(for: palette.tintID), on: palette.card)))
                    .frame(width: dotSize, height: dotSize)
                    // Centred on the first line's lower-case letters.
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + dotSize * 0.45 }
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.color(palette.ink))
                .lineLimit(2)
        }
    }

    /// The meta line: "folder · when", then "Edited by Sam" when the sync service names who.
    static func meta(_ detail: String, unread: UnreadState?) -> String {
        guard let name = unread?.editorName, !name.isEmpty else { return detail }
        return "\(detail) · \(editedBy(name))"
    }

    static func editedBy(_ name: String) -> String {
        String(localized: "Edited by \(name)")
    }

    /// What VoiceOver adds for the dot: "Changed since you last opened it" (and "Edited by Sam").
    static func spokenUnread(_ unread: UnreadState?) -> String? {
        guard unread?.isUnread == true else { return nil }
        let changed = String(localized: "Changed since you last opened it")
        guard let name = unread?.editorName, !name.isEmpty else { return changed }
        return "\(changed), \(editedBy(name))"
    }
}

/// The start of a document, for its card: read off the main thread, the first 2 KB only, the
/// title line and the Markdown marks dropped.
enum DocumentCardPreview {
    static let byteLimit = 2_048
    static let characterLimit = 220

    static func load(_ url: URL) async -> String? {
        await Task.detached(priority: .utility) {
            guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: byteLimit) else { return nil }
            // A cut in the middle of a character loses only that character.
            let text = String(decoding: data, as: UTF8.self)
            return excerpt(from: text)
        }.value
    }

    /// The text after the first heading, its lines joined, without leading Markdown marks. A
    /// front matter block (`MarkdownFrontMatter`, the one rule: BOM and CRLF included) is skipped
    /// whole, so the card never shows the YAML.
    static func excerpt(from text: String) -> String {
        var head = String(text.prefix(byteLimit))
        if let frontMatter = MarkdownFrontMatter.range(in: head) {
            head = (head as NSString).substring(from: NSMaxRange(frontMatter))
        }
        var lines = head.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: markdownLineTrimCharacters)
        }
        if let first = lines.first, first.hasPrefix("#") { lines.removeFirst() }
        let cleaned = lines.compactMap { line -> String? in
            var line = Substring(line)
            while let first = line.first, "#>-*+".contains(first) { line = line.dropFirst() }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("```") || trimmed.hasPrefix("---") || trimmed.hasPrefix("|") { return nil }
            return trimmed
        }
        // A preview reads as prose: inline marks (**bold**, _italic_, `code`, ~~strike~~) go.
        var joined = cleaned.joined(separator: " ")
        for mark in ["**", "__", "~~", "`"] { joined = joined.replacingOccurrences(of: mark, with: "") }
        return String(joined.prefix(characterLimit))
    }
}
