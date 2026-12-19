import Foundation

/// A certificate the user chose to sign custom IPAs with: a .p12 (certificate +
/// private key) and its .mobileprovision, kept together on this iPhone. Either picked
/// from the AltLoad Installs or imported from Files. No Apple ID is involved.
struct PickedCertificate: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    /// The .p12 password. "1" for the ones from the AltLoad Installs.
    var password: String
    /// Picked from the AltLoad Installs (true) or imported from Files (false).
    var fromInstalls: Bool
    var addedAt: Date

    static func == (a: PickedCertificate, b: PickedCertificate) -> Bool { a.id == b.id }
}

/// Stores the picked certificates and their files under Application Support.
@MainActor
final class CertStore: ObservableObject {
    static let shared = CertStore()

    @Published private(set) var certs: [PickedCertificate] = []

    private static var root: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PickedCertificates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var indexURL: URL { Self.root.appendingPathComponent("index.json") }

    private init() {
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([PickedCertificate].self, from: data) {
            certs = saved.filter { FileManager.default.fileExists(atPath: Self.p12URL($0.id).path) }
        }
    }

    static func folder(_ id: String) -> URL {
        let dir = root.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func p12URL(_ id: String) -> URL { folder(id).appendingPathComponent("cert.p12") }
    static func profileURL(_ id: String) -> URL { folder(id).appendingPathComponent("profile.mobileprovision") }

    func cert(id: String) -> PickedCertificate? { certs.first { $0.id == id } }

    /// Adds (or replaces) a certificate from raw bytes, e.g. downloaded from the
    /// AltLoad Installs. `id` is the install's slug so the same one isn't added twice.
    @discardableResult
    func add(id: String, name: String, p12: Data, profile: Data, password: String, fromInstalls: Bool) throws -> PickedCertificate {
        try p12.write(to: Self.p12URL(id))
        try profile.write(to: Self.profileURL(id))
        let cert = PickedCertificate(id: id, name: name, password: password, fromInstalls: fromInstalls, addedAt: .now)
        certs.removeAll { $0.id == id }
        certs.insert(cert, at: 0)
        save()
        return cert
    }

    /// Imports a .p12 and a .mobileprovision picked in Files.
    @discardableResult
    func importPair(p12URL url: URL, profileURL profile: URL, password: String, name: String) throws -> PickedCertificate {
        func read(_ u: URL) throws -> Data {
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: u)
        }
        let display = name.trimmingCharacters(in: .whitespaces).isEmpty
            ? url.deletingPathExtension().lastPathComponent
            : name
        return try add(id: UUID().uuidString, name: display, p12: try read(url), profile: try read(profile),
                       password: password.isEmpty ? "1" : password, fromInstalls: false)
    }

    func remove(_ cert: PickedCertificate) {
        certs.removeAll { $0.id == cert.id }
        try? FileManager.default.removeItem(at: Self.folder(cert.id))
        save()
    }

    func rename(_ cert: PickedCertificate, to name: String) {
        guard let index = certs.firstIndex(of: cert) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        certs[index].name = trimmed
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(certs) {
            try? data.write(to: indexURL)
        }
    }
}
