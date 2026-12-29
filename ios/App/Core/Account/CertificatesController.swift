import AltLoadFFI
import Foundation

/// A development certificate on the signed-in Apple ID's own team.
struct DevCertificate: Identifiable, Hashable, Decodable {
    let serial: String
    let certificateId: String
    let name: String
    let machineName: String
    let machineId: String
    let platform: String
    let type: String
    let maxActive: Int
    let status: String
    let expires: Int64

    var id: String { serial.isEmpty ? certificateId : serial }
    var expiration: Date? { expires > 0 ? Date(timeIntervalSince1970: TimeInterval(expires)) : nil }
    var isExpired: Bool { (expiration ?? .distantFuture) < .now }
    /// Made by AltLoad itself (isideload names the machine after the app).
    var isAltLoad: Bool { CertificateName.isAltLoad(machineName) }
    var displayName: String { machineName.isEmpty ? (name.isEmpty ? String(localized: "Unnamed certificate") : name) : machineName }
}

struct DevAppID: Identifiable, Hashable, Decodable {
    let id: String
    let identifier: String
    let name: String
    let expires: Int64
    var expiration: Date? { expires > 0 ? Date(timeIntervalSince1970: TimeInterval(expires)) : nil }
}

struct DevDevice: Identifiable, Hashable, Decodable {
    let name: String
    let udid: String
    let status: String
    var id: String { udid }
}

struct DevAppGroup: Identifiable, Hashable, Decodable {
    let id: String
    let identifier: String
    let name: String
}

struct AccountOverview: Decodable, Equatable {
    struct AppIDs: Decodable, Equatable {
        let items: [DevAppID]?
        let max: Int?
        let available: Int?
        let error: String?
    }

    let team: DevTeam
    /// Every team on the Apple ID.
    let teams: [DevTeam]?
    /// Set when the chosen team was gone and the first one was used.
    let teamNote: String?
    let certificates: [DevCertificate]
    let appIds: AppIDs
    let devices: [DevDevice]
    let appGroups: [DevAppGroup]?

    /// App IDs that can still be made, counting the ones that freed up after `date`.
    func appIDsLeft(since date: Date) -> Int? {
        guard let available = appIds.available, available >= 0 else { return nil }
        let freed = (appIds.items ?? []).filter { $0.expiration.map { $0 > date && $0 <= .now } ?? false }.count
        return appIds.max.map { min($0, available + freed) } ?? available + freed
    }

    var nextFreeAppID: Date? { (appIds.items ?? []).compactMap(\.expiration).filter { $0 > .now }.min() }

    var certificateLimit: Int? { certificates.map(\.maxActive).max().flatMap { $0 > 0 ? $0 : nil } }
}

/// Lists and revokes the development certificates of the user's own Apple ID,
/// and shows the App IDs and devices on the team. Uses the same Rust session
/// (and 2FA prompts) as installs.
@MainActor
final class CertificatesController: ObservableObject {
    static let shared = CertificatesController()

    enum Phase: Equatable {
        case signedOut
        case loading(String)
        case loaded
        case failed(String)
    }

    @Published var phase: Phase = .signedOut
    @Published private(set) var overview: AccountOverview?
    @Published private(set) var lastUpdated: Date?
    @Published var twoFactor: TwoFactorPrompt?

    private var session: OpaquePointer?
    private var credentials: AppleIDCredentials?

    /// What Apple said the last time, so the portal has something to show while it asks again.
    @Published private(set) var remembered: (email: String, overview: AccountOverview, date: Date)?

    /// The newest there is for the Apple ID in use.
    var shown: AccountOverview? {
        overview ?? remembered.flatMap { $0.email.caseInsensitiveCompare(appleID) == .orderedSame ? $0.overview : nil }
    }
    var shownDate: Date? { overview != nil ? lastUpdated : shown == nil ? nil : remembered?.date }

    /// App IDs left on this Apple ID, or nil when that's too old to trust.
    var appIDsLeft: Int? {
        guard let shown, let date = shownDate, Date.now.timeIntervalSince(date) < 24 * 60 * 60 else { return nil }
        // An app installed since may have used some.
        guard !InstallController.shared.apps.contains(where: { $0.installedAt > date }) else { return nil }
        return shown.appIDsLeft(since: date)
    }

    private static let rememberedFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("portal.json")

    private struct Remembered: Codable { let email: String; let date: Date; let answer: Data }

    private func remember(_ answer: Data, email: String) {
        remembered = overview.map { (email, $0, .now) }
        try? JSONEncoder().encode(Remembered(email: email, date: .now, answer: answer)).write(to: Self.rememberedFile, options: .atomic)
    }

