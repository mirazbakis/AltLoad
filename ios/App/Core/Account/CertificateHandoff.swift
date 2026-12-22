import AltLoadFFI
import Foundation
import Security
import UIKit

/// Signing with a certificate another app made on this Apple ID, such as SideStore's,
/// instead of revoking it. SideStore hands its own over when asked through a link;
/// any other comes as a .p12 file.
@MainActor
final class CertificateHandoff: ObservableObject {
    static let shared = CertificateHandoff()

    /// What to tell the user once a certificate arrives, or doesn't.
    @Published var message: String?

    /// The Apple ID SideStore was asked for. A link that wasn't asked for is ignored.
    private var asked: (appleID: String, token: String, at: Date)?

    private init() {}

    var canAskSideStore: Bool {
        UIApplication.shared.canOpenURL(URL(string: "sidestore://")!)
    }

    /// Opens SideStore, which asks whether to export its certificate and sends it back.
    func askSideStore(for appleID: String) {
        let token = UUID().uuidString
        asked = (appleID, token, .now)
        // SideStore decodes the template twice, so it's encoded twice.
        let template = "altload://certificate?token=\(token)&cert=$(BASE64_CERT)&password=$(PASSWORD)"
        guard let once = template.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "sidestore://certificate?callback_template=\(once)") else { return }
        AppLog.shared.info(.account, "Asking SideStore for its certificate")
        UIApplication.shared.open(url)
    }

    /// SideStore's answer. Returns false for any other link.
    func handle(_ url: URL) -> Bool {
        guard url.host() == "certificate" else { return false }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let asked, value("token") == asked.token, Date.now.timeIntervalSince(asked.at) < 10 * 60 else {
            AppLog.shared.error(.account, "Ignored a certificate nobody asked for")
            return true
        }
        self.asked = nil
        // A + in a link can arrive as a space.
        guard let text = value("cert")?.replacingOccurrences(of: " ", with: "+"), let data = Data(base64Encoded: text) else {
            message = String(localized: "SideStore didn't send a certificate AltLoad can read.")
            return true
        }
        if accept(data, password: value("password") ?? "", for: asked.appleID) {
            InstallController.shared.retryAfterCertificate()
        }
        return true
    }

    enum ImportResult { case done, failed, needsPassword }

    /// A certificate from Files: a .p12, or just its private key, which is how
    /// computer-based sideloading tools keep it (PEM, raw PKCS#8 or PKCS#1, or that
    /// as base64 text, as a keychain shows it). Without a password, a .p12 answers
    /// `.needsPassword` so the caller can ask for one.
    @discardableResult
    func importFile(_ url: URL, password: String?, for appleID: String) -> ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = String(localized: "Couldn't read the certificate file.")
            return .failed
        }
        if let key = Self.bareKey(in: data) {
            return save(key, for: appleID) ? .done : .failed
        }
        if Self.isEncryptedPEM(data) {
            message = String(localized: "This key is protected with a password AltLoad can't open. Export it as a .p12 instead.")
            return .failed
        }
        guard let password else { return .needsPassword }
        return accept(data, password: password, for: appleID) ? .done : .failed
    }

    private func accept(_ p12: Data, password: String, for appleID: String) -> Bool {
        guard let key = Self.privateKey(in: p12, password: password) else {
            message = String(localized: "The certificate couldn't be opened. Check its password.")
            return false
        }
        return save(key, for: appleID)
    }

    /// The certificate that signed this copy of AltLoad, from what installed it.
    nonisolated static func keep(_ p12: Data, password: String, for appleID: String) {
        guard let key = privateKey(in: p12, password: password) else {
            AppLog.shared.error(.account, "The certificate AltLoad was given couldn't be opened")
            return
        }
        let saved = key.withUnsafeBytes { altload_offer_signing_key(appleID, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        AppLog.shared.info(.account, saved == 0 ? "Signing with the certificate AltLoad itself is signed with" : "Couldn't keep AltLoad's certificate")
    }

    private func save(_ key: Data, for appleID: String) -> Bool {
        let saved = key.withUnsafeBytes { bytes in
            altload_offer_signing_key(appleID, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard saved == 0 else {
            message = String(localized: "AltLoad couldn't save the certificate's key.")
            return false
        }
        AppLog.shared.info(.account, "Saved a certificate from another app to sign with")
        message = String(localized: "AltLoad signs with this certificate from the next install on, if it belongs to this Apple ID. Nothing is revoked.")
        return true
    }

    // MARK: - Reading a .p12

    /// The RSA private key in a .p12, as PKCS#8 DER.
    nonisolated private static func privateKey(in p12: Data, password: String) -> Data? {
        var items: CFArray?
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        if SecPKCS12Import(p12 as CFData, options, &items) == errSecSuccess,
           let first = (items as? [[String: Any]])?.first, let value = first[kSecImportItemIdentity as String] {
            var key: SecKey?
            let identity = value as! SecIdentity
            if SecIdentityCopyPrivateKey(identity, &key) == errSecSuccess, let key,
               let pkcs1 = SecKeyCopyExternalRepresentation(key, nil) as Data? {
                return pkcs8(pkcs1)
            }
        }
        return plainKey(in: p12)
    }

    /// RSA's algorithm identifier, as PKCS#8 has it after the version.
    nonisolated private static let rsaHeader = Data([0x02, 0x01, 0x00, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7,
                                         0x0d, 0x01, 0x01, 0x01, 0x05, 0x00])

    nonisolated private static func pkcs8(_ pkcs1: Data) -> Data {
        tlv(0x30, rsaHeader + tlv(0x04, pkcs1))
    }

    nonisolated private static func tlv(_ tag: UInt8, _ body: Data) -> Data {
        var out = Data([tag])
        switch body.count {
        case ..<0x80: out.append(UInt8(body.count))
        case ..<0x100: out += [0x81, UInt8(body.count)]
        default: out += [0x82, UInt8(body.count >> 8 & 0xff), UInt8(body.count & 0xff)]
        }
        return out + body
    }

    // MARK: - A bare private key

    /// A private key on its own, as PKCS#8 DER, or nil when the file is something else
    /// (a .p12 included).
    static func bareKey(in data: Data) -> Data? {
        if let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if text.contains("-----BEGIN") {
                return pemKey(text)
            }
            // Base64 of the DER, the way a keychain entry holds it.
            if let der = Data(base64Encoded: text, options: .ignoreUnknownCharacters), let key = derKey(der) {
                return key
            }
        }
        return derKey(data)
    }

    static func isEncryptedPEM(_ data: Data) -> Bool {
        String(data: data, encoding: .utf8)?.contains("ENCRYPTED") == true
    }

    private static func pemKey(_ text: String) -> Data? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let begin = lines.firstIndex(where: { $0.hasPrefix("-----BEGIN") && $0.contains("PRIVATE KEY") && !$0.contains("ENCRYPTED") }),
              let end = lines[begin...].firstIndex(where: { $0.hasPrefix("-----END") }),
              let der = Data(base64Encoded: lines[(begin + 1)..<end].filter { !$0.contains(":") }.joined()) else { return nil }
        return lines[begin].contains("RSA PRIVATE KEY") ? pkcs8(der) : derKey(der)
    }

    /// PKCS#8 as it is, PKCS#1 wrapped into PKCS#8. A .p12 (version 3) is neither.
    private static func derKey(_ der: Data) -> Data? {
        let bytes = [UInt8](der.prefix(32))
        guard bytes.count > 8, bytes[0] == 0x30 else { return nil }
        // Skip the outer sequence's length.
        let body: Int
        switch bytes[1] {
        case 0x82: body = 4
        case 0x81: body = 3
        case ..<0x80: body = 2
        default: return nil
        }
        let rest = Array(bytes[body...])
        if rest.starts(with: [UInt8](rsaHeader)) { return der }                 // PKCS#8
        if rest.starts(with: [0x02, 0x01, 0x00, 0x02]) { return pkcs8(der) }   // PKCS#1
        return nil
    }

    /// Some SideStore builds send the key unencrypted, which the system won't import.
    nonisolated private static func plainKey(in p12: Data) -> Data? {
        guard let header = p12.range(of: rsaHeader), header.lowerBound >= 4 else { return nil }
        let start = header.lowerBound - 4
        guard p12[start] == 0x30, p12[start + 1] == 0x82 else { return nil }
        let length = Int(p12[start + 2]) << 8 | Int(p12[start + 3])
        let end = start + 4 + length
        guard end <= p12.endIndex else { return nil }
        return p12.subdata(in: start..<end)
    }
}
