import AppIntents
import CoreLocation
import Foundation
import MapKit
import UniformTypeIdentifiers

// Shortcuts actions for the location, the loopback VPN, pairing files and sign-in.

// MARK: - Location

/// Waits for the simulated location to take hold, so the next action can rely on it.
@MainActor
private func moveTo(_ coordinate: CLLocationCoordinate2D) async throws {
    _ = try ShortcutSupport.requireDevice()
    guard CLLocationCoordinate2DIsValid(coordinate) else {
        throw ShortcutError(String(localized: "Those coordinates aren't a place on Earth."))
    }
    AppLog.shared.info(.app, "Shortcut: set location")
    let spoofer = LocationSpoofer.shared
    spoofer.simulate(coordinate)
    let clock = ContinuousClock()
    let deadline = clock.now + ShortcutSupport.patience
    while clock.now < deadline {
        switch spoofer.state {
        case .active: return
        case .failed(let message): throw ShortcutError(message)
        case .idle: throw ShortcutError(String(localized: "The location session ended."))
        case .starting: try? await Task.sleep(for: .milliseconds(250))
        }
    }
    throw ShortcutError(String(localized: "AltLoad is still connecting. Open it to see how it's going."))
}

struct SetLocationIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Location"
    static let description = IntentDescription("Simulates this iPhone's location at a place, until it's reset.", categoryName: "Location")

    @Parameter(title: "Place")
    var place: CLPlacemark

    static var parameterSummary: some ParameterSummary { Summary("Set location to \(\.$place)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let coordinate = place.location?.coordinate else {
            throw ShortcutError(String(localized: "That place has no coordinates."))
        }
        try await moveTo(coordinate)
        return .result()
    }
}

struct SetCoordinatesIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Location to Coordinates"
    static let description = IntentDescription("Simulates this iPhone's location at a latitude and longitude, until it's reset.", categoryName: "Location")

    @Parameter(title: "Latitude", inclusiveRange: (-90, 90))
    var latitude: Double
    @Parameter(title: "Longitude", inclusiveRange: (-180, 180))
    var longitude: Double

    static var parameterSummary: some ParameterSummary { Summary("Set location to \(\.$latitude), \(\.$longitude)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await moveTo(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        return .result()
    }
}

struct GoToSavedPlaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Go to Saved Place"
    static let description = IntentDescription("Simulates this iPhone's location at a place saved in AltLoad, until it's reset.", categoryName: "Location")

    @Parameter(title: "Place")
    var place: SavedPlaceEntity

    static var parameterSummary: some ParameterSummary { Summary("Go to \(\.$place)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await moveTo(place.place.coordinate)
        return .result()
    }
}

struct ResetLocationIntent: AppIntent {
    static let title: LocalizedStringResource = "Reset Location"
    static let description = IntentDescription("Goes back to this iPhone's real location.", categoryName: "Location")

    @MainActor
    func perform() async throws -> some IntentResult {
        LocationSpoofer.shared.stop()
        return .result()
    }
}

struct IsLocationSimulatedIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Location Simulated"
    static let description = IntentDescription("Whether AltLoad is simulating this iPhone's location.", categoryName: "Location")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: LocationSpoofer.shared.isRunning)
    }
}

// MARK: - the loopback VPN

struct IsVPNOnIntent: AppIntent {
    static let title: LocalizedStringResource = "Is the AltLoad VPN On"
    static let description = IntentDescription("Whether AltLoad can reach this iPhone through the AltLoad VPN.", categoryName: "Device")

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        .result(value: LoopbackVPN.isActive)
    }
}

struct TurnOnVPNIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn On AltLoad VPN"
    static let description = IntentDescription("Turns on the AltLoad VPN with your AltLoad VPN shortcut, or shows how to set it up.", categoryName: "Device")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !LoopbackVPN.isActive else { return .result() }
        LoopbackVPN.turnOn()
        // Turning on takes a moment, and the next action likely needs it.
        for _ in 0..<40 where !LoopbackVPN.isActive { try? await Task.sleep(for: .milliseconds(500)) }
        guard LoopbackVPN.isActive else { throw ShortcutError(DeviceOps.OpError.vpnOff) }
        return .result()
    }
}

// MARK: - Pairing files

