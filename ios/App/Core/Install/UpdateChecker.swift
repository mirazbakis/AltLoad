import Foundation

/// Looks for a newer AltLoad on GitHub when the app opens or comes back to the
/// foreground, unless that's turned off in Settings. "Later" hides that version; the
/// next one is announced again. A release rebuilt under the same version is announced too.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let downloadPage = URL(string: "https://altload.org/")!
    static let installPage = URL(string: "https://altload.org/install")!
    private static let latestRelease = URL(string: "https://api.github.com/repos/mirazbakis/AltLoad/releases/latest")!
    private static let dismissedKey = "update.dismissedVersion"
    private static let dismissedBuildKey = "update.dismissedBuild"
    static let automaticKey = "update.automatic"
    private static let betaThanksKey = "update.betaThanksShown"
    private static let checkInterval: TimeInterval = 6 * 60 * 60

    /// The newer version to announce, if there is one.
    @Published private(set) var available: String?
    /// When the release of this same version was built again, if that's after this copy was.
    @Published private(set) var rebuilt: Int?
    @Published private(set) var checking = false
    /// How the last check started by hand went, for Settings.
    @Published private(set) var result: String?
    /// The full release that came after this beta, once it's out.
    @Published private(set) var betaEnded: String?

    /// "beta.1" in a beta build, set by the release workflow. Empty otherwise.
    static var prerelease: String {
        Bundle.main.object(forInfoDictionaryKey: "AltLoadPrerelease") as? String ?? ""
    }
    static var isBeta: Bool { !prerelease.isEmpty }
    private var lastCheck: Date?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var isAutomatic: Bool { UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? true }

    /// When this copy was built, set by the release workflow. 0 in any other build.
    private static var builtAt: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "AltLoadBuiltAt") as? String ?? "") ?? 0
    }

    private struct Release: Decodable {
        let tagName: String
        let body: String?
        enum CodingKeys: String, CodingKey { case tagName = "tag_name", body }

        /// The workflow ends the notes with <!-- built:1766000000 -->.
        var builtAt: Int {
            guard let match = body?.firstMatch(of: #/<!-- built:(\d{1,12}) -->/#) else { return 0 }
            return Int(match.1) ?? 0
        }
    }

    /// The check on opening AltLoad.
    func check() async {
        guard Self.isAutomatic else { return }
        if let lastCheck, Date().timeIntervalSince(lastCheck) < Self.checkInterval { return }
        await look(byHand: false)
    }

    /// Check Now in Settings. Also shows what was put off with Later.
    func checkNow() async {
        guard !checking else { return }
        checking = true
        result = nil
        let answered = await look(byHand: true)
        checking = false
        if !answered {
            result = String(localized: "Couldn't check for updates. Try again later.")
        } else if available == nil, rebuilt == nil, betaEnded == nil {
            result = String(localized: "AltLoad is up to date.")
        }
    }

    /// False when GitHub didn't answer.
    @discardableResult
    private func look(byHand: Bool) async -> Bool {
        lastCheck = .now
        var request = URLRequest(url: Self.latestRelease, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data) else { return false }
        let latest = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        // A beta of 2.5.0 is done once 2.5.0 itself is out. The version numbers are the
        // same then, so the usual check below wouldn't say anything.
        if Self.isBeta {
            if latest.compare(currentVersion, options: .numeric) != .orderedAscending,
               byHand || latest != UserDefaults.standard.string(forKey: Self.betaThanksKey) {
                betaEnded = latest
            }
            return true
        }
        switch latest.compare(currentVersion, options: .numeric) {
        case .orderedDescending:
            if byHand || latest != UserDefaults.standard.string(forKey: Self.dismissedKey) { available = latest }
        case .orderedSame:
            let built = release.builtAt
            if Self.builtAt > 0, built > Self.builtAt,
               byHand || built != UserDefaults.standard.integer(forKey: Self.dismissedBuildKey) { rebuilt = built }
        case .orderedAscending:
            break
        }
        return true
    }

    /// Shown once for each full release.
    func dismissBetaThanks() {
        if let betaEnded { UserDefaults.standard.set(betaEnded, forKey: Self.betaThanksKey) }
        betaEnded = nil
    }

    func dismiss() {
        if let rebuilt { UserDefaults.standard.set(rebuilt, forKey: Self.dismissedBuildKey) }
        rebuilt = nil
        if let available { UserDefaults.standard.set(available, forKey: Self.dismissedKey) }
        available = nil
    }
}
