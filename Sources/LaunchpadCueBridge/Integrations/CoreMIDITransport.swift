import BridgeCore
import CoreMIDI
import Foundation

private enum VirtualEndpointDirection: String {
    case source
    case destination
}

@MainActor
final class CoreMIDITransport {
    var onPads: (([MIDIMessage]) -> Void)?
    var onFeedback: ((DJSoftware, [MIDIMessage]) -> Void)?
    var onConnectionChange: ((_ padSourceChanged: Bool) -> Void)?
    var onDiagnostic: ((String) -> Void)?

    private var client: MIDIClientRef = 0
    private var output: MIDIPortRef = 0
    private var input: MIDIPortRef = 0
    private var virtualSources = [DJSoftware: MIDIEndpointRef]()
    private var launchpad: MIDIEndpointRef = 0
    private var launchpadSource: MIDIEndpointRef = 0

    var isLaunchpadConnected: Bool { launchpad != 0 }

    func start() -> Bool {
        guard client == 0 else { return true }
        let name = DJSoftware.rekordbox.portName as CFString
        guard MIDIClientCreateWithBlock(name, &client, { [weak self] notification in
            let event = notification.pointee.messageID
            guard event == .msgObjectAdded || event == .msgObjectRemoved ||
                  event == .msgSetupChanged || event == .msgPropertyChanged else { return }
            DispatchQueue.main.async { self?.discoverLaunchpad() }
        }) == noErr,
        MIDIOutputPortCreate(client, "Launchpad LEDs" as CFString, &output) == noErr,
        MIDIInputPortCreateWithBlock(client, "Launchpad pads" as CFString, &input, { [weak self] packets, _ in
            let messages = Self.decode(packets)
            if !messages.isEmpty { DispatchQueue.main.async { self?.onPads?(messages) } }
        }) == noErr else {
            stop()
            return false
        }
        for software in DJSoftware.allCases {
            var source: MIDIEndpointRef = 0
            var destination: MIDIEndpointRef = 0
            let port = software.portName as CFString
            guard MIDISourceCreate(client, port, &source) == noErr,
                  MIDIDestinationCreateWithBlock(client, port, &destination, { [weak self] packets, _ in
                      let messages = Self.decode(packets)
                      if !messages.isEmpty {
                          DispatchQueue.main.async { self?.onFeedback?(software, messages) }
                      }
                  }) == noErr else {
                stop()
                return false
            }
            restoreUniqueID(for: source, software: software, direction: .source)
            restoreUniqueID(for: destination, software: software, direction: .destination)
            virtualSources[software] = source
            onDiagnostic?("Virtual MIDI port ready: \(software.portName)")
        }
        discoverLaunchpad()
        return true
    }

    private func restoreUniqueID(for endpoint: MIDIEndpointRef, software: DJSoftware, direction: VirtualEndpointDirection) {
        let defaults = UserDefaults.standard
        let key = "CoreMIDIEndpointID.\(software.rawValue).\(direction.rawValue)"
        if let savedID = Int32(exactly: defaults.integer(forKey: key)), savedID != 0 {
            let status = MIDIObjectSetIntegerProperty(endpoint, kMIDIPropertyUniqueID, savedID)
            if status == noErr { return }
            onDiagnostic?("CoreMIDI could not restore \(software.portName) \(direction.rawValue) ID: \(status)")
        }

        // If the previous ID is taken, keep the new ID assigned by CoreMIDI.
        var generatedID: MIDIUniqueID = 0
        if MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &generatedID) == noErr {
            defaults.set(Int(generatedID), forKey: key)
        }
    }

    func stop() {
        if client != 0 { MIDIClientDispose(client) }
        client = 0
        output = 0
        input = 0
        virtualSources.removeAll()
        launchpad = 0
        launchpadSource = 0
    }

    func send(_ messages: [[UInt8]], to software: DJSoftware) {
        guard let source = virtualSources[software] else { return }
        for bytes in messages { withPacket(bytes) { MIDIReceived(source, $0) } }
    }

    func setLights(_ lights: [UInt8: PadLight]) {
        guard isLaunchpadConnected else { return }
        // Keep each SysEx packet within CoreMIDI's MIDI 1.0 packet capacity.
        let header: [UInt8] = [0xF0, 0, 0x20, 0x29, 2, 0x0D, 3]
        var payload = [UInt8]()
        for (pad, light) in lights.sorted(by: { $0.key < $1.key }) {
            let bytes: [UInt8]
            switch light {
            case .off: bytes = [0, pad, 0]
            case let .rgb(channels): bytes = [3, pad] + channels
            case let .flashing(color): bytes = [1, pad, color, 0]
            }
            if payload.count + bytes.count > 200 {
                sendToLaunchpad(header + payload + [0xF7])
                payload.removeAll(keepingCapacity: true)
            }
            payload += bytes
        }
        if !payload.isEmpty { sendToLaunchpad(header + payload + [0xF7]) }
    }

    private func discoverLaunchpad() {
        guard client != 0 else { return }
        let source = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource)
            .first { isLaunchpad($0, suffix: "LPMiniMK3 MIDI Out") } ?? 0
        let oldSource = launchpadSource
        if source != oldSource {
            if oldSource != 0 { MIDIPortDisconnectSource(input, oldSource) }
            launchpadSource = 0
            if source != 0, MIDIPortConnectSource(input, source, nil) == noErr {
                launchpadSource = source
            }
        }
        let destination = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination)
            .first { isLaunchpad($0, suffix: "LPMiniMK3 MIDI In") } ?? 0
        let destinationChanged = destination != launchpad
        if destinationChanged {
            launchpad = destination
            if isLaunchpadConnected {
                sendToLaunchpad([0xF0, 0, 0x20, 0x29, 2, 0x0D, 0x0E, 1, 0xF7])
            }
            onDiagnostic?(isLaunchpadConnected ? "Launchpad connected in Programmer Mode" : "Launchpad disconnected")
        }
        if destinationChanged || oldSource != launchpadSource {
            onConnectionChange?(oldSource != launchpadSource)
        }
    }

    private func isLaunchpad(_ endpoint: MIDIEndpointRef, suffix: String) -> Bool {
        var offline: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)
        guard offline == 0 else { return false }
        var name: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
        let displayName = name?.takeRetainedValue() as String? ?? ""
        return displayName.contains("Launchpad Mini MK3") && displayName.hasSuffix(suffix)
    }

    private func sendToLaunchpad(_ bytes: [UInt8]) {
        withPacket(bytes) { MIDISend(output, launchpad, $0) }
    }

    private func withPacket(_ bytes: [UInt8], deliver: (UnsafePointer<MIDIPacketList>) -> OSStatus) {
        guard bytes.count <= 256 else {
            onDiagnostic?("MIDI packet exceeds 256 bytes")
            return
        }
        var packets = MIDIPacketList()
        let status = withUnsafeMutablePointer(to: &packets) { list in
            let first = MIDIPacketListInit(list)
            _ = MIDIPacketListAdd(list, MemoryLayout<MIDIPacketList>.size, first, 0, bytes.count, bytes)
            return deliver(list)
        }
        if status != noErr { onDiagnostic?("Could not send MIDI: \(status)") }
    }

    private nonisolated static func decode(_ packets: UnsafePointer<MIDIPacketList>) -> [MIDIMessage] {
        var messages = [MIDIMessage]()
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
                        messages.append(MIDIMessage(status: status, number: buffer[index + 1], value: buffer[index + 2]))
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
}
