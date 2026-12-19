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

    func loadLayout() -> PadLayout {
        if let data = defaults.data(forKey: "LaunchpadPadLayers"),
           let layout = try? PadLayout.decodeSavedLayout(from: data) {
            return layout
        }
        return .standard(legacy: defaults.array(forKey: "LaunchpadPadLayout") as? [Int])
    }

    func saveLayout(_ layout: PadLayout) {
        if let data = try? JSONEncoder().encode(layout) {
            defaults.set(data, forKey: "LaunchpadPadLayers")
        }
    }
}
