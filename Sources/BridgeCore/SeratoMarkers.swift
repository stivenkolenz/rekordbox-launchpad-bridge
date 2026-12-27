import Foundation

package enum SeratoMarkers {
    package static func vorbisComments(_ bytes: [UInt8]) -> [Int: UInt32]? {
        var offset = 0
        guard takeComment(bytes, offset: &offset) != nil,
              let count = integer(bytes, at: offset, length: 4, littleEndian: true) else { return nil }
        offset += 4
        for _ in 0..<count {
            guard let comment = takeComment(bytes, offset: &offset) else { return nil }
            let parts = String(decoding: comment, as: UTF8.self).split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].uppercased() == "SERATO_MARKERS_V2" else { continue }
            guard let object = decodeBase64(parts[1].utf8) else { return nil }
            return objectColors(object)
        }
        return [:]
    }

    package static func id3Frames(_ bytes: [UInt8], version: UInt8) -> [Int: UInt32]? {
        var offset = 0
        while offset + 10 <= bytes.count, bytes[offset] != 0 {
            let frame = String(decoding: bytes[offset..<(offset + 4)], as: UTF8.self)
            guard let size = id3Size(bytes, at: offset + 4, length: 4, syncSafe: version == 4),
                  size <= bytes.count - offset - 10 else { return nil }
            let payload = offset + 10
            if frame == "GEOB", bytes[offset + 9] == 0,
               let palette = objectColors(Array(bytes[payload..<(payload + size)])) {
                return palette
            }
            offset = payload + size
        }
        return [:]
    }

    package static func id3Size(_ bytes: [UInt8], at offset: Int, length: Int, syncSafe: Bool) -> Int? {
        guard offset >= 0, bytes.count - offset >= length else { return nil }
        let digits = bytes[offset..<(offset + length)]
        if syncSafe && digits.contains(where: { $0 >= 128 }) { return nil }
        return digits.reduce(0) { ($0 << (syncSafe ? 7 : 8)) | Int($1) }
    }

    private static func objectColors(_ object: [UInt8]) -> [Int: UInt32]? {
        // The FLAC wrapper omits the ID3 text-encoding byte.
        let descriptor = Data("Serato Markers2".utf8)
        guard let name = Data(object).range(of: descriptor),
              object.count - name.upperBound >= 3, object[name.upperBound] == 0 else { return nil }
        let body = name.upperBound + 1
        guard object[body] == 1, object[body + 1] == 1,
              let markers = decodeBase64(object[(body + 2)...].prefix { $0 != 0 }),
              markers.starts(with: [1, 1]) else { return nil }

        var colors = [Int: UInt32]()
        var offset = 2
        while offset < markers.count, markers[offset] != 0 {
            guard let end = markers[offset...].firstIndex(of: 0),
                  let length = integer(markers, at: end + 1, length: 4) else { return nil }
            let payload = end + 5
            guard length <= markers.count - payload else { return nil }
            if markers[offset..<end].elementsEqual("CUE".utf8) {
                guard length >= 10 else { return nil }
                let slot = Int(markers[payload + 1])
                colors[slot] = UInt32(markers[payload + 7]) << 16
                    | UInt32(markers[payload + 8]) << 8 | UInt32(markers[payload + 9])
            }
            offset = payload + length
        }
        return colors
    }

    private static func decodeBase64(_ bytes: some Sequence<UInt8>) -> [UInt8]? {
        var text = bytes.filter { ![9, 10, 13, 32].contains($0) }
        while text.last == 61 { text.removeLast() }
        // Some Serato versions omit padding or leave a single trailing sextet.
        if text.count % 4 == 1 { text.append(65) }
        text += Array(repeating: 61, count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: Data(text)).map(Array.init)
    }

    private static func takeComment(_ bytes: [UInt8], offset: inout Int) -> ArraySlice<UInt8>? {
        guard let length = integer(bytes, at: offset, length: 4, littleEndian: true) else { return nil }
        offset += 4
        guard length <= bytes.count - offset else { return nil }
        let start = offset
        offset += length
        return bytes[start..<offset]
    }

    private static func integer(_ bytes: [UInt8], at offset: Int, length: Int, littleEndian: Bool = false) -> Int? {
        guard bytes.count - offset >= length else { return nil }
        let digits = bytes[offset..<(offset + length)]
        if littleEndian { return digits.reversed().reduce(0) { ($0 << 8) | Int($1) } }
        return digits.reduce(0) { ($0 << 8) | Int($1) }
    }
}
