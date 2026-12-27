import AltLoadFFI
import CommonCrypto
import CryptoKit
import Foundation
import Security

/// Everything needed to sign as the user somewhere else: Apple IDs, their passwords and
/// signing keys. Locked with a password of the user's, and apart from the normal backup,
/// which leaves all of this out.
enum AccountFile {
    static let fileExtension = "altloadaccount"
    static let shortestPassword = 8

    private struct Sealed: Codable {
        let format: String
        let version: Int
        let salt: Data
        let rounds: Int
        let box: Data
    }

    struct Account: Codable, Equatable {
        let email: String
        let password: String?
        /// The core's signing files for this Apple ID, by name.
        let signing: [String: Data]
    }

    enum FileError: LocalizedError {
        case notAnAccount, wrongPassword, nothing, failed
        var errorDescription: String? {
            switch self {
            case .notAnAccount: String(localized: "That file isn't an AltLoad account file.")
            case .wrongPassword: String(localized: "That password doesn't open the file.")
            case .nothing: String(localized: "There's no Apple ID to export yet.")
            case .failed: String(localized: "The file couldn't be made.")
            }
        }
    }

    private static let format = "altload-account"
    /// OWASP's number for PBKDF2 with SHA-256.
    private static let rounds = 600_000

    private static func signingFolder() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("AltLoad/signing", isDirectory: true)
    }

    private static func prefix(for email: String) -> String {
        SHA256.hash(data: Data(email.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Every saved Apple ID with its password and signing key, locked with `password`.
    static func locked(with password: String) async throws -> Data {
        let accounts = AppleIDStore.accounts.map { email in
            let start = prefix(for: email)
            let files = (try? FileManager.default.contentsOfDirectory(at: signingFolder(), includingPropertiesForKeys: nil)) ?? []
            let mine = files.filter { $0.lastPathComponent.hasPrefix(start) }
            return Account(email: email, password: AppleIDStore.password(for: email),
                           signing: Dictionary(uniqueKeysWithValues: mine.compactMap { file in (try? Data(contentsOf: file)).map { (file.lastPathComponent, $0) } }))
        }
        guard !accounts.isEmpty else { throw FileError.nothing }
        return try await Task.detached(priority: .userInitiated) { try seal(accounts, password: password) }.value
    }

    static func make(password: String) async throws -> URL {
        let data = try await locked(with: password)
        let day = Date.now.formatted(.iso8601.year().month().day())
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad Account \(day).\(fileExtension)")
        try data.write(to: file, options: [.atomic, .completeFileProtection])
        return file
    }

    static func open(_ url: URL, password: String) async throws -> [Account] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try await open(Data(contentsOf: url), password: password)
    }

    static func open(_ data: Data, password: String) async throws -> [Account] {
        try await Task.detached(priority: .userInitiated) { try unseal(data, password: password) }.value
    }

    /// Adds the accounts to the ones that are here. A key that's already here stays: it's the
    /// one the installed apps are signed with.
    static func add(_ accounts: [Account]) {
        let folder = signingFolder()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let current = AppleIDStore.email
        for account in accounts where !account.email.isEmpty {
            AppleIDStore.email = account.email
            if let password = account.password, AppleIDStore.password(for: account.email) == nil {
                AppleIDStore.savePassword(password, for: account.email)
            }
            guard !AppleIDStore.hasSigningKey(for: account.email) else { continue }
            let start = prefix(for: account.email)
            for (name, data) in account.signing where name.hasPrefix(start) && !name.contains("/") && !name.contains("..") {
                try? data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        if !current.isEmpty { AppleIDStore.email = current }
    }

    static func seal(_ accounts: [Account], password: String) throws -> Data {
        var salt = Data(count: 16)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }) == errSecSuccess,
              let box = try AES.GCM.seal(JSONEncoder().encode(accounts), using: key(password, salt: salt, rounds: rounds)).combined else { throw FileError.failed }
        return try JSONEncoder().encode(Sealed(format: format, version: 1, salt: salt, rounds: rounds, box: box))
    }

    static func unseal(_ data: Data, password: String) throws -> [Account] {
        // The rounds come from the file, so they're kept within reason.
        guard let sealed = try? JSONDecoder().decode(Sealed.self, from: data), sealed.format == format, (100_000...5_000_000).contains(sealed.rounds) else {
            throw FileError.notAnAccount
        }
        guard let box = try? AES.GCM.SealedBox(combined: sealed.box),
              let plain = try? AES.GCM.open(box, using: key(password, salt: sealed.salt, rounds: sealed.rounds)) else { throw FileError.wrongPassword }
        return try JSONDecoder().decode([Account].self, from: plain)
    }

    private static func key(_ password: String, salt: Data, rounds: Int) throws -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { salt in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count,
                                 salt.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &derived, derived.count)
        }
        guard status == kCCSuccess else { throw FileError.failed }
        return SymmetricKey(data: derived)
    }
}
