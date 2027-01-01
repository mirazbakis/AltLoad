import AltLoadFFI
import Foundation

/// What apps write to iOS's log while they run.
@MainActor
final class LiveLogs: ObservableObject {
    static let shared = LiveLogs()

    struct Line: Identifiable, Decodable, Equatable {
        var id = 0
        let time: Double
        let process: String
        let level: String
        let category: String
        let text: String

        private enum CodingKeys: String, CodingKey { case time, process, level, category, text }
        var date: Date { Date(timeIntervalSince1970: time) }
        var isProblem: Bool { level == "error" || level == "fault" }
        var plain: String { "\(date.formatted(.iso8601)) \(process) [\(level)] \(text)" }
    }

    private struct Batch: Decodable { let lines: [Line]; let missed: Int }

    @Published private(set) var lines: [Line] = []
    @Published private(set) var running = false
    @Published private(set) var missed = 0
    @Published var problem: String?
    private var next = 0
    private static let most = 3000
    private static let queue = DispatchQueue(label: "altload.live-logs", qos: .userInitiated)

    /// `process` is the name of an app's executable, or nil for everything.
    func start(process: String?) {
        guard !running else { return }
        running = true
        problem = nil
        let keepAlive = KeepAlive()
        keepAlive.startAudio()
        Task {
            defer {
                running = false
                keepAlive.stopAudio()
            }
            do {
                try await DeviceOps.run(["op": "watch_logs", "processes": process.map { [$0] } ?? []], on: Self.queue) { [weak self] text, _ in
                    guard let batch = try? JSONDecoder().decode(Batch.self, from: Data(text.utf8)) else { return }
                    self?.take(batch)
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    func stop() { altload_logs_stop() }

    func clear() {
        lines = []
        missed = 0
    }

    private func take(_ batch: Batch) {
        missed += batch.missed
        guard !batch.lines.isEmpty else { return }
        lines += batch.lines.map {
            var line = $0
            next += 1
            line.id = next
            return line
        }
        if lines.count > Self.most { lines.removeFirst(lines.count - Self.most) }
    }

    func file(_ shown: [Line]) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad live logs.txt")
        let text = shown.map(\.plain).joined(separator: "\n")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)) == nil ? nil : url
    }
}
