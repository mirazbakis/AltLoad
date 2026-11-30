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

    private var driving: Task<Void, Never>?
    /// iOS goes back to the real location as soon as AltLoad is suspended.
    private let keepAlive = KeepAlive()

    /// Moves along a route at `speed` metres a second, then stays at its end.
    func drive(_ route: GPXRoute, speed: CLLocationSpeed) {
        simulate(route.points[0])
        driving = Task {
            while !Task.isCancelled, case .starting = state { try? await Task.sleep(for: .milliseconds(300)) }
            let started = Date.now
            let length = route.length
            while !Task.isCancelled, case .active = state {
                let gone = Date.now.timeIntervalSince(started) * speed
                move(to: route.position(after: gone))
                if gone >= length { return }
                try? await Task.sleep(for: .seconds(1))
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
        }
    }

    /// Stays where the route got to.
    func stopDriving() { driving?.cancel() }

    /// Ends the session; iOS goes back to the real location.
    func stop() {
        driving?.cancel()
        stopRequested = true
        altload_location_stop()
        if case .failed = state { state = .idle }
    }
}
