package enum PadLight: Equatable {
    case off
    case rgb([UInt8])
    case flashing(UInt8)
}

package struct BridgeEngine {
    package var router: PadRouter
    package var colorBoost: Bool
    private let software: DJSoftware
    private var feedback = RekordboxFeedback()
    private var seratoFeedback = [PadMIDI: Bool]()
    private var seratoColors = [Int: [Int: UInt32]]()

    package init(layout: PadLayout, colorBoost: Bool, software: DJSoftware = .rekordbox) {
        self.software = software
        router = PadRouter(layout: layout, software: software)
        self.colorBoost = colorBoost
    }

    package var cueCounts: [Int]? {
        if software == .rekordbox { return feedback.cueCounts }
        let cues = SeratoProfile.actions.filter { if case .cue = $0.kind { return true }; return false }
        guard !seratoColors.isEmpty || cues.contains(where: { seratoFeedback[$0.command] != nil }) else { return nil }
        return (0..<2).map { deck in
            cues.filter { $0.deck == deck && isSeratoCueActive($0) }.count
        }
    }

    package mutating func receiveFeedback(_ messages: [MIDIMessage]) {
        for message in messages {
            if software == .rekordbox {
                feedback.receive(message)
            } else if let command = message.control {
                seratoFeedback[command] = message.isOn
            }
        }
    }

    package mutating func applyCueFeedback(_ decks: [DeckFeedback]) {
        feedback.apply(decks)
    }

    package mutating func applySeratoCueColors(_ colors: [Int: [Int: UInt32]], changedDecks: Set<Int>) {
        seratoColors = colors
        for action in SeratoProfile.actions where changedDecks.contains(action.deck) {
            if case .cue = action.kind { seratoFeedback.removeValue(forKey: action.command) }
        }
    }

    private func isSeratoCueActive(_ cue: SeratoAction) -> Bool {
        seratoFeedback[cue.command] ?? (seratoColors[cue.deck]?[cue.slot] != nil)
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
        case let .serato(note):
            guard software == .serato, let entry = SeratoProfile.action(for: note) else { return .off }
            let state = seratoFeedback[entry.command]
            let pressed = outputs.contains(entry.command)
            switch entry.kind {
            case .cue:
                return .rgb(isSeratoCueActive(entry) ? cueColor(seratoColors[entry.deck]?[entry.slot] ?? 0xFFFFFF) : [4, 4, 4])
            case let .stem(part):
                let palette: [[UInt8]] = [[0, 127, 0], [127, 65, 0], [127, 0, 0], [0, 36, 127]]
                let flashes: [UInt8] = [21, 9, 5, 45]
                if state == false { return .flashing(flashes[part]) }
                return .rgb(state == true ? palette[part] : palette[part].map { $0 / 8 })
            case let .key(up):
                let rgb: [UInt8] = up ? [127, 70, 0] : [79, 24, 127]
                return .rgb(pressed ? rgb : rgb.map { $0 / 4 })
            case .control:
                return .rgb(state == true || pressed ? [28, 76, 127] : [4, 13, 30])
            }
        case let .rekordbox(command), let .custom(command, _):
            let state = software == .rekordbox ? feedback.controls[command] : seratoFeedback[command]
            return .rgb(state == true || outputs.contains(command) ? [28, 76, 127] : [4, 13, 30])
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
