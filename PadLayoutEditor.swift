import AppKit

final class PadLayoutEditor: NSObject {
    private let window: NSWindow
    private let apply: (PadLayout) -> Void
    private let catalog: [RekordboxPadAction]
    private var draft: PadLayout
    private var layerID: UUID
    private var layerIndex: Int { draft.layers.firstIndex { $0.id == layerID } ?? 0 }
    private var selection: UInt8?
    private var moveSource: UInt8?
    private lazy var surface = LaunchpadSurface(target: self, action: #selector(selectPad(_:)))
    private let layers = NSPopUpButton()
    private let active = NSButton(checkboxWithTitle: "Активный слой", target: nil, action: nil)
    private let layerName = NSTextField()
    private let assignmentLabel = NSTextField(wrappingLabelWithString: "")
    private let positionLabel = NSTextField(labelWithString: "")
    private lazy var assign = NSButton(title: "Выбрать действие…", target: self, action: #selector(showActions(_:)))
    private lazy var clear = NSButton(title: "Убрать действие", target: self, action: #selector(clearAction))
    private lazy var move = NSButton(title: "Переместить…", target: self, action: #selector(moveAction))
    private lazy var remove = NSButton(title: "Удалить", target: self, action: #selector(removeLayer))
    private var actionChoices = [PadAction]()

    init(layout: PadLayout, catalog: [RekordboxPadAction], apply: @escaping (PadLayout) -> Void) {
        draft = layout
        layerID = layout.activeID
        self.catalog = catalog
        self.apply = apply
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 838, height: 616),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Раскладка Launchpad Mini MK3"
        window.isReleasedWhenClosed = false
        buildContent()
        refresh()
    }

    func show(layout: PadLayout) {
        if !window.isVisible {
            draft = layout
            layerID = draft.activeID
            selection = nil
            moveSource = nil
            refresh()
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func activeLayerChanged(from previous: UUID, to current: UUID) {
        guard window.isVisible, draft.activeID == previous,
              draft.layers.contains(where: { $0.id == current }) else { return }
        draft.activeID = current
        refresh()
    }

    private func buildContent() {
        layers.target = self
        layers.action = #selector(selectLayer)
        layerName.placeholderString = "Название слоя"
        layerName.delegate = self
        active.target = self
        active.action = #selector(activateLayer)

        let layerActions = NSStackView(views: [
            NSButton(title: "+", target: self, action: #selector(addLayer)),
            NSButton(title: "Копировать", target: self, action: #selector(duplicateLayer)),
            remove,
        ])
        layerActions.spacing = 6
        layerActions.views.first?.setAccessibilityLabel("Добавить слой")

        let layerHeading = heading("Слои")
        let padHeading = heading("Назначение кнопки")
        positionLabel.textColor = .secondaryLabelColor
        assignmentLabel.font = .systemFont(ofSize: 13, weight: .medium)
        let divider = NSBox()
        divider.boxType = .separator
        let sidebar = NSStackView(views: [
            layerHeading, layers, layerActions, layerName, active, divider,
            padHeading, positionLabel, assignmentLabel, assign, move, clear,
        ])
        sidebar.orientation = .vertical
        sidebar.alignment = .leading
        sidebar.spacing = 12
        sidebar.setCustomSpacing(19, after: divider)

        let reset = NSButton(title: "Стандартная раскладка", target: self, action: #selector(resetLayer))
        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancelChanges))
        cancel.keyEquivalent = "\u{1B}"
        let save = NSButton(title: "Применить", target: self, action: #selector(applyChanges))
        save.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [reset, spacer, cancel, save])
        footer.spacing = 10

        guard let root = window.contentView else { return }
        for view in [surface, sidebar, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            surface.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            surface.widthAnchor.constraint(equalToConstant: 524),
            surface.heightAnchor.constraint(equalToConstant: 532),
            sidebar.topAnchor.constraint(equalTo: surface.topAnchor, constant: 8),
            sidebar.leadingAnchor.constraint(equalTo: surface.trailingAnchor, constant: 24),
            sidebar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            layers.widthAnchor.constraint(equalTo: sidebar.widthAnchor),
            layerName.widthAnchor.constraint(equalTo: sidebar.widthAnchor),
            divider.widthAnchor.constraint(equalTo: sidebar.widthAnchor),
            assignmentLabel.widthAnchor.constraint(equalTo: sidebar.widthAnchor),
            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -15),
        ])
    }

    private func heading(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 16, weight: .semibold)
        return label
    }

    @objc private func selectPad(_ sender: NSButton) {
        let pad = UInt8(sender.tag)
        if let source = moveSource, source != pad {
            let from = draft.layers[layerIndex].bindings[source]
            let to = draft.layers[layerIndex].bindings[pad]
            draft.layers[layerIndex].bindings[pad] = from
            draft.layers[layerIndex].bindings[source] = to
        }
        selection = pad
        moveSource = nil
        refreshPadControls()
    }

    @objc private func selectLayer() {
        layerID = draft.layers[layers.indexOfSelectedItem].id
        moveSource = nil
        refresh()
    }

    @objc private func activateLayer() {
        draft.activeID = layerID
        refresh()
    }

    @objc private func addLayer() {
        let layer = PadLayout.emptyLayer(name: "Слой \(draft.layers.count + 1)")
        draft.layers.append(layer)
        layerID = layer.id
        moveSource = nil
        refresh()
    }

    @objc private func duplicateLayer() {
        var copy = draft.layers[layerIndex]
        copy.id = UUID()
        copy.name += " · копия"
        draft.layers.insert(copy, at: layerIndex + 1)
        layerID = copy.id
        moveSource = nil
        refresh()
    }

    @objc private func removeLayer() {
        guard draft.layers.count > 1 else { return }
        draft.layers.remove(at: layerIndex)
        for index in draft.layers.indices {
            draft.layers[index].bindings = draft.layers[index].bindings.filter { $0.value != .layer(layerID) }
        }
        if draft.activeID == layerID { draft.activeID = draft.layers[0].id }
        layerID = draft.activeID
        moveSource = nil
        refresh()
    }

    @objc private func resetLayer() {
        draft.layers[layerIndex].bindings = PadLayout.standard(legacy: nil).activeLayer.bindings
        moveSource = nil
        refresh()
    }

    @objc private func clearAction() { setAction(nil) }

    @objc private func moveAction() {
        moveSource = moveSource == nil ? selection : nil
        refreshPadControls()
    }

    @objc private func cancelChanges() { window.close() }

    @objc private func applyChanges() {
        apply(draft)
        window.close()
    }

    @objc private func showActions(_ sender: NSButton) {
        actionChoices.removeAll()
        let menu = NSMenu()
        let bridge = submenu("Управление Launchpad", in: menu)
        add(.deleteCue, title: "Удерживать для удаления Hot Cue", to: bridge)
        add(.previousLayer, title: "Предыдущий слой", to: bridge)
        add(.nextLayer, title: "Следующий слой", to: bridge)
        if draft.layers.count > 1 {
            let direct = submenu("Перейти на слой", in: bridge)
            for layer in draft.layers where layer.id != layerID {
                add(.layer(layer.id), title: layer.name, to: direct)
            }
        }
        for deck in 0..<2 {
            let cues = submenu("Hot Cue · Дека \(deck + 1)", in: menu)
            for index in 1...16 {
                let slot = deck * 16 + index
                add(.standard(slot), title: "Hot Cue \(PadLayout.label(forSlot: slot).dropFirst())", to: cues)
            }
        }
        let stems = submenu("Стемы и Stem FX", in: menu)
        for slot in (PadLayout.cueCount + 1)...PadLayout.keyOffset {
            add(.standard(slot), title: describe(.standard(slot)).title, to: stems)
        }
        let keys = submenu("Тональность ±1", in: menu)
        for slot in (PadLayout.keyOffset + 1)...PadLayout.standardActionCount {
            add(.standard(slot), title: describe(.standard(slot)).title, to: keys)
        }
        var categories = Set<String>()
        for category in catalog.map(\.category) where categories.insert(category).inserted {
            let group = submenu(category, in: menu)
            for action in catalog where action.category == category {
                add(.rekordbox(action.command), title: action.title, to: group)
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Своё MIDI-действие…", action: #selector(customAction), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: sender)
    }

    private func submenu(_ title: String, in menu: NSMenu) -> NSMenu {
        let item = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let nested = NSMenu(title: title)
        item.submenu = nested
        return nested
    }

    private func add(_ action: PadAction, title: String, to menu: NSMenu) {
        let item = menu.addItem(withTitle: title, action: #selector(chooseAction(_:)), keyEquivalent: "")
        item.target = self
        item.tag = actionChoices.count
        actionChoices.append(action)
    }

    @objc private func chooseAction(_ item: NSMenuItem) { setAction(actionChoices[item.tag]) }

    @objc private func customAction() {
        guard let selection else { return }
        let alert = NSAlert()
        alert.messageText = "Своё MIDI-действие"
        alert.informativeText = "Введите код канала 16 (9F00–9F7F для Note или BF00–BF7F для CC). Затем назначьте его через MIDI Learn в rekordbox."
        alert.addButton(withTitle: "Назначить")
        alert.addButton(withTitle: "Отмена")
        let name = NSTextField(frame: NSRect(x: 0, y: 31, width: 285, height: 23))
        name.placeholderString = "Название действия"
        let code = NSTextField(frame: NSRect(x: 0, y: 0, width: 285, height: 23))
        code.placeholderString = "Например 9F01"
        if case let .custom(command, title) = draft.layers[layerIndex].bindings[selection] {
            code.stringValue = command.hex
            name.stringValue = title
        }
        let fields = NSView(frame: NSRect(x: 0, y: 0, width: 285, height: 54))
        fields.addSubview(name)
        fields.addSubview(code)
        alert.accessoryView = fields
        while alert.runModal() == .alertFirstButtonReturn {
            if let command = PadMIDI(hex: code.stringValue.trimmingCharacters(in: .whitespaces)),
               command.status & 0x0F == 0x0F {
                let title = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                setAction(.custom(command, title.isEmpty ? command.hex : title))
                return
            }
            alert.informativeText = "Введите четыре знака HEX в диапазоне 9F00–9F7F или BF00–BF7F."
        }
    }

    private func setAction(_ action: PadAction?) {
        guard let selection else { return }
        draft.layers[layerIndex].bindings[selection] = action
        moveSource = nil
        refreshPadControls()
    }

    private func refresh() {
        layers.removeAllItems()
        for (index, layer) in draft.layers.enumerated() {
            layers.addItem(withTitle: "\(index + 1). \(layer.name)")
        }
        layers.selectItem(at: layerIndex)
        layerName.stringValue = draft.layers[layerIndex].name
        active.state = draft.activeID == layerID ? .on : .off
        active.isEnabled = draft.activeID != layerID
        remove.isEnabled = draft.layers.count > 1
        refreshPadControls()
    }

    private func refreshPadControls() {
        let bindings = draft.layers[layerIndex].bindings
        for (pad, button) in surface.buttons {
            let info = bindings[pad].map(describe)
            button.title = info?.short ?? ""
            button.tint = info?.color
            button.state = selection == pad ? .on : .off
            let label = "\(button.position) · \(info?.title ?? "Без действия")"
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.needsDisplay = true
        }
        positionLabel.stringValue = selection.flatMap { surface.buttons[$0]?.position } ?? ""
        let selected = selection.flatMap { bindings[$0] }
        assignmentLabel.stringValue = moveSource != nil ? "Выбери другую кнопку для переноса или обмена." :
            selected.map(describe)?.title ?? (selection == nil ? "Выбери кнопку на Launchpad." : "Без действия")
        assign.isEnabled = selection != nil
        clear.isEnabled = selected != nil
        move.isEnabled = selected != nil
        move.title = moveSource == nil ? "Переместить…" : "Отменить перенос"
    }

    private func describe(_ action: PadAction) -> (title: String, short: String, color: NSColor) {
        switch action {
        case let .standard(slot):
            guard (1...PadLayout.standardActionCount).contains(slot) else { return ("Без действия", "", .gray) }
            let short = PadLayout.label(forSlot: slot)
            if slot <= PadLayout.cueCount {
                return ("Hot Cue \(short.dropFirst()) · Дека \(short.prefix(1))", short, .systemTeal)
            }
            if slot > PadLayout.keyOffset {
                let key = KeyPad.all[slot - PadLayout.keyOffset - 1]
                return ("\(key.up ? "+1" : "−1") полутон · Дека \(key.deck)", short, key.up ? .systemOrange : .systemPurple)
            }
            let stem = StemPad.all[slot - PadLayout.cueCount - 1]
            let colors: [NSColor] = [.systemGreen, .systemRed, .systemBlue]
            return ("\(stem.fx ? "Stem FX" : "Stem") \(stem.part.shortName) · Дека \(stem.deck)", short, colors[stem.part.rawValue])
        case let .rekordbox(code):
            let title = catalog.first { $0.command == code }?.title ?? code.hex
            let label = title.components(separatedBy: " · ").first ?? title
            return (title, String(label.prefix(5)), .systemBlue)
        case let .custom(code, title):
            return ("\(title) · MIDI \(code.hex)", String(title.prefix(5)), .systemIndigo)
        case .deleteCue: return ("Удерживать для удаления Hot Cue", "DEL", .systemRed)
        case .previousLayer: return ("Предыдущий слой", "◀", .systemTeal)
        case .nextLayer: return ("Следующий слой", "▶", .systemTeal)
        case let .layer(id):
            let index = draft.layers.firstIndex { $0.id == id }
            return ("Слой · \(index.map { draft.layers[$0].name } ?? "")", index.map { "L\($0 + 1)" } ?? "–", .systemTeal)
        }
    }
}

extension PadLayoutEditor: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        let name = layerName.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.layers[layerIndex].name = name.isEmpty ? "Слой \(layerIndex + 1)" : name
        layers.selectedItem?.title = "\(layerIndex + 1). \(draft.layers[layerIndex].name)"
        refreshPadControls()
    }
}
