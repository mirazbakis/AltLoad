import SwiftUI

/// Shown once a source's app is downloaded, before anything is signed.
struct InstallReviewView: View {
    let item: InstallReview.Item

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AppIconView(url: item.app.iconURL, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.app.name).font(.headline)
                            Text(String(localized: "Version \(item.contents.version)")).font(.footnote).foregroundStyle(Aurora.secondaryText)
                            Text(item.contents.bundleId).font(.caption.monospaced()).foregroundStyle(Aurora.secondaryText).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
                .auroraRow()

                Section {
                    if item.warnings.isEmpty {
                        Label(String(localized: "The file matches what the source says."), systemImage: "checkmark.seal.fill").foregroundStyle(Aurora.success)
                    }
                    ForEach(item.warnings, id: \.self) { warning in
                        Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Aurora.ember).font(.subheadline)
                    }
                }
                .auroraRow()

                PermissionSections(contents: item.contents, new: item.new)

                Section {
                    NavigationLink { AppContentsView(ipa: item.ipa) } label: { Text("Look Inside") }
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Before You Install"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { InstallReview.shared.item = nil } }
            }
            .safeAreaInset(edge: .bottom) {
                GlassActionButton(title: item.warnings.isEmpty ? "Continue" : "Install Anyway", prominent: true) { InstallReview.shared.accept(item) }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
            }
        }
    }
}

/// What an app may use, with the app's own reasons.
struct PermissionSections: View {
    let contents: AppContents
    var new: Set<String> = []

    var body: some View {
        let entitlements = contents.entitlementValues.keys.filter { !PermissionNames.ordinary.contains($0) }.sorted()
        Section {
            if contents.privacy.isEmpty { Text("It asks for nothing.").foregroundStyle(Aurora.secondaryText) }
            ForEach(asked, id: \.title) { entry($0.title, $0.why, isNew: $0.isNew) }
        } header: {
            Text("It can ask for")
        } footer: {
            Text("iOS still asks you the first time the app wants one of these.")
        }
        .auroraRow()
        if !entitlements.isEmpty {
            Section {
                ForEach(entitlements, id: \.self) { key in
                    entry(key, contents.entitlementValues[key]?.summary ?? "", isNew: new.contains(key))
                }
            } header: {
                Text("Entitlements")
            } footer: {
                Text("What the app was made with. Your Apple ID decides which ones it really gets.")
            }
            .auroraRow()
        }
    }

    /// Location and Calendars have several keys each, usually with the same reason.
    private var asked: [(title: String, why: String, isNew: Bool)] {
        Dictionary(grouping: contents.privacy.keys, by: PermissionNames.privacy).map { title, keys in
            let whys = Set(keys.compactMap { contents.privacy[$0] }).sorted()
            return (title, whys.joined(separator: "\n"), keys.contains { new.contains(PermissionNames.bare($0)) })
        }
        .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func entry(_ title: String, _ detail: String, isNew: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Aurora.secondaryText).lineLimit(3) }
            }
            Spacer(minLength: 8)
            if isNew { Text("New").font(.caption2.weight(.bold)).foregroundStyle(Aurora.sky) }
        }
    }
}

extension View {
    func installReview(_ review: InstallReview = .shared) -> some View { modifier(InstallReviewSheet(review: review)) }
}

private struct InstallReviewSheet: ViewModifier {
    @ObservedObject var review: InstallReview

    func body(content: Content) -> some View {
        content.sheet(item: $review.item) { InstallReviewView(item: $0).auroraTheme() }
    }
}