    /// The Apple ID the overview belongs to.
    var appleID: String { credentials?.email ?? AppleIDStore.email }

    var isBusy: Bool {
        if case .loading = phase { return true }
        return false
    }

    private init() {
        if let data = try? Data(contentsOf: Self.rememberedFile),
           let saved = try? JSONDecoder().decode(Remembered.self, from: data),
           let overview = try? JSONDecoder().decode(AccountOverview.self, from: saved.answer) {
            remembered = (saved.email, overview, saved.date)
        }
    }

    /// Asks Apple again with what's saved. False when someone has to sign in first.
    func reload() -> Bool {
        guard !isBusy else { return true }
        if overview != nil, credentials != nil {
            refresh()
        } else if let saved = savedCredentials {
            load(with: saved)
        } else {
            return false
        }
        return true
    }

    /// Uses the remembered password if there is one; otherwise the caller shows the sign-in sheet.
    var savedCredentials: AppleIDCredentials? {
        let email = AppleIDStore.email
        guard !email.isEmpty, let password = AppleIDStore.password(for: email) else { return nil }
        return AppleIDCredentials(email: email, password: password)
    }

    func load(with credentials: AppleIDCredentials, remember: Bool? = nil) {
        if let remember {
            AppleIDStore.email = credentials.email
            if remember {
                AppleIDStore.savePassword(credentials.password, for: credentials.email)
            } else {
                AppleIDStore.deletePassword(for: credentials.email)
            }
        }
        self.credentials = credentials
        run(request: ["op": "overview"])
    }

    func refresh() {
        guard credentials != nil else { return }
        run(request: ["op": "overview"])
    }

    func revoke(_ certificates: [DevCertificate]) {
        let serials = certificates.map(\.serial).filter { !$0.isEmpty }
        guard !serials.isEmpty else { return }
        run(request: ["op": "revoke", "serials": serials])
    }

    /// The .p12 of the last export, ready to share.
    @Published var exported: URL?

