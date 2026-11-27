import CryptoKit
import Foundation

/// A short fingerprint of exact file bytes (change-marks spec §2.5 A): the first 12 bytes of their
/// SHA-256, with the file's size and modification date as a fresh FileManager stat read them.
///
/// Every write Lineform makes into a document records one of the bytes it WROTE (BOM and line
/// endings included), so a file whose current bytes hash to one of these is the writer's own:
/// no dot. Opening a file records the bytes it READ as "seen". A fingerprint is content only: it
/// holds no name, path, folder or text. The size and date let a not-downloaded file be matched
/// without downloading it.
public struct SaveFingerprint: Hashable, Sendable, Codable {
    /// The hash length kept, in bytes.
    public static let hashLength = 12
    /// One packed record: hash, size (Int64), modification date (Double seconds since 1970).
    public static let packedLength = hashLength + 8 + 8

    public let hash: Data
    public let size: Int64
    /// Seconds since 1970, as the stat read it; nil when the stat failed.
    public let modificationTime: Double?

    public init(hash: Data, size: Int64, modificationDate: Date?) {
        self.hash = hash.prefix(Self.hashLength)
        self.size = size
        self.modificationTime = modificationDate?.timeIntervalSince1970
    }

    public var modificationDate: Date? { modificationTime.map(Date.init(timeIntervalSince1970:)) }

    /// The 12-byte hash of `data`.
    public static func hash(of data: Data) -> Data {
        Data(SHA256.hash(data: data).prefix(hashLength))
    }

    /// The fingerprint of `data`, just written to (or read from) `url`: size and date from a
    /// FileManager stat of `url`, never cached resource values. Without a readable `url` the
    /// size is the byte count and the date is nil.
    public static func of(_ data: Data, at url: URL?) -> SaveFingerprint {
        let stat = url.flatMap { FileMetadata.stat($0) }
        return SaveFingerprint(hash: hash(of: data), size: stat?.size ?? Int64(data.count), modificationDate: stat?.date)
    }

    /// Whether a not-downloaded file with this size and date is this record's file.
    public func matchesMetadata(size: Int64, modificationDate: Date?) -> Bool {
        guard let modificationTime, let date = modificationDate else { return false }
        return size == self.size && abs(date.timeIntervalSince1970 - modificationTime) < 0.001
    }

    // MARK: Packed records (the key-value store's value format)

    func packed() -> Data {
        var data = Data(capacity: Self.packedLength)
        var paddedHash = hash
        if paddedHash.count < Self.hashLength { paddedHash.append(Data(count: Self.hashLength - paddedHash.count)) }
        data.append(paddedHash)
        withUnsafeBytes(of: size.littleEndian) { data.append(contentsOf: $0) }
        let time = (modificationTime ?? .nan).bitPattern.littleEndian
        withUnsafeBytes(of: time) { data.append(contentsOf: $0) }
        return data
    }

    static func unpack(_ data: Data) -> [SaveFingerprint] {
        let bytes = [UInt8](data)
        guard bytes.count % packedLength == 0 else { return [] }
        var result: [SaveFingerprint] = []
        result.reserveCapacity(bytes.count / packedLength)
        var offset = 0
        while offset + packedLength <= bytes.count {
            let hash = Data(bytes[offset ..< offset + hashLength])
            var size: Int64 = 0
            var timeBits: UInt64 = 0
            for index in 0 ..< 8 {
                size |= Int64(bytes[offset + hashLength + index]) << (8 * index)
                timeBits |= UInt64(bytes[offset + hashLength + 8 + index]) << (8 * UInt64(index))
            }
            let time = Double(bitPattern: timeBits)
            result.append(SaveFingerprint(hash: hash, size: size,
                                          modificationDate: time.isNaN ? nil : Date(timeIntervalSince1970: time)))
            offset += packedLength
        }
        return result
    }

    static func pack(_ records: [SaveFingerprint]) -> Data {
        var data = Data(capacity: records.count * packedLength)
        for record in records { data.append(record.packed()) }
        return data
    }
}

/// A file's size and modification date from a FileManager stat (never cached resource values, the
/// live-reload rule).
public enum FileMetadata {
    public static func stat(_ url: URL) -> (size: Int64, date: Date?)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        return (size, attributes[.modificationDate] as? Date)
    }
}
