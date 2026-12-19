package struct RekordboxPadAction {
    package let command: PadMIDI
    package let title: String
    package let category: String

    package static func parse(csv: String) -> [RekordboxPadAction] {
        return csv.split(whereSeparator: \.isNewline).flatMap { line -> [RekordboxPadAction] in
            let columns = line.split(separator: ",", omittingEmptySubsequences: false)
            guard columns.count >= 15, columns[14].hasPrefix("Bridge:") else { return [] }
            let metadata = columns[14].dropFirst("Bridge:".count).split(separator: "|")
            guard metadata.count == 2 else { return [] }
            return [3, 4, 5].compactMap { column in
                guard let command = PadMIDI(hex: String(columns[column])) else { return nil }
                let deck = column == 3 ? "" : " · Дека \(column - 3)"
                return RekordboxPadAction(command: command, title: metadata[1] + deck, category: String(metadata[0]))
            }
        }
    }
}
