# Launchpad Cue Bridge architecture

The menu bar app uses AppKit and the system CoreMIDI APIs. Swift Package
Manager builds the executable and the test suite. Open `Package.swift`
in Xcode to browse, build and test the Swift targets. Run `zsh build.sh`
to assemble the signed macOS app with the MIDI profile and the existing
cue-color helper.

## Code layout

| Location | Responsibility |
| --- | --- |
| `Sources/BridgeCore` | Layouts, the editor draft, MIDI routing, DJ software profiles, feedback and pad light states. |
| `Sources/LaunchpadCueBridge/App` | App lifetime, menu bar, active layer, and wiring between the core and macOS. |
| `Sources/LaunchpadCueBridge/Editor` | AppKit controls, device illustration, and action selection. |
| `Sources/LaunchpadCueBridge/Integrations` | CoreMIDI ports and Launchpad SysEx, preferences, the Serato preset installer and cue color readers. |
| `Tests/BridgeCoreTests` | Routing, editing, compatibility and feedback tests that run without external applications or hardware. |

A pad event enters through CoreMIDI and reaches `PadRouter` as a typed
`MIDIMessage`. The app sends the resulting commands to the selected DJ
software through its dedicated virtual port. The Serato color reader
matches deck assignments in the Serato process log to files that process
has open. It reads only their cue metadata and supplies a separate RGB
palette for each deck. MIDI feedback takes precedence for slot occupancy.
Feedback updates
`BridgeEngine`, which resolves the light state for each pad on the active
layer. The Serato action catalog and MIDI preset are both generated from
`SeratoProfile`. Each DJ application has its own saved layout. The app forwards changes to the Launchpad.
The editor operates on a `LayoutDraft`. Applying it hands the saved layout
back to the app and releases any held commands before replacing the bindings.

## Design choices

- **AppKit and MVC.** Windows and controls handle interaction. The app
  controller connects the model to the views and the system services.
  AppKit can host a SwiftUI view if a future screen benefits from declarative
  rendering. SwiftUI can bind UI state to an observable model, while
  the editor's draft remains a separate value from the live layout.
  [AppKit integration](https://developer.apple.com/documentation/swiftui/appkit-integration)
  [SwiftUI model data](https://developer.apple.com/documentation/swiftui/model-data)
- **Classes and value types.** Classes own windows, ports and service
  lifetimes. Structs and enums represent layouts, messages and snapshots.
  This lets tests create and evolve a model independently of the AppKit
  run loop. Use names that make call sites clear, such as
  `selectLayer(at:)` and `renameLayer(to:)`.
  [Choosing between structures and classes](https://developer.apple.com/documentation/swift/choosing-between-structures-and-classes)
  [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)
- **Dependency direction and concurrency.** The app depends on
  `BridgeCore`. CoreMIDI callbacks decode messages before handing them
  over to the main actor. The color reader does its work on a serial queue
  and publishes updates on the main queue. Keep changes to AppKit and
  app state on the main actor. [Swift concurrency migration guide](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/)
- **Compatibility.** Keep the virtual port name, MIDI codes and existing
  Codable layout representation when reorganizing code. Cover changes to
  an existing mapping or saved layout with a regression test.

## Verification

Run the tests and build the app from the repository root.

```sh
swift test
zsh build.sh
```

For changes to an integration, check hardware reconnect, send and receive
on the `Launchpad Cue Bridge` MIDI port, and test the affected action in
rekordbox. The core tests exercise command generation, release semantics
and feedback without that setup.
