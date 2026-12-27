import AppKit

final class SeratoCueReader {
    struct Track: Equatable {
        let url: URL
        let colors: [Int: UInt32]
    }

    private struct CachedColors {
        let modified: Date
        let size: Int
        let colors: [Int: UInt32]?
    }

    private let queue = DispatchQueue(label: "LaunchpadCueBridge.SeratoCueReader", qos: .utility)
    private let onUpdate: ([Int: Track]) -> Void
    private var timer: DispatchSourceTimer?
    private var pid: pid_t?
    private var logURL: URL?
    private var logOffset: UInt64 = 0
    private var partialLine = Data()
    private var deckURLs = [Int: URL]()
    private var cache = [URL: CachedColors]()
    private var previous = [Int: Track]()

    init(onUpdate: @escaping ([Int: Track]) -> Void) {
        self.onUpdate = onUpdate
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(1250), leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.poll() }
        self.timer = timer
        timer.resume()
    }

    deinit { timer?.cancel() }

    private func poll() {
        let currentPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.serato.seratodj")
            .first?.processIdentifier
        if pid != currentPID {
            pid = currentPID
            logURL = nil
            resetLog()
            cache.removeAll()
        }
        guard let pid else { publish([:]); return }
        readDeckLog(for: pid)
        guard !deckURLs.isEmpty else { publish([:]); return }

        // A log entry can outlive a deck eject. Require Serato to still have the file open.
        let openFiles = openAudioFiles(for: pid)
        var tracks = [Int: Track]()
        for (deck, url) in deckURLs where openFiles.contains(url) {
            if let colors = colors(in: url) { tracks[deck] = Track(url: url, colors: colors) }
        }
        cache = cache.filter { openFiles.contains($0.key) }
        publish(tracks)
    }

    private func publish(_ tracks: [Int: Track]) {
        guard tracks != previous else { return }
        previous = tracks
        DispatchQueue.main.async { [onUpdate] in onUpdate(tracks) }
    }

    private func resetLog() {
        logOffset = 0
        partialLine.removeAll()
        deckURLs.removeAll()
    }

    private func readDeckLog(for pid: pid_t) {
        if logURL == nil {
            let directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Music/_Serato_/Logs", isDirectory: true)
            let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            logURL = urls?.filter { $0.lastPathComponent.hasSuffix(".\(pid).log") }
                .max { $0.lastPathComponent < $1.lastPathComponent }
        }
        guard let logURL, let file = try? FileHandle(forReadingFrom: logURL) else { return }
        defer { try? file.close() }
        do {
            let end = try file.seekToEnd()
            if end < logOffset { resetLog() }
            guard logOffset < end else { return }
            let start = max(logOffset, end > 4_194_304 ? end - 4_194_304 : 0)
            if start != logOffset { partialLine.removeAll() }
            try file.seek(toOffset: start)
            let data = try file.read(upToCount: Int(end - start)) ?? Data()
            logOffset = start + UInt64(data.count)
            partialLine.append(data)
            guard let lastNewline = partialLine.lastIndex(of: 10) else {
                if partialLine.count > 16_384 { partialLine.removeAll() }
                return
            }
            for line in partialLine.prefix(through: lastNewline).split(separator: 10) {
                readDeckLine(String(decoding: line, as: UTF8.self))
            }
            partialLine = Data(partialLine.suffix(from: lastNewline + 1))
            if partialLine.count > 16_384 { partialLine.removeAll() }
        } catch { return }
    }

    private func readDeckLine(_ line: String) {
        guard let start = line.range(of: "Creating audio cache store resource for 'cache:"),
              let marker = line.range(of: ":deck_", options: .backwards),
              start.upperBound < marker.lowerBound else { return }
        let suffix = line[marker.upperBound...]
        guard let deck = suffix.first?.wholeNumberValue, (0..<2).contains(deck),
              suffix.dropFirst().hasPrefix("_instrumental?") else { return }
        let path = String(line[start.upperBound..<marker.lowerBound])
        guard path.hasPrefix("/") else { deckURLs.removeValue(forKey: deck); return }
        deckURLs[deck] = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }

    private func openAudioFiles(for pid: pid_t) -> Set<URL> {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        task.arguments = ["-n", "-P", "-a", "-p", String(pid), "-F0n"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return [] }
        let supported = Set(["flac", "mp3", "aiff", "aif", "wav", "wave"])
        return Set(data.split(separator: 0).compactMap { field in
            guard field.starts(with: [110, 47]),
                  let path = String(bytes: field.dropFirst(), encoding: .utf8) else { return nil }
            let url = URL(fileURLWithPath: path)
            guard supported.contains(url.pathExtension.lowercased()) else { return nil }
            return url.resolvingSymlinksInPath()
        })
    }

    private func colors(in url: URL) -> [Int: UInt32]? {
        guard let properties = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = properties[.modificationDate] as? Date,
              let size = properties[.size] as? Int else { return nil }
        if let entry = cache[url], entry.modified == modified, entry.size == size { return entry.colors }
        let colors = SeratoAudioTags.colors(in: url)
        cache[url] = CachedColors(modified: modified, size: size, colors: colors)
        return colors
    }
}
