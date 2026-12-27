import BridgeCore
import Foundation

enum SeratoPreset {
    static func install() throws -> URL {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/_Serato_/MIDI/xml", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = Data(SeratoProfile.xml().utf8)
        let base = "Launchpad Cue Bridge Serato"
        for index in 1...999 {
            let name = index == 1 ? base : "\(base) \(index)"
            let url = directory.appendingPathComponent(name).appendingPathExtension("xml")
            if FileManager.default.fileExists(atPath: url.path) {
                if try Data(contentsOf: url) == data { return url }
                continue
            }
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
