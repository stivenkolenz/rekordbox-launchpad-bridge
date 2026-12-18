import AppKit
import CoreMIDI

private let bridgeName = "Launchpad Cue Bridge"
private let deckRows: [UInt8] = [81, 71]
private let slotColors: [UInt8] = [5, 37, 21, 53, 13, 9, 45, 49]
private let programmerModeCommand: [UInt8] = [0xF0, 0, 0x20, 0x29, 2, 0x0D, 0x0E]

private func endpointName(_ endpoint: MIDIEndpointRef) -> String {
    var name: Unmanaged<CFString>?
    MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
    return name?.takeRetainedValue() as String? ?? ""
}

private final class CueBridge: NSObject, NSApplicationDelegate {
    private let verbose = CommandLine.arguments.contains("--verbose")
    private let notes = deckRows.flatMap { row in (0..<8).map { row + UInt8($0) } }
    private var activeNotes = Set<UInt8>()
    private var knownNotes = Set<UInt8>()
    private var client = MIDIClientRef()
    private var output = MIDIPortRef()
    private var virtualSource = MIDIEndpointRef()
    private var virtualDestination = MIDIEndpointRef()
    private var launchpad = MIDIEndpointRef()
    private var statusItem: NSStatusItem!
    private let connectionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let cueItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "CUE"
        let menu = NSMenu()
        menu.addItem(connectionItem)
        menu.addItem(cueItem)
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
        MIDISourceCreate(client, name, &virtualSource) == noErr,
        MIDIDestinationCreateWithBlock(client, name, &virtualDestination, { [weak self] packets, _ in
            var messages: [UInt32] = []
            var packet = UnsafeMutablePointer(mutating: packets).pointer(to: \.packet)!
            for _ in 0..<packets.pointee.numPackets {
                let bytes = packet.pointee
                withUnsafeBytes(of: bytes.data) { buffer in
                    var index = 0
                    while index + 2 < Int(bytes.length) {
                        let status = buffer[index]
                        if status == 0x90 || status == 0x80,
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
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.receive(messages) }
        }) == noErr else {
            connectionItem.title = "Could not start CoreMIDI"
            log("Could not start CoreMIDI")
            return
        }

        log("Virtual MIDI port ready: \(bridgeName)")
        findLaunchpad()
    }

    func applicationWillTerminate(_ notification: Notification) {
        for note in notes {
            send([0x90, note, 0])
        }
        if client != 0 {
            MIDIClientDispose(client)
        }
    }

    private func findLaunchpad() {
        let endpoints = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination)
        let device = endpoints.first { endpoint in
            var offline: Int32 = 0
            MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)
            let name = endpointName(endpoint)
            return offline == 0 && name.contains("Launchpad Mini MK3") && name.hasSuffix("LPMiniMK3 MIDI In")
        } ?? 0
        guard device != launchpad else { return }
        launchpad = device
        if device != 0 {
            send(programmerModeCommand + [1, 0xF7])
            for note in notes {
                updatePad(note)
            }
        }
        log(device == 0 ? "Launchpad disconnected" : "Launchpad connected in Programmer Mode")
        refreshMenu()
    }

    private func receive(_ messages: [UInt32]) {
        for message in messages {
            let status = UInt8(message >> 16)
            let note = UInt8(truncatingIfNeeded: message >> 8)
            let value = UInt8(truncatingIfNeeded: message)
            guard notes.contains(note) else { continue }
            let isActive = status == 0x90 && value > 0
            knownNotes.insert(note)
            if isActive {
                activeNotes.insert(note)
            } else {
                activeNotes.remove(note)
            }
            updatePad(note)
            let deck = note >= deckRows[0] ? 1 : 2
            let slot = note - deckRows[deck - 1] + 1
            log("Deck \(deck), Hot Cue \(slot): \(isActive ? "on" : "off") (MIDI value \(value))")
        }
        refreshMenu()
    }

    private func updatePad(_ note: UInt8) {
        guard let index = notes.firstIndex(of: note) else { return }
        let color = activeNotes.contains(note) ? slotColors[index % slotColors.count] : 0
        send([0x90, note, color])
    }

    private func send(_ bytes: [UInt8]) {
        guard launchpad != 0 else { return }
        var packets = MIDIPacketList()
        let status = withUnsafeMutablePointer(to: &packets) { list in
            let first = MIDIPacketListInit(list)
            _ = MIDIPacketListAdd(list, MemoryLayout<MIDIPacketList>.size, first, 0, bytes.count, bytes)
            return MIDISend(output, launchpad, list)
        }
        if status != noErr {
            log("Could not send to Launchpad: \(status)")
        }
    }

    private func refreshMenu() {
        connectionItem.title = launchpad == 0 ? "Waiting for Launchpad Mini MK3" : "Launchpad Mini MK3 connected"
        if knownNotes.isEmpty {
            cueItem.title = "Waiting for rekordbox cue data"
        } else {
            let first = activeNotes.filter { $0 >= deckRows[0] }.count
            cueItem.title = "Hot Cues  ·  Deck 1: \(first)  ·  Deck 2: \(activeNotes.count - first)"
        }
    }

    private func log(_ message: String) {
        guard verbose else { return }
        print(message)
        fflush(stdout)
    }
}

let app = NSApplication.shared
private let bridge = CueBridge()
app.setActivationPolicy(.accessory)
app.delegate = bridge
app.run()
