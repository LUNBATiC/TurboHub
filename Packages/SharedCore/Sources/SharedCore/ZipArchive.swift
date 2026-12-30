import Foundation
import Compression

public enum ZipArchiveError: Error, LocalizedError, Equatable {
    case invalidArchive
    case zip64Unsupported
    case corruptEntry(String)
    case unsupportedMethod(UInt16)
    case entryTooLarge(String)
    case crcMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "不是有效的 ZIP 压缩包"
        case .zip64Unsupported: return "暂不支持 ZIP64 压缩包"
        case .corruptEntry(let name): return "压缩包内的 \(name) 已损坏"
        case .unsupportedMethod(let method): return "不支持的 ZIP 压缩方式（\(method)）"
        case .entryTooLarge(let name): return "压缩包内的 \(name) 过大"
        case .crcMismatch(let name): return "\(name) 的 CRC 校验不一致"
        }
    }
}

public struct ZipEntry: Hashable, Sendable {
    public let name: String
    public let method: UInt16
    public let crc32: UInt32
    public let compressedSize: Int
    public let uncompressedSize: Int
    public let localHeaderOffset: Int
}

/// Minimal ZIP reader (stored + deflate) so local CatPaw bundles can be imported without a third-party archive package.
public struct ZipArchive: Sendable {
    private let bytes: [UInt8]
    public let entries: [ZipEntry]

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        self.bytes = bytes
        guard bytes.count >= 22 else { throw ZipArchiveError.invalidArchive }

        let minimum = max(0, bytes.count - 65_557)
        var eocd: Int?
        var cursor = bytes.count - 22
        while cursor >= minimum {
            if Self.u32(bytes, cursor) == 0x06054b50 {
                eocd = cursor
                break
            }
            cursor -= 1
        }
        guard let eocd else { throw ZipArchiveError.invalidArchive }

        let entryCount = Int(Self.u16(bytes, eocd + 10) ?? 0)
        let directorySize = Int(Self.u32(bytes, eocd + 12) ?? 0)
        let directoryOffset = Int(Self.u32(bytes, eocd + 16) ?? 0)
        if entryCount == 0xFFFF || directoryOffset == 0xFFFF_FFFF || directorySize == 0xFFFF_FFFF {
            throw ZipArchiveError.zip64Unsupported
        }
        guard directoryOffset >= 0, directoryOffset + directorySize <= bytes.count else {
            throw ZipArchiveError.invalidArchive
        }

