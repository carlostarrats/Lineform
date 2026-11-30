import Foundation

/// Add to Lineform Note's one rule, for both apps (small-builds spec §2.3, §3.3): the text goes at
/// the end of the note on a line of its own, and the file keeps its own line endings and BOM.
public enum NoteTextAppend {
    /// `text` with `addition` at the end, on a line of its own. The addition takes the text's line
    /// ending (CRLF when the text has one, else LF); a text that ended with a line break still
    /// does. Nothing to add leaves the text as it is.
    public static func appending(_ addition: String, to text: String) -> String {
        guard !addition.isEmpty else { return text }
        let ending = text.contains("\r\n") ? "\r\n" : "\n"
        var added = addition.replacingOccurrences(of: "\r\n", with: "\n")
        if ending == "\r\n" { added = added.replacingOccurrences(of: "\n", with: "\r\n") }
        guard !text.isEmpty else { return added }
        // `Character.isNewline` sees "\r\n" as one line break.
        if text.last?.isNewline == true {
            return text + added + (added.last?.isNewline == true ? "" : ending)
        }
        return text + ending + added
    }

    /// One coordinated read-and-write of the file at `url` (read first, so iCloud brings the latest
    /// version in), through `MarkdownFileCodec` both ways: a BOM and CRLF endings are kept and the
    /// file's other bytes are untouched. Returns the new text, or nil when the file could not be
    /// read as text or written. `didWrite` gets the exact bytes that landed, for the save
    /// fingerprint (Lineform's own write: no dot, no orange).
    public static func appendToFile(
        _ addition: String,
        at url: URL,
        write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) },
        didWrite: (Data) -> Void = { _ in }
    ) -> String? {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var written: (data: Data, text: String)?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: url, options: [], writingItemAt: url, options: .forMerging, error: &coordinationError
        ) { readURL, writeURL in
            guard let data = try? Data(contentsOf: readURL), let text = MarkdownFileCodec.decode(data) else { return }
            let newText = appending(addition, to: text)
            let bytes = MarkdownFileCodec.encode(newText)
            do {
                try write(bytes, writeURL)
                written = (bytes, newText)
            } catch {}
        }
        guard coordinationError == nil, let written else { return nil }
        didWrite(written.data)
        return written.text
    }
}
