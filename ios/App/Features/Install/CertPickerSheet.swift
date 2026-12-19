import SwiftUI

/// Lists the certificates published on the AltLoad site and downloads the one the
/// user taps, keeping it for signing custom IPAs. "Pick a certificate from the
/// AltLoad Installs."
struct CertPickerSheet: View {
    /// Called with the certificate once it's downloaded and stored.
    var onPick: (PickedCertificate) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = CertStore.shared
    @State private var phase: Phase = .loading
    @State private var downloading: String?
    @State private var failure: String?

    private enum Phase {
        case loading
        case loaded([AltLoadCerts.Listed])
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        header
                        content
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(String(localized: "AltLoad Installs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
        }
        .task { await load() }
        .alert(String(localized: "Couldn't download"), isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            GlassBadge(systemImage: "square.and.arrow.down.on.square", tint: Aurora.accent, size: 72)
            Text("Pick a certificate")
                .font(.title2.bold())
                .foregroundStyle(Aurora.frost)
            Text("Choose one of the certificates from the AltLoad Installs. AltLoad downloads it and signs your IPA with it.")
                .font(.subheadline)
                .foregroundStyle(Aurora.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            GlassCard {
                HStack(spacing: 14) {
                    ProgressRing(value: nil, lineWidth: 5, size: 36)
                    Text("Loading the AltLoad Installs…")
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
        case .failed(let message):
            VStack(spacing: 14) {
                GlassCard(tint: Aurora.danger) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(String(localized: "Couldn't load"), systemImage: "xmark.octagon.fill")
                            .font(.headline)
                            .foregroundStyle(Aurora.danger)
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                GlassActionButton(title: "Try Again", systemImage: "arrow.clockwise", prominent: true) {
                    Task { await load() }
                }
            }
        case .loaded(let listed):
            if listed.isEmpty {
                GlassCard {
                    Text("No certificates are published right now. Try again later.")
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(listed) { item in
                        row(item)
                    }
                }
            }
        }
    }

    private func row(_ item: AltLoadCerts.Listed) -> some View {
        Button {
            Task { await pick(item) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal")
                    .font(.title3)
                    .foregroundStyle(Aurora.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Aurora.frost)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if store.cert(id: item.id) != nil {
                        Text("Already downloaded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if downloading == item.id {
                    ProgressRing(value: nil, lineWidth: 3, size: 22, showsPercent: false)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.title3)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(radius: 16)
        }
        .buttonStyle(.plain)
        .disabled(downloading != nil)
    }

    private func load() async {
        phase = .loading
        do {
            phase = .loaded(try await AltLoadCerts.list())
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func pick(_ item: AltLoadCerts.Listed) async {
        downloading = item.id
        defer { downloading = nil }
        do {
            let (p12, profile) = try await AltLoadCerts.download(item.id)
            let cert = try store.add(id: item.id, name: item.name, p12: p12, profile: profile, password: "1", fromInstalls: true)
            onPick(cert)
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
