import Foundation

struct PadLayout: Equatable {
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
        guard cells.count == Self.gridNotes.count,
              cells.filter({ $0 != 0 }).sorted() == Array(1...32) else { return nil }
        self.cells = cells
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
        let deck = (slot - 1) / 16 + 1
        let letter = Array("ABCDEFGHIJKLMNOP")[(slot - 1) % 16]
        return "\(deck)\(letter)"
    }
}
