import AppKit
import ApplicationServices
import CoreMIDI

private let bridgeName = "Launchpad Cue Bridge"
private let deckRows: [[UInt8]] = [[81, 71], [61, 51]]
private let notesByDeck = deckRows.map { rows in rows.flatMap { row in (0..<8).map { row + UInt8($0) } } }
private let notesBySlot = notesByDeck.flatMap { $0 } + StemPad.all.map(\.note) + KeyPad.all.map(\.note)
private let layoutDefaultsKey = "LaunchpadPadLayout"
private let colorBoostDefaultsKey = "LaunchpadColorBoost"
private let deleteButton: UInt8 = 19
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
            while index + 2 < Int(bytes.length) {
                let status = buffer[index]
                if status == 0x90 || status == 0x80 || status == 0xB0,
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
    private var layout = PadLayout(cells: UserDefaults.standard.array(forKey: layoutDefaultsKey) as? [Int] ?? []) ?? .standard
    private var colorBoost = UserDefaults.standard.object(forKey: colorBoostDefaultsKey) as? Bool ?? true
    private var editor: PadLayoutEditor?
    private var midiActiveNotes = Set<UInt8>()
    private var knownNotes = Set<UInt8>()
    private var heldPads = [UInt8: (pad: UInt8, channel: UInt8)]()
    private var deleteHeld = false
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
            editor = PadLayoutEditor(layout: layout) { [weak self] in self?.applyLayout($0) }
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
        let assigned = Set(updated.assignedPads)
        for pad in layout.assignedPads where !assigned.contains(pad) {
            send([0x90, pad, 0])
        }
        layout = updated
        UserDefaults.standard.set(updated.cells, forKey: layoutDefaultsKey)
        redrawPads()
        log("Applied Launchpad pad layout")
    }

    func applicationWillTerminate(_ notification: Notification) {
        releaseHeldPads()
        send([0xB0, deleteButton, 0])
        for pad in layout.assignedPads {
            send([0x90, pad, 0])
        }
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
            deleteHeld = false
            updateDeleteButton()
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
            updateDeleteButton()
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
            if status == 0xB0 {
                if pad == deleteButton {
                    deleteHeld = velocity > 0
                    updateDeleteButton()
                    log("Launchpad delete modifier: \(deleteHeld ? "on" : "off")")
                }
                continue
            }
            guard let slot = layout.slot(forPad: pad) else { continue }
            let isCue = slot <= PadLayout.cueCount
            let note = notesBySlot[slot - 1]
            let channel: UInt8
            if status == 0x90 && velocity > 0 {
                guard heldPads[note] == nil, !deleteHeld || isCue else { continue }
                channel = deleteHeld ? 1 : 0
                heldPads[note] = (pad, channel)
            } else {
                guard let press = heldPads[note], press.pad == pad else { continue }
                heldPads.removeValue(forKey: note)
                channel = press.channel
            }
            withPacket([status | channel, note, velocity]) { MIDIReceived(virtualSource, $0) }
            if slot > PadLayout.keyOffset { updateKeyPad(KeyPad.all[slot - PadLayout.keyOffset - 1], at: pad) }
            log("Launchpad to rekordbox: physical pad \(pad), \(PadLayout.label(forSlot: slot)), note \(note), status \(status | channel), velocity \(velocity)")
        }
    }

    private func updateDeleteButton() {
        send(rgbCommand + [3, deleteButton, deleteHeld ? 127 : 16, 0, 0, 0xF7])
    }

    private func releaseHeldPads() {
        for (note, press) in heldPads {
            withPacket([0x80 | press.channel, note, 0]) { MIDIReceived(virtualSource, $0) }
        }
        heldPads.removeAll()
        updateKeyPads()
    }

    private func receive(_ messages: [UInt32]) {
        for message in messages {
            let status = UInt8(message >> 16)
            guard status == 0x90 || status == 0x80 else { continue }
            let note = UInt8(truncatingIfNeeded: message >> 8)
            let value = UInt8(truncatingIfNeeded: message)
            let isActive = status == 0x90 && value > 0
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
        guard let index = notes.firstIndex(of: note), let pad = layout.pad(forSlot: index + 1) else { return }
        guard isActive(note) else {
            send(rgbCommand + [3, pad, 4, 4, 4, 0xF7])
            return
        }
        let color = cueColors[note] ?? 0xFFFFFF
        let rgb = launchpadRGB(color, boosted: colorBoost)
        send(rgbCommand + [3, pad] + rgb + [0xF7])
    }

    private func isActive(_ note: UInt8) -> Bool {
        if let verified = verifiedPads[note] { return verified }
        return midiActiveNotes.contains(note)
    }

    private func redrawPads() {
        for note in notes { updatePad(note) }
        updateStemPads()
        updateKeyPads()
    }

    private func updateKeyPads() {
        for (index, key) in KeyPad.all.enumerated() {
            guard let pad = layout.pad(forSlot: PadLayout.keyOffset + index + 1) else { continue }
            updateKeyPad(key, at: pad)
        }
    }

    private func updateKeyPad(_ key: KeyPad, at pad: UInt8) {
        send(rgbCommand + [3, pad] + key.color(pressed: heldPads[key.note] != nil) + [0xF7])
    }

    private func updateStemPads(note: UInt8? = nil) {
        var lighting = [UInt8]()
        for (index, stem) in StemPad.all.enumerated() where note == nil || stem.note == note {
            guard let pad = layout.pad(forSlot: PadLayout.cueCount + index + 1) else { continue }
            lighting += stem.lighting(at: pad, active: stemState[stem.note])
        }
        if !lighting.isEmpty { send(rgbCommand + lighting + [0xF7]) }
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
                if let index = notes.firstIndex(of: note), let pad = layout.pad(forSlot: index + 1) {
                    log("Physical pad \(pad): rekordbox color \(value), Launchpad RGB \(launchpadRGB(color, boosted: colorBoost))")
                }
            }
        }
        refreshMenu()
    }

    private func send(_ bytes: [UInt8]) {
        guard launchpad != 0 else { return }
        withPacket(bytes) { MIDISend(output, launchpad, $0) }
    }

    private func withPacket(_ bytes: [UInt8], deliver: (UnsafePointer<MIDIPacketList>) -> OSStatus) {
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
