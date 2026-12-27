import Foundation

package enum PadAction: Codable, Equatable {
    case standard(Int)
    case rekordbox(PadMIDI)
    case serato(UInt8)
    case custom(PadMIDI, String)
    case deleteCue
    case previousLayer
    case nextLayer
    case layer(UUID)
}

package struct PadLayer: Codable, Equatable, Identifiable {
    package var id = UUID()
    package var name: String
    package var bindings: [UInt8: PadAction] = [:]
}

package struct PadLayout: Codable, Equatable {
    package static let cueCount = 32
    package static let keyOffset = cueCount + StemPad.all.count
    package static let standardActionCount = keyOffset + KeyPad.all.count
    private static let controlPositions = StemPad.all.map(\.preferredPosition) + KeyPad.all.map(\.preferredPosition)
    package static let gridNotes: [UInt8] = (0..<8).flatMap { row in
        (0..<8).map { column in UInt8((8 - row) * 10 + column + 1) }
    }
    package static let topButtons: [UInt8] = Array(91...98)
    package static let sideButtons: [UInt8] = (1...8).reversed().map { UInt8($0 * 10 + 9) }
    package static let allPads = gridNotes + topButtons + sideButtons
    private static let navigation: [UInt8: PadAction] = [93: .previousLayer, 94: .nextLayer]

    package var layers: [PadLayer]
    package var activeID: UUID

    package var activeLayer: PadLayer { layers.first { $0.id == activeID } ?? layers[0] }

    package static func standard(legacy: [Int]?) -> PadLayout {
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

    package static func emptyLayer(name: String) -> PadLayer {
        PadLayer(name: name, bindings: navigation)
    }

    package static func decodeSavedLayout(from data: Data) throws -> PadLayout {
        var layout = try JSONDecoder().decode(PadLayout.self, from: data)
        guard !layout.layers.isEmpty, Set(layout.layers.map(\.id)).count == layout.layers.count else {
            throw CocoaError(.coderReadCorrupt)
        }
        layout.activeID = layout.activeLayer.id
        return layout
    }

    package static func label(forSlot slot: Int) -> String {
        if slot > keyOffset { return KeyPad.all[slot - keyOffset - 1].label }
        if slot > cueCount { return StemPad.all[slot - cueCount - 1].label }
        let deck = (slot - 1) / 16 + 1
        let letter = Array("ABCDEFGHIJKLMNOP")[(slot - 1) % 16]
        return "\(deck)\(letter)"
    }
}
