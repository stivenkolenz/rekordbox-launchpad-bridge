package enum DJSoftware: String, CaseIterable {
    case rekordbox
    case serato

    package var title: String { self == .rekordbox ? "rekordbox" : "Serato DJ Pro" }
    package var portName: String { self == .rekordbox ? "Launchpad Cue Bridge" : "Launchpad Cue Bridge Serato" }
}

package struct SeratoAction {
    package enum Kind {
        case cue
        case stem(Int)
        case key(Bool)
        case control
    }

    package let note: UInt8
    package let title: String
    package let short: String
    package let category: String
    package let kind: Kind
    let element: String
    let feedbackElement: String?
    let deck: Int
    let slot: Int
    let toggle: Bool
    let staticValue: Int?

    var command: PadMIDI { PadMIDI(status: 0x98, number: note)! }
    var deleteCommand: PadMIDI? {
        guard case .cue = kind else { return nil }
        return PadMIDI(status: 0x99, number: note)
    }
}

package enum SeratoProfile {
    package static let actions: [SeratoAction] = makeActions()
    static let byNote = Dictionary(uniqueKeysWithValues: actions.map { ($0.note, $0) })

    package static func action(for note: UInt8) -> SeratoAction? { byNote[note] }

    package static func makeLayout() -> PadLayout {
        var layer = PadLayout.emptyLayer(name: "Основной")
        layer.bindings[19] = .deleteCue
        for deck in 0..<2 {
            for slot in 0..<8 {
                let position = (slot / 4) * 8 + deck * 4 + slot % 4
                layer.bindings[PadLayout.gridNotes[position]] = .serato(UInt8(deck * 8 + slot))
            }
            for position in 0..<8 {
                let pad = (position / 4 + 4) * 8 + deck * 4 + position % 4
                layer.bindings[PadLayout.gridNotes[pad]] = .serato(UInt8(16 + deck * 8 + position))
            }
            for offset in 0..<2 {
                layer.bindings[PadLayout.gridNotes[48 + deck * 4 + offset]] = .serato(UInt8(32 + deck * 2 + offset))
            }
        }
        return PadLayout(layers: [layer], activeID: layer.id)
    }

    package static func xml() -> String {
        var rows = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<midi>"]
        for action in actions {
            rows.append(control(channel: 9, action: action, element: action.element, feedback: action.feedbackElement,
                                toggle: action.toggle, staticValue: action.staticValue))
            if action.deleteCommand != nil {
                rows.append(control(channel: 10, action: action, element: "cue_point_delete", feedback: nil,
                                    toggle: false, staticValue: nil))
            }
        }
        return (rows + ["</midi>", ""]).joined(separator: "\n")
    }

    private static func control(channel: Int, action: SeratoAction, element: String, feedback: String?,
                                toggle: Bool, staticValue: Int?) -> String {
        let attributes = "deck_set=\"Default\" deck_id=\"\(action.deck)\" slot_id=\"\(action.slot)\""
        let translation: String
        if let staticValue {
            translation = "action_on=\"press\" behaviour=\"static\" static_value=\"\(staticValue)\""
        } else {
            translation = toggle ? "action_on=\"press\" behaviour=\"toggle\"" : "action_on=\"any\" behaviour=\"explicit\""
        }
        var rows = [
            "  <control channel=\"\(channel)\" event_type=\"Note On\" control=\"\(action.note)\">",
            "    <userio event=\"click\"><\(element) \(attributes)><translation \(translation)/></\(element)></userio>",
        ]
        if let feedback {
            rows.append("""
                <userio event="output"><\(feedback) \(attributes)><translation action_on="any">
                  <alias name="on" value="127"/><alias name="off" value="0"/>
                </translation></\(feedback)></userio>
            """)
        }
        rows.append("  </control>")
        return rows.joined(separator: "\n")
    }

    private static func makeActions() -> [SeratoAction] {
        var result = [SeratoAction]()
        func add(_ element: String, _ title: String, _ short: String, category: String, deck: Int,
                 slot: Int = 0, kind: SeratoAction.Kind = .control, feedback: String? = nil,
                 toggle: Bool = false, staticValue: Int? = nil, deckSpecific: Bool = true) {
            result.append(SeratoAction(note: UInt8(result.count), title: deckSpecific ? "\(title) · Дека \(deck + 1)" : title,
                                       short: short, category: category, kind: kind, element: element,
                                       feedbackElement: feedback, deck: deck, slot: slot, toggle: toggle, staticValue: staticValue))
        }

        for deck in 0..<2 {
            for slot in 0..<8 {
                add("cue_point", "Hot Cue \(slot + 1)", "\(deck + 1)·\(slot + 1)", category: "Hot Cue", deck: deck,
                    slot: slot, kind: .cue, feedback: "cue_point_set")
            }
        }

        let stems = [("Vocal", "Voc"), ("Melody", "Mel"), ("Bass", "Bass"), ("Drums", "Dr")]
        for deck in 0..<2 {
            for fx in [false, true] {
                for (slot, stem) in stems.enumerated() {
                    let element = fx ? "stem_fx" : "stem"
                    add(element, "\(fx ? "Stem FX" : "Stem") \(stem.0)", fx ? "FX \(stem.1)" : stem.1,
                        category: "Стемы", deck: deck, slot: slot, kind: .stem(slot), feedback: element, toggle: true)
                }
            }
        }
        for deck in 0..<2 {
            for up in [true, false] {
                add("key_sync_adjust", up ? "+1 полутон" : "−1 полутон", up ? "+1" : "−1",
                    category: "Тональность", deck: deck, kind: .key(up), staticValue: up ? 1 : -1)
            }
        }

        let deckControls: [(element: String, title: String, short: String, category: String, toggle: Bool)] = [
            ("play", "Play / Pause", "Play", "Плеер", true),
            ("sync", "Beat Sync", "Sync", "Плеер", true),
            ("sync_off", "Выключить Sync", "Sync−", "Плеер", false),
            ("keylock", "Key Lock", "Lock", "Тональность", true),
            ("slip_mode", "Slip", "Slip", "Плеер", true),
            ("quantize", "Quantize", "Quant", "Плеер", true),
            ("load_track", "Загрузить трек", "Load", "Библиотека", false),
            ("previous_track", "Предыдущий трек", "Prev", "Плеер", false),
            ("next_track", "Следующий трек", "Next", "Плеер", false),
            ("instant_double", "Instant Double", "×2", "Библиотека", false),
            ("censor", "Censor", "Cens", "Плеер", false),
            ("loop_in", "Начало петли", "In", "Петли", false),
            ("loop_out", "Конец петли", "Out", "Петли", false),
            ("reloop", "Reloop / Exit", "Loop", "Петли", true),
            ("loop_length_half", "Уменьшить петлю вдвое", "½", "Петли", false),
            ("loop_length_double", "Удвоить петлю", "×2", "Петли", false),
            ("auto_loop_enable", "Auto Loop", "Auto", "Петли", true),
            ("auto_loop_save", "Сохранить петлю", "Save", "Петли", false),
            ("beat_jump_backward", "Beat Jump назад", "Jump−", "Петли", false),
            ("beat_jump_forward", "Beat Jump вперёд", "Jump+", "Петли", false),
        ]
        for item in deckControls {
            for deck in 0..<2 {
                add(item.element, item.title, item.short, category: item.category, deck: deck,
                    feedback: item.toggle ? item.element : nil, toggle: item.toggle)
            }
        }
        for unit in 0..<2 {
            for slot in 0..<3 {
                add("effect_level_1_slot_enable", "FX \(unit + 1).\(slot + 1)", "FX\(unit + 1).\(slot + 1)",
                    category: "Эффекты", deck: unit, slot: slot, feedback: "effect_level_1_slot_enable",
                    toggle: true, deckSpecific: false)
            }
        }
        for slot in 0..<8 {
            add("sample_player_slot_play", "Сэмплер · Слот \(slot + 1)", "S\(slot + 1)", category: "Сэмплер",
                deck: 0, slot: slot, deckSpecific: false)
        }
        add("add_song_to_prepare_crate", "Добавить трек в Prepare", "Prep", category: "Библиотека", deck: 0, deckSpecific: false)
        return result
    }
}
