package struct DeckFeedback: Sendable {
    package let colors: [Int: UInt32]
    package let occupied: [Int: Bool]

    package init(colors: [Int: UInt32], occupied: [Int: Bool]) {
        self.colors = colors
        self.occupied = occupied
    }
}

enum RekordboxNotes {
    static let cuesByDeck = [[81, 71], [61, 51]].map { rows in
        rows.flatMap { row in (0..<8).map { UInt8(row + $0) } }
    }
    static let cues = cuesByDeck.flatMap { $0 }
    static let stems = Set(StemPad.all.map(\.note))
    static let standard = cues + StemPad.all.map(\.note) + KeyPad.all.map(\.note)
}

struct RekordboxFeedback {
    private var midiActiveCues = Set<UInt8>()
    private var knownCues = Set<UInt8>()
    private var verifiedCues = [UInt8: Bool]()
    private(set) var colors = [UInt8: UInt32]()
    private(set) var stems = [UInt8: Bool]()
    private(set) var controls = [PadMIDI: Bool]()

    var cueCounts: [Int]? {
        guard !knownCues.isEmpty || !verifiedCues.isEmpty else { return nil }
        return RekordboxNotes.cuesByDeck.map { $0.filter(isCueActive).count }
    }

    func isCueActive(_ note: UInt8) -> Bool {
        verifiedCues[note] ?? midiActiveCues.contains(note)
    }

    mutating func receive(_ message: MIDIMessage) {
        let note = message.number
        if message.status == 0x90 || message.status == 0x80 {
            if RekordboxNotes.cues.contains(note) {
                knownCues.insert(note)
                if message.isOn { midiActiveCues.insert(note) } else { midiActiveCues.remove(note) }
            } else if RekordboxNotes.stems.contains(note) {
                stems[note] = message.isOn
            }
        } else if let control = message.control {
            controls[control] = message.isOn
        }
    }

    mutating func apply(_ decks: [DeckFeedback]) {
        colors.removeAll(keepingCapacity: true)
        verifiedCues.removeAll(keepingCapacity: true)
        for (notes, deck) in zip(RekordboxNotes.cuesByDeck, decks) {
            for (slot, color) in deck.colors where notes.indices.contains(slot) {
                colors[notes[slot]] = color
            }
            for (slot, occupied) in deck.occupied where notes.indices.contains(slot) {
                verifiedCues[notes[slot]] = occupied
            }
        }
    }
}
