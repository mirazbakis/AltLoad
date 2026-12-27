import Foundation

/// AltLoad's language. iOS keeps the choice in AppleLanguages, the same place its own
/// Settings › AltLoad › Language does, and reads it when the app starts.
enum AppLanguage {
    private static let key = "AppleLanguages"

    /// The languages AltLoad is translated into, by their own names.
    static let all: [(code: String, name: String)] = Set(Bundle.main.localizations)
        // Info.plist and the language folders each list them once.
        .subtracting(["Base"])
        .map { code in
            let name = Locale(identifier: code).localizedString(forIdentifier: code) ?? code
            return (code, name.prefix(1).uppercased(with: Locale(identifier: code)) + name.dropFirst())
        }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    /// The chosen language, or "" to follow the iPhone.
    static var current: String {
        get {
            // Without the app's own value this would give the iPhone's list.
            guard let bundleID = Bundle.main.bundleIdentifier,
                  let own = UserDefaults.standard.persistentDomain(forName: bundleID)?[key] as? [String],
                  let first = own.first else { return "" }
            return Bundle.preferredLocalizations(from: all.map(\.code), forPreferences: [first]).first ?? ""
        }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: key)
            } else {
                UserDefaults.standard.set([newValue], forKey: key)
            }
            UserDefaults.standard.synchronize()
        }
    }

    /// The chosen language by its own name.
    static var currentName: String {
        let chosen = current
        return all.first { $0.code == chosen }?.name ?? String(localized: "Same as iPhone")
    }

    /// iOS only reads the language when the app starts, and AltLoad can stay running in
    /// the background for long.
    static func closeApp() {
        UserDefaults.standard.synchronize()
        exit(0)
    }
}