    /// Writes AltLoad's certificate and its private key to a password-protected .p12.
    func export(password: String) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad.p12")
        try? FileManager.default.removeItem(at: file)
        exported = nil
        run(request: ["op": "export", "path": file.path, "exportPassword": password], export: file)
    }

    /// Changes something on the developer portal, or downloads from it. `done` only runs
    /// when that worked.
    func change(_ request: [String: Any], done: @escaping @MainActor () -> Void = {}) {
        if credentials == nil { credentials = savedCredentials }
        run(request: request, done: done)
    }

    /// `leavingSession` for switching to another Apple ID, which stays signed in.
    func signOut(leavingSession: Bool = false) {
        if !leavingSession { AppleIDStore.forgetSession(for: credentials?.email ?? AppleIDStore.email) }
        credentials = nil
        overview = nil
        lastUpdated = nil
        remembered = nil
        try? FileManager.default.removeItem(at: Self.rememberedFile)
        phase = .signedOut
    }

    func respond(_ response: String) {
        twoFactor = nil
        guard let session else { return }
        _ = response.withCString { altload_install_session_respond(session, $0) }
    }

    func cancel() {
        twoFactor = nil
        if let session { altload_install_session_cancel(session) }
    }

    // MARK: - Rust bridge

    private func run(request: [String: Any], export: URL? = nil, done: @escaping @MainActor () -> Void = {}) {
        guard !isBusy, let credentials else { return }
        var request = request
        if let teamID = TeamSettings.shared.teamID(for: credentials.email) { request["teamId"] = teamID }
        let op = request["op"] as? String ?? "?"
        AppLog.shared.info(.account, "Account request \(op) for \(credentials.email), team \(request["teamId"] as? String ?? "automatic")")
        guard let requestData = try? JSONSerialization.data(withJSONObject: request),
              let requestJSON = String(data: requestData, encoding: .utf8),
              let session = altload_install_session_new() else {
            phase = .failed(String(localized: "Couldn't start a session."))
            return
        }
        self.session = session
        phase = .loading((request["op"] as? String) == "revoke" ? String(localized: "Revoking certificate…") : String(localized: "Signing in to Apple…"))

        let preferred = InstallController.shared.anisetteURL
        let ctx = Unmanaged.passRetained(self).toOpaque()
        let ctxBits = UInt(bitPattern: ctx)
        let sessionBits = UInt(bitPattern: session)

        Task {
            let anisette = await AnisetteServers.shared.signInList(preferred: preferred)
            let result: Result<Data, AccountError> = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let session = OpaquePointer(bitPattern: sessionBits) else {
                        continuation.resume(returning: .failure(.message(String(localized: "Invalid session."))))
                        return
                    }
                    var out: UnsafeMutablePointer<CChar>?
                    let rc = credentials.email.withCString { emailC in
                        credentials.password.withCString { passC in
                            anisette.withCString { aniC in
                                requestJSON.withCString { reqC in
                                    altload_account_session_run(
                                        session, emailC, passC, aniC, reqC,
                                        accountProgressCallback, accountPromptCallback,
                                        UnsafeMutableRawPointer(bitPattern: ctxBits), &out)
                                }
                            }
                        }
                    }
                    let text = out.map { String(cString: $0) } ?? ""
                    if let out { altload_string_free(out) }
                    continuation.resume(returning: rc == 0
                        ? .success(Data(text.utf8))
                        : .failure(.message(text.isEmpty ? String(localized: "Request failed (code \(rc)).") : text)))
                }
            }

            altload_install_session_free(session)
            self.session = nil
            Unmanaged<CertificatesController>.fromOpaque(ctx).release()
            twoFactor = nil

            switch result {
            case .success(let data):
                do {
                    let loaded = try JSONDecoder().decode(AccountOverview.self, from: data)
                    overview = loaded
                    lastUpdated = .now
                    remember(data, email: credentials.email)
                    RefusedSignIns.clear(credentials.email)
                    phase = .loaded
                    exported = export
                    done()
                    TeamSettings.shared.update(teams: loaded.teams ?? [loaded.team], for: credentials.email, note: loaded.teamNote)
                    if loaded.teamNote != nil {
                        TeamSettings.shared.fallBack(for: credentials.email, note: loaded.teamNote)
                    }
                    AppLog.shared.info(.account, "Account loaded: team \(loaded.team.displayName) (\(loaded.team.id), \(loaded.team.kind ?? "unknown")), \(loaded.certificates.count) certificates, \(loaded.teams?.count ?? 1) teams")
                } catch {
                    phase = .failed(String(localized: "Couldn't read the account data: \(error.localizedDescription)"))
                    AppLog.shared.error(.account, "Couldn't decode the account data: \(error.localizedDescription)")
                }
            case .failure(.message(let message)):
                if message == "Cancelled." {
                    AppLog.shared.info(.account, "Account request cancelled")
                } else {
                    AppLog.shared.error(.account, "Account request failed: \(message)")
                }
                if message == "Cancelled." {
                    phase = overview == nil ? .signedOut : .loaded
                } else {
                    phase = .failed(message)
                    AppleIDStore.forgetPasswordIfRejected(message: message, email: credentials.email)
                    if message.localizedCaseInsensitiveContains("sign-in failed") { self.credentials = nil }
                }
            }
        }
    }

    private enum AccountError: Error { case message(String) }

    fileprivate func updateProgress(_ stage: String) {
        guard isBusy else { return }
        if phase != .loading(stage) { AppLog.shared.info(.account, stage) }
        phase = .loading(stage)
    }

    fileprivate func presentTwoFactor(_ json: Data) {
        AppLog.shared.info(.account, "Apple asked for a two-factor code")
        struct Payload: Decodable {
            let unknown: Bool
            let sms: Bool
            let lastError: String?
            let selectedNumberId: Int?
            let numbers: [TwoFactorPrompt.TrustedNumber]
        }
        guard let p = try? JSONDecoder().decode(Payload.self, from: json) else {
            respond("devices")
            return
        }
        twoFactor = TwoFactorPrompt(
            sms: p.sms, unknown: p.unknown, lastError: p.lastError,
            numbers: p.numbers, selectedNumberID: p.selectedNumberId)
    }
}

private let accountProgressCallback: AltLoadProgressCb = { ctx, stage, _ in
    guard let ctx, let stage else { return }
    let controller = Unmanaged<CertificatesController>.fromOpaque(ctx).takeUnretainedValue()
    let text = String(cString: stage)
    DispatchQueue.main.async { controller.updateProgress(text) }
}

private let accountPromptCallback: AltLoadPromptCb = { ctx, kind, json in
    guard let ctx, let json else { return }
    let controller = Unmanaged<CertificatesController>.fromOpaque(ctx).takeUnretainedValue()
    let data = Data(String(cString: json).utf8)
    DispatchQueue.main.async {
        if kind == 1 {
            controller.presentTwoFactor(data)
        } else {
            controller.respond("abort")
        }
    }
}
