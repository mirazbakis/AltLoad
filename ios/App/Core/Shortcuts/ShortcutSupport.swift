import AppIntents
import Foundation
@preconcurrency import UserNotifications

/// An error Shortcuts can show. It ignores LocalizedError.
struct ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    let message: String

    init(_ message: String) { self.message = message }
    init(_ error: Error) { message = error.localizedDescription }

    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

enum ShortcutSupport {
    /// iOS ends an action that hasn't returned in about 30 seconds.
    static let patience: Duration = .seconds(24)

    /// What every action that reaches this iPhone needs.
    @MainActor
    static func requireDevice() throws -> SavedPairing {
        guard let pairing = PairingStore.shared.selfPairing else { throw ShortcutError(DeviceOps.OpError.noPairing) }
        guard LoopbackVPN.canReachDevice else { throw ShortcutError(DeviceOps.OpError.vpnOff) }
        return pairing
    }

    /// Runs `work` to its end, but stops waiting for it after `patience`. Nil means it's
    /// still going; its result then arrives in a notification.
    @MainActor
    static func run(title: String, _ work: @escaping @MainActor () async -> String) async -> String? {
        let keepAlive = KeepAlive()
        keepAlive.startAudio()
        let state = RunState()
        Task { @MainActor in
            let text = await work()
            keepAlive.stopAudio()
            state.result = text
            if state.leftBehind { notify(title: title, body: text) }
        }
        let clock = ContinuousClock()
        let deadline = clock.now + patience
        while state.result == nil, clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
        if state.result == nil { state.leftBehind = true }
        return state.result
    }

    @MainActor
    private final class RunState {
        var result: String?
        var leftBehind = false
    }

    private static func notify(title: String, body: String) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "altload.shortcut.\(UUID().uuidString)", content: content, trigger: nil))
        }
    }
}

// MARK: - Entities

/// An app AltLoad signed.
struct SignedAppEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "AltLoad App"
    static let defaultQuery = SignedAppQuery()

    let id: String

    @Property(title: "Name")
    var name: String
    @Property(title: "Bundle ID")
    var bundleID: String
    @Property(title: "Version")
    var version: String
    @Property(title: "Expires")
    var expires: Date?
    @Property(title: "Days Left")
    var daysLeft: Int?

    init(_ app: InstalledApp) {
        id = app.bundleID
        name = app.name
        bundleID = app.bundleID
        version = app.version
        expires = app.expiration
        daysLeft = app.daysLeft
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(id)")
    }
}

struct SignedAppQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [SignedAppEntity] {
        InstallController.shared.apps.filter { identifiers.contains($0.bundleID) }.map(SignedAppEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [SignedAppEntity] {
        InstallController.shared.apps.map(SignedAppEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [SignedAppEntity] {
        InstallController.shared.apps
            .filter { $0.name.localizedCaseInsensitiveContains(string) || $0.bundleID.localizedCaseInsensitiveContains(string) }
            .map(SignedAppEntity.init)
    }
}

/// A spot saved in Tools › Location.
struct SavedPlaceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Saved Place"
    static let defaultQuery = SavedPlaceQuery()

    let place: SavedPlace
    var id: UUID { place.id }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(place.name)")
    }
}

struct SavedPlaceQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [SavedPlaceEntity] {
        SavedPlace.load().filter { identifiers.contains($0.id) }.map(SavedPlaceEntity.init)
    }

    func suggestedEntities() async throws -> [SavedPlaceEntity] {
        SavedPlace.load().map(SavedPlaceEntity.init)
    }

    func entities(matching string: String) async throws -> [SavedPlaceEntity] {
        SavedPlace.load().filter { $0.name.localizedCaseInsensitiveContains(string) }.map(SavedPlaceEntity.init)
    }
}

/// The stores and apps on the Install tab.
struct StoreEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Store"
    static let defaultQuery = StoreQuery()

    let store: StoreApp
    var id: String { store.rawValue }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(store.name)", subtitle: "\(store.channel)")
    }
}

struct StoreQuery: EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [StoreEntity] {
        identifiers.compactMap(StoreApp.init).map(StoreEntity.init)
    }

    func allEntities() async throws -> [StoreEntity] {
        StoreApp.allCases.map(StoreEntity.init)
    }
}
