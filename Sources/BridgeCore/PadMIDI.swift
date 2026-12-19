import Foundation

package struct PadMIDI: Codable, Hashable {
    package let status: UInt8
    package let number: UInt8

    package init?(hex: String) {
        guard hex.count == 4, let word = UInt16(hex, radix: 16) else { return nil }
        self.init(status: UInt8(word >> 8), number: UInt8(truncatingIfNeeded: word))
    }

    package init?(status: UInt8, number: UInt8) {
        guard (status & 0xF0 == 0x90 || status & 0xF0 == 0xB0), number < 128 else { return nil }
        self.status = status
        self.number = number
    }

    package var hex: String { String(format: "%02X%02X", status, number) }

    package func message(velocity: UInt8) -> [UInt8] {
        let released = velocity == 0 && status & 0xF0 == 0x90
        return [released ? status - 0x10 : status, number, velocity]
    }

    package init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let command = PadMIDI(hex: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid MIDI code")
        }
        self = command
    }

    package func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}
