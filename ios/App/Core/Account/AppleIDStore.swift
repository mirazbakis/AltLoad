import AltLoadFFI
import Foundation
import Security

/// Apple IDs in UserDefaults; passwords (only if the user opts in) in the Keychain,
/// readable only while this device is unlocked and never synced. Several Apple IDs
/// can be saved; `email` is the one used by default.
enum AppleIDStore {
    private static let emailKey = "appleID.email"
    private static let accountsKey = "appleID.accounts"
    private static let service = "AltLoad.AppleID"

    /// The Apple ID used by default. Setting it also saves it to `accounts`.
    static var email: String {
        get { UserDefaults.standard.string(forKey: emailKey) ?? "" }
        set {
            // Read before the default changes: `accounts` always includes the default, so
            // afterwards a new Apple ID looks saved already and the old one is gone (#36).
            var list = accounts
            UserDefaults.standard.set(newValue, forKey: emailKey)
            if !newValue.isEmpty, !list.contains(where: { $0.caseInsensitiveCompare(newValue) == .orderedSame }) {
                list.append(newValue)
            }
            UserDefaults.standard.set(list, forKey: accountsKey)
        }
    }

    /// Every saved Apple ID, in the order they were added. Includes the one saved
    /// before several were possible.
    static var accounts: [String] {
        var list = UserDefaults.standard.stringArray(forKey: accountsKey) ?? []
        let current = email
        if !current.isEmpty, !list.contains(where: { $0.caseInsensitiveCompare(current) == .orderedSame }) {
            list.insert(current, at: 0)
        }
        return list
    }

    /// Forgets one Apple ID and its password. If it was the default, the next one takes over.
    static func remove(_ account: String) {
        deletePassword(for: account)
        forgetSession(for: account)
        RefusedSignIns.clear(account)
        let rest = accounts.filter { $0.caseInsensitiveCompare(account) != .orderedSame }
        UserDefaults.standard.set(rest, forKey: accountsKey)
        if email.caseInsensitiveCompare(account) == .orderedSame {
            UserDefaults.standard.set(rest.first ?? "", forKey: emailKey)
        }
    }

    static func password(for email: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func savePassword(_ password: String, for email: String) {
        deletePassword(for: email)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email,
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: accessible
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    /// Readable once the iPhone was unlocked after a restart, so refreshes also work while
    /// it's locked. It never leaves this iPhone.
    private static let accessible = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

    /// Passwords saved by AltLoad 3.0.0 and earlier could only be read with the iPhone
    /// unlocked, so refreshes at night said none was saved (#53).
    static func allowPasswordsWhileLocked() {
        let doneKey = "appleID.readableWhileLocked"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecAttrAccessible as String: accessible] as CFDictionary)
        // Locked right now: try again the next time AltLoad opens.
        if status == errSecSuccess || status == errSecItemNotFound { UserDefaults.standard.set(true, forKey: doneKey) }
    }

    static func deletePassword(for email: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: email
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Brings back Apple IDs that AltLoad 2.3.1 and earlier dropped from the list when
    /// another one was used. Their passwords stayed in the Keychain, which is where
    /// they're found. Runs once, and not on a new install.
    static func restoreLostAccounts() {
        let doneKey = "appleID.restoredLost"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var list = accounts
        if !list.isEmpty {
            var items: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &items)
            // Started in the background while locked: try again next time.
            guard status == errSecSuccess || status == errSecItemNotFound else { return }
            for item in items as? [[String: Any]] ?? [] {
                guard let account = item[kSecAttrAccount as String] as? String, !account.isEmpty,
                      !list.contains(where: { $0.caseInsensitiveCompare(account) == .orderedSame }) else { continue }
                list.append(account)
            }
            UserDefaults.standard.set(list, forKey: accountsKey)
        }
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    /// Takes the Apple ID altpair (or another AltLoad) signed this app with, left in
    /// a file AltLoad deletes here. What's already saved stays as it is.
    static func takeHandedOverSignIn() {
        let file = URL.libraryDirectory.appending(path: "altload-signin.json")
        guard let data = try? Data(contentsOf: file) else { return }
        defer { try? FileManager.default.removeItem(at: file) }
        guard let json = try? JSONDecoder().decode([String: String?].self, from: data),
              let account = json["email"] ?? nil, let password = json["password"] ?? nil, !account.isEmpty, !password.isEmpty else { return }
        if email.isEmpty { email = account }
        // Its certificate too: a free Apple ID has no room for a second one, and revoking the
        // first would stop AltLoad itself.
        if !hasSigningKey(for: account), let text = json["certificate"] ?? nil, let p12 = Data(base64Encoded: text) {
            CertificateHandoff.keep(p12, password: (json["certificatePassword"] ?? nil) ?? "", for: account)
        }
        guard self.password(for: account) == nil, email.caseInsensitiveCompare(account) == .orderedSame else { return }
        savePassword(password, for: email)
        AppLog.shared.info(.app, "Signed in with the Apple ID that installed AltLoad")
    }

    static func forgetAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
        UserDefaults.standard.removeObject(forKey: emailKey)
        UserDefaults.standard.removeObject(forKey: accountsKey)
        forgetAllSessions()
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: support.appendingPathComponent("AltLoad/signin", isDirectory: true))
        }
    }

    /// Deletes the saved password once Apple has locked the account, so it can't be
    /// sent again. A plain refusal keeps it, since Apple gives the same answer for
    /// anisette data it won't accept. The wording comes from sign_in.rs in the Rust core.
    static func forgetPasswordIfRejected(message: String, email: String) {
        RefusedSignIns.note(message, for: email)
        if message.contains("Apple ID is locked") {
            deletePassword(for: email)
        }
    }

    /// Signs one Apple ID out: deletes the session the Rust core keeps after a sign-in, so
    /// the next install or account request signs in to Apple again.
    static func forgetSession(for account: String) {
        altload_forget_session(account)
    }

    /// Signs every Apple ID out.
    static func forgetAllSessions() {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        try? FileManager.default.removeItem(at: support.appendingPathComponent("AltLoad/session", isDirectory: true))
    }
}

struct AppleIDCredentials {
    let email: String
    let password: String
}
