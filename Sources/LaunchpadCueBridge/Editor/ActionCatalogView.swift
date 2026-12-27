import AppKit

enum ActionCategory: String, CaseIterable {
    case cues = "Hot Cue"
    case stems = "Стемы"
    case keys = "Тональность"
    case playback = "Плеер"
    case loops = "Петли"
    case library = "Библиотека"
    case effects = "Эффекты"
    case sampler = "Сэмплер"
    case layers = "Слои"
    case midi = "MIDI"
}

final class ActionCatalogView: NSView {
    struct Entry {
        let title: String
        let content: LayoutDrag
    }

    private static let tabs: [[ActionCategory]] = [
        [.cues, .stems, .keys, .playback, .loops],
        [.library, .effects, .sampler, .layers, .midi],
    ]
    private let scroll = NSScrollView()
    private let cards = CatalogRowsView()
    private(set) var category = ActionCategory.cues
    var categoryChanged: (() -> Void)?
    var choose: ((LayoutDrag) -> Void)?
    private var entries = [Entry]()
    private var tabControls = [NSSegmentedControl]()

    var minimumWidth: CGFloat { tabControls.map { ceil($0.fittingSize.width) }.max() ?? 0 }

    init() {
        super.init(frame: .zero)
        let title = NSTextField(labelWithString: "Каталог действий")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        let hint = NSTextField(wrappingLabelWithString: "Перетащи действие на пэд или выбери пэд и нажми действие.")
        hint.textColor = .secondaryLabelColor

        tabControls = Self.tabs.enumerated().map { index, categories in
            let control = NSSegmentedControl(labels: categories.map(\.rawValue), trackingMode: .selectOne,
                                             target: self, action: #selector(changeCategory(_:)))
            control.tag = index
            control.segmentStyle = .rounded
            return control
        }
        tabControls[0].selectedSegment = 0

        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        cards.orientation = .vertical
        cards.alignment = .centerX
        cards.spacing = 7
        scroll.documentView = cards

        let content = NSStackView(views: [title, hint] + tabControls + [scroll])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            hint.widthAnchor.constraint(equalTo: content.widthAnchor),
            scroll.widthAnchor.constraint(equalTo: content.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ entries: [Entry], resetScroll: Bool = false) {
        self.entries = entries
        for row in cards.arrangedSubviews {
            cards.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        for start in stride(from: 0, to: entries.count, by: 2) {
            let row = NSStackView()
            row.distribution = .fillEqually
            row.spacing = 7
            for index in start..<min(start + 2, entries.count) {
                let entry = entries[index]
                let button = LayoutDragButton(title: entry.title, target: self, action: #selector(selectEntry(_:)))
                button.tag = index
                button.bezelStyle = .rounded
                button.alignment = .left
                button.lineBreakMode = .byTruncatingTail
                button.font = .systemFont(ofSize: 12)
                button.toolTip = entry.title
                button.setAccessibilityLabel(entry.title)
                button.dragContent = { entry.content }
                button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                button.heightAnchor.constraint(equalToConstant: 36).isActive = true
                row.addArrangedSubview(button)
            }
            if row.arrangedSubviews.count == 1 { row.addArrangedSubview(NSView()) }
            cards.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: cards.widthAnchor, constant: -28).isActive = true
        }
        needsLayout = true
        resizeCards()
        if resetScroll {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    override func layout() {
        super.layout()
        resizeCards()
    }

    private func resizeCards() {
        let rows = cards.arrangedSubviews.count
        let height = CGFloat(rows * 36 + max(0, rows - 1) * 7)
        let size = NSSize(width: scroll.contentSize.width, height: height)
        if cards.frame.size != size { cards.setFrameSize(size) }
    }

    @objc private func changeCategory(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard Self.tabs[sender.tag].indices.contains(index) else { return }
        for control in tabControls where control !== sender { control.selectedSegment = -1 }
        category = Self.tabs[sender.tag][index]
        categoryChanged?()
    }

    @objc private func selectEntry(_ sender: NSButton) {
        choose?(entries[sender.tag].content)
    }
}

private final class CatalogRowsView: NSStackView {
    override var isFlipped: Bool { true }
}
