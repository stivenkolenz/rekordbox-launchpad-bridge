struct StemPad {
    enum Part: Int, CaseIterable {
        case vocal, inst, drums

        var shortName: String {
            switch self {
            case .vocal: "Voc"
            case .inst: "Inst"
            case .drums: "Dr"
            }
        }

        var color: [UInt8] {
            switch self {
            case .vocal: [0, 127, 0]
            case .inst: [127, 0, 0]
            case .drums: [0, 36, 127]
            }
        }

        var flashingColor: UInt8 {
            switch self {
            case .vocal: 21
            case .inst: 5
            case .drums: 45
            }
        }
    }

    static let all = (1...2).flatMap { deck in
        [false, true].flatMap { fx in Part.allCases.map { part in StemPad(deck: deck, part: part, fx: fx) } }
    }

    let deck: Int
    let part: Part
    let fx: Bool

    var note: UInt8 {
        UInt8(fx ? 0x66 + part.rawValue : 0x60 + (deck - 1) * 3 + part.rawValue)
    }

    var preferredPosition: Int {
        (fx ? 5 : 4) * 8 + (deck - 1) * 4 + part.rawValue
    }

    var label: String {
        fx ? "\(deck)FX \(part.shortName)" : "\(deck) \(part.shortName)"
    }

    func lighting(at pad: UInt8, active: Bool?) -> [UInt8] {
        switch active {
        case .some(true): [3, pad] + part.color
        case .some(false): [1, pad, part.flashingColor, 0]
        case .none: [3, pad] + part.color.map { $0 / 8 }
        }
    }
}