        var entries: [ZipEntry] = []
        var offset = directoryOffset
        for _ in 0..<entryCount {
            guard Self.u32(bytes, offset) == 0x02014b50 else { throw ZipArchiveError.invalidArchive }
            guard let method = Self.u16(bytes, offset + 10),
                  let crc = Self.u32(bytes, offset + 16),
                  let compressed = Self.u32(bytes, offset + 20),
                  let uncompressed = Self.u32(bytes, offset + 24),
                  let nameLength = Self.u16(bytes, offset + 28),
                  let extraLength = Self.u16(bytes, offset + 30),
                  let commentLength = Self.u16(bytes, offset + 32),
                  let localOffset = Self.u32(bytes, offset + 42) else {
                throw ZipArchiveError.invalidArchive
            }
            let nameStart = offset + 46
            let nameEnd = nameStart + Int(nameLength)
            guard nameEnd <= bytes.count else { throw ZipArchiveError.invalidArchive }
            let name = String(bytes: bytes[nameStart..<nameEnd], encoding: .utf8)
                ?? String(bytes: bytes[nameStart..<nameEnd], encoding: .isoLatin1)
                ?? ""
            if !name.hasSuffix("/") {
                entries.append(ZipEntry(
                    name: name,
                    method: method,
                    crc32: crc,
                    compressedSize: Int(compressed),
                    uncompressedSize: Int(uncompressed),
                    localHeaderOffset: Int(localOffset)
                ))
            }
            offset = nameEnd + Int(extraLength) + Int(commentLength)
            guard offset <= bytes.count else { throw ZipArchiveError.invalidArchive }
        }
        self.entries = entries
    }

    public func extract(_ entry: ZipEntry, maxBytes: Int = 30 * 1024 * 1024) throws -> Data {
        guard entry.uncompressedSize >= 0, entry.uncompressedSize <= maxBytes else {
            throw ZipArchiveError.entryTooLarge(entry.name)
        }
        let offset = entry.localHeaderOffset
        guard Self.u32(bytes, offset) == 0x04034b50,
              let nameLength = Self.u16(bytes, offset + 26),
              let extraLength = Self.u16(bytes, offset + 28) else {
            throw ZipArchiveError.corruptEntry(entry.name)
        }
        let dataStart = offset + 30 + Int(nameLength) + Int(extraLength)
        let dataEnd = dataStart + entry.compressedSize
        guard dataStart >= 0, dataEnd <= bytes.count else {
            throw ZipArchiveError.corruptEntry(entry.name)
        }
        let slice = bytes[dataStart..<dataEnd]
        let output: Data
        switch entry.method {
        case 0:
            output = Data(slice)
        case 8:
            guard !slice.isEmpty else {
                output = Data()
                break
            }
            guard entry.uncompressedSize > 0 else {
                throw ZipArchiveError.corruptEntry(entry.name)
            }
            var destination = [UInt8](repeating: 0, count: entry.uncompressedSize)
            let compressed = Array(slice)
            let decoded = compression_decode_buffer(
                &destination,
                destination.count,
                compressed,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
            guard decoded > 0 else {
                throw ZipArchiveError.corruptEntry(entry.name)
            }
            output = Data(destination.prefix(decoded))
        default:
            throw ZipArchiveError.unsupportedMethod(entry.method)
        }
        let crc = CRC32.checksum(output)
        if crc != entry.crc32 {
            throw ZipArchiveError.crcMismatch(entry.name)
        }
        return output
    }

    /// Picks the most plausible bundled script entry.
    public static func pickScriptEntry(from entries: [ZipEntry]) -> ZipEntry? {
        let candidates = entries.filter { entry in
            let lower = entry.name.lowercased()
            let base = (lower as NSString).lastPathComponent
            return base == "index.js" && !lower.contains("__macosx/") && !lower.contains("node_modules/")
        }
        return candidates.sorted { lhs, rhs in
            score(lhs.name) < score(rhs.name)
        }.first
    }

    /// Picks the configuration file that sits next to the script, when the archive carries one.
    public static func pickConfigEntry(from entries: [ZipEntry], near script: ZipEntry?) -> ZipEntry? {
        let scriptDirectory = ((script?.name ?? "") as NSString).deletingLastPathComponent.lowercased()
        let candidates = entries.filter { entry in
            let lower = entry.name.lowercased()
            return (lower as NSString).lastPathComponent == "index.config.js" &&
                !lower.contains("__macosx/") && !lower.contains("node_modules/")
        }
        guard !candidates.isEmpty else { return nil }
        return candidates.sorted { lhs, rhs in
            let lhsDir = (lhs.name as NSString).deletingLastPathComponent.lowercased()
            let rhsDir = (rhs.name as NSString).deletingLastPathComponent.lowercased()
            let lhsMatch = lhsDir == scriptDirectory ? 0 : 1
            let rhsMatch = rhsDir == scriptDirectory ? 0 : 1
            if lhsMatch != rhsMatch { return lhsMatch < rhsMatch }
            return lhs.name.count < rhs.name.count
        }.first
    }

    private static func score(_ name: String) -> Int {
        let lower = name.lowercased()
        var score = lower.count
        if lower == "index.js" { score -= 1000 }
        if lower.hasPrefix("dist/") { score -= 500 }
        if lower.contains("/") { score -= 50 }
        return score
    }

    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        return UInt32(bytes[offset]) |
            (UInt32(bytes[offset + 1]) << 8) |
            (UInt32(bytes[offset + 2]) << 16) |
            (UInt32(bytes[offset + 3]) << 24)
    }
}

enum CRC32 {
    private static let table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for index in 0..<256 {
            var value = UInt32(index)
            for _ in 0..<8 {
                if value & 1 == 1 {
                    value = 0xEDB88320 ^ (value >> 1)
                } else {
                    value >>= 1
                }
            }
            table[index] = value
        }
        return table
    }()

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = table[index] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}