struct GetPairingFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Pairing File"
    static let description = IntentDescription("This iPhone's pairing file. Anyone who has it can control this iPhone over the same network, so keep it private.", categoryName: "Device")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        guard let pairing = PairingStore.shared.selfPairing else { throw ShortcutError(DeviceOps.OpError.noPairing) }
        do {
            return .result(value: IntentFile(data: try Data(contentsOf: pairing.fileURL), filename: PairingPaths.fileName, type: .propertyList))
        } catch {
            throw ShortcutError(error)
        }
    }
}

struct PlacePairingFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Place Pairing File"
    static let description = IntentDescription("Puts this iPhone's pairing file where a sideloaded app looks for it.", categoryName: "Device")

    @Parameter(title: "App")
    var app: JITAppEntity

    static var parameterSummary: some ParameterSummary { Summary("Place the pairing file in \(\.$app)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let pairing = try ShortcutSupport.requireDevice()
        do {
            try await PairingDestination.place(pairing.fileURL, in: app.id)
        } catch {
            throw ShortcutError(error)
        }
        return .result()
    }
}

// MARK: - Sign-in

struct FixSideStoreSignInIntent: AppIntent {
    static let title: LocalizedStringResource = "Fix SideStore Sign-In"
    static let description = IntentDescription("Gives SideStore the sign-in settings Apple accepts, for when it shows error 503. Sign in again in SideStore afterwards.", categoryName: "Sign-In")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        _ = try ShortcutSupport.requireDevice()
        do {
            let found = try await DeviceOps.listApps(interactive: false)
                .filter { $0.debuggable && PairingDestination.isSideStore($0.bundleID) }
            guard !found.isEmpty else { throw ShortcutError(String(localized: "SideStore isn't on this iPhone.")) }
            for app in found { try await PairingDestination.fixSignIn(in: app.bundleID, interactive: false) }
        } catch let error as ShortcutError {
            throw error
        } catch {
            throw ShortcutError(error)
        }
        return .result(dialog: "\(PairingDestination.fixSignInNote)")
    }
}

struct CheckAnisetteIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Anisette Servers"
    static let description = IntentDescription("The anisette servers that answer and that Apple accepts, best first. Doesn't sign in.", categoryName: "Sign-In")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        let report = await AnisetteServers.shared.report()
        return .result(value: report.filter(\.accepted).map { "\($0.server.name): \($0.server.address)" })
    }
}

// MARK: - Log

struct GetLogIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Log"
    static let description = IntentDescription("What AltLoad did, without personal details, for a bug report.", categoryName: "Device")

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: AppLog.shared.text())
    }
}

// MARK: - Routes and places

struct PlayRouteIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Route"
    static let description = IntentDescription("Moves the simulated location along a route file, then stays at its end.", categoryName: "Location")

    @Parameter(title: "Route", supportedTypeIdentifiers: ["public.xml", "public.json", "public.plain-text", "public.data"])
    var file: IntentFile
    @Parameter(title: "Speed (km/h)", default: 5, inclusiveRange: (1, 300))
    var speed: Double

    static var parameterSummary: some ParameterSummary { Summary("Play \(\.$file) at \(\.$speed) km/h") }

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try ShortcutSupport.requireDevice()
        guard let route = GPXRoute(data: file.data) else {
            throw ShortcutError(String(localized: "That file has no route AltLoad can read."))
        }
        LocationSpoofer.shared.drive(route, speed: speed / 3.6)
        return .result()
    }
}

struct TravelIntent: AppIntent {
    static let title: LocalizedStringResource = "Travel to Place"
    static let description = IntentDescription("Moves the simulated location along the roads from one place to another.", categoryName: "Location")

    @Parameter(title: "From")
    var origin: CLPlacemark
    @Parameter(title: "To")
    var destination: CLPlacemark
    @Parameter(title: "Speed (km/h)", default: 50, inclusiveRange: (1, 300))
    var speed: Double
    @Parameter(title: "On Foot", default: false)
    var onFoot: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Travel from \(\.$origin) to \(\.$destination) at \(\.$speed) km/h") { \.$onFoot }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try ShortcutSupport.requireDevice()
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(placemark: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(placemark: destination))
        request.transportType = onFoot ? .walking : .automobile
        let line: MKPolyline
        do {
            guard let found = try await MKDirections(request: request).calculate().routes.first?.polyline else {
                throw ShortcutError(String(localized: "There's no route between those places."))
            }
            line = found
        } catch let error as ShortcutError {
            throw error
        } catch {
            throw ShortcutError(error)
        }
        var points = [CLLocationCoordinate2D](repeating: .init(), count: line.pointCount)
        line.getCoordinates(&points, range: NSRange(location: 0, length: line.pointCount))
        guard points.count > 1 else { throw ShortcutError(String(localized: "There's no route between those places.")) }
        LocationSpoofer.shared.drive(GPXRoute(points: points), speed: speed / 3.6)
        return .result()
    }
}

