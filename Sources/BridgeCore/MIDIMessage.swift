package struct MIDIMessage: Sendable, Equatable {
    package let status: UInt8
    package let number: UInt8
    package let value: UInt8

    package init(status: UInt8, number: UInt8, value: UInt8) {
        self.status = status
        self.number = number
        self.value = value
    }

    package var isOn: Bool { status & 0xF0 != 0x80 && value > 0 }
    var control: PadMIDI? {
        let onStatus = status & 0xF0 == 0x80 ? status + 0x10 : status
        return PadMIDI(status: onStatus, number: number)
    }
}
