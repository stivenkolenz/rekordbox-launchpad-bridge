import AppKit
import ApplicationServices
import BridgeCore

@main
struct LaunchpadCueBridgeApp {
    @MainActor static func main() {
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
    private var engine: BridgeEngine
    private var displayedLights = [UInt8: PadLight]()

    private let catalog: [RekordboxPadAction]
    private var editor: PadLayoutEditor?
    private var colorReader: RekordboxColors?
    private var statusItem: NSStatusItem?
    private let connectionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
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
        engine = BridgeEngine(layout: preferences.loadLayout(), colorBoost: preferences.colorBoost)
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
        transport.onFeedback = { [weak self] messages in
            guard let self else { return }
            engine.receiveFeedback(messages)
            renderLights()
            refreshCueCount()
        }
        transport.onConnectionChange = { [weak self] sourceChanged in
            guard let self else { return }
            if sourceChanged { transport.sendToRekordbox(engine.router.disconnect()) }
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
        if CommandLine.arguments.contains("--request-accessibility") && !AXIsProcessTrusted() {
            enableAccessibility()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        transport.sendToRekordbox(engine.router.disconnect())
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
        for row in [connectionItem, cueItem, colorItem, layerItem] { menu.addItem(row) }
        menu.addItem(withTitle: "Настроить раскладку…", action: #selector(showLayoutEditor), keyEquivalent: "").target = self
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
        refreshCueCount()
        refreshLayerMenu()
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
            editor = PadLayoutEditor(layout: layout, catalog: catalog) { [weak self] in self?.applyLayout($0) }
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
        transport.sendToRekordbox(engine.router.selectLayer(id))
        layoutDidChange(from: previous)
        renderLights()
    }

    private func applyLayout(_ updated: PadLayout) {
        let previous = layout
        transport.sendToRekordbox(engine.router.applyLayout(updated))
        layoutDidChange(from: previous, updateEditor: false)
        renderLights()
    }

    private func routePads(_ messages: [MIDIMessage]) {
        let previous = layout
        for message in messages {
            let output = engine.router.route(message)
            transport.sendToRekordbox(output)
            if verbose && !output.isEmpty { log("Launchpad pad \(message.number) → MIDI \(output)") }
        }
        layoutDidChange(from: previous)
        renderLights()
    }

    private func layoutDidChange(from previous: PadLayout, updateEditor: Bool = true) {
        guard layout != previous else { return }
        preferences.saveLayout(layout)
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

    private func applyColors(_ decks: [DeckFeedback], status: String) {
        if colorItem.title != status { log(status) }
        colorItem.title = status
        accessibilityItem.isHidden = AXIsProcessTrusted()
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
            cueItem.title = "Waiting for rekordbox cue data"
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
