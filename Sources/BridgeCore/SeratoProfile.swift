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

    package let id: UInt8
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
    let behaviour: String
    let staticValue: String?

    var command: PadMIDI {
        // Keep the original assignments on channel 9 and reserve channel 10 for cue deletion.
        PadMIDI(status: id < 128 ? 0x98 : 0x9A, number: id & 0x7F)!
    }
    var deleteCommand: PadMIDI? {
        guard case .cue = kind else { return nil }
        return PadMIDI(status: 0x99, number: command.number)
    }
}

package enum SeratoProfile {
    package static let actions: [SeratoAction] = makeActions()
    private static let byID = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0) })

    package static func action(for id: UInt8) -> SeratoAction? { byID[id] }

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
            rows.append(control(command: action.command, action: action, element: action.element, feedback: action.feedbackElement,
                                behaviour: action.behaviour, staticValue: action.staticValue))
            if let delete = action.deleteCommand {
                rows.append(control(command: delete, action: action, element: "cue_point_delete", feedback: nil,
                                    behaviour: "explicit", staticValue: nil))
            }
        }
        return (rows + ["</midi>", ""]).joined(separator: "\n")
    }

    private static func control(command: PadMIDI, action: SeratoAction, element: String, feedback: String?,
                                behaviour: String, staticValue: String?) -> String {
        let deck = "deck_set=\"\(action.deckSet)\" deck_id=\"\(action.deck)\""
        let attributes = deck + " slot_id=\"\(action.slot)\""
        let trigger = "action_on=\"\(action.actionOn)\""
        let translation: String
        if let staticValue {
            translation = trigger + " behaviour=\"static\" static_value=\"\(staticValue)\""
        } else {
            translation = trigger + " behaviour=\"\(behaviour)\""
        }
        var rows = [
            "  <control channel=\"\(Int(command.status & 0x0F) + 1)\" event_type=\"Note On\" control=\"\(command.number)\">",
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
                 actionOn: String? = nil, behaviour: String? = nil) {
            let trigger = actionOn ?? (toggle || staticValue != nil ? "press" : "any")
            result.append(SeratoAction(id: note ?? UInt8(result.count),
                                       title: deckSpecific ? "\(title) · Дека \(deck + 1)" : title,
                                       short: short, category: category, kind: kind, element: element,
                                       feedbackElement: feedback, deck: deck, slot: slot, deckSet: deckSet,
                                       feedbackSlot: feedbackSlot, actionOn: trigger,
                                       behaviour: behaviour ?? (toggle ? "toggle" : "explicit"), staticValue: staticValue))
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
        let deckButtons: [(id: UInt8, element: String, title: String, short: String, category: String, feedback: Bool)] = [
            (100, "fast_forward", "Перемотка вперёд", "Fwd", "Плеер", false),
            (102, "mute", "Silent Cue", "Mute", "Плеер", true),
            (104, "auto_loop_roll", "Loop Roll", "Roll", "Петли", true),
            (112, "sync_off", "Выключить Sync", "Sync−", "Плеер", false),
            (114, "musical_key_sync", "Key Sync", "KeySync", "Тональность", true),
            (116, "loop_in", "Loop In", "In", "Петли", true),
            (118, "loop_out", "Loop Out", "Out", "Петли", true),
            (120, "reloop", "Перезапустить петлю", "Reloop", "Петли", true),
            (122, "loop", "Включить / выключить петлю", "Loop", "Петли", true),
            (124, "loop_length_half", "Уменьшить петлю вдвое", "½", "Петли", false),
            (126, "loop_length_double", "Удвоить петлю", "×2", "Петли", false),
        ]
        for deck in 0..<2 {
            let offset = UInt8(deck)
            for button in deckButtons {
                let toggle = button.element == "mute" || button.element == "musical_key_sync"
                let hold = ["fast_forward", "auto_loop_roll", "sync_off"].contains(button.element)
                add(button.element, button.title, button.short, category: button.category, deck: deck,
                    feedback: button.feedback ? button.element : nil, toggle: toggle, note: button.id + offset,
                    actionOn: hold ? "any" : "press")
            }
            add("cue_point_set", "Поставить Hot Cue в следующий слот", "SetCue", category: "Hot Cue",
                deck: deck, slot: -1, note: 110 + offset, actionOn: "press")
            for (i, title) in ["1/2", "1", "2", "4"].enumerated() {
                add("auto_loop_specific_length", "Auto Loop · \(title) бит", "L\(title)", category: "Петли",
                    deck: deck, slot: 4 + i, feedback: "auto_loop_specific_length",
                    note: UInt8(128 + i * 2) + offset)
            }
            for (i, title) in ["1", "2", "4", "8"].enumerated() {
                add("beat_jump_step", "Размер Beat Jump · \(title) бит", "J\(title)", category: "Петли",
                    deck: deck, slot: 5 + i, feedback: "beat_jump_step",
                    note: UInt8(136 + i * 2) + offset, actionOn: "press")
            }
            for (direction, label) in ["Влево", "Вправо"].enumerated() {
                let side = UInt8(direction * 2) + offset
                let arrow = direction == 0 ? "←" : "→"
                add("shift_loop", "Сдвиг петли · \(label)", "Loop\(arrow)", category: "Петли", deck: deck,
                    slot: direction, note: 106 + side, actionOn: "press")
                add("shift_auto_loop_range", "Диапазон Auto Loop · \(label)", "L\(arrow)", category: "Петли", deck: deck,
                    slot: direction + 1, note: 144 + side, actionOn: "press")
                add("beat_jump_shift_range", "Диапазон Beat Jump · \(label)", "J\(arrow)", category: "Петли", deck: deck,
                    slot: direction + 1, note: 148 + side, actionOn: "press")
            }
        }

        for slot in 0..<8 {
            let offset = UInt8(slot)
            let label = "Слот \(slot + 1)"
            add("sample_player_slot_stop", "Остановить сэмпл · \(label)", "Stop\(slot + 1)", category: "Сэмплер",
                deck: slot, feedback: "sample_player_slot_play", staticValue: "Stop", deckSpecific: false,
                note: 152 + offset, deckSet: "Sample Player", feedbackSlot: 1)
            add("sample_player_slot_loop", "Повтор сэмпла · \(label)", "Loop\(slot + 1)", category: "Сэмплер",
                deck: slot, feedback: "sample_player_slot_loop", toggle: true, deckSpecific: false,
                note: 160 + offset, deckSet: "Sample Player")
            add("sample_player_slot_play_mode", "Режим воспроизведения · \(label)", "Mode\(slot + 1)", category: "Сэмплер",
                deck: slot, toggle: true, deckSpecific: false, note: 168 + offset, deckSet: "Sample Player")
            add("sync", "Синхронизировать сэмпл · \(label)", "Sync\(slot + 1)", category: "Сэмплер",
                deck: slot, feedback: "sync", deckSpecific: false, note: 176 + offset, deckSet: "Sample Player")
            add("sync_off", "Выключить Sync · \(label)", "Off\(slot + 1)", category: "Сэмплер",
                deck: slot, deckSpecific: false, note: 184 + offset, deckSet: "Sample Player")
        }
        for (i, bank) in ["A", "B", "C", "D"].enumerated() {
            add("sample_player_bank_select", "Банк сэмплера \(bank)", "Bank\(bank)", category: "Сэмплер", deck: 0,
                staticValue: "Bank \(bank)", deckSpecific: false, note: UInt8(192 + i), actionOn: "any")
            add("select_favorite_fx_bank", "Банк FX \(bank)", "FX\(bank)", category: "Эффекты", deck: 0,
                staticValue: bank, deckSpecific: false, note: UInt8(200 + i), deckSet: "DJ Effects")
        }
        for (i, output) in ["1", "2", "M"].enumerated() {
            add("sample_player_master_output_select", "Выход сэмплера \(output)", "Out\(output)",
                category: "Сэмплер", deck: 0, staticValue: "Sample Player Output \(output)", deckSpecific: false,
                note: UInt8(196 + i), actionOn: "any")
            for unit in 0..<2 {
                let bus = i == 2 ? 0 : i + 1
                add("effect_bank_channel_assign", "FX \(unit + 1) → \(output)", "FX→\(output)",
                    category: "Эффекты", deck: unit, slot: bus, feedback: "effect_bank_channel_assign",
                    deckSpecific: false, note: UInt8(208 + unit * 3 + i), deckSet: "DJ Effects",
                    actionOn: "press", behaviour: "multi_toggle")
            }
        }
        add("sample_player_mute", "Выключить / включить сэмплер", "S Mute", category: "Сэмплер", deck: 0,
            feedback: "sample_player_mute", toggle: true, deckSpecific: false, note: 199)

        for (i, effect) in ["Filter", "Dub Echo", "Reverb", "Noise"].enumerated() {
            add("channel_effects_select", "Channel FX · \(effect)", effect, category: "Эффекты", deck: 0,
                slot: i, feedback: "channel_effects_select", toggle: true, deckSpecific: false, note: UInt8(204 + i))
        }
        for unit in 0..<2 {
            for (i, direction) in ["decrement", "increment"].enumerated() {
                let sign = i == 0 ? "−" : "+"
                add("effect_bank_beats_multiplier_directed_control", "FX \(unit + 1) · длительность \(sign)", "FX\(sign)",
                    category: "Эффекты", deck: unit, slot: i, deckSpecific: false, note: UInt8(214 + unit * 2 + i),
                    deckSet: "DJ Effects", actionOn: "press", behaviour: direction)
            }
            add("effect_bank_tap_tempo", "FX \(unit + 1) · Tap Tempo", "Tap", category: "Эффекты",
                deck: unit, deckSpecific: false, note: UInt8(218 + unit * 2), deckSet: "DJ Effects")
            add("effect_bank_tap_tempo", "FX \(unit + 1) · сброс темпа", "Reset", category: "Эффекты",
                deck: unit, staticValue: "Clear", deckSpecific: false, note: UInt8(219 + unit * 2), deckSet: "DJ Effects")
        }

        let browserButtons: [(String, String, String, String)] = [
            ("tab_library", "Фокус библиотеки", "Tab", "TAB"),
            ("toggle_library_mode", "Вид библиотеки", "View", "toggle_library"),
            ("active_deck_toggle", "Переключить активную деку", "Deck", "on"),
            ("widget_cycle", "Следующая панель", "Panel", "Forward"),
            ("undo_load_track", "Отменить загрузку трека", "Undo", "on"),
        ]
        for (index, item) in browserButtons.enumerated() {
            add(item.0, item.1, item.2, category: "Библиотека", deck: 0, staticValue: item.3,
                deckSpecific: false, note: UInt8(222 + index))
        }
        return result
    }
}
