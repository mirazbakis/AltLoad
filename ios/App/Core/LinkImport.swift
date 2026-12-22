import AltLoadFFI
import SwiftUI

/// A pairing file or a certificate that came in through a link, until the user decides.
///
///   altload://pairingFile?data=<base64>            what SideStore answers `askSideStore` with
///   altload://import-certificate?p12=<base64>&mobileprovision=<base64>&password=<text>
@MainActor
final class LinkImport: ObservableObject {
    static let shared = LinkImport()

    enum Pending {
        case pairing(Data)
        case certificate(p12: Data, profile: Data, password: String)
    }

    @Published var pending: Pending?
    @Published var result: String?

    private init() {}

    static var canAskSideStore: Bool { UIApplication.shared.canOpenURL(URL(string: "sidestore://")!) }

    /// SideStore opens AltLoad again with its pairing file.
    static func askSideStore() {
        AppLog.shared.info(.pairing, "Asking SideStore for its pairing file")
        UIApplication.shared.open(URL(string: "sidestore://pairing?urlname=altload")!)
    }

    /// Returns false for any other link.
    func handle(_ url: URL) -> Bool {
        let host = url.host()?.lowercased()
        guard host == "pairingfile" || host == "import-certificate" else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func data(_ name: String) -> Data? {
            // A + in a link can arrive as a space.
            items.first { $0.name.lowercased() == name }?.value
                .flatMap { Data(base64Encoded: $0.replacingOccurrences(of: " ", with: "+"), options: .ignoreUnknownCharacters) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        if host == "pairingfile", let file = data("data") {
            pending = .pairing(file)
        } else if let p12 = data("p12"), let profile = data("mobileprovision") {
            pending = .certificate(p12: p12, profile: profile, password: items.first { $0.name == "password" }?.value ?? "")
        } else {
            result = String(localized: "That link has nothing AltLoad can read.")
        }
        return true
    }

    /// A file opened with AltLoad. Returns the IPA to install, if it is one.
    func open(_ file: URL) -> URL? {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        // iOS leaves its copy in the Inbox.
        defer { if file.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: file) } }
        AppLog.shared.info(.app, "Opened a .\(file.pathExtension.lowercased()) with AltLoad")
        do {
            if file.pathExtension.lowercased() == "ipa" { return try StoreCatalog.importIPA(from: file) }
            let data = try Data(contentsOf: file)
            if (try? Backup.parse(data)) != nil {
                result = String(localized: "That's an AltLoad backup. Restore it in Settings › Backup & Restore.")
                return nil
            }
            try PairingStore.checkPairingFile(at: file)
            pending = .pairing(data)
        } catch {
            result = error.localizedDescription
        }
        return nil
    }

    func accept(_ item: Pending) {
        pending = nil
        do {
            switch item {
            case .pairing(let data):
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("SideStore.plist")
                defer { try? FileManager.default.removeItem(at: file) }
                try data.write(to: file)
                _ = try PairingStore.shared.importForThisDevice(at: file)
                result = String(localized: "The pairing file was added. AltLoad uses it for installs.")
            case .certificate(let p12, let profile, let password):
                try CertStore.shared.add(id: UUID().uuidString, name: String(localized: "Imported"), p12: p12, profile: profile,
                                         password: password.isEmpty ? "1" : password, fromInstalls: false)
                result = String(localized: "The certificate was added. Pick it on the install screen under “Sign with”.")
            }
        } catch {
            result = error.localizedDescription
        }
    }
}

/// The .p12 and provisioning profile in a certificate's .zip, the way sellers send them.
enum CertificateArchive {
    struct Found {
        let p12: URL
        let profile: URL
        /// From a text file next to them, when there's just one.
        let password: String?
    }

    static func open(_ zip: URL) throws -> Found {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("certificate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard altload_unzip(zip.path, folder.path) == 0 else { throw ArchiveError.unreadable }
        let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && !$0.path.contains("__MACOSX") }
        func first(_ extensions: Set<String>) -> [URL] { files.filter { extensions.contains($0.pathExtension.lowercased()) } }
        guard let p12 = first(["p12", "pfx"]).first, let profile = first(["mobileprovision", "provisionprofile"]).first else { throw ArchiveError.incomplete }
        let notes = first(["txt"])
        let password = notes.count == 1 ? (try? String(contentsOf: notes[0], encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        return Found(p12: p12, profile: profile, password: password.flatMap { $0.count < 64 && !$0.contains("\n") ? $0 : nil })
    }

    enum ArchiveError: LocalizedError {
        case unreadable, incomplete
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "That .zip couldn't be opened.")
            case .incomplete: String(localized: "That .zip needs a .p12 and a .mobileprovision in it.")
            }
        }
    }
}
