import AppKit
import ApplicationServices
import CoreMIDI

private let bridgeName = "Launchpad Cue Bridge"
private let deckRows: [[UInt8]] = [[81, 71], [61, 51]]
private let notesByDeck = deckRows.map { rows in rows.flatMap { row in (0..<8).map { row + UInt8($0) } } }
private let notesBySlot = notesByDeck.flatMap { $0 } + StemPad.all.map(\.note) + KeyPad.all.map(\.note)
private let colorBoostDefaultsKey = "LaunchpadColorBoost"
private let programmerModeCommand: [UInt8] = [0xF0, 0, 0x20, 0x29, 2, 0x0D, 0x0E]
private let rgbCommand: [UInt8] = [0xF0, 0, 0x20, 0x29, 2, 0x0D, 3]

private func launchpadRGB(_ color: UInt32, boosted: Bool) -> [UInt8] {
    let channels = [16, 8, 0].map { Int(UInt8(truncatingIfNeeded: color >> $0) >> 1) }
    guard boosted, let darkest = channels.min(), let brightest = channels.max(),
          darkest < brightest else { return channels.map(UInt8.init) }
    // Applying the same offset and scale to all channels keeps the hue.
    let offset = darkest * 3 / 5
    let range = brightest - offset
    return channels.map { UInt8((($0 - offset) * 127 + range / 2) / range) }
}

private func endpointName(_ endpoint: MIDIEndpointRef) -> String {
    var name: Unmanaged<CFString>?
    MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
    return name?.takeRetainedValue() as String? ?? ""
}

private func channelMessages(_ packets: UnsafePointer<MIDIPacketList>) -> [UInt32] {
    var messages: [UInt32] = []
    var packet = UnsafeMutablePointer(mutating: packets).pointer(to: \.packet)!
    for _ in 0..<packets.pointee.numPackets {
        let bytes = packet.pointee
        withUnsafeBytes(of: bytes.data) { buffer in
            var index = 0
            let count = min(Int(bytes.length), buffer.count)
            while index + 2 < count {
                let status = buffer[index]
                let kind = status & 0xF0
                if kind == 0x90 || kind == 0x80 || kind == 0xB0,
                   buffer[index + 1] < 0x80, buffer[index + 2] < 0x80 {
                    let word = UInt32(status) << 16 | UInt32(buffer[index + 1]) << 8 | UInt32(buffer[index + 2])
                    messages.append(word)
                    index += 3
                } else {
                    index += 1
                }
            }
        }
        packet = MIDIPacketNext(packet)
    }
    return messages
}

