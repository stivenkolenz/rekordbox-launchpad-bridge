import Foundation

struct PadLayout: Equatable {
    static let cueCount = 32
    static let keyOffset = cueCount + StemPad.all.count
    private static let controlPositions = StemPad.all.map(\.preferredPosition) + KeyPad.all.map(\.preferredPosition)
    static let gridNotes: [UInt8] = (0..<8).flatMap { row in
        (0..<8).map { column in UInt8((8 - row) * 10 + column + 1) }
    }

    static let standard = PadLayout(cells: (0..<64).map { position in
        let row = position / 8
        let column = position % 8
        guard row < 4 else { return 0 }
        return (column / 4) * 16 + row * 4 + column % 4 + 1
    })!

    private(set) var cells: [Int]

    init?(cells: [Int]) {
        guard cells.count == Self.gridNotes.count else { return nil }
        let assignments = cells.filter { $0 != 0 }.sorted()
        let supportedCounts = [Self.cueCount, Self.keyOffset, Self.keyOffset + KeyPad.all.count]
        guard supportedCounts.contains(assignments.count),
              assignments == Array(1...assignments.count) else { return nil }
        var migrated = cells
        var unplaced = [Int]()
        for (index, position) in Self.controlPositions.enumerated() {
            let slot = Self.cueCount + index + 1
            guard slot > assignments.count else { continue }
            if migrated[position] == 0 {
                migrated[position] = slot
            } else {
                unplaced.append(slot)
            }
        }
        for slot in unplaced {
            guard let position = migrated.firstIndex(of: 0) else { return nil }
            migrated[position] = slot
        }
        self.cells = migrated
    }

    var assignedPads: [UInt8] {
        zip(cells, Self.gridNotes).compactMap { slot, pad in slot == 0 ? nil : pad }
    }

    func pad(forSlot slot: Int) -> UInt8? {
        guard slot > 0, let index = cells.firstIndex(of: slot) else { return nil }
        return Self.gridNotes[index]
    }

    func slot(forPad pad: UInt8) -> Int? {
        guard let index = Self.gridNotes.firstIndex(of: pad), cells[index] > 0 else { return nil }
        return cells[index]
    }

    mutating func move(from source: Int, to destination: Int) {
        guard cells.indices.contains(source), cells.indices.contains(destination), cells[source] != 0 else { return }
        cells.swapAt(source, destination)
    }

    static func label(forSlot slot: Int) -> String {
        if slot > keyOffset { return KeyPad.all[slot - keyOffset - 1].label }
        if slot > cueCount { return StemPad.all[slot - cueCount - 1].label }
        let deck = (slot - 1) / 16 + 1
        let letter = Array("ABCDEFGHIJKLMNOP")[(slot - 1) % 16]
        return "\(deck)\(letter)"
    }
}
