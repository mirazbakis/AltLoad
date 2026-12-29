import SwiftUI
import UniformTypeIdentifiers

/// Settings › Anisette › Client Config. Nothing is used until Save.
struct ClientConfigView: View {
    @ObservedObject private var install = InstallController.shared
    @State private var draft = ClientConfig.saved
    @State private var saved = ClientConfig.saved
    @State private var importing = false
    @State private var asking = false
    @State private var resetting = false
    @State private var note: String?
    @State private var failed = false

    private static let types: [UTType] = [
        .json, UTType(filenameExtension: "json"), UTType(filenameExtension: "json", conformingTo: .data), .plainText, .data,
    ].compactMap { $0 }

    private var changed: Bool { draft.trimmed != saved.trimmed }

    var body: some View {
        Form {
            Section {
                Button { ask() } label: {
                    HStack {
                        Label(String(localized: "Use the Server's"), systemImage: "server.rack")
                        if asking { Spacer(); ProgressView() }
                    }
                }
                .disabled(asking)
                Button { importing = true } label: { Label(String(localized: "Import"), systemImage: "square.and.arrow.down") }
                if !changed, let file = try? saved.file() {
                    ShareLink(item: file) { Label(String(localized: "Export"), systemImage: "square.and.arrow.up") }
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(failed ? Aurora.danger : Aurora.secondaryText)
                }
            } footer: {
                Text("What AltLoad tells Apple about the device it signs in from. Leave a field empty for AltLoad's own value. Apple may refuse the sign-in with other values. SideStore can read the same file.")
            }
            .auroraRow()

            Section {
                field(.clientInfo, String(localized: "Client info"), lines: 4)
                field(.userAgent, String(localized: "User agent"), lines: 2)
                field(.customDeviceID, String(localized: "Device ID"))
                field(.customLocalUserID, String(localized: "Local user ID"))
                field(.customSerialNumber, String(localized: "Serial number"))
                field(.customRoutingInfo, String(localized: "Routing info"))
                field(.customLocale, String(localized: "Locale"))
                field(.customTimeZone, String(localized: "Time zone"))
                field(.customXcodeVersion, String(localized: "Xcode version"))
            }
            .auroraRow()

            Section {
                Button(String(localized: "Save")) { save() }.disabled(!changed || install.isBusy)
                Button(String(localized: "Reset"), role: .destructive) { resetting = true }
                    .disabled((saved.isEmpty && !changed) || install.isBusy)
            }
            .auroraRow()
        }
        .auroraListBackground()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(String(localized: "Client Config"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.types) { result in
            attempt {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                draft = try ClientConfig(file: Data(contentsOf: url))
                return String(localized: "Tap Save to use it.")
            }
        }
        .confirmationDialog(String(localized: "Go back to AltLoad's own values?"), isPresented: $resetting, titleVisibility: .visible) {
            Button(String(localized: "Reset"), role: .destructive) {
                draft = ClientConfig()
                save()
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func field(_ field: ClientConfig.Field, _ title: String, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline)
            TextField(field.header, text: Binding(get: { draft[field] }, set: { draft[field] = $0 }), axis: .vertical)
                .lineLimit(1...lines)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(title)
        }
    }

    private func save() {
        attempt {
            let another = draft.isAnotherDevice(than: saved)
            try draft.save()
            saved = ClientConfig.saved
            draft = saved
            return another
                ? String(localized: "Saved. This is another device to Apple, so the next sign-in may ask for a code.")
                : String(localized: "Saved.")
        }
    }

    private func ask() {
        asking = true
        Task {
            defer { asking = false }
            let servers = await AnisetteServers.shared.signInList(preferred: install.anisetteURL)
            do {
                let (host, config) = try await ClientConfig.ofServer(servers.split(separator: "\n").map(String.init))
                draft[.clientInfo] = config[.clientInfo]
                draft[.userAgent] = config[.userAgent]
                attempt { String(localized: "From \(host). Tap Save to use it.") }
            } catch {
                attempt { throw error }
            }
        }
    }

    private func attempt(_ work: () throws -> String) {
        do {
            note = try work()
            failed = false
        } catch {
            note = error.localizedDescription
            failed = true
        }
    }
}