private final class CueBridge: NSObject, NSApplicationDelegate {
    private let verbose = CommandLine.arguments.contains("--verbose")
    private let notes = notesByDeck.flatMap { $0 }
    private var layout = PadLayout.load(.standard)
    private let catalog = RekordboxPadAction.load()
    private var colorBoost = UserDefaults.standard.object(forKey: colorBoostDefaultsKey) as? Bool ?? true
    private var editor: PadLayoutEditor?
    private var midiActiveNotes = Set<UInt8>()
    private var knownNotes = Set<UInt8>()
    private var downPads = Set<UInt8>()
    private var heldOutputs = [UInt8: PadMIDI]()
    private var deleteModifiers = Set<UInt8>()
    private var controlFeedback = [PadMIDI: Bool]()
    private var stemState = [UInt8: Bool]()
    private var cueColors = [UInt8: UInt32]()
    private var verifiedPads = [UInt8: Bool]()
    private var colorReader: RekordboxColors?
    private var client = MIDIClientRef()
    private var output = MIDIPortRef()
    private var input = MIDIPortRef()
    private var virtualSource = MIDIEndpointRef()
    private var virtualDestination = MIDIEndpointRef()
    private var launchpad = MIDIEndpointRef()
    private var launchpadSource = MIDIEndpointRef()
    private var statusItem: NSStatusItem!
    private let connectionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let cueItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let layerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let colorItem = NSMenuItem(title: "Reading rekordbox cue colors", action: nil, keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(
        title: "Enable Accessibility…", action: #selector(enableAccessibility), keyEquivalent: ""
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "CUE"
        let menu = NSMenu()
        menu.addItem(connectionItem)
        menu.addItem(cueItem)
        menu.addItem(colorItem)
        menu.addItem(layerItem)
        refreshLayerMenu()
        let editLayout = menu.addItem(
            withTitle: "Настроить раскладку…", action: #selector(showLayoutEditor), keyEquivalent: ""
        )
        editLayout.target = self
        let boostColors = menu.addItem(
            withTitle: "Насыщенные цвета", action: #selector(toggleColorBoost(_:)), keyEquivalent: ""
        )
        boostColors.target = self
        boostColors.state = colorBoost ? .on : .off
        accessibilityItem.target = self
        accessibilityItem.isHidden = AXIsProcessTrusted()
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Launchpad Cue Bridge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        refreshMenu()

        let name = bridgeName as CFString
        guard MIDIClientCreateWithBlock(name, &client, { [weak self] notification in
            let event = notification.pointee.messageID
            guard event == .msgObjectAdded || event == .msgObjectRemoved ||
                  event == .msgSetupChanged || event == .msgPropertyChanged else { return }
            DispatchQueue.main.async { self?.findLaunchpad() }
        }) == noErr,
        MIDIOutputPortCreate(client, "Launchpad LEDs" as CFString, &output) == noErr,
        MIDIInputPortCreateWithBlock(client, "Launchpad pads" as CFString, &input, { [weak self] packets, _ in
            let messages = channelMessages(packets)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.forwardPads(messages) }
        }) == noErr,
        MIDISourceCreate(client, name, &virtualSource) == noErr,
        MIDIDestinationCreateWithBlock(client, name, &virtualDestination, { [weak self] packets, _ in
            let messages = channelMessages(packets)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.receive(messages) }
        }) == noErr else {
            connectionItem.title = "Could not start CoreMIDI"
            log("Could not start CoreMIDI")
            return
        }

