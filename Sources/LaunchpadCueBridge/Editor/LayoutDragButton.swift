import AppKit
import BridgeCore

enum LayoutDrag: Codable {
    static let pasteboardType = NSPasteboard.PasteboardType("local.launchpad-cue-bridge.layout-action")

    case pad(UInt8, layer: UUID)
    case action(PadAction)
    case customMIDI

    var operation: NSDragOperation {
        if case .pad = self { return .move }
        return .copy
    }
}

class LayoutDragButton: NSButton, NSDraggingSource {
    var dragContent: (() -> LayoutDrag?)?
    private var operation: NSDragOperation = []

    override func mouseDown(with event: NSEvent) {
        guard isEnabled, let content = dragContent?(), let window else {
            super.mouseDown(with: event)
            return
        }
        window.makeFirstResponder(self)
        let origin = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                          inMode: .eventTracking, dequeue: true) {
            let location = next.locationInWindow
            if next.type == .leftMouseUp {
                if bounds.contains(convert(location, from: nil)) { performClick(nil) }
                return
            }
            if hypot(location.x - origin.x, location.y - origin.y) >= 4 {
                beginDrag(content, event: event)
                return
            }
        }
    }

    private func beginDrag(_ content: LayoutDrag, event: NSEvent) {
        guard let data = try? JSONEncoder().encode(content) else { return }
        let writer = NSPasteboardItem()
        writer.setData(data, forType: LayoutDrag.pasteboardType)
        let item = NSDraggingItem(pasteboardWriter: writer)
        let preview = dragPreview()
        let location = convert(event.locationInWindow, from: nil)
        let frame = NSRect(x: location.x - preview.size.width / 2, y: location.y - preview.size.height / 2,
                           width: preview.size.width, height: preview.size.height)
        item.setDraggingFrame(frame, contents: preview)
        operation = content.operation
        beginDraggingSession(with: [item], event: event, source: self)
    }

    private func dragPreview() -> NSImage {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let label = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.white])
        let size = NSSize(width: ceil(label.size().width) + 24, height: 30)
        return NSImage(size: size, flipped: false) { rect in
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
            label.draw(at: NSPoint(x: 12, y: (size.height - label.size().height) / 2))
            return true
        }
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? operation : []
    }
}