struct StopRouteIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Route"
    static let description = IntentDescription("Stops moving, and stays at the simulated location reached so far.", categoryName: "Location")

    @MainActor
    func perform() async throws -> some IntentResult {
        LocationSpoofer.shared.stopDriving()
        return .result()
    }
}

struct GetLocationIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Simulated Location"
    static let description = IntentDescription("The latitude and longitude being simulated.", categoryName: "Location")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String?> {
        guard case .active(let coordinate) = LocationSpoofer.shared.state else { return .result(value: nil) }
        return .result(value: "\(coordinate.latitude), \(coordinate.longitude)")
    }
}

struct SavePlaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Save Place"
    static let description = IntentDescription("Saves a place in AltLoad's Location tool.", categoryName: "Location")

    @Parameter(title: "Name")
    var name: String
    @Parameter(title: "Place")
    var place: CLPlacemark

    static var parameterSummary: some ParameterSummary { Summary("Save \(\.$place) as \(\.$name)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let coordinate = place.location?.coordinate else {
            throw ShortcutError(String(localized: "That place has no coordinates."))
        }
        SavedPlace.save(SavedPlace.load() + [SavedPlace(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)])
        return .result()
    }
}

struct RemovePlaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Remove Saved Place"
    static let description = IntentDescription("Removes a place from AltLoad's Location tool.", categoryName: "Location")

    @Parameter(title: "Place")
    var place: SavedPlaceEntity

    static var parameterSummary: some ParameterSummary { Summary("Remove \(\.$place)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        SavedPlace.save(SavedPlace.load().filter { $0.id != place.id })
        return .result()
    }
}

struct ImportPairingFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Import Pairing File"
    static let description = IntentDescription("Uses a pairing file for this iPhone.", categoryName: "Device")

    @Parameter(title: "Pairing File", supportedTypeIdentifiers: ["com.apple.property-list", "public.data"])
    var file: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Import \(\.$file) as this iPhone's pairing file") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let data = file.data
        guard let record = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              record["private_key"] != nil || record["HostID"] != nil else {
            throw ShortcutError(String(localized: "That isn't a pairing file."))
        }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(PairingPaths.fileName)
        defer { try? FileManager.default.removeItem(at: copy) }
        do {
            try data.write(to: copy)
            _ = try PairingStore.shared.importForThisDevice(at: copy)
        } catch {
            throw ShortcutError(error)
        }
        return .result()
    }
}

struct AddSourceIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Source"
    static let description = IntentDescription("Adds an AltStore-format source to AltLoad.", categoryName: "Apps")

    @Parameter(title: "Link")
    var link: String

    static var parameterSummary: some ParameterSummary { Summary("Add the source \(\.$link)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        do { try await AppSources.shared.add(link) } catch { throw ShortcutError(error) }
        return .result()
    }
}

// MARK: - Developer Mode

struct IsDeveloperModeOnIntent: AppIntent {
    static let title: LocalizedStringResource = "Is Developer Mode On"
    static let description = IntentDescription("Whether Developer Mode is on. The VPN has to be on.", categoryName: "Device")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        _ = try ShortcutSupport.requireDevice()
        do { return .result(value: try await DeviceOps.developerMode(.status, interactive: false)) } catch { throw ShortcutError(error) }
    }
}

struct ShowDeveloperModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Developer Mode"
    static let description = IntentDescription("Shows the Developer Mode switch in iOS Settings › Privacy & Security. The VPN has to be on.", categoryName: "Device")

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = try ShortcutSupport.requireDevice()
        do { try await DeviceOps.developerMode(.reveal, interactive: false) } catch { throw ShortcutError(error) }
        return .result()
    }
}
