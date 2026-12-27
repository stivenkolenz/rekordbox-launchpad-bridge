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
    let deckSet: String
    let feedbackSlot: Int?
    let actionOn: String
    let toggle: Bool
    let staticValue: String?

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
        var rows = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<midi app=\" 5.2.0.646\">"]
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
                                toggle: Bool, staticValue: String?) -> String {
        let deck = "deck_set=\"\(action.deckSet)\" deck_id=\"\(action.deck)\""
        let attributes = deck + " slot_id=\"\(action.slot)\""
        let trigger = "action_on=\"\(action.actionOn)\""
        let translation: String
        if let staticValue {
            translation = trigger + " behaviour=\"static\" static_value=\"\(staticValue)\""
        } else {
            translation = trigger + " behaviour=\"\(toggle ? "toggle" : "explicit")\""
        }
        var rows = [
            "  <control channel=\"\(channel)\" event_type=\"Note On\" control=\"\(action.note)\">",
            "    <userio event=\"click\"><\(element) \(attributes)><translation \(translation)/></\(element)></userio>",
        ]
        if let feedback {
            let feedbackAttributes = deck + " slot_id=\"\(action.feedbackSlot ?? action.slot)\""
            rows.append("""
                <userio event="output"><\(feedback) \(feedbackAttributes)><translation action_on="any">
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
                 toggle: Bool = false, staticValue: String? = nil, deckSpecific: Bool = true,
                 note: UInt8? = nil, deckSet: String = "Default", feedbackSlot: Int? = nil,
                 actionOn: String? = nil) {
            let trigger = actionOn ?? (toggle || staticValue != nil ? "press" : "any")
            result.append(SeratoAction(note: note ?? UInt8(result.count),
                                       title: deckSpecific ? "\(title) · Дека \(deck + 1)" : title,
                                       short: short, category: category, kind: kind, element: element,
                                       feedbackElement: feedback, deck: deck, slot: slot, deckSet: deckSet,
                                       feedbackSlot: feedbackSlot, actionOn: trigger,
                                       toggle: toggle, staticValue: staticValue))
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
                    let element = fx ? "codfather_fx" : "codfather_st"
                    add(element, "\(fx ? "Stem FX" : "Stem") \(stem.0)", fx ? "FX \(stem.1)" : stem.1,
                        category: "Стемы", deck: deck, slot: slot, kind: .stem(slot), feedback: element, toggle: true)
                }
            }
        }
        for deck in 0..<2 {
            for up in [true, false] {
                add("key_shift", up ? "+1 полутон" : "−1 полутон", up ? "+1" : "−1",
                    category: "Тональность", deck: deck, kind: .key(up), staticValue: up ? "Up" : "Down")
            }
        }

        for deck in 0..<2 {
            let offset = UInt8(deck)
            add("play", "Play / Pause", "Play", category: "Плеер", deck: deck, feedback: "play", toggle: true,
                note: 36 + offset)
            add("sync", "Beat Sync", "Sync", category: "Плеер", deck: deck, feedback: "sync", note: 38 + offset)
            add("load_track", "Загрузить трек", "Load", category: "Библиотека", deck: deck,
                note: 48 + offset, actionOn: "press")
            add("next_track", "Следующий трек", "Next", category: "Плеер", deck: deck, note: 52 + offset, actionOn: "press")
            add("instant_double", "Instant Double", "×2", category: "Библиотека", deck: deck,
                note: 54 + offset, actionOn: "press")
            add("auto_loop_enable", "Auto Loop", "Auto", category: "Петли", deck: deck,
                feedback: "auto_loop_enable", toggle: true, note: 68 + offset)
            add("beat_jump", "Beat Jump назад", "Jump−", category: "Петли", deck: deck, staticValue: "backward",
                note: 72 + offset)
            add("beat_jump", "Beat Jump вперёд", "Jump+", category: "Петли", deck: deck, staticValue: "forward",
                note: 74 + offset)
            add("cue", "Временная точка Cue", "Cue", category: "Плеер", deck: deck, note: 91 + offset)
            add("rewind", "Перемотка назад", "Rew", category: "Плеер", deck: deck, note: 93 + offset)
        }
        for unit in 0..<2 {
            for slot in 0..<3 {
                add("effect_level_1_slot_enable", "FX \(unit + 1).\(slot + 1)", "FX\(unit + 1).\(slot + 1)",
                    category: "Эффекты", deck: unit, slot: slot + 1, feedback: "effect_level_1_slot_enable",
                    toggle: true, deckSpecific: false, note: UInt8(76 + unit * 3 + slot), deckSet: "DJ Effects")
            }
        }
        for sample in 0..<8 {
            add("sample_player_slot_play", "Сэмплер · Слот \(sample + 1)", "S\(sample + 1)", category: "Сэмплер",
                deck: sample, feedback: "sample_player_slot_play", deckSpecific: false,
                note: UInt8(82 + sample), deckSet: "Sample Player", feedbackSlot: 1)
        }
        add("add_song_to_prepare_crate", "Добавить трек в Prepare", "Prep", category: "Библиотека", deck: 0,
            deckSpecific: false, note: 90, actionOn: "press")
        add("library_scroll", "Трек выше", "↑", category: "Библиотека", deck: 0, staticValue: "up",
            deckSpecific: false, note: 95, actionOn: "hold")
        add("library_scroll", "Трек ниже", "↓", category: "Библиотека", deck: 0, staticValue: "down",
            deckSpecific: false, note: 96, actionOn: "hold")
        add("library_scroll_horizontal", "Библиотека влево", "←", category: "Библиотека", deck: 0, staticValue: "left",
            deckSpecific: false, note: 97)
        add("library_scroll_horizontal", "Библиотека вправо", "→", category: "Библиотека", deck: 0, staticValue: "right",
            deckSpecific: false, note: 98)
        return result
    }
}