        log("Virtual MIDI port ready: \(bridgeName)")
        findLaunchpad()
        let reader = RekordboxColors { [weak self] colors, status in self?.applyColors(colors, status: status) }
        colorReader = reader
        reader.start()
        if CommandLine.arguments.contains("--request-accessibility") && !AXIsProcessTrusted() {
            enableAccessibility()
        }
    }

    @objc private func enableAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLayoutEditor()
        return false
    }

    @objc private func showLayoutEditor() {
        if editor == nil {
            editor = PadLayoutEditor(layout: layout, catalog: catalog) { [weak self] in self?.applyLayout($0) }
        }
        editor?.show(layout: layout)
    }

    @objc private func toggleColorBoost(_ item: NSMenuItem) {
        colorBoost.toggle()
        item.state = colorBoost ? .on : .off
        UserDefaults.standard.set(colorBoost, forKey: colorBoostDefaultsKey)
        for note in notes where isActive(note) {
            updatePad(note)
        }
        log("Launchpad color boost: \(colorBoost ? "on" : "off")")
    }

    private func applyLayout(_ updated: PadLayout) {
        guard layout != updated else { return }
        releaseHeldPads()
        layout = updated
        layout.save(.standard)
        redrawPads()
        refreshLayerMenu()
        log("Active Launchpad layer: \(layout.activeLayer.name)")
    }

    private func switchLayer(to id: UUID) {
        guard layout.layers.contains(where: { $0.id == id }) else { return }
        var updated = layout
        updated.activeID = id
        let previous = layout.activeID
        applyLayout(updated)
        editor?.activeLayerChanged(from: previous, to: id)
    }

    private func stepLayer(_ direction: Int) {
        guard let index = layout.layers.firstIndex(where: { $0.id == layout.activeID }) else { return }
        let count = layout.layers.count
        switchLayer(to: layout.layers[(index + direction + count) % count].id)
    }

    @objc private func selectLayer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        switchLayer(to: id)
    }

    private func refreshLayerMenu() {
        let menu = NSMenu()
        for layer in layout.layers {
            let item = menu.addItem(withTitle: layer.name, action: #selector(selectLayer(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = layer.id
            item.state = layer.id == layout.activeID ? .on : .off
        }
        layerItem.title = "Слой · \(layout.activeLayer.name)"
        layerItem.submenu = menu
    }

    func applicationWillTerminate(_ notification: Notification) {
        releaseHeldPads()
        clearLights(PadLayout.allPads)
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    private func findLaunchpad() {
        let endpoints = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination)
        let sources = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource)
        let source = sources.first { isLaunchpadEndpoint($0, suffix: "LPMiniMK3 MIDI Out") } ?? 0
        if source != launchpadSource {
            if launchpadSource != 0 { MIDIPortDisconnectSource(input, launchpadSource) }
            releaseHeldPads()
            downPads.removeAll()
            redrawPads()
            launchpadSource = 0
            if source != 0, MIDIPortConnectSource(input, source, nil) == noErr {
                launchpadSource = source
            }
        }
        let device = endpoints.first { isLaunchpadEndpoint($0, suffix: "LPMiniMK3 MIDI In") } ?? 0
        guard device != launchpad else { return }
        launchpad = device
        if device != 0 {
            send(programmerModeCommand + [1, 0xF7])
            redrawPads()
        }
        log(device == 0 ? "Launchpad disconnected" : "Launchpad connected in Programmer Mode")
        refreshMenu()
    }

    private func isLaunchpadEndpoint(_ endpoint: MIDIEndpointRef, suffix: String) -> Bool {
        var offline: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)
        let name = endpointName(endpoint)
        return offline == 0 && name.contains("Launchpad Mini MK3") && name.hasSuffix(suffix)
    }

    private func forwardPads(_ messages: [UInt32]) {
        for message in messages {
            let pad = UInt8(truncatingIfNeeded: message >> 8)
            let status = UInt8(message >> 16)
            let velocity = UInt8(truncatingIfNeeded: message)
            guard status & 0x0F == 0, PadLayout.allPads.contains(pad),
                  (status == 0xB0) == !PadLayout.gridNotes.contains(pad) else { continue }
            if status == 0x80 || velocity == 0 {
                downPads.remove(pad)
                if deleteModifiers.remove(pad) != nil { updateControlLights() }
                if let command = heldOutputs.removeValue(forKey: pad) {
                    if !heldOutputs.values.contains(command) { sendToRekordbox(command.message(velocity: 0)) }
                    updateKeyPads()
                    updateControlLights()
                }
                continue
            }
            guard downPads.insert(pad).inserted, let action = layout.activeLayer.bindings[pad] else { continue }
            switch action {
            case .previousLayer: stepLayer(-1)
            case .nextLayer: stepLayer(1)
            case let .layer(id): switchLayer(to: id)
            case .deleteCue:
                deleteModifiers.insert(pad)
                updateControlLights()
            case let .standard(slot):
                guard (1...notesBySlot.count).contains(slot),
                      deleteModifiers.isEmpty || slot <= PadLayout.cueCount else { continue }
                let status: UInt8 = deleteModifiers.isEmpty ? 0x90 : 0x91
                if let command = PadMIDI(status: status, number: notesBySlot[slot - 1]) {
                    press(command, at: pad, velocity: velocity)
                    if slot > PadLayout.keyOffset { updateKeyPads() }
                }
            case let .rekordbox(command), let .custom(command, _):
                guard deleteModifiers.isEmpty else { continue }
                press(command, at: pad, velocity: velocity)
                updateControlLights()
            }
        }
    }

    private func press(_ command: PadMIDI, at pad: UInt8, velocity: UInt8) {
        if !heldOutputs.values.contains(command) {
            sendToRekordbox(command.message(velocity: velocity))
        }
        heldOutputs[pad] = command
        log("Launchpad pad \(pad) → MIDI \(command.hex)")
    }

    private func sendToRekordbox(_ message: [UInt8]) {
        guard virtualSource != 0 else { return }
        withPacket(message) { MIDIReceived(virtualSource, $0) }
    }

    private func releaseHeldPads() {
        for command in Set(heldOutputs.values) {
            sendToRekordbox(command.message(velocity: 0))
        }
        heldOutputs.removeAll()
        deleteModifiers.removeAll()
    }

    private func receive(_ messages: [UInt32]) {
        for message in messages {
            let status = UInt8(message >> 16)
            let note = UInt8(truncatingIfNeeded: message >> 8)
            let value = UInt8(truncatingIfNeeded: message)
            let isActive = status & 0xF0 != 0x80 && value > 0
            if status != 0x90 && status != 0x80 {
                let onStatus = status & 0xF0 == 0x80 ? status + 0x10 : status
                if let command = PadMIDI(status: onStatus, number: note),
                   controlFeedback[command] != isActive {
                    controlFeedback[command] = isActive
                    updateControlLights(for: command)
                }
                continue
            }
            if !notes.contains(note) {
                guard StemPad.all.contains(where: { $0.note == note }),
                      stemState[note] != isActive else { continue }
                stemState[note] = isActive
                updateStemPads(note: note)
                log("rekordbox stem note \(note): \(isActive ? "on" : "off") (MIDI value \(value))")
                continue
            }
            knownNotes.insert(note)
            if isActive {
                midiActiveNotes.insert(note)
            } else {
                midiActiveNotes.remove(note)
            }
            updatePad(note)
            if let index = notes.firstIndex(of: note) {
                log("Deck \(index / 16 + 1), Hot Cue \(index % 16 + 1): \(isActive ? "on" : "off") (MIDI value \(value))")
            }
        }
        refreshMenu()
    }

    private func updatePad(_ note: UInt8) {
        guard let index = notes.firstIndex(of: note) else { return }
        let rgb = isActive(note) ? launchpadRGB(cueColors[note] ?? 0xFFFFFF, boosted: colorBoost) : [4, 4, 4]
        for pad in layout.pads(for: .standard(index + 1)) {
            send(rgbCommand + [3, pad] + rgb + [0xF7])
        }
    }

    private func isActive(_ note: UInt8) -> Bool {
        if let verified = verifiedPads[note] { return verified }
        return midiActiveNotes.contains(note)
    }

    private func redrawPads() {
        let bindings = layout.activeLayer.bindings
        clearLights(PadLayout.allPads.filter { bindings[$0] == nil })
        for note in notes { updatePad(note) }
        updateStemPads()
        updateKeyPads()
        updateControlLights()
    }

    private func clearLights(_ pads: [UInt8]) {
        guard !pads.isEmpty else { return }
        send(rgbCommand + pads.flatMap { [0, $0, 0] } + [0xF7])
    }

    private func updateKeyPads() {
        for (index, key) in KeyPad.all.enumerated() {
            let pressed = heldOutputs.values.contains { $0.status == 0x90 && $0.number == key.note }
            for pad in layout.pads(for: .standard(PadLayout.keyOffset + index + 1)) {
                send(rgbCommand + [3, pad] + key.color(pressed: pressed) + [0xF7])
            }
        }
    }

    private func updateStemPads(note: UInt8? = nil) {
        var lighting = [UInt8]()
        for (index, stem) in StemPad.all.enumerated() where note == nil || stem.note == note {
            for pad in layout.pads(for: .standard(PadLayout.cueCount + index + 1)) {
                lighting += stem.lighting(at: pad, active: stemState[stem.note])
            }
        }
        sendLighting(lighting)
    }

    private func updateControlLights(for command: PadMIDI? = nil) {
        var lighting = [UInt8]()
        for (pad, action) in layout.activeLayer.bindings {
            let color: [UInt8]
            switch action {
            case .standard: continue
            case let .rekordbox(output), let .custom(output, _):
                guard command == nil || command == output else { continue }
                color = controlFeedback[output] == true || heldOutputs.values.contains(output)
                    ? [28, 76, 127] : [4, 13, 30]
            case .deleteCue:
                guard command == nil else { continue }
                color = deleteModifiers.contains(pad) ? [127, 0, 0] : [16, 0, 0]
            case .previousLayer, .nextLayer, .layer:
                guard command == nil else { continue }
                color = layout.layers.count > 1 ? [0, 37, 24] : [0, 0, 0]
            }
            lighting += [3, pad] + color
        }
        sendLighting(lighting)
    }

    private func sendLighting(_ lighting: [UInt8]) {
        // A MIDI packet has limited space. RGB entries use at most five bytes each.
        var chunk = [UInt8]()
        var index = 0
        while index < lighting.count {
            let length = lighting[index] == 3 ? 5 : 4
            if chunk.count + length > 200 {
                send(rgbCommand + chunk + [0xF7])
                chunk.removeAll(keepingCapacity: true)
            }
            chunk += lighting[index..<(index + length)]
            index += length
        }
        if !chunk.isEmpty { send(rgbCommand + chunk + [0xF7]) }
    }

    private func applyColors(_ decks: [DeckFeedback], status: String) {
        if colorItem.title != status { log(status) }
        colorItem.title = status
        accessibilityItem.isHidden = AXIsProcessTrusted()
        let previousActive = Set(notes.filter(isActive))
        let previousColors = cueColors
        cueColors.removeAll(keepingCapacity: true)
        verifiedPads.removeAll(keepingCapacity: true)
        for (notes, deck) in zip(notesByDeck, decks) {
            for (slot, color) in deck.colors where notes.indices.contains(slot) {
                cueColors[notes[slot]] = color
            }
            for (slot, occupied) in deck.occupied where notes.indices.contains(slot) {
                verifiedPads[notes[slot]] = occupied
            }
        }
        for note in notes where previousActive.contains(note) != isActive(note)
            || (isActive(note) && previousColors[note] != cueColors[note]) {
            updatePad(note)
            if isActive(note) {
                let color = cueColors[note] ?? 0xFFFFFF
                let value = cueColors[note].map { String(format: "#%06X", $0) } ?? "white (color unavailable)"
                log("Cue note \(note): rekordbox color \(value), Launchpad RGB \(launchpadRGB(color, boosted: colorBoost))")
            }
        }
        refreshMenu()
    }

    private func send(_ bytes: [UInt8]) {
        guard launchpad != 0 else { return }
        withPacket(bytes) { MIDISend(output, launchpad, $0) }
    }

    private func withPacket(_ bytes: [UInt8], deliver: (UnsafePointer<MIDIPacketList>) -> OSStatus) {
        guard bytes.count <= 256 else {
            log("MIDI packet exceeds 256 bytes")
            return
        }
        var packets = MIDIPacketList()
        let status = withUnsafeMutablePointer(to: &packets) { list in
            let first = MIDIPacketListInit(list)
            _ = MIDIPacketListAdd(list, MemoryLayout<MIDIPacketList>.size, first, 0, bytes.count, bytes)
            return deliver(list)
        }
        if status != noErr {
            log("Could not send MIDI: \(status)")
        }
    }

    private func refreshMenu() {
        connectionItem.title = launchpad == 0 ? "Waiting for Launchpad Mini MK3" : "Launchpad Mini MK3 connected"
        if knownNotes.isEmpty && verifiedPads.isEmpty {
            cueItem.title = "Waiting for rekordbox cue data"
        } else {
            let counts = notesByDeck.map { $0.filter(isActive).count }
            cueItem.title = "Hot Cues  ·  Deck 1: \(counts[0])  ·  Deck 2: \(counts[1])"
        }
    }

    private func log(_ message: String) {
        guard verbose else { return }
        print(message)
        fflush(stdout)
    }
}

@main
private struct LaunchpadCueBridgeApp {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let bridge = CueBridge()
        app.setActivationPolicy(.accessory)
        app.delegate = bridge
        withExtendedLifetime(bridge) { app.run() }
    }
}
