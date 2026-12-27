import BridgeCore
import Foundation

struct BridgePreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var colorBoost: Bool {
        get { defaults.object(forKey: "LaunchpadColorBoost") as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: "LaunchpadColorBoost") }
    }

    var selectedSoftware: DJSoftware? {
        get { defaults.string(forKey: "LaunchpadDJSoftware").flatMap(DJSoftware.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: "LaunchpadDJSoftware") }
    }

    private func layoutKey(for software: DJSoftware) -> String {
        software == .rekordbox ? "LaunchpadPadLayers" : "LaunchpadSeratoPadLayers"
    }

    func loadLayout(for software: DJSoftware) -> PadLayout {
        if let data = defaults.data(forKey: layoutKey(for: software)),
           let layout = try? PadLayout.decodeSavedLayout(from: data) {
            return layout
        }
        if software == .serato { return SeratoProfile.makeLayout() }
        return .standard(legacy: defaults.array(forKey: "LaunchpadPadLayout") as? [Int])
    }

    func saveLayout(_ layout: PadLayout, for software: DJSoftware) {
        if let data = try? JSONEncoder().encode(layout) {
            defaults.set(data, forKey: layoutKey(for: software))
        }
    }
}
