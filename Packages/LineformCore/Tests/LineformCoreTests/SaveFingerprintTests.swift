import XCTest
@testable import LineformCore

/// The fingerprint is of the bytes written, BOM and line endings included, and its size and date
/// are what a fresh stat reads after the write (change-marks spec §13).
final class SaveFingerprintTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testHashOfWrittenBytesEqualsHashOfBytesReadBack() throws {
        for text in ["\u{FEFF}# Notepad\r\nline\r\n", "plain\n", "日本語\r\n", "cafe\u{301}\n"] {
            let url = folder.appendingPathComponent("\(UUID().uuidString).md")
            let written = MarkdownFileCodec.encode(text)
            try written.write(to: url, options: .atomic)
            let saved = SaveFingerprint.of(written, at: url)
            let readBack = try Data(contentsOf: url)
            XCTAssertEqual(SaveFingerprint.hash(of: readBack), saved.hash)
            // The text the editor holds re-encodes to the same bytes, so "seen" matches "saved".
            let decoded = try XCTUnwrap(MarkdownFileCodec.decode(readBack))
            XCTAssertEqual(SaveFingerprint.hash(of: MarkdownFileCodec.encode(decoded)), saved.hash)
            XCTAssertEqual(saved.hash.count, SaveFingerprint.hashLength)
        }
    }

    func testBOMAndLineEndingsChangeTheHash() {
        let lf = SaveFingerprint.hash(of: Data("a\nb\n".utf8))
        XCTAssertNotEqual(lf, SaveFingerprint.hash(of: Data("a\r\nb\r\n".utf8)))
        XCTAssertNotEqual(lf, SaveFingerprint.hash(of: Data("\u{FEFF}a\nb\n".utf8)))
    }

    func testSizeAndDateAreTheFreshStatAfterTheWrite() throws {
        let url = folder.appendingPathComponent("stat.md")
        let data = Data("hello\n".utf8)
        try data.write(to: url)
        let date = Date(timeIntervalSince1970: 1_800_000_000.25)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        let fingerprint = SaveFingerprint.of(data, at: url)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual(fingerprint.size, (attributes[.size] as? NSNumber)?.int64Value)
        XCTAssertTrue(fingerprint.matchesMetadata(size: Int64(data.count), modificationDate: attributes[.modificationDate] as? Date))
    }

    func testPackedRecordsRoundTripAtFixedLength() {
        let records = [
            SaveFingerprint(hash: Data(repeating: 1, count: 12), size: 42, modificationDate: Date(timeIntervalSince1970: 1_700_000_000.5)),
            SaveFingerprint(hash: Data(repeating: 2, count: 12), size: 0, modificationDate: nil),
        ]
        let packed = SaveFingerprint.pack(records)
        XCTAssertEqual(packed.count, records.count * SaveFingerprint.packedLength)
        XCTAssertEqual(SaveFingerprint.unpack(packed), records)
    }
}
