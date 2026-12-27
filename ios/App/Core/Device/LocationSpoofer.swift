import AltLoadFFI
import CoreLocation
import Foundation

/// Simulates this iPhone's location through DVT until stopped. The device only
/// keeps a simulated location while the connection is open, so the session holds
/// a tunnel on its own queue; the background keep-alive helps it survive.
@MainActor
final class LocationSpoofer: ObservableObject {
    static let shared = LocationSpoofer()

    enum State: Equatable {
        case idle
        case starting(String)
        case active(CLLocationCoordinate2D)
        case failed(String)

        static func == (a: State, b: State) -> Bool {
            switch (a, b) {
            case (.idle, .idle): true
            case let (.starting(x), .starting(y)): x == y
            case let (.active(x), .active(y)): x.latitude == y.latitude && x.longitude == y.longitude
            case let (.failed(x), .failed(y)): x == y
            default: false
            }
        }
    }

    @Published private(set) var state: State = .idle
    /// Stop pressed before the session was up; it's stopped again once it is.
    private var stopRequested = false

    var isRunning: Bool {
        switch state {
        case .starting, .active: true
        default: false
        }
    }

    private init() {}

    /// What happens at the last point of a route.
    enum RouteEnd: String, CaseIterable, Identifiable {
        case stay, again, back, stop
        var id: String { rawValue }
        var title: String {
            switch self {
            case .stay: String(localized: "Stay There")
            case .again: String(localized: "Start Again")
            case .back: String(localized: "Go Back and Forth")
            case .stop: String(localized: "Use the Real Location")
            }
        }
    }

    @Published private(set) var isDriving = false
    @Published private(set) var isPaused = false
    /// How much of the route is done, 0 to 1.
    @Published private(set) var routeProgress = 0.0
    /// When the simulation ends by itself.
    @Published private(set) var stopsAt: Date?
    private var stopTimer: Task<Void, Never>?
    private var drifting: Task<Void, Never>?

    /// A phone lying still never reports exactly the same spot. With this on, the pin moves
    /// a metre or two around where it was put.
    static let driftKey = "location.drift"

    private var driving: Task<Void, Never>?
    /// iOS goes back to the real location as soon as AltLoad is suspended.
    private let keepAlive = KeepAlive()

    /// Moves along a route at `speed` metres a second.
    func drive(_ route: GPXRoute, speed: CLLocationSpeed, end: RouteEnd = .stay) {
        simulate(route.points[0])
        drifting?.cancel()
        isDriving = true
        isPaused = false
        routeProgress = 0
        driving = Task {
            while !Task.isCancelled, case .starting = state { try? await Task.sleep(for: .milliseconds(300)) }
            let length = max(route.length, 1)
            var gone = 0.0
            var forward = true
            var last = Date.now
            while !Task.isCancelled, case .active = state {
                let now = Date.now
                if !isPaused { gone += now.timeIntervalSince(last) * speed }
                last = now
                move(to: route.position(after: forward ? gone : length - gone))
                routeProgress = min(gone / length, 1)
                if gone >= length {
                    switch end {
                    case .stay: finishDriving(); return
                    case .stop: stop(); return
                    case .again: gone = 0
                    case .back: gone = 0; forward.toggle()
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
            if !Task.isCancelled { finishDriving() }
        }
    }

    func setPaused(_ paused: Bool) {
        guard isDriving else { return }
        isPaused = paused
    }

    private func finishDriving() {
        isDriving = false
        isPaused = false
    }

    /// Goes back to the real location after `seconds`, or never with nil.
    func stop(after seconds: TimeInterval?) {
        stopTimer?.cancel()
        stopsAt = seconds.map { Date.now.addingTimeInterval($0) }
        guard let seconds else { return }
        stopTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { stop() }
        }
    }

    /// Small steps around `center` until the pin moves.
    private func drift(around center: CLLocationCoordinate2D) {
        drifting?.cancel()
        guard UserDefaults.standard.bool(forKey: Self.driftKey) else { return }
        drifting = Task {
            while !Task.isCancelled, isRunning {
                try? await Task.sleep(for: .seconds(.random(in: 4...9)))
                guard !Task.isCancelled, case .active = state else { continue }
                let metres = Double.random(in: 0...2), angle = Double.random(in: 0..<(2 * .pi))
                let latitude = center.latitude + metres * cos(angle) / 111_320
                let longitude = center.longitude + metres * sin(angle) / (111_320 * max(cos(center.latitude * .pi / 180), 0.01))
                // The pin on the map stays where it was put.
                altload_location_update(latitude, longitude)
            }
        }
    }

    private func move(to coordinate: CLLocationCoordinate2D) {
        altload_location_update(coordinate.latitude, coordinate.longitude)
        state = .active(coordinate)
    }

    /// Starts simulating `coordinate`, or moves a running session there.
    func simulate(_ coordinate: CLLocationCoordinate2D) {
        driving?.cancel()
        finishDriving()
        drift(around: coordinate)
        if isRunning {
            altload_location_update(coordinate.latitude, coordinate.longitude)
            state = .active(coordinate)
            return
        }
        stopRequested = false
        state = .starting(String(localized: "Opening device link…"))
        keepAlive.startAudio()
        Task {
            defer { keepAlive.stopAudio() }
            do {
                let dir = try await DeveloperDiskImage.ensureDownloaded { stage, _ in
                    self.state = .starting(stage)
                }
                // Returns only once stopped.
                try await DeviceOps.run(
                    ["op": "simulate_location", "lat": coordinate.latitude, "lon": coordinate.longitude, "ddiDir": dir.path],
                    on: DeviceOps.longRunningQueue
                ) { stage, _ in
                    guard self.isRunning else { return }
                    if stage == String(localized: "Simulating location") {
                        if self.stopRequested { altload_location_stop(); return }
                        if case .starting = self.state { self.state = .active(coordinate) }
                    } else {
                        self.state = .starting(stage)
                    }
                }
                state = .idle
            } catch {
                state = .failed(error.localizedDescription)
            }
            stop(after: nil)
        }
    }

    /// Stays where the route got to.
    func stopDriving() {
        driving?.cancel()
        finishDriving()
    }

    /// Ends the session; iOS goes back to the real location.
    func stop() {
        driving?.cancel()
        finishDriving()
        drifting?.cancel()
        stop(after: nil)
        stopRequested = true
        altload_location_stop()
        if case .failed = state { state = .idle }
    }
}
