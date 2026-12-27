import Foundation

package struct PadRouter {
    package private(set) var layout: PadLayout
    private let software: DJSoftware
    private var downPads = Set<UInt8>()
    private var heldOutputs = [UInt8: PadMIDI]()
    private(set) var deleteModifiers = Set<UInt8>()

    var activeOutputs: Set<PadMIDI> { Set(heldOutputs.values) }

    package init(layout: PadLayout, software: DJSoftware = .rekordbox) {
        self.layout = layout
        self.software = software
    }

    package mutating func route(_ message: MIDIMessage) -> [[UInt8]] {
        let pad = message.number
        guard message.status & 0x0F == 0, PadLayout.allPads.contains(pad),
              (message.status == 0xB0) == !PadLayout.gridNotes.contains(pad) else { return [] }
        if !message.isOn {
            downPads.remove(pad)
            deleteModifiers.remove(pad)
            if let command = heldOutputs.removeValue(forKey: pad), !heldOutputs.values.contains(command) {
                return [command.message(velocity: 0)]
            }
            return []
        }
        guard downPads.insert(pad).inserted, let action = layout.activeLayer.bindings[pad] else { return [] }
        switch action {
        case .previousLayer: return stepLayer(-1)
        case .nextLayer: return stepLayer(1)
        case let .layer(id): return selectLayer(id)
        case .deleteCue:
            deleteModifiers.insert(pad)
            return []
        case let .standard(slot):
            guard software == .rekordbox, (1...RekordboxNotes.standard.count).contains(slot),
                  deleteModifiers.isEmpty || slot <= PadLayout.cueCount,
                  let command = PadMIDI(status: deleteModifiers.isEmpty ? 0x90 : 0x91,
                                        number: RekordboxNotes.standard[slot - 1]) else { return [] }
            return press(command, at: pad, velocity: message.value)
        case let .serato(note):
            guard software == .serato, let action = SeratoProfile.action(for: note),
                  let command = deleteModifiers.isEmpty ? action.command : action.deleteCommand else { return [] }
            return press(command, at: pad, velocity: message.value)
        case let .rekordbox(command):
            guard software == .rekordbox, deleteModifiers.isEmpty else { return [] }
            return press(command, at: pad, velocity: message.value)
        case let .custom(command, _):
            guard deleteModifiers.isEmpty else { return [] }
            return press(command, at: pad, velocity: message.value)
        }
    }

    package mutating func applyLayout(_ updated: PadLayout) -> [[UInt8]] {
        guard layout != updated else { return [] }
        let releases = releaseHeldPads()
        layout = updated
        return releases
    }

    package mutating func selectLayer(_ id: UUID) -> [[UInt8]] {
        guard layout.activeID != id, layout.layers.contains(where: { $0.id == id }) else { return [] }
        var updated = layout
        updated.activeID = id
        return applyLayout(updated)
    }

    package mutating func disconnect() -> [[UInt8]] {
        downPads.removeAll()
        return releaseHeldPads()
    }

    private mutating func stepLayer(_ direction: Int) -> [[UInt8]] {
        guard let index = layout.layers.firstIndex(where: { $0.id == layout.activeID }) else { return [] }
        let count = layout.layers.count
        return selectLayer(layout.layers[(index + direction + count) % count].id)
    }

    private mutating func press(_ command: PadMIDI, at pad: UInt8, velocity: UInt8) -> [[UInt8]] {
        let alreadyPressed = heldOutputs.values.contains(command)
        heldOutputs[pad] = command
        return alreadyPressed ? [] : [command.message(velocity: velocity)]
    }

    private mutating func releaseHeldPads() -> [[UInt8]] {
        let releases = activeOutputs.map { $0.message(velocity: 0) }
        heldOutputs.removeAll()
        deleteModifiers.removeAll()
        return releases
    }
}
