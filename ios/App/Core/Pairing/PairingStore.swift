import Foundation

/// A pairing file AltLoad created (or imported) and kept on disk.
struct SavedPairing: Codable, Identifiable, Hashable {
    let name: String
    let model: String
    let udid: String
    /// Folder under Documents/Pairings holding this device's pairing file.
    let folder: String
    let date: Date

    var id: String { folder }
    var displayName: String { name.isEmpty ? String(localized: "Unknown device") : name }
    var fileURL: URL { PairingPaths.fileURL(inFolder: folder) }
    var isAppleTV: Bool { model.localizedCaseInsensitiveContains("appletv") }
}

enum PairingPaths {
    /// Same name as the upstream tooling so importers recognise it.
    static let fileName = "rp_pairing_file.plist"

    static var rootURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pairings", isDirectory: true)
    }

    static func fileURL(inFolder folder: String) -> URL {
        rootURL.appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    /// Where the Rust side writes before we know which device paired.
    static func temporaryPath() -> String {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("altload-\(UUID().uuidString).plist").path
    }
}

@MainActor
final class PairingStore: ObservableObject {
    static let shared = PairingStore()

    @Published private(set) var items: [SavedPairing] = []

    /// Which pairing file belongs to *this* iPhone (used for installs).
    @Published var selfPairingID: String? = UserDefaults.standard.string(forKey: "selfPairingID") {
        didSet { UserDefaults.standard.set(selfPairingID, forKey: "selfPairingID") }
    }

    /// Pairing files of other people's iPhones.
    private var otherIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "otherPairings") ?? []) {
        didSet { UserDefaults.standard.set(Array(otherIDs), forKey: "otherPairings") }
    }

    var others: [SavedPairing] { items.filter { otherIDs.contains($0.id) } }

    private let defaultsKey = "savedPairings.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([SavedPairing].self, from: data) {
            items = decoded.filter { FileManager.default.fileExists(atPath: $0.fileURL.path) }
        }
    }

    /// The chosen pairing for this device, else the newest iPhone/iPad one. Apple TV
    /// files saved by older versions are skipped, since they can't install on this device.
    var selfPairing: SavedPairing? {
        if let id = selfPairingID, let match = items.first(where: { $0.id == id }) {
            return match
        }
        return items.first { !$0.isAppleTV && !otherIDs.contains($0.id) }
    }

    /// Moves a freshly written pairing file into its per-device folder and records it.
    func save(fromTemporaryPath tempPath: String, name: String, model: String, udid: String, forThisDevice: Bool = true) throws -> SavedPairing {
        let previous = selfPairing?.id
        let item = try store(fileAt: URL(fileURLWithPath: tempPath), move: true, name: name, model: model, udid: udid)
        if forThisDevice {
            if !item.isAppleTV { selfPairingID = item.id }
        } else {
            // Keep installing to this iPhone with its own file.
            otherIDs.insert(item.id)
            if selfPairingID == nil { selfPairingID = previous }
        }
        return item
    }

    /// Adds a pairing file made elsewhere (e.g. by StikPair or on a computer).
    func importFile(at url: URL) throws -> SavedPairing {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try Self.checkPairingFile(at: url)
        let base = url.deletingPathExtension().lastPathComponent
        let name = base == "rp_pairing_file" ? String(localized: "Imported") : base
        return try store(fileAt: url, move: false, name: name, model: "", udid: "")
    }

    struct ImportError: LocalizedError {
        let errorDescription: String?
    }

    /// Turns away a file that can't work before it replaces a good one: an empty file
    /// (often one iCloud Drive hasn't downloaded yet), something that isn't a property
    /// list, or one with neither a remote pairing nor a lockdown record.
    static func checkPairingFile(at url: URL) throws {
        let data = (try? Data(contentsOf: url)) ?? Data()
        guard !data.isEmpty else {
            throw ImportError(errorDescription: String(localized: "That file is empty. If it's in iCloud Drive, open it in Files once so it downloads, then import it again."))
        }
        guard let dict = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            throw ImportError(errorDescription: String(localized: "That file isn't a pairing file. Pick the .plist or .mobiledevicepairing file made for this iPhone."))
        }
        let remote = ["public_key", "private_key", "identifier"]
        let lockdown = ["DeviceCertificate", "HostCertificate", "HostPrivateKey", "RootCertificate", "RootPrivateKey", "HostID", "SystemBUID"]
        if remote.allSatisfy({ dict[$0] != nil }) || lockdown.allSatisfy({ dict[$0] != nil }) { return }
        let keys = lockdown.contains { dict[$0] != nil } ? lockdown : remote
        let missing = keys.filter { dict[$0] == nil }.joined(separator: ", ")
        throw ImportError(errorDescription: String(localized: "That pairing file is missing \(missing). Make a new one and import it again."))
    }

    /// Imports a pairing file for *this* iPhone and uses it for installs. This is
    /// how pairing works below iOS 27, where the iPhone can't pair with AltLoad itself.
    func importForThisDevice(at url: URL) throws -> SavedPairing {
        let item = try importFile(at: url)
        selfPairingID = item.id
        return item
    }

    func delete(_ item: SavedPairing) {
        try? FileManager.default.removeItem(at: item.fileURL.deletingLastPathComponent())
        items.removeAll { $0.id == item.id }
        if selfPairingID == item.id { selfPairingID = nil }
        persist()
    }

    private func store(fileAt source: URL, move: Bool, name: String, model: String, udid: String) throws -> SavedPairing {
        let fm = FileManager.default
        let idPart = udid.isEmpty ? UUID().uuidString : udid
        let suffix = String(idPart.filter { $0.isLetter || $0.isNumber }.prefix(6))
        let folder = "\(slug(name.isEmpty ? "Device" : name))-\(suffix)"

        // Drop older entries for the same device (or folder) first.
        for old in items where old.folder == folder || (!udid.isEmpty && old.udid == udid) {
            try? fm.removeItem(at: old.fileURL.deletingLastPathComponent())
        }
        items.removeAll { $0.folder == folder || (!udid.isEmpty && $0.udid == udid) }

        let destination = PairingPaths.fileURL(inFolder: folder)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        if move {
            try fm.moveItem(at: source, to: destination)
        } else {
            try fm.copyItem(at: source, to: destination)
        }

        let item = SavedPairing(name: name, model: model, udid: udid, folder: folder, date: .now)
        items.insert(item, at: 0)
        persist()
        return item
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private func slug(_ s: String) -> String {
        var out = ""
        for ch in s {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
            } else if out.last != "-" {
                out.append("-")
            }
        }
        let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return trimmed.isEmpty ? String(localized: "Device") : String(trimmed.prefix(40))
    }
}
