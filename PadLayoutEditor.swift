import AppKit

final class PadLayoutEditor: NSObject {
    private let window: NSWindow
    private let apply: (PadLayout) -> Void
    private var draft: PadLayout
    private var selection: Int?
    private var buttons = [NSButton]()
    private let hint = NSTextField(labelWithString: "")

    init(layout: PadLayout, apply: @escaping (PadLayout) -> Void) {
        draft = layout
        self.apply = apply
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 465),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "Раскладка Launchpad"
        window.isReleasedWhenClosed = false
        buildContent()
        refresh()
    }

    func show(layout: PadLayout) {
        if !window.isVisible {
            draft = layout
            selection = nil
            refresh()
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func buildContent() {
        let description = NSTextField(labelWithString: "1 / 2 — дека     Voc / Inst / Dr — стемы     FX — общие эффекты")
        let grid = NSStackView()
        grid.orientation = .vertical
        grid.spacing = 4
        for row in 0..<8 {
            let strip = NSStackView()
            strip.orientation = .horizontal
            strip.spacing = 4
            for column in 0..<8 {
                let button = NSButton(title: "", target: self, action: #selector(selectPad(_:)))
                button.tag = row * 8 + column
                button.setButtonType(.pushOnPushOff)
                button.bezelStyle = .rounded
                button.widthAnchor.constraint(equalToConstant: 55).isActive = true
                button.heightAnchor.constraint(equalToConstant: 35).isActive = true
                strip.addArrangedSubview(button)
                buttons.append(button)
            }
            grid.addArrangedSubview(strip)
        }
        let reset = NSButton(title: "Сбросить", target: self, action: #selector(resetLayout))
        let cancel = NSButton(title: "Отмена", target: self, action: #selector(cancelChanges))
        cancel.keyEquivalent = "\u{1B}"
        let save = NSButton(title: "Применить", target: self, action: #selector(applyChanges))
        save.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actions = NSStackView(views: [reset, spacer, cancel, save])
        actions.orientation = .horizontal
        actions.spacing = 10
        hint.textColor = .secondaryLabelColor

        let content = NSStackView(views: [description, grid, hint, actions])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        guard let root = window.contentView else { return }
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            actions.widthAnchor.constraint(equalTo: content.widthAnchor),
        ])
    }

    @objc private func selectPad(_ sender: NSButton) {
        let position = sender.tag
        if let source = selection {
            if source != position {
                draft.move(from: source, to: position)
            }
            selection = nil
        } else if draft.cells[position] != 0 {
            selection = position
        }
        refresh()
    }

    @objc private func resetLayout() {
        draft = .standard
        selection = nil
        refresh()
    }

    @objc private func cancelChanges() {
        window.close()
    }

    @objc private func applyChanges() {
        apply(draft)
        window.close()
    }

    private func refresh() {
        for (index, button) in buttons.enumerated() {
            let slot = draft.cells[index]
            button.title = slot == 0 ? "·" : PadLayout.label(forSlot: slot)
            button.state = selection == index ? .on : .off
            let position = "строка \(index / 8 + 1), столбец \(index % 8 + 1)"
            button.setAccessibilityLabel(slot == 0 ? "Пусто, \(position)" : "\(button.title), \(position)")
        }
        hint.stringValue = selection == nil
            ? "Выбери назначенный пэд, затем выбери новое место."
            : "Выбери место. Если оно занято, пэды поменяются местами."
    }
}
