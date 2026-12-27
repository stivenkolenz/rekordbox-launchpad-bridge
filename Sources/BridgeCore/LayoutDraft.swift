import Foundation

package struct LayoutDraft {
    package private(set) var layout: PadLayout
    package private(set) var selection: UInt8?
    package private(set) var moveSource: UInt8?
    private var layerID: UUID

    package init(layout: PadLayout) {
        self.layout = layout
        layerID = layout.activeID
    }

    package var layerIndex: Int { layout.layers.firstIndex { $0.id == layerID } ?? 0 }
    package var layer: PadLayer { layout.layers[layerIndex] }
    package var isActiveLayer: Bool { layerID == layout.activeID }
    package var selectedAction: PadAction? { selection.flatMap { layer.bindings[$0] } }

    package mutating func selectPad(_ pad: UInt8) {
        guard PadLayout.allPads.contains(pad) else { return }
        if let source = moveSource, source != pad {
            moveAction(from: source, to: pad)
        }
        selection = pad
        moveSource = nil
    }

    package mutating func moveAction(from source: UInt8, to destination: UInt8) {
        guard source != destination, PadLayout.allPads.contains(destination),
              let action = layer.bindings[source] else { return }
        let displaced = layer.bindings[destination]
        layout.layers[layerIndex].bindings[destination] = action
        layout.layers[layerIndex].bindings[source] = displaced
        selection = destination
        moveSource = nil
    }

    package mutating func assignAction(_ action: PadAction, to pad: UInt8) {
        guard PadLayout.allPads.contains(pad) else { return }
        selection = pad
        setAction(action)
    }

    package mutating func selectLayer(at index: Int) {
        guard layout.layers.indices.contains(index) else { return }
        layerID = layout.layers[index].id
        moveSource = nil
    }

    package mutating func activateLayer() { layout.activeID = layerID }

    package mutating func followActiveLayer(from previous: UUID, to current: UUID) {
        guard layout.activeID == previous, layout.layers.contains(where: { $0.id == current }) else { return }
        layout.activeID = current
    }

    package mutating func addLayer(named name: String) {
        let layer = PadLayout.emptyLayer(name: name)
        layout.layers.append(layer)
        selectLayer(at: layout.layers.count - 1)
    }

    package mutating func duplicateLayer(named name: String) {
        var copy = layer
        copy.id = UUID()
        copy.name = name
        let index = layerIndex + 1
        layout.layers.insert(copy, at: index)
        selectLayer(at: index)
    }

    package mutating func removeLayer() {
        guard layout.layers.count > 1 else { return }
        layout.layers.remove(at: layerIndex)
        for index in layout.layers.indices {
            layout.layers[index].bindings = layout.layers[index].bindings.filter { $0.value != .layer(layerID) }
        }
        if isActiveLayer { layout.activeID = layout.layers[0].id }
        layerID = layout.activeID
        moveSource = nil
    }

    package mutating func resetLayer(to standard: PadLayout = .standard(legacy: nil)) {
        layout.layers[layerIndex].bindings = standard.activeLayer.bindings
        moveSource = nil
    }

    package mutating func renameLayer(to name: String) {
        layout.layers[layerIndex].name = name
    }

    package mutating func setAction(_ action: PadAction?) {
        guard let selection else { return }
        layout.layers[layerIndex].bindings[selection] = action
        moveSource = nil
    }

    package mutating func toggleMove() {
        moveSource = moveSource == nil && selectedAction != nil ? selection : nil
    }
}
