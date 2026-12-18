import AppKit
import ApplicationServices

private struct DeckSnapshot: Encodable {
    let title: String
    let artist: String
    let times: [Int?]?
}

struct DeckFeedback {
    let colors: [Int: UInt32]
    let occupied: [Int: Bool]
}

private struct DeckElements {
    let title: AXUIElement
    let artist: AXUIElement
    let cues: [(slot: Int, time: AXUIElement)]

    func snapshot() -> DeckSnapshot? {
        guard let title = text(of: title), let artist = text(of: artist), !title.isEmpty else { return nil }
        var times = [Int?](repeating: nil, count: 16)
        for cue in cues {
            guard let label = text(of: cue.time) else { continue }
            if label.isEmpty {
                times[cue.slot] = -1
            } else {
                let parts = label.split(separator: ":")
                if parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]) {
                    times[cue.slot] = minutes * 60 + seconds
                }
            }
        }
        return DeckSnapshot(title: title, artist: artist, times: cues.isEmpty ? nil : times)
    }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

private func text(of element: AXUIElement) -> String? {
    (attribute(element, kAXValueAttribute) as? String ?? attribute(element, kAXTitleAttribute) as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func children(of element: AXUIElement) -> [AXUIElement] {
    attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
}

private func position(of element: AXUIElement) -> CGPoint? {
    guard let value = attribute(element, kAXPositionAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero
    return AXValueGetValue(value as! AXValue, .cgPoint, &point) ? point : nil
}

private final class DeckReader {
    private var decks = [Int: DeckElements]()
    private var lastDiscovery = Date.distantPast

    func snapshots() -> [DeckSnapshot?] {
        if Date().timeIntervalSince(lastDiscovery) > 3 {
            lastDiscovery = Date()
            decks = discover()
        }
        return (0..<2).map { decks[$0]?.snapshot() }
    }

    private func discover() -> [Int: DeckElements] {
        guard let rekordbox = NSRunningApplication.runningApplications(withBundleIdentifier: "com.pioneerdj.rekordboxdj").first
        else { return [:] }
        let application = AXUIElementCreateApplication(rekordbox.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.4)
        let windows = attribute(application, kAXWindowsAttribute) as? [AXUIElement] ?? []
        for window in windows where attribute(window, kAXTitleAttribute) as? String == "rekordbox" {
            guard let origin = position(of: window), let size = attribute(window, kAXSizeAttribute),
                  CFGetTypeID(size) == AXValueGetTypeID() else { continue }
            var dimensions = CGSize.zero
            guard AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { continue }
            let midpoint = origin.x + dimensions.width / 2
            for group in children(of: window) {
                let controls = children(of: group)
                guard controls.count > 30 else { continue }
                let result = locateDecks(in: controls, midpoint: midpoint)
                if !result.isEmpty { return result }
            }
        }
        return [:]
    }

    private func locateDecks(in controls: [AXUIElement], midpoint: CGFloat) -> [Int: DeckElements] {
        var headers = [Int: (AXUIElement, AXUIElement)]()
        var cueControls = [Int: [(Int, AXUIElement)]]()
        var labels = [AXUIElement]()
        for index in 1..<controls.count - 2 {
            let item = controls[index]
            let role = attribute(item, kAXRoleAttribute) as? String
            if role == kAXImageRole, let point = position(of: item),
               attribute(controls[index - 1], kAXRoleAttribute) as? String == kAXStaticTextRole,
               attribute(controls[index + 1], kAXRoleAttribute) as? String == kAXStaticTextRole,
               let tempo = text(of: controls[index + 2]), Double(tempo) != nil {
                let deck = point.x < midpoint ? 0 : 1
                if headers[deck] == nil {
                    headers[deck] = (controls[index - 1], controls[index + 1])
                }
            }
            if role == kAXStaticTextRole { labels.append(item) }
        }
        for index in labels.indices.dropFirst() where text(of: labels[index]) == "A" {
            guard let point = position(of: labels[index]) else { continue }
            var slots = Set<Int>()
            var times = [(Int, AXUIElement)]()
            for offset in stride(from: index, to: labels.count, by: 2) {
                guard let letter = text(of: labels[offset]), letter.utf8.count == 1,
                      let ascii = letter.utf8.first, (65...80).contains(ascii) else { break }
                let slot = Int(ascii - 65)
                guard slots.insert(slot).inserted else { break }
                times.append((slot, labels[offset - 1]))
            }
            if (0..<8).allSatisfy(slots.contains) {
                cueControls[point.x < midpoint ? 0 : 1] = times
            }
        }
        return Dictionary(uniqueKeysWithValues: headers.map { deck, header in
            (deck, DeckElements(title: header.0, artist: header.1, cues: cueControls[deck] ?? []))
        })
    }
}

final class RekordboxColors {
    private let service = DispatchQueue(label: "local.launchpad-cue-bridge.colors")
    private let reader = DeckReader()
    private let update: ([DeckFeedback], String) -> Void
    private var timer: DispatchSourceTimer?
    private var helper: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffered = Data()
    private var nextLaunch = Date.distantPast

    init(update: @escaping ([DeckFeedback], String) -> Void) {
        self.update = update
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: service)
        timer.schedule(deadline: .now(), repeating: .milliseconds(850), leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in self?.refresh() }
        self.timer = timer
        timer.resume()
    }

    private func publish(_ feedback: [DeckFeedback], _ status: String) {
        DispatchQueue.main.async { [update] in update(feedback, status) }
    }

    private func refresh() {
        guard AXIsProcessTrusted() else {
            publish([], "Enable Accessibility for cue colors")
            return
        }
        let decks = reader.snapshots()
        guard decks.contains(where: { $0 != nil }) else {
            publish([], "Waiting for rekordbox deck information")
            return
        }
        do {
            try startHelperIfNeeded()
            guard let input, let output else {
                publish(feedback(for: decks, colors: []), "Cue color reader unavailable")
                return
            }
            var request = try JSONEncoder().encode(decks)
            request.append(10)
            try input.write(contentsOf: request)
            while !buffered.contains(10) {
                let data = output.availableData
                guard !data.isEmpty else { throw CocoaError(.fileReadUnknown) }
                buffered.append(data)
            }
            let newline = buffered.firstIndex(of: 10)!
            let response = buffered.prefix(upTo: newline)
            buffered.removeSubrange(...newline)
            let colors = try JSONDecoder().decode([[Int: UInt32]?]?.self, from: response)
            if let colors {
                let available = colors.contains { $0 != nil }
                publish(feedback(for: decks, colors: colors), available ? "Using rekordbox cue colors" : "No matching cue colors for loaded decks")
            } else {
                publish(feedback(for: decks, colors: []), "Could not read rekordbox cue colors")
            }
        } catch {
            stopHelper()
            publish(feedback(for: decks, colors: []), "Cue color reader unavailable")
        }
    }

    private func feedback(for decks: [DeckSnapshot?], colors: [[Int: UInt32]?]) -> [DeckFeedback] {
        decks.enumerated().map { index, deck in
            if colors.indices.contains(index), let palette = colors[index] {
                let slots = Dictionary(uniqueKeysWithValues: (0..<16).map { ($0, palette[$0] != nil) })
                return DeckFeedback(colors: palette, occupied: slots)
            }
            let slots = (deck?.times ?? []).enumerated().compactMap { slot, time in
                time.map { (slot, $0 >= 0) }
            }
            return DeckFeedback(colors: [:], occupied: Dictionary(uniqueKeysWithValues: slots))
        }
    }

    private func startHelperIfNeeded() throws {
        guard helper?.isRunning != true else { return }
        guard Date() >= nextLaunch else { return }
        nextLaunch = Date().addingTimeInterval(4)
        stopHelper()
        let interpreter = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Launchpad Cue Bridge/venv/bin/python")
        guard FileManager.default.isExecutableFile(atPath: interpreter.path),
              let script = Bundle.main.url(forResource: "read-cue-colors", withExtension: "py") else { return }
        let process = Process()
        let request = Pipe()
        let response = Pipe()
        process.executableURL = interpreter
        process.arguments = ["-u", script.path]
        process.standardInput = request
        process.standardOutput = response
        try process.run()
        helper = process
        input = request.fileHandleForWriting
        output = response.fileHandleForReading
    }

    private func stopHelper() {
        if helper?.isRunning == true { helper?.terminate() }
        input = nil
        output = nil
        helper = nil
        buffered.removeAll()
    }
}
