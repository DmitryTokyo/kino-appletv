import Foundation

/// Держит недавние запросы в памяти. Файл появляется только при проблеме с воспроизведением.
final class PlaybackDiagnostics: @unchecked Sendable {
    private static let disk = DispatchQueue(label: "kinotv.playback-diagnostics")
    private let lock = NSLock()
    private let clock = ContinuousClock()
    private let started = ContinuousClock.now
    private let directory: URL
    private let context: String
    private var events: [String] = []
    private var incident: (name: String, initial: [String])?

    init(context: String, directory: URL = .cachesDirectory.appendingPathComponent("PlaybackDiagnostics")) {
        self.context = context
        self.directory = directory
    }

    /// Один и тот же путь сопоставляется в прокси и AVPlayer без сохранения URL.
    static func resourceID(_ path: String) -> String {
        String(UInt(bitPattern: path.hashValue), radix: 16)
    }

    func record(_ event: String) {
        lock.withLock {
            let elapsed = started.duration(to: clock.now).components
            let milliseconds = elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
            events.append("+\(milliseconds)ms \(event)")
            if events.count > 80 { events.removeFirst() }
        }
    }

    func report(_ state: String, now: Date = Date(), completion: (@Sendable () -> Void)? = nil) {
        lock.withLock {
            let isFirstReport = incident == nil
            let first = incident ?? (
                name: "\(now.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))-\(UUID().uuidString).txt",
                initial: ["\(now.ISO8601Format()) \(state)"] + events
            )
            incident = first
            let recent = isFirstReport ? [] : ["Последние события", "\(now.ISO8601Format()) \(state)"] + events
            let text = ([context] + first.initial + recent).joined(separator: "\n")
            Self.disk.async { [directory] in
                defer { completion?() }
                Self.write(text, name: first.name, to: directory)
            }
        }
    }

    private static func write(_ text: String, name: String, to directory: URL) {
        do {
            let files = FileManager.default
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
            let reports = try files.contentsOfDirectory(atPath: directory.path)
                .filter { $0.hasSuffix(".txt") }
                .sorted(by: >)
            for old in reports.dropFirst(8) {
                try files.removeItem(at: directory.appendingPathComponent(old))
            }
        } catch {
            let failure = error as NSError
            NSLog("kinotv-player: diagnostics write failed %@ %ld", failure.domain, failure.code)
        }
    }

    func endIncident() {
        lock.withLock { incident = nil }
    }
}
