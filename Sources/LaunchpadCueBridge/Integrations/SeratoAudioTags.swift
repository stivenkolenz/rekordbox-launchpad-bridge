import BridgeCore
import Foundation

enum SeratoAudioTags {
    private static let maxTagSize = 16 * 1024 * 1024

    static func colors(in url: URL) -> [Int: UInt32]? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        do {
            let signature = try read(file, 4)
            try file.seek(toOffset: 0)
            switch signature {
            case Array("fLaC".utf8): return try readFLAC(file)
            case Array("FORM".utf8): return try readChunks(file, littleEndian: false)
            case Array("RIFF".utf8): return try readChunks(file, littleEndian: true)
            default: return try readID3(file, limit: maxTagSize)
            }
        } catch {
            return nil
        }
    }

    private static func readFLAC(_ file: FileHandle) throws -> [Int: UInt32]? {
        try file.seek(toOffset: 4)
        for _ in 0..<128 {
            let header = try read(file, 4)
            guard let length = SeratoMarkers.id3Size(header, at: 1, length: 3, syncSafe: false) else { return nil }
            if header[0] & 0x7F == 4 { return SeratoMarkers.vorbisComments(try read(file, length)) }
            if header[0] & 0x80 != 0 { return [:] }
            try file.seek(toOffset: file.offset() + UInt64(length))
        }
        return nil
    }

    private static func readID3(_ file: FileHandle, limit: Int) throws -> [Int: UInt32]? {
        guard limit >= 10 else { return nil }
        let header = try read(file, 10)
        guard header.count == 10, header.prefix(3).elementsEqual("ID3".utf8),
              [3, 4].contains(header[3]), header[5] & 0x80 == 0,
              let length = SeratoMarkers.id3Size(header, at: 6, length: 4, syncSafe: true),
              length <= min(limit - 10, maxTagSize) else { return nil }
        var frames = try read(file, length)
        guard frames.count == length else { return nil }
        if header[5] & 0x40 != 0 {
            guard let size = SeratoMarkers.id3Size(frames, at: 0, length: 4, syncSafe: header[3] == 4) else { return nil }
            let skip = header[3] == 3 ? size + 4 : size
            guard skip >= 4, skip <= frames.count else { return nil }
            frames.removeFirst(skip)
        }
        return SeratoMarkers.id3Frames(frames, version: header[3])
    }

    private static func readChunks(_ file: FileHandle, littleEndian: Bool) throws -> [Int: UInt32]? {
        let header = try read(file, 12)
        guard header.count == 12 else { return nil }
        let end = number(header[4..<8], littleEndian: littleEndian) + 8
        var position: UInt64 = 12
        for _ in 0..<512 {
            guard position + 8 <= end else { break }
            try file.seek(toOffset: position)
            let chunk = try read(file, 8)
            guard chunk.count == 8 else { return nil }
            let length = number(chunk[4..<8], littleEndian: littleEndian)
            guard length <= end - position - 8 else { return nil }
            if String(decoding: chunk.prefix(4), as: UTF8.self).uppercased() == "ID3 " {
                return try readID3(file, limit: Int(length))
            }
            position += 8 + length + length % 2
        }
        return [:]
    }

    private static func number(_ bytes: ArraySlice<UInt8>, littleEndian: Bool) -> UInt64 {
        if littleEndian { return bytes.reversed().reduce(0) { ($0 << 8) | UInt64($1) } }
        return bytes.reduce(0) { ($0 << 8) | UInt64($1) }
    }

    private static func read(_ file: FileHandle, _ count: Int) throws -> [UInt8] {
        Array(try file.read(upToCount: count) ?? Data())
    }
}
