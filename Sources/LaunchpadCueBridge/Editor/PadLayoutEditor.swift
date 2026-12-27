import AppKit
import BridgeCore

final class PadLayoutEditor: NSObject {
    private let window: NSWindow
    private let apply: (PadLayout) -> Void
    private let catalog: [RekordboxPadAction]
    private let software: DJSoftware
    private let catalogView = ActionCatalogView()
    private var draft: LayoutDraft
    private lazy var surface = LaunchpadSurface(target: self, action: #selector(selectPad(_:)))
    private let layers = NSPopUpButton()
    private let active = NSButton(checkboxWithTitle: "Активный слой", target: nil, action: nil)
    private let layerName = NSTextField()
    private let assignmentLabel = NSTextField(wrappingLabelWithString: "")
    private let positionLabel = NSTextField(labelWithString: "")
    private lazy var clear = NSButton(title: "Убрать действие", target: self, action: #selector(clearAction))
    private lazy var move = NSButton(title: "Переместить…", target: self, action: #selector(moveAction))
    private lazy var remove = NSButton(title: "Удалить", target: self, action: #selector(removeLayer))

    init(layout: PadLayout, catalog: [RekordboxPadAction], software: DJSoftware = .rekordbox,
         apply: @escaping (PadLayout) -> Void) {
        draft = LayoutDraft(layout: layout)
        self.catalog = catalog
        self.software = software
        self.apply = apply
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1024, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Раскладка Launchpad Mini MK3 · \(software.title)"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 800, height: 500)
        buildContent()
        refresh()
        window.center()
        window.setFrameAutosaveName("Pad Layout Editor")
    }

    func show(layout: PadLayout) {
        if !window.isVisible {
            draft = LayoutDraft(layout: layout)
            refresh()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func activeLayerChanged(from previous: UUID, to current: UUID) {
        guard window.isVisible else { return }
        draft.followActiveLayer(from: previous, to: current)
        refresh()
    }

    private func buildContent() {
        layers.target = self
        layers.action = #selector(selectLayer)
        layerName.placeholderString = "Название слоя"
        layerName.delegate = self
        active.target = self
        active.action = #selector(activateLayer)

        let add = NSButton(title: "+", target: self, action: #selector(addLayer))
        add.setAccessibilityLabel("Добавить слой")
        let layerBar = NSStackView(views: [
            heading("Слои"), layers, add,
            NSButton(title: "Копировать", target: self, action: #selector(duplicateLayer)),
            remove, layerName, active,
        ])
        layerBar.spacing = 8

        positionLabel.textColor = .secondaryLabelColor
        assignmentLabel.font = .systemFont(ofSize: 13, weight: .medium)
        let selectionBar = NSStackView(views: [positionLabel, assignmentLabel, move, clear])
        selectionBar.spacing = 8

        catalogView.categoryChanged = { [weak self] in self?.refreshCatalog(resetScroll: true) }
        catalogView.choose = { [weak self] content in
            guard let self, let pad = draft.selection else { return }
            place(content, at: pad)
        }
        for (pad, button) in surface.buttons {
            button.dragContent = { [weak self] in
                guard let self, draft.layer.bindings[pad] != nil else { return nil }
                return .pad(pad, layer: draft.layer.id)
            }
            button.acceptsDrop = { [weak self] content in self?.accepts(content, at: pad) == true }
            button.performDrop = { [weak self] content in self?.place(content, at: pad) }
        }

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
        for view in [layerBar, surface, catalogView, selectionBar, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let preferredSurfaceWidth = surface.widthAnchor.constraint(equalTo: root.widthAnchor, multiplier: 0.54, constant: -24)
        // Prefer this split over view hugging, but let the pad surface shrink in a short window.
        preferredSurfaceWidth.priority = NSLayoutConstraint.Priority(rawValue: 251)
        NSLayoutConstraint.activate([
            layerBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            layerBar.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            layerBar.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -20),
            layers.widthAnchor.constraint(equalToConstant: 170),
            layerName.widthAnchor.constraint(equalToConstant: 172),
            surface.topAnchor.constraint(equalTo: layerBar.bottomAnchor, constant: 12),
            surface.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            preferredSurfaceWidth,
            surface.heightAnchor.constraint(equalTo: surface.widthAnchor, multiplier: LaunchpadSurface.aspectRatio),
            catalogView.topAnchor.constraint(equalTo: surface.topAnchor, constant: 3),
            catalogView.leadingAnchor.constraint(equalTo: surface.trailingAnchor, constant: 24),
            catalogView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            catalogView.widthAnchor.constraint(greaterThanOrEqualToConstant: catalogView.minimumWidth),
            catalogView.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),
            selectionBar.topAnchor.constraint(equalTo: surface.bottomAnchor, constant: 8),
            selectionBar.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            selectionBar.trailingAnchor.constraint(lessThanOrEqualTo: catalogView.trailingAnchor),
            footer.topAnchor.constraint(greaterThanOrEqualTo: selectionBar.bottomAnchor, constant: 12),
            footer.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: catalogView.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
    }

    private func heading(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 16, weight: .semibold)
        return label
    }

    @objc private func selectPad(_ sender: NSButton) {
        draft.selectPad(UInt8(sender.tag))
        refreshPadControls()
    }

    @objc private func selectLayer() {
        draft.selectLayer(at: layers.indexOfSelectedItem)
        refresh()
    }

    @objc private func activateLayer() {
        draft.activateLayer()
        refresh()
    }

    @objc private func addLayer() {
        draft.addLayer(named: "Слой \(draft.layout.layers.count + 1)")
        refresh()
    }

    @objc private func duplicateLayer() {
        draft.duplicateLayer(named: draft.layer.name + " · копия")
        refresh()
    }

    @objc private func removeLayer() {
        draft.removeLayer()
        refresh()
    }

    @objc private func resetLayer() {
        draft.resetLayer(to: software == .serato ? SeratoProfile.makeLayout() : .standard(legacy: nil))
        refresh()
    }

    @objc private func clearAction() { setAction(nil) }

    @objc private func moveAction() {
        draft.toggleMove()
        refreshPadControls()
    }

    @objc private func cancelChanges() { window.close() }

    @objc private func applyChanges() {
        apply(draft.layout)
        window.close()
    }

    private func accepts(_ content: LayoutDrag, at pad: UInt8) -> Bool {
        if case let .pad(source, layer) = content {
            return source != pad && layer == draft.layer.id && draft.layer.bindings[source] != nil
        }
        return true
    }

    private func place(_ content: LayoutDrag, at pad: UInt8) {
        guard accepts(content, at: pad) else { return }
        switch content {
        case let .pad(source, _):
            draft.moveAction(from: source, to: pad)
        case let .action(action):
            draft.assignAction(action, to: pad)
        case .customMIDI:
            if draft.moveSource != nil { draft.toggleMove() }
            draft.selectPad(pad)
            DispatchQueue.main.async { [weak self] in self?.customAction() }
        }
        refreshPadControls()
    }

    private func refreshCatalog(resetScroll: Bool = false) {
        let category = catalogView.category
        if software == .serato && category != .layers && category != .midi {
            let entries = SeratoProfile.actions.filter { $0.category == category.rawValue }.map {
                ActionCatalogView.Entry(title: $0.title, content: .action(.serato($0.id)))
            }
            catalogView.show(entries, resetScroll: resetScroll)
            return
        }
        let entries: [ActionCatalogView.Entry]
        switch category {
        case .cues:
            entries = standardEntries(1...PadLayout.cueCount)
        case .stems:
            entries = standardEntries((PadLayout.cueCount + 1)...PadLayout.keyOffset)
        case .keys:
            entries = standardEntries((PadLayout.keyOffset + 1)...PadLayout.standardActionCount) +
                rekordboxEntries(in: "Воспроизведение") { $0.hasPrefix("Key Sync") || $0.hasPrefix("Сброс тональности") }
        case .playback:
            entries = rekordboxEntries(in: "Воспроизведение") { !$0.hasPrefix("Key Sync") && !$0.hasPrefix("Сброс тональности") }
        case .loops:
            entries = rekordboxEntries(in: "Петли и переходы")
        case .library:
            entries = rekordboxEntries(in: "Библиотека")
        case .effects:
            entries = rekordboxEntries(in: "Эффекты")
        case .sampler:
            entries = rekordboxEntries(in: "Сэмплер и панели")
        case .layers:
            let actions: [PadAction] = [.deleteCue, .previousLayer, .nextLayer] +
                draft.layout.layers.filter { $0.id != draft.layer.id }.map { .layer($0.id) }
            entries = actions.map { .init(title: describe($0).title, content: .action($0)) }
        case .midi:
            let known = ["Воспроизведение", "Петли и переходы", "Библиотека", "Эффекты", "Сэмплер и панели"]
            entries = [.init(title: "Своё MIDI-действие…", content: .customMIDI)] +
                catalog.filter { software == .rekordbox && !known.contains($0.category) }.map {
                    .init(title: $0.title, content: .action(.rekordbox($0.command)))
                }
        }
        catalogView.show(entries, resetScroll: resetScroll)
    }

    private func standardEntries(_ slots: ClosedRange<Int>) -> [ActionCatalogView.Entry] {
        slots.map { slot in
            let action = PadAction.standard(slot)
            return .init(title: describe(action).title, content: .action(action))
        }
    }

    private func rekordboxEntries(in category: String, matching: (String) -> Bool = { _ in true }) -> [ActionCatalogView.Entry] {
        catalog.filter { $0.category == category && matching($0.title) }.map {
            .init(title: $0.title, content: .action(.rekordbox($0.command)))
        }
    }

    @objc private func customAction() {
        guard draft.selection != nil else { return }
        let alert = NSAlert()
        alert.messageText = "Своё MIDI-действие"
        alert.informativeText = "Введите код канала 16 (9F00–9F7F для Note или BF00–BF7F для CC). Затем назначьте его через MIDI Learn в \(software.title)."
        alert.addButton(withTitle: "Назначить")
        alert.addButton(withTitle: "Отмена")
        let name = NSTextField(frame: NSRect(x: 0, y: 31, width: 285, height: 23))
        name.placeholderString = "Название действия"
        let code = NSTextField(frame: NSRect(x: 0, y: 0, width: 285, height: 23))
        code.placeholderString = "Например 9F01"
        if case let .custom(command, title) = draft.selectedAction {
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
        draft.setAction(action)
        refreshPadControls()
    }

    private func refresh() {
        layers.removeAllItems()
        for (index, layer) in draft.layout.layers.enumerated() {
            layers.addItem(withTitle: "\(index + 1). \(layer.name)")
        }
        layers.selectItem(at: draft.layerIndex)
        layerName.stringValue = draft.layer.name
        active.state = draft.isActiveLayer ? .on : .off
        active.isEnabled = !draft.isActiveLayer
        remove.isEnabled = draft.layout.layers.count > 1
        refreshPadControls()
        refreshCatalog()
    }

    private func refreshPadControls() {
        let bindings = draft.layer.bindings
        for (pad, button) in surface.buttons {
            let info = bindings[pad].map(describe)
            button.title = info?.short ?? ""
            button.tint = info?.color
            button.state = draft.selection == pad ? .on : .off
            let label = "\(button.position) · \(info?.title ?? "Без действия")"
            button.toolTip = label
            button.setAccessibilityLabel(label)
            button.needsDisplay = true
        }
        positionLabel.stringValue = draft.selection.flatMap { surface.buttons[$0]?.position } ?? ""
        let selected = draft.selectedAction
        assignmentLabel.stringValue = draft.moveSource != nil ? "Выбери другую кнопку для переноса или обмена." :
            selected.map(describe)?.title ?? (draft.selection == nil ? "Выбери кнопку на Launchpad." : "Без действия")
        clear.isEnabled = selected != nil
        move.isEnabled = selected != nil
        move.title = draft.moveSource == nil ? "Переместить…" : "Отменить перенос"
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
        case let .serato(note):
            guard let entry = SeratoProfile.action(for: note) else { return ("Без действия", "", .gray) }
            let tint: NSColor
            switch entry.kind {
            case .cue: tint = .systemTeal
            case let .stem(part): tint = [NSColor.systemGreen, .systemOrange, .systemRed, .systemBlue][part]
            case let .key(up): tint = up ? .systemOrange : .systemPurple
            case .control: tint = .systemBlue
            }
            return (entry.title, entry.short, tint)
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
            let index = draft.layout.layers.firstIndex { $0.id == id }
            return ("Слой · \(index.map { draft.layout.layers[$0].name } ?? "")", index.map { "L\($0 + 1)" } ?? "–", .systemTeal)
        }
    }
}

extension PadLayoutEditor: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        let name = layerName.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = draft.layerIndex + 1
        draft.renameLayer(to: name.isEmpty ? "Слой \(number)" : name)
        layers.selectedItem?.title = "\(number). \(draft.layer.name)"
        refreshPadControls()
        if catalogView.category == .layers { refreshCatalog() }
    }
}
