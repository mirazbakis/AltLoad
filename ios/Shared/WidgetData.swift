import Foundation
import Security

/// What the widgets show: the apps' names and when they expire. It goes through the Keychain,
/// since every way of sideloading AltLoad gives it and its widget the same Keychain group,
/// but not always an app group.
struct WidgetData: Codable, Equatable {
    struct App: Codable, Equatable, Identifiable {
        let id: String
        let name: String
        let expires: Date
        let isAltLoad: Bool
    }

    var apps: [App]

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "AltLoad.Widgets",
        kSecAttrAccount as String: "apps",
    ]

    static func read() -> WidgetData? {
        var item: CFTypeRef?
        let ask = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(ask as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetData.self, from: data)
    }

    /// False when it was already saved like this, or can't be.
    @discardableResult
    func save() -> Bool {
        guard Self.read() != self, let data = try? JSONEncoder().encode(self) else { return false }
        SecItemDelete(Self.query as CFDictionary)
        let add = Self.query.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func daysLeft(until date: Date, from now: Date) -> Int {
        max(0, Calendar.current.dateComponents([.day], from: now, to: date).day ?? 0)
    }
}
