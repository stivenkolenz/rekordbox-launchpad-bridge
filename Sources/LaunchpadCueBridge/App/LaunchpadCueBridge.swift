import AppKit
import ApplicationServices
import BridgeCore

@main
struct LaunchpadCueBridgeApp {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--install-serato-preset") {
            do {
                print(try SeratoPreset.install().path)
                return
            } catch {
                fputs(error.localizedDescription + "\n", stderr)
                exit(EXIT_FAILURE)
            }
        }
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let controller = BridgeAppController()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
private final class BridgeAppController: NSObject, NSApplicationDelegate {
    private let verbose = CommandLine.arguments.contains("--verbose")
    private let preferences: BridgePreferences
    private let transport = CoreMIDITransport()
    private var software: DJSoftware
    private var engine: BridgeEngine
    private var inactiveEngines = [DJSoftware: BridgeEngine]()
    private var rekordboxColorStatus = "Reading rekordbox cue colors"
    private var displayedLights = [UInt8: PadLight]()

    private let catalog: [RekordboxPadAction]
    private var editor: PadLayoutEditor?
    private var colorReader: RekordboxColors?
    private var seratoCueReader: SeratoCueReader?
    private var seratoTracks = [Int: SeratoCueReader.Track]()
    private var statusItem: NSStatusItem?
    private let connectionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let softwareItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let cueItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let layerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let colorItem = NSMenuItem(title: "Reading rekordbox cue colors", action: nil, keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(
        title: "Enable Accessibility…", action: #selector(enableAccessibility), keyEquivalent: ""
    )

    private var layout: PadLayout { engine.router.layout }

    override init() {
        let preferences = BridgePreferences()
        self.preferences = preferences
        let seratoRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.serato.seratodj").isEmpty
        let rekordboxRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.pioneerdj.rekordboxdj").isEmpty
        let initial: DJSoftware = preferences.selectedSoftware ?? (seratoRunning && !rekordboxRunning ? .serato : .rekordbox)
        software = initial
        engine = BridgeEngine(layout: preferences.loadLayout(for: initial), colorBoost: preferences.colorBoost, software: initial)
        if let url = Bundle.main.url(forResource: "Launchpad Cue Bridge.midi", withExtension: "csv"),
           let csv = try? String(contentsOf: url, encoding: .utf8) {
            catalog = RekordboxPadAction.parse(csv: csv)
        } else {
            catalog = []
        }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenu()
        transport.onPads = { [weak self] in self?.routePads($0) }
        transport.onFeedback = { [weak self] host, messages in
            self?.receiveFeedback(messages, from: host)
        }
        transport.onConnectionChange = { [weak self] sourceChanged in
            guard let self else { return }
            if sourceChanged { transport.send(engine.router.disconnect(), to: software) }
            displayedLights.removeAll()
            refreshConnection()
            renderLights()
        }
        transport.onDiagnostic = { [weak self] in self?.log($0) }
        guard transport.start() else {
            connectionItem.title = "Could not start CoreMIDI"
            log(connectionItem.title)
            return
        }

        let reader = RekordboxColors { [weak self] colors, status in self?.applyColors(colors, status: status) }
        colorReader = reader
        reader.start()
        let seratoReader = SeratoCueReader { [weak self] in self?.applySeratoTracks($0) }
        seratoCueReader = seratoReader
        seratoReader.start()
        if CommandLine.arguments.contains("--request-accessibility") && !AXIsProcessTrusted() {
            enableAccessibility()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        transport.send(engine.router.disconnect(), to: software)
        transport.setLights(Dictionary(uniqueKeysWithValues: PadLayout.allPads.map { ($0, .off) }))
        transport.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLayoutEditor()
        return false
    }

    private func configureMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "CUE"
        let menu = NSMenu()
        for row in [connectionItem, softwareItem, cueItem, colorItem, layerItem] { menu.addItem(row) }
        menu.addItem(withTitle: "Настроить раскладку…", action: #selector(showLayoutEditor), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Установить MIDI-пресет Serato…", action: #selector(installSeratoPreset), keyEquivalent: "")
            .target = self
        let boost = menu.addItem(withTitle: "Насыщенные цвета", action: #selector(toggleColorBoost(_:)), keyEquivalent: "")
        boost.target = self
        boost.state = engine.colorBoost ? .on : .off
        accessibilityItem.target = self
        accessibilityItem.isHidden = AXIsProcessTrusted()
        menu.addItem(accessibilityItem)
        menu.addItem(.separator())
        let about = menu.addItem(withTitle: "О приложении…", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(withTitle: "Quit Launchpad Cue Bridge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        refreshConnection()
        refreshSoftwareMenu()
        refreshCueCount()
        refreshLayerMenu()
    }

    @objc private func installSeratoPreset() {
        let alert = NSAlert()
        do {
            let url = try SeratoPreset.install()
            alert.messageText = "Пресет Serato установлен"
            alert.informativeText = "В Serato DJ Pro открой Setup → MIDI, включи порт Launchpad Cue Bridge Serato, выбери \(url.deletingPathExtension().lastPathComponent) и нажми Load. После загрузки включи Enable Output Lighting."
        } catch {
            alert.alertStyle = .warning
            alert.messageText = "Не удалось установить пресет Serato"
            alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }

    private func makeEngine(for software: DJSoftware) -> BridgeEngine {
        BridgeEngine(layout: preferences.loadLayout(for: software), colorBoost: preferences.colorBoost, software: software)
    }

    @objc private func selectSoftware(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let chosen = DJSoftware(rawValue: raw), chosen != software else { return }
        transport.send(engine.router.disconnect(), to: software)
        inactiveEngines[software] = engine
        editor?.close()
        editor = nil
        software = chosen
        preferences.selectedSoftware = chosen
        engine = inactiveEngines.removeValue(forKey: chosen) ?? makeEngine(for: chosen)
        engine.colorBoost = preferences.colorBoost
        refreshSoftwareMenu()
        refreshLayerMenu()
        refreshCueCount()
        renderLights()
    }

    private func refreshSoftwareMenu() {
        let menu = NSMenu()
        for choice in DJSoftware.allCases {
            let item = menu.addItem(withTitle: choice.title, action: #selector(selectSoftware(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.rawValue
            item.state = choice == software ? .on : .off
        }
        softwareItem.title = "DJ · \(software.title)"
        softwareItem.submenu = menu
        updateColorStatus()
    }

    private func updateColorStatus() {
        let coloredDecks = seratoTracks.keys.sorted().map { String($0 + 1) }.joined(separator: ", ")
        let seratoStatus = coloredDecks.isEmpty ? "Serato · MIDI Output Lighting" : "Serato · Hot Cue RGB · Deck " + coloredDecks
        colorItem.title = software == .rekordbox ? rekordboxColorStatus : seratoStatus
        accessibilityItem.isHidden = software == .serato || AXIsProcessTrusted()
    }

    private func receiveFeedback(_ messages: [MIDIMessage], from host: DJSoftware) {
        if verbose && host == .serato { log("Serato MIDI feedback: \(messages)") }
        if host == software {
            engine.receiveFeedback(messages)
            renderLights()
            refreshCueCount()
        } else {
            var inactive = inactiveEngines[host] ?? makeEngine(for: host)
            inactive.receiveFeedback(messages)
            inactiveEngines[host] = inactive
        }
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func enableAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @objc private func showLayoutEditor() {
        if editor == nil {
            editor = PadLayoutEditor(layout: layout, catalog: catalog, software: software) { [weak self] in self?.applyLayout($0) }
        }
        editor?.show(layout: layout)
    }

    @objc private func toggleColorBoost(_ item: NSMenuItem) {
        engine.colorBoost.toggle()
        preferences.colorBoost = engine.colorBoost
        item.state = engine.colorBoost ? .on : .off
        renderLights()
    }

    @objc private func selectLayer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        let previous = layout
        transport.send(engine.router.selectLayer(id), to: software)
        layoutDidChange(from: previous)
        renderLights()
    }

    private func applyLayout(_ updated: PadLayout) {
        let previous = layout
        transport.send(engine.router.applyLayout(updated), to: software)
        layoutDidChange(from: previous, updateEditor: false)
        renderLights()
    }

    private func routePads(_ messages: [MIDIMessage]) {
        let previous = layout
        for message in messages {
            let output = engine.router.route(message)
            transport.send(output, to: software)
            if verbose && !output.isEmpty { log("Launchpad pad \(message.number) → MIDI \(output)") }
        }
        layoutDidChange(from: previous)
        renderLights()
    }

    private func layoutDidChange(from previous: PadLayout, updateEditor: Bool = true) {
        guard layout != previous else { return }
        preferences.saveLayout(layout, for: software)
        refreshLayerMenu()
        if updateEditor && layout.activeID != previous.activeID {
            editor?.activeLayerChanged(from: previous.activeID, to: layout.activeID)
        }
        log("Active Launchpad layer: \(layout.activeLayer.name)")
    }

    private func renderLights() {
        guard transport.isLaunchpadConnected else { return }
        let lights = engine.lights()
        transport.setLights(lights.filter { displayedLights[$0.key] != $0.value })
        displayedLights = lights
    }

    private func applySeratoTracks(_ tracks: [Int: SeratoCueReader.Track]) {
        let decks = Set(seratoTracks.keys).union(tracks.keys)
        let changedDecks = decks.filter { seratoTracks[$0]?.url != tracks[$0]?.url }
        seratoTracks = tracks
        let colors = tracks.mapValues(\.colors)
        if verbose {
            for deck in colors.keys.sorted() {
                let rgb = colors[deck, default: [:]].sorted { $0.key < $1.key }
                    .map { String(format: "%d=#%06X", $0.key + 1, $0.value) }.joined(separator: " ")
                log("Serato Hot Cue RGB · Deck \(deck + 1) · \(rgb)")
            }
        }
        guard software == .serato else {
            var serato = inactiveEngines[.serato] ?? makeEngine(for: .serato)
            serato.applySeratoCueColors(colors, changedDecks: changedDecks)
            inactiveEngines[.serato] = serato
            return
        }
        engine.applySeratoCueColors(colors, changedDecks: changedDecks)
        updateColorStatus()
        renderLights()
        refreshCueCount()
    }

    private func applyColors(_ decks: [DeckFeedback], status: String) {
        if rekordboxColorStatus != status { log(status) }
        rekordboxColorStatus = status
        guard software == .rekordbox else {
            var rekordbox = inactiveEngines[.rekordbox] ?? makeEngine(for: .rekordbox)
            rekordbox.applyCueFeedback(decks)
            inactiveEngines[.rekordbox] = rekordbox
            return
        }
        updateColorStatus()
        engine.applyCueFeedback(decks)
        renderLights()
        refreshCueCount()
    }

    private func refreshConnection() {
        connectionItem.title = transport.isLaunchpadConnected ? "Launchpad Mini MK3 connected" : "Waiting for Launchpad Mini MK3"
    }

    private func refreshCueCount() {
        if let counts = engine.cueCounts {
            cueItem.title = "Hot Cues  ·  Deck 1: \(counts[0])  ·  Deck 2: \(counts[1])"
        } else {
            cueItem.title = "Waiting for \(software.title) cue data"
        }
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

    private func log(_ message: String) {
        guard verbose else { return }
        print(message)
        fflush(stdout)
    }
}
