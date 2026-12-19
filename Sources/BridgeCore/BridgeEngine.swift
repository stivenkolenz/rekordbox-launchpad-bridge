package enum PadLight: Equatable {
    case off
    case rgb([UInt8])
    case flashing(UInt8)
}

package struct BridgeEngine {
    package var router: PadRouter
    package var colorBoost: Bool
    private var feedback = RekordboxFeedback()

    package init(layout: PadLayout, colorBoost: Bool) {
        router = PadRouter(layout: layout)
        self.colorBoost = colorBoost
    }

    package var cueCounts: [Int]? { feedback.cueCounts }

    package mutating func receiveFeedback(_ messages: [MIDIMessage]) {
        for message in messages { feedback.receive(message) }
    }

    package mutating func applyCueFeedback(_ decks: [DeckFeedback]) {
        feedback.apply(decks)
    }

    package func lights() -> [UInt8: PadLight] {
        let layer = router.layout.activeLayer
        let outputs = router.activeOutputs
        return Dictionary(uniqueKeysWithValues: PadLayout.allPads.map { pad in
            (pad, light(for: pad, action: layer.bindings[pad], outputs: outputs))
        })
    }

    private func light(for pad: UInt8, action: PadAction?, outputs: Set<PadMIDI>) -> PadLight {
        switch action {
        case nil: return .off
        case let .standard(slot):
            guard (1...PadLayout.standardActionCount).contains(slot) else { return .off }
            if slot <= PadLayout.cueCount {
                let note = RekordboxNotes.cues[slot - 1]
                return .rgb(feedback.isCueActive(note) ? cueColor(feedback.colors[note] ?? 0xFFFFFF) : [4, 4, 4])
            }
            if slot <= PadLayout.keyOffset {
                let stem = StemPad.all[slot - PadLayout.cueCount - 1]
                return stem.light(active: feedback.stems[stem.note])
            }
            let key = KeyPad.all[slot - PadLayout.keyOffset - 1]
            let pressed = outputs.contains { $0.status == 0x90 && $0.number == key.note }
            return .rgb(key.color(pressed: pressed))
        case let .rekordbox(command), let .custom(command, _):
            let on = feedback.controls[command] == true || outputs.contains(command)
            return .rgb(on ? [28, 76, 127] : [4, 13, 30])
        case .deleteCue:
            return .rgb(router.deleteModifiers.contains(pad) ? [127, 0, 0] : [16, 0, 0])
        case .previousLayer, .nextLayer, .layer:
            return router.layout.layers.count > 1 ? .rgb([0, 37, 24]) : .off
        }
    }

    private func cueColor(_ color: UInt32) -> [UInt8] {
        let channels = [16, 8, 0].map { Int(UInt8(truncatingIfNeeded: color >> $0) >> 1) }
        guard colorBoost, let darkest = channels.min(), let brightest = channels.max(),
              darkest < brightest else { return channels.map(UInt8.init) }
        let offset = darkest * 3 / 5
        let range = brightest - offset
        return channels.map { UInt8((($0 - offset) * 127 + range / 2) / range) }
    }
}
