import Foundation

/// How an app AltLoad already signed is refreshed.
enum RefreshMode: String, CaseIterable, Identifiable {
    /// Renews the profile in place, or installs the update when there's one.
    case smart
    /// Signs the saved copy again, without downloading anything.
    case savedCopy
    /// Downloads the newest build and signs it again.
    case latest

    var id: String { rawValue }

    static let defaultsKey = "refresh.mode"

    static var saved: RefreshMode {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(RefreshMode.init) ?? .smart
    }

    var title: String {
        switch self {
        case .smart: String(localized: "Renew in Place")
        case .savedCopy: String(localized: "Reinstall Saved Copy")
        case .latest: String(localized: "Reinstall Newest")
        }
    }

    var detail: String {
        switch self {
        case .smart: String(localized: "Takes seconds and uses almost no data: the app gets a new profile and isn't reinstalled. Updates are still installed when there is one.")
        case .savedCopy: String(localized: "Signs the IPA AltLoad already has and installs it again. Nothing is downloaded, and the app stays on the version you have.")
        case .latest: String(localized: "Downloads the newest build every time and installs it again.")
        }
    }
}
