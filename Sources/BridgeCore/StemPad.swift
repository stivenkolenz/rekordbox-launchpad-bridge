package struct StemPad {
    package enum Part: Int, CaseIterable {
        case vocal, inst, drums

        package var shortName: String {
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

    package static let all = (1...2).flatMap { deck in
        [false, true].flatMap { fx in Part.allCases.map { part in StemPad(deck: deck, part: part, fx: fx) } }
    }

    package let deck: Int
    package let part: Part
    package let fx: Bool

    package var note: UInt8 {
        UInt8(fx ? 0x66 + part.rawValue : 0x60 + (deck - 1) * 3 + part.rawValue)
    }

    package var preferredPosition: Int {
        (fx ? 5 : 4) * 8 + (deck - 1) * 4 + part.rawValue
    }

    package var label: String {
        fx ? "\(deck)FX \(part.shortName)" : "\(deck) \(part.shortName)"
    }

    func light(active: Bool?) -> PadLight {
        switch active {
        case .some(true): .rgb(part.color)
        case .some(false): .flashing(part.flashingColor)
        case .none: .rgb(part.color.map { $0 / 8 })
        }
    }
}
