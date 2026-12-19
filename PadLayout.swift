import Foundation

struct PadMIDI: Codable, Hashable {
    let status: UInt8
    let number: UInt8

    init?(hex: String) {
        guard hex.count == 4, let word = UInt16(hex, radix: 16) else { return nil }
        self.init(status: UInt8(word >> 8), number: UInt8(truncatingIfNeeded: word))
    }

    init?(status: UInt8, number: UInt8) {
        guard (status & 0xF0 == 0x90 || status & 0xF0 == 0xB0), number < 128 else { return nil }
        self.status = status
        self.number = number
    }

    var hex: String { String(format: "%02X%02X", status, number) }

    func message(velocity: UInt8) -> [UInt8] {
        let released = velocity == 0 && status & 0xF0 == 0x90
        return [released ? status - 0x10 : status, number, velocity]
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let command = PadMIDI(hex: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid MIDI code")
        }
        self = command
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

enum PadAction: Codable, Equatable {
    case standard(Int)
    case rekordbox(PadMIDI)
    case custom(PadMIDI, String)
    case deleteCue
    case previousLayer
    case nextLayer
    case layer(UUID)
}

struct PadLayer: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var bindings: [UInt8: PadAction] = [:]
}

struct PadLayout: Codable, Equatable {
    static let cueCount = 32
    static let keyOffset = cueCount + StemPad.all.count
    static let standardActionCount = keyOffset + KeyPad.all.count
    private static let controlPositions = StemPad.all.map(\.preferredPosition) + KeyPad.all.map(\.preferredPosition)
    static let gridNotes: [UInt8] = (0..<8).flatMap { row in
        (0..<8).map { column in UInt8((8 - row) * 10 + column + 1) }
    }
    static let topButtons: [UInt8] = Array(91...98)
    static let sideButtons: [UInt8] = (1...8).reversed().map { UInt8($0 * 10 + 9) }
    static let allPads = gridNotes + topButtons + sideButtons
    private static let navigation: [UInt8: PadAction] = [93: .previousLayer, 94: .nextLayer]

    var layers: [PadLayer]
    var activeID: UUID

    var activeLayer: PadLayer { layers.first { $0.id == activeID } ?? layers[0] }

    static func standard(legacy: [Int]?) -> PadLayout {
        var bindings = navigation
        bindings[19] = .deleteCue
        let validLegacyCounts = [cueCount, keyOffset, standardActionCount]
        let assigned = legacy?.filter { $0 != 0 }.sorted() ?? []
        if let legacy, legacy.count == gridNotes.count,
           validLegacyCounts.contains(assigned.count), assigned == Array(1...assigned.count) {
            for (note, slot) in zip(gridNotes, legacy) where slot != 0 {
                bindings[note] = .standard(slot)
            }
        } else {
            for (position, note) in gridNotes.prefix(cueCount).enumerated() {
                let row = position / 8
                let column = position % 8
                let slot = (column / 4) * 16 + row * 4 + column % 4 + 1
                bindings[note] = .standard(slot)
            }
        }
        for (index, position) in controlPositions.enumerated() {
            let action = PadAction.standard(cueCount + index + 1)
            guard !bindings.values.contains(action) else { continue }
            let preferred = gridNotes[position]
            if let pad = bindings[preferred] == nil ? preferred : gridNotes.first(where: { bindings[$0] == nil }) {
                bindings[pad] = action
            }
        }
        let layer = PadLayer(name: "Основной", bindings: bindings)
        return PadLayout(layers: [layer], activeID: layer.id)
    }

    static func emptyLayer(name: String) -> PadLayer {
        PadLayer(name: name, bindings: navigation)
    }

    static func load(_ defaults: UserDefaults) -> PadLayout {
        if let data = defaults.data(forKey: "LaunchpadPadLayers"),
           var layout = try? JSONDecoder().decode(PadLayout.self, from: data),
           !layout.layers.isEmpty, Set(layout.layers.map(\.id)).count == layout.layers.count {
            layout.activeID = layout.activeLayer.id
            return layout
        }
        return standard(legacy: defaults.array(forKey: "LaunchpadPadLayout") as? [Int])
    }

    func save(_ defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: "LaunchpadPadLayers")
        }
    }

    func pads(for action: PadAction) -> [UInt8] {
        activeLayer.bindings.compactMap { $0.value == action ? $0.key : nil }
    }

    static func label(forSlot slot: Int) -> String {
        if slot > keyOffset { return KeyPad.all[slot - keyOffset - 1].label }
        if slot > cueCount { return StemPad.all[slot - cueCount - 1].label }
        let deck = (slot - 1) / 16 + 1
        let letter = Array("ABCDEFGHIJKLMNOP")[(slot - 1) % 16]
        return "\(deck)\(letter)"
    }
}

struct RekordboxPadAction {
    let command: PadMIDI
    let title: String
    let category: String

    static func load() -> [RekordboxPadAction] {
        guard let url = Bundle.main.url(forResource: "Launchpad Cue Bridge.midi", withExtension: "csv"),
              let csv = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return csv.split(whereSeparator: \.isNewline).flatMap { line -> [RekordboxPadAction] in
            let columns = line.split(separator: ",", omittingEmptySubsequences: false)
            guard columns.count >= 15, columns[14].hasPrefix("Bridge:") else { return [] }
            let metadata = columns[14].dropFirst("Bridge:".count).split(separator: "|")
            guard metadata.count == 2 else { return [] }
            return [3, 4, 5].compactMap { column in
                guard let command = PadMIDI(hex: String(columns[column])) else { return nil }
                let deck = column == 3 ? "" : " · Дека \(column - 3)"
                return RekordboxPadAction(command: command, title: metadata[1] + deck, category: String(metadata[0]))
            }
        }
    }
}
