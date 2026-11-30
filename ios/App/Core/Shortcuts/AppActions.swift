import AppIntents
import Foundation
import UniformTypeIdentifiers

// Shortcuts actions for installing and refreshing.

@MainActor
private func refresh(_ app: InstalledApp) async -> String {
    let account = app.appleID ?? AppleIDStore.email
    guard !account.isEmpty, let password = AppleIDStore.password(for: account) else {
        return String(localized: "\(app.name): save its Apple ID's password in AltLoad first.")
    }
    guard app.refreshTarget != nil else {
        return String(localized: "\(app.name): AltLoad no longer has its IPA. Install it again.")
    }
    AppLog.shared.info(.install, "Shortcut: refresh \(app.name)")
    let result = await InstallController.shared.refreshQuietly(app, credentials: AppleIDCredentials(email: account, password: password))
    switch result {
    case .success(let refreshed):
        guard let expiration = refreshed.expiration else { return String(localized: "\(app.name) was refreshed") }
        return String(localized: "\(app.name) works until \(expiration.formatted(date: .abbreviated, time: .omitted)).")
    case .failure(.busy):
        return String(localized: "\(app.name): AltLoad is busy with another install.")
    case .failure(.vpnOff):
        return String(localized: "\(app.name): LocalDevVPN is off.")
    case .failure(.failed(let reason)):
        return "\(app.name): \(reason)"
    }
}

private let stillRefreshing = String(localized: "Still refreshing. AltLoad sends a notification when it's done.")

struct RefreshAllAppsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh All Apps"
    static let description = IntentDescription("Refreshes every app AltLoad signed, in the background. LocalDevVPN has to be on and the Apple ID's password saved.", categoryName: "Apps")

    @Parameter(title: "Only If Expiring Within (Days)", description: "Leave it empty to refresh everything.", inclusiveRange: (1, 365))
    var days: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Refresh all apps") { \.$days }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        _ = try ShortcutSupport.requireDevice()
        let limit = days
        let due = InstallController.shared.apps.filter { app in
            guard let limit, let expiration = app.expiration else { return true }
            return expiration <= .now.addingTimeInterval(Double(limit) * 24 * 60 * 60)
        }
        guard !due.isEmpty else {
            let text = limit == nil ? String(localized: "AltLoad hasn't installed any apps yet.") : String(localized: "Nothing needs a refresh yet.")
            return .result(value: text, dialog: "\(text)")
        }
        let text = await ShortcutSupport.run(title: String(localized: "Refresh All Apps")) {
            var lines: [String] = []
            for app in due { lines.append(await refresh(app)) }
            return lines.joined(separator: "\n")
        } ?? stillRefreshing
        return .result(value: text, dialog: "\(text)")
    }
}

struct RefreshAppIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh App"
    static let description = IntentDescription("Refreshes one app AltLoad signed, in the background. LocalDevVPN has to be on and the Apple ID's password saved.", categoryName: "Apps")

    @Parameter(title: "App")
    var app: SignedAppEntity

    static var parameterSummary: some ParameterSummary { Summary("Refresh \(\.$app)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        _ = try ShortcutSupport.requireDevice()
        guard let installed = InstallController.shared.apps.first(where: { $0.bundleID == app.id }) else {
            throw ShortcutError(String(localized: "AltLoad didn't install this app."))
        }
        let text = await ShortcutSupport.run(title: installed.name) { await refresh(installed) } ?? stillRefreshing
        return .result(value: text, dialog: "\(text)")
    }
}

struct GetSignedAppsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Apps"
    static let description = IntentDescription("The apps AltLoad signed, with their version and when they expire.", categoryName: "Apps")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[SignedAppEntity]> {
        .result(value: InstallController.shared.apps.map(SignedAppEntity.init))
    }
}

struct GetDaysLeftIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Days Left"
    static let description = IntentDescription("How many days until an app expires, or until the first of them does.", categoryName: "Apps")

    @Parameter(title: "App", description: "Leave it empty for the app that expires first.")
    var app: SignedAppEntity?

    static var parameterSummary: some ParameterSummary { Summary("Get days left for \(\.$app)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let apps = InstallController.shared.apps.filter { $0.expiration != nil && (app == nil || $0.bundleID == app?.id) }
        guard let first = apps.min(by: { $0.expiration! < $1.expiration! }), let days = first.daysLeft else {
            throw ShortcutError(String(localized: "AltLoad hasn't installed any apps yet."))
        }
        let until = first.expiration!.formatted(date: .abbreviated, time: .omitted)
        return .result(value: days, dialog: "\(String(localized: "\(first.name) works until \(until)."))")
    }
}

struct InstallStoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Install Store"
    static let description = IntentDescription("Opens AltLoad's install screen for a store or app.", categoryName: "Apps")
    static let openAppWhenRun = true

    @Parameter(title: "Store")
    var store: StoreEntity

    static var parameterSummary: some ParameterSummary { Summary("Install \(\.$store)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !InstallController.shared.isBusy else { throw ShortcutError(String(localized: "AltLoad is busy with another install.")) }
        InstallController.shared.begin(.store(store.store))
        return .result()
    }
}

struct InstallIPAIntent: AppIntent {
    static let title: LocalizedStringResource = "Install IPA"
    static let description = IntentDescription("Opens AltLoad's install screen for an IPA file.", categoryName: "Apps")
    static let openAppWhenRun = true

    // An IPA can come as a plain zip or data, depending on where it's from.
    @Parameter(title: "IPA", supportedTypeIdentifiers: ["com.apple.itunes.ipa", "public.zip-archive", "public.data"])
    var file: IntentFile

    static var parameterSummary: some ParameterSummary { Summary("Install \(\.$file)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard !InstallController.shared.isBusy else { throw ShortcutError(String(localized: "AltLoad is busy with another install.")) }
        do {
            let ipa: URL
            if let url = file.fileURL, url.pathExtension.lowercased() == "ipa" {
                ipa = try StoreCatalog.importIPA(from: url)
            } else {
                let name = (file.filename as NSString).lastPathComponent
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent(name.lowercased().hasSuffix(".ipa") ? name : name + ".ipa")
                try file.data.write(to: copy)
                defer { try? FileManager.default.removeItem(at: copy) }
                ipa = try StoreCatalog.importIPA(from: copy)
            }
            InstallController.shared.begin(.ipa(ipa))
        } catch {
            throw ShortcutError(error)
        }
        return .result()
    }
}

struct InstallLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Install IPA from Link"
    static let description = IntentDescription("Opens AltLoad with a link to an IPA, to review before anything downloads.", categoryName: "Apps")
    static let openAppWhenRun = true

    @Parameter(title: "Link")
    var link: URL

    static var parameterSummary: some ParameterSummary { Summary("Install the IPA at \(\.$link)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard link.scheme?.lowercased() == "https" else { throw ShortcutError(String(localized: "The link has to start with https://")) }
        ShortcutRouter.shared.tab = .install
        InstallLink.shared.text = link.absoluteString
        InstallLink.shared.isPresented = true
        return .result()
    }
}

/// Switches tabs for actions that open AltLoad.
@MainActor
final class ShortcutRouter: ObservableObject {
    static let shared = ShortcutRouter()
    @Published var tab: AppTab?
    private init() {}
}
