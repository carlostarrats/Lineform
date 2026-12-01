import Foundation
import LineformCore
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The half of the Share extensions both platforms share (compiled into `LineformShareiOS` and
/// `LineformShareMac` by file reference): turns what the sharing app handed over into note texts,
/// then saves them with `SharedNoteWriter` OFF the main thread. The box is shown only after this
/// returns, so "Saved" is never shown before the file is on disk.
///
/// What becomes a note (spec `2026-12-01-send-to-lineform-design.md` § What it accepts):
/// - every `.md` / `.markdown` / `.txt` file: its own note, its bytes as stored (the original is
///   only read);
/// - plain text: one note (several pieces are joined by a blank line);
/// - a web link on its own: a note with the page title (when the app gives one) and the link;
///   a link beside shared text is added to that text unless the text already holds it.
enum ShareNoteSaving {
    private static let markdown = UTType("net.daringfireball.markdown") ?? .plainText

    /// Loads and saves everything in `items`. Nil when every note was saved; otherwise the first
    /// failure (notes before it are on disk).
    @MainActor
    static func save(_ items: [NSExtensionItem]) async -> SharedNoteError? {
        let texts: [String]
        do {
            texts = try await noteTexts(from: items)
        } catch let error as SharedNoteError {
            return error
        } catch {
            return .nothingToSave
        }
        guard !texts.isEmpty else { return .nothingToSave }
        return await Task.detached(priority: .userInitiated) { () -> SharedNoteError? in
            let writer = SharedNoteWriter.live()
            for text in texts {
                do {
                    let saved = try writer.save(text)
                    recordChangeMark(for: saved)
                } catch let error as SharedNoteError {
                    return error
                } catch {
                    return .writeFailed
                }
            }
            return nil
        }.value
    }

    /// A note written straight into iCloud is noted in the app group's ledger, so the app records
    /// it as Lineform's own write when it next becomes active (the extension cannot reach the
    /// app's change-mark records). A note left in `Shared Notes/` is recorded by the app's pickup.
    nonisolated private static func recordChangeMark(for saved: SharedNoteWriter.Saved) {
        guard saved.destination == .iCloud, let folder = SharedNoteLocations.sharedNotesFolder() else { return }
        SharedNoteMarkLedger(sharedNotesFolder: folder).record(saved.data, at: saved.url)
    }

    // MARK: - Loading

    @MainActor
    private static func noteTexts(from items: [NSExtensionItem]) async throws -> [String] {
        var notes: [String] = []
        var firstFailure: SharedNoteError?
        for item in items {
            var pieces: [String] = []
            var links: [URL] = []
            for provider in item.attachments ?? [] {
                let types = provider.registeredTypeIdentifiers.compactMap(UTType.init)
                // Plain text or Markdown first; rich text (TextEdit, Notes, many chat apps hand over
                // RTF) only when that is all there is, read as its plain characters.
                let textType = types.first(where: { $0.conforms(to: .plainText) || $0.conforms(to: markdown) })
                    ?? types.first(where: { richTextTypes.contains($0) })
                if let textType {
                    switch await load(provider, textType.identifier, richText: richTextTypes.contains(textType)) {
                    case .file(let data):
                        do { notes.append(try SharedNoteWriter.text(ofFileData: data)) } catch let error as SharedNoteError {
                            firstFailure = firstFailure ?? error
                        }
                    case .text(let text):
                        if let link = webLink(alone: text) { links.append(link) } else { pieces.append(text) }
                    case .link(let link):
                        links.append(link)
                    case .none:
                        firstFailure = firstFailure ?? .nothingToSave
                    }
                } else if types.contains(where: { $0.conforms(to: .url) && !$0.conforms(to: .fileURL) }) {
                    if case .link(let link) = await load(provider, UTType.url.identifier) { links.append(link) }
                }
            }
            // A text selection shared on the Mac (TextEdit, Notes, many apps) arrives as the item's
            // content text with no attachments at all (found by hand, 2026-12-01).
            if pieces.isEmpty, links.isEmpty, (item.attachments ?? []).isEmpty,
               let content = item.attributedContentText?.string,
               content.contains(where: { !$0.isWhitespace }) {
                if let link = webLink(alone: content) { links.append(link) } else { pieces.append(content) }
            }
            if pieces.isEmpty, let link = links.first {
                notes.append(SharedNoteWriter.noteText(forLink: link, title: title(of: item)))
            } else if !pieces.isEmpty {
                var text = pieces.joined(separator: "\n\n")
                for link in links where !text.contains(link.absoluteString) {
                    text += (text.hasSuffix("\n") ? "\n" : "\n\n") + link.absoluteString + "\n"
                }
                notes.append(text)
            }
        }
        if notes.isEmpty, let firstFailure { throw firstFailure }
        return notes
    }

    private enum Loaded {
        case file(Data)
        case text(String)
        case link(URL)
        case none
    }

    /// The loaded value, crossing from the provider's queue. `@unchecked`: it is read once, after
    /// the provider is done with it.
    private struct Box: @unchecked Sendable { let value: NSSecureCoding? }

    /// Rich text the extension accepts and reads as plain characters (never HTML: decoding it
    /// needs WebKit).
    private static let richTextTypes: [UTType] = [.rtf, .rtfd, .flatRTFD]

    @MainActor
    private static func load(_ provider: NSItemProvider, _ type: String, richText: Bool = false) async -> Loaded {
        let box = await withCheckedContinuation { (continuation: CheckedContinuation<Box, Never>) in
            provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
                continuation.resume(returning: Box(value: item))
            }
        }
        switch box.value {
        case let url as URL where url.isFileURL:
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return (try? Data(contentsOf: url)).map(Loaded.file) ?? .none
        case let url as URL:
            return .link(url)
        case let text as String:
            return .text(text)
        case let attributed as NSAttributedString:
            return .text(attributed.string)
        case let data as Data where richText:
            let documentType: NSAttributedString.DocumentType = type == UTType.rtf.identifier ? .rtf : .rtfd
            let attributed = try? NSAttributedString(
                data: data, options: [.documentType: documentType], documentAttributes: nil
            )
            return attributed.map { Loaded.text($0.string) } ?? .none
        case let data as Data:
            // A file's bytes or a text's: either way the codec keeps them exactly.
            return (try? SharedNoteWriter.text(ofFileData: data)).map(Loaded.text) ?? .none
        default:
            return .none
        }
    }

    /// The text when it is nothing but one http(s) link.
    private static func webLink(alone text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil
        else { return nil }
        return url
    }

    /// The page title the sharing app gave, if any.
    private static func title(of item: NSExtensionItem) -> String? {
        [item.attributedTitle?.string, item.attributedContentText?.string]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}
