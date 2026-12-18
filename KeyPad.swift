struct KeyPad {
    static let all = (1...2).flatMap { deck in
        [true, false].map { up in KeyPad(deck: deck, up: up) }
    }

    let deck: Int
    let up: Bool

    var note: UInt8 {
        UInt8(0x69 + (deck - 1) * 2 + (up ? 0 : 1))
    }

    var preferredPosition: Int {
        (up ? 4 : 5) * 8 + (deck - 1) * 4 + 3
    }

    var label: String {
        "\(deck) \(up ? "+" : "−")"
    }

    func color(pressed: Bool) -> [UInt8] {
        let color: [UInt8] = up ? [127, 70, 0] : [79, 24, 127]
        return pressed ? color : color.map { $0 / 4 }
    }
}
