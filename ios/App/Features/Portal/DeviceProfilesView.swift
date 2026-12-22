import SwiftUI

/// The provisioning profiles installed on this iPhone, read over the tunnel.
struct DeviceProfilesView: View {
    struct Profile: Identifiable, Decodable {
        let uuid: String
        let name: String
        let bundleId: String
        let teamId: String
        let teamName: String
        let expires: Double
        let free: Bool
        let devices: Int
        let entitlements: PlistValue?
        var id: String { uuid }
        var expiration: Date { Date(timeIntervalSince1970: expires) }
    }

    @State private var profiles: [Profile] = []
    @State private var loading = false
    @State private var problem: String?
    @State private var deleting: Profile?
    @State private var shared: SharedFiles?

    var body: some View {
        List {
            Section {
                if loading, profiles.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Reading this device's profiles…").foregroundStyle(Aurora.secondaryText)
                    }
                } else if profiles.isEmpty {
                    Text("There are no profiles on this iPhone.").foregroundStyle(Aurora.secondaryText)
                }
                ForEach(profiles) { profile in
                    NavigationLink { details(profile) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.bundleId.isEmpty ? profile.name : profile.bundleId)
                                .font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                            Text(expiry(profile)).font(.caption).foregroundStyle(profile.expiration < .now ? Aurora.danger : Aurora.secondaryText)
                        }
                    }
                    .swipeActions {
                        if !SelfApp.isSelf(profile.bundleId) {
                            Button(String(localized: "Delete"), role: .destructive) { deleting = profile }
                        }
                    }
                }
            } footer: {
                Text("Every app AltLoad signs has one here. An app without its profile doesn't open.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Profiles on This iPhone"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { Task { await load() } } label: { Label(String(localized: "Reload"), systemImage: "arrow.clockwise") }.disabled(loading)
        }
        .task { if profiles.isEmpty { await load() } }
        .problemAlert($problem)
        .shareSheet($shared)
        .alert(String(localized: "Delete this profile?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { profile in
            Button(String(localized: "Delete"), role: .destructive) { remove(profile) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { profile in
            Text("\(profile.bundleId) stops opening until it's refreshed. Its data stays.")
        }
    }

    private func expiry(_ profile: Profile) -> String {
        let when = profile.expiration.formatted(.relative(presentation: .named))
        return profile.expiration < .now ? String(localized: "Expired \(when)") : String(localized: "Expires \(when)")
    }

    private func details(_ profile: Profile) -> some View {
        List {
            Section {
                LabeledContent(String(localized: "Name"), value: profile.name)
                LabeledContent(String(localized: "Bundle ID"), value: profile.bundleId)
                LabeledContent(String(localized: "Developer Team"), value: "\(profile.teamName) (\(profile.teamId))")
                LabeledContent(String(localized: "Expires"), value: profile.expiration.formatted(date: .abbreviated, time: .shortened))
                LabeledContent(String(localized: "Devices"), value: profile.devices.formatted())
                LabeledContent("UUID", value: profile.uuid)
            }
            .textSelection(.enabled)
            .auroraRow()
            if case .dictionary(let granted)? = profile.entitlements, !granted.isEmpty {
                Section(String(localized: "Entitlements")) {
                    ForEach(granted.keys.sorted(), id: \.self) { key in
                        TwoLineRow(title: key, detail: granted[key]?.summary ?? "")
                    }
                }
                .auroraRow()
            }
            Section {
                Button(String(localized: "Share Profile"), systemImage: "square.and.arrow.up") { share(profile) }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Profile"))
        .navigationBarTitleDisplayMode(.inline)
        .shareSheet($shared)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await DeviceOps.run(["op": "list_profiles"])
            profiles = try JSONDecoder().decode([Profile].self, from: JSONSerialization.data(withJSONObject: result))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func share(_ profile: Profile) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(profile.bundleId.isEmpty ? profile.uuid : profile.bundleId).mobileprovision")
        Task {
            do {
                try await DeviceOps.run(["op": "save_profile", "uuid": profile.uuid, "path": file.path])
                shared = SharedFiles(urls: [file])
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func remove(_ profile: Profile) {
        Task {
            do {
                try await DeviceOps.run(["op": "remove_profile", "uuid": profile.uuid])
                await load()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
