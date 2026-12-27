import AppKit
import BridgeCore

final class LaunchpadSurface: NSView {
    override var isFlipped: Bool { true }
    private static let designSize = NSSize(width: 524, height: 532)
    static var aspectRatio: CGFloat { designSize.height / designSize.width }
    private(set) var buttons: [UInt8: LaunchpadButton] = [:]
    private static let topLabels = ["▲", "▼", "◀", "▶", "Session", "Drums", "Keys", "User"]

    init(target: AnyObject, action: Selector) {
        super.init(frame: NSRect(origin: .zero, size: Self.designSize))
        for (index, note) in PadLayout.gridNotes.enumerated() {
            addButton(note, row: index / 8 + 1, column: index % 8, label: "", target: target, action: action)
        }
        for (column, note) in PadLayout.topButtons.enumerated() {
            addButton(note, row: 0, column: column, label: Self.topLabels[column], target: target, action: action)
        }
        for (row, note) in PadLayout.sideButtons.enumerated() {
            addButton(note, row: row + 1, column: 8, label: row == 7 ? "Stop" : "▷", target: target, action: action)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        // Keep the pad geometry and hit targets in the same design coordinates.
        if newSize.width > 0 && newSize.height > 0 { setBoundsSize(Self.designSize) }
    }

    private func addButton(_ note: UInt8, row: Int, column: Int, label: String, target: AnyObject, action: Selector) {
        let round = row == 0 || column == 8
        let frame = NSRect(x: 27 + column * 54, y: 32 + row * 53, width: 48, height: 46)
        let button = LaunchpadButton(frame: frame)
        button.round = round
        button.hardwareLabel = label
        button.tag = Int(note)
        button.target = target
        button.action = action
        button.setButtonType(.pushOnPushOff)
        button.registerForDraggedTypes([LayoutDrag.pasteboardType])
        let position = row == 0 ? label : "Ряд \(row), колонка \(column + 1)"
        button.position = position
        addSubview(button)
        buttons[note] = button
    }

    override func draw(_ dirtyRect: NSRect) {
        let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 19, yRadius: 19)
        NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1).setFill()
        body.fill()
        NSColor(srgbRed: 0.23, green: 0.25, blue: 0.28, alpha: 1).setStroke()
        body.stroke()
        let panel = NSBezierPath(roundedRect: bounds.insetBy(dx: 12, dy: 13), xRadius: 12, yRadius: 12)
        NSColor(srgbRed: 0.12, green: 0.13, blue: 0.15, alpha: 1).setFill()
        panel.fill()

        let logo = "novation" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9, weight: .semibold),
            .foregroundColor: NSColor(white: 0.76, alpha: 1),
        ]
        let size = logo.size(withAttributes: attributes)
        logo.draw(at: NSPoint(x: 483 - size.width / 2, y: 47), withAttributes: attributes)
        ("LAUNCHPAD MINI" as NSString).draw(at: NSPoint(x: 27, y: 509), withAttributes: attributes)
    }
}

final class LaunchpadButton: LayoutDragButton {
    var acceptsDrop: ((LayoutDrag) -> Bool)?
    var performDrop: ((LayoutDrag) -> Void)?
    private var dropHighlighted = false { didSet { needsDisplay = true } }
    var round = false
    var hardwareLabel = ""
    var position = ""
    var tint: NSColor? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let pad = round
            ? NSBezierPath(ovalIn: bounds.insetBy(dx: 5, dy: 4))
            : NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7)
        let base = NSColor(srgbRed: 0.24, green: 0.26, blue: 0.29, alpha: 1)
        let fill = tint.map { base.blended(withFraction: 0.33, of: $0) ?? base } ?? base
        fill.setFill()
        pad.fill()
        pad.lineWidth = dropHighlighted ? 3 : state == .on ? 2 : 1
        let border: NSColor = dropHighlighted ? .systemYellow : state == .on ? .white : tint ?? NSColor(white: 0.36, alpha: 1)
        border.setStroke()
        pad.stroke()

        let caption = title.isEmpty ? hardwareLabel : title
        let text = NSAttributedString(string: caption, attributes: [
            .font: NSFont.systemFont(ofSize: round ? 9 : 11, weight: .semibold),
            .foregroundColor: title.isEmpty ? NSColor(white: 0.80, alpha: 1) : NSColor.white,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrag(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { updateDrag(sender) }

    override func draggingExited(_ sender: NSDraggingInfo?) { dropHighlighted = false }

    override func draggingEnded(_ sender: NSDraggingInfo) { dropHighlighted = false }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        acceptedContent(sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHighlighted = false
        guard let content = acceptedContent(sender), let performDrop else { return false }
        performDrop(content)
        return true
    }

    private func updateDrag(_ sender: NSDraggingInfo) -> NSDragOperation {
        let content = acceptedContent(sender)
        dropHighlighted = content != nil
        return content?.operation ?? []
    }

    private func acceptedContent(_ sender: NSDraggingInfo) -> LayoutDrag? {
        guard let source = sender.draggingSource as? LayoutDragButton, source.window === window,
              let data = sender.draggingPasteboard.data(forType: LayoutDrag.pasteboardType),
              let content = try? JSONDecoder().decode(LayoutDrag.self, from: data),
              sender.draggingSourceOperationMask.contains(content.operation),
              acceptsDrop?(content) == true else { return nil }
        return content
    }

}
