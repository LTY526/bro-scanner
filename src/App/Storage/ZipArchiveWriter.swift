import Compression
import Foundation
import zlib

enum ZipArchiveError: LocalizedError, Equatable {
    case emptyArchive
    case invalidEntryPath(String)
    case duplicateEntryPath(String)
    case entryTooLarge(String)
    case archiveTooLarge

    var errorDescription: String? {
        switch self {
        case .emptyArchive:
            "There are no files to archive."
        case .invalidEntryPath(let path):
            "Invalid archive entry path: \(path)"
        case .duplicateEntryPath(let path):
            "Duplicate archive entry path: \(path)"
        case .entryTooLarge(let path):
            "File is too large for a ZIP archive: \(path)"
        case .archiveTooLarge:
            "ZIP archive exceeds the 4 GB standard ZIP limit."
        }
    }
}

struct ZipArchiveEntry: Sendable {
    let path: String
    let data: Data
    let modifiedAt: Date

    init(path: String, data: Data, modifiedAt: Date = .now) {
        self.path = path
        self.data = data
        self.modifiedAt = modifiedAt
    }
}

/// Pure-Swift standard PKZIP archive writer using Apple's Compression (raw RFC 1951 DEFLATE)
/// and Darwin's zlib (`crc32`). Sets UTF-8 filename flags (`0x0800`) and stores already-compressed
/// media formats uncompressed (method 0) for speed while deflating compressible payloads (method 8).
enum ZipArchiveWriter {
    private static let utf8Flag: UInt16 = 0x0800
    private static let storeMethod: UInt16 = 0
    private static let deflateMethod: UInt16 = 8
    private static let versionNeeded: UInt16 = 20
    private static let versionMadeBy: UInt16 = 0x0314 // UNIX + PKZIP 2.0

    private static let alreadyCompressedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "zip", "gz"
    ]

    static func buildArchive(entries: [ZipArchiveEntry]) throws -> Data {
        guard !entries.isEmpty else {
            throw ZipArchiveError.emptyArchive
        }

        var archive = Data()
        var centralDirectory = Data()
        var seenPaths: Set<String> = []
        let max32 = UInt64(UInt32.max)

        for entry in entries {
            let normalizedPath = entry.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let components = normalizedPath.split(separator: "/", omittingEmptySubsequences: false)
            guard !normalizedPath.isEmpty,
                  !normalizedPath.contains("\0"),
                  !normalizedPath.contains("\\"),
                  !components.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }) else {
                throw ZipArchiveError.invalidEntryPath(entry.path)
            }
            guard seenPaths.insert(normalizedPath.lowercased()).inserted else {
                throw ZipArchiveError.duplicateEntryPath(normalizedPath)
            }

            let nameData = Data(normalizedPath.utf8)
            guard nameData.count <= Int(UInt16.max) else {
                throw ZipArchiveError.invalidEntryPath(entry.path)
            }
            guard UInt64(entry.data.count) <= max32 else {
                throw ZipArchiveError.entryTooLarge(normalizedPath)
            }
            guard UInt64(archive.count) <= max32 else {
                throw ZipArchiveError.archiveTooLarge
            }

            let localHeaderOffset = UInt32(archive.count)
            let crc = computeCRC32(entry.data)
            let (dosTime, dosDate) = dosDateTime(from: entry.modifiedAt)

            let ext = (normalizedPath as NSString).pathExtension.lowercased()
            let method: UInt16
            let payload: Data
            if !entry.data.isEmpty,
               !alreadyCompressedExtensions.contains(ext),
               let deflated = rawDeflate(entry.data),
               deflated.count < entry.data.count {
                method = deflateMethod
                payload = deflated
            } else {
                method = storeMethod
                payload = entry.data
            }

            guard UInt64(payload.count) <= max32 else {
                throw ZipArchiveError.entryTooLarge(normalizedPath)
            }

            let compressedSize = UInt32(payload.count)
            let uncompressedSize = UInt32(entry.data.count)
            let nameLength = UInt16(nameData.count)

            // Local file header
            archive.appendLittleEndian(UInt32(0x04034b50))
            archive.appendLittleEndian(versionNeeded)
            archive.appendLittleEndian(utf8Flag)
            archive.appendLittleEndian(method)
            archive.appendLittleEndian(dosTime)
            archive.appendLittleEndian(dosDate)
            archive.appendLittleEndian(crc)
            archive.appendLittleEndian(compressedSize)
            archive.appendLittleEndian(uncompressedSize)
            archive.appendLittleEndian(nameLength)
            archive.appendLittleEndian(UInt16(0)) // extra field length
            archive.append(nameData)
            archive.append(payload)

            // Central directory file header
            centralDirectory.appendLittleEndian(UInt32(0x02014b50))
            centralDirectory.appendLittleEndian(versionMadeBy)
            centralDirectory.appendLittleEndian(versionNeeded)
            centralDirectory.appendLittleEndian(utf8Flag)
            centralDirectory.appendLittleEndian(method)
            centralDirectory.appendLittleEndian(dosTime)
            centralDirectory.appendLittleEndian(dosDate)
            centralDirectory.appendLittleEndian(crc)
            centralDirectory.appendLittleEndian(compressedSize)
            centralDirectory.appendLittleEndian(uncompressedSize)
            centralDirectory.appendLittleEndian(nameLength)
            centralDirectory.appendLittleEndian(UInt16(0)) // extra field length
            centralDirectory.appendLittleEndian(UInt16(0)) // file comment length
            centralDirectory.appendLittleEndian(UInt16(0)) // disk number start
            centralDirectory.appendLittleEndian(UInt16(0)) // internal file attributes
            centralDirectory.appendLittleEndian(UInt32(0o100644 << 16)) // external file attributes (-rw-r--r--)
            centralDirectory.appendLittleEndian(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        guard UInt64(archive.count) <= max32,
              UInt64(centralDirectory.count) <= max32,
              entries.count <= Int(UInt16.max) else {
            throw ZipArchiveError.archiveTooLarge
        }

        let centralDirectoryOffset = UInt32(archive.count)
        let centralDirectorySize = UInt32(centralDirectory.count)
        let entryCount = UInt16(entries.count)

        archive.append(centralDirectory)

        // End of central directory record (EOCD)
        archive.appendLittleEndian(UInt32(0x06054b50))
        archive.appendLittleEndian(UInt16(0)) // disk number
        archive.appendLittleEndian(UInt16(0)) // disk with start of CD
        archive.appendLittleEndian(entryCount)
        archive.appendLittleEndian(entryCount)
        archive.appendLittleEndian(centralDirectorySize)
        archive.appendLittleEndian(centralDirectoryOffset)
        archive.appendLittleEndian(UInt16(0)) // comment length

        return archive
    }

    static func writeArchive(entries: [ZipArchiveEntry], to destinationURL: URL) throws -> Int64 {
        let data = try buildArchive(entries: entries)
        let directory = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: destinationURL, options: [.atomic])
        return Int64(data.count)
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        guard !data.isEmpty else { return 0 }
        return data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            var crc = zlib.crc32(0, nil, 0)
            var offset = 0
            let total = rawBuffer.count
            let maxChunk = Int(UInt32.max / 2)
            while offset < total {
                let chunkSize = min(maxChunk, total - offset)
                crc = zlib.crc32(crc, base.advanced(by: offset), uInt(chunkSize))
                offset += chunkSize
            }
            return UInt32(truncatingIfNeeded: crc)
        }
    }

    private static func rawDeflate(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        let destinationCapacity = data.count + 64
        var destination = [UInt8](repeating: 0, count: destinationCapacity)
        let compressedSize = data.withUnsafeBytes { rawBuffer -> Int in
            guard let srcPtr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(
                &destination,
                destinationCapacity,
                srcPtr,
                rawBuffer.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        guard compressedSize > 0 else { return nil }
        return Data(destination.prefix(compressedSize))
    }

    private static func dosDateTime(from date: Date) -> (time: UInt16, date: UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = min(max((c.year ?? 2026) - 1980, 0), 127)
        let month = min(max(c.month ?? 1, 1), 12)
        let day = min(max(c.day ?? 1, 1), 31)
        let hour = min(max(c.hour ?? 0, 0), 23)
        let minute = min(max(c.minute ?? 0, 0), 59)
        let second = min(max((c.second ?? 0) / 2, 0), 29)

        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { bytes in
            append(contentsOf: bytes)
        }
    }
}
